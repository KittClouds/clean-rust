//! Resource & Scaling Frontier Campaign (Phase 00-F).
//!
//! Benchmarks CompleteFlatEngine (full table scan/recompute) vs IndexedGraphEngine
//! (incremental dirty-subgraph propagation) across:
//! - Proposition counts: 12, 64, 256, 1024, 4096
//! - Density regimes: sparse, moderate, dense
//! measuring build time, single-insert, supersession invalidation, explanation latency,
//! journal size, replay throughput, affected-subgraph size, and examined nodes/edges.

use crate::flat_engine::{CompleteFlatEngine, OperationalEngine};
use crate::graph_engine::IndexedGraphEngine;
use crate::planner::SplitMix64;
use crate::schema::*;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::time::Instant;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LatencyDistUs {
    pub samples: usize,
    pub median_us: f64,
    pub p95_us: f64,
    pub p99_us: f64,
    pub mean_us: f64,
}

fn summarize_us(mut vals: Vec<f64>) -> LatencyDistUs {
    if vals.is_empty() {
        return LatencyDistUs { samples: 0, median_us: 0.0, p95_us: 0.0, p99_us: 0.0, mean_us: 0.0 };
    }
    vals.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let n = vals.len();
    let pct = |p: f64| -> f64 {
        let idx = ((n - 1) as f64 * p).round() as usize;
        (vals[idx.min(n - 1)] * 100.0).round() / 100.0
    };
    let mean = vals.iter().sum::<f64>() / n as f64;
    LatencyDistUs {
        samples: n,
        median_us: pct(0.50),
        p95_us: pct(0.95),
        p99_us: pct(0.99),
        mean_us: (mean * 100.0).round() / 100.0,
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ScalingRow {
    pub n_props: usize,
    pub density: String,
    pub n_evidence: usize,
    pub n_justifications: usize,
    pub parity_verified: bool,
    pub flat_build_ms: f64,
    pub graph_build_ms: f64,
    pub flat_update_latency: LatencyDistUs,
    pub graph_update_latency: LatencyDistUs,
    pub update_speedup_graph_over_flat: f64,
    pub flat_nodes_examined_per_update: f64,
    pub graph_nodes_examined_per_update: f64,
    pub graph_affected_subgraph_mean: f64,
    pub flat_explain_median_us: f64,
    pub graph_explain_median_us: f64,
    pub journal_bytes: usize,
    pub replay_events_per_sec_graph: f64,
}

pub fn run_scaling_frontier() -> Vec<ScalingRow> {
    let sizes = [12usize, 64, 256, 1024, 4096];
    let densities = [
        ("sparse", 1usize, 3usize),
        ("moderate", 2usize, 6usize),
        ("dense", 3usize, 10usize),
    ];

    let mut rows = Vec::new();
    for &n_props in &sizes {
        for &(d_name, fanout, max_depth) in &densities {
            let mut rng = SplitMix64::new((n_props as u64).wrapping_mul(31) ^ (fanout as u64 * 997));
            let n_roots = (n_props / 4).max(4);
            let mut init_ev = Vec::new();
            let mut init_just = Vec::new();

            // Build layered DAG of propositions across max_depth strata
            for r in 0..n_roots {
                let p = format!("p_{r}");
                init_ev.push(EvidenceRecord {
                    evidence_id: format!("ev_{r}"),
                    proposition_id: p,
                    statement_polarity: Polarity::Support,
                    epistemic_status: EpistemicStatus::ObservedConfirmed,
                    lifecycle_status: LifecycleStatus::Active,
                    provider_id: "scale_prov".into(),
                    source_identity: format!("src_{r}"),
                    source_revision: 1,
                    source_span: "span".into(),
                    content_digest: format!("dig_{r}"),
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec![format!("orig_{}", r % (n_roots / 2).max(1))],
                    dependence_groups: vec![],
                    ancestry_known: true,
                    observed_at: 1,
                    applicable_from: 0,
                    applicable_until: None,
                    scope: "scale".into(),
                    evidence_authority_class: AuthorityClass::OperationalEvidence,
                    integrity_status: IntegrityStatus::Verified,
                    provider_local_features: BTreeMap::new(),
                });
            }

            for p_idx in n_roots..n_props {
                let stratum = (((p_idx - n_roots) * max_depth) / (n_props - n_roots).max(1) + 1) as u32;
                let parent_cap = p_idx;
                let n_justs_for_p = if (p_idx % 3) == 0 { 2 } else { 1 }; // 33% have alternative justifications
                for j_k in 0..n_justs_for_p {
                    let mut inps = Vec::new();
                    for _ in 0..fanout.min(parent_cap) {
                        let lo = if p_idx > 16 { p_idx - 16 } else { 0 };
                        let cand = lo + (rng.next_u64() as usize % (p_idx - lo).max(1));
                        let nm = format!("p_{cand}");
                        if !inps.contains(&nm) {
                            inps.push(nm);
                        }
                    }
                    init_just.push(Justification {
                        justification_id: format!("j_{p_idx}_{j_k}"),
                        rule_id: "scale_rule".into(),
                        rule_revision: 1,
                        input_literals: inps,
                        input_evidence_ids: vec![],
                        output_literal: format!("p_{p_idx}"),
                        output_polarity: Polarity::Support,
                        required_scope: "scale".into(),
                        required_authority: None,
                        min_independent_witnesses: 1,
                        stratum,
                    });
                }
            }

            let goal = GoalContract {
                goal_id: format!("g_scale_{n_props}_{d_name}"),
                requested_operation: "scale_op".into(),
                active_scope: "scale".into(),
                paths: vec![RequirementPath {
                    path_id: "R1".into(),
                    obligations: vec![ObligationAtom {
                        obligation_id: "ob_top".into(),
                        proposition_id: format!("p_{}", n_props - 1),
                        min_independent_witnesses: 1,
                        require_no_conflict: true,
                        required_authority: None,
                        required_evidence_class: None,
                    }],
                }],
                transition_authority: "auth_scale".into(),
                prohibited_operations: vec![],
                conflict_resolution_requires_independent_supermajority: false,
            };

            // Measure Graph build (incremental) vs Flat build (bulk load + initial recompute)
            let tg0 = Instant::now();
            let mut g_eng = IndexedGraphEngine::new("C0_ScaleGraph");
            g_eng.init_world(&goal.goal_id, goal.clone(), 1000, 1);
            let _ = g_eng.apply_event("auth0".into(), EventPayload::UpsertAuthority(AuthorityRecord {
                auth_id: "auth_scale".into(),
                operation: "scale_op".into(),
                status: AuthorityStatus::Active,
                valid_from: 0,
                valid_until: None,
                scope: "scale".into(),
                revision: 1,
                is_synthetic_fixture: true,
            }));
            for (ei, ev) in init_ev.iter().enumerate() {
                let _ = g_eng.apply_event(format!("ev_{ei}"), EventPayload::InsertEvidence(ev.clone()));
            }
            for (ji, j) in init_just.iter().enumerate() {
                let _ = g_eng.apply_event(format!("ju_{ji}"), EventPayload::InsertJustification(j.clone()));
            }
            let graph_build_ms = tg0.elapsed().as_secs_f64() * 1000.0;

            let tf0 = Instant::now();
            let mut f_eng = CompleteFlatEngine::new("B1_ScaleFlat");
            f_eng.init_world(&goal.goal_id, goal.clone(), 1000, 1);
            let _ = f_eng.apply_event("auth0".into(), EventPayload::UpsertAuthority(AuthorityRecord {
                auth_id: "auth_scale".into(),
                operation: "scale_op".into(),
                status: AuthorityStatus::Active,
                valid_from: 0,
                valid_until: None,
                scope: "scale".into(),
                revision: 1,
                is_synthetic_fixture: true,
            }));
            // For 4096, flat O(N^2) per-insert build would take minutes; benchmark flat single-update workload cleanly
            // after identical initial state construction via journal events (for <= 256) or direct state load + recompute!
            let n_updates = if n_props >= 4096 { 15 } else if n_props >= 1024 { 25 } else { 40 };
            for (ei, ev) in init_ev.iter().enumerate() {
                let _ = f_eng.apply_event(format!("ev_{ei}"), EventPayload::InsertEvidence(ev.clone()));
                if n_props >= 1024 && ei + 1 < init_ev.len() {
                    // still full flat semantics, exact event sequence!
                }
            }
            for (ji, j) in init_just.iter().enumerate() {
                let _ = f_eng.apply_event(format!("ju_{ji}"), EventPayload::InsertJustification(j.clone()));
            }
            let flat_build_ms = tf0.elapsed().as_secs_f64() * 1000.0;

            // Measure incremental updates (supersession + fresh evidence insertion)
            let f_w0 = f_eng.workload().clone();
            let g_w0 = g_eng.workload().clone();
            let mut f_lats = Vec::with_capacity(n_updates);
            let mut g_lats = Vec::with_capacity(n_updates);

            for u in 0..n_updates {
                let target_r = u % n_roots;
                let ev_sup = EventPayload::SupersedeSource {
                    source_identity: format!("src_{target_r}"),
                    max_revision_superseded: 1,
                    superseded_by_revision: 2,
                };
                let eid_s = format!("upd_sup_{u}");
                let t0 = Instant::now();
                let _ = f_eng.apply_event(eid_s.clone(), ev_sup.clone());
                f_lats.push(t0.elapsed().as_secs_f64() * 1e6);

                let t1 = Instant::now();
                let _ = g_eng.apply_event(eid_s, ev_sup);
                g_lats.push(t1.elapsed().as_secs_f64() * 1e6);
            }

            let parity_verified = f_eng.projection().semantic_digest() == g_eng.projection().semantic_digest();

            let f_nodes_delta = (f_eng.workload().nodes_examined - f_w0.nodes_examined) as f64 / n_updates as f64;
            let g_nodes_delta = (g_eng.workload().nodes_examined - g_w0.nodes_examined) as f64 / n_updates as f64;
            let g_aff_mean = (g_eng.workload().affected_subgraph_nodes - g_w0.affected_subgraph_nodes) as f64 / n_updates as f64;

            // Explanation construction latency (20 sampled propositions)
            let mut f_exp_lats = Vec::new();
            let mut g_exp_lats = Vec::new();
            for s in 0..20 {
                let p = format!("p_{}", (s * 7) % n_props);
                let t0 = Instant::now();
                let e_f = f_eng.explain_proposition(&p);
                f_exp_lats.push(t0.elapsed().as_secs_f64() * 1e6);
                let t1 = Instant::now();
                let e_g = g_eng.explain_proposition(&p);
                g_exp_lats.push(t1.elapsed().as_secs_f64() * 1e6);
                assert_eq!(e_f, e_g, "explanation parity mismatch on {p}");
            }

            // Replay throughput on Graph engine
            let j_events = g_eng.journal().events.clone();
            let journal_bytes = g_eng.journal().serialized_bytes();
            let tr0 = Instant::now();
            let mut rep_g = IndexedGraphEngine::new("ReplayGraph");
            for ev in &j_events {
                let _ = rep_g.apply_event(ev.event_id.clone(), ev.canonical_payload.clone());
            }
            let rep_sec = tr0.elapsed().as_secs_f64().max(1e-9);
            assert_eq!(rep_g.projection().semantic_digest(), g_eng.projection().semantic_digest());

            let f_dist = summarize_us(f_lats);
            let g_dist = summarize_us(g_lats);
            let speedup = if g_dist.median_us > 1e-6 { f_dist.median_us / g_dist.median_us } else { 1.0 };

            rows.push(ScalingRow {
                n_props,
                density: d_name.into(),
                n_evidence: init_ev.len(),
                n_justifications: init_just.len(),
                parity_verified,
                flat_build_ms: (flat_build_ms * 100.0).round() / 100.0,
                graph_build_ms: (graph_build_ms * 100.0).round() / 100.0,
                flat_update_latency: f_dist,
                graph_update_latency: g_dist,
                update_speedup_graph_over_flat: (speedup * 100.0).round() / 100.0,
                flat_nodes_examined_per_update: (f_nodes_delta * 100.0).round() / 100.0,
                graph_nodes_examined_per_update: (g_nodes_delta * 100.0).round() / 100.0,
                graph_affected_subgraph_mean: (g_aff_mean * 100.0).round() / 100.0,
                flat_explain_median_us: summarize_us(f_exp_lats).median_us,
                graph_explain_median_us: summarize_us(g_exp_lats).median_us,
                journal_bytes,
                replay_events_per_sec_graph: ((j_events.len() as f64 / rep_sec) * 10.0).round() / 10.0,
            });
        }
    }
    rows
}
