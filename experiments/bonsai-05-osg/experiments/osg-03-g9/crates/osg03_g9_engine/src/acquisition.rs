use crate::contract::{
    InformationBoundaryRecord, LegalActionKind, OperationalCoverageContract,
    PublicDocumentaryCaseSlice, ResourceTelemetryRecord,
};
use serde::{Deserialize, Serialize};
use std::time::Instant;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SecondaryAcquiredSpan {
    pub slot_id: String,
    pub side: String,
    pub heading: String,
    pub byte_start: usize,
    pub byte_end: usize,
    pub token_cost: usize,
    pub bytes_inspected: usize,
    pub tokens_inspected: usize,
    pub text_blake3: String,
    pub text: String,
}

#[derive(Debug, Clone, Default)]
pub struct LegalAcquisitionReport {
    pub spans: Vec<SecondaryAcquiredSpan>,
    pub boundary_log: Vec<InformationBoundaryRecord>,
    pub raw_bytes_inspected: usize,
    pub raw_tokens_inspected: usize,
    pub index_construction_tokens: usize,
    pub candidate_selection_ops: usize,
    pub unique_tokens_returned: usize,
    pub repeated_acquisition_tokens: usize,
    pub wall_telemetry: ResourceTelemetryRecord,
}

fn split_markdown_sections(doc: &str) -> Vec<(String, usize, usize, String)> {
    let mut heading_starts: Vec<(usize, String)> = Vec::new();
    let mut offset = 0usize;
    for line in doc.split_inclusive('\n') {
        let trimmed = line.trim();
        if trimmed.starts_with('#') {
            heading_starts.push((offset, trimmed.to_string()));
        }
        offset += line.len();
    }
    if heading_starts.is_empty() {
        return vec![("(document_root)".to_string(), 0, doc.len(), doc.to_string())];
    }
    let mut sections = Vec::new();
    for i in 0..heading_starts.len() {
        let (start, ref hdr) = heading_starts[i];
        let end = if i + 1 < heading_starts.len() {
            heading_starts[i + 1].0
        } else {
            doc.len()
        };
        sections.push((hdr.clone(), start, end, doc[start..end].to_string()));
    }
    sections
}

fn approx_tokens(s: &str) -> usize {
    s.split_whitespace().count().max(1)
}

/// Registered Legal Interface for `TargetedSpanAcquisition` (Section 06 + AMD-02 + AMD-03).
/// The ONLY function permitted to inspect `sl.raw_sources`! Accounts fully for:
/// - raw source bytes & tokens inspected (`C_scan`),
/// - index construction & candidate selection ops (`C_selection`),
/// - unique evidence tokens returned (`C_return`), and
/// - repeated overlapping/duplicate reads (`C_repeat`),
/// while keeping wall-clock & buffer-size telemetry separate from deterministic digests.
pub fn execute_legal_targeted_span_acquisition(
    sl: &PublicDocumentaryCaseSlice,
    contract: &OperationalCoverageContract,
    slot_ids: &[String],
) -> LegalAcquisitionReport {
    let mut rep = LegalAcquisitionReport::default();
    if slot_ids.is_empty() {
        return rep;
    }

    let t0 = Instant::now();
    let before = &sl.raw_sources.before_text;
    let after = &sl.raw_sources.after_text;

    let total_bytes_scanned = before.len() + after.len();
    let total_tokens_scanned = approx_tokens(before) + approx_tokens(after);
    let after_secs = split_markdown_sections(after);
    let before_secs = split_markdown_sections(before);

    let total_sections = after_secs.len() + before_secs.len();
    rep.raw_bytes_inspected = total_bytes_scanned;
    rep.raw_tokens_inspected = total_tokens_scanned;
    rep.index_construction_tokens = total_sections * 12; // approx heading metadata tokens indexed

    let mut seen_span_keys: Vec<(String, usize, usize)> = Vec::new();

    for slot in &contract.public_obligation_slots {
        if !slot_ids.contains(&slot.slot_id) || slot.anchor_keywords.is_empty() {
            continue;
        }

        let mut best: Option<(usize, &str, &(String, usize, usize, String))> = None;
        for (side_name, secs) in [("after", &after_secs), ("before", &before_secs)] {
            for sec in secs {
                rep.candidate_selection_ops += 1;
                let low = sec.3.to_lowercase();
                let mut score = 0usize;
                for kw in &slot.required_salient_terms {
                    if low.contains(kw.as_str()) {
                        score += 3;
                    }
                }
                for kw in &slot.anchor_keywords {
                    if low.contains(kw.as_str()) {
                        score += 1;
                    }
                }
                if score > 0 {
                    let take = match best {
                        None => true,
                        Some((best_sc, _, _)) => score > best_sc,
                    };
                    if take {
                        best = Some((score, side_name, sec));
                    }
                }
            }
        }

        if let Some((_, side_name, sec)) = best {
            let bounded_text: String = sec.3.chars().take(2400).collect();
            let bounded_end = sec.1 + bounded_text.len();
            let tok_cost = approx_tokens(&bounded_text);
            let digest = blake3::hash(bounded_text.as_bytes()).to_hex().to_string();

            let key = (side_name.to_string(), sec.1, bounded_end);
            if seen_span_keys.contains(&key) {
                rep.repeated_acquisition_tokens += tok_cost;
            } else {
                seen_span_keys.push(key);
                rep.unique_tokens_returned += tok_cost;
            }

            rep.spans.push(SecondaryAcquiredSpan {
                slot_id: slot.slot_id.clone(),
                side: side_name.to_string(),
                heading: sec.0.clone(),
                byte_start: sec.1,
                byte_end: bounded_end,
                token_cost: tok_cost,
                bytes_inspected: total_bytes_scanned,
                tokens_inspected: total_tokens_scanned,
                text_blake3: digest.clone(),
                text: bounded_text,
            });

            rep.boundary_log.push(InformationBoundaryRecord {
                action: LegalActionKind::TargetedPublicSpanRead,
                permitted_inputs: vec![
                    format!("public_slot:{}", slot.slot_id),
                    "legal_raw_source_channel".to_string(),
                ],
                gold_spans_accessed: false,
                hidden_labels_accessed: false,
                bytes_inspected: total_bytes_scanned,
                tokens_inspected: total_tokens_scanned,
                tokens_charged: tok_cost,
                verification_units_charged: 0.5,
                output_blake3: digest,
            });
        }
    }

    let elapsed_ms = (t0.elapsed().as_secs_f64() * 1000.0 * 1000.0).round() / 1000.0;
    let peak_buf = total_bytes_scanned + rep.spans.iter().map(|s| s.text.len()).sum::<usize>();
    rep.wall_telemetry = ResourceTelemetryRecord {
        targeted_read_wall_ms: elapsed_ms,
        e2e_wall_ms: elapsed_ms,
        targeted_read_peak_bytes: peak_buf,
        full_system_peak_bytes: peak_buf,
    };

    rep
}

/// Legal full-source inspection used ONLY by `G_VerifyAll_Reference` (AMD-03).
pub fn inspect_full_source_token_counts_legally(sl: &PublicDocumentaryCaseSlice) -> (usize, usize) {
    let bytes = sl.raw_sources.before_text.len() + sl.raw_sources.after_text.len();
    let toks = approx_tokens(&sl.raw_sources.before_text) + approx_tokens(&sl.raw_sources.after_text);
    (bytes, toks)
}
