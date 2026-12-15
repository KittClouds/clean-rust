//! One source revision as ordered region instances.
//!
//! Two identities are kept apart:
//! - `compute_key`: what is computed (content + dependencies). Shared by all
//!   instances with identical bytes, in any position or revision.
//! - `occurrence`: which instance this is within the revision (content
//!   fingerprint + rank among equal-content instances in document order).
//!   It is revision-local; persistent cross-revision instance identity is
//!   assigned by reconciliation (FIC-02), never by the cache.

use crate::keys::{ner_compute_key, ComputeKey, NerDependency};
use crate::structure::{segment, RegionKind, Segmentation};
use crate::util::sha256;
use anyhow::Result;
use phoenix_gliner25::chunk::{chapter_windows, model_word_count};
use std::{collections::HashMap, sync::Arc};

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct Occurrence {
    pub content_sha256: [u8; 32],
    pub rank: u32,
}

#[derive(Clone, Debug)]
pub struct RegionInstance {
    pub ordinal: usize,
    pub start: usize,
    pub end: usize,
    pub kind: RegionKind,
    pub heading_start: Option<usize>,
    pub word_base: usize,
    pub words: usize,
    pub windows: usize,
    pub content_sha256: [u8; 32],
    pub compute_key: ComputeKey,
    pub occurrence: Occurrence,
}

impl RegionInstance {
    pub fn bytes(&self) -> usize {
        self.end - self.start
    }
}

pub struct Revision {
    pub source: Arc<str>,
    pub source_sha256: [u8; 32],
    pub regions: Vec<RegionInstance>,
    pub segmentation: Segmentation,
}

pub fn build_revision(
    source: Arc<str>,
    dependency: &NerDependency,
    chunk_words: usize,
    overlap_words: usize,
) -> Result<Revision> {
    let segmentation = segment(&source)?;
    let mut ranks = HashMap::<[u8; 32], u32>::new();
    let mut regions = Vec::with_capacity(segmentation.regions.len());
    for (ordinal, span) in segmentation.regions.iter().enumerate() {
        let body = &source[span.start..span.end];
        let content_sha256 = sha256(body.as_bytes());
        let rank = ranks.entry(content_sha256).or_insert(0);
        let occurrence = Occurrence {
            content_sha256,
            rank: *rank,
        };
        *rank += 1;
        regions.push(RegionInstance {
            ordinal,
            start: span.start,
            end: span.end,
            kind: span.kind,
            heading_start: span.heading_start,
            word_base: model_word_count(&source[..span.start]),
            words: model_word_count(body),
            windows: chapter_windows(body, chunk_words, overlap_words).len(),
            content_sha256,
            compute_key: ner_compute_key(&content_sha256, dependency),
            occurrence,
        });
    }
    Ok(Revision {
        source_sha256: sha256(source.as_bytes()),
        source,
        regions,
        segmentation,
    })
}
