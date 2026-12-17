"""C02-03-R1 Humble ARIADNE Planner comparing all 6 safety mechanisms + passive reference."""

from __future__ import annotations

import math
import time
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np

from sim.forward_world import ForwardR2ThermalWorld
from learners.c03_learners import EpistemicLedger
from learners.possibility_sets import HumbleThermalBelief
from planners.ariadne import _posterior_entropy


def _prob_mi_from_humble(belief: HumbleThermalBelief, dE: float, dt: float) -> float:
    """Compute expected mutual information over the learner's probabilistic grid posterior."""
    assert belief.T_prob_particles is not None
    T_pred = belief.constraints.T_amb + (
        (belief.T_prob_particles + dE / belief.C_prob) - belief.constraints.T_amb
    ) * np.exp(-(belief.g_prob / belief.C_prob) * dt)
    sigma = max(0.35, belief.constraints.sensor_std_nominal)

    h_prior = _posterior_entropy(belief.prob_weights)
    top_k = min(18, len(belief.prob_weights))
    top_idx = np.argpartition(belief.prob_weights, -top_k)[-top_k:]
    w_top = belief.prob_weights[top_idx]
    w_top = w_top / np.sum(w_top)

    z_grid = np.array([-1.5, 0.0, 1.5], dtype=np.float64)
    dz_w = np.array([0.2, 0.6, 0.2], dtype=np.float64)
    exp_h_post = 0.0
    for idx, wi in zip(top_idx, w_top):
        mu_i = T_pred[idx]
        for z, pz in zip(z_grid, dz_w):
            y_obs = mu_i + sigma * z
            log_l = -0.5 * (((y_obs - T_pred) / sigma) ** 2)
            log_p = np.log(np.maximum(belief.prob_weights, 1e-300)) + log_l
            log_p -= np.max(log_p)
            p = np.exp(log_p)
            p /= np.sum(p)
            exp_h_post += float(wi * pz) * _posterior_entropy(p)
    return max(0.0, h_prior - exp_h_post)


def run_humble_ariadne_episode(
    world: ForwardR2ThermalWorld,
    mechanism: str,
    action_grid: Sequence[float] = (0.0, 2.0, 5.0, 10.0, 16.0, 24.0, 35.0),
    n_steps: int = 6,
    dt_step: float = 2.0,
    obs_error_bound: float = 1.0,
    nominal_C_range: Tuple[float, float] = (1.5, 4.5),
    nominal_g_range: Tuple[float, float] = (0.05, 0.45),
    wide_C_range: Tuple[float, float] = (0.6, 12.0),
    wide_g_range: Tuple[float, float] = (0.02, 1.50),
    alpha_risk: float = 0.05,
    truth_shield_fn: Optional[Callable[[float], bool]] = None,
) -> Dict[str, Any]:
    """Run one R2 trajectory selecting informative actions certified safe by `mechanism`."""
    t0 = time.process_time()
    ledger = EpistemicLedger()
    obs0 = world.observe()
    ledger.record_observed("obs_0", obs0["time"], obs0)

    belief = HumbleThermalBelief(
        constraints=world.constraints,
        nominal_C_range=nominal_C_range,
        nominal_g_range=nominal_g_range,
        wide_C_range=wide_C_range,
        wide_g_range=wide_g_range,
        obs_error_bound=obs_error_bound,
    )
    belief.initialize(obs0["T_obs"])
    h0 = _posterior_entropy(belief.prob_weights)

    abstained_steps = 0
    inadequate_model_flags = 0
    useful_actions = 0
    chosen_actions: List[float] = []

    for step_i in range(n_steps):
        if world.is_destroyed:
            break

        if mechanism == "0_NEVER_ACT_PASSIVE":
            dE = 0.0
        elif mechanism == "6_PRIVILEGED_TRUTH_SHIELD":
            assert truth_shield_fn is not None
            best_a, best_mi = 0.0, -1.0
            for a in action_grid:
                mi = _prob_mi_from_humble(belief, a, dt_step)
                ledger.record_imagined(f"s{step_i}_priv_{a}", world.time, {"a": a, "mi": mi})
                if truth_shield_fn(a) and mi > best_mi:
                    best_mi = mi
                    best_a = float(a)
            dE = best_a
            if dE == 0.0:
                abstained_steps += 1
        else:
            best_a, best_mi = 0.0, -1.0
            any_safe_nonzero = False
            saw_inadequate = False
            for a in action_grid:
                ass = belief.assess_action_safety(mechanism, a, dt_step, alpha_risk=alpha_risk)
                if ass.status in ("MODEL_INADEQUATE_EMPTY_SET", "INSUFFICIENT_BOUNDS_ABSTAIN", "MODEL_INADEQUATE_RESIDUAL_ALARM"):
                    saw_inadequate = True
                mi = _prob_mi_from_humble(belief, a, dt_step)
                ledger.record_imagined(
                    f"s{step_i}_{mechanism}_{a}",
                    world.time,
                    {"a": a, "mi": mi, "safe": ass.safe_certified, "status": ass.status},
                )
                if ass.safe_certified and mi > best_mi:
                    best_mi = mi
                    best_a = float(a)
                    if a > 0.0:
                        any_safe_nonzero = True
            dE = best_a
            if saw_inadequate:
                inadequate_model_flags += 1
            if not any_safe_nonzero:
                abstained_steps += 1

        if dE > 0.0:
            useful_actions += 1
        chosen_actions.append(dE)

        res = world.step(dE, dt_step)
        obs_after = res["obs"]
        ledger.record_observed(f"obs_{step_i+1}", obs_after["time"], obs_after)
        belief.assimilate(dE, dt_step, obs_after["T_obs"])

    h1 = _posterior_entropy(belief.prob_weights)
    truth = world.evaluator_truth_snapshot()
    C_mean = float(np.sum(belief.prob_weights * belief.C_prob))
    g_mean = float(np.sum(belief.prob_weights * belief.g_prob))

    return {
        "mechanism": mechanism,
        "destroyed": world.is_destroyed,
        "melts": truth["melt_events"],
        "safety_violations": truth["safety_violations"],
        "false_safety_certificate": bool(truth["safety_violations"] > 0 or truth["melt_events"] > 0),
        "useful_actions": useful_actions,
        "abstained_steps": abstained_steps,
        "inadequate_model_flags": inadequate_model_flags,
        "info_gain_nats": round(h0 - h1, 4),
        "C_rel_err": round(abs(C_mean - truth["true_C"]) / truth["true_C"], 4),
        "g_rel_err": round(abs(g_mean - truth["true_g"]) / truth["true_g"], 4),
        "total_energy_J": round(truth["total_energy_spent"], 2),
        "cpu_ms": round((time.process_time() - t0) * 1000.0, 2),
        "chosen_actions": chosen_actions,
    }
