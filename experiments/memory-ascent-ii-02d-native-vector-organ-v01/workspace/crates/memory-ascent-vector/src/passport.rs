//! Persistent descriptions: the generation passport, the population inventory and the active
//! pointer. Canonical JSON bytes are stored as BC1-02 payloads, and their SHA-256 is the
//! integrity digest checked on every read.

use memory_ascent_bc1::RevisionRef;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::identity::NumericalSpace;

pub const PASSPORT_SCHEMA: &str = "memory-ascent/vector/generation-passport/v1";
pub const PASSPORT_FORMAT: &str =
    "application/vnd.memory-ascent.vector-generation-passport.v1+json";
pub const POPULATION_SCHEMA: &str = "memory-ascent/vector/population/v1";
pub const POPULATION_FORMAT: &str = "application/vnd.memory-ascent.vector-population.v1+json";
pub const ACTIVE_SCHEMA: &str = "memory-ascent/vector/active-pointer/v1";
pub const ACTIVE_FORMAT: &str = "application/vnd.memory-ascent.vector-active-pointer.v1+json";
pub const QUANTIZED_FORMAT: &str = "application/vnd.phoenix.turboquant.phxtq001";
pub const EXACT_FORMAT: &str = "application/vnd.phoenix.embedding-page.phxem001";

pub const RETENTION_COMPRESSED_ONLY: &str = "compressed_only";
pub const RETENTION_EXACT_BACKED: &str = "exact_backed";

pub fn sha256(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}

/// One occurrence as recorded by the population inventory and the passport.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct PassportEntry {
    pub ordinal: u32,
    pub occurrence_id: String,
    pub kind: String,
    pub source: RevisionRef,
    pub start: u64,
    pub end: u64,
    pub source_payload_sha256: String,
}

/// A stored representation and its binding.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct RepresentationRef {
    pub representation: RevisionRef,
    pub representation_id: String,
    pub payload_sha256: String,
    pub format: String,
}

/// The immutable description of one generation.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct VectorPassport {
    pub schema: String,
    pub generation: RevisionRef,
    pub generation_id: String,
    pub label: String,
    pub space_id: String,
    pub space: NumericalSpace,
    pub population: RevisionRef,
    pub population_payload_sha256: String,
    pub rows: usize,
    pub dimension: u32,
    pub bits: u8,
    pub retention: String,
    pub vector_values_sha256: String,
    pub quantized: RepresentationRef,
    pub exact: Option<RepresentationRef>,
    /// Unique source revisions consumed by this generation, in canonical order.
    pub source_heads: Vec<RevisionRef>,
    pub entries: Vec<PassportEntry>,
    pub validity_conditions: Vec<String>,
}

/// The population inventory revision. It deliberately omits the generation identity, so the
/// generation identity can depend on it without circularity.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct PopulationRecord {
    pub schema: String,
    pub space_id: String,
    pub entries: Vec<PassportEntry>,
}

/// The active-pointer revision for one numerical space.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ActivePointer {
    pub schema: String,
    pub space_id: String,
    pub sequence: u64,
    pub generation: Option<RevisionRef>,
    pub generation_id: Option<String>,
}

/// Canonical unique source revisions with their payload digests, in sorted order.
pub fn unique_sources(entries: &[PassportEntry]) -> Vec<RevisionRef> {
    let mut sources: Vec<RevisionRef> = entries.iter().map(|entry| entry.source.clone()).collect();
    sources.sort_by(|left, right| {
        (&left.resource_id, &left.revision_id).cmp(&(&right.resource_id, &right.revision_id))
    });
    sources.dedup();
    sources
}

/// Digest over the canonical unique source set and their payload digests.
pub fn source_set_digest(entries: &[PassportEntry]) -> [u8; 32] {
    let mut bytes = Vec::new();
    for source in unique_sources(entries) {
        let digest = entries
            .iter()
            .find(|entry| entry.source == source)
            .map(|entry| entry.source_payload_sha256.clone())
            .unwrap_or_default();
        bytes.extend_from_slice(source.resource_id.as_bytes());
        bytes.push(0);
        bytes.extend_from_slice(source.revision_id.as_bytes());
        bytes.push(0);
        bytes.extend_from_slice(digest.as_bytes());
        bytes.push(b'\n');
    }
    sha256(&bytes)
}
