//! Shared QPS residual-map schemas, validation, and evaluation-only world annotations.
//!
//! `Workload` and `Witnesses` mirror `phoenix-memory-lock/src/bin/qps_residual_map/input.rs`
//! character-for-character so every exported split validates cleanly under the native contract.

use std::collections::{BTreeMap, BTreeSet};

use anyhow::{ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

pub const PRIMARY_DEPTH: usize = 32;
pub const COMPARISON_DEPTH: usize = 24;
pub const INTERNAL_POOL_CAP: usize = 256;
pub const ITEM_BUDGET: usize = 24;
pub const BYTE_BUDGET: usize = 32_768;
pub const SHORTLIST_CAP: usize = 12;

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Workload {
    pub contract: String,
    pub snapshot: String,
    pub kind: Kind,
    pub authorization_ref: Option<String>,
    pub depths: Vec<usize>,
    pub primary_depth: usize,
    pub item_budget: usize,
    pub byte_budget: usize,
    pub shortlist_cap: usize,
    pub passages: Vec<Passage>,
    pub queries: Vec<Query>,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    Fixture,
    Authorized,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Locator {
    pub source: String,
    pub version: String,
    pub session: Option<String>,
    pub start_byte: u64,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Passage {
    pub id: u64,
    pub locator: Locator,
    pub text: String,
    /// Bytes for an indivisible, version-bound context attachment, not text.
    pub attachment_bytes: usize,
    #[serde(default)]
    pub runtime: Facts,
    #[serde(default)]
    pub development: Facts,
}

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Facts {
    #[serde(default)]
    pub entities: Vec<String>,
    pub validity: Option<Validity>,
    pub temporal_provenance: Option<TemporalProvenance>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct TemporalProvenance {
    pub reference: String,
    pub source_time_ms: Option<i64>,
    pub asserted_at_ms: Option<i64>,
    pub observed_at_ms: Option<i64>,
    pub occurrence: Option<Occurrence>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Occurrence {
    pub from_ms: i64,
    pub to_ms: i64,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Validity {
    pub from_ms: i64,
    pub to_ms: Option<i64>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Query {
    pub id: String,
    pub family: String,
    pub text: String,
    pub shape: Shape,
    #[serde(default)]
    pub hints: Hints,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, Ord, PartialEq, PartialOrd, Serialize, Hash)]
#[serde(rename_all = "snake_case")]
pub enum Shape {
    SingleState,
    Transition,
    Conflict,
    Other,
}

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Hints {
    pub entity: Option<String>,
    pub source: Option<String>,
    pub session: Option<String>,
    pub as_of_ms: Option<i64>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Witnesses {
    pub contract: String,
    pub snapshot: String,
    pub adjudication_ref: String,
    pub judgments: Vec<Judgment>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Judgment {
    pub query_id: String,
    pub outcome: Outcome,
    pub alternatives: Vec<Vec<Witness>>,
    #[serde(default)]
    pub semantic_foils: Vec<Foil>,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Outcome {
    Supported,
    ExplicitNegative,
    UnresolvedConflict,
    Insufficient,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Witness {
    pub passage_id: u64,
    pub start_byte: u64,
    pub end_byte: u64,
    #[serde(default)]
    pub requires_attachment: bool,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum FoilKind {
    WrongSubject,
    WrongRelation,
    WrongState,
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Foil {
    pub passage_id: u64,
    pub kind: FoilKind,
}

/// Validates a `Workload` + `Witnesses` pair identically to `qps_residual_map/input.rs`.
pub fn validate_contract<'a>(
    w: &Workload,
    gold: &'a Witnesses,
) -> Result<HashMap<&'a str, &'a Judgment>> {
    ensure!(
        w.contract == "phoenix.qps.residual-workload/v1"
            && gold.contract == "phoenix.qps.residual-witnesses/v1",
        "unexpected contract"
    );
    ensure!(
        !w.snapshot.trim().is_empty() && w.snapshot == gold.snapshot,
        "snapshot mismatch"
    );
    ensure!(
        w.kind == Kind::Fixture
            || w.authorization_ref
                .as_deref()
                .is_some_and(|r| !r.trim().is_empty()),
        "authorized snapshot requires a custody reference"
    );
    ensure!(
        !gold.adjudication_ref.trim().is_empty(),
        "missing adjudication reference"
    );
    ensure!(
        (1..=256).contains(&w.item_budget)
            && (1..=262_144).contains(&w.byte_budget)
            && (1..=12).contains(&w.shortlist_cap),
        "invalid context or shortlist budget"
    );
    ensure!(
        !w.depths.is_empty()
            && w.depths.windows(2).all(|d| d[0] < d[1])
            && w.depths.iter().all(|&d| (1..=256).contains(&d))
            && w.depths.contains(&w.primary_depth),
        "depths must be increasing, within 1..=256, and include the primary depth"
    );
    ensure!(
        !w.passages.is_empty() && !w.queries.is_empty(),
        "empty corpus or query set"
    );

    let mut passages = HashMap::with_capacity(w.passages.len());
    for p in &w.passages {
        ensure!(
            !p.text.is_empty()
                && !p.locator.source.trim().is_empty()
                && !p.locator.version.trim().is_empty()
                && p.locator
                    .start_byte
                    .checked_add(p.text.len() as u64)
                    .is_some(),
            "invalid passage locator or text"
        );
        ensure!(p.attachment_bytes <= 262_144, "attachment too large");
        ensure!(passages.insert(p.id, p).is_none(), "duplicate passage id");
        for facts in [&p.runtime, &p.development] {
            if let Some(t) = &facts.temporal_provenance {
                ensure!(
                    !t.reference.trim().is_empty()
                        && t.occurrence.as_ref().is_none_or(|o| o.from_ms <= o.to_ms),
                    "invalid temporal provenance"
                );
            }
            ensure!(
                facts
                    .validity
                    .as_ref()
                    .is_none_or(|v| v.to_ms.is_none_or(|end| end > v.from_ms)),
                "invalid validity interval"
            );
        }
    }

    let mut queries = HashSet::with_capacity(w.queries.len());
    for q in &w.queries {
        ensure!(
            !q.id.trim().is_empty()
                && !q.family.trim().is_empty()
                && !q.text.trim().is_empty()
                && queries.insert(q.id.as_str()),
            "invalid or duplicate query"
        );
        ensure!(
            q.hints.as_of_ms.is_none() || q.shape == Shape::SingleState,
            "as-of filtering signal is only allowed on single-state questions"
        );
    }

    let mut judgments = HashMap::with_capacity(gold.judgments.len());
    for j in &gold.judgments {
        ensure!(
            queries.contains(j.query_id.as_str())
                && judgments.insert(j.query_id.as_str(), j).is_none(),
            "judgment has missing or duplicate query"
        );
        ensure!(
            (j.outcome == Outcome::Insufficient) == j.alternatives.is_empty(),
            "only insufficient judgments may lack witness alternatives"
        );
        let mut accepted = HashSet::new();
        for alternative in &j.alternatives {
            ensure!(!alternative.is_empty(), "empty witness set");
            let mut seen = HashSet::new();
            for span in alternative {
                let p = passages
                    .get(&span.passage_id)
                    .context("unknown witness passage")?;
                let start = span
                    .start_byte
                    .checked_sub(p.locator.start_byte)
                    .context("span before passage")?;
                let end = span
                    .end_byte
                    .checked_sub(p.locator.start_byte)
                    .context("span before passage")?;
                ensure!(
                    start < end
                        && end <= p.text.len() as u64
                        && p.text.get(start as usize..end as usize).is_some()
                        && seen.insert(span),
                    "invalid, duplicate or non-UTF8 witness span"
                );
                ensure!(
                    !span.requires_attachment || p.attachment_bytes > 0,
                    "witness requires an absent attachment"
                );
                accepted.insert(span.passage_id);
            }
        }
        let mut foils = HashSet::new();
        for f in &j.semantic_foils {
            ensure!(
                passages.contains_key(&f.passage_id)
                    && !accepted.contains(&f.passage_id)
                    && foils.insert(f.passage_id),
                "invalid or duplicate semantic foil"
            );
        }
    }
    ensure!(judgments.len() == queries.len(), "missing judgments");
    Ok(judgments)
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize)]
pub enum RegimeId {
    R1SingleStateCurrent,
    R2SingleStateHistorical,
    R3TransitionSupersession,
    R4AuthorityHierarchy,
    R5MultiWitnessSynthesis,
    R6AmbiguousEntityRoleFoil,
    R7UnresolvedConflict,
    R8ExplicitNegative,
    R9InsufficientInSnapshot,
}

impl RegimeId {
    pub const ALL: [RegimeId; 9] = [
        Self::R1SingleStateCurrent,
        Self::R2SingleStateHistorical,
        Self::R3TransitionSupersession,
        Self::R4AuthorityHierarchy,
        Self::R5MultiWitnessSynthesis,
        Self::R6AmbiguousEntityRoleFoil,
        Self::R7UnresolvedConflict,
        Self::R8ExplicitNegative,
        Self::R9InsufficientInSnapshot,
    ];

    pub fn code(self) -> &'static str {
        match self {
            Self::R1SingleStateCurrent => "R1_SingleState_Current",
            Self::R2SingleStateHistorical => "R2_SingleState_Historical",
            Self::R3TransitionSupersession => "R3_Transition_Supersession",
            Self::R4AuthorityHierarchy => "R4_Authority_Hierarchy",
            Self::R5MultiWitnessSynthesis => "R5_MultiWitness_Synthesis",
            Self::R6AmbiguousEntityRoleFoil => "R6_Ambiguous_Entity_Role_Foil",
            Self::R7UnresolvedConflict => "R7_Unresolved_Conflict",
            Self::R8ExplicitNegative => "R8_Explicit_Negative",
            Self::R9InsufficientInSnapshot => "R9_Insufficient_In_Snapshot",
        }
    }
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum SplitName {
    Train,
    Dev,
    Terminal,
}

impl SplitName {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Train => "train_wild",
            Self::Dev => "dev_wild",
            Self::Terminal => "terminal_wild",
        }
    }
}

/// Evaluation-only ground truth metadata separated cleanly from inference inputs.
#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct QueryEvalMeta {
    pub query_id: String,
    pub regime: RegimeId,
    pub template_id: String,
    pub subject_entity: String,
    pub object_entity: String,
    pub target_as_of_ms: Option<i64>,
    pub expected_obligations: usize,
    pub requires_negation_flip: bool,
    pub requires_conflict_pair: bool,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct PassageEvalMeta {
    pub passage_id: u64,
    pub is_authoritative: bool,
    pub source_tier: String,
    pub entity_refs: Vec<String>,
    pub template_group: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct WildSplit {
    pub split: SplitName,
    pub seed: u64,
    pub workload: Workload,
    pub witnesses: Witnesses,
    pub query_meta: BTreeMap<String, QueryEvalMeta>,
    pub passage_meta: BTreeMap<u64, PassageEvalMeta>,
    pub entity_vocab: BTreeSet<String>,
    pub template_vocab: BTreeSet<String>,
    pub source_vocab: BTreeSet<String>,
    pub family_vocab: BTreeSet<String>,
}
