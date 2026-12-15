use std::cmp::Reverse;
use std::collections::BTreeMap;

use anyhow::{ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsError, SearchHit, SearchScratch,
};
use serde::Serialize;

use super::input::{
    validate, Foil, Judgment, Kind, Locator, Outcome, Passage, Query, Shape, TemporalProvenance,
    Validity, Witness, Witnesses, Workload,
};

const CAP: usize = 256;
const MIN_FAMILIES: usize = 20;
const MIN_AFFECTED: usize = 5;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
enum Failure {
    Discovery,
    ContextCannotFit,
    Selection,
    Packing,
    Complete,
    InsufficientInSnapshot,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
enum AdmissionRejection {
    QueryTooLarge,
    EmptyQuery,
}

impl AdmissionRejection {
    fn from_search_error(error: &QpsError) -> Option<Self> {
        match error {
            QpsError::QueryTooLarge => Some(Self::QueryTooLarge),
            QpsError::EmptyQuery => Some(Self::EmptyQuery),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(tag = "status", rename_all = "snake_case")]
enum Admission {
    Admitted,
    QueryRejected { reason: AdmissionRejection },
}

#[derive(Serialize)]
struct Arm {
    order: Vec<u64>,
    selected: Vec<u64>,
    packed_text: Vec<u64>,
    packed_attachments: Vec<u64>,
    used_bytes: usize,
    complete: bool,
    sufficient_claim: bool,
    false_sufficiency: bool,
    class: Failure,
}

#[derive(Serialize)]
struct Case<'a> {
    query_id: &'a str,
    family: &'a str,
    shape: Shape,
    outcome: Outcome,
    admission: Admission,
    witness_alternatives: &'a [Vec<Witness>],
    semantic_foils: &'a [Foil],
    depths: Vec<Depth>,
}

#[derive(Serialize)]
struct Depth {
    requested_depth: usize,
    internal_pool: Vec<u64>,
    returned_menu: Vec<u64>,
    witness_set_in_internal_pool: bool,
    witness_set_in_returned_menu: bool,
    minimum_bytes_at_item_budget: Option<usize>,
    fits_budget: bool,
    qps: Arm,
    bm25f: Arm,
    runtime_rules: Arm,
    development_rules_diagnostic_only: Arm,
    resolver_shortlist: Vec<u64>,
    metadata_only_rescue: bool,
    affordable_semantic_residual: bool,
}

#[derive(Serialize)]
struct Provenance<'a> {
    locator: &'a Locator,
    end_byte: u64,
    text_bytes: usize,
    attachment_bytes: usize,
    runtime_validity: Option<&'a Validity>,
    development_validity: Option<&'a Validity>,
    runtime_temporal_provenance: Option<&'a TemporalProvenance>,
    development_temporal_provenance: Option<&'a TemporalProvenance>,
}

#[derive(Default, Serialize)]
struct Counts {
    queries: usize,
    answerable: usize,
    admitted_queries: usize,
    admitted_answerable: usize,
    query_rejected: usize,
    internal_available: usize,
    menu_available: usize,
    fit: usize,
    discovery: usize,
    selection: usize,
    packing: usize,
    context_cannot_fit: usize,
    affordable_semantic_residual: usize,
    metadata_only_rescue: usize,
    qps: ArmCounts,
    bm25f: ArmCounts,
    runtime_rules: ArmCounts,
    development_rules_diagnostic_only: ArmCounts,
}

#[derive(Default, Serialize)]
struct ArmCounts {
    complete: usize,
    sufficient_claims: usize,
    false_sufficiency: usize,
}

impl ArmCounts {
    fn observe(&mut self, arm: &Arm) {
        self.complete += usize::from(arm.complete);
        self.sufficient_claims += usize::from(arm.sufficient_claim);
        self.false_sufficiency += usize::from(arm.false_sufficiency);
    }
}

impl Counts {
    fn observe_rejected(&mut self, outcome: Outcome) {
        self.queries += 1;
        self.answerable += usize::from(outcome != Outcome::Insufficient);
        self.query_rejected += 1;
    }

    fn observe(&mut self, d: &Depth) {
        self.queries += 1;
        self.admitted_queries += 1;
        let answerable = usize::from(d.runtime_rules.class != Failure::InsufficientInSnapshot);
        self.answerable += answerable;
        self.admitted_answerable += answerable;
        self.internal_available += usize::from(d.witness_set_in_internal_pool);
        self.menu_available += usize::from(d.witness_set_in_returned_menu);
        self.fit += usize::from(d.fits_budget);
        self.discovery += usize::from(d.runtime_rules.class == Failure::Discovery);
        self.selection += usize::from(d.runtime_rules.class == Failure::Selection);
        self.packing += usize::from(d.runtime_rules.class == Failure::Packing);
        self.context_cannot_fit += usize::from(d.runtime_rules.class == Failure::ContextCannotFit);
        self.affordable_semantic_residual += usize::from(d.affordable_semantic_residual);
        self.metadata_only_rescue += usize::from(d.metadata_only_rescue);
        self.qps.observe(&d.qps);
        self.bm25f.observe(&d.bm25f);
        self.runtime_rules.observe(&d.runtime_rules);
        self.development_rules_diagnostic_only
            .observe(&d.development_rules_diagnostic_only);
    }
}

#[derive(Default, Serialize)]
struct FamilyCounts {
    total: usize,
    with_answerable: usize,
    with_admitted: usize,
    with_admitted_answerable: usize,
    with_query_rejected: usize,
    with_insufficient: usize,
    with_discovery: usize,
    with_packing_or_unfit: usize,
    with_affordable_semantic_residual: usize,
}

#[derive(Default)]
struct FamilyTally<'a> {
    total: HashSet<&'a str>,
    answerable: HashSet<&'a str>,
    admitted: HashSet<&'a str>,
    admitted_answerable: HashSet<&'a str>,
    query_rejected: HashSet<&'a str>,
    insufficient: HashSet<&'a str>,
    discovery: HashSet<&'a str>,
    packing_or_unfit: HashSet<&'a str>,
    affordable_semantic_residual: HashSet<&'a str>,
}

impl<'a> FamilyTally<'a> {
    fn observe(&mut self, family: &'a str, outcome: Outcome, primary: Option<&Depth>) {
        self.total.insert(family);
        if outcome == Outcome::Insufficient {
            self.insufficient.insert(family);
        } else {
            self.answerable.insert(family);
        }
        let Some(primary) = primary else {
            self.query_rejected.insert(family);
            return;
        };
        self.admitted.insert(family);
        if outcome != Outcome::Insufficient {
            self.admitted_answerable.insert(family);
        }
        match primary.runtime_rules.class {
            Failure::Discovery => {
                self.discovery.insert(family);
            }
            Failure::Packing | Failure::ContextCannotFit => {
                self.packing_or_unfit.insert(family);
            }
            _ => {}
        }
        if primary.affordable_semantic_residual {
            self.affordable_semantic_residual.insert(family);
        }
    }

    fn counts(&self) -> FamilyCounts {
        FamilyCounts {
            total: self.total.len(),
            with_answerable: self.answerable.len(),
            with_admitted: self.admitted.len(),
            with_admitted_answerable: self.admitted_answerable.len(),
            with_query_rejected: self.query_rejected.len(),
            with_insufficient: self.insufficient.len(),
            with_discovery: self.discovery.len(),
            with_packing_or_unfit: self.packing_or_unfit.len(),
            with_affordable_semantic_residual: self.affordable_semantic_residual.len(),
        }
    }
}

#[derive(Serialize)]
pub struct Receipt<'a> {
    contract: &'static str,
    kind: Kind,
    snapshot: &'a str,
    workload_blake3: String,
    witnesses_blake3: String,
    authorization_ref: Option<&'a str>,
    adjudication_ref: &'a str,
    primary_depth: usize,
    candidate_cap: usize,
    maximum_query_groups: usize,
    item_budget: usize,
    byte_budget: usize,
    shortlist_cap: usize,
    decision: &'static str,
    decision_reason: &'static str,
    primary_family_counts: FamilyCounts,
    counts_by_depth: BTreeMap<usize, Counts>,
    primary_counts_by_shape: BTreeMap<Shape, Counts>,
    witness_and_foil_provenance: BTreeMap<u64, Provenance<'a>>,
    cases: Vec<Case<'a>>,
}

type Corpus<'a> = HashMap<u64, &'a Passage>;

fn availability(j: &Judgment, ids: &[u64]) -> bool {
    j.alternatives
        .iter()
        .any(|alt| alt.iter().all(|w| ids.contains(&w.passage_id)))
}

fn minimum_bytes(
    j: &Judgment,
    menu: &[u64],
    corpus: &Corpus<'_>,
    max_items: usize,
) -> Option<usize> {
    j.alternatives
        .iter()
        .filter_map(|alt| {
            let mut requirements = HashMap::with_capacity(alt.len());
            for w in alt {
                if !menu.contains(&w.passage_id) {
                    return None;
                }
                *requirements.entry(w.passage_id).or_insert(false) |= w.requires_attachment;
            }
            if requirements.len() > max_items {
                return None;
            }
            Some(
                requirements
                    .into_iter()
                    .fold(0usize, |sum, (id, attached)| {
                        let p = corpus[&id];
                        sum.saturating_add(p.text.len())
                            .saturating_add(if attached { p.attachment_bytes } else { 0 })
                    }),
            )
        })
        .min()
}

fn compare(hint: Option<&str>, actual: Option<&str>) -> i8 {
    match (hint, actual) {
        (Some(a), Some(b)) if a == b => 1,
        (Some(_), Some(_)) => -1,
        _ => 0,
    }
}

fn compatible(q: &Query, p: &Passage, development: bool) -> [i8; 4] {
    let entities = if development && p.runtime.entities.is_empty() {
        &p.development.entities
    } else {
        &p.runtime.entities
    };
    let validity = p.runtime.validity.as_ref().or_else(|| {
        if development {
            p.development.validity.as_ref()
        } else {
            None
        }
    });
    let entity = match q.hints.entity.as_ref() {
        Some(id) if entities.contains(id) => 1,
        Some(_) if !entities.is_empty() => -1,
        _ => 0,
    };
    let time = match (q.hints.as_of_ms, validity) {
        (Some(t), Some(v)) if t >= v.from_ms && v.to_ms.is_none_or(|end| t < end) => 1,
        (Some(_), Some(_)) => -1,
        _ => 0,
    };
    [
        entity,
        compare(q.hints.source.as_deref(), Some(&p.locator.source)),
        compare(q.hints.session.as_deref(), p.locator.session.as_deref()),
        time,
    ]
}

fn arm(
    order: &[u64],
    j: &Judgment,
    q: &Query,
    corpus: &Corpus<'_>,
    w: &Workload,
    available: bool,
    fits: bool,
) -> Arm {
    let selected = &order[..order.len().min(w.item_budget)];
    let mut remaining = w.byte_budget;
    let mut packed_text = Vec::with_capacity(selected.len());
    let mut packed_attachments = Vec::new();
    // Shared text-first proxy records the nominal prefix for attribution, then
    // packs whole text (with backfill) before indivisible evidence attachments.
    for &id in order {
        if let Some(rest) = remaining.checked_sub(corpus[&id].text.len()) {
            remaining = rest;
            packed_text.push(id);
            if packed_text.len() == w.item_budget {
                break;
            }
        }
    }
    for &id in &packed_text {
        let cost = corpus[&id].attachment_bytes;
        if cost > 0 {
            if let Some(rest) = remaining.checked_sub(cost) {
                remaining = rest;
                packed_attachments.push(id);
            }
        }
    }
    let complete = j.alternatives.iter().any(|set| {
        set.iter().all(|span| {
            packed_text.contains(&span.passage_id)
                && (!span.requires_attachment || packed_attachments.contains(&span.passage_id))
        })
    });
    // Shared, conservative diagnostic offer policy. A matching entity/time
    // attachment is not a claim of truth or equivalent to a gold witness.
    let sufficient_claim = q.shape == Shape::SingleState
        && q.hints.entity.is_some()
        && q.hints.as_of_ms.is_some()
        && packed_attachments.iter().any(|id| {
            let [entity, source, session, time] = compatible(q, corpus[id], false);
            entity == 1
                && time == 1
                && (q.hints.source.is_none() || source == 1)
                && (q.hints.session.is_none() || session == 1)
        });
    let class = if j.outcome == Outcome::Insufficient {
        Failure::InsufficientInSnapshot
    } else if complete {
        Failure::Complete
    } else if !available {
        Failure::Discovery
    } else if !fits {
        Failure::ContextCannotFit
    } else if !availability(j, selected) && !availability(j, &packed_text) {
        Failure::Selection
    } else {
        Failure::Packing
    };
    Arm {
        order: order.to_vec(),
        selected: selected.to_vec(),
        packed_text,
        packed_attachments,
        used_bytes: w.byte_budget - remaining,
        complete,
        sufficient_claim,
        false_sufficiency: sufficient_claim && !complete,
        class,
    }
}

fn shortlist(cap: usize, orders: [&[u64]; 3]) -> Vec<u64> {
    let mut result = Vec::with_capacity(cap);
    for rank in 0..orders[0].len() {
        for order in orders {
            let id = order[rank];
            if !result.contains(&id) {
                result.push(id);
            }
            if result.len() == cap {
                return result;
            }
        }
    }
    result
}

fn depth(
    w: &Workload,
    q: &Query,
    gold: &Judgment,
    corpus: &Corpus<'_>,
    requested_depth: usize,
    pool: &[SearchHit],
    menu: &[SearchHit],
) -> Depth {
    let internal_pool: Vec<_> = pool.iter().map(|h| h.external_id).collect();
    let returned_menu: Vec<_> = menu.iter().map(|h| h.external_id).collect();
    let mut lexical: Vec<_> = menu.iter().collect();
    lexical.sort_unstable_by(|a, b| {
        b.lexical_score
            .total_cmp(&a.lexical_score)
            .then_with(|| a.external_id.cmp(&b.external_id))
    });
    let bm25f: Vec<_> = lexical.iter().map(|h| h.external_id).collect();
    let rules = |development| {
        let mut ranked: Vec<_> = bm25f
            .iter()
            .enumerate()
            .map(|(rank, &id)| (Reverse(compatible(q, corpus[&id], development)), rank, id))
            .collect();
        ranked.sort_unstable();
        ranked.into_iter().map(|(_, _, id)| id).collect::<Vec<_>>()
    };
    let runtime = rules(false);
    let development = rules(true);
    let witness_set_in_internal_pool = availability(gold, &internal_pool);
    let witness_set_in_returned_menu = availability(gold, &returned_menu);
    let minimum_bytes_at_item_budget = minimum_bytes(gold, &returned_menu, corpus, w.item_budget);
    let fits_budget = minimum_bytes_at_item_budget.is_some_and(|b| b <= w.byte_budget);
    let evaluate_arm = |order| {
        arm(
            order,
            gold,
            q,
            corpus,
            w,
            witness_set_in_returned_menu,
            fits_budget,
        )
    };
    let qps = evaluate_arm(&returned_menu);
    let bm25f_arm = evaluate_arm(&bm25f);
    let runtime_rules = evaluate_arm(&runtime);
    let development_rules_diagnostic_only = evaluate_arm(&development);
    let metadata_only_rescue =
        !runtime_rules.complete && development_rules_diagnostic_only.complete;
    let resolver_shortlist = shortlist(w.shortlist_cap, [&runtime, &bm25f, &returned_menu]);
    let affordable_semantic_residual = runtime_rules.class == Failure::Selection
        && !bm25f_arm.complete
        && !qps.complete
        && !metadata_only_rescue
        && minimum_bytes(gold, &resolver_shortlist, corpus, w.item_budget)
            .is_some_and(|b| b <= w.byte_budget)
        && gold.semantic_foils.iter().any(|foil| {
            runtime_rules.packed_text.contains(&foil.passage_id)
                && resolver_shortlist.contains(&foil.passage_id)
        });
    Depth {
        requested_depth,
        internal_pool,
        returned_menu,
        witness_set_in_internal_pool,
        witness_set_in_returned_menu,
        minimum_bytes_at_item_budget,
        fits_budget,
        qps,
        bm25f: bm25f_arm,
        runtime_rules,
        development_rules_diagnostic_only,
        resolver_shortlist,
        metadata_only_rescue,
        affordable_semantic_residual,
    }
}

fn decision(kind: Kind, f: &FamilyCounts, c: &Counts) -> (&'static str, &'static str) {
    if kind == Kind::Fixture {
        return (
            "INSUFFICIENT_EVIDENCE",
            "synthetic fixtures cannot support product decisions",
        );
    }
    if f.with_admitted < MIN_FAMILIES || f.with_admitted_answerable < 10 {
        return (
            "INSUFFICIENT_EVIDENCE",
            "engineering screen requires 20 admitted distinct family IDs including 10 admitted families with judged witnesses",
        );
    }
    let discovery = f.with_discovery;
    let packing = f.with_packing_or_unfit;
    let residual = f.with_affordable_semantic_residual;
    if discovery >= MIN_AFFECTED && discovery > packing.max(residual) {
        return (
            "DISCOVERY_FIRST",
            "missing witnesses dominate the primary-depth residual",
        );
    }
    if packing >= MIN_AFFECTED && packing > discovery.max(residual) {
        return (
            "PACKING_FIRST",
            "packing losses or unfit evidence dominate the primary-depth residual",
        );
    }
    if residual >= MIN_AFFECTED && residual > discovery.max(packing) {
        return ("ULTRABERT_SHADOW_PROTOTYPE", "explicitly judged semantic foils displace feasible witnesses within the capped shortlist");
    }
    if c.query_rejected == 0
        && c.runtime_rules.complete == c.answerable
        && c.runtime_rules.false_sufficiency == 0
        && f.with_insufficient >= MIN_AFFECTED
    {
        return (
            "CHEAP_METHOD_SUFFICIENT",
            "runtime rules delivered all witnessed sets with no observed false offers; screen only",
        );
    }
    (
        "INSUFFICIENT_EVIDENCE",
        "no dominant actionable residual or clean cheap-control result at the primary depth",
    )
}

pub fn evaluate<'a>(
    w: &'a Workload,
    gold: &'a Witnesses,
    workload_blake3: String,
    witnesses_blake3: String,
) -> Result<Receipt<'a>> {
    let judgments = validate(w, gold)?;
    let config = QpsConfig {
        maximum_candidate_pool: CAP,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new([FieldConfig::new("content", 1.0, 0.75, 0.0)], config)?;
    let mut passages: Vec<_> = w.passages.iter().collect();
    passages.sort_unstable_by_key(|p| p.id);
    let corpus: Corpus<'_> = passages.iter().map(|&p| (p.id, p)).collect();
    for p in passages {
        builder.insert(DocumentInput {
            external_id: p.id,
            fields: &[&p.text],
        })?;
    }
    let index = builder.build()?;
    let mut scratch =
        SearchScratch::with_document_capacity(corpus.len(), config.maximum_query_groups);
    let mut menu = Vec::with_capacity(CAP);
    let mut pool = Vec::with_capacity(CAP);
    let mut cases = Vec::with_capacity(w.queries.len());
    let mut counts_by_depth: BTreeMap<usize, Counts> = BTreeMap::new();
    let mut primary_counts_by_shape: BTreeMap<Shape, Counts> = BTreeMap::new();
    let mut provenance = BTreeMap::new();
    let mut families = FamilyTally::default();
    let primary_index = w
        .depths
        .binary_search(&w.primary_depth)
        .expect("validated primary depth");
    for q in &w.queries {
        let j = judgments[q.id.as_str()];
        for id in j
            .alternatives
            .iter()
            .flatten()
            .map(|s| s.passage_id)
            .chain(j.semantic_foils.iter().map(|f| f.passage_id))
        {
            let p = corpus[&id];
            provenance.entry(id).or_insert_with(|| Provenance {
                locator: &p.locator,
                end_byte: p.locator.start_byte + p.text.len() as u64,
                text_bytes: p.text.len(),
                attachment_bytes: p.attachment_bytes,
                runtime_validity: p.runtime.validity.as_ref(),
                development_validity: p.development.validity.as_ref(),
                runtime_temporal_provenance: p.runtime.temporal_provenance.as_ref(),
                development_temporal_provenance: p.development.temporal_provenance.as_ref(),
            });
        }
        let mut depths = Vec::with_capacity(w.depths.len());
        let mut admission = Admission::Admitted;
        for &k in &w.depths {
            if let Err(error) = index.search_into(&q.text, k, &mut scratch, &mut menu) {
                // QPS tokenizes and checks admission before using the requested
                // depth. Only a first-depth admission error is recoverable;
                // unexpected errors and evidence/serving divergence still fail closed.
                if let Some(reason) =
                    AdmissionRejection::from_search_error(&error).filter(|_| depths.is_empty())
                {
                    admission = Admission::QueryRejected { reason };
                    break;
                }
                return Err(error)
                    .with_context(|| format!("bounded search failed for {} at depth {k}", q.id));
            }
            index
                .search_evidence_into(&q.text, k, &mut scratch, &mut pool)
                .with_context(|| format!("evidence search failed for {} at depth {k}", q.id))?;
            ensure!(
                menu.len() <= k
                    && pool.len() <= CAP
                    && pool.len() >= menu.len()
                    && menu
                        .iter()
                        .zip(&pool)
                        .all(|(a, b)| a.external_id == b.external_id
                            && a.score.to_bits() == b.score.to_bits()),
                "candidate evidence path diverged from bounded QPS"
            );
            let d = depth(w, q, j, &corpus, k, &pool, &menu);
            counts_by_depth.entry(k).or_default().observe(&d);
            if k == w.primary_depth {
                primary_counts_by_shape
                    .entry(q.shape)
                    .or_default()
                    .observe(&d);
            }
            depths.push(d);
        }
        families.observe(&q.family, j.outcome, depths.get(primary_index));
        if admission != Admission::Admitted {
            for &k in &w.depths {
                counts_by_depth
                    .entry(k)
                    .or_default()
                    .observe_rejected(j.outcome);
            }
            primary_counts_by_shape
                .entry(q.shape)
                .or_default()
                .observe_rejected(j.outcome);
        }
        cases.push(Case {
            query_id: &q.id,
            family: &q.family,
            shape: q.shape,
            outcome: j.outcome,
            admission,
            witness_alternatives: &j.alternatives,
            semantic_foils: &j.semantic_foils,
            depths,
        });
    }
    let primary_family_counts = families.counts();
    let (decision, decision_reason) = decision(
        w.kind,
        &primary_family_counts,
        &counts_by_depth[&w.primary_depth],
    );
    Ok(Receipt {
        contract: "phoenix.qps.residual-map/v2",
        kind: w.kind,
        snapshot: &w.snapshot,
        workload_blake3,
        witnesses_blake3,
        authorization_ref: w.authorization_ref.as_deref(),
        adjudication_ref: &gold.adjudication_ref,
        primary_depth: w.primary_depth,
        candidate_cap: CAP,
        maximum_query_groups: config.maximum_query_groups,
        item_budget: w.item_budget,
        byte_budget: w.byte_budget,
        shortlist_cap: w.shortlist_cap,
        decision,
        decision_reason,
        primary_family_counts,
        counts_by_depth,
        primary_counts_by_shape,
        witness_and_foil_provenance: provenance,
        cases,
    })
}

#[cfg(test)]
#[path = "tests.rs"]
mod tests;
