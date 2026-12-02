//! Baselines and diagnostic oracle upper bounds aligned with `qps_residual_map`.

use std::cmp::Reverse;
use std::time::Instant;

use anyhow::Result;
use phoenix_lexical_qps::SearchHit;

use crate::eval::{
    evaluate_system, pack_atomic, pack_std_proxy, IndexedWorkspace, QueryExecution,
    QueryFailureRecord, SystemEvaluation,
};
use crate::schema::{
    Judgment, Passage, Query, Shape, BYTE_BUDGET, INTERNAL_POOL_CAP, ITEM_BUDGET,
};

fn compare_opt(hint: Option<&str>, actual: Option<&str>) -> i8 {
    match (hint, actual) {
        (Some(a), Some(b)) if a == b => 1,
        (Some(_), Some(_)) => -1,
        _ => 0,
    }
}

/// Exact `compatible()` rule from `phoenix-memory-lock/src/bin/qps_residual_map/measure.rs`.
pub fn compatible_facts(q: &Query, p: &Passage, development: bool) -> [i8; 4] {
    let entities = if development && p.runtime.entities.is_empty() {
        &p.development.entities
    } else {
        &p.runtime.entities
    };
    let validity = p.runtime.validity.as_ref().or(if development {
        p.development.validity.as_ref()
    } else {
        None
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
        compare_opt(q.hints.source.as_deref(), Some(&p.locator.source)),
        compare_opt(q.hints.session.as_deref(), p.locator.session.as_deref()),
        time,
    ]
}

/// Exact conservative diagnostic sufficiency policy from `qps_residual_map/measure.rs`.
pub fn std_diagnostic_sufficient_claim(
    q: &Query,
    packed_attachments: &[u64],
    ws: &IndexedWorkspace<'_>,
) -> bool {
    q.shape == Shape::SingleState
        && q.hints.entity.is_some()
        && q.hints.as_of_ms.is_some()
        && packed_attachments.iter().any(|id| {
            let [entity, source, session, time] = compatible_facts(q, ws.corpus[id], false);
            entity == 1
                && time == 1
                && (q.hints.source.is_none() || source == 1)
                && (q.hints.session.is_none() || session == 1)
        })
}

fn bm25f_order(menu_hits: &[SearchHit]) -> Vec<u64> {
    let mut lexical: Vec<_> = menu_hits.iter().collect();
    lexical.sort_unstable_by(|a, b| {
        b.lexical_score
            .total_cmp(&a.lexical_score)
            .then_with(|| a.external_id.cmp(&b.external_id))
    });
    lexical.into_iter().map(|h| h.external_id).collect()
}

fn rules_order(bm25f: &[u64], q: &Query, ws: &IndexedWorkspace<'_>, dev: bool) -> Vec<u64> {
    let mut ranked: Vec<_> = bm25f
        .iter()
        .enumerate()
        .map(|(rank, &id)| (Reverse(compatible_facts(q, ws.corpus[&id], dev)), rank, id))
        .collect();
    ranked.sort_unstable();
    ranked.into_iter().map(|(_, _, id)| id).collect()
}

fn cheapest_witness_ids_in(j: &Judgment, candidate_ids: &[u64], ws: &IndexedWorkspace<'_>) -> Option<Vec<u64>> {
    j.alternatives
        .iter()
        .filter_map(|alt| {
            let mut ids = Vec::new();
            let mut bytes = 0usize;
            for w in alt {
                if !candidate_ids.contains(&w.passage_id) {
                    return None;
                }
                if !ids.contains(&w.passage_id) {
                    ids.push(w.passage_id);
                    let p = ws.corpus[&w.passage_id];
                    bytes += p.text.len() + p.attachment_bytes;
                }
            }
            if ids.len() <= ITEM_BUDGET && bytes <= BYTE_BUDGET {
                Some((bytes, ids))
            } else {
                None
            }
        })
        .min_by_key(|(b, _)| *b)
        .map(|(_, ids)| ids)
}

pub fn run_all_baselines(
    ws: &IndexedWorkspace<'_>,
) -> Result<Vec<(SystemEvaluation, Vec<QueryFailureRecord>)>> {
    let mut out = Vec::new();

    // 1. B0_QPS_V2
    {
        let mut scratch = ws.new_scratch();
        let mut menu_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        let mut pool_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        out.push(evaluate_system(
            ws,
            "B0_QPS_V2",
            "Native QPS V2.01 bounded ordering + qps_residual_map text-first proxy packer",
            0,
            |q, depth| {
                let t0 = Instant::now();
                ws.index.search_into(&q.text, depth, &mut scratch, &mut menu_hits)?;
                let cand_ns = t0.elapsed().as_nanos() as u64;
                ws.index.search_evidence_into(&q.text, depth, &mut scratch, &mut pool_hits)?;
                let menu: Vec<u64> = menu_hits.iter().map(|h| h.external_id).collect();
                let pool: Vec<u64> = pool_hits.iter().map(|h| h.external_id).collect();
                let t_p = Instant::now();
                let pack = pack_std_proxy(&menu, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET);
                let suff = std_diagnostic_sufficient_claim(q, &pack.packed_attachments, ws);
                let pack_ns = t_p.elapsed().as_nanos() as u64;
                Ok(QueryExecution {
                    internal_pool: pool,
                    returned_menu: menu.clone(),
                    emitted_order: menu,
                    sufficient_claim: suff,
                    uses_atomic_pack: false,
                    candidate_gen_ns: cand_ns,
                    role_or_neural_ns: 0,
                    solver_ns: 0,
                    pack_ns,
                    extra_qps_calls: 0,
                })
            },
        )?);
    }

    // 2. B1_Menu_BM25F
    {
        let mut scratch = ws.new_scratch();
        let mut menu_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        let mut pool_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        out.push(evaluate_system(
            ws,
            "B1_Menu_BM25F",
            "Within-menu BM25F lexical_score reranking + text-first proxy packer",
            0,
            |q, depth| {
                let t0 = Instant::now();
                ws.index.search_into(&q.text, depth, &mut scratch, &mut menu_hits)?;
                let cand_ns = t0.elapsed().as_nanos() as u64;
                ws.index.search_evidence_into(&q.text, depth, &mut scratch, &mut pool_hits)?;
                let menu: Vec<u64> = menu_hits.iter().map(|h| h.external_id).collect();
                let pool: Vec<u64> = pool_hits.iter().map(|h| h.external_id).collect();
                let t_s = Instant::now();
                let order = bm25f_order(&menu_hits);
                let solver_ns = t_s.elapsed().as_nanos() as u64;
                let t_p = Instant::now();
                let pack = pack_std_proxy(&order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET);
                let suff = std_diagnostic_sufficient_claim(q, &pack.packed_attachments, ws);
                let pack_ns = t_p.elapsed().as_nanos() as u64;
                Ok(QueryExecution {
                    internal_pool: pool,
                    returned_menu: menu,
                    emitted_order: order,
                    sufficient_claim: suff,
                    uses_atomic_pack: false,
                    candidate_gen_ns: cand_ns,
                    role_or_neural_ns: 0,
                    solver_ns,
                    pack_ns,
                    extra_qps_calls: 0,
                })
            },
        )?);
    }

    // 3. B2_Runtime_Rules
    {
        let mut scratch = ws.new_scratch();
        let mut menu_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        let mut pool_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        out.push(evaluate_system(
            ws,
            "B2_Runtime_Rules",
            "Deterministic [entity, source, session, valid_time] runtime compatibility over menu BM25F + text-first proxy packer",
            0,
            |q, depth| {
                let t0 = Instant::now();
                ws.index.search_into(&q.text, depth, &mut scratch, &mut menu_hits)?;
                let cand_ns = t0.elapsed().as_nanos() as u64;
                ws.index.search_evidence_into(&q.text, depth, &mut scratch, &mut pool_hits)?;
                let menu: Vec<u64> = menu_hits.iter().map(|h| h.external_id).collect();
                let pool: Vec<u64> = pool_hits.iter().map(|h| h.external_id).collect();
                let t_s = Instant::now();
                let lex = bm25f_order(&menu_hits);
                let order = rules_order(&lex, q, ws, false);
                let solver_ns = t_s.elapsed().as_nanos() as u64;
                let t_p = Instant::now();
                let pack = pack_std_proxy(&order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET);
                let suff = std_diagnostic_sufficient_claim(q, &pack.packed_attachments, ws);
                let pack_ns = t_p.elapsed().as_nanos() as u64;
                Ok(QueryExecution {
                    internal_pool: pool,
                    returned_menu: menu,
                    emitted_order: order,
                    sufficient_claim: suff,
                    uses_atomic_pack: false,
                    candidate_gen_ns: cand_ns,
                    role_or_neural_ns: 0,
                    solver_ns,
                    pack_ns,
                    extra_qps_calls: 0,
                })
            },
        )?);
    }

    // 4. B3_Dev_Metadata_Diag (Diagnostic Only)
    {
        let mut scratch = ws.new_scratch();
        let mut menu_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        let mut pool_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        out.push(evaluate_system(
            ws,
            "B3_Dev_Metadata_Diag",
            "Diagnostic-only development metadata fallback over menu BM25F + text-first proxy packer",
            0,
            |q, depth| {
                let t0 = Instant::now();
                ws.index.search_into(&q.text, depth, &mut scratch, &mut menu_hits)?;
                let cand_ns = t0.elapsed().as_nanos() as u64;
                ws.index.search_evidence_into(&q.text, depth, &mut scratch, &mut pool_hits)?;
                let menu: Vec<u64> = menu_hits.iter().map(|h| h.external_id).collect();
                let pool: Vec<u64> = pool_hits.iter().map(|h| h.external_id).collect();
                let t_s = Instant::now();
                let lex = bm25f_order(&menu_hits);
                let order = rules_order(&lex, q, ws, true);
                let solver_ns = t_s.elapsed().as_nanos() as u64;
                let t_p = Instant::now();
                let pack = pack_std_proxy(&order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET);
                let suff = std_diagnostic_sufficient_claim(q, &pack.packed_attachments, ws);
                let pack_ns = t_p.elapsed().as_nanos() as u64;
                Ok(QueryExecution {
                    internal_pool: pool,
                    returned_menu: menu,
                    emitted_order: order,
                    sufficient_claim: suff,
                    uses_atomic_pack: false,
                    candidate_gen_ns: cand_ns,
                    role_or_neural_ns: 0,
                    solver_ns,
                    pack_ns,
                    extra_qps_calls: 0,
                })
            },
        )?);
    }

    // 5. Oracle_Menu_AtomicPack (Diagnostic upper bound within the frozen QPS menu)
    {
        let mut scratch = ws.new_scratch();
        let mut menu_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        let mut pool_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        out.push(evaluate_system(
            ws,
            "Oracle_Menu_AtomicPack",
            "Diagnostic oracle: ideal witness-set selection inside frozen QPS menu + atomic attachment packing",
            0,
            |q, depth| {
                ws.index.search_into(&q.text, depth, &mut scratch, &mut menu_hits)?;
                ws.index.search_evidence_into(&q.text, depth, &mut scratch, &mut pool_hits)?;
                let menu: Vec<u64> = menu_hits.iter().map(|h| h.external_id).collect();
                let pool: Vec<u64> = pool_hits.iter().map(|h| h.external_id).collect();
                let j = ws.judgments[q.id.as_str()];
                let mut order = cheapest_witness_ids_in(j, &menu, ws).unwrap_or_default();
                let suff = !order.is_empty();
                for &id in &menu {
                    if !order.contains(&id) {
                        order.push(id);
                    }
                }
                let _ = pack_atomic(&order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET);
                Ok(QueryExecution {
                    internal_pool: pool,
                    returned_menu: menu,
                    emitted_order: order,
                    sufficient_claim: suff,
                    uses_atomic_pack: true,
                    candidate_gen_ns: 0,
                    role_or_neural_ns: 0,
                    solver_ns: 0,
                    pack_ns: 0,
                    extra_qps_calls: 0,
                })
            },
        )?);
    }

    // 6. Oracle_Pool256_AtomicPack (Diagnostic upper bound within the 256-item internal pool)
    {
        let mut scratch = ws.new_scratch();
        let mut pool_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
        out.push(evaluate_system(
            ws,
            "Oracle_Pool256_AtomicPack",
            "Diagnostic oracle: ideal witness-set selection from full 256-item QPS internal pool",
            0,
            |q, depth| {
                ws.index.search_evidence_into(&q.text, depth, &mut scratch, &mut pool_hits)?;
                let pool: Vec<u64> = pool_hits.iter().map(|h| h.external_id).collect();
                let j = ws.judgments[q.id.as_str()];
                let mut menu = cheapest_witness_ids_in(j, &pool, ws).unwrap_or_default();
                let suff = !menu.is_empty();
                for &id in &pool {
                    if menu.len() >= depth {
                        break;
                    }
                    if !menu.contains(&id) {
                        menu.push(id);
                    }
                }
                Ok(QueryExecution {
                    internal_pool: pool,
                    returned_menu: menu.clone(),
                    emitted_order: menu,
                    sufficient_claim: suff,
                    uses_atomic_pack: true,
                    candidate_gen_ns: 0,
                    role_or_neural_ns: 0,
                    solver_ns: 0,
                    pack_ns: 0,
                    extra_qps_calls: 0,
                })
            },
        )?);
    }

    Ok(out)
}
