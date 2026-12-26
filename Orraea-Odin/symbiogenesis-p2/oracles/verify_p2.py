#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for SYMBIOGENESIS-P2."""
import json
import sys


def pct(ok, tot):
    return 0.0 if tot == 0 else 100.0 * ok / tot


def mae(pair):
    return 0.0 if pair[1] == 0 else pair[0] / pair[1]


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    failed = []
    checks = {}

    cfgs = d["configs"]
    fano = next(c for c in cfgs if c["kind"] == "FANO_HYPER")
    fano_d = next(c for c in cfgs if c["kind"] == "FANO_DRAWING")
    r_hyp = [c for c in cfgs if c["kind"] == "RANDOM_HYP3"]
    muts = [c for c in cfgs if c["kind"] == "FANO_MUTANT"]

    # 1. Exact Fano PG(2,2) axioms & 21/21 pairwise coverage
    checks["fano_pg22_exact_21_21"] = (fano["is_fano_pg22"] is True and fano["pairs_covered"] == 21 and fano["static_solved"] == 21)
    checks["fano_drawing_15_edges"] = (fano_d["edges"] == 15 and fano_d["diam"] == 2)

    # 2. Fano beats mean of 12 random 7x3 hypergraphs & Fano mutants
    avg_rh_stat = sum(c["static_solved"] for c in r_hyp) / len(r_hyp)
    avg_rh_plas = sum(c["plastic_solved"] for c in r_hyp) / len(r_hyp)
    avg_mut_stat = sum(c["static_solved"] for c in muts) / len(muts)
    checks["fano_beats_random_hyp3"] = fano["static_solved"] > avg_rh_stat
    checks["fano_beats_mutants"] = fano["static_solved"] > avg_mut_stat
    checks["plastic_rewiring_beats_static_random"] = avg_rh_plas > avg_rh_stat

    # 3. Coupled live CAP x SYNAPTOGENESIS checks
    arms = {a["arm"]: a for a in d["coupled_arms"]}
    plain = arms["PLAIN_UNREG"]
    syn = arms["SYNAPTO_ONLY"]
    cpl = arms["COUPLED_CAP_SYNAPTO"]

    checks["coupled_zero_conservation_drift"] = (cpl["cap_drifts"] == 0 and cpl["cap_checks"] > 0)
    checks["coupled_active_reversals_and_wakes"] = (cpl["cap_revs"] > 0 and cpl["cap_wakes"] > 0)
    checks["coupled_low_unseen_mae_all_phases"] = (
        mae(cpl["cap_p1"]) < 0.5 and mae(cpl["cap_p2"]) < 1.0 and mae(cpl["cap_p3"]) < 1.0
    )
    checks["coupled_preserves_sg_noise_and_return"] = (
        pct(*cpl["b1"]) > pct(*plain["b1"])
        and pct(*cpl["r1"]) >= pct(*syn["r1"]) - 1.0
        and pct(*cpl["b1"]) >= pct(*syn["b1"]) - 1.0
    )
    checks["honest_combined_struct_bytes"] = (
        cpl["total_struct_b"] == cpl["sg_struct_b"] + cpl["cap_struct_b"]
        and cpl["total_struct_b"] > syn["total_struct_b"]
    )

    for k, v in checks.items():
        if not v:
            failed.append(k)

    out = {
        "P2_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "summary": {
            "avg_random_hyp3_static": round(avg_rh_stat, 2),
            "avg_random_hyp3_plastic": round(avg_rh_plas, 2),
            "avg_mutant_static": round(avg_mut_stat, 2),
            "fano_static": fano["static_solved"],
        },
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"P2_ORACLE_OK={out['P2_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["P2_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
