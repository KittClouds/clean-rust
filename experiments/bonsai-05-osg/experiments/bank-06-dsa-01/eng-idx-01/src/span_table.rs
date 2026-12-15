//! Sidecar SectionSpanTable with strict snapshot verification and fail-closed UTF-8 materialization.
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

use crate::{IndexError, ImmutableSourceRef, VerifiedSpan};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SpanTableEntry {
    pub doc_id: u32,
    pub source_id: String,
    pub revision_id: u64,
    pub content_blake3_hex: String,
    pub source_byte_len: usize,
    pub byte_start: usize,
    pub byte_end: usize,
    pub span_blake3_hex: String,
    pub heading_path: Vec<String>,
    pub channel_flags: u8, // bit 0=positive, bit 1=opposition_cue, bit 2=alias_id
    pub uninformative_heading: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct SectionSpanTable {
    entries: HashMap<u32, SpanTableEntry>,
}

impl SectionSpanTable {
    pub fn insert(&mut self, entry: SpanTableEntry) {
        self.entries.insert(entry.doc_id, entry);
    }

    pub fn get(&self, doc_id: u32) -> Option<&SpanTableEntry> {
        self.entries.get(&doc_id)
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    /// Strict verified materialization:
    /// 1. Validates immutable source snapshot (`source_id`, `content_blake3`, `byte_len`),
    /// 2. Checks `byte_start <= byte_end <= raw.len()`,
    /// 3. Verifies exact `BLAKE3(raw[bs..be]) == entry.span_blake3_hex`,
    /// 4. Enforces strict UTF-8 codepoint validity (`std::str::from_utf8`).
    pub fn materialize_verified(
        &self,
        doc_id: u32,
        source: &ImmutableSourceRef<'_>,
    ) -> Result<VerifiedSpan, IndexError> {
        let actual_content_hash = blake3::hash(source.raw_bytes).to_hex().to_string();
        self.materialize_verified_prehashed(doc_id, source, &actual_content_hash)
    }

    /// Strict verified materialization when caller already verified `actual_content_hash = BLAKE3(source.raw_bytes)`
    /// once for the batch/snapshot query (eliminates O(k * doc_bytes) redundant whole-file re-hashing).
    pub fn materialize_verified_prehashed(
        &self,
        doc_id: u32,
        source: &ImmutableSourceRef<'_>,
        actual_content_hash: &str,
    ) -> Result<VerifiedSpan, IndexError> {
        let entry = self
            .entries
            .get(&doc_id)
            .ok_or(IndexError::MissingSpanEntry(doc_id))?;

        if entry.source_id != source.source_id
            || entry.source_byte_len != source.raw_bytes.len()
            || entry.content_blake3_hex != actual_content_hash
        {
            return Err(IndexError::SourceSnapshotMismatch {
                expected_hash: entry.content_blake3_hex.clone(),
                actual_hash: actual_content_hash.to_string(),
            });
        }

        if entry.byte_start > entry.byte_end || entry.byte_end > source.raw_bytes.len() {
            return Err(IndexError::OutOfBoundsSpan {
                byte_start: entry.byte_start,
                byte_end: entry.byte_end,
                doc_len: source.raw_bytes.len(),
            });
        }

        let slice = &source.raw_bytes[entry.byte_start..entry.byte_end];
        let slice_hash = blake3::hash(slice).to_hex().to_string();
        if slice_hash != entry.span_blake3_hex {
            return Err(IndexError::SpanChecksumMismatch {
                expected: entry.span_blake3_hex.clone(),
                actual: slice_hash,
            });
        }

        let text = std::str::from_utf8(slice).map_err(|_| IndexError::InvalidUtf8Boundary {
            byte_start: entry.byte_start,
            byte_end: entry.byte_end,
        })?;

        Ok(VerifiedSpan {
            doc_id,
            revision_id: entry.revision_id,
            byte_start: entry.byte_start,
            byte_end: entry.byte_end,
            heading_path: entry.heading_path.clone(),
            text: text.to_string(),
        })
    }
}
