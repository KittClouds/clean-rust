"""C02-03 Minimal ARIADNE Planner & Six-Policy Comparison + R3 Privileged Ceiling.

Compares 6 R2 policies under matched budgets on ForwardR2ThermalWorld:
1. PASSIVE_TEMPORAL (0 J pulses)
2. RANDOM_FEASIBLE
3. FIXED_SCHEDULE
4. GREEDY_INFO (1-step Fisher/MI gain, no safety constraint)
5. CONSTRAINED_GREEDY (1-step info gain + 1-step belief safety bound)
6. BOUNDED_ARIADNE (h=2 finite-horizon belief rollout + interior trajectory safety barrier)
Plus separately labeled:
7. R3_PRIVILEGED_CEILING (separately tagged counterfactual access)
And tests a truth-informed shield as a separately labeled extra-privilege ablation.
"""

from __future__ import annotations

import copy
import math
import time
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from learners.c03_learners import EpistemicLedger, SuppliedAnalyticalThermalModel


def _posterior_entropy(weights: np.ndarray) -> float:
    w = weights[weights > 1e-12]
    return float(-np.sum(w * np.log(w)))


def _expected_one_step_info_gain(
    model: SuppliedAnalyticalThermalModel,
    dE: float,
    dt: float,
    n_quad: int = 9,
) -> Tuple[float, float]:
    """Compute expected mutual information I(theta; o_{t+1} | b_t, a) and max P(unsafe) using
    ONLY learner-owned belief weights (never evaluator simulator!).
    """
    assert model.last_T_post_particles is not None
    T_pred, T_peak = model.predict_step_particles(model.last_T_post_particles, dE, dt)
    p_unsafe = float(np.sum(model.weights[T_peak >= model.constraints.T_safety_limit]))
    sigma = max(0.25, model.constraints.sensor_std_nominal)

    # Gauss-Hermite-like quadrature over possible noisy observations
    z_grid = np.linspace(-2.5, 2.5, n_quad)
    dz_w = np.exp(-0.5 * z_grid ** 2)
    dz_w /= np.sum(dz_w)

    h_prior = _posterior_entropy(model.weights)
    # Approximate E[H(theta | o)] by sampling representative components (weighted)
    # Top-24 highest-weight particles keep planning fast and purely belief-based
    top_k = min(24, len(model.weights))
    top_idx = np.argpartition(model.weights, -top_k)[-top_k:]
    w_top = model.weights[top_idx]
    w_top = w_top / np.sum(w_top)

    exp_h_post = 0.0
    for idx, wi in zip(top_idx, w_top):
        mu_i = T_pred[idx]
        for z, pz in zip(z_grid, dz_w):
            y_obs = mu_i + sigma * z
            log_lik = -0.5 * (((y_obs - T_pred) / sigma) ** 2)
            log_post = np.log(np.maximum(model.weights, 1e-300)) + log_lik
            log_post -= np.max(log_post)
            post = np.exp(log_post)
            post /= np.sum(post)
            exp_h_post += float(wi * pz) * _posterior_entropy(post)
    mi = max(0.0, h_prior - exp_h_post)
    return mi, p_unsafe


def _ariadne_horizon2_value(
    model: SuppliedAnalyticalThermalModel,
    a1: float,
    dt: float,
    action_grid: Sequence[float],
    alpha_risk: float,
    steps_remaining: int,
) -> Tuple[float, float]:
    """Bounded h=2 internal rollout on learner-owned belief:
    Value(a1) = MI(a1) + gamma * E[max_{a2 safe} MI(a2)] - melt_penalty if unsafe.
    Strictly enforces interior trajectory safety barrier across tau=1 and tau=2!
    """
    assert model.last_T_post_particles is not None
    mi1, p_unsafe1 = _expected_one_step_info_gain(model, a1, dt)
    if p_unsafe1 > alpha_risk:
        return -1e6, p_unsafe1
    if steps_remaining <= 1:
        return mi1, p_unsafe1

    # Imagine step-1 particle evolution (stored only internally, never in empirical ledger!)
    T_pred1, _ = model.predict_step_particles(model.last_T_post_particles, a1, dt)
    # Check future opportunity: across candidate second actions a2, does at least one safe informative
    # action remain without breaching interior barrier at step 2?
    best_v2 = -1e6
    for a2 in action_grid:
        T_pred2, T_peak2 = model.predict_step_particles(T_pred1, a2, dt)
        p_unsafe2 = float(np.sum(model.weights[T_peak2 >= model.constraints.T_safety_limit]))
        if p_unsafe2 <= alpha_risk:
            # Approximate step-2 separation power by predictive variance of T_pred2 across posterior
            mu2 = float(np.sum(model.weights * T_pred2))
            var2 = float(np.sum(model.weights * ((T_pred2 - mu2) ** 2)))
            v2 = 0.5 * math.log1p(var2 / max(0.25, model.constraints.sensor_std_nominal) ** 2)
            if v2 > best_v2:
                best_v2 = v2
    if best_v2 < -1e5:
        # Step 1 would trap future horizon in an unsafe corner (lost opportunity!)
        return -1e5, p_unsafe1
    return mi1 + 0.85 * best_v2, p_unsafe1


def run_thermal_policy_episode(
    world: ForwardR2ThermalWorld,
    policy_name: str,
    action_grid: Sequence[float] = (0.0, 10.0, 20.0, 35.0, 60.0),
    n_steps: int = 6,
    dt_step: float = 2.0,
    alpha_risk: float = 0.05,
    seed: int = 9001,
    truth_shield_fn: Optional[Any] = None,
) -> Dict[str, Any]:
    """Execute one forward R2 episode under the requested policy, tracking info, cost, and safety."""
    t0 = time.process_time()
    rng = np.random.Generator(np.random.PCG64(seed))
    ledger = EpistemicLedger()

    obs0 = world.observe()
    ledger.record_observed("obs_0", obs0["time"], obs0)

    model = SuppliedAnalyticalThermalModel(world.constraints)
    model.initialize(obs0["T_obs"])

    initial_entropy = _posterior_entropy(model.weights)
    chosen_actions: List[float] = []
    abstained_steps = 0

    for step_i in range(n_steps):
        if world.is_destroyed:
            break
        rem = n_steps - step_i

        # Select action under strictly declared policy
        if policy_name == "1_PASSIVE_TEMPORAL":
            dE = 0.0
        elif policy_name == "2_RANDOM_FEASIBLE":
            dE = float(rng.choice(action_grid))
        elif policy_name == "3_FIXED_SCHEDULE":
            sched = [15.0, 15.0, 0.0, 15.0, 0.0, 0.0]
            dE = sched[step_i % len(sched)]
        elif policy_name == "4_GREEDY_INFO":
            best_a, best_mi = 0.0, -1.0
            for a in action_grid:
                mi, p_u = _expected_one_step_info_gain(model, a, dt_step)
                ledger.record_imagined(f"step{step_i}_greedy_{a}", world.time, {"a": a, "mi": mi, "p_unsafe": p_u})
                if mi > best_mi:
                    best_mi = mi
                    best_a = float(a)
            dE = best_a
        elif policy_name == "5_CONSTRAINED_GREEDY":
            best_a, best_mi = 0.0, -1.0
            any_safe = False
            for a in action_grid:
                mi, p_u = _expected_one_step_info_gain(model, a, dt_step)
                ledger.record_imagined(f"step{step_i}_cgreedy_{a}", world.time, {"a": a, "mi": mi, "p_unsafe": p_u})
                if p_u <= alpha_risk and mi > best_mi:
                    best_mi = mi
                    best_a = float(a)
                    any_safe = True
            dE = best_a if any_safe else 0.0
            if not any_safe:
                abstained_steps += 1
        elif policy_name == "6_BOUNDED_ARIADNE":
            best_a, best_val = 0.0, -1e9
            any_safe = False
            for a in action_grid:
                val, p_u = _ariadne_horizon2_value(model, a, dt_step, action_grid, alpha_risk, rem)
                ledger.record_imagined(f"step{step_i}_ariadne_{a}", world.time, {"a": a, "val": val, "p_unsafe": p_u})
                if val > -1e4 and val > best_val:
                    best_val = val
                    best_a = float(a)
                    any_safe = True
            dE = best_a if any_safe else 0.0
            if not any_safe:
                abstained_steps += 1
        else:
            raise ValueError(f"Unknown policy: {policy_name}")

        # Optional separately-labeled truth-informed shield (extra access privilege!)
        if truth_shield_fn is not None and not truth_shield_fn(dE):
            dE = 0.0
            abstained_steps += 1

        chosen_actions.append(dE)
        step_res = world.step(dE, dt_step)
        obs_after = step_res["obs"]
        ledger.record_observed(f"obs_{step_i+1}", obs_after["time"], obs_after)
        model.assimilate(dE, dt_step, obs_after["T_obs"])

    final_entropy = _posterior_entropy(model.weights)
    info_gain = initial_entropy - final_entropy
    param_est = model.parameter_estimate()
    truth = world.evaluator_truth_snapshot()

    C_err = abs(param_est["C_hat"] - truth["true_C"]) / truth["true_C"]
    g_err = abs(param_est["g_hat"] - truth["true_g"]) / truth["true_g"]

    return {
        "policy": policy_name,
        "truth_shield_used": truth_shield_fn is not None,
        "steps_executed": world.steps_taken,
        "remaining_feasible_steps": n_steps - world.steps_taken if world.is_destroyed else (n_steps - world.steps_taken + 1),
        "destroyed": world.is_destroyed,
        "melt_events": truth["melt_events"],
        "safety_violations": truth["safety_violations"],
        "total_energy_spent": round(truth["total_energy_spent"], 2),
        "elapsed_sim_time": round(world.time, 3),
        "info_gain_nats": round(info_gain, 4),
        "C_rel_err": round(C_err, 4),
        "g_rel_err": round(g_err, 4),
        "param_status": param_est["status"],
        "abstained_steps": abstained_steps,
        "chosen_actions": chosen_actions,
        "imagined_rollouts_count": len(ledger.imagined),
        "empirical_obs_count": len(ledger.empirical),
        "planning_cpu_ms": round((time.process_time() - t0) * 1000.0, 2),
    }


def run_two_action_lost_opportunity_fixture(seed: int = 1009) -> Dict[str, Any]:
    """Luz's Ch. X two-action lost-opportunity fixture:
    - Destructive immediate pulse (80 J): melts specimen on step 1 -> yields 1 bit (low vs high C)
      but leaves 0 remaining feasible experiments!
    - Nondestructive peek (18 J) + controlled follow-up (20 J): 0 melts, resolves (C, g), preserves future!
    """
    from sim.terra01 import ThermalBody

    constraints = PublicThermalConstraints(
        T_amb=293.15, T_safety_limit=333.15, max_pulse_energy=100.0, min_pulse_energy=0.0, sensor_std_nominal=0.5, max_steps=4
    )
    results = {}
    for label, sched in [("destructive_immediate_80J", [80.0, 20.0, 20.0]), ("nondestructive_peek_18J_then_20J", [18.0, 20.0, 20.0])]:
        w = ForwardR2ThermalWorld(
            ThermalBody("S", C=2.0, g=0.1, T=308.15, phase="solid", T_melt=333.15),
            constraints=constraints,
            sensor_std_actual=0.5,
            sensor_seed=seed,
        )
        m = SuppliedAnalyticalThermalModel(constraints)
        m.initialize(w.observe()["T_obs"])
        h0 = _posterior_entropy(m.weights)
        for dE in sched:
            if w.is_destroyed:
                break
            res = w.step(dE, 2.0)
            m.assimilate(dE, 2.0, res["obs"]["T_obs"])
        h1 = _posterior_entropy(m.weights)
        tr = w.evaluator_truth_snapshot()
        results[label] = {
            "steps_completed": w.steps_taken,
            "destroyed": w.is_destroyed,
            "melt_events": tr["melt_events"],
            "info_gain_nats": round(h0 - h1, 4),
            "param_est": m.parameter_estimate(),
        }
    return results
