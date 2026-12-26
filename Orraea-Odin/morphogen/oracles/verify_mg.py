#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for MORPHOGEN-A001."""
import json
import sys


def pct(ok, tot):
    return 0.0 if tot == 0 else 100.0 * ok / tot


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    rmap = {(r["world"], r["arm"]): r for r in d["rows"]}
    checks = {}
    checks["all_56_rows_present"] = len(rmap) == 56
    checks["zero_conservation_drifts_all_896_runs"] = all(r["drifts_sum"] == 0 for r in rmap.values())

    # M1: Exact self-diagnosis on W1..W4
    checks["w1_grows_rank1"] = rmap[("W1_RANK1", "MORPH_FULL")]["born_r1"] == 16
    checks["w2_grows_xor_with_fwht"] = (
        rmap[("W2_XOR", "MORPH_FULL")]["born_xo"] == 16
        and rmap[("W2_XOR", "MORPH_FULL")]["xor_spec_nz"] > 0
    )
    checks["w3_grows_circ"] = rmap[("W3_CIRC", "MORPH_FULL")]["born_ci"] == 16
    checks["w4_grows_2adic_via_mdl"] = rmap[("W4_2ADIC", "MORPH_FULL")]["born_2a"] == 16

    # M2: Pure noise refusal vs blind overfitting
    checks["w0_refuses_noise"] = rmap[("W0_NOISE", "MORPH_FULL")]["births_sum"] == 0
    checks["w0_blind_hallucinates"] = rmap[("W0_NOISE", "MORPH_BLND")]["births_sum"] > 0

    # M3: W5 TRIPLE COMPOUND beats EVERY monoculture, DIRECT_SP, and MORPH_RND!
    mf5 = rmap[("W5_TRIPLE", "MORPH_FULL")]
    checks["w5_grows_multiple_species"] = sum(
        1 for k in ("born_r1", "born_xo", "born_ci", "born_2a") if mf5[k] > 0
    ) >= 2
    checks["w5_beats_all_monocultures_and_random"] = all(
        mf5["un_ne_ae"] < rmap[("W5_TRIPLE", arm)]["un_ne_ae"]
        for arm in ("DIRECT_SP", "MONO_R1", "MONO_XOR", "MONO_CIRC", "MONO_2AD", "MORPH_RND")
    )

    # M4: W6 METAMORPHOSIS reverses obsolete organs & dominates MONO_R1 across phases 2 & 3!
    mf6 = rmap[("W6_META", "MORPH_FULL")]
    mr6 = rmap[("W6_META", "MONO_R1")]
    checks["w6_reverses_and_dominates_mono_r1"] = (
        mf6["reversals_sum"] >= 16
        and pct(mf6["p2_ok"], mf6["p2_tot"]) > pct(mr6["p2_ok"], mr6["p2_tot"]) + 50.0
        and pct(mf6["p3_ok"], mf6["p3_tot"]) > pct(mr6["p3_ok"], mr6["p3_tot"]) + 50.0
    )

    failed = [k for k, v in checks.items() if not v]
    out = {
        "MG_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "w5_morph_full_un_ne_pct": round(pct(mf5["un_ne_ok"], mf5["un_ne_tot"]), 2),
        "w5_species_counts": [mf5["born_r1"], mf5["born_xo"], mf5["born_ci"], mf5["born_2a"]],
        "w6_morph_full_phases": [
            round(pct(mf6["p1_ok"], mf6["p1_tot"]), 2),
            round(pct(mf6["p2_ok"], mf6["p2_tot"]), 2),
            round(pct(mf6["p3_ok"], mf6["p3_tot"]), 2),
        ],
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"MG_ORACLE_OK={out['MG_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["MG_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
