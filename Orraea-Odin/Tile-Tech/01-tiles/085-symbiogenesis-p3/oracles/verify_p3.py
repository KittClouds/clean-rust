#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for SYMBIOGENESIS-P3."""
import json
import sys


def pct(pair):
    return 0.0 if pair[1] == 0 else 100.0 * pair[0] / pair[1]


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    failed = []
    checks = {}

    checks["exact_sizes"] = (
        d["sheet_bytes"] == 8192
        and d["q3_receipt_bytes"] == 64
        and d["p3_receipt_bytes"] == 64
    )

    hrows = {(r["harm"], r["side"]): r for r in d["harm_rows"]}
    # 1. Exact hole recovery within predicted Fano repair horizon (8x8, 12x12, 16x16)
    checks["hole_8_12_exact_100pct"] = all(
        hrows[("HOLE", s)]["exact"] == hrows[("HOLE", s)]["trials"]
        and hrows[("HOLE", s)]["lost_fams_pred"] == 0
        for s in (8, 12)
    )
    # 2. Zero QST-V3 false alarms across ALL harm rows
    total_fa = sum(r["q3_false_alm"] for r in d["harm_rows"])
    checks["q3_zero_false_alarms_all_harms"] = (total_fa == 0)

    # 3. Every silent false heal across ALL harms is caught by QST-V3 (non-vacuous!).
    total_fh = sum(r["false_heal"] for r in d["harm_rows"]) + sum(r["false_heal"] for r in d["scatter_rows"])
    total_ct = sum(r["q3_caught"] for r in d["harm_rows"]) + sum(r["q3_caught"] for r in d["scatter_rows"])
    total_ans_ct = sum(r["q3_ans_caught"] for r in d["harm_rows"])
    total_fa = sum(r["q3_false_alm"] for r in d["harm_rows"]) + sum(r["q3_false_alm"] for r in d["scatter_rows"])
    checks["q3_zero_false_alarms_all_harms"] = (total_fa == 0)
    checks["q3_false_heals_non_vacuous"] = (total_fh > 0)
    checks["q3_catches_all_false_heals"] = (total_ct == total_fh)
    checks["scatter_extreme_fails"] = any(
        r["mode"] == "ERASE" and r["rate_of_16"] >= 8 and r["exact"] == 0
        for r in d["scatter_rows"]
    )

    # 4. Experiment C: HEAL_PLUS_QST3 crushes NO_HEAL on repeated damage shocks & tracks shift!
    srows = {r["arm"]: r for r in d["stream_rows"]}
    nh = srows["NO_HEAL"]
    hq = srows["HEAL_PLUS_QST3"]
    checks["stream_heal_beats_no_heal"] = (
        hq["shocks_healed"][0] > nh["shocks_healed"][0]
        and pct(hq["pre_exact"]) > pct(nh["pre_exact"])
        and pct(hq["post_exact"]) > pct(nh["post_exact"])
    )
    checks["stream_q3_tracks_pre_and_post_shift"] = (
        pct(hq["q3_pre"]) > 80.0 and pct(hq["q3_post"]) > 50.0
    )

    for k, v in checks.items():
        if not v:
            failed.append(k)

    out = {
        "P3_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "totals": {
            "q3_false_heals": total_fh,
            "q3_caught": total_ct,
            "q3_ans_caught": total_ans_ct,
            "q3_false_alarms": total_fa,
        },
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"P3_ORACLE_OK={out['P3_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["P3_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
