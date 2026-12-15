//! Exploratory Witness-Set Hunter architectures (`A1`–`A7`, `WH_Menu32`, `WH_Full_Omega`).
//!
//! Operates strictly on inference-time inputs (`Workload.passages`, `Query.text`, `Query.shape`,
//! `Query.hints`) with zero access to `development` facts or evaluation-only annotations.

use std::cmp::Ordering;
use std::time::Instant;

use anyhow::Result;
use fabrique_runtime_00::model::WeightBundle;
use hashbrown::HashMap;
use phoenix_lexical_qps::{Expansion, QueryGroup, SearchHit, SearchScratch};

use crate::baselines::{compatible_facts, std_diagnostic_sufficient_claim};
use crate::eval::{pack_atomic, pack_std_proxy, IndexedWorkspace, QueryExecution};
use crate::relational::{
    assess_symbolic_role, compile_query_extended, extract_entity_candidates, extract_role_features,
    CompiledQueryInfo, FF09DirectProbe, LearnedRoleHead,
};
use crate::schema::{
    Passage, Query, Shape, Validity, BYTE_BUDGET, INTERNAL_POOL_CAP, ITEM_BUDGET, SHORTLIST_CAP,
};

#[derive(Clone, Debug)]
pub enum RoleModelMode {
    None,
    Symbolic,
    Learned(LearnedRoleHead),
    FF09Direct(Box<FF09DirectProbeSnapshot>),
}

#[derive(Clone, Debug)]
pub struct FF09DirectProbeSnapshot {
    pub bundle: WeightBundle,
    pub probe_bytes: usize,
}

#[derive(Clone, Debug)]
pub struct HunterConfig {
    pub id: String,
    pub description: String,
    pub use_atomic_pack: bool,
    pub prune_to_core: bool,
    pub use_obligation_qps: bool,
    pub use_temporal_authority: bool,
    pub role_mode: RoleModelMode,
    pub use_set_cover: bool,
    pub use_supersession_graph: bool,
    pub use_kleene_gate: bool,
    pub kleene_margin_tau: f64,
}

/// Converts `YYYY-MM-DD` to Unix epoch milliseconds at 00:00:00 UTC.
fn parse_ymd_ms(s: &str) -> Option<i64> {
    let b = s.as_bytes();
    if b.len() < 10 || b[4] != b'-' || b[7] != b'-' {
        return None;
    }
    let y: i64 = s[0..4].parse().ok()?;
    let m: i64 = s[5..7].parse().ok()?;
    let d: i64 = s[8..10].parse().ok()?;
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return None;
    }
    // Howard Hinnant days_from_civil
    let y_adj = y - if m <= 2 { 1 } else { 0 };
    let era = if y_adj >= 0 { y_adj } else { y_adj - 399 } / 400;
    let yoe = (y_adj - era * 400) as u64;
    let m_adj = (m + if m > 2 { -3 } else { 9 }) as u64;
    let doy = (153 * m_adj + 2) / 5 + (d as u64) - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + (doe as i64) - 719_468;
    Some(days * 86_400_000)
}

fn find_dates_ms(text: &str) -> Vec<(usize, i64)> {
    let b = text.as_bytes();
    let mut out = Vec::new();
    let mut i = 0usize;
    while i + 10 <= b.len() {
        if b[i..i + 4].iter().all(|c| c.is_ascii_digit())
            && b[i + 4] == b'-'
            && b[i + 5..i + 7].iter().all(|c| c.is_ascii_digit())
            && b[i + 7] == b'-'
            && b[i + 8..i + 10].iter().all(|c| c.is_ascii_digit())
        {
            if let Some(ms) = parse_ymd_ms(&text[i..i + 10]) {
                out.push((i, ms));
            }
            i += 10;
        } else {
            i += 1;
        }
    }
    out
}

/// Extracts structured code tokens (`POL-*`, `Cohort-*`, `Tier-*`, `ADR-*`, `CONF-*`) for graph & expansion.
fn extract_structural_codes(p: &Passage) -> Vec<String> {
    let mut codes = Vec::new();
    if let Some(tp) = &p.runtime.temporal_provenance {
        let r = tp.reference.trim();
        if r.starts_with("POL-")
            || r.starts_with("Cohort-")
            || r.starts_with("Tier-")
            || r.starts_with("ADR-")
            || r.starts_with("CONF-")
        {
            codes.push(r.to_string());
        }
    }
    for tok in extract_entity_candidates(&p.text) {
        if (tok.starts_with("POL-")
            || tok.starts_with("Cohort-")
            || tok.starts_with("Tier-")
            || tok.starts_with("ADR-"))
            && !codes.contains(&tok)
        {
            codes.push(tok);
        }
    }
    codes
}

#[derive(Clone, Debug)]
pub struct PassageProfile {
    pub id: u64,
    pub is_authoritative: bool,
    pub is_draft_or_chat: bool,
    pub is_negative_ruling: bool,
    pub is_affirmative_ruling: bool,
    pub is_cutover_notice: bool,
    pub is_superseded_or_expired: bool,
    pub inferred_validity: Option<Validity>,
    pub codes: Vec<String>,
    pub entities: Vec<String>,
}

fn infer_passage_profile(p: &Passage) -> PassageProfile {
    let src = p.locator.source.to_lowercase();
    let lower = p.text.to_lowercase();

    let draft_source = src.contains("/chat/")
        || src.contains("/drafts/")
        || src.contains("/audit/")
        || src.contains("/logs/");
    let draft_text = lower.contains("unratified")
        || lower.contains("draft proposal")
        || lower.contains("chat thread")
        || lower.contains("informal")
        || lower.contains("speculation")
        || lower.contains("observation log only")
        || lower.contains("not an enacted policy")
        || lower.contains("awaiting verification")
        || lower.contains("pending formal vote")
        || lower.contains("summary only")
        || lower.contains("candidate idea only");

    let auth_source = src.contains("/ledger/")
        || src.contains("/governance/")
        || src.contains("/registry/")
        || src.contains("/council-")
        || src.contains("/board-")
        || src.contains("/ops/exceptions/");
    let is_draft_or_chat = draft_source || draft_text;
    let is_authoritative = auth_source && !is_draft_or_chat;

    let is_superseded_or_expired = lower.contains("superseded")
        || lower.contains("expired")
        || lower.contains("no longer current")
        || lower.contains("prior ")
        || lower.contains("formerly ");

    let is_negative_ruling = lower.contains("denies")
        || lower.contains("prohibits")
        || lower.contains("rejected")
        || lower.contains("rejection")
        || lower.contains("forbids")
        || lower.contains("revokes")
        || lower.contains("explicit negative");

    let is_affirmative_ruling = !is_negative_ruling
        && !is_draft_or_chat
        && (lower.contains("requires")
            || lower.contains("enforces")
            || lower.contains("mandate")
            || lower.contains("enacted")
            || lower.contains("binding")
            || lower.contains("ratified"));

    let is_cutover_notice = (src.contains("/governance/") || lower.contains("ratification") || lower.contains("schedule decree"))
        && (lower.contains("effective")
            || lower.contains("cutover")
            || lower.contains("terminates")
            || lower.contains("supplants")
            || lower.contains("transition")
            || lower.contains("replaces"));

    // 4-clock validity extraction: runtime.validity first, else prose interval ONLY on authoritative docs.
    let inferred_validity = if p.runtime.validity.is_some() {
        p.runtime.validity.clone()
    } else if is_authoritative {
        let dates = find_dates_ms(&p.text);
        if dates.len() >= 2
            && (lower.contains("from ") && lower.contains(" until ")
                || lower.contains("valid window:"))
        {
            let from_ms = dates[0].1;
            let to_ms = dates[1].1;
            if to_ms > from_ms {
                Some(Validity {
                    from_ms,
                    to_ms: Some(to_ms),
                })
            } else {
                None
            }
        } else if !dates.is_empty()
            && !is_superseded_or_expired
            && (lower.contains("effective") || lower.contains("starting"))
        {
            Some(Validity {
                from_ms: dates[0].1,
                to_ms: None,
            })
        } else {
            None
        }
    } else {
        None
    };

    let mut entities = p.runtime.entities.clone();
    for e in extract_entity_candidates(&p.text) {
        if !entities.contains(&e) {
            entities.push(e);
        }
    }

    PassageProfile {
        id: p.id,
        is_authoritative,
        is_draft_or_chat,
        is_negative_ruling,
        is_affirmative_ruling,
        is_cutover_notice,
        is_superseded_or_expired,
        inferred_validity,
        codes: extract_structural_codes(p),
        entities,
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum EdgeKind {
    CodeRef,
    TemporalAdjacent,
    SameSource,
}

/// Corpus-wide CSR-style lineage & code-reference graph built purely from workload passages.
pub struct CorpusGraphIndex {
    pub profiles: HashMap<u64, PassageProfile>,
    pub code_to_passages: HashMap<String, Vec<u64>>,
    pub entity_to_passages: HashMap<String, Vec<u64>>,
    pub edges: HashMap<u64, Vec<(u64, EdgeKind)>>,
}

impl CorpusGraphIndex {
    pub fn build(passages: &[Passage]) -> Self {
        let mut profiles = HashMap::with_capacity(passages.len());
        let mut code_to_passages: HashMap<String, Vec<u64>> = HashMap::new();
        let mut entity_to_passages: HashMap<String, Vec<u64>> = HashMap::new();
        let mut source_to_passages: HashMap<String, Vec<u64>> = HashMap::new();

        for p in passages {
            let prof = infer_passage_profile(p);
            for c in &prof.codes {
                code_to_passages.entry(c.clone()).or_default().push(p.id);
            }
            for e in &prof.entities {
                if !e.starts_with("POL-") {
                    entity_to_passages.entry(e.clone()).or_default().push(p.id);
                }
            }
            if prof.is_authoritative {
                source_to_passages
                    .entry(p.locator.source.clone())
                    .or_default()
                    .push(p.id);
            }
            profiles.insert(p.id, prof);
        }

        let mut edges: HashMap<u64, Vec<(u64, EdgeKind)>> = HashMap::with_capacity(passages.len());
        let mut add_edge = |a: u64, b: u64, kind: EdgeKind| {
            if a == b {
                return;
            }
            let ea = edges.entry(a).or_default();
            if !ea.iter().any(|&(nb, _)| nb == b) {
                ea.push((b, kind));
            }
        };

        for ids in code_to_passages.values() {
            if ids.len() <= 16 {
                for &a in ids {
                    for &b in ids {
                        add_edge(a, b, EdgeKind::CodeRef);
                    }
                }
            }
        }
        for ids in source_to_passages.values() {
            if ids.len() <= 12 {
                for &a in ids {
                    for &b in ids {
                        add_edge(a, b, EdgeKind::SameSource);
                    }
                }
            }
        }
        // Contiguous temporal boundary edges within the same entity
        for ids in entity_to_passages.values() {
            if ids.len() <= 24 {
                for &a in ids {
                    let Some(va) = &profiles[&a].inferred_validity else {
                        continue;
                    };
                    if let Some(end_a) = va.to_ms {
                        for &b in ids {
                            if let Some(vb) = &profiles[&b].inferred_validity {
                                if vb.from_ms == end_a {
                                    add_edge(a, b, EdgeKind::TemporalAdjacent);
                                    add_edge(b, a, EdgeKind::TemporalAdjacent);
                                }
                            }
                        }
                    }
                }
            }
        }

        Self {
            profiles,
            code_to_passages,
            entity_to_passages,
            edges,
        }
    }
}

fn contains_whole_entity(text: &str, ent: &str) -> bool {
    let tb = text.as_bytes();
    let eb = ent.as_bytes();
    if eb.is_empty() || tb.len() < eb.len() {
        return false;
    }
    let mut i = 0;
    while i + eb.len() <= tb.len() {
        if &tb[i..i + eb.len()] == eb {
            let left_ok = i == 0 || !(tb[i - 1].is_ascii_alphanumeric() || tb[i - 1] == b'-');
            let right_ok = i + eb.len() == tb.len()
                || !(tb[i + eb.len()].is_ascii_alphanumeric() || tb[i + eb.len()] == b'-');
            if left_ok && right_ok {
                return true;
            }
        }
        i += 1;
    }
    false
}

fn check_validity_at(v: &Validity, t: i64) -> bool {
    t >= v.from_ms && v.to_ms.is_none_or(|end| t < end)
}

#[derive(Clone, Debug)]
struct CandidateEval {
    id: u64,
    lexical_score: f64,
    rrf_score: f64,
    auth_temp_score: f64,
    combined_score: f64,
    subj_exact: bool,
    obj_exact: bool,
    sibling_only: bool,
    valid_match: i8, // +1 match, 0 unknown, -1 mismatch
    is_authoritative: bool,
    is_draft: bool,
    is_negative_ruling: bool,
    is_affirmative_ruling: bool,
    is_cutover: bool,
    is_prior_bounded: bool,
    is_open_replacement: bool,
    is_foil_risk: bool,
    codes: Vec<String>,
    source: String,
    byte_cost: usize,
}

fn build_subqueries(
    q: &Query,
    cq: &CompiledQueryInfo,
) -> Vec<(String, f64)> {
    let mut subs = Vec::new();
    // Primary normalized query
    subs.push((cq.normalized_question.clone(), 1.0));
    if cq.normalized_question != q.text {
        subs.push((q.text.clone(), 0.7));
    }
    // Entity-focused sub-query
    if let Some(subj) = &cq.target_subj {
        if let Some(obj) = &cq.target_obj {
            subs.push((format!("{subj} {obj}"), 0.85));
        } else {
            subs.push((format!("{subj} policy rule enacted"), 0.80));
        }
    }
    match q.shape {
        Shape::Transition => {
            if let Some(subj) = &cq.target_subj {
                subs.push((format!("{subj} prior formerly superseded replaces"), 0.75));
                subs.push(("schedule decree ratification cutover effective terminates directive".to_string(), 0.85));
            }
        }
        Shape::Conflict => {
            if let Some(subj) = &cq.target_subj {
                subs.push((format!("{subj} requires mandate directive prohibits"), 0.85));
            }
        }
        Shape::Other => {
            if let Some(subj) = &cq.target_subj {
                subs.push((format!("{subj} cohort belongs assigned tier"), 0.90));
                subs.push(("cohort assigned tier dispatch failover".to_string(), 0.85));
            }
        }
        Shape::SingleState => {
            if cq.is_negated {
                if let Some(subj) = &cq.target_subj {
                    subs.push((format!("{subj} denies prohibits rejected revocation"), 0.85));
                }
            }
        }
    }
    subs
}

type DiscoveryResult = (Vec<u64>, Vec<u64>, HashMap<u64, (f64, f64, f64)>, usize);

/// Executes QPS Group/Multi-Query discovery + optional graph expansion, strictly bounded to `depth`.
#[allow(clippy::too_many_arguments)]
fn discover_menu(
    ws: &IndexedWorkspace<'_>,
    graph: &CorpusGraphIndex,
    q: &Query,
    cq: &CompiledQueryInfo,
    depth: usize,
    use_obligation_qps: bool,
    use_graph: bool,
    use_temporal_auth: bool,
    scratch: &mut SearchScratch,
    hits_buf: &mut Vec<SearchHit>,
) -> Result<DiscoveryResult> {
    // Base QPS search for internal pool and baseline menu
    let mut pool_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
    ws.index
        .search_evidence_into(&q.text, depth, scratch, &mut pool_hits)?;
    let internal_pool: Vec<u64> = pool_hits.iter().map(|h| h.external_id).collect();

    if !use_obligation_qps && !use_graph {
        let menu_hits = &pool_hits[..pool_hits.len().min(depth)];
        let menu: Vec<u64> = menu_hits.iter().map(|h| h.external_id).collect();
        let mut scores = HashMap::with_capacity(menu.len());
        for (rank, h) in menu_hits.iter().enumerate() {
            scores.insert(
                h.external_id,
                (h.score as f64, h.lexical_score as f64, 1.0 / (6.0 + rank as f64)),
            );
        }
        return Ok((internal_pool, menu, scores, 0));
    }

    let mut rrf_scores: HashMap<u64, f64> = HashMap::new();
    let mut qps_scores: HashMap<u64, f64> = HashMap::new();
    let mut lex_scores: HashMap<u64, f64> = HashMap::new();
    let mut extra_calls = 0usize;

    // Seed with primary QPS results (authoritative-aware RRF fusion when enabled)
    for (rank, h) in pool_hits.iter().take(64).enumerate() {
        let prof = &graph.profiles[&h.external_id];
        let auth_mult = if !use_temporal_auth {
            1.0
        } else if prof.is_authoritative {
            1.35
        } else if prof.is_draft_or_chat {
            0.65
        } else {
            1.0
        };
        *rrf_scores.entry(h.external_id).or_insert(0.0) += auth_mult / (6.0 + rank as f64);
        qps_scores.insert(h.external_id, h.score as f64);
        lex_scores.insert(h.external_id, h.lexical_score as f64);
    }

    if use_obligation_qps {
        let subqueries = build_subqueries(q, cq);
        for (sq, weight) in subqueries.iter().skip(1) {
            extra_calls += 1;
            if ws.index.search_into(sq, 24, scratch, hits_buf).is_ok() {
                for (rank, h) in hits_buf.iter().enumerate() {
                    let prof = &graph.profiles[&h.external_id];
                    let auth_mult = if !use_temporal_auth {
                        1.0
                    } else if prof.is_authoritative {
                        1.30
                    } else if prof.is_draft_or_chat {
                        0.65
                    } else {
                        1.0
                    };
                    *rrf_scores.entry(h.external_id).or_insert(0.0) +=
                        (*weight * auth_mult) / (6.0 + rank as f64);
                    qps_scores
                        .entry(h.external_id)
                        .and_modify(|v| *v = v.max(h.score as f64))
                        .or_insert(h.score as f64);
                    lex_scores
                        .entry(h.external_id)
                        .and_modify(|v| *v = v.max(h.lexical_score as f64))
                        .or_insert(h.lexical_score as f64);
                }
            }
        }

        // Dynamic bridge-code query using QpsIndex::search_groups_into!
        // Extracts structural codes (POL-*, Cohort-*, Tier-*) from top QPS authoritative seeds and fires a single multi-group OR-friendly QPS query!
        let mut bridge_terms: Vec<String> = Vec::new();
        for h in pool_hits.iter().take(16) {
            let prof = &graph.profiles[&h.external_id];
            if prof.is_authoritative {
                for code in &prof.codes {
                    let lower_code = code.to_lowercase();
                    // Only single alphanumeric/underscore tokens work in QpsIndex::search_groups_into;
                    // split hyphenated codes into unique parts or search via text query!
                    for part in lower_code.split('-') {
                        if part.len() >= 2
                            && part != "pol"
                            && part != "cohort"
                            && part != "tier"
                            && part != "adr"
                            && part != "conf"
                            && !bridge_terms.contains(&part.to_string())
                        {
                            bridge_terms.push(part.to_string());
                        }
                    }
                }
            }
        }
        if !bridge_terms.is_empty() {
            // Issue targeted group query over up to 4 bridge tokens (with a quality expansion cue)
            let mut group_terms: Vec<String> = bridge_terms.into_iter().take(4).collect();
            let mut exps_storage: Vec<[Expansion<'_>; 1]> = Vec::new();
            for t in &group_terms {
                exps_storage.push([Expansion {
                    term: t.as_str(),
                    quality: 1.0,
                }]);
            }
            let groups: Vec<QueryGroup<'_>> = exps_storage
                .iter()
                .map(|arr| QueryGroup { expansions: arr })
                .collect();
            extra_calls += 1;
            if ws
                .index
                .search_groups_into(&groups, 24, scratch, hits_buf)
                .is_ok()
            {
                for (rank, h) in hits_buf.iter().enumerate() {
                    let prof = &graph.profiles[&h.external_id];
                    let auth_mult = if !use_temporal_auth {
                        1.0
                    } else if prof.is_authoritative {
                        1.45
                    } else {
                        0.70
                    };
                    *rrf_scores.entry(h.external_id).or_insert(0.0) +=
                        (1.15 * auth_mult) / (5.0 + rank as f64);
                    qps_scores.entry(h.external_id).or_insert(h.score as f64);
                    lex_scores.entry(h.external_id).or_insert(h.lexical_score as f64);
                }
            }
            group_terms.clear();
        }
    }

    if use_graph {
        // 2-hop obligation-guided expansion from top authoritative seed passages in `rrf_scores`
        let mut seeds: Vec<(u64, f64)> = rrf_scores.iter().map(|(&id, &s)| (id, s)).collect();
        seeds.sort_unstable_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        let top_seeds: Vec<u64> = seeds
            .into_iter()
            .filter(|(id, _)| {
                let p = ws.corpus[id];
                let prof = &graph.profiles[id];
                let ent_ok = cq
                    .target_subj
                    .as_ref()
                    .is_none_or(|e| contains_whole_entity(&p.text, e));
                prof.is_authoritative && ent_ok
            })
            .take(6)
            .map(|(id, _)| id)
            .collect();

        let mut hop1 = Vec::new();
        for sid in top_seeds {
            if let Some(nbs) = graph.edges.get(&sid) {
                for &(nb, kind) in nbs {
                    let prof = &graph.profiles[&nb];
                    if !prof.is_authoritative {
                        continue;
                    }
                    let bonus = match kind {
                        EdgeKind::CodeRef => 0.16,
                        EdgeKind::TemporalAdjacent => 0.13,
                        EdgeKind::SameSource => 0.04,
                    };
                    *rrf_scores.entry(nb).or_insert(0.0) += bonus;
                    qps_scores.entry(nb).or_insert(0.0);
                    lex_scores.entry(nb).or_insert(0.0);
                    if kind == EdgeKind::CodeRef {
                        hop1.push(nb);
                    }
                }
            }
        }
        // Hop 2 (for 3-leg synthesis Entity -> Cohort -> Tier -> Target!)
        for h1 in hop1 {
            if let Some(nbs) = graph.edges.get(&h1) {
                for &(nb, kind) in nbs {
                    if kind == EdgeKind::CodeRef && graph.profiles[&nb].is_authoritative {
                        *rrf_scores.entry(nb).or_insert(0.0) += 0.12;
                        qps_scores.entry(nb).or_insert(0.0);
                        lex_scores.entry(nb).or_insert(0.0);
                    }
                }
            }
        }
    }

    let mut ranked: Vec<(u64, f64)> = rrf_scores.iter().map(|(&id, &s)| (id, s)).collect();
    ranked.sort_unstable_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    let menu: Vec<u64> = ranked.into_iter().take(depth).map(|(id, _)| id).collect();
    let mut scores = HashMap::with_capacity(menu.len());
    for &id in &menu {
        scores.insert(
            id,
            (
                *qps_scores.get(&id).unwrap_or(&0.0),
                *lex_scores.get(&id).unwrap_or(&0.0),
                *rrf_scores.get(&id).unwrap_or(&0.0),
            ),
        );
    }

    Ok((internal_pool, menu, scores, extra_calls))
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
enum ObligationSlot {
    PrimaryClaim,
    NegationWitness,
    TransitionPrior,
    TransitionReplacement,
    TransitionCutover,
    ConflictAffirmative,
    ConflictNegative,
    SynthesisLeg1Anchor,
    SynthesisLeg2Bridge,
    SynthesisLeg3Terminal,
}

#[allow(clippy::too_many_arguments)]
fn evaluate_candidate(
    cfg: &HunterConfig,
    q: &Query,
    cq: &CompiledQueryInfo,
    p: &Passage,
    prof: &PassageProfile,
    _qps_score: f64,
    lex_score: f64,
    rrf_score: f64,
) -> CandidateEval {
    let subj_exact = cq
        .target_subj
        .as_deref()
        .is_some_and(|e| contains_whole_entity(&p.text, e) || prof.entities.contains(&e.to_string()));
    let obj_exact = cq
        .target_obj
        .as_deref()
        .is_some_and(|e| contains_whole_entity(&p.text, e) || prof.entities.contains(&e.to_string()));

    // Check if passage mentions a sibling entity (e.g. `Drift-Prime-1x`) instead of target `Drift-Prime-1`
    let sibling_only = if let Some(subj) = &cq.target_subj {
        !subj_exact
            && prof
                .entities
                .iter()
                .any(|e| e.starts_with(subj.as_str()) && e != subj)
    } else {
        false
    };

    let as_of_ms = q.hints.as_of_ms.or_else(|| {
        if q.shape == Shape::SingleState {
            find_dates_ms(&q.text).first().map(|d| d.1)
        } else {
            None
        }
    });

    let eff_validity = if cfg.use_temporal_authority {
        &prof.inferred_validity
    } else {
        &p.runtime.validity
    };
    let valid_match = match (as_of_ms, eff_validity) {
        (Some(t), Some(v)) if check_validity_at(v, t) => 1,
        (Some(_), Some(_)) => -1,
        _ => 0,
    };
    let eff_auth = if cfg.use_temporal_authority {
        prof.is_authoritative
    } else {
        true
    };
    let eff_draft = if cfg.use_temporal_authority {
        prof.is_draft_or_chat
    } else {
        false
    };

    let auth_temp_score = if cfg.use_temporal_authority {
        let mut s = 0.0;
        if prof.is_authoritative {
            s += 2.5;
        } else if prof.is_draft_or_chat {
            s -= 3.2;
        }
        if subj_exact {
            s += 1.6;
        } else if sibling_only {
            s -= 3.5;
        }
        if obj_exact {
            s += 0.6;
        }
        if let Some(t) = as_of_ms {
            match valid_match {
                1 => s += 2.8,
                -1 => s -= 3.4,
                _ => {
                    if prof.is_superseded_or_expired {
                        s -= 2.5;
                    }
                }
            }
            // Do NOT reward recent observed_at_ms when validity is unknown/draft!
            if let Some(tp) = &p.runtime.temporal_provenance {
                if let Some(obs) = tp.observed_at_ms {
                    if obs > t && valid_match != 1 && prof.is_draft_or_chat {
                        s -= 0.5;
                    }
                }
            }
        }
        s
    } else {
        let [ent, src, sess, tm] = compatible_facts(q, p, false);
        (ent as f64) * 1.5 + (src as f64) * 0.5 + (sess as f64) * 0.5 + (tm as f64) * 1.8
    };

    let sym = assess_symbolic_role(cq, p);
    let role_score = match &cfg.role_mode {
        RoleModelMode::None => 0.0,
        RoleModelMode::Symbolic => sym.score,
        RoleModelMode::Learned(head) => head.score(extract_role_features(cq, p)),
        RoleModelMode::FF09Direct(snap) => {
            let probe = FF09DirectProbe {
                bundle_loaded: true,
                bundle_bytes: snap.probe_bytes,
                voice_bias_norm: 0.0,
            };
            // Centered logit from FF09 without LFM3 representations (diagnostic transfer test)
            (probe.score_candidate_without_lfm3(&snap.bundle, cq, p) - 0.5) * 4.0
        }
    };

    let is_prior_bounded = prof
        .inferred_validity
        .as_ref()
        .is_some_and(|v| v.to_ms.is_some())
        || p.text.to_lowercase().contains("prior ")
        || p.text.to_lowercase().contains("baseline");

    let is_open_replacement = prof
        .inferred_validity
        .as_ref()
        .is_some_and(|v| v.to_ms.is_none())
        && (p.text.to_lowercase().contains("replaces")
            || p.text.to_lowercase().contains("replacement")
            || p.text.to_lowercase().contains("updated "));

    let is_foil_risk = sibling_only
        || eff_draft
        || (as_of_ms.is_some() && valid_match == -1)
        || (matches!(cfg.role_mode, RoleModelMode::Symbolic | RoleModelMode::Learned(_))
            && (sym.reversed_role_flag || sym.bystander_flag || sym.wrong_relation_flag));

    let combined_score = rrf_score * 3.0 + lex_score * 0.08 + auth_temp_score + role_score;

    CandidateEval {
        id: p.id,
        lexical_score: lex_score,
        rrf_score,
        auth_temp_score,
        combined_score,
        subj_exact,
        obj_exact,
        sibling_only,
        valid_match,
        is_authoritative: eff_auth,
        is_draft: eff_draft,
        is_negative_ruling: prof.is_negative_ruling,
        is_affirmative_ruling: prof.is_affirmative_ruling,
        is_cutover: prof.is_cutover_notice,
        is_prior_bounded,
        is_open_replacement,
        is_foil_risk,
        codes: prof.codes.clone(),
        source: p.locator.source.clone(),
        byte_cost: p.text.len() + p.attachment_bytes,
    }
}

fn candidate_covers_obligation(
    c: &CandidateEval,
    slot: ObligationSlot,
    chosen: &[&CandidateEval],
    cq: &CompiledQueryInfo,
) -> f64 {
    if c.is_draft || c.sibling_only {
        return 0.0;
    }
    match slot {
        ObligationSlot::PrimaryClaim => {
            if !c.is_authoritative || !c.subj_exact || c.valid_match == -1 || c.is_foil_risk {
                return 0.0;
            }
            if cq.target_obj.is_some() && !c.obj_exact {
                return 0.0;
            }
            1.0 + (c.combined_score.max(0.0) * 0.1)
        }
        ObligationSlot::NegationWitness => {
            if !c.is_authoritative || !c.subj_exact || !c.is_negative_ruling || c.valid_match == -1 {
                return 0.0;
            }
            1.2 + (c.combined_score.max(0.0) * 0.1)
        }
        ObligationSlot::TransitionPrior => {
            if c.is_authoritative && c.subj_exact && c.is_prior_bounded && !c.is_cutover {
                1.5
            } else {
                0.0
            }
        }
        ObligationSlot::TransitionReplacement => {
            if c.is_authoritative && c.subj_exact && c.is_open_replacement && !c.is_cutover {
                1.5
            } else {
                0.0
            }
        }
        ObligationSlot::TransitionCutover => {
            if c.is_authoritative && c.is_cutover {
                let shares_code = chosen
                    .iter()
                    .any(|prev| prev.codes.iter().any(|code| c.codes.contains(code)));
                if shares_code {
                    1.6
                } else {
                    0.0
                }
            } else {
                0.0
            }
        }
        ObligationSlot::ConflictAffirmative => {
            if c.is_authoritative && c.subj_exact && c.is_affirmative_ruling {
                1.5
            } else {
                0.0
            }
        }
        ObligationSlot::ConflictNegative => {
            if c.is_authoritative && c.subj_exact && c.is_negative_ruling {
                let distinct_src = !chosen.is_empty()
                    && chosen.iter().all(|prev| prev.source != c.source);
                if distinct_src {
                    1.6
                } else if chosen.is_empty() {
                    0.8
                } else {
                    0.0
                }
            } else {
                0.0
            }
        }
        ObligationSlot::SynthesisLeg1Anchor => {
            if c.is_authoritative
                && c.subj_exact
                && c.codes.iter().any(|code| code.starts_with("Cohort-"))
            {
                1.5
            } else {
                0.0
            }
        }
        ObligationSlot::SynthesisLeg2Bridge => {
            if c.is_authoritative
                && c.codes.iter().any(|code| code.starts_with("Cohort-"))
                && c.codes.iter().any(|code| code.starts_with("Tier-"))
            {
                let links_leg1 = chosen.iter().any(|prev| {
                    prev.codes
                        .iter()
                        .any(|code| code.starts_with("Cohort-") && c.codes.contains(code))
                });
                if links_leg1 {
                    1.4
                } else {
                    0.0
                }
            } else {
                0.0
            }
        }
        ObligationSlot::SynthesisLeg3Terminal => {
            if c.is_authoritative
                && !c.subj_exact
                && c.codes.iter().any(|code| code.starts_with("Tier-"))
                && !c.codes.iter().any(|code| code.starts_with("Cohort-"))
            {
                let links_leg2 = chosen.iter().any(|prev| {
                    prev.codes
                        .iter()
                        .any(|code| code.starts_with("Tier-") && c.codes.contains(code))
                });
                if links_leg2 {
                    1.3
                } else {
                    0.0
                }
            } else {
                0.0
            }
        }
    }
}

fn required_obligations(q: &Query, cq: &CompiledQueryInfo) -> Vec<ObligationSlot> {
    match q.shape {
        Shape::SingleState => {
            if cq.is_negated {
                vec![ObligationSlot::NegationWitness]
            } else {
                vec![ObligationSlot::PrimaryClaim]
            }
        }
        Shape::Transition => vec![
            ObligationSlot::TransitionPrior,
            ObligationSlot::TransitionReplacement,
            ObligationSlot::TransitionCutover,
        ],
        Shape::Conflict => vec![
            ObligationSlot::ConflictAffirmative,
            ObligationSlot::ConflictNegative,
        ],
        Shape::Other => vec![
            ObligationSlot::SynthesisLeg1Anchor,
            ObligationSlot::SynthesisLeg2Bridge,
            ObligationSlot::SynthesisLeg3Terminal,
        ],
    }
}

pub fn execute_hunter_query(
    cfg: &HunterConfig,
    ws: &IndexedWorkspace<'_>,
    graph: &CorpusGraphIndex,
    q: &Query,
    depth: usize,
    scratch: &mut SearchScratch,
    hits_buf: &mut Vec<SearchHit>,
) -> Result<QueryExecution> {
    let t_cand = Instant::now();
    let cq = compile_query_extended(q);
    let (internal_pool, returned_menu, scores, extra_calls) = discover_menu(
        ws,
        graph,
        q,
        &cq,
        depth,
        cfg.use_obligation_qps,
        cfg.use_supersession_graph,
        cfg.use_temporal_authority,
        scratch,
        hits_buf,
    )?;
    let cand_ns = t_cand.elapsed().as_nanos() as u64;

    let t_role = Instant::now();
    let mut cands: Vec<CandidateEval> = returned_menu
        .iter()
        .map(|&id| {
            let p = ws.corpus[&id];
            let prof = &graph.profiles[&id];
            let &(qs, ls, rrf) = scores.get(&id).unwrap_or(&(0.0, 0.0, 0.0));
            evaluate_candidate(cfg, q, &cq, p, prof, qs, ls, rrf)
        })
        .collect();
    let role_ns = t_role.elapsed().as_nanos() as u64;

    let t_solve = Instant::now();
    // Apply shortlist cap (12) for learned/FF09 neural role heads if configured, preserving
    // compatibility with the 12-item semantic resolver budget while letting cheap symbolic rules scan the menu.
    if matches!(
        cfg.role_mode,
        RoleModelMode::Learned(_) | RoleModelMode::FF09Direct(_)
    ) {
        cands.sort_unstable_by(|a, b| {
            let sa = a.rrf_score * 3.0 + a.lexical_score * 0.08 + a.auth_temp_score;
            let sb = b.rrf_score * 3.0 + b.lexical_score * 0.08 + b.auth_temp_score;
            sb.total_cmp(&sa).then_with(|| a.id.cmp(&b.id))
        });
        for c in cands.iter_mut().skip(SHORTLIST_CAP) {
            c.combined_score -= 1.0; // outside 12-item neural shortlist, rely only on cheap scores
        }
    }

    let obligations = required_obligations(q, &cq);
    let mut covered = vec![false; obligations.len()];
    let mut chosen_evals: Vec<usize> = Vec::new();
    let mut remaining_bytes = BYTE_BUDGET;

    if cfg.use_set_cover {
        // Greedy submodular set-cover over explicit query obligations within atomic byte budget.
        for _step in 0..ITEM_BUDGET {
            let chosen_refs: Vec<&CandidateEval> =
                chosen_evals.iter().map(|&idx| &cands[idx]).collect();
            let mut best: Option<(usize, f64)> = None;
            for (idx, c) in cands.iter().enumerate() {
                if chosen_evals.contains(&idx) || c.byte_cost > remaining_bytes {
                    continue;
                }
                let mut gain = 0.0;
                for (o_i, &slot) in obligations.iter().enumerate() {
                    if !covered[o_i] {
                        let cov = candidate_covers_obligation(c, slot, &chosen_refs, &cq);
                        gain += cov * 6.0;
                    }
                }
                if gain <= 0.0 {
                    continue;
                }
                let utility = (gain + c.combined_score * 0.35) / (c.byte_cost as f64 / 1024.0).max(0.5);
                if best.is_none_or(|(_, bu)| utility > bu) {
                    best = Some((idx, utility));
                }
            }
            if let Some((best_idx, _)) = best {
                let chosen_refs: Vec<&CandidateEval> =
                    chosen_evals.iter().map(|&idx| &cands[idx]).collect();
                for (o_i, &slot) in obligations.iter().enumerate() {
                    if !covered[o_i]
                        && candidate_covers_obligation(&cands[best_idx], slot, &chosen_refs, &cq)
                            > 0.5
                    {
                        covered[o_i] = true;
                    }
                }
                remaining_bytes -= cands[best_idx].byte_cost;
                chosen_evals.push(best_idx);
                if covered.iter().all(|&x| x) {
                    break;
                }
            } else {
                break;
            }
        }
    }

    // Sort remaining candidates by combined_score
    let mut rest: Vec<usize> = (0..cands.len())
        .filter(|i| !chosen_evals.contains(i))
        .collect();
    rest.sort_unstable_by(|&a, &b| {
        cands[b]
            .combined_score
            .total_cmp(&cands[a].combined_score)
            .then_with(|| cands[a].id.cmp(&cands[b].id))
    });

    let mut emitted_order: Vec<u64> = chosen_evals.iter().map(|&i| cands[i].id).collect();
    if cfg.prune_to_core {
        if !cfg.use_set_cover || chosen_evals.is_empty() {
            let max_pad = if cfg.use_set_cover { 4 } else { ITEM_BUDGET };
            for idx in rest {
                if emitted_order.len() >= max_pad {
                    break;
                }
                let c = &cands[idx];
                if c.byte_cost <= remaining_bytes {
                    remaining_bytes -= c.byte_cost;
                    emitted_order.push(c.id);
                }
            }
        }
        if emitted_order.is_empty() {
            // Ensure at least top-1 if menu wasn't empty
            if let Some(&first) = returned_menu.first() {
                emitted_order.push(first);
            }
        }
    } else {
        for idx in rest {
            emitted_order.push(cands[idx].id);
        }
    }
    let solver_ns = t_solve.elapsed().as_nanos() as u64;

    let t_pack = Instant::now();
    let packed = if cfg.use_atomic_pack {
        pack_atomic(&emitted_order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET)
    } else {
        pack_std_proxy(&emitted_order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET)
    };
    let pack_ns = t_pack.elapsed().as_nanos() as u64;

    // Sufficiency decision
    let sufficient_claim = if cfg.use_kleene_gate {
        let all_obligations_covered = covered.iter().all(|&x| x);
        let all_chosen_packed = !chosen_evals.is_empty()
            && chosen_evals.iter().all(|&idx| {
                let id = cands[idx].id;
                let p = ws.corpus[&id];
                packed.packed_text.contains(&id)
                    && (p.attachment_bytes == 0 || packed.packed_attachments.contains(&id))
            });

        // Margin check: ensure winning non-foil claims beat any competing foil in menu by >= kleene_margin_tau
        let min_chosen_score = chosen_evals
            .iter()
            .map(|&i| cands[i].combined_score)
            .fold(f64::INFINITY, f64::min);
        let max_foil_score = cands
            .iter()
            .enumerate()
            .filter(|(i, c)| !chosen_evals.contains(i) && c.is_foil_risk && c.subj_exact)
            .map(|(_, c)| c.combined_score)
            .fold(f64::NEG_INFINITY, f64::max);

        let margin_ok = if max_foil_score.is_finite() {
            (min_chosen_score - max_foil_score) >= cfg.kleene_margin_tau
        } else {
            min_chosen_score >= cfg.kleene_margin_tau
        };

        // For SingleState queries with `as_of_ms`, require explicit valid-window coverage (`valid_match == 1`)!
        let time_verified = if q.shape == Shape::SingleState && q.hints.as_of_ms.is_some() {
            chosen_evals.iter().all(|&i| cands[i].valid_match == 1)
        } else {
            true
        };

        all_obligations_covered && all_chosen_packed && margin_ok && time_verified
    } else {
        std_diagnostic_sufficient_claim(q, &packed.packed_attachments, ws)
    };

    Ok(QueryExecution {
        internal_pool,
        returned_menu,
        emitted_order,
        sufficient_claim,
        uses_atomic_pack: cfg.use_atomic_pack,
        candidate_gen_ns: cand_ns,
        role_or_neural_ns: role_ns,
        solver_ns,
        pack_ns,
        extra_qps_calls: extra_calls,
    })
}

/// Pure ordering helper used by unit tests to inspect comparative sorting stability.
pub fn tie_break_cmp(a: (f64, u64), b: (f64, u64)) -> Ordering {
    b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1))
}
