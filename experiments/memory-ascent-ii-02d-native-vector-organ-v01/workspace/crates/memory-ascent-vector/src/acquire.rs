//! Acquisition requests and responses.
//!
//! A response identifies occurrences, not vectors. It reports the requested and executed mode,
//! the score direction and source, the completeness limitation, the currentness snapshot and the
//! integrity scope. It never carries an original vector or a source payload.

use std::collections::HashSet;

use memory_ascent_bc1::RevisionRef;
use serde::Serialize;

use crate::identity::NumericalSpaceId;
use crate::inspect::ValidityState;
use crate::organ::ReadPolicy;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(tag = "mode", rename_all = "snake_case")]
pub enum AcquisitionMode {
    /// Scan the packed PHXTQ001 representation only.
    Approximate,
    /// Approximate shortlist of `depth` candidates, then exact f32 rescoring of the admitted menu.
    /// The exact reranker cannot recover candidates the shortlist omitted.
    ShortlistExactRefined { depth: usize },
}

/// Declares what the returned set is complete over. Filtered results never claim to be the
/// complete authorized top-k when the approximate shortlist was truncated.
#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum Completeness {
    /// Approximate scores over every occurrence in the generation. No permission filter applied.
    ApproximateFullPopulation,
    /// Approximate scores over every occurrence, then restricted to the authorized population.
    /// This is the complete authorized top-k under approximate scores.
    ApproximateAuthorizedPopulation,
    /// Exact rescoring of a global shortlist. This is not globally exact nearest-neighbor search.
    RefinedGlobalShortlist { depth: usize },
    /// Exact rescoring of a global shortlist after removing unauthorized candidates. The shortlist
    /// was not built over the authorized population, so this is not a complete authorized top-k.
    RefinedAuthorizedShortlist { depth: usize },
}

#[derive(Clone, Debug)]
pub struct AcquisitionRequest {
    pub space: NumericalSpaceId,
    pub query: Vec<f32>,
    pub top_k: usize,
    pub mode: AcquisitionMode,
    pub policy: ReadPolicy,
    /// Source revisions the caller may not see. Their occurrences are removed before any score
    /// or identity leaves the organ.
    pub denied_sources: HashSet<RevisionRef>,
}

#[derive(Clone, Debug, Serialize)]
pub struct CurrentnessSnapshot {
    pub state: ValidityState,
    pub reasons: Vec<String>,
    pub active_generation: Option<RevisionRef>,
    pub sources_checked: usize,
}

#[derive(Clone, Debug, Serialize)]
pub struct AcquisitionHit {
    pub rank: usize,
    pub occurrence_id: String,
    /// Generation-local coordinate. It is not a stable semantic identity.
    pub ordinal: u32,
    pub source: RevisionRef,
    pub start: u64,
    pub end: u64,
    pub score: f32,
    pub score_bits: u32,
}

#[derive(Clone, Debug, Serialize)]
pub struct AcquisitionResponse {
    pub generation: RevisionRef,
    pub generation_id: String,
    pub space_id: String,
    pub representation_id: String,
    pub activation_id: u64,
    pub profile: String,
    pub historical_read: bool,
    pub requested_mode: AcquisitionMode,
    pub executed_mode: AcquisitionMode,
    pub requested_top_k: usize,
    pub returned: usize,
    pub completeness: Completeness,
    pub metric: String,
    pub score_direction: String,
    pub score_source: String,
    pub integrity_scope: String,
    pub currentness: CurrentnessSnapshot,
    pub hits: Vec<AcquisitionHit>,
    pub limitations: Vec<String>,
}

pub const INTEGRITY_SCOPE: &str =
    "whole_representation_verified_at_activation_and_per_acquisition_currentness";
pub const SCORE_DIRECTION: &str = "higher_is_better";
pub const METRIC: &str = "inner_product_f32_over_unit_rows";
