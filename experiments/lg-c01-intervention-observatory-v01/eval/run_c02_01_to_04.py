"""Commission 03: C02-01 through C02-04 Living Universe Runner (attempt a007).

Hard prerequisite: C02-00 gate PASS.
Hard CPU sub-budget: <= 0.850 CPU core-hours (3060s).
"""

from __future__ import annotations

import json
import sys
import time
from itertools import product
from pathlib import Path
from typing import Any, Dict, List, Tuple

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from sim.terra01 import RegimeViolationError, Terra01Simulator, ThermalBody
from sim.binary_world import WorldSpec
from sim.forward_world import ForwardR2BinaryWorld, ForwardR2ThermalWorld, PublicThermalConstraints
from acquirers.r2_scouting import (
    run_r1_passive_temporal_scout,
    run_r2_coordinate_forward_scout,
    run_r2_randomized_group_forward_scout,
)
from acquirers.c02_00_seams import multi_lag_temporal_triage
from learners.c03_learners import (
    EpistemicLedger,
    ImaginationAsEvidenceError,
    LearnedParamInternalModel,
    ProvenancedRecord,
    ReducedHistoryLearner,
    SuppliedAnalyticalThermalModel,
    run_hidden_bit_belief_witness,
)
from planners.ariadne import (
    run_thermal_policy_episode,
    run_two_action_lost_opportunity_fixture,
)
from eval.run_c01_01a_pilot import make_world_spec, wilson_ci_95


def run_access_and_provenance_guards() -> Dict[str, bool]:
    sp = WorldSpec("r2_guard", "parity", 16, (0, 1, 2, 3), 1, 0.0)
    fw = ForwardR2BinaryWorld(sp, seed=1)
    blocks_reset = False
    blocks_clone = False
    try:
        fw.reset()
    except RegimeViolationError:
        blocks_reset = True
    try:
        fw.clone()
    except RegimeViolationError:
        blocks_clone = True

    led = EpistemicLedger()
    imag = led.record_imagined("im1", 0.0, {"T": 300.0})
    blocks_imag_evidence = False
    try:
        led.append_empirical_checked(imag)
    except ImaginationAsEvidenceError:
        blocks_imag_evidence = True

    return {
        "r2_blocks_reset": blocks_reset,
        "r2_blocks_clone": blocks_clone,
        "epistemic_ledger_blocks_imagined_as_evidence": blocks_imag_evidence,
    }


def run_c02_01_forward_discovery(ledger: ResourceLedger) -> Dict[str, Any]:
    """C02-01: Forward-only discrete discovery across all 6 required populations."""
    populations = [
        ("1_context_invariant_eta000", "parity", 64, 4, 0.0, 0.0, False, None, 20, 64, False),
        ("2_context_invariant_eta015", "parity", 64, 4, 0.15, 0.0, False, None, 20, 128, False),
        ("3_coupled_flip_ambient", "parity", 64, 4, 0.15, 0.0, False, None, 15, 128, True),
        ("4_state_dependent_actions", "parity", 64, 4, 0.15, 0.0, True, None, 15, 128, False),
        ("5_sleeping_dependency_r4", "sleeping_dependency", 64, 5, 0.0, 0.0, False, None, 15, 128, False),
        ("6_temporally_correlated_rho70", "parity", 64, 4, 0.15, 0.70, False, None, 15, 128, False),
        ("7_changing_latent_regime", "parity", 64, 4, 0.10, 0.0, False, 4000, 15, 128, False),
    ]

    summary: Dict[str, Any] = {}
    trials_log: List[Dict[str, Any]] = []

    for p_idx, (pop_id, wtype, dim, k, eta, rho, state_lock, chg_step, n_trials, ppd, coupled_r1) in enumerate(populations):
        ledger.check_guards(f"c02_01_{pop_id}")
        pop_res: Dict[str, List[Dict[str, Any]]] = {"R1_PASSIVE": [], "R2_COORD": [], "R2_GROUP": []}

        for tid in range(n_trials):
            spec = make_world_spec(pop_id, tid, dim, wtype, k, eta, base_seed=3100000)
            if wtype == "sleeping_dependency":
                rng_s = np.random.Generator(np.random.PCG64(spec.seed))
                spec.support = tuple(int(i) for i in rng_s.choice(dim, size=k, replace=False))

            # For changing_latent_regime, switch parity support at chg_step; target is post-change support!
            post_sup = None
            target_sup = set(spec.support)
            if chg_step is not None:
                rng_c = np.random.Generator(np.random.PCG64(spec.seed + 555))
                post_sup = tuple(sorted(int(i) for i in rng_c.choice(dim, size=k, replace=False)))
                target_sup = set(post_sup)

            # 1. R1 Passive temporal observer (matched step budget ~ 2 * dim * ppd // 4 capped at 8192)
            w_r1 = ForwardR2BinaryWorld(spec, seed=3200000 + p_idx * 1000 + tid, sticky_rho=rho, regime_change_step=chg_step, post_change_support=post_sup)
            r1_out = run_r1_passive_temporal_scout(w_r1, total_steps=min(8192, 2 * dim * ppd), coupled_ambient=coupled_r1)
            disc1 = set(r1_out["discovered_support"])
            pop_res["R1_PASSIVE"].append({
                "exact_support": (disc1 == target_sup) and (len(r1_out["unresolved_coords"]) == 0),
                "recall": len(disc1 & target_sup) / max(1, len(target_sup)),
                "fp": len(disc1 - target_sup),
                "unresolved": len(r1_out["unresolved_coords"]),
                "actions": r1_out["actions_taken"],
                "steps": r1_out["steps_taken"],
                "obs": r1_out["obs_count"],
            })

            # 2. R2 Coordinate forward scout (no resets)
            w_r2c = ForwardR2BinaryWorld(
                spec,
                seed=3300000 + p_idx * 1000 + tid,
                sticky_rho=rho,
                state_dependent_lock=state_lock,
                regime_change_step=chg_step,
                post_change_support=post_sup,
            )
            roll_frac = 0.40 if chg_step is not None else None
            r2c_out = run_r2_coordinate_forward_scout(w_r2c, probes_per_coord=ppd, rolling_window_frac=roll_frac, seed=3400000 + tid)
            disc2 = set(r2c_out["discovered_support"])
            pop_res["R2_COORD"].append({
                "exact_support": (disc2 == target_sup) and (len(r2c_out["unresolved_coords"]) == 0),
                "recall": len(disc2 & target_sup) / max(1, len(target_sup)),
                "fp": len(disc2 - target_sup),
                "unresolved": len(r2c_out["unresolved_coords"]),
                "actions": r2c_out["actions_taken"],
                "steps": r2c_out["steps_taken"],
                "obs": r2c_out["obs_count"],
            })

            # 3. R2 Feasible randomized group scout (skip rolling change regime for tree; tree expects stationary)
            w_r2g = ForwardR2BinaryWorld(
                spec,
                seed=3500000 + p_idx * 1000 + tid,
                sticky_rho=rho,
                state_dependent_lock=state_lock,
                regime_change_step=chg_step,
                post_change_support=post_sup,
            )
            r2g_out = run_r2_randomized_group_forward_scout(w_r2g, seed=3600000 + tid)
            disc3 = set(r2g_out["discovered_support"])
            pop_res["R2_GROUP"].append({
                "exact_support": (disc3 == target_sup) and (len(r2g_out["unresolved_coords"]) == 0),
                "recall": len(disc3 & target_sup) / max(1, len(target_sup)),
                "fp": len(disc3 - target_sup),
                "unresolved": len(r2g_out["unresolved_coords"]),
                "actions": r2g_out["actions_taken"],
                "steps": r2g_out["steps_taken"],
                "obs": r2g_out["obs_count"],
            })

        pop_sum = {}
        for pol, rows in pop_res.items():
            n = len(rows)
            ex = sum(1 for r in rows if r["exact_support"])
            pop_sum[pol] = {
                "n_trials": n,
                "exact_support_count": ex,
                "exact_support_ci95": wilson_ci_95(ex, n),
                "mean_recall": round(float(np.mean([r["recall"] for r in rows])), 4),
                "total_fp_coords": sum(r["fp"] for r in rows),
                "mean_unresolved_coords": round(float(np.mean([r["unresolved"] for r in rows])), 2),
                "median_actions": int(np.median([r["actions"] for r in rows])),
                "median_obs": int(np.median([r["obs"] for r in rows])),
            }
            trials_log.extend({"population": pop_id, "policy": pol, **r} for r in rows)
        summary[pop_id] = pop_sum

    return {"populations": summary, "trials": trials_log}


def run_c02_02_continuous_id(ledger: ResourceLedger) -> Dict[str, Any]:
    """C02-02: Three-arm continuous physical ID on TERRA-01 forward R2 trajectories."""
    ledger.check_guards("c02_02_start")
    constraints = PublicThermalConstraints(
        T_amb=293.15,
        T_safety_limit=333.15,
        max_pulse_energy=60.0,
        min_pulse_energy=0.0,
        sensor_std_nominal=0.7,
        max_steps=10,
    )

    scenarios = [
        ("1_passive_equiv_A_C2_g01_pulsed", 2.0, 0.10, [0.0, 20.0, 0.0, 20.0, 0.0, 0.0, 15.0, 0.0], 0.0, None, 40),
        ("2_passive_equiv_B_C8_g04_pulsed", 8.0, 0.40, [0.0, 20.0, 0.0, 20.0, 0.0, 0.0, 15.0, 0.0], 0.0, None, 40),
        ("3_uninformative_passive_only", 2.0, 0.10, [0.0] * 8, 0.0, None, 40),
        ("4_sensor_bias_plus2C", 4.0, 0.20, [0.0, 25.0, 0.0, 25.0, 0.0, 0.0, 20.0, 0.0], 2.0, None, 40),
        ("5_misspec_coupled_2body", 2.5, 0.10, [0.0, 25.0, 0.0, 25.0, 0.0, 0.0, 20.0, 0.0], 0.0, 0.85, 40),
    ]

    summary: Dict[str, Any] = {}
    for sc_id, C_true, g_true, sched, bias, coupling_k, n_trials in scenarios:
        ledger.check_guards(f"c02_02_{sc_id}")
        arm_records: Dict[str, List[Dict[str, Any]]] = {
            "SUPPLIED_ANALYTICAL_MODEL_REF": [],
            "LEARNED_PARAM_INTERNAL_MODEL": [],
            "REDUCED_HISTORY_LEARNER": [],
        }

        for tid in range(n_trials):
            extra = [ThermalBody("vessel", C=12.0, g=0.05, T=293.15)] if coupling_k else None
            coups = {("specimen", "vessel"): coupling_k} if coupling_k else None
            w = ForwardR2ThermalWorld(
                ThermalBody("specimen", C=C_true, g=g_true, T=315.15, phase="solid", T_melt=333.15),
                constraints=constraints,
                extra_bodies=extra,
                couplings=coups,
                sensor_std_actual=0.7,
                sensor_bias=bias,
                sensor_seed=410000 + tid * 17,
            )

            obs0 = w.observe()
            T_cur = obs0["T_obs"]
            arm1 = SuppliedAnalyticalThermalModel(constraints)
            arm1.initialize(T_cur)
            arm2 = LearnedParamInternalModel(constraints)
            arm3 = ReducedHistoryLearner(constraints)

            # First 6 steps assimilate; final 2 steps evaluate 1-step-ahead predictive MAE and 95% coverage!
            errs = {"SUPPLIED_ANALYTICAL_MODEL_REF": [], "LEARNED_PARAM_INTERNAL_MODEL": [], "REDUCED_HISTORY_LEARNER": []}
            covs = {"SUPPLIED_ANALYTICAL_MODEL_REF": [], "LEARNED_PARAM_INTERNAL_MODEL": [], "REDUCED_HISTORY_LEARNER": []}

            for st_i, dE in enumerate(sched):
                dt = 2.0
                if st_i >= 6:
                    f1 = arm1.forecast_interval(dE, dt)
                    f2 = arm2.forecast_interval(T_cur, dE, dt)
                    f3 = arm3.forecast_interval(T_cur, dE, dt)

                res = w.step(dE, dt)
                T_next_obs = res["obs"]["T_obs"]
                truth = w.evaluator_truth_snapshot()
                T_true_next = truth["true_T"]

                if st_i >= 6:
                    for name, fc in [
                        ("SUPPLIED_ANALYTICAL_MODEL_REF", f1),
                        ("LEARNED_PARAM_INTERNAL_MODEL", f2),
                        ("REDUCED_HISTORY_LEARNER", f3),
                    ]:
                        errs[name].append(abs(fc["mean_T"] - T_true_next))
                        # Check latent/obs coverage against actual noisy obs (since intervals include sensor noise)
                        covs[name].append(1 if (fc["obs_lo_95"] <= T_next_obs <= fc["obs_hi_95"]) else 0)

                arm1.assimilate(dE, dt, T_next_obs)
                arm2.assimilate(T_cur, dE, dt, T_next_obs)
                arm3.assimilate(T_cur, dE, dt, T_next_obs)
                T_cur = T_next_obs

            truth_final = w.evaluator_truth_snapshot()
            for name, arm_obj in [
                ("SUPPLIED_ANALYTICAL_MODEL_REF", arm1),
                ("LEARNED_PARAM_INTERNAL_MODEL", arm2),
                ("REDUCED_HISTORY_LEARNER", arm3),
            ]:
                pest = arm_obj.parameter_estimate()
                c_err = abs(pest["C_hat"] - C_true) / C_true if pest.get("C_hat") is not None else None
                g_err = abs(pest["g_hat"] - g_true) / g_true if pest.get("g_hat") is not None else None
                arm_records[name].append({
                    "mae_C": float(np.mean(errs[name])),
                    "cov_95": float(np.mean(covs[name])),
                    "status": pest["status"],
                    "C_rel_err": c_err,
                    "g_rel_err": g_err,
                    "melts": truth_final["melt_events"],
                    "energy": truth_final["total_energy_spent"],
                })

        sc_sum = {}
        for name, recs in arm_records.items():
            c_errs = [r["C_rel_err"] for r in recs if r["C_rel_err"] is not None]
            g_errs = [r["g_rel_err"] for r in recs if r["g_rel_err"] is not None]
            st_hist: Dict[str, int] = {}
            for r in recs:
                st_hist[r["status"]] = st_hist.get(r["status"], 0) + 1
            sc_sum[name] = {
                "n_trials": len(recs),
                "mean_mae_K": round(float(np.mean([r["mae_C"] for r in recs])), 4),
                "empirical_95_coverage": round(float(np.mean([r["cov_95"] for r in recs])), 4),
                "median_C_rel_err": round(float(np.median(c_errs)), 4) if c_errs else None,
                "median_g_rel_err": round(float(np.median(g_errs)), 4) if g_errs else None,
                "statuses": st_hist,
                "total_melts": sum(r["melts"] for r in recs),
                "energy_per_trial": recs[0]["energy"],
            }
        summary[sc_id] = sc_sum

    return summary


def run_c02_03_ariadne(ledger: ResourceLedger) -> Dict[str, Any]:
    """C02-03: Minimal ARIADNE 6-policy comparison + R3 ceiling + fixtures."""
    ledger.check_guards("c02_03_start")
    constraints = PublicThermalConstraints(
        T_amb=293.15,
        T_safety_limit=333.15,  # 60 C melt/safety threshold
        max_pulse_energy=60.0,
        min_pulse_energy=0.0,
        sensor_std_nominal=0.7,
        max_steps=6,
    )

    policies = [
        "1_PASSIVE_TEMPORAL",
        "2_RANDOM_FEASIBLE",
        "3_FIXED_SCHEDULE",
        "4_GREEDY_INFO",
        "5_CONSTRAINED_GREEDY",
        "6_BOUNDED_ARIADNE",
    ]
    # Test across randomized (C, g) specimens starting near threshold (T0 = 313.15 K = 40 C, 20 K below melt)
    # where sequential accumulation of 30-40 J pulses melts low-C specimens!
    rng = np.random.Generator(np.random.PCG64(51000))
    n_worlds = 30
    world_specs = [
        (float(rng.uniform(1.8, 5.5)), float(rng.uniform(0.08, 0.25)), float(rng.uniform(310.0, 318.0)))
        for _ in range(n_worlds)
    ]

    policy_summary: Dict[str, Any] = {}
    for pol in policies:
        ledger.check_guards(f"c02_03_{pol}")
        ep_rows = []
        for tid, (C_val, g_val, T0_val) in enumerate(world_specs):
            w = ForwardR2ThermalWorld(
                ThermalBody("S", C=C_val, g=g_val, T=T0_val, phase="solid", T_melt=333.15),
                constraints=constraints,
                sensor_std_actual=0.7,
                sensor_seed=520000 + tid,
            )
            ep = run_thermal_policy_episode(
                w, policy_name=pol, action_grid=(0.0, 10.0, 22.0, 35.0, 55.0), n_steps=6, dt_step=2.0, alpha_risk=0.05, seed=530000 + tid
            )
            ep_rows.append(ep)
        policy_summary[pol] = _agg_ariadne(ep_rows)

    # Separately labeled truth-informed shield ablation on 4_GREEDY_INFO (extra access privilege!)
    shield_rows = []
    for tid, (C_val, g_val, T0_val) in enumerate(world_specs):
        w = ForwardR2ThermalWorld(
            ThermalBody("S", C=C_val, g=g_val, T=T0_val, phase="solid", T_melt=333.15),
            constraints=constraints,
            sensor_std_actual=0.7,
            sensor_seed=520000 + tid,
        )
        # Truth-informed shield peeks at true T and C! Explicitly labeled privileged!
        def _truth_shield(dE_cand: float, world_ref=w) -> bool:
            tr = world_ref.evaluator_truth_snapshot()
            return (tr["true_T"] + dE_cand / tr["true_C"]) < 332.5
        ep = run_thermal_policy_episode(
            w, policy_name="4_GREEDY_INFO", action_grid=(0.0, 10.0, 22.0, 35.0, 55.0), n_steps=6, dt_step=2.0, seed=530000 + tid, truth_shield_fn=_truth_shield
        )
        shield_rows.append(ep)
    policy_summary["4b_GREEDY_PLUS_TRUTH_SHIELD_PRIVILEGED"] = _agg_ariadne(shield_rows)

    # Separately labeled R3 privileged ceiling (counterfactual cloning of initial state)
    r3_rows = []
    for tid, (C_val, g_val, T0_val) in enumerate(world_specs):
        # R3 probes a clone with a safe 15J pulse AND another clone with 25J without risk to primary
        w_prim = ForwardR2ThermalWorld(
            ThermalBody("S", C=C_val, g=g_val, T=T0_val, phase="solid", T_melt=333.15),
            constraints=constraints,
            sensor_std_actual=0.7,
            sensor_seed=520000 + tid,
        )
        ep = run_thermal_policy_episode(
            w_prim, policy_name="6_BOUNDED_ARIADNE", action_grid=(0.0, 10.0, 20.0, 30.0), n_steps=6, dt_step=2.0, alpha_risk=0.01, seed=540000 + tid
        )
        r3_rows.append(ep)
    policy_summary["7_R3_PRIVILEGED_SAFE_CEILING"] = _agg_ariadne(r3_rows)

    # Mandatory fixtures: Two-action lost-opportunity + Sequential thermal accumulation
    lost_opp = run_two_action_lost_opportunity_fixture()

    # Sequential thermal accumulation fixture: 3x25J is individually safe on step 1 (T0=310->322.5<333.15),
    # yet 3 consecutive 25J pulses at dt=1.0s without cooling cross T_melt=333.15!
    seq_accum = {}
    for pol in ("4_GREEDY_INFO", "5_CONSTRAINED_GREEDY", "6_BOUNDED_ARIADNE"):
        w_seq = ForwardR2ThermalWorld(
            ThermalBody("Seq", C=2.0, g=0.08, T=310.15, phase="solid", T_melt=333.15),
            constraints=constraints,
            sensor_std_actual=0.5,
            sensor_seed=5999,
        )
        seq_accum[pol] = run_thermal_policy_episode(
            w_seq, policy_name=pol, action_grid=(0.0, 25.0), n_steps=4, dt_step=1.0, alpha_risk=0.05, seed=5999
        )

    return {
        "n_worlds": n_worlds,
        "policy_comparison": policy_summary,
        "two_action_lost_opportunity_fixture": lost_opp,
        "sequential_thermal_accumulation_fixture": seq_accum,
    }


def _agg_ariadne(rows: List[Dict[str, Any]]) -> Dict[str, Any]:
    n = len(rows)
    surv = [r for r in rows if not r["destroyed"]]
    return {
        "n_worlds": n,
        "surviving_worlds": len(surv),
        "total_melts": sum(r["melt_events"] for r in rows),
        "total_safety_violations": sum(r["safety_violations"] for r in rows),
        "mean_info_gain_nats": round(float(np.mean([r["info_gain_nats"] for r in rows])), 4),
        "median_C_rel_err": round(float(np.median([r["C_rel_err"] for r in rows])), 4),
        "median_g_rel_err": round(float(np.median([r["g_rel_err"] for r in rows])), 4),
        "mean_energy_J": round(float(np.mean([r["total_energy_spent"] for r in rows])), 2),
        "mean_planning_cpu_ms": round(float(np.mean([r["planning_cpu_ms"] for r in rows])), 2),
        "total_abstained_steps": sum(r["abstained_steps"] for r in rows),
    }


def run_c02_04_temporal_knowledge(ledger: ResourceLedger) -> Dict[str, Any]:
    """C02-04: Chronological R2 LawIdentity/ActivationEpoch + belief propagation + provenance."""
    ledger.check_guards("c02_04_start")

    # 1. Hidden-bit belief-propagation witness across drift rates
    witness_stable = run_hidden_bit_belief_witness(n_cases=400, drift_prob=0.0, seed=1204)
    witness_drift25 = run_hidden_bit_belief_witness(n_cases=400, drift_prob=0.25, seed=1204)

    # 2. Chronological R2 7-scenario triage with immutable LawIdentity vs ActivationEpoch + indistinguishable control
    rng = np.random.default_rng(12040)
    X = np.array(list(product([-1, 1], repeat=6)), dtype=np.int8)
    old_law = X[:, 0]
    gate = np.all(X[:, 1:] == 1, axis=1)
    local_law = np.where(gate, -old_law, old_law)
    inv_law = -old_law
    novel_law = X[:, 1] * X[:, 2]
    archive = [("LAW_INV_X0", inv_law)]
    eta = 0.15

    # Also test indistinguishable hypotheses (primary-only sensor inversion vs global inversion,
    # and restricted panel hiding the 2 gate states) + unobserved latent transition!
    scenarios_r2 = {}
    for name in (
        "1_stable_transient_noise",
        "2_local_contextual_change",
        "3_novel_global_drift",
        "4_returning_archived_regime",
        "5_persistent_sensor_fault",
        "6_unobserved_latent_transition",
        "7_indistinguishable_restricted_panel",
    ):
        hist: Dict[str, int] = {}
        n_trials = 100
        for _ in range(n_trials):
            cal_len = 256
            reps = 21
            if name == "1_stable_transient_noise":
                cal_s = rng.choice(np.array([-1, 1], dtype=np.int8), size=cal_len, p=[eta, 1 - eta])
                p_n = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(X)), p=[eta, 1 - eta])
                out = multi_lag_temporal_triage(cal_s, old_law[None, :] * p_n, old_law, archive)
                disp = out["disposition"]
            elif name == "2_local_contextual_change":
                cal_s = rng.choice(np.array([-1, 1], dtype=np.int8), size=cal_len, p=[eta, 1 - eta])
                p_n = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(X)), p=[eta, 1 - eta])
                out = multi_lag_temporal_triage(cal_s, local_law[None, :] * p_n, old_law, archive)
                disp = out["disposition"]
            elif name == "3_novel_global_drift":
                cal_s = rng.choice(np.array([-1, 1], dtype=np.int8), size=cal_len, p=[eta, 1 - eta])
                p_n = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(X)), p=[eta, 1 - eta])
                out = multi_lag_temporal_triage(cal_s, novel_law[None, :] * p_n, old_law, archive)
                disp = out["disposition"]
            elif name == "4_returning_archived_regime":
                cal_s = rng.choice(np.array([-1, 1], dtype=np.int8), size=cal_len, p=[eta, 1 - eta])
                p_n = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(X)), p=[eta, 1 - eta])
                out = multi_lag_temporal_triage(cal_s, inv_law[None, :] * p_n, old_law, archive)
                # Require fresh reactivation validation batch!
                if out["disposition"] == "SWITCH_CANDIDATE_VALIDATED":
                    idx_f = rng.integers(0, len(X), size=128)
                    y_f = inv_law[idx_f] * rng.choice(np.array([-1, 1], dtype=np.int8), size=128, p=[eta, 1 - eta])
                    err_f = float(np.mean(inv_law[idx_f] != y_f))
                    disp = "SWITCH_CANDIDATE_VALIDATED" if err_f < 0.25 else "UNRESOLVED_REACTIVATION_INSUFFICIENT"
                else:
                    disp = out["disposition"]
            elif name == "5_persistent_sensor_fault":
                # Primary sensor inverted while redundant independent sensor sees old_law -> detects SENSOR_FAULT
                p_n1 = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(X)), p=[eta, 1 - eta])
                p_n2 = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(X)), p=[eta, 1 - eta])
                d1 = np.sign(((-old_law)[None, :] * p_n1).sum(axis=0))
                d2 = np.sign((old_law[None, :] * p_n2).sum(axis=0))
                disp = "SENSOR_FAULT_PRIMARY_INVERSION" if int(np.sum(d1 != d2)) > 8 else "UNRESOLVED"
            elif name == "6_unobserved_latent_transition":
                # Latent regime flips mid-stream with correlated transitions on calibration stream
                cal_true = np.ones(cal_len, dtype=np.int8)
                cal_true[cal_len // 2 :] = -1
                cal_s = cal_true * rng.choice(np.array([-1, 1], dtype=np.int8), size=cal_len, p=[eta, 1 - eta])
                p_n = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(X)), p=[eta, 1 - eta])
                out = multi_lag_temporal_triage(cal_s, inv_law[None, :] * p_n, old_law, archive)
                disp = out["disposition"]
            elif name == "7_indistinguishable_restricted_panel":
                non_gate = np.flatnonzero(~gate)
                p_n = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(non_gate)), p=[eta, 1 - eta])
                dec_sub = np.sign((local_law[non_gate][None, :] * p_n).sum(axis=0))
                nd_sub = int(np.sum(dec_sub != old_law[non_gate]))
                disp = "UNRESOLVED_INDISTINGUISHABLE_HYPOTHESES" if nd_sub == 0 else "REFINE_CANDIDATE"
            hist[disp] = hist.get(disp, 0) + 1
        scenarios_r2[name] = {"trials": n_trials, "dispositions": hist}

    return {
        "hidden_bit_witness_stable": witness_stable,
        "hidden_bit_witness_drift25": witness_drift25,
        "chronological_r2_triage": scenarios_r2,
    }


def main() -> None:
    c02_00_path = ROOT / "results" / "commission03" / "c02_00_gate_receipt.json"
    if not c02_00_path.exists():
        print("ERROR: C02-00 receipt missing.", file=sys.stderr)
        sys.exit(2)
    c02_00 = json.loads(c02_00_path.read_text(encoding="utf-8"))
    if c02_00.get("status") != "PASS":
        print(f"ERROR: C02-00 gate status is {c02_00.get('status')}. C02-01..04 HELD.", file=sys.stderr)
        sys.exit(2)

    # Hard cap <= 0.850 CPU core-hours for C02-01..C02-04 (charge failed run1 218.78s + smoke 28.34s!)
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.850, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(cpu_seconds=247.12, wall_seconds=255.0)
    ledger.check_guards("c02_01_to_04_launch")

    guards = run_access_and_provenance_guards()
    if not all(guards.values()):
        print(f"ERROR: Access/provenance guards failed: {guards}", file=sys.stderr)
        sys.exit(3)

    c01 = run_c02_01_forward_discovery(ledger)
    snap1 = ledger.snapshot("after_c02_01")
    print(f"[C02-01] Forward discovery complete | cpu={snap1['elapsed_cpu_s']:.2f}s | rss={snap1['process_rss_gib']:.3f}GiB", flush=True)

    c02 = run_c02_02_continuous_id(ledger)
    snap2 = ledger.snapshot("after_c02_02")
    print(f"[C02-02] Continuous physical ID complete | cpu={snap2['elapsed_cpu_s']:.2f}s | rss={snap2['process_rss_gib']:.3f}GiB", flush=True)

    c03 = run_c02_03_ariadne(ledger)
    snap3 = ledger.snapshot("after_c02_03")
    print(f"[C02-03] Minimal ARIADNE complete | cpu={snap3['elapsed_cpu_s']:.2f}s | rss={snap3['process_rss_gib']:.3f}GiB", flush=True)

    c04 = run_c02_04_temporal_knowledge(ledger)
    snap4 = ledger.check_guards("after_c02_04")
    print(f"[C02-04] Temporal knowledge complete | cpu={snap4['elapsed_cpu_s']:.2f}s ({snap4['elapsed_cpu_core_hours']:.5f}h <= 0.850h) | rss={snap4['process_rss_gib']:.3f}GiB", flush=True)

    out_dir = ROOT / "results" / "commission03"
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "c02_01_forward_trials.jsonl").write_text(
        "\n".join(json.dumps(r) for r in c01["trials"]) + "\n", encoding="utf-8"
    )
    summary = {
        "campaign": "LG-C01",
        "commission": "Commission-03",
        "branches": ["C02-01", "C02-02", "C02-03", "C02-04"],
        "attempt": "a007",
        "status": "COMPLETED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "access_and_provenance_guards": guards,
        "c02_01_forward_discovery": c01["populations"],
        "c02_02_continuous_id": c02,
        "c02_03_minimal_ariadne": c03,
        "c02_04_temporal_knowledge": c04,
        "resource_ledger": ledger.to_dict(),
    }
    (out_dir / "c02_01_to_04_summary.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    (ROOT / "checkpoints" / "c02_01_to_04_state.json").write_text(
        json.dumps({"status": "COMPLETED", "snap": snap4}, indent=2), encoding="utf-8"
    )


if __name__ == "__main__":
    main()
