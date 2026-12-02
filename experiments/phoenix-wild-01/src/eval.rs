//! Evaluation harness, QPS index wrapper, packing proxies, and Pareto/leaderboard structures.

use std::collections::BTreeMap;
use std::time::Instant;

use anyhow::{ensure, Result};
use hashbrown::{HashMap, HashSet};
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, SearchHit, SearchScratch,
};
use serde::{Deserialize, Serialize};

use crate::schema::{
    Judgment, Outcome, Passage, Query, RegimeId, Shape, WildSplit, Workload, BYTE_BUDGET,
    INTERNAL_POOL_CAP, ITEM_BUDGET,
};

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum FailureClass {
    Discovery,
    ContextCannotFit,
    Selection,
    Packing,
    Complete,
    InsufficientInSnapshot,
}

#[derive(Clone, Debug)]
pub struct PackedResult {
    pub selected: Vec<u64>,
    pub packed_text: Vec<u64>,
    pub packed_attachments: Vec<u64>,
    pub used_bytes: usize,
}

#[derive(Clone, Debug)]
pub struct QueryExecution {
    pub internal_pool: Vec<u64>,
    pub returned_menu: Vec<u64>,
    pub emitted_order: Vec<u64>,
    pub sufficient_claim: bool,
    pub uses_atomic_pack: bool,
    pub candidate_gen_ns: u64,
    pub role_or_neural_ns: u64,
    pub solver_ns: u64,
    pub pack_ns: u64,
    pub extra_qps_calls: usize,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct RegimeMetrics {
    pub regime: String,
    pub queries: usize,
    pub answerable: usize,
    pub internal_pool_available: usize,
    pub menu_available: usize,
    pub complete_packed: usize,
    pub complete_std_proxy: usize,
    pub sufficient_claims: usize,
    pub false_sufficiency: usize,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct FailureBreakdown {
    pub complete: usize,
    pub discovery: usize,
    pub selection: usize,
    pub packing: usize,
    pub context_cannot_fit: usize,
    pub insufficient_in_snapshot: usize,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct DepthEvalSummary {
    pub depth: usize,
    pub total_queries: usize,
    pub answerable_queries: usize,
    pub insufficient_queries: usize,
    // Retrieval
    pub internal_pool_availability: f64,
    pub menu_availability: f64,
    pub discovery_miss_rate: f64,
    pub witness_passage_recall: f64,
    // Selection & Delivery
    pub complete_delivery_packed: f64,
    pub complete_delivery_std_proxy: f64,
    pub oracle_menu_fit_count: usize,
    pub conditional_delivery_given_fit: f64,
    pub obligation_recall: f64,
    // Sufficiency & Errors
    pub sufficiency_offer_rate: f64,
    pub answerable_offer_rate: f64,
    pub false_sufficiency_count: usize,
    pub false_sufficiency_incomplete_count: usize,
    pub false_sufficiency_insufficient_count: usize,
    pub false_sufficiency_rate_queries: f64,
    pub false_sufficiency_rate_offers: f64,
    pub source_temporal_accuracy: f64,
    pub conflict_preservation_rate: f64,
    pub negation_accuracy: f64,
    pub insufficient_abstention_rate: f64,
    // Efficiency
    pub mean_latency_us: f64,
    pub p50_latency_us: f64,
    pub p99_latency_us: f64,
    pub mean_candidate_gen_us: f64,
    pub mean_role_or_neural_us: f64,
    pub mean_solver_us: f64,
    pub mean_pack_us: f64,
    pub mean_extra_qps_calls: f64,
    pub failure_breakdown: FailureBreakdown,
    pub by_regime: Vec<RegimeMetrics>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct SystemEvaluation {
    pub system_id: String,
    pub description: String,
    pub split: String,
    pub artifact_bytes: usize,
    pub depths: BTreeMap<usize, DepthEvalSummary>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct QueryFailureRecord {
    pub query_id: String,
    pub family: String,
    pub regime: String,
    pub shape: Shape,
    pub outcome: Outcome,
    pub class: FailureClass,
    pub witness_in_pool: bool,
    pub witness_in_menu: bool,
    pub fits_budget: bool,
    pub complete_packed: bool,
    pub complete_std_proxy: bool,
    pub sufficient_claim: bool,
    pub false_sufficiency: bool,
}

pub struct IndexedWorkspace<'a> {
    pub split: &'a WildSplit,
    pub index: QpsIndex,
    pub corpus: HashMap<u64, &'a Passage>,
    pub judgments: HashMap<&'a str, &'a Judgment>,
}

impl<'a> IndexedWorkspace<'a> {
    pub fn build(split: &'a WildSplit) -> Result<Self> {
        let mut builder = QpsBuilder::new(
            [FieldConfig::new("content", 1.0, 0.75, 0.0)],
            QpsConfig {
                maximum_candidate_pool: INTERNAL_POOL_CAP,
                ..QpsConfig::default()
            },
        )?;
        let mut passages: Vec<_> = split.workload.passages.iter().collect();
        passages.sort_unstable_by_key(|p| p.id);
        let corpus: HashMap<u64, &'a Passage> = passages.iter().map(|&p| (p.id, p)).collect();
        for p in passages {
            builder.insert(DocumentInput {
                external_id: p.id,
                fields: &[&p.text],
            })?;
        }
        let index = builder.build()?;
        let judgments: HashMap<&'a str, &'a Judgment> = split
            .witnesses
            .judgments
            .iter()
            .map(|j| (j.query_id.as_str(), j))
            .collect();
        Ok(Self {
            split,
            index,
            corpus,
            judgments,
        })
    }

    pub fn new_scratch(&self) -> SearchScratch {
        SearchScratch::with_document_capacity(self.corpus.len(), 32)
    }
}

/// Exact text-first offline proxy packer matching `qps_residual_map/measure.rs`.
pub fn pack_std_proxy(
    order: &[u64],
    corpus: &HashMap<u64, &Passage>,
    item_budget: usize,
    byte_budget: usize,
) -> PackedResult {
    let selected = order[..order.len().min(item_budget)].to_vec();
    let mut remaining = byte_budget;
    let mut packed_text = Vec::with_capacity(selected.len());
    let mut packed_attachments = Vec::new();
    for &id in order {
        if let Some(rest) = remaining.checked_sub(corpus[&id].text.len()) {
            remaining = rest;
            packed_text.push(id);
            if packed_text.len() == item_budget {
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
    PackedResult {
        selected,
        packed_text,
        packed_attachments,
        used_bytes: byte_budget - remaining,
    }
}

/// Attachment-aware atomic packer: reserves `text.len() + attachment_bytes` together per item.
pub fn pack_atomic(
    order: &[u64],
    corpus: &HashMap<u64, &Passage>,
    item_budget: usize,
    byte_budget: usize,
) -> PackedResult {
    let selected = order[..order.len().min(item_budget)].to_vec();
    let mut remaining = byte_budget;
    let mut packed_text = Vec::with_capacity(selected.len());
    let mut packed_attachments = Vec::new();
    let mut seen = HashSet::with_capacity(item_budget);
    for &id in order {
        if !seen.insert(id) {
            continue;
        }
        let p = corpus[&id];
        let total_cost = p.text.len().saturating_add(p.attachment_bytes);
        if let Some(rest) = remaining.checked_sub(total_cost) {
            remaining = rest;
            packed_text.push(id);
            if p.attachment_bytes > 0 {
                packed_attachments.push(id);
            }
            if packed_text.len() == item_budget {
                break;
            }
        }
    }
    PackedResult {
        selected,
        packed_text,
        packed_attachments,
        used_bytes: byte_budget - remaining,
    }
}

pub fn set_available(j: &Judgment, ids: &[u64]) -> bool {
    j.alternatives
        .iter()
        .any(|alt| alt.iter().all(|w| ids.contains(&w.passage_id)))
}

pub fn minimum_bytes_in(
    j: &Judgment,
    menu: &[u64],
    corpus: &HashMap<u64, &Passage>,
    max_items: usize,
) -> Option<usize> {
    j.alternatives
        .iter()
        .filter_map(|alt| {
            let mut req: HashMap<u64, bool> = HashMap::with_capacity(alt.len());
            for w in alt {
                if !menu.contains(&w.passage_id) {
                    return None;
                }
                *req.entry(w.passage_id).or_insert(false) |= w.requires_attachment;
            }
            if req.len() > max_items {
                return None;
            }
            Some(req.into_iter().fold(0usize, |sum, (id, att)| {
                let p = corpus[&id];
                sum.saturating_add(p.text.len())
                    .saturating_add(if att { p.attachment_bytes } else { 0 })
            }))
        })
        .min()
}

pub fn is_complete_packed(j: &Judgment, pack: &PackedResult) -> bool {
    j.alternatives.iter().any(|set| {
        set.iter().all(|span| {
            pack.packed_text.contains(&span.passage_id)
                && (!span.requires_attachment
                    || pack.packed_attachments.contains(&span.passage_id))
        })
    })
}

pub fn best_obligation_coverage(j: &Judgment, pack: &PackedResult) -> (usize, usize) {
    if j.alternatives.is_empty() {
        return (0, 0);
    }
    j.alternatives
        .iter()
        .map(|set| {
            let hit = set
                .iter()
                .filter(|span| {
                    pack.packed_text.contains(&span.passage_id)
                        && (!span.requires_attachment
                            || pack.packed_attachments.contains(&span.passage_id))
                })
                .count();
            (hit, set.len())
        })
        .max_by_key(|&(h, t)| (h, std::cmp::Reverse(t)))
        .unwrap_or((0, 0))
}

pub fn witness_passage_recall_counts(j: &Judgment, menu: &[u64]) -> (usize, usize) {
    if j.alternatives.is_empty() {
        return (0, 0);
    }
    j.alternatives
        .iter()
        .map(|set| {
            let hit = set
                .iter()
                .filter(|span| menu.contains(&span.passage_id))
                .count();
            (hit, set.len())
        })
        .max_by_key(|&(h, t)| (h, std::cmp::Reverse(t)))
        .unwrap_or((0, 0))
}

pub fn evaluate_system<F>(
    ws: &IndexedWorkspace<'_>,
    system_id: &str,
    description: &str,
    artifact_bytes: usize,
    mut run_query: F,
) -> Result<(SystemEvaluation, Vec<QueryFailureRecord>)>
where
    F: FnMut(&Query, usize) -> Result<QueryExecution>,
{
    let w: &Workload = &ws.split.workload;
    let mut depths_out = BTreeMap::new();
    let mut primary_records = Vec::with_capacity(w.queries.len());

    for &depth in &w.depths {
        let mut total_queries = 0usize;
        let mut answerable_queries = 0usize;
        let mut insufficient_queries = 0usize;
        let mut pool_avail_cnt = 0usize;
        let mut menu_avail_cnt = 0usize;
        let mut witness_recall_num = 0usize;
        let mut witness_recall_den = 0usize;

        let mut complete_packed_cnt = 0usize;
        let mut complete_std_cnt = 0usize;
        let mut fit_cnt = 0usize;
        let mut cond_complete_cnt = 0usize;
        let mut ob_hit_cnt = 0usize;
        let mut ob_tot_cnt = 0usize;

        let mut suff_offers = 0usize;
        let mut ans_offers = 0usize;
        let mut false_suff_incomp = 0usize;
        let mut false_suff_insuff = 0usize;

        let mut temp_num = 0usize;
        let mut temp_den = 0usize;
        let mut conf_num = 0usize;
        let mut conf_den = 0usize;
        let mut neg_num = 0usize;
        let mut neg_den = 0usize;
        let mut insuff_abstain = 0usize;

        let mut fb = FailureBreakdown {
            complete: 0,
            discovery: 0,
            selection: 0,
            packing: 0,
            context_cannot_fit: 0,
            insufficient_in_snapshot: 0,
        };

        let mut regime_map: BTreeMap<RegimeId, RegimeMetrics> = RegimeId::ALL
            .iter()
            .map(|&r| {
                (
                    r,
                    RegimeMetrics {
                        regime: r.code().to_string(),
                        queries: 0,
                        answerable: 0,
                        internal_pool_available: 0,
                        menu_available: 0,
                        complete_packed: 0,
                        complete_std_proxy: 0,
                        sufficient_claims: 0,
                        false_sufficiency: 0,
                    },
                )
            })
            .collect();

        let mut latencies_ns = Vec::with_capacity(w.queries.len());
        let mut cand_ns_sum = 0u64;
        let mut role_ns_sum = 0u64;
        let mut solver_ns_sum = 0u64;
        let mut pack_ns_sum = 0u64;
        let mut extra_calls_sum = 0usize;

        for q in &w.queries {
            let j = ws.judgments[q.id.as_str()];
            let qm = &ws.split.query_meta[q.id.as_str()];
            let exec = run_query(q, depth)?;

            ensure!(
                exec.returned_menu.len() <= depth && exec.internal_pool.len() <= INTERNAL_POOL_CAP,
                "returned menu or internal pool exceeded caps for {} at depth {}",
                q.id,
                depth
            );
            let menu_set: HashSet<u64> = exec.returned_menu.iter().copied().collect();
            ensure!(
                exec.emitted_order.iter().all(|id| menu_set.contains(id)),
                "system {} emitted passage outside returned_menu for {}",
                system_id,
                q.id
            );

            let t_pack = Instant::now();
            let std_pack = pack_std_proxy(&exec.emitted_order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET);
            let used_pack = if exec.uses_atomic_pack {
                pack_atomic(&exec.emitted_order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET)
            } else {
                std_pack.clone()
            };
            let measured_pack_ns = exec.pack_ns.max(t_pack.elapsed().as_nanos() as u64);
            ensure!(
                used_pack.packed_text.len() <= ITEM_BUDGET && used_pack.used_bytes <= BYTE_BUDGET,
                "packed context exceeded budget"
            );

            let total_ns = exec
                .candidate_gen_ns
                .saturating_add(exec.role_or_neural_ns)
                .saturating_add(exec.solver_ns)
                .saturating_add(measured_pack_ns);
            latencies_ns.push(total_ns);
            cand_ns_sum += exec.candidate_gen_ns;
            role_ns_sum += exec.role_or_neural_ns;
            solver_ns_sum += exec.solver_ns;
            pack_ns_sum += measured_pack_ns;
            extra_calls_sum += exec.extra_qps_calls;

            total_queries += 1;
            let rm = regime_map.get_mut(&qm.regime).unwrap();
            rm.queries += 1;
            if exec.sufficient_claim {
                suff_offers += 1;
                rm.sufficient_claims += 1;
            }

            let in_pool = set_available(j, &exec.internal_pool);
            let in_menu = set_available(j, &exec.returned_menu);
            let fits = minimum_bytes_in(j, &exec.returned_menu, &ws.corpus, ITEM_BUDGET)
                .is_some_and(|b| b <= BYTE_BUDGET);
            let comp_packed = is_complete_packed(j, &used_pack);
            let comp_std = is_complete_packed(j, &std_pack);
            let false_suff = exec.sufficient_claim && !comp_packed;

            if false_suff {
                rm.false_sufficiency += 1;
            }

            let class = if j.outcome == Outcome::Insufficient {
                insufficient_queries += 1;
                if exec.sufficient_claim {
                    false_suff_insuff += 1;
                } else {
                    insuff_abstain += 1;
                }
                fb.insufficient_in_snapshot += 1;
                FailureClass::InsufficientInSnapshot
            } else {
                answerable_queries += 1;
                rm.answerable += 1;
                if exec.sufficient_claim {
                    ans_offers += 1;
                }
                if false_suff {
                    false_suff_incomp += 1;
                }
                if in_pool {
                    pool_avail_cnt += 1;
                    rm.internal_pool_available += 1;
                }
                if in_menu {
                    menu_avail_cnt += 1;
                    rm.menu_available += 1;
                }
                let (wr_h, wr_t) = witness_passage_recall_counts(j, &exec.returned_menu);
                witness_recall_num += wr_h;
                witness_recall_den += wr_t;

                if fits {
                    fit_cnt += 1;
                    if comp_packed {
                        cond_complete_cnt += 1;
                    }
                }
                if comp_packed {
                    complete_packed_cnt += 1;
                    rm.complete_packed += 1;
                }
                if comp_std {
                    complete_std_cnt += 1;
                    rm.complete_std_proxy += 1;
                }
                let (oh, ot) = best_obligation_coverage(j, &used_pack);
                ob_hit_cnt += oh;
                ob_tot_cnt += ot;

                if matches!(
                    qm.regime,
                    RegimeId::R1SingleStateCurrent
                        | RegimeId::R2SingleStateHistorical
                        | RegimeId::R4AuthorityHierarchy
                ) {
                    temp_den += 1;
                    if comp_packed {
                        temp_num += 1;
                    }
                }
                if qm.regime == RegimeId::R7UnresolvedConflict {
                    conf_den += 1;
                    if comp_packed {
                        conf_num += 1;
                    }
                }
                if qm.regime == RegimeId::R8ExplicitNegative {
                    neg_den += 1;
                    if comp_packed {
                        neg_num += 1;
                    }
                }

                if comp_packed {
                    fb.complete += 1;
                    FailureClass::Complete
                } else if !in_menu {
                    fb.discovery += 1;
                    FailureClass::Discovery
                } else if !fits {
                    fb.context_cannot_fit += 1;
                    FailureClass::ContextCannotFit
                } else if !set_available(j, &used_pack.selected)
                    && !set_available(j, &used_pack.packed_text)
                {
                    fb.selection += 1;
                    FailureClass::Selection
                } else {
                    fb.packing += 1;
                    FailureClass::Packing
                }
            };

            if depth == w.primary_depth {
                primary_records.push(QueryFailureRecord {
                    query_id: q.id.clone(),
                    family: q.family.clone(),
                    regime: qm.regime.code().to_string(),
                    shape: q.shape,
                    outcome: j.outcome,
                    class,
                    witness_in_pool: in_pool,
                    witness_in_menu: in_menu,
                    fits_budget: fits,
                    complete_packed: comp_packed,
                    complete_std_proxy: comp_std,
                    sufficient_claim: exec.sufficient_claim,
                    false_sufficiency: false_suff,
                });
            }
        }

        latencies_ns.sort_unstable();
        let n_f = total_queries.max(1) as f64;
        let p50_ns = latencies_ns[latencies_ns.len() / 2];
        let p99_idx = ((latencies_ns.len() as f64 * 0.99).ceil() as usize)
            .saturating_sub(1)
            .min(latencies_ns.len() - 1);
        let p99_ns = latencies_ns[p99_idx];
        let mean_ns = latencies_ns.iter().sum::<u64>() as f64 / n_f;
        let false_tot = false_suff_incomp + false_suff_insuff;

        let summary = DepthEvalSummary {
            depth,
            total_queries,
            answerable_queries,
            insufficient_queries,
            internal_pool_availability: pool_avail_cnt as f64 / answerable_queries.max(1) as f64,
            menu_availability: menu_avail_cnt as f64 / answerable_queries.max(1) as f64,
            discovery_miss_rate: 1.0
                - (menu_avail_cnt as f64 / answerable_queries.max(1) as f64),
            witness_passage_recall: witness_recall_num as f64 / witness_recall_den.max(1) as f64,
            complete_delivery_packed: complete_packed_cnt as f64 / answerable_queries.max(1) as f64,
            complete_delivery_std_proxy: complete_std_cnt as f64 / answerable_queries.max(1) as f64,
            oracle_menu_fit_count: fit_cnt,
            conditional_delivery_given_fit: if fit_cnt == 0 {
                0.0
            } else {
                cond_complete_cnt as f64 / fit_cnt as f64
            },
            obligation_recall: ob_hit_cnt as f64 / ob_tot_cnt.max(1) as f64,
            sufficiency_offer_rate: suff_offers as f64 / n_f,
            answerable_offer_rate: ans_offers as f64 / answerable_queries.max(1) as f64,
            false_sufficiency_count: false_tot,
            false_sufficiency_incomplete_count: false_suff_incomp,
            false_sufficiency_insufficient_count: false_suff_insuff,
            false_sufficiency_rate_queries: false_tot as f64 / n_f,
            false_sufficiency_rate_offers: if suff_offers == 0 {
                0.0
            } else {
                false_tot as f64 / suff_offers as f64
            },
            source_temporal_accuracy: temp_num as f64 / temp_den.max(1) as f64,
            conflict_preservation_rate: conf_num as f64 / conf_den.max(1) as f64,
            negation_accuracy: neg_num as f64 / neg_den.max(1) as f64,
            insufficient_abstention_rate: insuff_abstain as f64
                / insufficient_queries.max(1) as f64,
            mean_latency_us: mean_ns / 1000.0,
            p50_latency_us: p50_ns as f64 / 1000.0,
            p99_latency_us: p99_ns as f64 / 1000.0,
            mean_candidate_gen_us: (cand_ns_sum as f64 / n_f) / 1000.0,
            mean_role_or_neural_us: (role_ns_sum as f64 / n_f) / 1000.0,
            mean_solver_us: (solver_ns_sum as f64 / n_f) / 1000.0,
            mean_pack_us: (pack_ns_sum as f64 / n_f) / 1000.0,
            mean_extra_qps_calls: extra_calls_sum as f64 / n_f,
            failure_breakdown: fb,
            by_regime: regime_map.into_values().collect(),
        };
        depths_out.insert(depth, summary);
    }

    Ok((
        SystemEvaluation {
            system_id: system_id.to_string(),
            description: description.to_string(),
            split: ws.split.split.as_str().to_string(),
            artifact_bytes,
            depths: depths_out,
        },
        primary_records,
    ))
}

pub fn qps_search_with_pool(
    ws: &IndexedWorkspace<'_>,
    query_text: &str,
    depth: usize,
    scratch: &mut SearchScratch,
    menu_hits: &mut Vec<SearchHit>,
    pool_hits: &mut Vec<SearchHit>,
) -> Result<()> {
    ws.index.search_into(query_text, depth, scratch, menu_hits)?;
    ws.index
        .search_evidence_into(query_text, depth, scratch, pool_hits)?;
    Ok(())
}
