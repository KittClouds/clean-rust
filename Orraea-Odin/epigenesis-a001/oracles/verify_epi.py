#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for EPIGENESIS-A001."""
import json
import sys


def pct(ok, tot):
    return 0.0 if tot == 0 else 100.0 * ok / tot


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    fmap = {(r["env"], r["arm"]): r for r in d["field_rows"]}
    tmap = {(r["env"], r["arm"]): r for r in d["transform_rows"]}
    checks = {}

    # 1. Zero bitwise mutations to immutable genome across ALL epigenetic arms!
    checks["zero_frozen_genome_edits_all_epi_arms"] = (
        all(r["frozen_edits"] == 0 for r in fmap.values() if r["arm"] in ("A3_EPI_GLOB", "A4_EPI_COND", "A5_EPI_GROW"))
        and all(r["frozen_edits"] == 0 for r in tmap.values())
    )
    # 2. Noise stability: Epi hits >99% and beats Plastic1, HardSwitch, and SynapseMutate on E0_NOISE_STBL!
    e0_g = pct(fmap[("E0_NOISE_STBL", "A3_EPI_GLOB")]["all_ok"], fmap[("E0_NOISE_STBL", "A3_EPI_GLOB")]["all_tot"])
    e0_p = pct(fmap[("E0_NOISE_STBL", "A0_PLASTIC1")]["all_ok"], fmap[("E0_NOISE_STBL", "A0_PLASTIC1")]["all_tot"])
    e0_h = pct(fmap[("E0_NOISE_STBL", "A1_HARD_SW")]["all_ok"], fmap[("E0_NOISE_STBL", "A1_HARD_SW")]["all_tot"])
    e0_m = pct(fmap[("E0_NOISE_STBL", "A2_SYN_MUT")]["all_ok"], fmap[("E0_NOISE_STBL", "A2_SYN_MUT")]["all_tot"])
    checks["e0_noise_stability_beats_baselines"] = e0_g >= 99.0 and e0_g > max(e0_p, e0_h, e0_m) + 4.0

    # 3. Return-to-G0 catastrophic forgetting rescue on E1 and E2!
    e2_g = pct(fmap[("E2_NOIS_CYC", "A3_EPI_GLOB")]["ret_ok"], fmap[("E2_NOIS_CYC", "A3_EPI_GLOB")]["ret_tot"])
    e2_p = pct(fmap[("E2_NOIS_CYC", "A0_PLASTIC1")]["ret_ok"], fmap[("E2_NOIS_CYC", "A0_PLASTIC1")]["ret_tot"])
    e2_m = pct(fmap[("E2_NOIS_CYC", "A2_SYN_MUT")]["ret_ok"], fmap[("E2_NOIS_CYC", "A2_SYN_MUT")]["ret_tot"])
    checks["e2_noisy_cycle_rescues_forgetting"] = e2_g > e2_p + 35.0 and e2_g > e2_m + 5.0

    # 4. Simultaneous spatial chimera E3: Epi_Cond learns promoter & crushes global-only A3!
    e3_c = pct(fmap[("E3_CHIM_XOR", "A4_EPI_COND")]["chi_ok"], fmap[("E3_CHIM_XOR", "A4_EPI_COND")]["chi_tot"])
    e3_g = pct(fmap[("E3_CHIM_XOR", "A3_EPI_GLOB")]["chi_ok"], fmap[("E3_CHIM_XOR", "A3_EPI_GLOB")]["chi_tot"])
    checks["e3_spatial_chimera_promoter_discovered"] = e3_c > e3_g + 25.0 and e3_c > 85.0

    # 5. Contextual shift-and-return E4: Epi_Cond beats global-only A3 on chimera & return!
    e4_chi_c = pct(fmap[("E4_CHIM_ROW", "A4_EPI_COND")]["chi_ok"], fmap[("E4_CHIM_ROW", "A4_EPI_COND")]["chi_tot"])
    e4_chi_g = pct(fmap[("E4_CHIM_ROW", "A3_EPI_GLOB")]["chi_ok"], fmap[("E4_CHIM_ROW", "A3_EPI_GLOB")]["chi_tot"])
    e4_c = pct(fmap[("E4_CHIM_ROW", "A4_EPI_COND")]["ret_ok"], fmap[("E4_CHIM_ROW", "A4_EPI_COND")]["ret_tot"])
    e4_g = pct(fmap[("E4_CHIM_ROW", "A3_EPI_GLOB")]["ret_ok"], fmap[("E4_CHIM_ROW", "A3_EPI_GLOB")]["ret_tot"])
    checks["e4_contextual_return_beats_global"] = e4_chi_c > e4_chi_g + 20.0 and e4_c > e4_g + 5.0

    # 6. Falsification boundary E5_NOVEL_D: frozen-only A4 fails on NOVEL_D; A5 grows immutable G4 & keeps G0!
    e5_a4_nov = pct(fmap[("E5_NOVEL_D", "A4_EPI_COND")]["nov_ok"], fmap[("E5_NOVEL_D", "A4_EPI_COND")]["nov_tot"])
    e5_a5_nov = pct(fmap[("E5_NOVEL_D", "A5_EPI_GROW")]["nov_ok"], fmap[("E5_NOVEL_D", "A5_EPI_GROW")]["nov_tot"])
    e5_a5_nov_ret = pct(fmap[("E5_NOVEL_D", "A5_EPI_GROW")]["nov_ret_ok"], fmap[("E5_NOVEL_D", "A5_EPI_GROW")]["nov_ret_tot"])
    e5_a5_ret = pct(fmap[("E5_NOVEL_D", "A5_EPI_GROW")]["ret_ok"], fmap[("E5_NOVEL_D", "A5_EPI_GROW")]["ret_tot"])
    zero_spurious_births = all(
        fmap[(e, "A5_EPI_GROW")]["births"] == 0
        for e in ("E0_NOISE_STBL", "E1_TEMP_CYC", "E2_NOIS_CYC", "E3_CHIM_XOR", "E4_CHIM_ROW")
    )
    checks["e5_falsification_and_immutable_growth"] = (
        e5_a4_nov < 25.0 and e5_a5_nov > e5_a4_nov + 25.0 and e5_a5_nov_ret > 80.0 and e5_a5_ret > 85.0
        and fmap[("E5_NOVEL_D", "A5_EPI_GROW")]["births"] > 0 and zero_spurious_births
    )

    # 7. Transform Track 2 (LIVE palindromia): Epi_Cond crushes global-only A3 on T2 & T3!
    t2_c = pct(tmap[("T2_CTX_BRCH", "A4_EPI_COND")]["ret_ok"], tmap[("T2_CTX_BRCH", "A4_EPI_COND")]["ret_tot"])
    t2_g = pct(tmap[("T2_CTX_BRCH", "A3_EPI_GLOB")]["ret_ok"], tmap[("T2_CTX_BRCH", "A3_EPI_GLOB")]["ret_tot"])
    t3_c = pct(tmap[("T3_CMP_SHFT", "A4_EPI_COND")]["ret_ok"], tmap[("T3_CMP_SHFT", "A4_EPI_COND")]["ret_tot"])
    t3_g = pct(tmap[("T3_CMP_SHFT", "A3_EPI_GLOB")]["ret_ok"], tmap[("T3_CMP_SHFT", "A3_EPI_GLOB")]["ret_tot"])
    checks["transform_epigenesis_crushes_global_on_branching"] = t2_c > t2_g + 35.0 and t2_c > 90.0 and t3_c > t3_g + 20.0

    failed = [k for k, v in checks.items() if not v]
    out = {
        "EPI_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "headline": {
            "E0_all": {"PLASTIC1": round(e0_p, 2), "HARD_SW": round(e0_h, 2), "SYN_MUT": round(e0_m, 2), "EPI_GLOB": round(e0_g, 2)},
            "E2_ret": {"PLASTIC1": round(e2_p, 2), "SYN_MUT": round(e2_m, 2), "EPI_GLOB": round(e2_g, 2)},
            "E3_chi": {"EPI_GLOB": round(e3_g, 2), "EPI_COND": round(e3_c, 2)},
            "E4_ret": {"EPI_GLOB": round(e4_g, 2), "EPI_COND": round(e4_c, 2)},
            "E5_nov": {"A4_FROZEN": round(e5_a4_nov, 2), "A5_GROW": round(e5_a5_nov, 2), "A5_NOV_RET": round(e5_a5_nov_ret, 2), "A5_RET": round(e5_a5_ret, 2), "ZERO_SPURIOUS_BIRTHS": zero_spurious_births},
            "T2_ret": {"EPI_GLOB": round(t2_g, 2), "EPI_COND": round(t2_c, 2)},
            "T3_ret": {"EPI_GLOB": round(t3_g, 2), "EPI_COND": round(t3_c, 2)},
        },
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"EPI_ORACLE_OK={out['EPI_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["EPI_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
