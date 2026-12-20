//! Rebasing region-local results to absolute revision coordinates, and
//! output fingerprints.

use crate::cache::RegionPayload;
use crate::revision::Revision;
use anyhow::{Context, Result};
use phoenix_gliner25::features::RawMention;
use std::{collections::BTreeMap, sync::Arc};

fn sort(mentions: &mut [RawMention]) {
    mentions.sort_by(|a, b| {
        a.char_start
            .cmp(&b.char_start)
            .then(a.char_end.cmp(&b.char_end))
            .then(a.field.cmp(&b.field))
    });
}

pub fn assemble_from_payloads(
    revision: &Revision,
    payloads: &[Arc<RegionPayload>],
    labels: &[String],
) -> Result<Vec<RawMention>> {
    let mut out = Vec::new();
    for (region, payload) in revision.regions.iter().zip(payloads) {
        for local in payload.mentions.iter() {
            let char_start = region.start + local.char_start as usize;
            let char_end = region.start + local.char_end as usize;
            let text = revision
                .source
                .get(char_start..char_end)
                .context("rebased mention is not on UTF-8 boundaries")?;
            out.push(RawMention {
                text: text.to_owned(),
                field: labels
                    .get(local.label_index as usize)
                    .context("cached label index outside schema")?
                    .clone(),
                logit: local.logit,
                score: local.score,
                char_start,
                char_end,
                word_start: region.word_base + local.word_start as usize,
                word_end: region.word_base + local.word_end as usize,
                query_id: local.query_id as usize,
            });
        }
    }
    sort(&mut out);
    Ok(out)
}

/// Clean-path rebasing straight from model output (no packing).
pub fn rebase_clean(revision: &Revision, outputs: Vec<Vec<RawMention>>) -> Result<Vec<RawMention>> {
    let mut out = Vec::new();
    for (region, mentions) in revision.regions.iter().zip(outputs) {
        for mut m in mentions {
            m.char_start += region.start;
            m.char_end += region.start;
            m.word_start += region.word_base;
            m.word_end += region.word_base;
            out.push(m);
        }
    }
    sort(&mut out);
    Ok(out)
}

#[derive(Debug, Default, serde::Serialize)]
pub struct Validity {
    pub invalid_source_spans: usize,
    pub outside_regions: usize,
    pub invalid_labels: usize,
    pub non_finite_scores: usize,
}

/// Exactly the frozen B08 fingerprint definition.
pub fn b08_fingerprint(
    revision: &Revision,
    mentions: &[RawMention],
    labels: &[String],
) -> (String, BTreeMap<String, usize>, Validity) {
    let mut v = Validity::default();
    let mut counts = BTreeMap::new();
    let mut hasher = blake3::Hasher::new_derive_key("phoenix-forge/enoch-b08-ner-v1");
    for m in mentions {
        if revision.source.get(m.char_start..m.char_end) != Some(m.text.as_str()) {
            v.invalid_source_spans += 1;
        }
        let region = revision
            .regions
            .iter()
            .find(|r| m.char_start >= r.start && m.char_end <= r.end);
        if region.is_none() {
            v.outside_regions += 1;
        }
        if !labels.iter().any(|l| *l == m.field) {
            v.invalid_labels += 1;
        }
        if !m.score.is_finite() {
            v.non_finite_scores += 1;
        }
        *counts.entry(m.field.clone()).or_insert(0) += 1;
        hasher.update(&(m.char_start as u64).to_le_bytes());
        hasher.update(&(m.char_end as u64).to_le_bytes());
        hasher.update(&[region.map_or(u8::MAX, |r| r.kind as u8)]);
        hasher.update(&(m.field.len() as u64).to_le_bytes());
        hasher.update(m.field.as_bytes());
        hasher.update(&m.score.to_bits().to_le_bytes());
        hasher.update(&(m.text.len() as u64).to_le_bytes());
        hasher.update(m.text.as_bytes());
    }
    (hasher.finalize().to_hex().to_string(), counts, v)
}

/// Every output field, bit-exact (stricter than B08: adds word coordinates,
/// query id and logit).
pub fn full_fingerprint(mentions: &[RawMention]) -> String {
    let mut hasher = blake3::Hasher::new_derive_key("phoenix-forge/fic/ner-full-output/v1");
    hasher.update(&(mentions.len() as u64).to_le_bytes());
    for m in mentions {
        for value in [m.char_start, m.char_end, m.word_start, m.word_end, m.query_id] {
            hasher.update(&(value as u64).to_le_bytes());
        }
        hasher.update(&m.logit.to_bits().to_le_bytes());
        hasher.update(&m.score.to_bits().to_le_bytes());
        hasher.update(&(m.field.len() as u64).to_le_bytes());
        hasher.update(m.field.as_bytes());
        hasher.update(&(m.text.len() as u64).to_le_bytes());
        hasher.update(m.text.as_bytes());
    }
    hasher.finalize().to_hex().to_string()
}
