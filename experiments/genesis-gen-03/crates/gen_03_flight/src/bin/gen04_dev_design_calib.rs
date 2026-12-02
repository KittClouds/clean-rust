//! Read-only Dev-Only Calibration & Power Simulation for `GEN_04_PROSPECTIVE_QUALIFICATION_DESIGN_V02`.
//!
//! Operates STRICTLY on exposed developmental datasets (`ordinary_dev_v02`, `transfer_dev_v02`, `diagnostic_ge_v02`
//! via `packet_allowlist_v02.json`). ZERO access to sealed / prospective Tier-2 `G-F` material.
//!
//! Emits `experiments/genesis-gen-03/results/gen04_dev_power_and_budget_calibration_v01.json`.

#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_phase1/src/engine.rs"]
mod engine;
#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_phase1/src/pack_eval.rs"]
mod pack_eval;
#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_preflight/src/auditor.rs"]
mod auditor;
#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_phase2/src/containment.rs"]
mod containment;
#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_phase2/src/policy.rs"]
mod policy;

#[allow(dead_code)]
#[path = "../alloc_audit.rs"]
mod alloc_audit;
#[allow(dead_code)]
#[path = "../direct_runtime.rs"]
mod direct_runtime;
#[allow(dead_code)]
#[path = "../mobius.rs"]
mod mobius;
#[allow(dead_code)]
#[path = "../shared.rs"]
mod shared;

use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;

use anyhow::Result;
use hashbrown::{HashMap, HashSet};
use serde::Serialize;

use auditor::{family_active_utility, FamilyEndpoints};
use direct_runtime::{run_mode_e2e_one, DenseIndex, DenseScratch, ExecMode};
use engine::TemporalMode;
use pack_eval::{alternative_satisfied_by_ids, minimum_feasible_alt, PassageRecord};
use policy::{BracketKind, CandidateState, M01Spec, M06Spec};
use shared::{load_exposed_dataset, round4, round6, ExposedDataset};

struct XorShift64(u64);
impl XorShift64 {
    fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }
    fn gen_range(&mut self, n: usize) -> usize {
        (self.next_u64() as usize) % n
    }
}

#[derive(Clone, Debug, Serialize)]
struct FamilyArmSnap {
    split: String,
    family_id: String,
    axis: String,
    n_queries: usize,
    comp: f64,
    ndcg10: f64,
    excl: f64,
    sens: Option<f64>,
    utility: f64,
}

fn eval_arm_families(
    st: &CandidateState,
    br: BracketKind,
    ds: &ExposedDataset,
) -> Vec<FamilyArmSnap> {
    let cfg = st.to_variant_config(br);
    let mut out = Vec::new();
    for (sname, lp) in [("ORD", &ds.ord), ("TX", &ds.tx), ("G-E", &ds.ge)] {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut dscr = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());
        let mut out_ids = Vec::with_capacity(64);
        let mut s_by = HashMap::with_capacity(128);
        let mut g_st = HashMap::with_capacity(128);
        let mut p_ids = Vec::with_capacity(128);
        let mut out_pack = Vec::with_capacity(64);

        struct Acc {
            axis: String,
            n: usize,
            comp: usize,
            ndcg: f64,
            excl: usize,
            foil: usize,
            sens_pairs: HashSet<String>,
        }
        let mut fams: BTreeMap<String, Acc> = BTreeMap::new();
        let mut sens_m: HashMap<String, Vec<bool>> = HashMap::new();

        for q in &pkt.queries {
            let ps = run_mode_e2e_one(
                ExecMode::DirectDenseScratch, &didx, &mut dscr, &q.text, &q.witness_alternatives,
                &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt,
                &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
            );
            didx.pool_scored_ids_into(&dscr, &mut p_ids);
            let (_, _, _, ndcg, _) = pack_eval::compute_ir(&out_ids, &p_ids, &q.witness_alternatives, pkt.primary_depth);
            let (comp, excl, foil) = if let Some(s) = ps {
                (s.complete, s.stale_evidence_excluded, s.n_foils_packed > 0)
            } else {
                (false, true, false)
            };
            let w_sc = q.witness_alternatives.iter().flat_map(|a| a.iter()).filter_map(|w| {
                didx.pool_scored_slice(&dscr).iter().find(|&&(_, d)| didx.ext_id(d) == w.passage_id).map(|x| x.0)
            }).fold(0.0_f64, f64::max);
            let f_sc = q.semantic_foils.iter().filter_map(|f| {
                didx.pool_scored_slice(&dscr).iter().find(|&&(_, d)| didx.ext_id(d) == f.passage_id).map(|x| x.0)
            }).fold(0.0_f64, f64::max);

            let fa = fams.entry(q.family_id.clone()).or_insert(Acc {
                axis: q.axis.clone(), n: 0, comp: 0, ndcg: 0.0, excl: 0, foil: 0, sens_pairs: HashSet::new(),
            });
            fa.n += 1;
            fa.comp += usize::from(comp);
            fa.ndcg += ndcg;
            fa.excl += usize::from(excl);
            fa.foil += usize::from(foil);
            if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                if let Some(pg) = &q.pair_group_id {
                    fa.sens_pairs.insert(pg.clone());
                    sens_m.entry(pg.clone()).or_default().push(w_sc > f_sc + 1e-6);
                }
            }
        }
        for (fid, a) in fams {
            let d = a.n as f64;
            let sens = if a.sens_pairs.is_empty() {
                None
            } else {
                let ok = a.sens_pairs.iter().filter(|pg| sens_m.get(*pg).is_some_and(|v| v.len() >= 2 && v.iter().all(|&b| b))).count();
                Some(ok as f64 / a.sens_pairs.len() as f64)
            };
            let ep = FamilyEndpoints {
                family_id: fid.clone(), n_queries: a.n, comp: a.comp as f64 / d, rank_ndcg10: a.ndcg / d, sens,
                excl: 0.5 * (a.excl as f64 / d) + 0.5 * (1.0 - a.foil as f64 / d),
            };
            let u = family_active_utility(&ep).unwrap();
            out.push(FamilyArmSnap {
                split: sname.to_string(), family_id: fid, axis: a.axis, n_queries: a.n,
                comp: round6(ep.comp), ndcg10: round6(ep.rank_ndcg10), excl: round6(ep.excl), sens, utility: round6(u),
            });
        }
    }
    out
}

fn cvar_0p20_from_utils(vals: &[f64]) -> f64 {
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let m = 0.20 * s.len() as f64;
    if m <= 1.0 {
        return s[0];
    }
    let w = m.floor() as usize;
    let f = m - w as f64;
    let mut acc: f64 = s[..w].iter().sum();
    if w < s.len() && f > 0.0 {
        acc += f * s[w];
    }
    acc / m
}

#[derive(Serialize)]
struct PowerGridRow {
    source_dev_stratum: String,
    n_world_clusters: usize,
    hypothesis: String,
    margin_tested: f64,
    target_effect_modeled: f64,
    mc_replicates: usize,
    alpha_holm_step1: f64,
    alpha_nominal_0p05: f64,
    power_at_alpha_0p025: f64,
    power_at_alpha_0p050: f64,
    mean_ci95_half_width: f64,
}

fn sim_power_h1(
    ord_fams: &[FamilyArmSnap],
    pld_fams: &[FamilyArmSnap],
    source_label: &str,
    n_worlds: usize,
    margin: f64,
    replicates: usize,
) -> PowerGridRow {
    let diffs: Vec<f64> = ord_fams.iter().zip(pld_fams.iter()).map(|(o, p)| p.comp - o.comp).collect();
    let mean_diff = diffs.iter().sum::<f64>() / diffs.len() as f64;
    let mut rng = XorShift64(0x9E37_79B9_7F4A_7C15 ^ (n_worlds as u64));
    let nf = diffs.len();
    let mut sig_025 = 0_usize;
    let mut sig_050 = 0_usize;
    let mut hw_sum = 0.0_f64;

    for _ in 0..replicates {
        let mut samp = Vec::with_capacity(n_worlds);
        for _ in 0..n_worlds {
            samp.push(diffs[rng.gen_range(nf)]);
        }
        let m = samp.iter().sum::<f64>() / n_worlds as f64;
        let var = samp.iter().map(|&x| (x - m).powi(2)).sum::<f64>() / (n_worlds - 1) as f64;
        let se = (var / n_worlds as f64).sqrt();
        // Normal / t approx on cluster mean against minimum practical margin (+0.05) vs zero
        let z = (m - margin) / se.max(1e-9);
        if z > 1.95996 { sig_025 += 1; }
        if z > 1.64485 { sig_050 += 1; }
        hw_sum += 1.95996 * se;
    }

    PowerGridRow {
        source_dev_stratum: source_label.to_string(),
        n_world_clusters: n_worlds,
        hypothesis: "H1_POOLED_MINUS_ORD_COMP_GT_MARGIN".to_string(),
        margin_tested: margin,
        target_effect_modeled: round4(mean_diff),
        mc_replicates: replicates,
        alpha_holm_step1: 0.025,
        alpha_nominal_0p05: 0.05,
        power_at_alpha_0p025: round4(sig_025 as f64 / replicates as f64),
        power_at_alpha_0p050: round4(sig_050 as f64 / replicates as f64),
        mean_ci95_half_width: round4(hw_sum / replicates as f64),
    }
}

fn sim_power_h2(
    pld_fams: &[FamilyArmSnap],
    gen_fams: &[FamilyArmSnap],
    source_label: &str,
    n_worlds: usize,
    margin: f64,
    extra_shift: f64,
    replicates: usize,
) -> PowerGridRow {
    let pairs: Vec<(f64, f64)> = pld_fams.iter().zip(gen_fams.iter()).map(|(p, g)| (p.utility, g.utility + extra_shift)).collect();
    let nf = pairs.len();
    let obs_cvar_p = cvar_0p20_from_utils(&pairs.iter().map(|x| x.0).collect::<Vec<_>>());
    let obs_cvar_g = cvar_0p20_from_utils(&pairs.iter().map(|x| x.1).collect::<Vec<_>>());
    let obs_diff = obs_cvar_g - obs_cvar_p;

    let mut rng = XorShift64(0xBF58_476D_1CE4_E5B9 ^ (n_worlds as u64) ^ ((extra_shift * 1000.0) as u64));
    let mut sig_025 = 0_usize;
    let mut sig_050 = 0_usize;
    let mut hw_sum = 0.0_f64;

    // Inner bootstrap for SE within Monte Carlo replicate (200 inner draws x replicates outer draws)
    for _ in 0..replicates {
        let mut trial = Vec::with_capacity(n_worlds);
        for _ in 0..n_worlds {
            trial.push(pairs[rng.gen_range(nf)]);
        }
        let d_obs = cvar_0p20_from_utils(&trial.iter().map(|x| x.1).collect::<Vec<_>>())
            - cvar_0p20_from_utils(&trial.iter().map(|x| x.0).collect::<Vec<_>>());

        let mut inner_diffs = [0.0_f64; 150];
        for b in 0..150_usize {
            let mut up = Vec::with_capacity(n_worlds);
            let mut ug = Vec::with_capacity(n_worlds);
            for _ in 0..n_worlds {
                let pr = trial[rng.gen_range(n_worlds)];
                up.push(pr.0);
                ug.push(pr.1);
            }
            inner_diffs[b] = cvar_0p20_from_utils(&ug) - cvar_0p20_from_utils(&up);
        }
        inner_diffs.sort_by(|a, b| a.total_cmp(b));
        let lo_025 = inner_diffs[(0.025_f64 * 149.0).round() as usize];
        let lo_050 = inner_diffs[(0.050_f64 * 149.0).round() as usize];
        let hi_975 = inner_diffs[(0.975_f64 * 149.0).round() as usize];
        if lo_025 > margin { sig_025 += 1; }
        if lo_050 > margin { sig_050 += 1; }
        let _ = d_obs;
        hw_sum += 0.5 * (hi_975 - lo_025);
    }

    PowerGridRow {
        source_dev_stratum: source_label.to_string(),
        n_world_clusters: n_worlds,
        hypothesis: if extra_shift > 0.0 {
            format!("H2_OPT_GEN_MINUS_POOLED_CVAR20_PLUS_PASSIVE_REGIME({extra_shift:+.2})")
        } else {
            "H2_OPT_GEN_MINUS_POOLED_CVAR20_EMPIRICAL".to_string()
        },
        margin_tested: margin,
        target_effect_modeled: round4(obs_diff),
        mc_replicates: replicates,
        alpha_holm_step1: 0.025,
        alpha_nominal_0p05: 0.05,
        power_at_alpha_0p025: round4(sig_025 as f64 / replicates as f64),
        power_at_alpha_0p050: round4(sig_050 as f64 / replicates as f64),
        mean_ci95_half_width: round4(hw_sum / replicates as f64),
    }
}

#[derive(Serialize)]
struct BudgetRegimeResult {
    regime_id: String,
    axis_isolation: String,
    item_budget: usize,
    byte_budget: usize,
    token_budget: usize,
    arm_id: String,
    n_queries_dev_obs: usize,
    q_feasible_acquired_complete: usize,
    q_feasible_acquired_incomplete_pack_starved: usize,
    q_feasible_not_acquired: usize,
    q_physically_infeasible_a2_a4: usize,
    rate_complete: f64,
    rate_acquired_but_incomplete: f64,
    rate_feasible_not_acquired: f64,
    rate_physically_infeasible: f64,
}

fn eval_budget_regime(
    regime_id: &str,
    axis_isolation: &str,
    item_b: usize,
    byte_b: usize,
    tok_b: usize,
    arm_id: &str,
    st: &CandidateState,
    br: BracketKind,
    ds: &ExposedDataset,
) -> BudgetRegimeResult {
    let cfg = st.to_variant_config(br);
    let mut n_tot = 0_usize;
    let mut c_comp = 0_usize;
    let mut c_inc_acq = 0_usize;
    let mut c_not_acq = 0_usize;
    let mut c_infeas = 0_usize;

    for lp in [&ds.ord, &ds.tx, &ds.ge] {
        let mut pkt = lp.packet.clone();
        pkt.item_budget = item_b;
        pkt.byte_budget = byte_b;
        pkt.token_budget = Some(tok_b);

        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut dscr = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());
        let mut out_ids = Vec::with_capacity(64);
        let mut s_by = HashMap::with_capacity(128);
        let mut g_st = HashMap::with_capacity(128);
        let mut p_ids = Vec::with_capacity(128);
        let mut out_pack = Vec::with_capacity(64);

        for q in &pkt.queries {
            n_tot += 1;
            let feas = minimum_feasible_alt(&q.witness_alternatives, None, &corpus_ref, &lp.tok_counts, item_b, byte_b, Some(tok_b));
            if !feas {
                c_infeas += 1;
                continue;
            }
            let ps = run_mode_e2e_one(
                ExecMode::DirectDenseScratch, &didx, &mut dscr, &q.text, &q.witness_alternatives,
                &q.semantic_foils, &corpus_ref, &lp.tok_counts, &pkt,
                &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
            );
            let acq = alternative_satisfied_by_ids(&q.witness_alternatives, &out_ids);
            let comp = ps.is_some_and(|x| x.complete);
            if acq && comp {
                c_comp += 1;
            } else if acq && !comp {
                c_inc_acq += 1;
            } else {
                c_not_acq += 1;
            }
        }
    }
    let d = n_tot as f64;
    BudgetRegimeResult {
        regime_id: regime_id.to_string(),
        axis_isolation: axis_isolation.to_string(),
        item_budget: item_b,
        byte_budget: byte_b,
        token_budget: tok_b,
        arm_id: arm_id.to_string(),
        n_queries_dev_obs: n_tot,
        q_feasible_acquired_complete: c_comp,
        q_feasible_acquired_incomplete_pack_starved: c_inc_acq,
        q_feasible_not_acquired: c_not_acq,
        q_physically_infeasible_a2_a4: c_infeas,
        rate_complete: round4(c_comp as f64 / d),
        rate_acquired_but_incomplete: round4(c_inc_acq as f64 / d),
        rate_feasible_not_acquired: round4(c_not_acq as f64 / d),
        rate_physically_infeasible: round4(c_infeas as f64 / d),
    }
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let gen03_dir = repo_root.join("experiments/genesis-gen-03");
    let res_dir = gen03_dir.join("results");
    let ds = load_exposed_dataset(&repo_root)?;

    let st_ord = CandidateState::incumbent();
    let st_pld = CandidateState { m01: Some(M01Spec::Combined(0.25, 0.25, 0.25)), m04_1_alias: Some(0.85), m06: Some(M06Spec::TextStale(0.10)), ..Default::default() };
    let st_gen = CandidateState { m01: Some(M01Spec::Combined(0.25, 0.10, 0.25)), m04_1_alias: Some(0.85), m05_2_passive: Some((6, 0.85)), m06: Some(M06Spec::TextStale(0.10)), ..Default::default() };
    let st_meta_ord = CandidateState { m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)), ..Default::default() };

    println!("[DEV CALIB 1/2] Evaluating ORD, POOLED, GEN over 52 exposed dev families (34 ORD U TX + 18 G-E)...");
    let f_ord = eval_arm_families(&st_ord, BracketKind::NakedLexicalPos, &ds);
    let f_pld = eval_arm_families(&st_pld, BracketKind::NakedLexicalPos, &ds);
    let f_gen = eval_arm_families(&st_gen, BracketKind::NakedLexicalPos, &ds);
    let f_meta_ord = eval_arm_families(&st_meta_ord, BracketKind::ObservabilityBoundaryMeta, &ds);

    let ot_ord: Vec<_> = f_ord.iter().filter(|f| f.split != "G-E").cloned().collect();
    let ot_pld: Vec<_> = f_pld.iter().filter(|f| f.split != "G-E").cloned().collect();
    let ot_gen: Vec<_> = f_gen.iter().filter(|f| f.split != "G-E").cloned().collect();

    let ge_ord: Vec<_> = f_ord.iter().filter(|f| f.split == "G-E").cloned().collect();
    let ge_pld: Vec<_> = f_pld.iter().filter(|f| f.split == "G-E").cloned().collect();
    let ge_gen: Vec<_> = f_gen.iter().filter(|f| f.split == "G-E").cloned().collect();

    let mut power_rows = Vec::new();
    for nw in [48_usize, 72, 96, 120] {
        power_rows.push(sim_power_h1(&ot_ord, &ot_pld, "ORD_U_TX_34_FAMS", nw, 0.05, 800));
        power_rows.push(sim_power_h1(&ge_ord, &ge_pld, "DIAGNOSTIC_GE_18_FAMS", nw, 0.05, 800));
        power_rows.push(sim_power_h2(&ot_pld, &ot_gen, "ORD_U_TX_34_FAMS", nw, 0.00, 0.0, 400));
        power_rows.push(sim_power_h2(&ot_pld, &ot_gen, "ORD_U_TX_34_FAMS", nw, 0.03, 0.0, 400));
        power_rows.push(sim_power_h2(&ge_pld, &ge_gen, "DIAGNOSTIC_GE_18_FAMS", nw, 0.00, 0.0, 400));
        power_rows.push(sim_power_h2(&ge_pld, &ge_gen, "DIAGNOSTIC_GE_18_FAMS", nw, 0.03, 0.0, 400));
        power_rows.push(sim_power_h2(&ge_pld, &ge_gen, "DIAGNOSTIC_GE_18_FAMS_G2PASSIVE_SHIFT", nw, 0.03, 0.05, 400));
    }

    println!("[DEV CALIB 2/2] Running isolated 1D & coupled evidence-budget sweeps across 416 scorable dev queries...");
    let regimes = [
        ("NOMINAL_FROZEN", "PRIMARY_BASELINE", 24_usize, 32768_usize, 1500_usize),
        ("TIGHT_COUPLED_V1", "COUPLED_TIGHT", 8, 8192, 600),
        ("LOOSE_COUPLED_V1", "COUPLED_LOOSE", 32, 65536, 3000),
        ("ISO_BYTES_16K", "BYTE_PRESSURE_ONLY", 24, 16384, 1500),
        ("ISO_BYTES_8K", "BYTE_PRESSURE_ONLY", 24, 8192, 1500),
        ("ISO_BYTES_4K", "BYTE_PRESSURE_ONLY", 24, 4096, 1500),
        ("ISO_TOKENS_600", "TOKEN_PRESSURE_ONLY", 24, 32768, 600),
        ("ISO_TOKENS_250", "TOKEN_PRESSURE_ONLY", 24, 32768, 250),
        ("ISO_ITEMS_6", "ITEM_PRESSURE_ONLY", 6, 32768, 1500),
        ("ISO_ITEMS_3", "ITEM_PRESSURE_ONLY", 3, 32768, 1500),
    ];
    let mut b_rows = Vec::new();
    for (rid, iso, ib, bb, tb) in regimes {
        for (aid, st) in [("OPT-DEV-ORD", &st_ord), ("OPT-DEV-POOLED", &st_pld), ("OPT-GEN", &st_gen)] {
            b_rows.push(eval_budget_regime(rid, iso, ib, bb, tb, aid, st, BracketKind::NakedLexicalPos, &ds));
        }
    }

    let dev_obs = serde_json::json!({
        "ord_tx_34fams_macro_comp": {
            "ord": round6(ot_ord.iter().map(|f| f.comp).sum::<f64>() / 34.0),
            "pooled": round6(ot_pld.iter().map(|f| f.comp).sum::<f64>() / 34.0),
            "opt_gen": round6(ot_gen.iter().map(|f| f.comp).sum::<f64>() / 34.0),
            "ord_meta": round6(f_meta_ord.iter().filter(|f| f.split != "G-E").map(|f| f.comp).sum::<f64>() / 34.0)
        },
        "ord_tx_34fams_cvar_0p20": {
            "ord": round6(cvar_0p20_from_utils(&ot_ord.iter().map(|f| f.utility).collect::<Vec<_>>())),
            "pooled": round6(cvar_0p20_from_utils(&ot_pld.iter().map(|f| f.utility).collect::<Vec<_>>())),
            "opt_gen": round6(cvar_0p20_from_utils(&ot_gen.iter().map(|f| f.utility).collect::<Vec<_>>())),
            "ord_meta": round6(cvar_0p20_from_utils(&f_meta_ord.iter().filter(|f| f.split != "G-E").map(|f| f.utility).collect::<Vec<_>>()))
        },
        "ge_18fams_macro_comp": {
            "ord": round6(ge_ord.iter().map(|f| f.comp).sum::<f64>() / 18.0),
            "pooled": round6(ge_pld.iter().map(|f| f.comp).sum::<f64>() / 18.0),
            "opt_gen": round6(ge_gen.iter().map(|f| f.comp).sum::<f64>() / 18.0),
            "ord_meta": round6(f_meta_ord.iter().filter(|f| f.split == "G-E").map(|f| f.comp).sum::<f64>() / 18.0)
        },
        "ge_18fams_cvar_0p20": {
            "ord": round6(cvar_0p20_from_utils(&ge_ord.iter().map(|f| f.utility).collect::<Vec<_>>())),
            "pooled": round6(cvar_0p20_from_utils(&ge_pld.iter().map(|f| f.utility).collect::<Vec<_>>())),
            "opt_gen": round6(cvar_0p20_from_utils(&ge_gen.iter().map(|f| f.utility).collect::<Vec<_>>())),
            "ord_meta": round6(cvar_0p20_from_utils(&f_meta_ord.iter().filter(|f| f.split == "G-E").map(|f| f.utility).collect::<Vec<_>>()))
        }
    });

    let out_obj = serde_json::json!({
        "schema": "genesis_gen.gen04_dev_power_and_budget_calibration/v1",
        "scope_boundary": "DEVELOPMENT_EVIDENCE_ONLY__ZERO_PROSPECTIVE_GF_ACCESS",
        "prospective_consumed": false,
        "observed_dev_summaries": dev_obs,
        "clustered_power_simulations": power_rows,
        "isolated_and_coupled_budget_diagnostics": b_rows
    });

    let out_path = res_dir.join("gen04_dev_power_and_budget_calibration_v01.json");
    fs::write(&out_path, serde_json::to_string_pretty(&out_obj)?)?;
    println!("[OK] Wrote {}", out_path.display());
    Ok(())
}
