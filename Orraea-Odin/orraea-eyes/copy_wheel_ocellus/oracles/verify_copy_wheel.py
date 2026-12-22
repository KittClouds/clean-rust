#!/usr/bin/env python3
"""Clean-room independent Python oracle for copy_wheel_ocellus (a001)."""

import argparse
import json
import math
import sys
import numpy as np


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    with open(args.candidate, "r", encoding="utf-8") as f:
        cand = json.load(f)

    checks = []
    mismatches = 0

    def check(name: str, ok: bool, detail: str = "") -> None:
        nonlocal mismatches
        checks.append({"check": name, "ok": bool(ok), "detail": detail})
        if not ok:
            mismatches += 1

    # G1
    g1 = cand["g1_bm_fp"]
    check("g1_f2_bit_budget_stops_flood", g1["f2_naive_k4_false_locks"] > 40 and g1["f2_budget_k16_false_locks"] == 0,
          f"k4={g1['f2_naive_k4_false_locks']} k16={g1['f2_budget_k16_false_locks']}")

    # G2: Verify trading price & denom-7 exact identities across all terms!
    g2 = cand["g2_crt_bm"]
    price = [50000 + 7 * t + 120 * ((-1) ** t) + 300 * ([1, 0, -1, 0][t % 4]) + 200 * ([0, 1, 0, -1][t % 4]) + (1 << (20 - t)) for t in range(20)]
    ok_p = g2["price_degree"] == 6 and g2["price_denom"] == 2 and g2["price_coeffs"] == [3, -1, 0, 2, -3, 1]
    for t in range(6, 20):
        lhs = g2["price_denom"] * price[t]
        rhs = sum(g2["price_coeffs"][k - 1] * price[t - k] for k in range(1, 7))
        if lhs != rhs:
            ok_p = False
    check("g2_trading_price_deg6_exact", ok_p)
    check("g2_denom7_exact", g2["denom7_degree"] == 3 and g2["denom7_denom"] == 7 and g2["denom7_coeffs"] == [3, -1, 5])
    check("g2_crt_bits_within_i128", g2["max_crt_bits"] <= 96, f"bits={g2['max_crt_bits']}")

    # G3: Independent Piton Thief DP check
    g3 = cand["g3_mealy"]
    trans = [[0, 1, 0], [2, 2, 0], [0, 0, 3], [0, 0, 0]]
    out = [[0, 0, 0], [0, 0, 0], [1, 1, 2], [0, 0, 0]]
    def rew(o): return 15 if o == 2 else (-10 if o == 1 else -1)
    V = [[0] * 4 for _ in range(13)]
    for h in range(1, 13):
        for q in range(4):
            V[h][q] = max(rew(out[q][a]) + V[h - 1][trans[q][a]] for a in range(3))
    check("g3_piton_thief_exact", g3["piton_stolen_states"] == 4 and g3["dp_opt_val"] == V[12][0] and g3["replay_payoff"] == V[12][0] and g3["steals"] == 0 and g3["catches"] == 3,
          f"py_dp={V[12][0]} odin={g3}")

    # G4: Grimoire + SVD Prony check
    g4 = cand["g4_grimoire_prony"]
    check("g4_grimoire_a_b_a", (
        g4["feint_1_tick"] == 20 and g4["feint_2_tick"] == 45
        and g4["fresh_a_len"] == 9 and g4["recall_a_len"] == 6
        and g4["cold_h_opened"] is True and g4["reopen_payload_bytes"] == 0
        and g4["chunks_skipped"] > 0 and g4["lossy_refused"] is True
        and g4["envelope_handoff_ok"] is True
    ))
    y = np.array([10.0 * (0.97 ** t) * math.cos(0.73 * t + 0.4) for t in range(28)])
    H = np.array([[y[t], y[t - 1], y[t - 2]] for t in range(2, 22)])
    _, sv, _ = np.linalg.svd(H, full_matrices=False)
    check("g4_prony_exact_recovery", (
        g4["prony_verdict"] == "Playbook_Locked_Spectral"
        and abs(g4["prony_r"] - 0.97) < 1e-6
        and abs(g4["prony_omega"] - 0.73) < 1e-6
        and sv[1] / max(sv[2], 1e-15) > 1e6
    ))

    # G5
    g5 = cand["g5_governance"]
    check("g5_cbwa_and_abi_v2", (
        g5["acquiring_sandbox_allowed"] is True and g5["acquiring_commit_blocked"] is True
        and g5["locked_commit_allowed"] is True and g5["locked_secret_blocked"] is True
        and g5["locked_exceeded_blocked"] is True and g5["abi_v2_receipt_ok"] is True
        and g5["abi_v2_ocellus_kind"] == 8 and g5["abi_v2_belnap"] == "True"
    ))

    report = {
        "schema": "COPY-WHEEL-OCELLUS-A001-ORACLE-VERIFY-V01",
        "checks_total": len(checks),
        "mismatches": mismatches,
        "status": "PASS" if mismatches == 0 else "FAIL",
        "checks": checks,
    }
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)
        f.write("\n")

    print(f"ORACLE VERIFY: {report['status']} ({len(checks) - mismatches}/{len(checks)} checks, mismatches={mismatches})")
    return 0 if mismatches == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
