#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for MORPHOGEN-EVO-A001."""
import json
import sys


def pct(ok, tot):
    return 0.0 if tot == 0 else 100.0 * ok / tot


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    rmap = {(r["stage"], r["world"], r["arm"]): r for r in d["rows"]}
    checks = {}
    checks["zero_conservation_drifts_all_rows"] = all(r["drifts_sum"] == 0 for r in rmap.values())
    checks["noise_refuses_primitives_and_offspring"] = (
        rmap[("PRIM", "W0_NOISE", "EVO_DENOVO")]["births_sum"] == 0
        and rmap[("PRIM", "W0_NOISE", "EVO_DENOVO")]["rep_final"] == 4
    )
    checks["primitives_no_unnecessary_speciation"] = all(
        rmap[("PRIM", w, "EVO_DENOVO")]["new_sp_sum"] == 0
        for w in ("W1_RANK1", "W2_XOR", "W3_CIRC", "W4_2ADIC")
    )
    checks["gen1_speciation_beats_static4_all_3"] = all(
        rmap[("EP1_G1", w, "EVO_DENOVO")]["gen1_sum"] > 0
        and pct(rmap[("EP1_G1", w, "EVO_DENOVO")]["un_ne_ok"], rmap[("EP1_G1", w, "EVO_DENOVO")]["un_ne_tot"])
        > pct(rmap[("EP1_G1", w, "STATIC_4")]["un_ne_ok"], rmap[("EP1_G1", w, "STATIC_4")]["un_ne_tot"]) + 30.0
        for w in ("W5_R1x2A", "W6_XOxCI", "W7_R1xXO")
    )
    checks["heritability_cuts_search_evals_all_3"] = all(
        rmap[("EP2_TR", w, "EVO_HERIT")]["evals_sum"] < rmap[("EP2_TR", w, "EVO_DENOVO")]["evals_sum"]
        and pct(rmap[("EP2_TR", w, "EVO_HERIT")]["un_ne_ok"], rmap[("EP2_TR", w, "EVO_HERIT")]["un_ne_tot"]) > 70.0
        for w in ("W5_R1x2A", "W6_XOxCI", "W7_R1xXO")
    )
    checks["evolved_genes_non_empty"] = len(d["evolved_genes"]) >= 3

    failed = [k for k, v in checks.items() if not v]
    out = {
        "ME_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "gen1_acc": {
            w: round(pct(rmap[("EP1_G1", w, "EVO_DENOVO")]["un_ne_ok"], rmap[("EP1_G1", w, "EVO_DENOVO")]["un_ne_tot"]), 2)
            for w in ("W5_R1x2A", "W6_XOxCI", "W7_R1xXO")
        },
        "gen2_acc_g0_g1_g2": [
            round(pct(rmap[("GEN2", "W8_GEN2", a)]["un_ne_ok"], rmap[("GEN2", "W8_GEN2", a)]["un_ne_tot"]), 2)
            for a in ("STATIC_4", "EVO_DENOVO", "EVO_HERIT")
        ],
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"ME_ORACLE_OK={out['ME_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["ME_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
