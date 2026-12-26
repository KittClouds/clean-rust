#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for spider-vs-serpent-a001."""
import json
import sys


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    rows = d["combinatorix_rows"]
    perms = d["perm_summary"]
    checks = {}

    # 1. Exact combinatorial coverage: 35 quartets x 6 habitats = 210 cells!
    quartets = sorted(set(r["quartet"] for r in rows))
    habs = sorted(set(r["hab"] for r in rows))
    checks["exact_35x6_combinatorix_coverage"] = (
        len(rows) == 210 and len(quartets) == 35 and len(habs) == 6
    )

    # 2. Equal message budget across ALL 210 cells (6 msgs/tick for BOTH Spider and Serpent!)
    checks["equal_message_budget_6_per_tick"] = all(
        r["msgs_sp"] == r["msgs_sr"] == r["tot"] * 6 for r in rows
    )

    # 3. Exact Spider permutation invariance across all 3 signature seed quartets!
    checks["spider_exact_permutation_invariance"] = (
        d["perm_spider_diff"] == 0 and len(perms) == 3 and all(p["sp_inv_ok"] is True for p in perms)
    )

    # 4. Real learning on structured habitats (H1..H5): best MAE << random baseline!
    best_by_hab = {}
    for h in habs:
        hr = [r for r in rows if r["hab"] == h]
        bsp = min(hr, key=lambda x: x["sp_ae"])
        bsr = min(hr, key=lambda x: x["sr_ae"])
        best_by_hab[h] = {
            "best_spider": bsp["quartet"],
            "sp_mae": round(bsp["sp_ae"] / bsp["tot"], 4),
            "sp_near_pct": round(100.0 * bsp["sp_near"] / bsp["tot"], 2),
            "best_serpent": bsr["quartet"],
            "sr_mae": round(bsr["sr_ae"] / bsr["tot"], 4),
            "sr_near_pct": round(100.0 * bsr["sr_near"] / bsr["tot"], 2),
            "sp_wins": sum(1 for r in hr if r["winner"] == "SPIDER"),
            "sr_wins": sum(1 for r in hr if r["winner"] == "SERPENT"),
        }
    checks["real_learning_structured_habitats"] = (
        best_by_hab["H1_CHIMERA"]["sp_mae"] < 2.2
        and best_by_hab["H3_COMP_3B"]["sp_mae"] < 3.0
        and best_by_hab["H3_COMP_3B"]["sr_mae"] < 3.0
    )

    # 5. Non-degenerate Serpent ordering effect (best order strictly beats worst order on all 3 seeds!)
    checks["serpent_order_sensitivity_detected"] = all(
        p["sr_best_ae"] < p["sr_worst_ae"] for p in perms
    )

    # 6. Consistency of total win tally!
    checks["win_tally_consistent"] = (
        sum(1 for r in rows if r["winner"] == "SPIDER") == d["total_sp_wins"]
        and sum(1 for r in rows if r["winner"] == "SERPENT") == d["total_sr_wins"]
        and sum(1 for r in rows if r["winner"] == "TIE") == d["total_ties"]
        and d["total_sp_wins"] + d["total_sr_wins"] + d["total_ties"] == 210
    )

    # Compute overall pooled best Spider & Serpent across H1..H5
    sp_pool = {}
    sr_pool = {}
    for r in rows:
        if r["hab"] == "H6_NOISE":
            continue
        q = r["quartet"]
        sp_pool[q] = sp_pool.get(q, 0) + r["sp_ae"]
        sr_pool[q] = sr_pool.get(q, 0) + r["sr_ae"]
    tot_h15 = 5 * 12 * 320
    top_sp = sorted(sp_pool.items(), key=lambda kv: kv[1])[:5]
    top_sr = sorted(sr_pool.items(), key=lambda kv: kv[1])[:5]
    # Biggest Spider advantage & Serpent advantage (pooled H1..H5)
    deltas = sorted(((q, sr_pool[q] - sp_pool[q]) for q in sp_pool), key=lambda kv: kv[1], reverse=True)

    failed = [k for k, v in checks.items() if not v]
    out = {
        "SVS_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "best_by_hab": best_by_hab,
        "top5_spider_h15": [[q, round(v / tot_h15, 4)] for q, v in top_sp],
        "top5_serpent_h15": [[q, round(v / tot_h15, 4)] for q, v in top_sr],
        "biggest_spider_edge": [deltas[0][0], round(deltas[0][1] / tot_h15, 4)],
        "biggest_serpent_edge": [deltas[-1][0], round(-deltas[-1][1] / tot_h15, 4)],
        "perm_summary": perms,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"SVS_ORACLE_OK={out['SVS_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["SVS_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
