"""Clean-room Python verifier for chronospindle-a001 (Tag: Tempest).

Independently checks:
  1. All 665 Q16 Hazard-VERNALIS points using exact Python fractions.Fraction.
  2. F2 3-liar dual contradiction witness (w = 0b111: w^T M = 0, w^T b = 1).
  3. Results CSV structure and gate flags.
Emits CHRONOSPINDLE-A001-ORACLE-VERIFY.json (deterministic, pure ASCII).
"""

import csv
import json
import math
import os
import sys
from fractions import Fraction


def verify_vernalis_q16(csv_path: str) -> dict:
    mismatches = 0
    total = 0
    sample_errors = []
    with open(csv_path, encoding="ascii", newline="") as f:
        for row in csv.DictReader(f):
            total += 1
            pn = int(row["p_num"])
            pd = int(row["p_den"])
            qn = int(row["q_num"])
            qd = int(row["q_den"])
            gw = int(row["g_win"])
            cs = int(row["c_sting"])
            got_peff = int(row["p_eff_q16"])
            got_ev = int(row["ev_q16"])
            got_ps = int(row["p_star_q16"])
            got_wake = int(row["should_wake"])

            p = Fraction(pn, pd)
            q = Fraction(qn, qd)
            p_eff = p * (1 - q)
            ev = p_eff * gw - (1 - p_eff) * cs
            exp_peff = math.floor(p_eff * 65536)
            exp_ev = math.floor(ev * 65536)
            denom = (1 - q) * (gw + cs)
            exp_ps = math.floor(Fraction(cs, 1) * 65536 / denom) if denom > 0 else 65537
            exp_wake = 1 if ev > 0 else 0

            if (got_peff, got_ev, got_ps, got_wake) != (exp_peff, exp_ev, exp_ps, exp_wake):
                mismatches += 1
                if len(sample_errors) < 5:
                    sample_errors.append({
                        "row": total,
                        "got": [got_peff, got_ev, got_ps, got_wake],
                        "exp": [exp_peff, exp_ev, exp_ps, exp_wake],
                    })
    return {
        "total": total,
        "mismatches": mismatches,
        "ok": (total == 665 and mismatches == 0),
        "sample_errors": sample_errors,
    }


def verify_f2_3liar() -> dict:
    rows = [0b011, 0b110, 0b101]
    rhs = [1, 1, 1]
    w = 0b111
    a = 0
    b = 0
    for i in range(3):
        if (w >> i) & 1:
            a ^= rows[i]
            b ^= rhs[i]
    # Also confirm no assignment satisfies all 3 rows
    sat_found = False
    for x in range(8):
        if all((bin(rows[i] & x).count("1") & 1) == rhs[i] for i in range(3)):
            sat_found = True
    return {
        "dual_mask": "0b111",
        "w_dot_M": a,
        "w_dot_b": b,
        "exhaustively_unsat": (not sat_found),
        "ok": (a == 0 and b == 1 and not sat_found),
    }


def verify_results_csv(csv_path: str) -> dict:
    rows = []
    failed = []
    with open(csv_path, encoding="ascii", newline="") as f:
        for r in csv.DictReader(f):
            rows.append(r)
            if r["target_ok"] != "true":
                failed.append(f"{r['gate']}:{r['world']}:{r['metric']}={r['passed']}/{r['total']}")
    return {
        "rows": len(rows),
        "failed_rows": failed,
        "all_rows_ok": (len(failed) == 0),
    }


def main() -> int:
    att_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "attempts", "a001")
    v_res = verify_vernalis_q16(os.path.join(att_dir, "CHRONOSPINDLE-A001-VERNALIS-Q16.csv"))
    f2_res = verify_f2_3liar()
    csv_res = verify_results_csv(os.path.join(att_dir, "CHRONOSPINDLE-A001-RESULTS.csv"))

    out = {
        "schema": "chronospindle-a001-oracle-verify-v1",
        "vernalis_q16": v_res,
        "f2_3liar": f2_res,
        "results_csv": csv_res,
        "oracle_all_ok": (v_res["ok"] and f2_res["ok"]),
    }
    out_path = os.path.join(att_dir, "CHRONOSPINDLE-A001-ORACLE-VERIFY.json")
    with open(out_path, "w", encoding="ascii", newline="\n") as f:
        json.dump(out, f, indent=2)
        f.write("\n")

    print(f"ORACLE_VERNALIS={v_res['mismatches']}/{v_res['total']} ok={v_res['ok']}")
    print(f"ORACLE_F2_3LIAR=ok:{f2_res['ok']} wM={f2_res['w_dot_M']} wb={f2_res['w_dot_b']} unsat={f2_res['exhaustively_unsat']}")
    print(f"ORACLE_CSV_ROWS={csv_res['rows']} all_rows_ok={csv_res['all_rows_ok']} failed={csv_res['failed_rows']}")
    return 0 if (v_res["ok"] and f2_res["ok"]) else 1


if __name__ == "__main__":
    raise SystemExit(main())
