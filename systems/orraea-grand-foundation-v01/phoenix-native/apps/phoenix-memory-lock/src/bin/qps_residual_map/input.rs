use anyhow::{ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

#[derive(Deserialize)]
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

#[derive(Clone, Copy, Deserialize, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    Fixture,
    Authorized,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Locator {
    pub source: String,
    pub version: String,
    pub session: Option<String>,
    pub start_byte: u64,
}

#[derive(Deserialize)]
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

#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Facts {
    #[serde(default)]
    pub entities: Vec<String>,
    pub validity: Option<Validity>,
    pub temporal_provenance: Option<TemporalProvenance>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct TemporalProvenance {
    /// Immutable observation, policy receipt, or development annotation ID.
    pub reference: String,
    pub source_time_ms: Option<i64>,
    pub asserted_at_ms: Option<i64>,
    pub observed_at_ms: Option<i64>,
    pub occurrence: Option<Occurrence>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Occurrence {
    pub from_ms: i64,
    pub to_ms: i64,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Validity {
    pub from_ms: i64,
    /// None means explicitly open-ended; absent `validity` means unknown.
    pub to_ms: Option<i64>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Query {
    pub id: String,
    pub family: String,
    pub text: String,
    pub shape: Shape,
    #[serde(default)]
    pub hints: Hints,
}

#[derive(Clone, Copy, Deserialize, Eq, Ord, PartialEq, PartialOrd, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Shape {
    SingleState,
    Transition,
    Conflict,
    Other,
}

/// Request-side hints only; do not derive these from answer witnesses.
#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Hints {
    pub entity: Option<String>,
    pub source: Option<String>,
    pub session: Option<String>,
    pub as_of_ms: Option<i64>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Witnesses {
    pub contract: String,
    pub snapshot: String,
    pub adjudication_ref: String,
    pub judgments: Vec<Judgment>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Judgment {
    pub query_id: String,
    pub outcome: Outcome,
    pub alternatives: Vec<Vec<Witness>>,
    #[serde(default)]
    pub semantic_foils: Vec<Foil>,
}

#[derive(Clone, Copy, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Outcome {
    Supported,
    ExplicitNegative,
    UnresolvedConflict,
    Insufficient,
}

#[derive(Clone, Copy, Deserialize, Eq, Hash, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Witness {
    pub passage_id: u64,
    /// Range in the immutable source version, not the passage or tokenizer.
    pub start_byte: u64,
    pub end_byte: u64,
    #[serde(default)]
    pub requires_attachment: bool,
}

#[derive(Clone, Copy, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum FoilKind {
    WrongSubject,
    WrongRelation,
    WrongState,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Foil {
    pub passage_id: u64,
    pub kind: FoilKind,
}

pub fn validate<'a>(w: &Workload, gold: &'a Witnesses) -> Result<HashMap<&'a str, &'a Judgment>> {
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
