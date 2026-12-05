//! Immutable content-addressed snapshot store, atomic publication, and pinned-vs-current guards.
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::path::Path;
use std::time::Instant;

use crate::qps::MultiChannelQpsIndex;
use crate::sectionizer::extract_sections;
use crate::span_table::{SectionSpanTable, SpanTableEntry};
use crate::{IndexError, ImmutableSourceRef, QueryRevision, SectionIndexCoverageReceipt, VerifiedSpan};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SnapshotBundle {
    pub source_id: String,
    pub revision_id: u64,
    pub content_blake3_hex: String,
    pub source_byte_len: usize,
    pub snapshot_digest_hex: String,
    pub qps: MultiChannelQpsIndex,
    pub span_table: SectionSpanTable,
    pub total_sections: usize,
    pub uninformative_heading_count: usize,
}

#[derive(Default)]
pub struct SnapshotRegistry {
    latest_revision: HashMap<String, u64>,
    snapshots: HashMap<(String, u64), SnapshotBundle>,
    pub gc_reclaimed_count: usize,
}

impl SnapshotRegistry {
    pub fn build_and_publish(
        &mut self,
        source: &ImmutableSourceRef<'_>,
        revision_id: u64,
        persist_dir: Option<&Path>,
    ) -> Result<(u64, f64, usize), IndexError> {
        let t0 = Instant::now();
        let text = std::str::from_utf8(source.raw_bytes).map_err(|_| IndexError::InvalidUtf8Boundary {
            byte_start: 0,
            byte_end: source.raw_bytes.len(),
        })?;
        let sections = extract_sections(source.raw_bytes).map_err(|_| IndexError::InvalidUtf8Boundary {
            byte_start: 0,
            byte_end: source.raw_bytes.len(),
        })?;

        let content_hash = blake3::hash(source.raw_bytes).to_hex().to_string();
        let mut span_table = SectionSpanTable::default();
        let mut qps_inputs: Vec<(u32, String, String, Vec<String>, bool)> = Vec::with_capacity(sections.len());
        let mut uninf_count = 0usize;

        for sec in &sections {
            if sec.uninformative_heading {
                uninf_count += 1;
            }
            let slice = &source.raw_bytes[sec.byte_start..sec.byte_end];
            let span_hash = blake3::hash(slice).to_hex().to_string();
            let is_opp = !sec.opposition_cues.is_empty() || sec.is_tail || sec.uninformative_heading;
            let flags: u8 = 1_u8
                | if is_opp { 2_u8 } else { 0_u8 }
                | if !sec.exact_identifiers.is_empty() { 4_u8 } else { 0_u8 };

            span_table.insert(SpanTableEntry {
                doc_id: sec.ordinal,
                source_id: source.source_id.to_string(),
                revision_id,
                content_blake3_hex: content_hash.clone(),
                source_byte_len: source.raw_bytes.len(),
                byte_start: sec.byte_start,
                byte_end: sec.byte_end,
                span_blake3_hex: span_hash,
                heading_path: sec.heading_path.clone(),
                channel_flags: flags,
                uninformative_heading: sec.uninformative_heading,
            });
            qps_inputs.push((
                sec.ordinal,
                sec.heading_path.join(" / "),
                text[sec.byte_start..sec.byte_end].to_string(),
                sec.exact_identifiers.clone(),
                is_opp,
            ));
        }

        let qps = MultiChannelQpsIndex::build(&qps_inputs);
        let snap_digest = blake3::hash(format!("{}:{}:{}", source.source_id, revision_id, content_hash).as_bytes())
            .to_hex()
            .to_string();
        let bundle = SnapshotBundle {
            source_id: source.source_id.to_string(),
            revision_id,
            content_blake3_hex: content_hash,
            source_byte_len: source.raw_bytes.len(),
            snapshot_digest_hex: snap_digest,
            qps,
            span_table,
            total_sections: sections.len(),
            uninformative_heading_count: uninf_count,
        };

        let mut disk_bytes = 0usize;
        if let Some(dir) = persist_dir {
            fs::create_dir_all(dir)?;
            let encoded = serde_json::to_vec(&bundle)?;
            disk_bytes = encoded.len();
            let tmp_p = dir.join(format!("{}_r{}.json.tmp", source.source_id, revision_id));
            let final_p = dir.join(format!("{}_r{}.json", source.source_id, revision_id));
            fs::write(&tmp_p, &encoded)?;
            fs::rename(&tmp_p, &final_p)?;
        }

        self.snapshots.insert((source.source_id.to_string(), revision_id), bundle);
        let prev = self.latest_revision.get(source.source_id).copied().unwrap_or(0);
        if revision_id >= prev {
            self.latest_revision.insert(source.source_id.to_string(), revision_id);
        }

        Ok((revision_id, t0.elapsed().as_secs_f64() * 1000.0, disk_bytes))
    }

    pub fn prune_before(&mut self, source_id: &str, keep_rev: u64) -> usize {
        let mut to_remove = Vec::new();
        for (sid, rev) in self.snapshots.keys() {
            if sid == source_id && *rev < keep_rev {
                to_remove.push((sid.clone(), *rev));
            }
        }
        let n = to_remove.len();
        for k in to_remove {
            self.snapshots.remove(&k);
        }
        self.gc_reclaimed_count += n;
        n
    }

    pub fn query(
        &self,
        snapshot_rev: u64,
        rev_mode: QueryRevision,
        source: &ImmutableSourceRef<'_>,
        query: &str,
        top_k: usize,
        include_opposition: bool,
    ) -> Result<(Vec<VerifiedSpan>, SectionIndexCoverageReceipt, f64, f64), IndexError> {
        let current_latest = *self
            .latest_revision
            .get(source.source_id)
            .ok_or_else(|| IndexError::MissingSnapshot(source.source_id.to_string(), snapshot_rev))?;

        let target_rev = match rev_mode {
            QueryRevision::Current => {
                if snapshot_rev != current_latest {
                    return Err(IndexError::StaleCurrentRevision {
                        requested_or_pinned_rev: snapshot_rev,
                        latest_rev: current_latest,
                    });
                }
                current_latest
            }
            QueryRevision::Pinned(pinned_rev) => pinned_rev,
        };

        let bundle = self
            .snapshots
            .get(&(source.source_id.to_string(), target_rev))
            .ok_or_else(|| IndexError::MissingSnapshot(source.source_id.to_string(), target_rev))?;

        let actual_hash = blake3::hash(source.raw_bytes).to_hex().to_string();
        if actual_hash != bundle.content_blake3_hex || source.raw_bytes.len() != bundle.source_byte_len {
            return Err(IndexError::SourceSnapshotMismatch {
                expected_hash: bundle.content_blake3_hex.clone(),
                actual_hash,
            });
        }

        let t_look = Instant::now();
        let (pos_hits, pos_touched) = bundle.qps.search_positive(query, top_k);
        let mut selected_ids: Vec<u32> = pos_hits.into_iter().map(|(id, _)| id).collect();
        let mut opp_touched = 0usize;
        if include_opposition {
            opp_touched = bundle.qps.opposition_docs.len();
            for &od in &bundle.qps.opposition_docs {
                if !selected_ids.contains(&od) {
                    selected_ids.push(od);
                }
            }
        }
        // Alias lookup exact terms
        for tok in query.split_whitespace() {
            let low = tok.trim_matches('`').to_ascii_lowercase();
            if let Some(alist) = bundle.qps.alias_index.get(&low) {
                for &ad in alist {
                    if !selected_ids.contains(&ad) {
                        selected_ids.push(ad);
                    }
                }
            }
        }
        let lookup_ms = t_look.elapsed().as_secs_f64() * 1000.0;

        let t_mat = Instant::now();
        let mut spans = Vec::with_capacity(selected_ids.len());
        let mut bytes_mat = 0usize;
        for doc_id in &selected_ids {
            let sp = bundle.span_table.materialize_verified_prehashed(*doc_id, source, &actual_hash)?;
            bytes_mat += sp.byte_end - sp.byte_start;
            spans.push(sp);
        }
        let materialize_ms = t_mat.elapsed().as_secs_f64() * 1000.0;

        let receipt = SectionIndexCoverageReceipt {
            source_id: source.source_id.to_string(),
            revision_id: target_rev,
            indexed_sections: bundle.total_sections,
            searched_sections: pos_touched.max(opp_touched).min(bundle.total_sections),
            returned_sections: selected_ids.len(),
            materialized_sections: spans.len(),
            interpreted_sections: 0, // Always 0: index establishes retrieval ONLY!
            bytes_materialized: bytes_mat,
            uninformative_heading_count: bundle.uninformative_heading_count,
            defeater_exhaustion_claimed: false,
        };

        Ok((spans, receipt, lookup_ms, materialize_ms))
    }

    pub fn bundle(&self, source_id: &str, rev: u64) -> Option<&SnapshotBundle> {
        self.snapshots.get(&(source_id.to_string(), rev))
    }
}
