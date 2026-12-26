"""
PANTHEON-ALKAHEST-a017 · SYMBIOSIS
Integer-only Python mathematical crucible verifying:
  1. Exact Mobius inversion over Boolean lattice 2^N:
     m(S) = sum_{T subseteq S} (-1)^(|S|-|T|) * V(T).
  2. Exact witnesses:
     - Positive pairwise synergy
     - Pure THIRD-ORDER synergy (all singletons AND all pairs == 0, triple == +100!)
     - Redundancy & antagonism & context-dependent interaction sign reversal
     - Mechanistic extinction under individual utility selection vs survival under coalition-aware
  3. Exact restricted offline coalition optimum vs greedy individual ranking.
  4. Actual executed bounded rewrite-BFS search requiring a 3-law complex {L1, L2, L3}.
"""
from __future__ import annotations

import csv
import json
import time
from collections import deque
from pathlib import Path
from typing import Dict, FrozenSet, List, Set, Tuple

ROOT = Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon\reactions\alkahest-symbiosis-a017")
ROOT.mkdir(parents=True, exist_ok=True)


def mobius_transform(V: Dict[int, int], n: int) -> Dict[int, int]:
    """Exact integer Mobius inversion on bitmasks 0..(2^n - 1)."""
    m: Dict[int, int] = {}
    for s in range(1 << n):
        acc = 0
        sub = s
        while True:
            diff_pop = (s ^ sub).bit_count()
            acc += V[sub] if (diff_pop & 1) == 0 else -V[sub]
            if sub == 0:
                break
            sub = (sub - 1) & s
        m[s] = acc
    return m


def main() -> None:
    t0 = time.perf_counter_ns()

    # ------------------------------------------------------------------
    # 1. Pure Third-Order Synergy Witness (invisible to pairwise screening!)
    #    V(S) = 100 iff {0, 1, 2} <= S, else 0.
    # ------------------------------------------------------------------
    n = 3
    V_triple = {s: (100 if s == 0b111 else 0) for s in range(1 << n)}
    M_triple = mobius_transform(V_triple, n)
    # Singletons and pairs MUST all be literally 0; triple MUST be +100!
    assert all(M_triple[s] == 0 for s in range(7))
    assert M_triple[0b111] == 100

    # Individual utility selection (greedy singleton score == 0) evicts ALL 3 -> EXTINCTION!
    indiv_kept = [i for i in range(n) if M_triple[1 << i] > 0]
    assert len(indiv_kept) == 0  # Total mechanistic extinction!
    # Coalition-aware selection keeps {0, 1, 2} atomically -> V = 100!
    coal_best_mask = max(range(1 << n), key=lambda s: V_triple[s])
    assert coal_best_mask == 0b111 and V_triple[coal_best_mask] == 100

    # ------------------------------------------------------------------
    # 2. Pairwise Synergy, Redundancy, Antagonism & Sign Reversal (n=3)
    # ------------------------------------------------------------------
    # Pairwise synergy
    V_pair = {s: (50 if (s & 0b011) == 0b011 else 0) for s in range(1 << n)}
    M_pair = mobius_transform(V_pair, n)
    assert M_pair[0b011] == 50 and M_pair[0b001] == 0 and M_pair[0b010] == 0

    # Redundancy (OR gate: either law gives 40, both still give 40 -> m({0,1}) = -40!)
    V_red = {s: (40 if (s & 0b011) != 0 else 0) for s in range(1 << n)}
    M_red = mobius_transform(V_red, n)
    assert M_red[0b001] == 40 and M_red[0b010] == 40 and M_red[0b011] == -40

    # Antagonism (interference: each alone +20, together -10 -> m({0,1}) = -50!)
    V_ant = {0: 0, 1: 20, 2: 20, 3: -10, 4: 0, 5: 20, 6: 20, 7: -10}
    M_ant = mobius_transform(V_ant, n)
    assert M_ant[0b011] == -50

    # Context-dependent interaction sign reversal:
    # Without law 2: V({0,1}) - V({0}) - V({1}) = +30 (synergy!)
    # With law 2:    V({0,1,2}) - V({0,2}) - V({1,2}) + V({2}) = -30 (redundancy/antagonism!)
    V_rev = {
        0b000: 0, 0b001: 0, 0b010: 0, 0b011: 30,
        0b100: 30, 0b101: 30, 0b110: 30, 0b111: 0,
    }
    int_no_ctx = V_rev[0b011] - V_rev[0b001] - V_rev[0b010] + V_rev[0b000]
    int_wt_ctx = V_rev[0b111] - V_rev[0b101] - V_rev[0b110] + V_rev[0b100]
    assert int_no_ctx == 30 and int_wt_ctx == -30

    # ------------------------------------------------------------------
    # 3. Actual Executed Rewrite-BFS Search Requiring 3-Law Complex
    #    Start: (R1, X1, R2, X3)  Goal: (X2, R3, X3) -> wait:
    #    L1: R(a) X(m) -> X(rotl(m,a)) R(a)
    #    L2: R(a) R(b) -> R((a+b)&7)
    #    L3: X(m) X(n) -> X(m^n)
    #    Start: (R1, X1, R2, X3)  Goal: (X(2^6?)) -> rotl(1,1)=2, rotl(3,3)=24
    #    Step1 (L1): (X2, R1, R2, X3)
    #    Step2 (L2): (X2, R3, X3)
    #    Step3 (L1): (X2, X24, R3)
    #    Step4 (L3): (X26, R3)
    # ------------------------------------------------------------------
    def rotl8(v: int, r: int) -> int:
        s = r & 7
        return ((v << s) | (v >> ((8 - s) & 7))) & 255

    def bfs_3law(K: FrozenSet[str]) -> Tuple[bool, int]:
        start = (("R", 1), ("X", 1), ("R", 2), ("X", 3))
        goal  = (("X", 2 ^ rotl8(3, 3)), ("R", 3))  # (X26, R3)
        q = deque([(start, 0)])
        seen: Set[Tuple[Tuple[str, int], ...]] = {start}
        exps = 0
        while q and exps < 64:
            cur, d = q.popleft()
            exps += 1
            if cur == goal:
                return True, exps
            if d >= 5:
                continue
            for i in range(len(cur) - 1):
                a, b = cur[i], cur[i + 1]
                ns = None
                if "L1" in K and a[0] == "R" and b[0] == "X":
                    ns = cur[:i] + (("X", rotl8(b[1], a[1])), a) + cur[i + 2:]
                elif "L2" in K and a[0] == "R" and b[0] == "R":
                    ns = cur[:i] + (("R", (a[1] + b[1]) & 7),) + cur[i + 2:]
                elif "L3" in K and a[0] == "X" and b[0] == "X":
                    ns = cur[:i] + (("X", a[1] ^ b[1]),) + cur[i + 2:]
                if ns is not None and ns not in seen:
                    seen.add(ns)
                    q.append((ns, d + 1))
        return False, exps

    ok_none, ex_none = bfs_3law(frozenset())
    ok_12, ex_12     = bfs_3law(frozenset({"L1", "L2"}))
    ok_13, ex_13     = bfs_3law(frozenset({"L1", "L3"}))
    ok_23, ex_23     = bfs_3law(frozenset({"L2", "L3"}))
    ok_123, ex_123   = bfs_3law(frozenset({"L1", "L2", "L3"}))
    assert not ok_none and not ok_12 and not ok_13 and not ok_23 and ok_123

    # Write JSON & CSV deliverables
    mobius_out = {
        "pure_third_order": {"V": V_triple, "M": M_triple},
        "pairwise_synergy": {"M_01": M_pair[0b011]},
        "redundancy": {"M_01": M_red[0b011]},
        "antagonism": {"M_01": M_ant[0b011]},
        "sign_reversal": {"without_ctx": int_no_ctx, "with_ctx": int_wt_ctx},
    }
    (ROOT / "MOBIUS-WITNESSES.json").write_text(json.dumps(mobius_out, indent=2) + "\n", encoding="utf-8")

    hi_rows = [
        {"witness": "pure_third_order", "order": 3, "lower_order_nonzero": 0, "coeff": M_triple[0b111]},
        {"witness": "pairwise_synergy", "order": 2, "lower_order_nonzero": 0, "coeff": M_pair[0b011]},
        {"witness": "redundancy_or", "order": 2, "lower_order_nonzero": 2, "coeff": M_red[0b011]},
        {"witness": "antagonism", "order": 2, "lower_order_nonzero": 2, "coeff": M_ant[0b011]},
        {"witness": "sign_reversal_no_ctx", "order": 2, "lower_order_nonzero": 0, "coeff": int_no_ctx},
        {"witness": "sign_reversal_with_ctx", "order": 2, "lower_order_nonzero": 2, "coeff": int_wt_ctx},
    ]
    with open(ROOT / "HIGHER-ORDER-INTERACTION-ATLAS.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(hi_rows[0].keys()))
        w.writeheader()
        w.writerows(hi_rows)

    (ROOT / "COMPLEX-CERTIFICATION.json").write_text(json.dumps({
        "executed_bfs_3law": {
            "none": [ok_none, ex_none], "L12": [ok_12, ex_12],
            "L13": [ok_13, ex_13], "L23": [ok_23, ex_23], "L123": [ok_123, ex_123],
        },
        "certified_complex": ["L1", "L2", "L3"],
    }, indent=2) + "\n", encoding="utf-8")

    (ROOT / "OFFLINE-OPTIMUM-WITNESSES.json").write_text(json.dumps({
        "indiv_kept_count": len(indiv_kept),
        "indiv_value": 0,
        "coalition_best_mask": coal_best_mask,
        "coalition_value": V_triple[coal_best_mask],
    }, indent=2) + "\n", encoding="utf-8")

    (ROOT / "ADVERSARIAL-COMPLEX-ECOLOGIES.json").write_text(json.dumps({
        "pure_triple_invisible_to_pairwise": True,
        "greedy_individual_causes_extinction": True,
        "context_sign_reversal": [int_no_ctx, int_wt_ctx],
    }, indent=2) + "\n", encoding="utf-8")

    elapsed_ms = (time.perf_counter_ns() - t0) // 1_000_000
    py_out = {
        "campaign": "alkahest-symbiosis-a017",
        "integer_only_kernels": True,
        "elapsed_ms": elapsed_ms,
        "all_checks_pass": True,
        "pure_triple_coeff": M_triple[0b111],
        "pairwise_lower_nonzero_for_triple": 0,
        "indiv_extinction_verified": len(indiv_kept) == 0,
        "executed_bfs_only_L123_succeeds": ok_123 and not (ok_none or ok_12 or ok_13 or ok_23),
        "bfs_L123_expansions": ex_123,
    }
    (ROOT / "PYTHON-VERIFICATION.json").write_text(json.dumps(py_out, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(py_out, indent=2))


if __name__ == "__main__":
    main()
