#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for SYMBIOGENESIS-P3B."""
import json
import sys


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    checks = {}
    checks["exact_sizes"] = (
        d["pal_cell_bytes"] == 128
        and d["pal_planes_bytes"] == 32
        and d["sheet_bytes"] == 8192
        and d["q3_tracker_bytes"] == 176
        and d["p3b_receipt_bytes"] == 64
    )
    checks["all_rules_exact_rewind_and_journal"] = all(
        r["exact_rewind"] == r["trials"] and r["journal_ok"] == r["trials"]
        for r in d["avalanche_rows"]
    )
    checks["flip1_all_caught_except_maybe_rot90"] = all(
        r["flip1_caught"] == r["trials"]
        for r in d["avalanche_rows"]
        if r["rule"] in ("HPP", "BBM", "CRITTERS", "FEISTEL2X2")
    )
    hmap = {(r["rule"], r["mode"], r["param"]): r for r in d["hybrid_rows"]}
    checks["zero_false_alarms_all_hybrid"] = all(
        r["pal_false_alm"] == 0 and r["q3_false_alm"] == 0
        for r in d["hybrid_rows"]
    )
    checks["hole12_100pct_hybrid"] = all(
        hmap[(rule, "HOLE_SQ", 12)]["hybrid_ok"] == hmap[(rule, "HOLE_SQ", 12)]["trials"]
        for rule in ("HPP", "CRITTERS", "FEISTEL2X2")
    )
    checks["foreign32_caught_by_q3"] = all(
        hmap[(rule, "FOREIGN", 32)]["fano_whole"] == hmap[(rule, "FOREIGN", 32)]["trials"]
        and hmap[(rule, "FOREIGN", 32)]["fano_planes_ok"] == 0
        and hmap[(rule, "FOREIGN", 32)]["q3_caught_ne"] == hmap[(rule, "FOREIGN", 32)]["trials"]
        for rule in ("HPP", "CRITTERS", "FEISTEL2X2")
    )
    # Check whether hybrid strictly beats Fano-only on scattered 12.5% erasure (record honestly!)
    hy_wins = sum(
        1 for rule in ("HPP", "CRITTERS", "FEISTEL2X2")
        if hmap[(rule, "ERASE_SCAT", 2)]["hybrid_ok"] > hmap[(rule, "ERASE_SCAT", 2)]["fano_planes_ok"]
    )
    checks["hybrid_helps_or_matches_fano_scatter125"] = all(
        hmap[(rule, "ERASE_SCAT", 2)]["hybrid_ok"] >= hmap[(rule, "ERASE_SCAT", 2)]["fano_planes_ok"]
        for rule in ("HPP", "CRITTERS", "FEISTEL2X2")
    )
    smap = {(r["rule"], r["arm"]): r for r in d["stream_rows"]}
    checks["stream_hybrid_beats_no_heal"] = all(
        smap[(rule, "FANO_PAL_HYB_Q3")]["origin_ok_ticks"] > smap[(rule, "NO_HEAL")]["origin_ok_ticks"]
        for rule in ("HPP", "FEISTEL2X2")
    )

    failed = [k for k, v in checks.items() if not v]
    out = {
        "P3B_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "hybrid_strictly_beat_fano_scatter125_rules": hy_wins,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"P3B_ORACLE_OK={out['P3B_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["P3B_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
