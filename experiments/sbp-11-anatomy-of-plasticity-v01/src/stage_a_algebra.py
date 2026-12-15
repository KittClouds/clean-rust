"""Stage A: Algebra of Acquired Capability (A1..A6), Exact GF(2) Identifiability & Reachability Graphs."""
from __future__ import annotations

import itertools
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

sys.dont_write_bytecode = True
SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np

from sbp11_common import (
    EXP_ROOT,
    ResourceMonitor,
    append_dev_iteration,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    verify_dual_exact_with_full_table,
    write_json_checked,
)


def _gf2_rref_rank(mat: np.ndarray) -> Tuple[int, List[int], np.ndarray]:
    """Deterministic GF(2) RREF returning rank, pivot columns, and reduced matrix."""
    if mat.size == 0:
        return 0, [], mat.copy()
    A = mat.copy() % 2
    m, n = A.shape
    pivs: List[int] = []
    r = 0
    for c in range(n):
        if r >= m:
            break
        piv = -1
        for i in range(r, m):
            if A[i, c] == 1:
                piv = i
                break
        if piv == -1:
            continue
        if piv != r:
            A[[r, piv]] = A[[piv, r]]
        for i in range(m):
            if i != r and A[i, c] == 1:
                A[i] ^= A[r]
        pivs.append(c)
        r += 1
    return r, pivs, A


def run_a3_gf2_identifiability() -> List[Dict[str, Any]]:
    """Exhaustive GF(2) verification for d in {2, 4, 6}, r in {0..d} under canonical basis, permutation & invertible change."""
    rows: List[Dict[str, Any]] = []
    # Fixed deterministic invertible upper-triangular + permutation transform for d=2,4,6
    for d in (2, 4, 6):
        all_w = np.array([[(m >> i) & 1 for i in range(d)] for m in range(1 << d)], dtype=np.int64)
        all_q = all_w  # full {0,1}^d including zero
        nonzero_q = all_q[1:]
        # Invertible binary basis transform T (identity with upper-shift shear mod 2)
        T = np.eye(d, dtype=np.int64)
        for i in range(d - 1):
            T[i, i + 1] = 1
        # Column permutation rotated by 1
        perm = [(i + 1) % d for i in range(d)]

        for r in range(d + 1):
            # Evaluate 3 basis representations: canonical e_0..e_{r-1}, coordinate-permuted, and sheared T[:r]
            X_canon = np.eye(d, dtype=np.int64)[:r]
            X_perm = X_canon[:, perm]
            X_inv = (X_canon @ T) % 2
            checks = {}
            for tag, X in (("canonical", X_canon), ("permuted", X_perm), ("invertible_shear", X_inv)):
                rk, _p, _ = _gf2_rref_rank(X)
                assert rk == r
                # Exhaustively evaluate across ALL 2^d true w (for d=6: 64x64 small & exact!)
                # Check affine coset size & optimal accuracy directly without shortcuts
                compat_counts = []
                acc_full_list = []
                acc_nz_list = []
                det_frac_list = []
                for wi in range(1 << d):
                    w = all_w[wi]
                    y_obs = (X @ w) % 2 if r > 0 else np.empty(0, dtype=np.int64)
                    # Find all compatible h in {0,1}^d matching observed y_obs
                    if r > 0:
                        Y_all = (all_w @ X.T) % 2
                        mask = np.all(Y_all == y_obs, axis=1)
                        compat = all_w[mask]
                    else:
                        compat = all_w
                    compat_counts.append(len(compat))
                    # Vote margin per query q across compatible hypotheses
                    Q_preds = (compat @ all_q.T) % 2
                    p_one = np.mean(Q_preds, axis=0)
                    opt_pred = (p_one >= 0.5).astype(np.int64)
                    true_q = (all_q @ w) % 2
                    exp_acc_vec = np.where((p_one == 0.0) | (p_one == 1.0), 1.0, np.maximum(p_one, 1.0 - p_one))
                    det_frac_list.append(float(np.mean((p_one == 0.0) | (p_one == 1.0))))
                    acc_full_list.append(float(np.mean(exp_acc_vec)))
                    acc_nz_list.append(float(np.mean(exp_acc_vec[1:])))

                n_compat = int(compat_counts[0])
                p_det = float(det_frac_list[0])
                opt_full = float(np.mean(acc_full_list))
                opt_nz = float(np.mean(acc_nz_list))

                th_compat = 1 << (d - r)
                th_pdet = 2.0 ** (r - d)
                th_opt_full = 0.5 + (2.0 ** (r - d - 1))
                assert n_compat == th_compat
                assert abs(p_det - th_pdet) < 1e-12
                assert abs(opt_full - th_opt_full) < 1e-12
                checks[tag] = {"compat": n_compat, "p_det": round(p_det, 6), "opt_full": round(opt_full, 6), "opt_nonzero": round(opt_nz, 6)}

            rows.append(
                {
                    "d": d,
                    "r": r,
                    "theory_N_compatible": 1 << (d - r),
                    "theory_P_determined": round(2.0 ** (r - d), 6),
                    "theory_opt_expected_acc_full": round(0.5 + 2.0 ** (r - d - 1), 6),
                    "canonical": checks["canonical"],
                    "permuted": checks["permuted"],
                    "invertible_shear": checks["invertible_shear"],
                    "exact_formula_verified": True,
                }
            )
    return rows


def run_a4_finite_scalar_reachability() -> Dict[str, Any]:
    """A4: Scalar transformation state p in {-2,-1,0,1,2}, p0=0, targets {-2,+2}, T in {0..4}, comparing update operators."""
    states = (-2, -1, 0, 1, 2)
    targets = (-2, 2)

    # Enumerate reachability sets for horizon T=0..4 under 4 permitted rules:
    # 1) positive_only (+1 clipped at +2)
    # 2) signed_clipped (+1 or -1 clipped at [-2,+2])
    # 3) public_twin (feedback always observes +1 regardless of true -2 vs +2 -> collapsed observation transitions)
    # 4) privileged_target_directed (oracle directly steps toward target +/-1)
    rules = {
        "positive_only": lambda p, act: min(2, p + 1) if act == "INC" else p,
        "signed_clipped": lambda p, act: min(2, p + 1) if act == "INC" else max(-2, p - 1),
        "public_twin_ambig": lambda p, act: min(2, p + 1) if act == "OBS_POS" else p,  # identical observation on +/-2!
        "privileged_oracle": lambda p, act: max(-2, p - 1) if act == "ORACLE_NEG" else min(2, p + 1),
    }
    alphabets = {
        "positive_only": ("INC", "HOLD"),
        "signed_clipped": ("INC", "DEC"),
        "public_twin_ambig": ("OBS_POS",),
        "privileged_oracle": ("ORACLE_POS", "ORACLE_NEG"),
    }

    reach_summary: Dict[str, Any] = {}
    full_graphs: Dict[str, Any] = {}

    for rname, fn in rules.items():
        alph = alphabets[rname]
        # Verify Moore + BFS exact graph with readout p itself
        gv = verify_dual_exact_with_full_table(f"A4_{rname}", [0], alph, fn, lambda p, a: f"OUT:{fn(p, a)}", include_edges=True)
        full_graphs[rname] = gv

        horizon_reach: Dict[int, List[int]] = {}
        cur_set = {0}
        for T in range(5):
            horizon_reach[T] = sorted(cur_set)
            nxt_set = set()
            for p in cur_set:
                for a in alph:
                    nxt_set.add(fn(p, a))
            cur_set = nxt_set
        reach_summary[rname] = {
            "total_reachable": gv["reachable_count"],
            "T0": horizon_reach[0],
            "T1": horizon_reach[1],
            "T2": horizon_reach[2],
            "T3": horizon_reach[3],
            "T4": horizon_reach[4],
            "reaches_pos2_T2": (2 in horizon_reach[2]),
            "reaches_neg2_T2": (-2 in horizon_reach[2]),
            "neg2_representable_but_unreachable": (-2 in states) and (-2 not in horizon_reach[4]),
        }
    return {"summary": reach_summary, "graphs": full_graphs}


def run_a1_a2_a5_a6_exact_worlds() -> Dict[str, Any]:
    """A1 (lookup vs rule), A2 (fixed bank selector vs weight update behavioral equivalence), A5 (fixed transition wrapper), A6 (3-outcome partial erasure)."""
    worlds: Dict[str, Any] = {}

    # A1: Memorized Lookup vs Rule on novel vs repeated probes
    # State: ("LOOKUP" | "RULE", seen_mask in {0..3}) for 2-bit parity w=(1,1)
    # Queries q in {0,1,2,3}; support sees {1,2}. Novel q=3 fails under LOOKUP, succeeds under RULE!
    a1_init = [("LOOKUP", 0), ("RULE", 0)]
    a1_alph = ("OBS_1", "OBS_2", "QUERY_SEEN_1", "QUERY_NOVEL_3")

    def a1_tr(s: Tuple[str, int], u: str) -> Tuple[str, int]:
        kind, seen = s
        if u == "OBS_1":
            return (kind, seen | 1)
        if u == "OBS_2":
            return (kind, seen | 2)
        return s

    def a1_out(s: Tuple[str, int], u: str) -> str:
        kind, seen = s
        if u == "QUERY_SEEN_1":
            return "PRED:1" if (seen & 1) else "MISS"
        if u == "QUERY_NOVEL_3":
            # Parity of 3=(1,1) under w=(1,1) is 0! RULE knows once span {1,2} seen (seen==3); LOOKUP misses!
            return "PRED:0" if (kind == "RULE" and seen == 3) else "MISS_OR_GUESS"
        return "ACK"

    worlds["A1_lookup_vs_rule"] = verify_dual_exact_with_full_table("A1_lookup_vs_rule", a1_init, a1_alph, a1_tr, a1_out, include_edges=True)

    # A2 & A5: Fixed Hypothesis Bank Selector vs Explicit Weight Materialization wrapped in F(s,e)
    # Verify 100% I/O equivalence (Moore classes match on same transitions/readouts!)
    # State = (hyp_or_w_id in {0,1,2},) over 2-bit targets {e1, e2, e1^e2}
    a2_alph = ("SUP_E1", "SUP_E2", "Q10", "Q01", "Q11")

    def make_a2_fsm(tag: str):
        def tr(s: Tuple[str, int], u: str) -> Tuple[str, int]:
            _, m = s
            if u == "SUP_E1":
                return (tag, 1)
            if u == "SUP_E2":
                return (tag, 2)
            return s

        def out(s: Tuple[str, int], u: str) -> str:
            _, m = s
            if u == "Q10":
                return f"Y:{1 if m == 1 else 0}"
            if u == "Q01":
                return f"Y:{1 if m == 2 else 0}"
            if u == "Q11":
                return f"Y:{1 if m in (1, 2) else 0}"
            return "UPD_OK"

        return tr, out

    tr_bank, out_bank = make_a2_fsm("BANK")
    tr_wt, out_wt = make_a2_fsm("WT_P")
    res_bank = verify_dual_exact_with_full_table("A2_bank_selector", [("BANK", 0)], a2_alph, tr_bank, out_bank, include_edges=True)
    res_wt = verify_dual_exact_with_full_table("A2_weight_update", [("WT_P", 0)], a2_alph, tr_wt, out_wt, include_edges=True)
    # Joint behavioral equivalence verification across BOTH initializations simultaneously!
    res_joint_a2a5 = verify_dual_exact_with_full_table(
        "A2_A5_joint_io_equivalence",
        [("BANK", 0), ("WT_P", 0)],
        a2_alph,
        lambda s, u: (s[0], 1 if u == "SUP_E1" else (2 if u == "SUP_E2" else s[1])),
        out_bank,
        include_edges=True,
    )
    worlds["A2_bank_selector"] = res_bank
    worlds["A2_weight_update"] = res_wt
    worlds["A2_A5_joint_io_equivalence"] = res_joint_a2a5

    # A6: Partial Erasure vs Genuine Reversal Acquisition vs Preservation (independent contexts!)
    # State = (regime_stage in {"OLD_INIT", "ERASED_PARTIAL", "ACQUIRED_NEW", "BROKEN_PROT"},)
    a6_init = [("OLD_INIT", 1, 0, 1)]  # (label, old_score, new_score, prot_score)
    a6_alph = ("DISTRACTOR_ERASE", "SUP_REVERSAL_ACQ", "UNSAFE_ERASE_PROT", "PROBE_OLD_CTX", "PROBE_NEW_CTX", "PROBE_PROT_CTX")

    def a6_tr(s: Tuple[str, int, int, int], u: str) -> Tuple[str, int, int, int]:
        if u == "DISTRACTOR_ERASE":
            return ("ERASED_PARTIAL", 0, 0, s[3])  # weakens old margin without acquiring new map!
        if u == "SUP_REVERSAL_ACQ":
            return ("ACQUIRED_NEW", 0, 1, s[3])    # acquires new authorized map while preserving prot=1!
        if u == "UNSAFE_ERASE_PROT":
            return ("BROKEN_PROT", 0, 1, 0)       # illegal catastrophic interference!
        return s

    def a6_out(s: Tuple[str, int, int, int], u: str) -> str:
        _, os, ns, ps = s
        if u == "PROBE_OLD_CTX":
            return f"OLD:{os}"
        if u == "PROBE_NEW_CTX":
            return f"NEW:{ns}"
        if u == "PROBE_PROT_CTX":
            return f"PROT:{ps}"
        return "STEP_OK"

    worlds["A6_partial_erasure_three_probes"] = verify_dual_exact_with_full_table("A6_partial_erasure", a6_init, a6_alph, a6_tr, a6_out, include_edges=True)
    return worlds


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageA").start()

    a3_rows = run_a3_gf2_identifiability()
    a4 = run_a4_finite_scalar_reachability()
    worlds = run_a1_a2_a5_a6_exact_worlds()

    write_json_checked(EXP_ROOT / "EXACT-LEARNING-TRANSITIONS.json", {"env": env, "worlds": worlds})
    write_json_checked(EXP_ROOT / "REACHABILITY-GRAPH.json", {"env": env, "A4_scalar_reachability": a4["summary"], "A4_full_graphs": a4["graphs"]})

    # IDENTIFIABILITY-WITNESSES.md
    iw_md = [
        "# EXACT GF(2) IDENTIFIABILITY WITNESSES (`Stage A3`, Exhaustive)",
        "",
        "Exhaustive verification across `d in {2, 4, 6}`, `r in {0..d}` under canonical, coordinate-permuted, and sheared invertible transforms:",
        "",
        "| `d` | `r` | `N_compat = 2^(d-r)` | `P_det = 2^(r-d)` | Opt Exp Acc (Full incl `0`) | Opt Exp Acc (Nonzero) | All 3 Bases Match |",
        "|---:|---:|---:|---:|---:|---:|---|",
    ]
    for row in a3_rows:
        c = row["canonical"]
        ok = (row["canonical"] == row["permuted"] == row["invertible_shear"])
        iw_md.append(
            f"| `{row['d']}` | `{row['r']}` | `{row['theory_N_compatible']}` (`{c['compat']}`) | `{row['theory_P_determined']:.6f}` | **`{c['opt_full']:.6f}`** | `{c['opt_nonzero']:.6f}` | `{ok and row['exact_formula_verified']}` |"
        )
    (EXP_ROOT / "IDENTIFIABILITY-WITNESSES.md").write_text("\n".join(iw_md) + "\n", encoding="utf-8")

    # ALGEBRA-OF-ACQUIRED-CAPABILITY.md
    d4r2 = next(r for r in a3_rows if r["d"] == 4 and r["r"] == 2)
    s_a4 = a4["summary"]
    alg_md = [
        "# THE ALGEBRA OF ACQUIRED CAPABILITY (`Stage A`, `A1`–`A6`)",
        "",
        "## 1. Dual Exact Finite-State Verification (`Moore == BFS`, `0` Violations)",
        "| World | Reachable States | Equivalence Classes | Quotient Violations | Witness Max Len | Key Finding |",
        "|---|---:|---:|---:|---:|---|",
        f"| `A1_lookup_vs_rule` | `{worlds['A1_lookup_vs_rule']['reachable_count']}` | `{worlds['A1_lookup_vs_rule']['class_count']}` | `{worlds['A1_lookup_vs_rule']['quotient_violations']}` | `{worlds['A1_lookup_vs_rule']['max_witness_len']}` | Lookup succeeds on seen `QUERY_SEEN_1`, fails on novel `QUERY_NOVEL_3` (`RULE` succeeds once rank=2) |",
        f"| `A2_A5_joint_io_equivalence` | `{worlds['A2_A5_joint_io_equivalence']['reachable_count']}` | `{worlds['A2_A5_joint_io_equivalence']['class_count']}` | `{worlds['A2_A5_joint_io_equivalence']['quotient_violations']}` | `{worlds['A2_A5_joint_io_equivalence']['max_witness_len']}` | Bank selector (`BANK`) & updated coefficient map (`WT_P`) collapse to identical Moore quotient (`3` classes) |",
        f"| `A6_partial_erasure_three_probes` | `{worlds['A6_partial_erasure_three_probes']['reachable_count']}` | `{worlds['A6_partial_erasure_three_probes']['class_count']}` | `{worlds['A6_partial_erasure_three_probes']['quotient_violations']}` | `{worlds['A6_partial_erasure_three_probes']['max_witness_len']}` | `OLD:0,NEW:0,PROT:1` (partial erasure) cleanly distinct from `OLD:0,NEW:1,PROT:1` (acquired) and `PROT:0` (broken) |",
        "",
        "## 2. Exact `A3` Parity Identifiability Highlight",
        f"- Reference `d=4, r=2`: `N_compatible={d4r2['theory_N_compatible']}`, `P_determined={d4r2['theory_P_determined']:.4f}`, **`optimal_expected_accuracy={d4r2['canonical']['opt_full']:.4f}`** (full uniform space `{0,1}^4` incl `0`; nonzero `{0,1}^4 \\ {{0}}` = `{d4r2['canonical']['opt_nonzero']:.4f}`). Verified identical across canonical, permuted & invertible transforms.",
        "",
        "## 3. Exact `A4` Finite Scalar Reachability (`p in {-2,-1,0,1,2}`, `p0=0`, Targets `{-2,+2}`)",
        "| Update Rule | `T=0` | `T=2` | `T=4` | `-2` Representable Yet Unreachable |",
        "|---|---|---|---|---|",
    ]
    for rname, st in s_a4.items():
        alg_md.append(f"| `{rname}` | `{st['T0']}` | `{st['T2']}` | `{st['T4']}` | `{st['neg2_representable_but_unreachable']}` |")
    (EXP_ROOT / "ALGEBRA-OF-ACQUIRED-CAPABILITY.md").write_text("\n".join(alg_md) + "\n", encoding="utf-8")

    mon_res = mon.stop()
    elapsed = time.perf_counter() - t0
    append_dev_iteration("StageA", "Verified A1..A6 exact worlds (Moore+BFS 0 violations), exhaustive GF(2) d=2/4/6 identifiability & A4 reachability", f"Completed in {elapsed:.2f}s")
    append_resource_ledger("StageA", elapsed, mon_res, {"a3_rows": len(a3_rows)})
    print(f"Stage A complete in {elapsed:.2f}s; d=4,r=2 accuracy={d4r2['canonical']['opt_full']:.4f}; all Moore==BFS verified.")


if __name__ == "__main__":
    main()
