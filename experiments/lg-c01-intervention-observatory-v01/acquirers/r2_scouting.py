"""C02-01 Forward-Only Discovery Acquirers (R1 & R2, zero resets/clones).

Implements Luz's Ch. X forward-only protocol:
- Disjoint consecutive observation pairs (no overlapping pairs, no resets).
- R1 passive temporal stream: learns only from naturally occurring single-coord transitions.
- R2 coordinate actions: alternating random/exploration transitions and target-coordinate flips,
  respecting state-dependent action availability.
- R2 feasible randomized actions: subset flips respecting feasibility constraints.
- Multi-lag calibration / rolling window for temporally correlated observations and changing regimes.
"""

from __future__ import annotations

import math
import time
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from sim.forward_world import ForwardR2BinaryWorld
from acquirers.learners import _hoeffding_radius


def _calibrate_forward_noise(
    world: ForwardR2BinaryWorld,
    n_cal_steps: int = 512,
    rng: Optional[np.random.Generator] = None,
    delta_cal: float = 0.005,
) -> Dict[str, float]:
    """Calibrate noise floor q_hat on a forward-only timeline via repeated zero-flip steps.

    Zero-flip steps hold x_t constant and observe y_{t}, y_{t+1}, ..., estimating repeat disagreement
    plus lag-1 vs lag-8 difference to detect sticky observation noise!
    """
    zero_mask = np.zeros(world.dim, dtype=bool)
    stream = np.empty(n_cal_steps, dtype=np.int8)
    _, y0, _ = world.observe_current()
    stream[0] = y0
    for t in range(1, n_cal_steps):
        _, yt, _ = world.apply_action(zero_mask)
        stream[t] = yt

    q_lag1 = float(np.mean(stream[:-1] != stream[1:]))
    q_lag8 = float(np.mean(stream[:-8] != stream[8:])) if n_cal_steps > 16 else q_lag1
    q_lag32 = float(np.mean(stream[:-32] != stream[32:])) if n_cal_steps > 64 else q_lag8
    r_cal = _hoeffding_radius(n_cal_steps // 2, delta_cal)
    sticky_detected = (q_lag32 - q_lag1) > 0.08
    q_used = max(q_lag1, q_lag32) if sticky_detected else q_lag1
    return {
        "q_lag1": q_lag1,
        "q_lag8": q_lag8,
        "q_lag32": q_lag32,
        "q_used": q_used,
        "r_cal": r_cal,
        "sticky_detected": sticky_detected,
    }


def run_r1_passive_temporal_scout(
    world: ForwardR2BinaryWorld,
    total_steps: int = 4096,
    coupled_ambient: bool = False,
    delta: float = 0.01,
    min_excess_m: float = 0.11,
    eta_cal_fallback: float = 0.255,
) -> Dict[str, Any]:
    """R1 passive temporal observer: watches ambient transitions, uses only consecutive pairs
    where exactly 1 coordinate flipped naturally (zero interventions!)."""
    t0 = time.process_time()
    d = world.dim
    counts = np.zeros(d, dtype=np.int64)
    disagrees = np.zeros(d, dtype=np.int64)

    x_prev, y_prev, _ = world.observe_current()
    for _ in range(total_steps):
        x_cur, y_cur = world.natural_ambient_step(coupled_pairs=coupled_ambient)
        diff = np.flatnonzero(x_cur != x_prev)
        if len(diff) == 1:
            idx = int(diff[0])
            counts[idx] += 1
            if y_cur != y_prev:
                disagrees[idx] += 1
        x_prev, y_prev = x_cur, y_cur

    # R1 cannot perform zero-flip actions to calibrate; use conservative quiet check or median?
    # Wait: if no single-coord transitions occur (coupled_ambient=True!), all counts == 0 -> UNRESOLVED!
    ring: List[int] = []
    quiet: List[int] = []
    unresolved: List[int] = []
    alpha = (delta / 2.0) / d
    q_est = float(np.median(disagrees / np.maximum(1, counts))) if np.any(counts > 0) else eta_cal_fallback
    for i in range(d):
        if counts[i] < 16:
            unresolved.append(i)
            continue
        p_hat = agrees = disagrees[i] / counts[i]
        r_i = _hoeffding_radius(int(counts[i]), alpha)
        d_hat = p_hat - q_est
        if d_hat - r_i > min_excess_m:
            ring.append(i)
        elif d_hat + r_i < min_excess_m:
            quiet.append(i)
        else:
            unresolved.append(i)

    return {
        "policy": "R1_PASSIVE_TEMPORAL",
        "discovered_support": sorted(ring),
        "unresolved_coords": sorted(unresolved),
        "quiet_count": len(quiet),
        "single_coord_transitions_observed": int(np.sum(counts)),
        "steps_taken": world.step_count,
        "actions_taken": world.action_count,
        "obs_count": world.obs_count,
        "cpu_ms": round((time.process_time() - t0) * 1000.0, 2),
    }


def run_r2_coordinate_forward_scout(
    world: ForwardR2BinaryWorld,
    probes_per_coord: int = 128,
    n_cal_steps: int = 512,
    delta: float = 0.01,
    min_excess_m: float = 0.11,
    rolling_window_frac: Optional[float] = None,
    seed: int = 7001,
) -> Dict[str, Any]:
    """Forward-only R2 coordinate scout (no resets):
    For each disjoint probe cycle:
      1. Randomize state via feasible random flip mask -> observe (x_base, y_base)
      2. Flip target coordinate i (if feasible!) -> observe (x_pert, y_pert)
    Disjoint consecutive pairs prevent reusing correlated transitions!
    """
    t0 = time.process_time()
    d = world.dim
    rng = np.random.Generator(np.random.PCG64(seed))

    cal = _calibrate_forward_noise(world, n_cal_steps=n_cal_steps, delta_cal=delta / 2.0)
    q_used = cal["q_used"]
    r_cal = cal["r_cal"]
    # If sticky noise is detected, deflate effective sample count for Hoeffding radius
    rho_est = max(0.0, min(0.85, 1.0 - cal["q_lag1"] / max(cal["q_lag32"], 1e-6))) if cal["sticky_detected"] else 0.0
    ess_factor = (1.0 - rho_est) / (1.0 + rho_est) if rho_est > 0.0 else 1.0

    # Collect per-coordinate disjoint pair histories (for optional rolling-window change detection)
    pair_outcomes: List[List[int]] = [[] for _ in range(d)]

    for _round in range(probes_per_coord):
        for i in range(d):
            # Step 1: Feasible random jump to decorrelate state
            _, _, avail = world.observe_current() if (i == 0 and _round == 0) else (None, None, world.feasible_action_mask())
            rand_mask = (rng.random(d) < 0.5) & avail
            x_base, y_base, _ = world.apply_action(rand_mask)

            # Step 2: Target flip on coordinate i if feasible in current state
            avail_after = world.feasible_action_mask()
            if not avail_after[i]:
                # Attempt unlock by flipping x[0] once if allowed, otherwise skip infeasible step
                if avail_after[0]:
                    unlock = np.zeros(d, dtype=bool)
                    unlock[0] = True
                    x_base, y_base, _ = world.apply_action(unlock)
                    avail_after = world.feasible_action_mask()
            if avail_after[i]:
                t_mask = np.zeros(d, dtype=bool)
                t_mask[i] = True
                _, y_pert, ok = world.apply_action(t_mask)
                if ok:
                    pair_outcomes[i].append(1 if y_pert != y_base else 0)

    ring: List[int] = []
    quiet: List[int] = []
    unresolved: List[int] = []
    alpha = (delta / 2.0) / d

    for i in range(d):
        seq = pair_outcomes[i]
        if rolling_window_frac is not None and len(seq) > 8:
            keep = max(8, int(len(seq) * rolling_window_frac))
            seq = seq[-keep:]
        n_i = len(seq)
        if n_i == 0:
            unresolved.append(i)
            continue
        p_hat = float(np.mean(seq))
        n_eff = max(1, int(n_i * ess_factor))
        r_i = _hoeffding_radius(n_eff, alpha) + r_cal
        d_hat = p_hat - q_used
        if d_hat - r_i > min_excess_m:
            ring.append(i)
        elif d_hat + r_i < min_excess_m:
            quiet.append(i)
        else:
            unresolved.append(i)

    return {
        "policy": "R2_COORDINATE_ACTIONS",
        "discovered_support": sorted(ring),
        "unresolved_coords": sorted(unresolved),
        "quiet_count": len(quiet),
        "calibration": cal,
        "steps_taken": world.step_count,
        "actions_taken": world.action_count,
        "rejected_actions": world.rejected_actions,
        "variables_actuated": world.variables_actuated,
        "obs_count": world.obs_count,
        "cpu_ms": round((time.process_time() - t0) * 1000.0, 2),
    }


def run_r2_randomized_group_forward_scout(
    world: ForwardR2BinaryWorld,
    n_cal_steps: int = 512,
    look_schedule: Tuple[int, ...] = (128, 256, 512, 1024),
    max_node_visits: int = 80,
    delta: float = 0.01,
    min_excess_m: float = 0.11,
    seed: int = 8001,
) -> Dict[str, Any]:
    """Forward-only R2 randomized group scout (disjoint consecutive pairs, zero resets)."""
    t0 = time.process_time()
    d = world.dim
    rng = np.random.Generator(np.random.PCG64(seed))

    cal = _calibrate_forward_noise(world, n_cal_steps=n_cal_steps, delta_cal=delta / 2.0)
    q_used = cal["q_used"]
    r_cal = cal["r_cal"]
    rho_est = max(0.0, min(0.85, 1.0 - cal["q_lag1"] / max(cal["q_lag32"], 1e-6))) if cal["sticky_detected"] else 0.0
    ess_factor = (1.0 - rho_est) / (1.0 + rho_est) if rho_est > 0.0 else 1.0

    M = int(max_node_visits)
    L = len(look_schedule)
    alpha_look = (delta / 2.0) / (M * L)

    queue: List[Tuple[int, int]] = [(0, d)]
    ring: List[int] = []
    quiet_groups: List[Tuple[int, int]] = []
    unresolved_groups: List[Tuple[int, int]] = []
    nodes_visited = 0

    while queue and nodes_visited < M:
        lo, hi = queue.pop(0)
        nodes_visited += 1
        width = hi - lo
        dis = 0
        n_so_far = 0
        state = "UNRESOLVED"

        for target_n in look_schedule:
            add_n = target_n - n_so_far
            tested = 0
            while tested < add_n:
                # Step 1: Feasible random baseline state
                avail = world.feasible_action_mask()
                rand_mask = (rng.random(d) < 0.5) & avail
                _, y_base, _ = world.apply_action(rand_mask)

                # Step 2: Feasible group perturbation on [lo, hi)
                avail_pert = world.feasible_action_mask()
                g_mask = np.zeros(d, dtype=bool)
                if width == 1:
                    if not avail_pert[lo] and avail_pert[0]:
                        u_mask = np.zeros(d, dtype=bool)
                        u_mask[0] = True
                        _, y_base, _ = world.apply_action(u_mask)
                        avail_pert = world.feasible_action_mask()
                    g_mask[lo] = True
                else:
                    g_mask[lo:hi] = rng.random(width) < 0.5
                g_mask &= avail_pert
                if width == 1 and not g_mask[lo]:
                    # Locked coordinate cannot be actuated here -> mark unresolved
                    tested = add_n
                    n_so_far = target_n
                    state = "UNRESOLVED"
                    break
                _, y_pert, ok = world.apply_action(g_mask)
                if ok:
                    if y_pert != y_base:
                        dis += 1
                    tested += 1
            if width == 1 and not world.feasible_action_mask()[lo] and tested == add_n and dis == 0:
                break

            n_so_far = target_n
            p_hat = dis / max(1, n_so_far)
            n_eff = max(1, int(n_so_far * ess_factor))
            r_tot = _hoeffding_radius(n_eff, alpha_look) + r_cal
            d_hat = p_hat - q_used
            if d_hat - r_tot > min_excess_m:
                state = "RING"
                break
            elif d_hat + r_tot < min_excess_m:
                state = "QUIET_AT_RESOLUTION"
                break
            else:
                state = "UNRESOLVED"

        if state == "RING":
            if width == 1:
                ring.append(lo)
            else:
                mid = (lo + hi) // 2
                queue.append((lo, mid))
                queue.append((mid, hi))
        elif state == "QUIET_AT_RESOLUTION":
            quiet_groups.append((lo, hi))
        else:
            unresolved_groups.append((lo, hi))

    if queue:
        unresolved_groups.extend(queue)
    unresolved_coords = sorted(set(c for a, b in unresolved_groups for c in range(a, b)))

    return {
        "policy": "R2_RANDOMIZED_GROUP_ACTIONS",
        "discovered_support": sorted(set(ring)),
        "unresolved_coords": unresolved_coords,
        "quiet_groups_count": len(quiet_groups),
        "nodes_visited": nodes_visited,
        "calibration": cal,
        "steps_taken": world.step_count,
        "actions_taken": world.action_count,
        "rejected_actions": world.rejected_actions,
        "variables_actuated": world.variables_actuated,
        "obs_count": world.obs_count,
        "cpu_ms": round((time.process_time() - t0) * 1000.0, 2),
    }
