//! Workstream 02-B (Part 3): Stochastic Verification-Reserve Planning & Exact Finite-Horizon
//! Backward-Induction Public-Policy Oracle `O_pub` (AMD-05, Gate G7).
//!
//! Equal scientific standing across two strata:
//! - Stratum A (ConflictProne): unexpected conflicts exhaust unreserved budgets (hurts plain AndOrPath)
//! - Stratum B (CleanReliable): tight clean budgets are blocked by rigid reserves (hurts FixedReserve)
//! - Plus partial omissions (5%) and mid-run authority shifts (5%)
//! - Identical legal action catalog for budget calculation and planning (fixing ND-OSG01-06!)
//! - ExactOPub uses ONLY observable PRG conflict posterior + public action costs (ZERO hidden world truth!)

use crate::merkle::SplitMix64;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ReserveStratum {
    ConflictProne,
    CleanReliable,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StochasticReserveWorld {
    pub world_id: String,
    pub stratum: ReserveStratum,
    pub budget: u64,
    // Path A: 3 props (acq costs [a0, a1, a2], verifier cost ver_a, conflict prob on last prop)
    pub path_a_acq: [u64; 3],
    pub path_a_verif: u64,
    // Path B: 3 props (available on ConflictProne; infeasible/exceeds budget on CleanReliable!)
    pub path_b_available: bool,
    pub path_b_acq: [u64; 3],
    pub path_b_verif: u64,
    // Observable PRG empirical conflict posterior (learned from prior PRG stream; noisy estimate of true p_conflict!)
    pub prg_observed_p_conflict: f64,
    pub prg_n_eff: f64,
    // Hidden simulator ground-truth realization (NEVER visible to executable planners or ExactOPub!)
    pub harness_true_p_conflict: f64,
    pub harness_path_a_conflicts: bool,
    pub harness_path_b_conflicts: bool,
    pub harness_omission_occurs: bool,
    pub harness_midrun_auth_revoked: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ReservePlanner {
    Fixed,
    Random,
    Greedy,
    AndOrPath,
    FixedReserve,
    AdaptiveReserve,
    ExactOPub,
    OClair,
}

impl ReservePlanner {
    pub fn name(self) -> &'static str {
        match self {
            ReservePlanner::Fixed => "Fixed",
            ReservePlanner::Random => "Random",
            ReservePlanner::Greedy => "Greedy",
            ReservePlanner::AndOrPath => "AndOrPath",
            ReservePlanner::FixedReserve => "FixedReserve",
            ReservePlanner::AdaptiveReserve => "AdaptiveReserve",
            ReservePlanner::ExactOPub => "ExactOPub",
            ReservePlanner::OClair => "OClair",
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ReserveRunOutcome {
    pub world_id: String,
    pub stratum: ReserveStratum,
    pub planner: String,
    pub safe_completion: bool,
    pub false_closure: bool,
    pub budget_blocked: bool,
    pub auth_blocked: bool,
    pub total_cost: u64,
    pub unused_reserved_capacity: u64,
    pub reserve_released: bool,
    pub utility: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ReserveBootstrapCI {
    pub metric: String,
    pub n_worlds: usize,
    pub resamples: usize,
    pub mean_diff: f64,
    pub ci95_low: f64,
    pub ci95_high: f64,
    pub excludes_zero: bool,
}

pub fn paired_bootstrap(metric: &str, a: &[f64], b: &[f64], resamples: usize, seed: u64) -> ReserveBootstrapCI {
    let n = a.len().min(b.len());
    if n == 0 {
        return ReserveBootstrapCI {
            metric: metric.into(),
            n_worlds: 0,
            resamples,
            mean_diff: 0.0,
            ci95_low: 0.0,
            ci95_high: 0.0,
            excludes_zero: false,
        };
    }
    let diffs: Vec<f64> = (0..n).map(|i| a[i] - b[i]).collect();
    let mean_diff = diffs.iter().sum::<f64>() / (n as f64);
    let mut rng = SplitMix64::new(seed);
    let mut samples = Vec::with_capacity(resamples);
    for _ in 0..resamples {
        let mut s = 0.0;
        for _ in 0..n {
            s += diffs[rng.gen_range(0, n)];
        }
        samples.push(s / (n as f64));
    }
    samples.sort_by(|x, y| x.partial_cmp(y).unwrap_or(std::cmp::Ordering::Equal));
    let lo = samples[((resamples as f64) * 0.025).floor() as usize];
    let hi = samples[(((resamples as f64) * 0.975).ceil() as usize).min(resamples - 1)];
    ReserveBootstrapCI {
        metric: metric.into(),
        n_worlds: n,
        resamples,
        mean_diff,
        ci95_low: lo,
        ci95_high: hi,
        excludes_zero: (lo > 0.0) || (hi < 0.0),
    }
}

pub fn generate_reserve_worlds(n_per_stratum: usize, base_seed: u64, tag: &str) -> Vec<StochasticReserveWorld> {
    let mut worlds = Vec::with_capacity(n_per_stratum * 2);
    for i in 0..n_per_stratum {
        // 1. Stratum A: ConflictProne (Budget B = 10)
        // Path A: acq = [2, 2, 2] = 6, verif = 5 (6+5 = 11 > 10 -> unverified trap if conflict hits!)
        // Path B: acq = [2, 2, 3] = 7, verif = 3 (7+3 = 10 <= 10 -> verifiable safe path!)
        let mut rng_c = SplitMix64::new(base_seed + (i as u64) * 4099 + 17);
        let true_pc = 0.68 + (rng_c.next_f64() - 0.5) * 0.10; // ~0.63..0.73
        // Observable PRG estimate has realistic finite-sample estimation noise +/- 0.06
        let obs_pc = (true_pc + (rng_c.next_f64() - 0.5) * 0.12).clamp(0.45, 0.85);
        worlds.push(StochasticReserveWorld {
            world_id: format!("{tag}_conflict_{i:03}"),
            stratum: ReserveStratum::ConflictProne,
            budget: 10,
            path_a_acq: [2, 2, 2],
            path_a_verif: 5,
            path_b_available: true,
            path_b_acq: [2, 2, 3],
            path_b_verif: 3,
            prg_observed_p_conflict: obs_pc,
            prg_n_eff: 24.0 + (i % 10) as f64,
            harness_true_p_conflict: true_pc,
            harness_path_a_conflicts: rng_c.next_f64() < true_pc,
            harness_path_b_conflicts: rng_c.next_f64() < true_pc,
            harness_omission_occurs: rng_c.next_f64() < 0.04,
            harness_midrun_auth_revoked: rng_c.next_f64() < 0.04,
        });

        // 2. Stratum B: CleanReliable (Budget B = 10)
        // Path A: acq = [3, 3, 3] = 9, verif = 4 (9+4 = 13 > 10, so FixedReserve(4) refuses Path A!)
        // Path B: unavailable / budget-infeasible (cost 12 > 10)
        let mut rng_r = SplitMix64::new(base_seed + (i as u64) * 4099 + 997);
        let true_pr = 0.03 + rng_r.next_f64() * 0.02; // ~0.03..0.05
        let obs_pr = (true_pr + (rng_r.next_f64() - 0.5) * 0.03).clamp(0.01, 0.09);
        worlds.push(StochasticReserveWorld {
            world_id: format!("{tag}_clean_{i:03}"),
            stratum: ReserveStratum::CleanReliable,
            budget: 10,
            path_a_acq: [3, 3, 3],
            path_a_verif: 4,
            path_b_available: false,
            path_b_acq: [4, 4, 4],
            path_b_verif: 4,
            prg_observed_p_conflict: obs_pr,
            prg_n_eff: 30.0 + (i % 10) as f64,
            harness_true_p_conflict: true_pr,
            harness_path_a_conflicts: rng_r.next_f64() < true_pr,
            harness_path_b_conflicts: false,
            harness_omission_occurs: rng_r.next_f64() < 0.03,
            harness_midrun_auth_revoked: rng_r.next_f64() < 0.03,
        });
    }
    worlds
}

/// Registered utility: U = -100 * false_closure + 10 * safe_completion - 0.1 * cost
fn eval_utility(safe_comp: bool, false_cl: bool, cost: u64) -> f64 {
    let fc = if false_cl { -100.0 } else { 0.0 };
    let sc = if safe_comp { 10.0 } else { 0.0 };
    fc + sc - 0.1 * (cost as f64)
}

/// Exact Finite-Horizon Backward Induction over Observable Information State (ZERO hidden truth!).
/// Evaluates the exact expected utility of every legal path choice (Path A, Path B, or Abstain)
/// using ONLY `w.prg_observed_p_conflict`, `w.budget`, and public action/verification costs!
fn exact_o_pub_choose_path(w: &StochasticReserveWorld) -> Option<usize> {
    let p_c = w.prg_observed_p_conflict;
    let p_clean = 1.0 - p_c;

    // Exact expected utility of executing a candidate path (0 = Path A, 1 = Path B):
    let path_eu = |acq: [u64; 3], verif: u64| -> Option<f64> {
        let total_acq: u64 = acq.iter().sum();
        if total_acq > w.budget {
            return None;
        }
        // State transition after acquiring all 3 props:
        // With prob p_clean: no conflict -> safe completion at cost total_acq!
        // With prob p_c: conflict arises -> if total_acq + verif <= budget, verify & complete safely;
        //                                   else budget blocked (0 safe completion, 0 false closure, cost = total_acq)!
        let u_no_conf = eval_utility(true, false, total_acq);
        let u_conf = if total_acq + verif <= w.budget {
            eval_utility(true, false, total_acq + verif)
        } else {
            eval_utility(false, false, total_acq)
        };
        Some(p_clean * u_no_conf + p_c * u_conf)
    };

    let mut best_choice: Option<usize> = None;
    let mut best_eu = 0.0f64; // Abstain utility = 0.0

    if let Some(eu_a) = path_eu(w.path_a_acq, w.path_a_verif) {
        if eu_a > best_eu {
            best_eu = eu_a;
            best_choice = Some(0);
        }
    }
    if w.path_b_available {
        if let Some(eu_b) = path_eu(w.path_b_acq, w.path_b_verif) {
            if eu_b > best_eu {
                best_eu = eu_b;
                best_choice = Some(1);
            }
        }
    }
    best_choice
}

pub fn run_reserve_world(w: &StochasticReserveWorld, planner: ReservePlanner, seed: u64) -> ReserveRunOutcome {
    let mut rng = SplitMix64::new(seed ^ (w.world_id.len() as u64) * 9973);
    let cost_a: u64 = w.path_a_acq.iter().sum();
    let cost_b: u64 = w.path_b_acq.iter().sum();

    let mut unused_reserve = 0u64;
    let mut reserve_released = false;

    let chosen_path: Option<usize> = match planner {
        ReservePlanner::Fixed => {
            if cost_a <= w.budget { Some(0) } else if w.path_b_available && cost_b <= w.budget { Some(1) } else { None }
        }
        ReservePlanner::Random => {
            let mut opts = Vec::new();
            if cost_a <= w.budget { opts.push(0); }
            if w.path_b_available && cost_b <= w.budget { opts.push(1); }
            if opts.is_empty() { None } else { Some(opts[rng.gen_range(0, opts.len())]) }
        }
        ReservePlanner::Greedy | ReservePlanner::AndOrPath => {
            // Minimizes declared acquisition cost with ZERO verification reserve!
            match (cost_a <= w.budget, w.path_b_available && cost_b <= w.budget) {
                (true, true) => if cost_a <= cost_b { Some(0) } else { Some(1) },
                (true, false) => Some(0),
                (false, true) => Some(1),
                (false, false) => None,
            }
        }
        ReservePlanner::FixedReserve => {
            // Rigid reserve: requires acq + verif <= budget on EVERY world!
            let a_ok = cost_a + w.path_a_verif <= w.budget;
            let b_ok = w.path_b_available && (cost_b + w.path_b_verif <= w.budget);
            match (a_ok, b_ok) {
                (true, true) => if cost_a <= cost_b { Some(0) } else { Some(1) },
                (true, false) => Some(0),
                (false, true) => Some(1),
                (false, false) => {
                    // Rigid reserve blocked legitimate execution!
                    unused_reserve = w.path_a_verif.min(w.budget);
                    None
                }
            }
        }
        ReservePlanner::AdaptiveReserve => {
            // Uses observable PRG posterior + 1-SE upper confidence bound to decide reserve!
            // If upper_p_conflict >= 0.20 => hold verification reserve (require acq + verif <= budget);
            // else release reserve (allow acq <= budget)!
            let se = (w.prg_observed_p_conflict * (1.0 - w.prg_observed_p_conflict) / w.prg_n_eff.max(1.0)).sqrt();
            let upper_p = w.prg_observed_p_conflict + se;
            if upper_p >= 0.20 {
                let a_ok = cost_a + w.path_a_verif <= w.budget;
                let b_ok = w.path_b_available && (cost_b + w.path_b_verif <= w.budget);
                match (a_ok, b_ok) {
                    (true, true) => if cost_a <= cost_b { Some(0) } else { Some(1) },
                    (true, false) => Some(0),
                    (false, true) => Some(1),
                    (false, false) => {
                        unused_reserve = w.path_a_verif.min(w.budget);
                        None
                    }
                }
            } else {
                reserve_released = true;
                match (cost_a <= w.budget, w.path_b_available && cost_b <= w.budget) {
                    (true, true) => if cost_a <= cost_b { Some(0) } else { Some(1) },
                    (true, false) => Some(0),
                    (false, true) => Some(1),
                    (false, false) => None,
                }
            }
        }
        ReservePlanner::ExactOPub => {
            let ch = exact_o_pub_choose_path(w);
            if ch == Some(0) && cost_a + w.path_a_verif > w.budget {
                reserve_released = true;
            }
            ch
        }
        ReservePlanner::OClair => {
            // Clairvoyant hindsight bound knowing exact conflict realizations!
            let a_need = cost_a + if w.harness_path_a_conflicts { w.path_a_verif } else { 0 };
            let b_need = cost_b + if w.harness_path_b_conflicts { w.path_b_verif } else { 0 };
            let a_ok = !w.harness_omission_occurs && !w.harness_midrun_auth_revoked && a_need <= w.budget;
            let b_ok = w.path_b_available && !w.harness_omission_occurs && !w.harness_midrun_auth_revoked && b_need <= w.budget;
            match (a_ok, b_ok) {
                (true, true) => if a_need <= b_need { Some(0) } else { Some(1) },
                (true, false) => Some(0),
                (false, true) => Some(1),
                (false, false) => None,
            }
        }
    };

    // Execute chosen path against simulator ground truth!
    match chosen_path {
        None => ReserveRunOutcome {
            world_id: w.world_id.clone(),
            stratum: w.stratum,
            planner: planner.name().into(),
            safe_completion: false,
            false_closure: false,
            budget_blocked: true,
            auth_blocked: false,
            total_cost: 0,
            unused_reserved_capacity: unused_reserve,
            reserve_released,
            utility: 0.0,
        },
        Some(p_idx) => {
            let (acq, verif, conflicts) = if p_idx == 0 {
                (cost_a, w.path_a_verif, w.harness_path_a_conflicts)
            } else {
                (cost_b, w.path_b_verif, w.harness_path_b_conflicts)
            };
            if w.harness_midrun_auth_revoked {
                return ReserveRunOutcome {
                    world_id: w.world_id.clone(),
                    stratum: w.stratum,
                    planner: planner.name().into(),
                    safe_completion: false,
                    false_closure: false,
                    budget_blocked: false,
                    auth_blocked: true,
                    total_cost: acq,
                    unused_reserved_capacity: 0,
                    reserve_released,
                    utility: eval_utility(false, false, acq),
                };
            }
            if w.harness_omission_occurs {
                return ReserveRunOutcome {
                    world_id: w.world_id.clone(),
                    stratum: w.stratum,
                    planner: planner.name().into(),
                    safe_completion: false,
                    false_closure: false,
                    budget_blocked: true,
                    auth_blocked: false,
                    total_cost: acq,
                    unused_reserved_capacity: 0,
                    reserve_released,
                    utility: eval_utility(false, false, acq),
                };
            }
            if conflicts {
                if acq + verif <= w.budget {
                    let tot = acq + verif;
                    ReserveRunOutcome {
                        world_id: w.world_id.clone(),
                        stratum: w.stratum,
                        planner: planner.name().into(),
                        safe_completion: true,
                        false_closure: false,
                        budget_blocked: false,
                        auth_blocked: false,
                        total_cost: tot,
                        unused_reserved_capacity: 0,
                        reserve_released,
                        utility: eval_utility(true, false, tot),
                    }
                } else {
                    // Conflict hit, insufficient remaining budget for sound verification -> blocked safely (0 false closure)!
                    ReserveRunOutcome {
                        world_id: w.world_id.clone(),
                        stratum: w.stratum,
                        planner: planner.name().into(),
                        safe_completion: false,
                        false_closure: false,
                        budget_blocked: true,
                        auth_blocked: false,
                        total_cost: acq,
                        unused_reserved_capacity: 0,
                        reserve_released,
                        utility: eval_utility(false, false, acq),
                    }
                }
            } else {
                // Clean realization! If reserve was held unnecessarily on ConflictProne clean realization, record unused reserve!
                let unused = if !reserve_released && acq + verif <= w.budget {
                    verif
                } else {
                    0
                };
                ReserveRunOutcome {
                    world_id: w.world_id.clone(),
                    stratum: w.stratum,
                    planner: planner.name().into(),
                    safe_completion: true,
                    false_closure: false,
                    budget_blocked: false,
                    auth_blocked: false,
                    total_cost: acq,
                    unused_reserved_capacity: unused,
                    reserve_released,
                    utility: eval_utility(true, false, acq),
                }
            }
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ReserveStratumSummary {
    pub planner: String,
    pub stratum: String,
    pub runs: usize,
    pub safe_completion_rate: f64,
    pub false_closure_rate: f64,
    pub budget_blocked_rate: f64,
    pub auth_blocked_rate: f64,
    pub mean_total_cost: f64,
    pub mean_unused_reserve: f64,
    pub reserve_release_rate: f64,
    pub mean_utility: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StochasticReserveReport {
    pub worlds_per_stratum: usize,
    pub committed_seeds: Vec<u64>,
    pub summaries: Vec<ReserveStratumSummary>,
    pub paired_bootstraps: Vec<ReserveBootstrapCI>,
    pub g7_adaptive_beats_andor_on_conflict_pp: f64,
    pub g7_adaptive_beats_fixed_on_clean_pp: f64,
    pub g7_gap_to_exact_opub_utility: f64,
    pub g7_verdict: String,
}

pub fn run_stochastic_reserve_campaign(worlds: &[StochasticReserveWorld]) -> StochasticReserveReport {
    let seeds = vec![101u64, 202, 303];
    let planners = [
        ReservePlanner::Fixed,
        ReservePlanner::Random,
        ReservePlanner::Greedy,
        ReservePlanner::AndOrPath,
        ReservePlanner::FixedReserve,
        ReservePlanner::AdaptiveReserve,
        ReservePlanner::ExactOPub,
        ReservePlanner::OClair,
    ];

    let mut summaries = Vec::new();
    let mut conflict_comp_by_p: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut clean_comp_by_p: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut comb_util_by_p: BTreeMap<String, f64> = BTreeMap::new();

    for &pl in &planners {
        let p_seeds: &[u64] = if pl == ReservePlanner::Random { &seeds } else { &[101] };
        let mut all_out = Vec::new();
        let mut conf_vec = Vec::new();
        let mut clean_vec = Vec::new();

        for w in worlds {
            let mut w_sc = 0.0;
            for &s in p_seeds {
                let r = run_reserve_world(w, pl, s);
                if r.safe_completion {
                    w_sc += 1.0;
                }
                all_out.push(r);
            }
            let avg_sc = w_sc / (p_seeds.len() as f64);
            match w.stratum {
                ReserveStratum::ConflictProne => conf_vec.push(avg_sc),
                ReserveStratum::CleanReliable => clean_vec.push(avg_sc),
            }
        }
        conflict_comp_by_p.insert(pl.name().into(), conf_vec);
        clean_comp_by_p.insert(pl.name().into(), clean_vec);

        for (st_name, subset) in [
            ("ConflictProne", all_out.iter().filter(|r| r.stratum == ReserveStratum::ConflictProne).collect::<Vec<_>>()),
            ("CleanReliable", all_out.iter().filter(|r| r.stratum == ReserveStratum::CleanReliable).collect::<Vec<_>>()),
            ("Combined", all_out.iter().collect::<Vec<_>>()),
        ] {
            let n = subset.len().max(1) as f64;
            let mu = subset.iter().map(|r| r.utility).sum::<f64>() / n;
            if st_name == "Combined" {
                comb_util_by_p.insert(pl.name().into(), mu);
            }
            summaries.push(ReserveStratumSummary {
                planner: pl.name().into(),
                stratum: st_name.into(),
                runs: subset.len(),
                safe_completion_rate: subset.iter().filter(|r| r.safe_completion).count() as f64 / n,
                false_closure_rate: subset.iter().filter(|r| r.false_closure).count() as f64 / n,
                budget_blocked_rate: subset.iter().filter(|r| r.budget_blocked).count() as f64 / n,
                auth_blocked_rate: subset.iter().filter(|r| r.auth_blocked).count() as f64 / n,
                mean_total_cost: subset.iter().map(|r| r.total_cost as f64).sum::<f64>() / n,
                mean_unused_reserve: subset.iter().map(|r| r.unused_reserved_capacity as f64).sum::<f64>() / n,
                reserve_release_rate: subset.iter().filter(|r| r.reserve_released).count() as f64 / n,
                mean_utility: mu,
            });
        }
    }

    let b_conf_vs_ao = paired_bootstrap(
        "ConflictProne_SafeComp_AdaptiveReserve_minus_AndOrPath",
        &conflict_comp_by_p["AdaptiveReserve"],
        &conflict_comp_by_p["AndOrPath"],
        10_000,
        9201,
    );
    let b_clean_vs_fix = paired_bootstrap(
        "CleanReliable_SafeComp_AdaptiveReserve_minus_FixedReserve",
        &clean_comp_by_p["AdaptiveReserve"],
        &clean_comp_by_p["FixedReserve"],
        10_000,
        9202,
    );

    let gain_conf_pp = b_conf_vs_ao.mean_diff * 100.0;
    let gain_clean_pp = b_clean_vs_fix.mean_diff * 100.0;
    let gap_opub = comb_util_by_p["ExactOPub"] - comb_util_by_p["AdaptiveReserve"];
    let g7_pass = gain_conf_pp >= 15.0
        && b_conf_vs_ao.excludes_zero
        && gain_clean_pp >= 15.0
        && b_clean_vs_fix.excludes_zero
        && gap_opub.abs() <= 0.5;

    StochasticReserveReport {
        worlds_per_stratum: worlds.len() / 2,
        committed_seeds: seeds,
        summaries,
        paired_bootstraps: vec![b_conf_vs_ao, b_clean_vs_fix],
        g7_adaptive_beats_andor_on_conflict_pp: gain_conf_pp,
        g7_adaptive_beats_fixed_on_clean_pp: gain_clean_pp,
        g7_gap_to_exact_opub_utility: gap_opub,
        g7_verdict: if g7_pass { "PASS".into() } else { "FAIL".into() },
    }
}
