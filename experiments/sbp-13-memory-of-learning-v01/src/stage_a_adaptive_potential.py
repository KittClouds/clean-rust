"""Stage A for FIREFLY XV / SBP-13: The Adaptive Potential Atlas (A0-A7 exact mathematical references and exhaustive GF(2)^4 code verifier)."""
from __future__ import annotations

import itertools
import json
import math
import sys
import time
from collections import deque
from fractions import Fraction
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp13_common import (
    CAMPAIGN,
    EVAL_FAMILIES,
    EXACT_F64_TOL,
    EXP_ROOT,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    balanced_accuracy_binary,
    enforce_cpu_priority_and_limits,
    update_results_section,
    write_json_checked,
)


def run_a0_adaptive_reserve() -> Dict[str, Any]:
    """A0 / A0.1 / A0.2 / A0.3: Exact transition-graph enumeration for Flexible, Specialized, Locked learners."""
    goals = ("B", "C", "D")
    all_pairs = [p + q for p in goals for q in goals if p != q]  # BC, BD, CB, CD, DB, DC
    learners = {
        "flexible": (frozenset({"B", "C", "D"}), frozenset({"B", "C", "D"})),
        "specialized": (frozenset({"B", "C"}), frozenset({"C", "D"})),
        "locked": (frozenset({"B", "C", "D"}), frozenset()),
    }

    graphs: Dict[str, Any] = {}
    summary: Dict[str, Any] = {}

    for lname, (cap1, cap2) in learners.items():
        # Enumerate states (slot1_occ, slot2_occ) where None means empty
        init = (None, None)
        states_seen: List[Tuple[Optional[str], Optional[str]]] = [init]
        q: deque = deque([init])
        transitions: List[Dict[str, Any]] = []
        while q:
            s1, s2 = q.popleft()
            for g in goals:
                if g == s1 or g == s2:
                    continue
                placed = False
                if s1 is None and g in cap1:
                    ns = (g, s2)
                    transitions.append({"from": (s1, s2), "goal": g, "slot": 1, "to": ns, "blocked": False})
                    placed = True
                    if ns not in states_seen:
                        states_seen.append(ns)
                        q.append(ns)
                if s2 is None and g in cap2:
                    ns = (s1, g)
                    transitions.append({"from": (s1, s2), "goal": g, "slot": 2, "to": ns, "blocked": False})
                    placed = True
                    if ns not in states_seen:
                        states_seen.append(ns)
                        q.append(ns)
                if not placed:
                    transitions.append({"from": (s1, s2), "goal": g, "slot": None, "to": None, "blocked": True})

        # Single goals reachable
        single_ok = sum(1 for g in goals if (g in cap1 or g in cap2))

        # Offline foresight feasibility per pair
        offline_paths: Dict[str, List[Tuple[int, int]]] = {}
        for pair in all_pairs:
            g1, g2 = pair[0], pair[1]
            paths = []
            for s1_first in (1, 2):
                ok1 = (s1_first == 1 and g1 in cap1) or (s1_first == 2 and g1 in cap2)
                if not ok1:
                    continue
                for s2_second in (1, 2):
                    if s2_second == s1_first:
                        continue
                    ok2 = (s2_second == 1 and g2 in cap1) or (s2_second == 2 and g2 in cap2)
                    if ok2:
                        paths.append((s1_first, s2_second))
            offline_paths[pair] = paths
        offline_count = sum(1 for v in offline_paths.values() if v)

        # Best deterministic online policy over choice maps {g1 -> chosen_slot}
        # Only non-trivial choice is when g1 fits BOTH slots (i.e. B/C/D for flexible, C for specialized)
        best_det_online = 0
        det_policy_details = []
        choice_domains = {}
        for g1 in goals:
            opts = [s for s, cap in ((1, cap1), (2, cap2)) if g1 in cap]
            choice_domains[g1] = opts if opts else [0]
        for cB in choice_domains["B"]:
            for cC in choice_domains["C"]:
                for cD in choice_domains["D"]:
                    cmap = {"B": cB, "C": cC, "D": cD}
                    wins = 0
                    failed_pairs = []
                    for pair in all_pairs:
                        g1, g2 = pair[0], pair[1]
                        sl1 = cmap[g1]
                        if sl1 == 0:
                            failed_pairs.append(pair)
                            continue
                        sl2 = 2 if sl1 == 1 else 1
                        ok2 = (sl2 == 1 and g2 in cap1) or (sl2 == 2 and g2 in cap2)
                        if ok2:
                            wins += 1
                        else:
                            failed_pairs.append(pair)
                    if wins > best_det_online:
                        best_det_online = wins
                    det_policy_details.append({"choice_map": cmap, "wins": wins, "failed_pairs": failed_pairs})

        # Fair randomized online policy on C-first (50/50 slot 1 vs slot 2) under oblivious vs adaptive adversary
        oblivious_expected = 0.0
        for pair in all_pairs:
            g1, g2 = pair[0], pair[1]
            opts = [s for s, cap in ((1, cap1), (2, cap2)) if g1 in cap]
            if opts:
                p_win = sum(1 for sl1 in opts if ((2 if sl1 == 1 else 1) == 1 and g2 in cap1) or ((2 if sl1 == 1 else 1) == 2 and g2 in cap2)) / len(opts)
                oblivious_expected += p_win / len(all_pairs)

        # A0.1: Legal 1-relocation budget for Specialized learner
        # If first goal placed in slot s1, and g2 only fits s1, relocate g1 from s1 to s2 (if g1 fits s2) then place g2 in s1!
        reloc_wins = 0
        for pair in all_pairs:
            g1, g2 = pair[0], pair[1]
            # Try worst initial deterministic placement of g1 that had failed without reloc
            sl1 = [s for s, cap in ((1, cap1), (2, cap2)) if g1 in cap]
            if sl1:
                s_init = sl1[0]
                s_other = 2 if s_init == 1 else 1
                if (s_other == 1 and g2 in cap1) or (s_other == 2 and g2 in cap2):
                    reloc_wins += 1
                else:
                    # Try 1 legal relocation of g1 to s_other, freeing s_init for g2!
                    can_move_g1 = (s_other == 1 and g1 in cap1) or (s_other == 2 and g1 in cap2)
                    can_g2_sinit = (s_init == 1 and g2 in cap1) or (s_init == 2 and g2 in cap2)
                    if can_move_g1 and can_g2_sinit:
                        reloc_wins += 1

        # A0.2: Retirement variant on Locked (1 slot): once B in slot 1 is retired via authority event, D can occupy slot 1!
        retire_restores_slot1 = (cap1 == frozenset({"B", "C", "D"}))

        graphs[lname] = {
            "states": [list(s) for s in states_seen],
            "transitions": transitions,
            "offline_paths": offline_paths,
            "deterministic_policies": det_policy_details[:8],
        }
        summary[lname] = {
            "single_goals_reachable": f"{single_ok}/3",
            "offline_pairs_feasible": f"{offline_count}/6",
            "best_deterministic_online": f"{best_det_online}/6",
            "guaranteed_all_pairs_online": (best_det_online == 6),
            "oblivious_random_uniform_prob": round(oblivious_expected, 6),
            "adaptive_adversary_worst_case_guarantee": (best_det_online == 6),
            "relocation_budget1_online": f"{reloc_wins}/6",
            "retirement_frees_slot1": retire_restores_slot1,
        }

    # A0.3: Hidden Goal Twins (next goal is either B or D after C in locked/ambiguous, forced 50% BA)
    twin_ba = balanced_accuracy_binary([1, 0, 1, 0], [1, 1, 0, 0])  # Coupled opposite goals under identical public state
    summary["hidden_goal_twins_forced_ba"] = twin_ba
    summary["pass"] = bool(
        summary["flexible"]["offline_pairs_feasible"] == "6/6"
        and summary["flexible"]["best_deterministic_online"] == "6/6"
        and summary["specialized"]["offline_pairs_feasible"] == "6/6"
        and summary["specialized"]["best_deterministic_online"] == "5/6"
        and summary["specialized"]["relocation_budget1_online"] == "6/6"
        and summary["locked"]["offline_pairs_feasible"] == "0/6"
        and twin_ba == 0.5
    )
    write_json_checked(EXP_ROOT / "EXACT-ADAPTIVE-TRANSITION-GRAPHS.json", graphs)
    return summary


def run_a1_trainability_and_geometry() -> Dict[str, Any]:
    """A1: f(x)=a*x1 + b*c*x2 (S1=(1,0,0) vs S2=(1,0,1)), GD lr=0.10 H=16, causal rescue, local ellipsoid & nonlinear leak."""
    lr, H = 0.10, 16

    def _run_gd(a0: float, b0: float, c0: float) -> Dict[str, Any]:
        a, b, c = a0, b0, c0
        grad_b0 = (b * c - 1.0) * c
        grad_c0 = (b * c - 1.0) * b
        for _ in range(H):
            err = b * c - 1.0
            gb = err * c
            gc = err * b
            b -= lr * gb
            c -= lr * gc
        return {
            "grad_b_init": grad_b0,
            "grad_c_init": grad_c0,
            "final_b": b,
            "final_c": c,
            "final_f_e1": a * 1.0 + b * c * 0.0,
            "final_f_e2": b * c,
            "final_loss": 0.5 * ((b * c - 1.0) ** 2),
        }

    s1_native = _run_gd(1.0, 0.0, 0.0)
    s2_native = _run_gd(1.0, 0.0, 1.0)
    # Causal rescue on S1: set c=1 while b=0 (exact f_pre(x) = x1 unchanged!) -> run GD vs no-learning c=1
    s1_rescued_no_learn = {"pre_f_e1": 1.0, "pre_f_e2": 0.0 * 1.0, "post_f_e2": 0.0, "final_loss": 0.5}
    s1_rescued_gd = _run_gd(1.0, 0.0, 1.0)
    s1_sham_gd = _run_gd(1.0, 0.0, 0.0)

    # Local adaptive geometry: singular values {1.00, 0.30, 0.03, 0.00} of A = Jt N (d=6, 2 protected canonical e1,e2)
    N = np.eye(6, dtype=np.float64)[:, 2:]  # 6x4 nullspace
    s_vals = np.array([1.00, 0.30, 0.03, 0.00], dtype=np.float64)
    Jt = np.zeros((4, 6), dtype=np.float64)
    Jt[:, 2:] = np.diag(s_vals)
    A = Jt @ N
    r_bud = 2.0
    # Compare support function h(u) = r * ||N^T Jt^T u||_2 for u = e_i vs radial reachability rho(u) along unit ray u
    ellipsoid_rows = []
    for j in range(4):
        u = np.zeros(4)
        u[j] = 1.0
        support_val = r_bud * float(np.linalg.norm(N.T @ (Jt.T @ u)))
        # Exact radial max t >= 0 such that t * u in {A v : ||v|| <= r_bud} -> t <= r_bud * sigma_j
        radial_val = r_bud * s_vals[j]
        ellipsoid_rows.append({"coord": j, "sigma": float(s_vals[j]), "support_h": support_val, "radial_reach": radial_val})

    # Nonlinear protection leak f(theta) = theta^2 at 0
    nl_leak = [{"step": st, "J0": 0.0, "leak": st * st} for st in (0.01, 0.10)]

    return {
        "S1_native": s1_native,
        "S2_native": s2_native,
        "S1_causal_rescue_no_learn": s1_rescued_no_learn,
        "S1_causal_rescue_plus_gd": s1_rescued_gd,
        "S1_sham_plus_gd": s1_sham_gd,
        "ellipsoid": ellipsoid_rows,
        "nonlinear_theta2_leak": nl_leak,
        "pass": bool(
            s1_native["grad_b_init"] == 0.0
            and abs(s2_native["grad_b_init"] - (-1.0)) <= EXACT_F64_TOL
            and s1_native["final_f_e2"] == 0.0
            and s2_native["final_f_e2"] > 0.90
            and s1_native["final_f_e1"] == 1.0
            and s2_native["final_f_e1"] == 1.0
            and s1_rescued_gd["final_f_e2"] > 0.90
            and s1_sham_gd["final_f_e2"] == 0.0
        ),
    }


def run_a2_continuation_quotients() -> Dict[str, Any]:
    """A2: Exact scalar OLS continuation k in {1, 10, 100} + finite rational Moore partition under H=0,1,2 + retraction."""
    k_tests = []
    for k in (1, 10, 100):
        # G=k, b=k -> w=1; update with (1, -1) -> G=k+1, b=k-1 -> w_new = (k-1)/(k+1)
        w_init = Fraction(k, k)
        w_after = Fraction(k - 1, k + 1)
        expected = float(Fraction(k - 1, k + 1))
        k_tests.append({
            "k": k,
            "w_init_exact": str(w_init),
            "w_after_contradiction_exact": str(w_after),
            "w_after_float": round(float(w_after), 7),
            "abs_err": abs(float(w_after) - expected),
        })

    # Bounded rational continuation graph: states = (n_pos, n_neg) with n_pos >= 1, n_pos + n_neg <= 4
    # (G = n_pos + n_neg, b = n_pos - n_neg, current prediction w = b/G)
    states = [(np_, nn_) for np_ in range(1, 5) for nn_ in range(0, 5 - np_)]
    actions = ("OBS_POS", "OBS_NEG", "RETRACT_POS")

    def _step(st: Tuple[int, int], act: str) -> Optional[Tuple[int, int]]:
        np_, nn_ = st
        if np_ + nn_ >= 4 and act in ("OBS_POS", "OBS_NEG"):
            return None
        if act == "OBS_POS":
            return (np_ + 1, nn_)
        if act == "OBS_NEG":
            return (np_, nn_ + 1)
        if act == "RETRACT_POS":
            return (np_ - 1, nn_) if np_ > 1 else None
        return None

    def _out(st: Tuple[int, int]) -> Fraction:
        return Fraction(st[0] - st[1], st[0] + st[1])

    # Signature refinement over horizons H = 0, 1, 2 (prediction only -> +1 step -> +2 steps w/ retraction)
    def _sig(st: Tuple[int, int], h: int, allow_retract: bool) -> Any:
        if h == 0:
            return str(_out(st))
        acts = actions if allow_retract else ("OBS_POS", "OBS_NEG")
        sub = []
        for a in acts:
            ns = _step(st, a)
            sub.append((a, None if ns is None else _sig(ns, h - 1, allow_retract)))
        return (str(_out(st)), tuple(sub))

    partitions: Dict[str, Any] = {}
    for h, ret in ((0, False), (1, False), (2, False), (2, True)):
        groups: Dict[Any, List[Tuple[int, int]]] = {}
        for st in states:
            groups.setdefault(_sig(st, h, ret), []).append(st)
        key = f"H{h}_{'with_retract' if ret else 'learn_only'}"
        partitions[key] = {
            "class_count": len(groups),
            "classes": [[list(s) for s in grp] for grp in sorted(groups.values(), key=lambda g: g[0])],
        }

    # Verify witness pair (1, 0) vs (2, 0): identical at H=0 (both output 1), split strictly at H=1 (0 vs 1/3)!
    quotient_out = {"k_contradictions": k_tests, "bounded_rational_states": [list(s) for s in states], "partitions": partitions}
    write_json_checked(EXP_ROOT / "FUNCTIONAL-CONTINUATION-QUOTIENTS.json", quotient_out)

    return {
        "k_contradictions": k_tests,
        "H0_classes": partitions["H0_learn_only"]["class_count"],
        "H1_classes": partitions["H1_learn_only"]["class_count"],
        "H2_classes": partitions["H2_learn_only"]["class_count"],
        "H2_retract_classes": partitions["H2_with_retract"]["class_count"],
        "pass": bool(
            k_tests[0]["w_after_float"] == 0.0
            and abs(k_tests[1]["w_after_float"] - 0.8181818) < 1e-6
            and abs(k_tests[2]["w_after_float"] - 0.9801980) < 1e-6
            and partitions["H0_learn_only"]["class_count"] < partitions["H1_learn_only"]["class_count"]
        ),
    }


def run_a3_consolidation_and_retraction() -> Dict[str, Any]:
    """A3: Fixed-weight (G,b,c) merge and retraction vs independent replay (d in {2,4,8}, alpha in {0.01,0.1,1.0}) + Identity-Retraction Twins."""
    rng = np.random.default_rng(15003)
    merge_retract_rows = []
    max_err_all = 0.0
    for d in (2, 4, 8):
        X1 = rng.standard_normal((12, d))
        X2 = rng.standard_normal((12, d))
        a1 = rng.uniform(0.3, 1.5, size=12)
        a2 = rng.uniform(0.3, 1.5, size=12)
        w_t = rng.standard_normal(d) / math.sqrt(d)
        y1 = X1 @ w_t + 0.1 * rng.standard_normal(12)
        y2 = X2 @ w_t + 0.1 * rng.standard_normal(12)

        G1 = (X1 * a1[:, None]).T @ X1
        b1 = X1.T @ (a1 * y1)
        c1 = float(np.sum(a1 * y1 * y1))
        G2 = (X2 * a2[:, None]).T @ X2
        b2 = X2.T @ (a2 * y2)
        c2 = float(np.sum(a2 * y2 * y2))

        G_merge = G1 + G2
        b_merge = b1 + b2
        c_merge = c1 + c2
        X_all = np.vstack([X1, X2])
        y_all = np.concatenate([y1, y2])
        a_all = np.concatenate([a1, a2])

        # Retract first 3 records from X1
        G_ret = G_merge - (X1[:3] * a1[:3, None]).T @ X1[:3]
        b_ret = b_merge - X1[:3].T @ (a1[:3] * y1[:3])
        c_ret = c_merge - float(np.sum(a1[:3] * y1[:3] * y1[:3]))
        X_surv = np.vstack([X1[3:], X2])
        y_surv = np.concatenate([y1[3:], y2])
        a_surv = np.concatenate([a1[3:], a2])

        for alpha in (0.01, 0.10, 1.00):
            w_m_stat = np.linalg.solve(G_merge + alpha * np.eye(d), b_merge)
            w_m_rep = np.linalg.solve((X_all * a_all[:, None]).T @ X_all + alpha * np.eye(d), X_all.T @ (a_all * y_all))
            L_m_stat = float(w_m_stat @ (G_merge + alpha * np.eye(d)) @ w_m_stat - 2.0 * (b_merge @ w_m_stat) + c_merge)
            L_m_rep = float(np.sum(a_all * (X_all @ w_m_rep - y_all) ** 2) + alpha * (w_m_rep @ w_m_rep))

            w_r_stat = np.linalg.solve(G_ret + alpha * np.eye(d), b_ret)
            w_r_rep = np.linalg.solve((X_surv * a_surv[:, None]).T @ X_surv + alpha * np.eye(d), X_surv.T @ (a_surv * y_surv))
            err = max(float(np.max(np.abs(w_m_stat - w_m_rep))), abs(L_m_stat - L_m_rep), float(np.max(np.abs(w_r_stat - w_r_rep))))
            max_err_all = max(max_err_all, err)
            merge_retract_rows.append({"d": d, "alpha": alpha, "max_abs_diff": err})

    # Identity-Retraction Twins: History A (+1, -1) vs History B (-1, +1) -> identical aggregate (G=2, b=0, c=2)
    twins = {}
    for hname, vals in (("History_A", (1.0, -1.0)), ("History_B", (-1.0, 1.0))):
        G_agg = sum(1.0 for _ in vals)
        b_agg = sum(vals)
        c_agg = sum(v * v for v in vals)
        # Retract Event 1 -> remaining Event 2 has label vals[1]
        surv_y = vals[1]
        w_surv_ols = surv_y
        w_surv_r01 = surv_y / (1.0 + 0.10)
        twins[hname] = {"G_agg": G_agg, "b_agg": b_agg, "c_agg": c_agg, "surv_ols_after_retract_ev1": w_surv_ols, "surv_ridge01": w_surv_r01}

    return {
        "merge_and_retract": merge_retract_rows,
        "max_abs_diff": max_err_all,
        "identity_retraction_twins": twins,
        "pass": bool(max_err_all <= EXACT_F64_TOL and twins["History_A"]["surv_ols_after_retract_ev1"] == -twins["History_B"]["surv_ols_after_retract_ev1"]),
    }


def run_a4_latent_memory_decay() -> Dict[str, Any]:
    """A4: Unexcited coordinate decay (G22=100, b2=100, lam=0.95) across T={0,10,50,100,500} + direction-preserving ref."""
    G0, b0, lam = 100.0, 100.0, 0.95
    rows = []
    max_err = 0.0
    for T in (0, 10, 50, 100, 500):
        # Sequential unexcited update simulation on e1 only -> G22_T = G0 * lam^T, b2_T = b0 * lam^T
        Gt, bt = G0, b0
        for _ in range(T):
            Gt *= lam
            bt *= lam
        w_pre = bt / Gt  # Still 1.0 before contradiction!
        # Deliver x=e2, y=-1
        w_post_sim = (bt - 1.0) / (Gt + 1.0)
        w_post_formula = (100.0 * (lam ** T) - 1.0) / (100.0 * (lam ** T) + 1.0)
        err = abs(w_post_sim - w_post_formula)
        max_err = max(max_err, err)
        rows.append({
            "T": T,
            "retained_info_mass_G22": round(Gt, 8),
            "pre_contradiction_w2": round(w_pre, 12),
            "post_contradiction_w2": round(w_post_sim, 10),
            "preserving_ref_w2": round(99.0 / 101.0, 10),
            "abs_err": err,
        })
    return {
        "cases": rows,
        "max_abs_err": max_err,
        "indistinguishable_noise_vs_shift_note": "Identical observation (x=e2, y=-1) admits both single-sample corruption and true target drift hypotheses without oracle regime flag.",
        "pass": bool(max_err <= EXACT_F64_TOL and abs(rows[3]["post_contradiction_w2"] - (-0.25623965)) < 1e-6),
    }


def run_a5_gf2_subset_distance_verifier() -> Dict[str, Any]:
    """A5: Independent brute-force GF(2)^4 enumeration over all 16,264 subsets of sizes {4,6,8,10,12,15}."""
    d = 4
    all_nz = np.array([[((m >> i) & 1) for i in range(d)] for m in range(1, 1 << d)], dtype=np.int64)  # 15 x 4
    W_nz = all_nz.copy()  # 15 nonzero codewords v != 0

    # Precompute full 15 x 15 inner-product incidence matrix M[i, j] = (all_nz[i] . W_nz[j]) % 2
    M_cw = (all_nz @ W_nz.T) % 2  # row = input index 0..14, col = nonzero v index 0..14

    sizes = (4, 6, 8, 10, 12, 15)
    table = []
    hist_k8 = {0: 0, 1: 0, 2: 0, 3: 0, 4: 0}
    total_subsets = 0
    dmin4_subsets = []

    for k in sizes:
        best_d = 0
        cnt_k = 0
        for comb in itertools.combinations(range(15), k):
            cnt_k += 1
            # Minimum nonzero codeword Hamming weight = min over 15 nonzero v of sum_{i in comb} M_cw[i, v]
            cw_weights = np.sum(M_cw[list(comb), :], axis=0)
            d_min = int(np.min(cw_weights))
            if d_min > best_d:
                best_d = d_min
            if k == 8:
                hist_k8[d_min] = hist_k8.get(d_min, 0) + 1
                if d_min == 4:
                    dmin4_subsets.append(comb)
        total_subsets += cnt_k
        table.append({"k": k, "num_subsets": cnt_k, "best_d_min": best_d})

    # Verify the 15 d_min=4 k=8 subsets are the exact 15 affine hyperplanes a.x = 1 (mod 2)
    affine_hyperplanes = set()
    for a_idx in range(15):
        a_vec = all_nz[a_idx]
        hp = tuple(i for i in range(15) if int((all_nz[i] @ a_vec) % 2) == 1)
        affine_hyperplanes.add(hp)
    k8_d4_matches_hyperplanes = (set(dmin4_subsets) == affine_hyperplanes)

    verifier = {
        "d": d,
        "total_subsets_enumerated": total_subsets,
        "size_summary": table,
        "k8_histogram": hist_k8,
        "k8_one_error_guaranteed_count": hist_k8[3] + hist_k8[4],
        "k8_dmin4_count": hist_k8[4],
        "k8_dmin4_exact_match_affine_hyperplanes": k8_d4_matches_hyperplanes,
        "pass": bool(
            total_subsets == 16264
            and [r["best_d_min"] for r in table] == [1, 2, 4, 4, 6, 8]
            and hist_k8[1] == 120
            and hist_k8[2] == 2940
            and hist_k8[3] == 3360
            and hist_k8[4] == 15
            and (hist_k8[3] + hist_k8[4]) == 3375
            and k8_d4_matches_hyperplanes
        ),
    }
    write_json_checked(EXP_ROOT / "RETAINED-EVIDENCE-DISTANCE-VERIFIER.json", verifier)
    return verifier


def run_a6_a7_conflict_and_recovery() -> Dict[str, Any]:
    """A6 contextual conflict twins (0.50 forced BA) & A7 exact recovery vs relearning taxonomy."""
    # A6: Identical x=(1,0), Context A has y=1, Context B has y=0 -> with public context: 1.0000 BA; without context (twins): 0.5000!
    ba_public = balanced_accuracy_binary([1, 0, 1, 0], [1, 0, 1, 0])
    ba_hidden_twins = balanced_accuracy_binary([1, 1, 0, 0], [1, 0, 1, 0])  # Coupled opposite labels on identical input

    # A7: Four reference worlds distinguishing Retention, Recovery, Relearning, Irrecoverable
    a7_worlds = [
        {"world": "W1_direct_survival", "feedback_supplied": 0, "restore_ops": 0, "retained_err": 0.0, "classification": "RETENTION"},
        {"world": "W2_latent_recoverable", "feedback_supplied": 0, "restore_ops": 1, "retained_err_before_restore": 1.0, "retained_err_after_restore": 0.0, "classification": "RECOVERY"},
        {"world": "W3_relearning_savings", "feedback_supplied": 4, "restore_ops": 0, "retained_err_zero_fb": 1.0, "post_relearn_err": 0.02, "classification": "RELEARNING"},
        {"world": "W4_irrecoverable", "feedback_supplied": 0, "restore_ops": 1, "retained_err": 1.0, "classification": "IRRECOVERABLE"},
    ]
    return {"A6_public_ba": ba_public, "A6_hidden_twin_forced_ba": ba_hidden_twins, "A7_worlds": a7_worlds, "pass": bool(ba_public == 1.0 and ba_hidden_twins == 0.5)}


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageA").start()
    append_exposure_ledger("StageA_EXACT", "ADAPTIVE_POTENTIAL_ATLAS", [f[1] for f in EVAL_FAMILIES[:1]], "EXACT", "Exact adaptive reserve, trainability, quotients, Gbc, decay, GF(2)^4 distances")

    a0 = run_a0_adaptive_reserve()
    a1 = run_a1_trainability_and_geometry()
    a2 = run_a2_continuation_quotients()
    a3 = run_a3_consolidation_and_retraction()
    a4 = run_a4_latent_memory_decay()
    a5 = run_a5_gf2_subset_distance_verifier()
    a6_a7 = run_a6_a7_conflict_and_recovery()

    all_pass = bool(a0["pass"] and a1["pass"] and a2["pass"] and a3["pass"] and a4["pass"] and a5["pass"] and a6_a7["pass"])
    witnesses = {
        "campaign": CAMPAIGN,
        "stage": "StageA",
        "env": env,
        "A0_reserve": a0,
        "A1_trainability": a1,
        "A2_quotients": a2,
        "A3_consolidation": a3,
        "A4_latent_decay": a4,
        "A5_gf2_summary": {k: v for k, v in a5.items() if k != "k8_histogram"},
        "A6_A7": a6_a7,
        "all_exact_witnesses_pass": all_pass,
    }
    write_json_checked(EXP_ROOT / "EXACT-CONTINUITY-WITNESSES.json", witnesses)
    update_results_section("stage_a", {"gate_a_pass": all_pass, **witnesses})

    # Markdown deliverables
    (EXP_ROOT / "ADAPTIVE-POTENTIAL-ATLAS.md").write_text("\n".join([
        "# THE ADAPTIVE POTENTIAL ATLAS (`Stage A · SBP-13`)",
        "",
        f"- **Gate A (Exact Adaptive References `<= 1e-10`):** `PASS={all_pass}`.",
        f"- **A0 Reserve & Viability:** Flexible `6/6` online; Specialized `6/6` offline vs `5/6` online (`C` first creates bottleneck unless 1 relocation restores `6/6`); Locked `0/6`; Hidden Goal Twins `0.5000`.",
        f"- **A1 Equivalence vs Trainability:** `S1=(1,0,0)` & `S2=(1,0,1)` match (`f=x1`), yet GD `lr=0.10` leaves `S1` at `0.0` while `S2` reaches `{a1['S2_native']['final_f_e2']:.4f}`; resetting `c=1` restores `S1` to `{a1['S1_causal_rescue_plus_gd']['final_f_e2']:.4f}`.",
        f"- **A2 Rational Continuation Quotients:** `k={{1, 10, 100}}` contradict `(1,-1)` to `0.0000`, `0.8181818`, `0.9801980`; behavioral classes expand `H0={a2['H0_classes']} -> H1={a2['H1_classes']} -> H2={a2['H2_classes']}` (`{a2['H2_retract_classes']}` with retraction).",
        f"- **A4 Unexcited Decay (`lam=0.95`):** `T=100` shrinks `G22` to `{a4['cases'][3]['retained_info_mass_G22']:.4f}`, causing `x=e2, y=-1` to flip prediction `{a4['cases'][3]['post_contradiction_w2']:.6f}` vs protected `0.980198`.",
        f"- **A5 GF(2)^4 Optimal Retention:** `16,264` subsets verified; at `k=8`, `{a5['k8_one_error_guaranteed_count']}/6435` guarantee 1-error correction and exactly `15` affine hyperplanes hit `d_min=4`.",
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "ONLINE-VIABILITY-AND-RESERVE-ATLAS.md").write_text("\n".join([
        "# ONLINE VIABILITY & ADAPTIVE RESERVE ATLAS (`Stage A0`)",
        "",
        "| Learner | Single Goal | Offline Foresight | Best Online (Det) | Oblivious Rand | Adaptive Adv Guarantee | 1-Reloc Online |",
        "|---|---:|---:|---:|---:|:---:|---:|",
        *[f"| {k} | {a0[k]['single_goals_reachable']} | {a0[k]['offline_pairs_feasible']} | {a0[k]['best_deterministic_online']} | {a0[k]['oblivious_random_uniform_prob']:.4f} | {a0[k]['adaptive_adversary_worst_case_guarantee']} | {a0[k]['relocation_budget1_online']} |" for k in ("flexible", "specialized", "locked")],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "LOCAL-TRAINABILITY-WITNESSES.md").write_text("\n".join([
        "# LOCAL TRAINABILITY WITNESSES (`Stage A1`)",
        "",
        f"- `S1=(1,0,0)` init grads `(gb, gc)=({a1['S1_native']['grad_b_init']}, {a1['S1_native']['grad_c_init']})` -> `f_final(e2)={a1['S1_native']['final_f_e2']}` (anchor `f(e1)={a1['S1_native']['final_f_e1']}`).",
        f"- `S2=(1,0,1)` init grads `(gb, gc)=({a1['S2_native']['grad_b_init']}, {a1['S2_native']['grad_c_init']})` -> `f_final(e2)={a1['S2_native']['final_f_e2']:.6f}`.",
        f"- Causal Rescue (`c<-1` on `S1`): pre-learn `f(e2)=0.0`, post-GD `f(e2)={a1['S1_causal_rescue_plus_gd']['final_f_e2']:.6f}` vs Sham (`c=0`) `{a1['S1_sham_plus_gd']['final_f_e2']}`.",
        "",
        "## Ellipsoid Support Function vs Radial Reachability (`r=2.0`)",
        "| Coord | sigma | Support `r ||N^T Jt^T u||` | Radial `r * sigma` |",
        "|---:|---:|---:|---:|",
        *[f"| e_{r['coord']} | {r['sigma']:.2f} | {r['support_h']:.4f} | {r['radial_reach']:.4f} |" for r in a1["ellipsoid"]],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "EXACT-CONSOLIDATION-AND-RETRACTION.md").write_text("\n".join([
        "# EXACT CONSOLIDATION & RETRACTION (`Stage A3`)",
        "",
        f"- **Merge & Retraction vs Replay (`d in {{2,4,8}}`, `alpha in {{0.01,0.1,1.0}}`):** max discrepancy = `{a3['max_abs_diff']:.2e} <= 1e-10`.",
        f"- **Identity-Retraction Twins:** History A `(+1,-1)` and History B `(-1,+1)` both consolidate to `(G=2, b=0, c=2)`, yet retracting Event 1 yields OLS `{a3['identity_retraction_twins']['History_A']['surv_ols_after_retract_ev1']:+.1f}` vs `{a3['identity_retraction_twins']['History_B']['surv_ols_after_retract_ev1']:+.1f}`.",
    ]) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    append_resource_ledger("StageA", time.perf_counter() - t0, mon_info, {"all_pass": all_pass})
    append_dev_iteration("StageA", "Executed Stage A0-A7 Adaptive Potential Atlas", f"PASS={all_pass}")
    print(json.dumps({"stage": "StageA", "all_exact_witnesses_pass": all_pass, "a5_k8_dmin4": a5["k8_dmin4_count"]}, indent=2))


if __name__ == "__main__":
    main()
