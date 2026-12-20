from __future__ import annotations
from fractions import Fraction
import hashlib
import json
import math
import random
import time
from typing import Dict, List, Sequence, Set, Tuple
from w7_space import run_w7
from w7_frontier import run_w7_frontier

SEED = 20261218


# ============================================================================
# EXACT RATIONAL LINEAR SOLVER & MDP MAX HITTING PROBABILITY (POLICY ITERATION)
# ============================================================================
def solve_linear_q(A: List[List[Fraction]], b: List[Fraction]) -> List[Fraction]:
    n = len(b)
    M = [row[:] + [b[i]] for i, row in enumerate(A)]
    for col in range(n):
        piv = max(range(col, n), key=lambda r: abs(M[r][col]))
        assert M[piv][col] != 0, "Singular matrix in exact rational solve"
        M[col], M[piv] = M[piv], M[col]
        pv = M[col][col]
        M[col] = [v / pv for v in M[col]]
        for r in range(n):
            if r != col and M[r][col] != 0:
                fac = M[r][col]
                M[r] = [M[r][c] - fac * M[col][c] for c in range(n + 1)]
    return [M[i][n] for i in range(n)]


def exact_hitting_probs_q(
    states: Sequence[str],
    safe_set: Set[str],
    transitions: Dict[str, Dict[str, List[Tuple[str, Fraction]]]],
    target: str,
) -> Dict[str, Fraction]:
    """
    Exact maximum probability of hitting `target` while staying inside `safe_set`,
    computed over Q via exact policy iteration + reachability zero-set pruning.
    """
    if target not in safe_set:
        return {s: Fraction(0) for s in states}

    # Backward graph reachability to target inside safe_set
    can_reach: Set[str] = {target}
    while True:
        added = False
        for s in safe_set:
            if s in can_reach:
                continue
            for outs in transitions.get(s, {}).values():
                if any(dst in can_reach and p > 0 for dst, p in outs):
                    can_reach.add(s)
                    added = True
                    break
        if not added:
            break

    # Initialize stationary policy picking an action that stays in safe_set or moves toward target
    active = sorted(can_reach - {target})
    if not active:
        return {s: (Fraction(1) if s == target else Fraction(0)) for s in states}

    # Build a proper initial policy (BFS distance to target inside safe_set)
    bfs_dist: Dict[str, int] = {target: 0}
    frontier = [target]
    while frontier:
        nxt_f = []
        for cur in frontier:
            for s in active:
                if s in bfs_dist:
                    continue
                for outs in transitions.get(s, {}).values():
                    if any(dst == cur and p > 0 for dst, p in outs):
                        bfs_dist[s] = bfs_dist[cur] + 1
                        nxt_f.append(s)
                        break
        frontier = nxt_f

    policy: Dict[str, str] = {}
    for s in active:
        best_a = None
        best_d = 10**9
        for a, outs in transitions[s].items():
            for dst, p in outs:
                if p > 0 and dst in bfs_dist and bfs_dist[dst] < best_d:
                    best_d = bfs_dist[dst]
                    best_a = a
        assert best_a is not None
        policy[s] = best_a

    def eval_policy(pol: Dict[str, str]) -> Dict[str, Fraction]:
        # States that can reach target under `pol` have a strictly nonsingular (I - P)
        pol_reach: Set[str] = {target}
        while True:
            added = False
            for s in active:
                if s in pol_reach:
                    continue
                if any(dst in pol_reach and p > 0 for dst, p in transitions[s][pol[s]]):
                    pol_reach.add(s)
                    added = True
            if not added:
                break
        solve_nodes = sorted(pol_reach - {target})
        idx = {s: i for i, s in enumerate(solve_nodes)}
        n = len(solve_nodes)
        vals: Dict[str, Fraction] = {s: Fraction(0) for s in states}
        vals[target] = Fraction(1)
        if n == 0:
            return vals
        A = [[Fraction(1 if i == j else 0) for j in range(n)] for i in range(n)]
        b = [Fraction(0) for _ in range(n)]
        for i, s in enumerate(solve_nodes):
            for dst, p in transitions[s][pol[s]]:
                if dst == target:
                    b[i] += p
                elif dst in idx:
                    A[i][idx[dst]] -= p
        sol = solve_linear_q(A, b)
        for i, s in enumerate(solve_nodes):
            vals[s] = sol[i]
        return vals

    for _ in range(100):
        V = eval_policy(policy)
        changed = False
        for s in active:
            cur_val = V[s]
            best_a = policy[s]
            best_val = cur_val
            for a, outs in transitions[s].items():
                val = sum((p * V[dst] for dst, p in outs), Fraction(0))
                if val > best_val:
                    best_val = val
                    best_a = a
            if best_a != policy[s]:
                policy[s] = best_a
                changed = True
        if not changed:
            return V
    raise RuntimeError("Exact policy iteration failed to converge")


def bellman_prob_viability_q(
    states: Sequence[str],
    safe_set: Set[str],
    transitions: Dict[str, Dict[str, List[Tuple[str, Fraction]]]],
    horizon: int,
) -> Dict[str, Fraction]:
    """Exact rational H-step maximum survival probability V_H(s)."""
    V = {s: (Fraction(1) if s in safe_set else Fraction(0)) for s in states}
    for _ in range(horizon):
        V_next: Dict[str, Fraction] = {}
        for s in states:
            if s not in safe_set or not transitions.get(s):
                V_next[s] = Fraction(0)
                continue
            best = Fraction(0)
            for outs in transitions[s].values():
                val = sum((p * V[dst] for dst, p in outs), Fraction(0))
                if val > best:
                    best = val
            V_next[s] = best
        V = V_next
    return V


def single_path_fw_log_metric(
    states: Sequence[str],
    safe_set: Set[str],
    transitions: Dict[str, Dict[str, List[Tuple[str, Fraction]]]],
) -> Dict[Tuple[str, str], float]:
    dist = {(u, v): (0.0 if u == v else math.inf) for u in states for v in states}
    for u in states:
        if u not in safe_set:
            continue
        for outs in transitions.get(u, {}).values():
            for v, p in outs:
                if v in safe_set and p > 0:
                    w = -math.log(float(p))
                    if w < dist[(u, v)]:
                        dist[(u, v)] = w
    for k in states:
        for i in states:
            dik = dist[(i, k)]
            if math.isinf(dik):
                continue
            for j in states:
                alt = dik + dist[(k, j)]
                if alt < dist[(i, j)]:
                    dist[(i, j)] = alt
    return dist


# ============================================================================
# WORLD 5A: Two Separated Fixtures (5A-1 Paralysis/Corridor, 5A-2 Retry Metric)
# ============================================================================
def bellman_prob_viability_terminal_q(states, safe_set, transitions, terminal_set, horizon):
    """Exact finite-horizon survival with a separate terminal-return set."""
    V = {s: (Fraction(1) if s in terminal_set else Fraction(0)) for s in states}
    for _ in range(horizon):
        V_next = {}
        for s in states:
            if s not in safe_set or not transitions.get(s):
                V_next[s] = Fraction(0)
                continue
            V_next[s] = max(
                (sum((p * V[dst] for dst, p in outcomes), Fraction(0))
                 for outcomes in transitions[s].values()),
                default=Fraction(0),
            )
        V = V_next
    return V


def receding_horizon_viability_q(states, safe_set, transitions, horizon, threshold):
    """Greatest fixed point under the declared H-step terminal-return criterion."""
    terminal = set(safe_set)
    trace = []
    while True:
        value = bellman_prob_viability_terminal_q(states, safe_set, transitions, terminal, horizon)
        nxt = {s for s in terminal if value[s] >= threshold}
        trace.append({"terminal_size": len(terminal), "retained_size": len(nxt), "removed": sorted(terminal - nxt)})
        if nxt == terminal:
            return terminal, value, trace
        terminal = nxt


def run_world5a_stochastic_viability() -> dict:
    # 5A-1 separates ordinary finite-horizon behavior from terminal-return iteration.
    glass = [f"G{i}" for i in range(8)]
    states_1 = ["Hub"] + glass + ["Trap"]
    safe_1 = set(states_1) - {"Trap"}
    p_hub = Fraction(999, 1000)
    p_glass = Fraction(95, 100)
    trans_1 = {
        "Hub": {
            "stay_safe": [("Hub", p_hub), ("Trap", 1 - p_hub)],
            "enter_glass": [("G0", Fraction(1))],
        },
        "Trap": {},
    }
    for i in range(7):
        trans_1[f"G{i}"] = {"step": [(f"G{i+1}", p_glass), ("Trap", 1 - p_glass)]}
    trans_1["G7"] = {"exit": [("Hub", p_glass), ("Trap", 1 - p_glass)]}

    det_viab = set(safe_1)
    while True:
        nxt = {s for s in det_viab if any(all(dst in det_viab for dst, p in outs if p > 0)
                                            for outs in trans_1[s].values())}
        if nxt == det_viab:
            break
        det_viab = nxt

    horizon = 10
    threshold = Fraction(9, 10)
    flat = bellman_prob_viability_q(states_1, safe_1, trans_1, horizon)
    fixed_set, fixed_value, trace = receding_horizon_viability_q(
        states_1, safe_1, trans_1, horizon, threshold
    )
    assert len(det_viab) == 0
    assert flat["Hub"] == p_hub ** 9
    assert flat["G0"] == (p_glass ** 8) * p_hub
    assert "Hub" in fixed_set and "G0" not in fixed_set
    assert fixed_value["Hub"] == p_hub ** 10
    assert fixed_value["G0"] == (p_glass ** 8) * (p_hub ** 2)

    hit_1 = {}
    for target in states_1:
        hp = exact_hitting_probs_q(states_1, safe_1, trans_1, target)
        for source, value in hp.items():
            hit_1[(source, target)] = value
    tri_viol_1 = sum(
        1 for u in safe_1 for v in safe_1 for w in safe_1
        if hit_1[(u, w)] < hit_1[(u, v)] * hit_1[(v, w)]
    )

    # Isolated retry fixture retains the geometric retry claim without changing 5A-1.
    states_2 = ["Hub", "RetryLedge", "Trap"]
    safe_2 = {"Hub", "RetryLedge"}
    trans_2 = {
        "Hub": {"stay": [("Hub", Fraction(1))], "to_ledge": [("RetryLedge", Fraction(1))]},
        "RetryLedge": {"retry_return": [("Hub", Fraction(1, 2)), ("RetryLedge", Fraction(1, 2))]},
        "Trap": {},
    }
    hit_2 = {}
    for target in states_2:
        hp = exact_hitting_probs_q(states_2, safe_2, trans_2, target)
        for source, value in hp.items():
            hit_2[(source, target)] = value
    tri_viol_2 = sum(
        1 for u in safe_2 for v in safe_2 for w in safe_2
        if hit_2[(u, w)] < hit_2[(u, v)] * hit_2[(v, w)]
    )
    retry = hit_2[("RetryLedge", "Hub")]
    assert retry == Fraction(1)
    fw = single_path_fw_log_metric(states_2, safe_2, trans_2)

    return {
        "fixture_5A1_corridor": {
            "det_viab_empty": len(det_viab) == 0,
            "flat_horizon_V10_Hub": float(flat["Hub"]),
            "flat_horizon_V10_G0": float(flat["G0"]),
            "fixed_point_trace": trace,
            "fixed_terminal_states": sorted(fixed_set),
            "fixed_V10_Hub": float(fixed_value["Hub"]),
            "fixed_V10_G0": float(fixed_value["G0"]),
            "hub_formula_exact": fixed_value["Hub"] == p_hub ** 10,
            "glass_formula_exact": fixed_value["G0"] == (p_glass ** 8) * (p_hub ** 2),
            "G0_one_step": float(bellman_prob_viability_q(states_1, safe_1, trans_1, 1)["G0"]),
            "hub_retained": "Hub" in fixed_set,
            "G0_excluded": "G0" not in fixed_set,
            "exact_rational_triangle_violations": tri_viol_1,
        },
        "fixture_5A2_retry_quasimetric": {
            "retry_exact_hit_prob_q": str(retry),
            "retry_exact_d_mdp": 0.0,
            "retry_naive_fw_dist": fw[("RetryLedge", "Hub")],
            "fw_overestimates_retry_loop": fw[("RetryLedge", "Hub")] > 0.5,
            "exact_rational_triangle_violations": tri_viol_2,
        },
    }


# ============================================================================
# WORLD 5B: Cold-H Reconstituted Belief Compression + Exact Analytic SNR Cliff
# ============================================================================
def norm_cdf(x: float) -> float:
    return 0.5 * math.erfc(-x / math.sqrt(2.0))


def exact_posterior_from_cold_H(raw_obs_bits: bytes, eta_obs: float) -> float:
    """Recompute exact Bayes posterior strictly by reading cold raw history H."""
    p = 0.5
    for bit in raw_obs_bits:
        p_o_1 = (1.0 - eta_obs) if bit == 1 else eta_obs
        p_o_0 = eta_obs if bit == 1 else (1.0 - eta_obs)
        num = p * p_o_1
        p = num / (num + (1.0 - p) * p_o_0)
    return p


def run_world5b_noisy_belief_and_continuation(rng: random.Random) -> dict:
    # Part 1: Sufficient Margin-Gated Belief Compression with REAL Cold-H Reconstitution
    # Generate 1,000 real sensor-history logs H_i (length 1..12, sensor noise eta=0.20).
    # Compressed hot state stores ONLY quantized bin index (b_hat, r_bin = 0.5 / nb).
    # Sufficient rule: r_bin * span(V) < |b_hat - thresh| -> decide directly (0 cold-H bytes read);
    # otherwise reconstitute exact posterior by reading raw cold-H bytes!
    thresh = 0.95
    eta_gen = 0.20
    trials = 1000
    histories: List[bytes] = []
    exact_posteriors: List[float] = []
    for _ in range(trials):
        true_state = 1 if rng.random() < 0.5 else 0
        length = rng.randint(1, 12)
        raw = bytes(
            true_state if (rng.random() >= eta_gen) else (1 - true_state)
            for _ in range(length)
        )
        histories.append(raw)
        exact_posteriors.append(exact_posterior_from_cold_H(raw, eta_gen))
    total_cold_bytes = sum(len(h) for h in histories)

    quant_report = {}
    for nb in [4, 8, 16, 32]:
        r_bin = 0.5 / nb
        span_v = 1.0
        blind_false_safe = 0
        certified_false_safe = 0
        reconstitute_count = 0
        cold_bytes_read = 0

        for raw_H, b_exact in zip(histories, exact_posteriors):
            idx = min(nb - 1, int(b_exact * nb))
            b_hat = (idx + 0.5) / nb
            true_safe = (b_exact >= thresh)

            if (b_hat >= thresh) and not true_safe:
                blind_false_safe += 1

            # Sufficient certification condition evaluated strictly on b_hat and r_bin:
            if r_bin * span_v < abs(b_hat - thresh):
                decision_safe = (b_hat >= thresh)
            else:
                reconstitute_count += 1
                cold_bytes_read += len(raw_H)
                b_reconstituted = exact_posterior_from_cold_H(raw_H, eta_gen)
                decision_safe = (b_reconstituted >= thresh)

            if decision_safe and not true_safe:
                certified_false_safe += 1

        quant_report[f"bins_{nb}"] = {
            "blind_false_safe": blind_false_safe,
            "certified_false_safe": certified_false_safe,
            "reconstitute_rate": round(reconstitute_count / trials, 4),
            "cold_H_bytes_read": cold_bytes_read,
            "passive_full_replay_bytes": total_cold_bytes,
            "cold_io_fraction": round(cold_bytes_read / total_cold_bytes, 4),
        }

    # Part 2: Noisy Continuous Continuation (Exact Analytic Power + 2,000-Draw Refined Grid)
    # Exact analytic crossing of mean contrast 0.8 == 2 * sigma * sqrt(6/5):
    sigma_2se = 0.4 / math.sqrt(6.0 / 5.0)
    n_mc = 2000
    snr_sweep = {}
    for sigma in [0.0, 0.10, 0.20, 0.30, 0.365148, 0.45, 0.60, 1.0]:
        se_diff = sigma * math.sqrt(6.0 / 5.0)
        if sigma == 0.0:
            analytic_power = 1.0
            analytic_null = 0.0
        else:
            mu_over_se = 0.8 / se_diff
            analytic_power = (1.0 - norm_cdf(2.0 - mu_over_se)) + norm_cdf(-2.0 - mu_over_se)
            analytic_null = 2.0 * norm_cdf(-2.0)

        detected = 0
        false_split = 0
        thresh_z = max(1e-9, 2.0 * se_diff)
        for _ in range(n_mc):
            def noisy_w1(s_val: int) -> float:
                rows = [([1, 0], 1.0), ([0, 1], 1.0), ([1, s_val], 1.0 + s_val), ([1, 0], -1.0)]
                b0 = 0.0
                b1 = 0.0
                for x, y_true in rows:
                    y = y_true + rng.gauss(0.0, sigma)
                    b0 += x[0] * y
                    b1 += x[1] * y
                return (-s_val * b0 + 3.0 * b1) / 5.0

            w1_a = noisy_w1(+1)
            w1_b = noisy_w1(-1)
            w1_a2 = noisy_w1(+1)
            if abs(w1_a - w1_b) > thresh_z:
                detected += 1
            if sigma > 0.0 and abs(w1_a - w1_a2) > thresh_z:
                false_split += 1

        snr_sweep[f"sigma_{sigma}"] = {
            "analytic_power": round(analytic_power, 4),
            "mc_power_2000": round(detected / n_mc, 4),
            "analytic_null_fp": round(analytic_null, 4),
            "mc_null_fp_2000": round(false_split / n_mc, 4),
        }

    return {
        "belief_quantization_cold_H": quant_report,
        "exact_2se_sigma_crossing": round(sigma_2se, 6),
        "noisy_continuation_snr_cliff": snr_sweep,
    }


# ============================================================================
# WORLD 6: Higher-Dimensional Factored Plant (d=12 Exact Oracle + Quotient Scale)
# ============================================================================
def decode_base3(idx: int, k: int) -> Tuple[int, ...]:
    vals = [0] * k
    x = idx
    for i in range(k):
        vals[i] = x % 3
        x //= 3
    return tuple(vals)


def encode_base3(vals: Sequence[int]) -> int:
    idx = 0
    mult = 1
    for v in vals:
        idx += v * mult
        mult *= 3
    return idx


def global_exact_viability_d12(mode: str, bus_cap: int = 2) -> Tuple[Set[int], float]:
    t0 = time.perf_counter()
    k = 6
    n_safe = 3 ** k
    decoded = [decode_base3(i, k) for i in range(n_safe)]
    viab = set(range(n_safe))

    while True:
        nxt_viab = set()
        for s_idx in viab:
            st = decoded[s_idx]
            found = False
            for act_mask in range(1 << k):
                if mode == "6A_decoupled":
                    vent_ok = [True] * k
                elif mode == "6B_pairwise":
                    vent_ok = [False] * k
                    for p in range(0, k, 2):
                        ok = (((act_mask >> p) & 1) + ((act_mask >> (p + 1)) & 1)) <= 1
                        vent_ok[p] = ok
                        vent_ok[p + 1] = ok
                elif mode == "6C_global_bus":
                    ok = (act_mask.bit_count() <= bus_cap)
                    vent_ok = [ok] * k
                else:
                    raise ValueError(mode)

                nxt_st = [0] * k
                alive = True
                for c in range(k):
                    sc = st[c]
                    ac = (act_mask >> c) & 1
                    if ac == 1 and vent_ok[c]:
                        nxt_st[c] = 0
                    else:
                        if sc == 0:
                            nxt_st[c] = 0
                        elif sc == 1:
                            nxt_st[c] = 2
                        else:
                            alive = False
                            break
                if alive and encode_base3(nxt_st) in viab:
                    found = True
                    break
            if found:
                nxt_viab.add(s_idx)
        if nxt_viab == viab:
            break
        viab = nxt_viab

    return viab, (time.perf_counter() - t0) * 1000.0


def solve_pair_viability(pair_vent_cap: int) -> Set[Tuple[int, int]]:
    safe = {(a, b) for a in range(3) for b in range(3)}
    viab = set(safe)
    while True:
        nxt = set()
        for a, b in viab:
            ok_any = False
            for m in range(4):
                v0, v1 = m & 1, (m >> 1) & 1
                v_ok = (v0 + v1) <= pair_vent_cap
                na = 0 if (v0 and v_ok) else (0 if a == 0 else (2 if a == 1 else 3))
                nb = 0 if (v1 and v_ok) else (0 if b == 0 else (2 if b == 1 else 3))
                if (na, nb) in viab:
                    ok_any = True
                    break
            if ok_any:
                nxt.add((a, b))
        if nxt == viab:
            break
        viab = nxt
    return viab


def solve_symmetry_quotient_6c(k: int, bus_cap: int) -> Tuple[Set[Tuple[int, int]], float]:
    t0 = time.perf_counter()
    states = [(n1, n2) for n1 in range(k + 1) for n2 in range(k + 1 - n1)]
    viab = set(states)
    while True:
        nxt = set()
        for n1, n2 in viab:
            if n2 > bus_cap:
                continue
            rem_vents = bus_cap - n2
            cooled_1 = min(n1, rem_vents)
            next_n2 = n1 - cooled_1
            if (0, next_n2) in viab:
                nxt.add((n1, n2))
        if nxt == viab:
            break
        viab = nxt
    return viab, (time.perf_counter() - t0) * 1000.0


def compare_sets(pred: Set[int], truth: Set[int]) -> dict:
    fs = len(pred - truth)
    fu = len(truth - pred)
    return {
        "pred_size": len(pred),
        "truth_size": len(truth),
        "false_safe_breaches": fs,
        "false_unsafe_conservatism": fu,
        "sound": (fs == 0),
        "exact": (fs == 0 and fu == 0),
    }


def run_world6_factored_dimensions() -> Tuple[dict, dict]:
    k = 6
    n_safe = 3 ** k
    decoded = [decode_base3(i, k) for i in range(n_safe)]
    all_safe = set(range(n_safe))

    oracle_6a, ms_6a = global_exact_viability_d12("6A_decoupled")
    oracle_6b, ms_6b = global_exact_viability_d12("6B_pairwise")
    oracle_6c, ms_6c = global_exact_viability_d12("6C_global_bus", bus_cap=2)

    assert len(oracle_6a) == 729
    assert len(oracle_6b) == 512, f"Expected 512 for 6B, got {len(oracle_6b)}"
    assert len(oracle_6c) == 378, f"Expected 378 for 6C, got {len(oracle_6c)}"

    ag1_6b = {i for i, st in enumerate(decoded) if all(s == 0 for s in st)}
    t0 = time.perf_counter()
    pair_cap1 = solve_pair_viability(1)
    ms_ag2 = (time.perf_counter() - t0) * 1000.0
    ag2_6b = {
        i for i, st in enumerate(decoded)
        if ((st[0], st[1]) in pair_cap1 and (st[2], st[3]) in pair_cap1 and (st[4], st[5]) in pair_cap1)
    }

    pair_cap0 = solve_pair_viability(0)
    ag2_quota_6c = {
        i for i, st in enumerate(decoded)
        if ((st[0], st[1]) in pair_cap1 and (st[2], st[3]) in pair_cap1 and (st[4], st[5]) in pair_cap0)
    }
    assert len(ag2_quota_6c) == 64

    quot_6c, ms_quot_6c = solve_symmetry_quotient_6c(k=6, bus_cap=2)
    quot_6c_expanded = {i for i, st in enumerate(decoded) if (st.count(1), st.count(2)) in quot_6c}

    scale_rows = []
    scale_timings = []
    for k_big, bus_big in [(6, 2), (8, 3), (12, 4)]:
        q_set, q_ms = solve_symmetry_quotient_6c(k=k_big, bus_cap=bus_big)
        scale_rows.append({
            "k_subsystems": k_big,
            "bits_d": 2 * k_big,
            "total_states_4_pow_k": 4 ** k_big,
            "safe_states_3_pow_k": 3 ** k_big,
            "quotient_states": (k_big + 1) * (k_big + 2) // 2,
            "quotient_viable_classes": len(q_set),
            "oracle_parity_scope": "exact_global_oracle_checked" if k_big == 6 else "quotient_scaling_only_no_global_oracle",
        })
        scale_timings.append({"k_subsystems": k_big, "quotient_solve_ms": round(q_ms, 4)})

    math_out = {
        "d12_6A_decoupled": {"independent": compare_sets(all_safe, oracle_6a)},
        "d12_6B_pairwise_shared_vent": {
            "naive_independent": compare_sets(all_safe, oracle_6b),
            "ag1_adversarial": compare_sets(ag1_6b, oracle_6b),
            "ag2_coupled_cliques": compare_sets(ag2_6b, oracle_6b),
        },
        "d12_6C_global_bus_cap2": {
            "naive_independent": compare_sets(all_safe, oracle_6c),
            "ag2_static_quota_1_1_0": compare_sets(ag2_quota_6c, oracle_6c),
            "symmetry_quotient_n1_n2": compare_sets(quot_6c_expanded, oracle_6c),
        },
        "scale_table_d12_d16_d24": scale_rows,
    }
    timing_out = {
        "d12_oracle_6A_ms": round(ms_6a, 3),
        "d12_oracle_6B_ms": round(ms_6b, 3),
        "d12_oracle_6C_ms": round(ms_6c, 3),
        "d12_ag2_pair_solve_ms": round(ms_ag2, 4),
        "d12_quotient_6C_ms": round(ms_quot_6c, 4),
        "scale_quotient_timings": scale_timings,
    }
    return math_out, timing_out


def main() -> None:
    rng = random.Random(SEED)
    w5a = run_world5a_stochastic_viability()
    w5b = run_world5b_noisy_belief_and_continuation(rng)
    w6_math, w6_timing = run_world6_factored_dimensions()
    w7 = run_w7()
    w7_frontier = run_w7_frontier()

    # Deterministic, byte-identical mathematical receipt (zero wall-clock timings inside)
    receipt = {
        "experiment": "MNEM-BC01-STRESS-V4-W7-SUPPORT-FRONTIER",
        "seed": SEED,
        "W5A_stochastic_viability_and_exact_q_quasimetric": w5a,
        "W5B_cold_H_belief_compression_and_analytic_snr": w5b,
        "W6_factored_highdim": w6_math,
        "W7_coupled_continuation_viability_and_space_search": w7,
        "W7B_exact_support_frontier": w7_frontier,
    }
    receipt_bytes = (json.dumps(receipt, indent=2, sort_keys=True) + "\n").encode("utf-8")
    digest = hashlib.sha256(receipt_bytes).hexdigest()

    with open("MNEM-BC01-STRESS-RECEIPT.json", "wb") as f:
        f.write(receipt_bytes)
    with open("MNEM-BC01-STRESS-RECEIPT.json.sha256", "w", encoding="utf-8") as f:
        f.write(f"{digest}  MNEM-BC01-STRESS-RECEIPT.json\n")
    with open("MNEM-BC01-STRESS-TIMING.json", "w", encoding="utf-8") as f:
        f.write(json.dumps({"experiment": "MNEM-BC01-STRESS-V4-W7-SUPPORT-FRONTIER", "timings": w6_timing}, indent=2, sort_keys=True) + "\n")

    f1 = w5a["fixture_5A1_corridor"]
    f2 = w5a["fixture_5A2_retry_quasimetric"]
    print("=== MNEM-BC01 STRESS V4 (FIXED-POINT + W7 SUPPORT FRONTIER) ===")
    print(
        f"W5A-1 | det_empty={f1['det_viab_empty']} | flat_Hub={f1['flat_horizon_V10_Hub']:.9f} "
        f"| fixed_Hub={f1['fixed_V10_Hub']:.9f} | fixed_G0={f1['fixed_V10_G0']:.9f} "
        f"| trace={f1['fixed_point_trace']} | tri_viol={f1['exact_rational_triangle_violations']}"
    )
    print(
        f"W5A-2 | retry_p_exact={f2['retry_exact_hit_prob_q']} | fw_dist={f2['retry_naive_fw_dist']} "
        f"| tri_viol={f2['exact_rational_triangle_violations']}"
    )
    print(f"W5B   | cold_H_quant={w5b['belief_quantization_cold_H']}")
    print(f"W5B   | exact_2se_sigma={w5b['exact_2se_sigma_crossing']} | snr_cliff={w5b['noisy_continuation_snr_cliff']}")
    print(
        f"W6B   | oracle=512 | naive_FS={w6_math['d12_6B_pairwise_shared_vent']['naive_independent']['false_safe_breaches']} "
        f"| ag1_FS=0(conserv={w6_math['d12_6B_pairwise_shared_vent']['ag1_adversarial']['false_unsafe_conservatism']}) "
        f"| ag2_exact={w6_math['d12_6B_pairwise_shared_vent']['ag2_coupled_cliques']['exact']}"
    )
    print(
        f"W6C   | oracle=378 | naive_FS={w6_math['d12_6C_global_bus_cap2']['naive_independent']['false_safe_breaches']} "
        f"| quota64_FS={w6_math['d12_6C_global_bus_cap2']['ag2_static_quota_1_1_0']['false_safe_breaches']} "
        f"| quot_exact={w6_math['d12_6C_global_bus_cap2']['symmetry_quotient_n1_n2']['exact']}"
    )
    print(
        f"W7 | history raw={w7['history_space_closure_enumeration']['full_cold_history_states']} "
        f"MPG_closed={w7['history_space_closure_enumeration']['MPG_root_sufficient_counts']['closed']} "
        f"| quotient={w7['heterogeneous_quotient_enumeration']['full_state_count']}->"
        f"{w7['heterogeneous_quotient_enumeration']['coarsest_quotient_state_count']} "
        f"parity={w7['heterogeneous_quotient_enumeration']['fixed_point_value_parity_all_states']} "
        f"| fixedpoint={w7['receding_horizon_and_allocation']['fixed_point_size']}"
    )
    for row in w7_frontier["rows"]:
        print(
            f"W7B | n={row['evidence_strength_scale']:>2} fp={row['fixed_point_states']:>3} "
            f"nonzero={row['nonempty_hazard_states_in_fixed_point']:>3} "
            f"all_stressed={row['all_stressed_start_survival']} "
            f"one_c0={row['one_stress_c0_survival']} one_c2={row['one_stress_c2_survival']}"
        )
    print(f"Saved byte-deterministic MNEM-BC01-STRESS-RECEIPT.json (sha256={digest[:16]}...) + .sha256 + TIMING sidecar")


if __name__ == "__main__":
    main()
