#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for MORPHOGEN-EVO-A002."""
import json
import sys


def pct(ok, tot):
    return 0.0 if tot == 0 else 100.0 * ok / tot


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    a001_path = sys.argv[3] if len(sys.argv) > 3 else r"C:\orraea-odin-target\morphogen-evo\run1\me_raw.json"
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    rmap = {(r["stage"], r["world"], r["arm"]): r for r in d["rows"]}
    checks = {}
    checks["zero_conservation_drifts_all_rows"] = all(r["drifts_sum"] == 0 for r in rmap.values())
    checks["zero_unexpected_rep_rollbacks_or_full_refusals"] = all(
        r["rep_rollbacks"] == 0 and r["rep_full_refusals"] == 0 for r in rmap.values()
    )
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
    checks["heritability_cuts_cand_and_prim_ops_all_3"] = all(
        rmap[("EP2_TR", w, "EVO_HERIT")]["cand_evals_sum"] < rmap[("EP2_TR", w, "EVO_DENOVO")]["cand_evals_sum"]
        and rmap[("EP2_TR", w, "EVO_HERIT")]["prim_cell_ops_sum"] < rmap[("EP2_TR", w, "EVO_DENOVO")]["prim_cell_ops_sum"]
        and rmap[("EP2_TR", w, "EVO_HERIT")]["fit_prim_calls_sum"] < rmap[("EP2_TR", w, "EVO_DENOVO")]["fit_prim_calls_sum"]
        and pct(rmap[("EP2_TR", w, "EVO_HERIT")]["un_ne_ok"], rmap[("EP2_TR", w, "EVO_HERIT")]["un_ne_tot"]) > 70.0
        for w in ("W5_R1x2A", "W6_XOxCI", "W7_R1xXO")
    )
    checks["prim_cell_ops_strictly_exceed_cand_evals_all_rows"] = all(
        r["prim_cell_ops_sum"] > r["cand_evals_sum"] and r["fit_prim_calls_sum"] >= r["cand_evals_sum"]
        for r in rmap.values()
    )
    checks["gen2_sample_recorded_when_gen2_nonzero"] = (
        rmap[("GEN2", "W8_GEN2", "EVO_HERIT")]["gen2_sum"] == 0
        or any(g["gen"] >= 2 for g in d["evolved_genes"])
    )

    # Cross-check exact behavioral parity against frozen morphogen-evo-a001!
    parity_ok = True
    try:
        with open(a001_path, "r", encoding="utf-8") as f:
            d1 = json.load(f)
        rmap1 = {(r["stage"], r["world"], r["arm"]): r for r in d1["rows"]}
        for k, r1 in rmap1.items():
            r2 = rmap[k]
            if (
                r1["un_ne_ok"] != r2["un_ne_ok"]
                or r1["un_ne_tot"] != r2["un_ne_tot"]
                or r1["un_ne_ae"] != r2["un_ne_ae"]
                or r1["evals_sum"] != r2["cand_evals_sum"]
                or r1["gen1_sum"] != r2["gen1_sum"]
                or r1["gen2_sum"] != r2["gen2_sum"]
                or r1["new_sp_sum"] != r2["new_sp_sum"]
            ):
                parity_ok = False
    except FileNotFoundError:
        parity_ok = False
    checks["exact_parity_with_frozen_a001"] = parity_ok

    ratios = {}
    for w in ("W5_R1x2A", "W6_XOxCI", "W7_R1xXO"):
        dn = rmap[("EP2_TR", w, "EVO_DENOVO")]
        ht = rmap[("EP2_TR", w, "EVO_HERIT")]
        ratios[w] = {
            "cand_evals_ratio": round(dn["cand_evals_sum"] / ht["cand_evals_sum"], 3),
            "fit_prim_calls_ratio": round(dn["fit_prim_calls_sum"] / ht["fit_prim_calls_sum"], 3),
            "mod_em_calls_ratio": round(dn["mod_em_calls_sum"] / ht["mod_em_calls_sum"], 3),
            "mdl_score_calls_ratio": round(dn["mdl_score_calls_sum"] / ht["mdl_score_calls_sum"], 3),
            "prim_cell_ops_ratio": round(dn["prim_cell_ops_sum"] / ht["prim_cell_ops_sum"], 3),
        }
    dn8 = rmap[("GEN2", "W8_GEN2", "EVO_DENOVO")]
    ht8 = rmap[("GEN2", "W8_GEN2", "EVO_HERIT")]
    ratios["W8_GEN2"] = {
        "cand_evals_ratio": round(dn8["cand_evals_sum"] / ht8["cand_evals_sum"], 3),
        "fit_prim_calls_ratio": round(dn8["fit_prim_calls_sum"] / ht8["fit_prim_calls_sum"], 3),
        "mod_em_calls_ratio": round(dn8["mod_em_calls_sum"] / ht8["mod_em_calls_sum"], 3),
        "mdl_score_calls_ratio": round(dn8["mdl_score_calls_sum"] / ht8["mdl_score_calls_sum"], 3),
        "prim_cell_ops_ratio": round(dn8["prim_cell_ops_sum"] / ht8["prim_cell_ops_sum"], 3),
    }

    failed = [k for k, v in checks.items() if not v]
    out = {
        "ME2_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "speedup_ratios_denovo_over_herit": ratios,
        "gen2_genes_captured": [g for g in d["evolved_genes"] if g["gen"] >= 2],
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"ME2_ORACLE_OK={out['ME2_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["ME2_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
