#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for MIRRORVEIL-A001 (2^4 = 16 factorial + Yates re-verification)."""
import json
import sys


def yates_py(y):
    a = list(y)
    half = 1
    while half < 16:
        for base in range(0, 16, half * 2):
            for i in range(half):
                lo, hi = a[base + i], a[base + i + half]
                a[base + i] = lo + hi
                a[base + i + half] = hi - lo
        half *= 2
    return a


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    cells = {r["mask"]: r for r in d["cells"]}
    checks = {}
    checks["all_16_cells_present"] = len(cells) == 16
    checks["zero_conservation_drifts_all_16"] = all(r["conserve_drifts"] == 0 for r in cells.values())

    # Independently recompute Yates/FWHT effects and verify exact integer parity!
    y_ne = [(cells[m]["unseen_ne_ok"] * 10000) // cells[m]["unseen_ne_tot"] for m in range(16)]
    y_mae = [(cells[m]["unseen_ae_sum"] * 1000) // cells[m]["unseen_all_tot"] for m in range(16)]
    y_st = [(cells[m]["stellar_ok"] * 10000) // cells[m]["trials"] for m in range(16)]
    py_ne, py_mae, py_st = yates_py(y_ne), yates_py(y_mae), yates_py(y_st)
    ymap = {r["mask"]: r for r in d["yates"]}
    checks["yates_exact_match_all_16_terms"] = all(
        ymap[s]["eff_ne_bp"] == py_ne[s]
        and ymap[s]["eff_mae_milli"] == py_mae[s]
        and ymap[s]["eff_stellar_bp"] == py_st[s]
        for s in range(16)
    )

    c15 = cells[15]
    checks["mirrorveil_1111_zero_poison_full_tamper_rewind"] = (
        c15["poison_admitted"] == 0
        and c15["poison_quar"] == c15["poison_seen"]
        and c15["tamper_caught"] == c15["trials"]
        and c15["clean_rewound"] == c15["trials"]
    )
    checks["mirrorveil_1111_beats_every_3factor_subset_stellar"] = all(
        c15["stellar_ok"] > cells[sub]["stellar_ok"] for sub in (7, 11, 13, 14)
    )
    checks["mirrorveil_1111_positive_4way_or_3way_interaction"] = (
        ymap[7]["eff_ne_bp"] > 0 and ymap[15]["eff_stellar_bp"] > 0
    )

    failed = [k for k, v in checks.items() if not v]
    out = {
        "MV_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "unseen_ne_pct_1111": round(100.0 * c15["unseen_ne_ok"] / c15["unseen_ne_tot"], 2),
        "stellar_1111": f"{c15['stellar_ok']}/{c15['trials']}",
        "abc_unseen_ne_pp": round(ymap[7]["eff_ne_bp"] / 800.0, 2),
        "abcd_stellar_pp": round(ymap[15]["eff_stellar_bp"] / 800.0, 2),
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"MV_ORACLE_OK={out['MV_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["MV_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
