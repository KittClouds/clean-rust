"""
PANTHEON-ALKAHEST-a009 · ENERGEIA
Integer-only Python crucible verifying:
  1. Exact version custody and zero stale-plan evaluations (E01/E02).
  2. Stationary break-even & classical ski-rental 2-competitive bound (exhaustive small horizons).
  3. Adversarial counterexamples violating stationary assumptions (ADVERSARIAL-SCHEDULES.json).
  4. Authoritative GF(2) coefficient & independent point evaluation parity across accepted plans.
"""
from __future__ import annotations

import csv
import json
import time
from pathlib import Path
from typing import Dict, List, Tuple

ROOT = Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon\reactions\alkahest-energeia-a009")
ROOT.mkdir(parents=True, exist_ok=True)


class Rng64:
    __slots__ = ("state",)

    def __init__(self, seed: int) -> None:
        self.state = seed & 0xFFFFFFFFFFFFFFFF
        if self.state == 0:
            self.state = 0x9E3779B97F4A7C15

    def next_u64(self) -> int:
        x = self.state
        x ^= (x >> 12) & 0xFFFFFFFFFFFFFFFF
        x ^= (x << 25) & 0xFFFFFFFFFFFFFFFF
        x ^= (x >> 27) & 0xFFFFFFFFFFFFFFFF
        self.state = x
        return (x * 0x2545F4914F6CDD1D) & 0xFFFFFFFFFFFFFFFF


def ceil_div(a: int, b: int) -> int:
    return (a + b - 1) // b


def eval_blade(a: int, b: int, c: int, x: int) -> int:
    return ((a & x).bit_count() & (b & x).bit_count() & (c & x).bit_count()) & 1


def main() -> None:
    t0 = time.perf_counter_ns()
    rng = Rng64(0xA009_E4E2_6E1A_2026)

    # ------------------------------------------------------------------
    # 1. Exact version custody & stale-plan rejection (E01/E02)
    # ------------------------------------------------------------------
    n = 8
    auth_blades: Dict[Tuple[int, int, int], int] = {}
    auth_version = 0
    plan_version = -1
    plan_blades: List[Tuple[int, int, int]] = []
    stale_rejections = 0
    stale_eval_escapes = 0
    activations = 0
    invalidations = 0
    eval_checks = 0
    eval_mismatches = 0
    mutations = 0
    unactivated_opp_cost = 0
    ACT_THRESHOLD = 8

    for step in range(4000):
        ev = rng.next_u64() & 7
        if ev < 3:
            # Mutation: XOR blade in O(1) dict index (E05)
            a = (rng.next_u64() & ((1 << n) - 1)) or 1
            b = (rng.next_u64() & ((1 << n) - 1)) or 1
            c = (rng.next_u64() & ((1 << n) - 1)) or 1
            key = tuple(sorted((a, b, c)))
            if key in auth_blades:
                del auth_blades[key]
            else:
                auth_blades[key] = 1
            auth_version += 1
            mutations += 1
            # Lazy invalidation (E02): do NOT rebuild plan on mutation
            if plan_version != -1:
                invalidations += 1
                unactivated_opp_cost = 0
        else:
            # Evaluation
            x = rng.next_u64() & ((1 << n) - 1)
            # Check version stamp strictly before using cached plan
            if plan_version != auth_version:
                if plan_version != -1:
                    stale_rejections += 1
                unactivated_opp_cost += 1
                # Authoritative direct eval
                got = 0
                for (ba, bb, bc) in auth_blades.keys():
                    got ^= eval_blade(ba, bb, bc, x)
                # E03 Ski-rental activation decision
                if unactivated_opp_cost >= ACT_THRESHOLD:
                    plan_blades = list(auth_blades.keys())
                    plan_version = auth_version
                    activations += 1
                    unactivated_opp_cost = 0
            else:
                # Active plan matches authoritative version
                got = 0
                for (ba, bb, bc) in plan_blades:
                    got ^= eval_blade(ba, bb, bc, x)
                # Independent oracle check
                oracle = 0
                for (ba, bb, bc) in auth_blades.keys():
                    oracle ^= eval_blade(ba, bb, bc, x)
                if got != oracle:
                    stale_eval_escapes += 1
                    eval_mismatches += 1
            eval_checks += 1

    # ------------------------------------------------------------------
    # 2. Exhaustive Stationary Ski-Rental Competitive Bound (integer-only)
    #    For activation cost A, direct eval cost d, catalytic eval cost c (s = d - c > 0):
    #    Offline OPT(E) = min(d*E, A + c*E).
    #    Ski-rental activates once unactivated savings s*k >= A (k = ceil(A/s)).
    #    Verify exact ratio online / OPT <= 2 across all horizons E in 0..4*k!
    # ------------------------------------------------------------------
    comp_rows: List[dict] = []
    max_num, max_den = 0, 1
    bound_violations = 0
    for A in (10, 40, 100, 250):
        for (d, c) in ((4, 1), (8, 2), (10, 1), (20, 4)):
            s = d - c
            k_star = A // s  # rent k_star steps, activate BEFORE step k_star + 1
            local_max_n, local_max_d = 0, 1
            for E in range(0, 4 * (k_star + 1) + 1):
                opt = min(d * E, A + c * E)
                if E <= k_star:
                    onl = d * E
                else:
                    onl = d * k_star + A + c * (E - k_star)
                if opt > 0:
                    if onl > 2 * opt:
                        bound_violations += 1
                    if onl * local_max_d > local_max_n * opt:
                        local_max_n, local_max_d = onl, opt
                    if onl * max_den > max_num * opt:
                        max_num, max_den = onl, opt
            comp_rows.append({
                "A": A, "d_direct": d, "c_cat": c, "savings_s": s,
                "breakeven_E": k_star,
                "max_ratio_num": local_max_n, "max_ratio_den": local_max_d,
                "ratio_scaled_1000": (local_max_n * 1000) // local_max_d,
                "le_2_competitive": local_max_n <= 2 * local_max_d,
            })

    # ------------------------------------------------------------------
    # 3. Adversarial Counterexamples Violating Stationary Assumptions
    # ------------------------------------------------------------------
    adv_cases = []
    # Case 1: Immediate invalidation after activation (repeated at E = k_star)
    A, d, c = 100, 5, 1
    s = d - c
    k_star = ceil_div(A, s)  # 25
    cycles = 100
    opt_inv = cycles * (d * k_star)          # never activate
    onl_inv = cycles * (d * k_star + A)      # activates right before invalidation!
    adv_cases.append({
        "name": "immediate_invalidation_after_activation",
        "assumption_violated": "stationarity_no_invalidation",
        "cycles": cycles, "opt_cost": opt_inv, "online_cost": onl_inv,
        "ratio_scaled_1000": (onl_inv * 1000) // opt_inv,
        "exceeds_2_competitive": onl_inv > 2 * opt_inv,
        "note": "Wasted activation every cycle; ratio degrades toward 1 + A/(d*k_star) and can grow unboundedly as c->0, A>>d*k.",
    })

    # Case 2: Variable activation cost spike right after threshold
    A_est, A_actual = 40, 400
    k_est = ceil_div(A_est, s)  # 10
    opt_var = d * (k_est + 1)
    onl_var = d * k_est + A_actual + c
    adv_cases.append({
        "name": "variable_activation_cost_spike",
        "assumption_violated": "constant_activation_cost",
        "opt_cost": opt_var, "online_cost": onl_var,
        "ratio_scaled_1000": (onl_var * 1000) // opt_var,
        "exceeds_2_competitive": onl_var > 2 * opt_var,
        "note": "10x unexpected activation cost breaks 2-competitive guarantee immediately.",
    })

    # Case 3: Savings collapse (s: 4 -> 0) after activation
    opt_col = d * (k_star + 50)
    onl_col = d * k_star + A + d * 50  # zero savings after activation!
    adv_cases.append({
        "name": "savings_collapse_post_activation",
        "assumption_violated": "constant_per_eval_savings",
        "opt_cost": opt_col, "online_cost": onl_col,
        "ratio_scaled_1000": (onl_col * 1000) // opt_col,
        "exceeds_2_competitive": onl_col > 2 * opt_col,
        "note": "Activation overhead never repaid once savings collapse to 0.",
    })

    # Case 4: Near-threshold oscillation with E = k_star + 1
    opt_osc = cycles * (d * (k_star + 1))
    onl_osc = cycles * (d * k_star + A + c)
    adv_cases.append({
        "name": "near_threshold_oscillation",
        "assumption_violated": "stationary_horizon_without_reset",
        "cycles": cycles, "opt_cost": opt_osc, "online_cost": onl_osc,
        "ratio_scaled_1000": (onl_osc * 1000) // opt_osc,
        "exceeds_2_competitive": onl_osc > 2 * opt_osc,
        "note": "Hysteresis/maintenance inhibition (E04) required to break oscillation.",
    })

    # Write deliverables
    with open(ROOT / "ONLINE-COMPETITIVE-ATLAS.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(comp_rows[0].keys()))
        w.writeheader()
        w.writerows(comp_rows)

    with open(ROOT / "ADVERSARIAL-SCHEDULES.json", "w", encoding="utf-8") as f:
        json.dump({"campaign": "alkahest-energeia-a009", "cases": adv_cases}, f, indent=2)

    elapsed_ms = (time.perf_counter_ns() - t0) // 1_000_000
    all_ok = (stale_eval_escapes == 0 and eval_mismatches == 0 and bound_violations == 0)

    out = {
        "campaign": "alkahest-energeia-a009",
        "integer_only_kernels": True,
        "elapsed_ms": elapsed_ms,
        "all_checks_pass": all_ok,
        "mutations": mutations,
        "eval_checks": eval_checks,
        "activations": activations,
        "invalidations": invalidations,
        "stale_rejections": stale_rejections,
        "stale_eval_escapes": stale_eval_escapes,
        "eval_mismatches": eval_mismatches,
        "stationary_bound_violations": bound_violations,
        "stationary_max_ratio_scaled_1000": (max_num * 1000) // max_den,
        "adversarial_counterexamples_found": sum(1 for c in adv_cases if c["exceeds_2_competitive"]),
    }
    with open(ROOT / "PYTHON-VERIFICATION.json", "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    if not all_ok:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
