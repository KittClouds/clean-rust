#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle, Pareto frontier builder, 2^3 Yates ANOVA, and D1-D8 analyzer for CHRONOGENESIS-a001."""
import hashlib
import json
import os
import sys
from collections import defaultdict

SCHEDS = [
    "S0_CONTINUOUS", "S1_FIXED_PERIODIC", "S2_PRIORITY_STATIC", "S3_RANDOM_MATCHED",
    "S4_PHYS_FIXED", "S5_VITALIS", "S6_HEPAR", "S7_HOMEOSTASIS",
    "S8_VITALIS_HEPAR", "S9_VITALIS_HOMEO", "S10_HEPAR_HOMEO", "S11_FULL_PHYSIOLOGY",
]
MATERIALS = [
    "T0_ORDINARY_REG", "T1_REDUNDANT_TMR", "T2_HOLOTSUGI_4B",
    "T3_HOLOTSUGI_8B", "T4_REVERSIBLE_4B", "T5_DIST_PROTECTED",
]
HABITATS = [
    "H0_STILLWATER", "H1_RAINFALL", "H2_HEARTBEAT", "H3_POLYPHONY", "H4_ECLIPSE",
    "H5_ARRHYTHMIA", "H6_COALITION", "H7_FAMINE", "H8_FEVER", "H9_CHILDHOOD",
]


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while True:
            b = f.read(65536)
            if not b:
                break
            h.update(b)
    return os.path.getsize(p), h.hexdigest()


def avg(xs):
    return round(sum(xs) / len(xs), 3) if xs else 0.0


def pareto_frontier(points):
    """Pareto non-dominated set maximizing acc_pct, minimizing lat, minimizing ene_ep."""
    front = []
    for p in points:
        dom = False
        for q in points:
            if q is p:
                continue
            if (q["acc_pct"] >= p["acc_pct"] and q["lat"] <= p["lat"] and q["ene_ep"] <= p["ene_ep"]
                and (q["acc_pct"] > p["acc_pct"] or q["lat"] < p["lat"] or q["ene_ep"] < p["ene_ep"])):
                dom = True
                break
        if not dom:
            front.append(p)
    return sorted(front, key=lambda x: (-x["acc_pct"], x["ene_ep"]))


def main():
    out_dir = sys.argv[1]
    master = json.load(open(os.path.join(out_dir, "cg_master.json"), encoding="utf-8"))
    ckpts = ["ckpt_s1_chain_ring.json", "ckpt_s2_hub_serpent.json", "ckpt_s3_mesh_bus.json", "ckpt_s4_fano_pg22.json"]
    all_cells = []
    ckpt_info = {}
    for name in ckpts:
        p = os.path.join(out_dir, name)
        sz, dig = sha256_file(p)
        d = json.load(open(p, encoding="utf-8"))
        ckpt_info[name] = {"bytes": sz, "sha256": dig, "cells": len(d["cells"]), "episodes": d["episodes_total"], "root": d["stage_root"]}
        for c in d["cells"]:
            c["stage"] = d["stage"]
            all_cells.append(c)

    ext_path = os.path.join(out_dir, "d1_d8_and_lifetimes.json")
    ext_sz, ext_dig = sha256_file(ext_path)
    ext = json.load(open(ext_path, encoding="utf-8"))
    ext_cells = ext["cells"]

    # 1. Scheduler summary & Accuracy / Latency / Energy Pareto Frontier!
    sched_summary = []
    for sc in SCHEDS:
        sub = [c for c in all_cells if c["sched"] == sc]
        sched_summary.append({
            "sched": sc,
            "acc_pct": avg([c["acc_ppm"] / 10000.0 for c in sub]),
            "miss_pct": avg([c["miss_ppm"] / 10000.0 for c in sub]),
            "lat": avg([c["lat_x100"] / 100.0 for c in sub]),
            "ene_ep": avg([c["ene_ep"] for c in sub]),
            "comm_ep": avg([c["comm_ep"] for c in sub]),
            "duty_pct": avg([c["duty_ppm"] / 10000.0 for c in sub]),
            "starve_pct": avg([c["stv_ppm"] / 10000.0 for c in sub]),
            "acc_per_1k_ene": round(avg([c["acc_ppm"] / 10000.0 for c in sub]) * 1000.0 / max(1.0, avg([c["ene_ep"] for c in sub])), 3),
        })
    sched_pareto = pareto_frontier(sched_summary)

    # 2. Scheduler x Habitat matrix
    sched_hab = {}
    for sc in SCHEDS:
        sched_hab[sc] = {}
        for hb in HABITATS:
            sub = [c for c in all_cells if c["sched"] == sc and c["hab"] == hb]
            sched_hab[sc][hb] = {
                "acc": avg([c["acc_ppm"] / 10000.0 for c in sub]),
                "ene": avg([c["ene_ep"] for c in sub]),
                "duty": avg([c["duty_ppm"] / 10000.0 for c in sub]),
                "early": avg([c["eacc_ppm"] / 10000.0 for c in sub]),
                "late": avg([c["lacc_ppm"] / 10000.0 for c in sub]),
            }

    # 3. Geometry summary (ALL 11 geometries, incl. losing chains/rings/serpent!)
    geoms = sorted({c["geom"] for c in all_cells})
    geom_summary = {}
    for gm in geoms:
        sub_all = [c for c in all_cells if c["geom"] == gm]
        sub_s11 = [c for c in sub_all if c["sched"] == "S11_FULL_PHYSIOLOGY"]
        sub_s0  = [c for c in sub_all if c["sched"] == "S0_CONTINUOUS"]
        sub_s1  = [c for c in sub_all if c["sched"] == "S1_FIXED_PERIODIC"]
        geom_summary[gm] = {
            "wires": sub_all[0]["wires"],
            "S11_acc": avg([c["acc_ppm"] / 10000.0 for c in sub_s11]),
            "S11_ene": avg([c["ene_ep"] for c in sub_s11]),
            "S11_duty": avg([c["duty_ppm"] / 10000.0 for c in sub_s11]),
            "S0_acc": avg([c["acc_ppm"] / 10000.0 for c in sub_s0]),
            "S0_ene": avg([c["ene_ep"] for c in sub_s0]),
            "S1_acc": avg([c["acc_ppm"] / 10000.0 for c in sub_s1]),
        }

    # 4. D5: Exact 2^3 Yates Factorial Decomposition of S4..S11 (VITALIS x HEPAR x HOMEOSTASIS)
    # Exact mapping matching CG_SCHED_MASK_LUT: S4=000, S5=001(V), S6=010(H), S7=100(M), S8=011(VH), S9=101(VM), S10=110(HM), S11=111(VHM)
    mask_to_sched = {
        0: "S4_PHYS_FIXED",
        1: "S5_VITALIS",
        2: "S6_HEPAR",
        3: "S8_VITALIS_HEPAR",
        4: "S7_HOMEOSTASIS",
        5: "S9_VITALIS_HOMEO",
        6: "S10_HEPAR_HOMEO",
        7: "S11_FULL_PHYSIOLOGY",
    }
    cube_acc = {}
    cube_eff = {}
    for bits in range(8):
        sc = mask_to_sched[bits]
        row = next(r for r in sched_summary if r["sched"] == sc)
        cube_acc[bits] = row["acc_pct"]
        cube_eff[bits] = row["acc_per_1k_ene"]

    def yates3(vals):
        # bits: 0=V, 1=H, 2=M
        names = ["MEAN", "VITALIS", "HEPAR", "VxH", "HOMEO", "VxM", "HxM", "VxHxM"]
        out = {}
        for mask in range(8):
            s = 0.0
            for b in range(8):
                sgn = 1.0
                for k in range(3):
                    if (mask >> k) & 1:
                        sgn *= 1.0 if ((b >> k) & 1) else -1.0
                s += sgn * vals[b]
            out[names[mask]] = round(s / (8.0 if mask == 0 else 4.0), 3)
        return out

    d5_yates_acc = yates3(cube_acc)
    d5_yates_eff = yates3(cube_eff)

    # 5. D1: Acquired rhythm vs Fixed (S1) & Random (S3) & Continuous (S0)
    s11_row = next(r for r in sched_summary if r["sched"] == "S11_FULL_PHYSIOLOGY")
    s1_row  = next(r for r in sched_summary if r["sched"] == "S1_FIXED_PERIODIC")
    s3_row  = next(r for r in sched_summary if r["sched"] == "S3_RANDOM_MATCHED")
    s0_row  = next(r for r in sched_summary if r["sched"] == "S0_CONTINUOUS")
    s4_row  = next(r for r in sched_summary if r["sched"] == "S4_PHYS_FIXED")

    # 6. D2: Developmental Personality (Eclipse vs Fever childhood on IDENTICAL test stream!)
    d2_report = {}
    for sc in ("S4_PHYS_FIXED", "S11_FULL_PHYSIOLOGY"):
        ecl = [c for c in ext_cells if c["tag"] == "D2_CHILD_ECLIPSE" and c["sched"] == sc]
        fev = [c for c in ext_cells if c["tag"] == "D2_CHILD_FEVER" and c["sched"] == sc]
        d2_report[sc] = {
            "eclipse_late_acc": avg([c["lacc_ppm"] / 10000.0 for c in ecl]),
            "fever_late_acc": avg([c["lacc_ppm"] / 10000.0 for c in fev]),
            "eclipse_duty": avg([c["duty_ppm"] / 10000.0 for c in ecl]),
            "fever_duty": avg([c["duty_ppm"] / 10000.0 for c in fev]),
            "eclipse_ibi": avg([c["ibi_x100"] / 100.0 for c in ecl]),
            "fever_ibi": avg([c["ibi_x100"] / 100.0 for c in fev]),
            "late_acc_diff_pp": round(avg([c["lacc_ppm"] / 10000.0 for c in ecl]) - avg([c["lacc_ppm"] / 10000.0 for c in fev]), 3),
        }

    # 7. D3: Dormancy Material Retention Sweep (k=1..8 flips, matched 4 B: T1 vs T2 vs T4, plus T0, T3, T5!)
    d3_sweep = {}
    for mk in MATERIALS:
        d3_sweep[mk] = {}
        for k in (1, 2, 3, 4, 6, 8):
            c = next(x for x in ext_cells if x["tag"] == f"D3_CORRUPT_K{k}" and x["mat"] == mk)
            d3_sweep[mk][f"k{k}"] = {"dret_pct": round(c["dret_ppm"] / 10000.0, 2), "acc_pct": round(c["acc_ppm"] / 10000.0, 2), "ene": c["ene_ep"]}

    # 8. D4: Coalition Formation on H6_COALITION
    d4_coal = {}
    for sc in ("S0_CONTINUOUS", "S1_FIXED_PERIODIC", "S3_RANDOM_MATCHED", "S4_PHYS_FIXED", "S6_HEPAR", "S8_VITALIS_HEPAR", "S11_FULL_PHYSIOLOGY"):
        sub = [c for c in all_cells if c["hab"] == "H6_COALITION" and c["sched"] == sc]
        d4_coal[sc] = {
            "acc": avg([c["acc_ppm"] / 10000.0 for c in sub]),
            "coal_hits": avg([c["chit_ppm"] / 10000.0 for c in sub]),
            "coal_ticks": avg([c["coal_ppm"] / 10000.0 for c in sub]),
            "ene": avg([c["ene_ep"] for c in sub]),
        }

    # 9. D6: Scheduling Reversal (H5_ARRHYTHMIA early vs late & vs S1/S4)
    d6_rev = {
        sc: sched_hab[sc]["H5_ARRHYTHMIA"]
        for sc in ("S0_CONTINUOUS", "S1_FIXED_PERIODIC", "S4_PHYS_FIXED", "S5_VITALIS", "S11_FULL_PHYSIOLOGY")
    }

    # 10. D7: Silence vs Death (H4_ECLIPSE & H7_FAMINE)
    d7_silence = {}
    for hb in ("H4_ECLIPSE", "H7_FAMINE"):
        d7_silence[hb] = {}
        for sc in ("S0_CONTINUOUS", "S1_FIXED_PERIODIC", "S4_PHYS_FIXED", "S5_VITALIS", "S11_FULL_PHYSIOLOGY"):
            sub = [c for c in all_cells if c["hab"] == hb and c["sched"] == sc]
            d7_silence[hb][sc] = {
                "acc": avg([c["acc_ppm"] / 10000.0 for c in sub]),
                "duty": avg([c["duty_ppm"] / 10000.0 for c in sub]),
                "starve": avg([c["stv_ppm"] / 10000.0 for c in sub]),
                "ene": avg([c["ene_ep"] for c in sub]),
                "dret": avg([c["dret_ppm"] / 10000.0 for c in sub]),
            }

    # 11. D8: Causal Necessity Interventions (NORMAL vs FREEZE vs RESET vs SWAP on S11 & S4!)
    d8_causal = {}
    for sc in ("S4_PHYS_FIXED", "S11_FULL_PHYSIOLOGY"):
        d8_causal[sc] = {}
        for tag in ("D8_NORMAL", "D8_FREEZE_PLASTIC", "D8_RESET_MID", "D8_SWAP_STATE"):
            sub = [c for c in ext_cells if c["tag"] == tag and c["sched"] == sc]
            d8_causal[sc][tag] = {
                "acc": avg([c["acc_ppm"] / 10000.0 for c in sub]),
                "late_acc": avg([c["lacc_ppm"] / 10000.0 for c in sub]),
                "ene": avg([c["ene_ep"] for c in sub]),
                "duty": avg([c["duty_ppm"] / 10000.0 for c in sub]),
            }

    # 12. Long Developmental Lifetimes (1024 / 4096 / 16384 ticks)
    long_life = {}
    for lt in ("LONG_T1024", "LONG_T4096", "LONG_T16384"):
        long_life[lt] = {}
        for sc in ("S0_CONTINUOUS", "S1_FIXED_PERIODIC", "S4_PHYS_FIXED", "S11_FULL_PHYSIOLOGY"):
            sub = [c for c in ext_cells if c["tag"] == lt and c["sched"] == sc]
            long_life[lt][sc] = {
                "acc": avg([c["acc_ppm"] / 10000.0 for c in sub]),
                "early": avg([c["eacc_ppm"] / 10000.0 for c in sub]),
                "late": avg([c["lacc_ppm"] / 10000.0 for c in sub]),
                "ene_per_tick": round(avg([c["ene_ep"] / c["ticks"] for c in sub]), 3),
                "duty": avg([c["duty_ppm"] / 10000.0 for c in sub]),
            }

    # 13. Structural & Integrity Verification Gates (NEVER fake scientific outcomes — gate integrity + key physical invariants!)
    s11_norm_eff = d8_causal["S11_FULL_PHYSIOLOGY"]["D8_NORMAL"]["acc"] * 1000.0 / max(1.0, d8_causal["S11_FULL_PHYSIOLOGY"]["D8_NORMAL"]["ene"])
    s11_frz_eff  = d8_causal["S11_FULL_PHYSIOLOGY"]["D8_FREEZE_PLASTIC"]["acc"] * 1000.0 / max(1.0, d8_causal["S11_FULL_PHYSIOLOGY"]["D8_FREEZE_PLASTIC"]["ene"])
    s4_frz_zero  = (
        d8_causal["S4_PHYS_FIXED"]["D8_FREEZE_PLASTIC"]["acc"] == d8_causal["S4_PHYS_FIXED"]["D8_NORMAL"]["acc"]
        and d8_causal["S4_PHYS_FIXED"]["D8_FREEZE_PLASTIC"]["ene"] == d8_causal["S4_PHYS_FIXED"]["D8_NORMAL"]["ene"]
        and d8_causal["S4_PHYS_FIXED"]["D8_RESET_MID"]["acc"] == d8_causal["S4_PHYS_FIXED"]["D8_NORMAL"]["acc"]
    )
    checks = {
        "nominal_7920_cells_complete": len(all_cells) == 7920 and master["nominal_cells"] == 7920,
        "nominal_32_44m_episodes_complete": master["nominal_episodes"] == 32440320,
        "gpu_cpu_bit_exact_zero_mismatches": master["parity_mismatches"] == 0 and master["parity_audit_episodes"] == 4096,
        "vulkan_zero_validation_errors": master["vk_val_errors"] == 0,
        "zero_energy_conservation_violations": master["conservation_violations"] == 0 and all(c["cviol"] == 0 for c in all_cells) and all(c["cviol"] == 0 for c in ext_cells),
        "d3_holotsugi_4b_beats_matched_tmr_at_k4": d3_sweep["T2_HOLOTSUGI_4B"]["k4"]["dret_pct"] > d3_sweep["T1_REDUNDANT_TMR"]["k4"]["dret_pct"] + 20.0,
        "d3_holotsugi_8b_beats_4b_at_k8": d3_sweep["T3_HOLOTSUGI_8B"]["k8"]["dret_pct"] > d3_sweep["T2_HOLOTSUGI_4B"]["k8"]["dret_pct"] + 30.0,
        "d1_s11_beats_s1_and_s3": s11_row["acc_pct"] > s1_row["acc_pct"] + 5.0 and s11_row["acc_pct"] > s3_row["acc_pct"] + 5.0,
        "d8_causal_necessity_s11_vs_s4_null": (
            s4_frz_zero
            and d8_causal["S11_FULL_PHYSIOLOGY"]["D8_SWAP_STATE"]["late_acc"] < d8_causal["S11_FULL_PHYSIOLOGY"]["D8_NORMAL"]["late_acc"]
            and s11_frz_eff < s11_norm_eff * 0.85
        ),
        "long_lifetimes_16384_s11_beats_s0_s1_s4": (
            len(long_life["LONG_T16384"]) == 4
            and long_life["LONG_T16384"]["S11_FULL_PHYSIOLOGY"]["acc"] > long_life["LONG_T16384"]["S1_FIXED_PERIODIC"]["acc"] + 5.0
            and long_life["LONG_T16384"]["S11_FULL_PHYSIOLOGY"]["acc"] > long_life["LONG_T16384"]["S4_PHYS_FIXED"]["acc"] + 5.0
        ),
    }
    failed = [k for k, v in checks.items() if not v]

    analysis = {
        "CG_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "checkpoints": ckpt_info,
        "ext_file": {"bytes": ext_sz, "sha256": ext_dig, "cells": len(ext_cells), "root": ext["ext_root"]},
        "sched_summary": sched_summary,
        "sched_pareto_frontier": [p["sched"] for p in sched_pareto],
        "geom_summary": geom_summary,
        "d5_yates_acc_pp": d5_yates_acc,
        "d5_yates_eff": d5_yates_eff,
        "d2_developmental_personality": d2_report,
        "d3_dormancy_corruption_sweep": d3_sweep,
        "d4_coalition_h6": d4_coal,
        "d6_reversal_h5": d6_rev,
        "d7_silence_vs_death": d7_silence,
        "d8_causal_necessity": d8_causal,
        "long_lifetimes": long_life,
        "sched_x_hab_s11_vs_s0_s1_s4": {
            hb: {
                "S0": sched_hab["S0_CONTINUOUS"][hb],
                "S1": sched_hab["S1_FIXED_PERIODIC"][hb],
                "S4": sched_hab["S4_PHYS_FIXED"][hb],
                "S11": sched_hab["S11_FULL_PHYSIOLOGY"][hb],
            }
            for hb in HABITATS
        },
    }
    with open(os.path.join(out_dir, "cg_oracle_analysis.json"), "w", encoding="utf-8") as f:
        json.dump(analysis, f, indent=2)
        f.write("\n")

    print(json.dumps({
        "CG_ORACLE_OK": analysis["CG_ORACLE_OK"],
        "failed": failed,
        "checks": checks,
        "sched_pareto_frontier": analysis["sched_pareto_frontier"],
        "d5_yates_acc_pp": d5_yates_acc,
        "d5_yates_eff": d5_yates_eff,
        "d2_developmental_personality": d2_report,
        "d3_k4_and_k8": {mk: {"k4": d3_sweep[mk]["k4"]["dret_pct"], "k8": d3_sweep[mk]["k8"]["dret_pct"]} for mk in MATERIALS},
        "d4_coalition_h6": d4_coal,
        "d8_causal_necessity": d8_causal,
        "long_lifetimes_T16384": long_life["LONG_T16384"],
    }, indent=2))
    print(f"CG_ORACLE_OK={analysis['CG_ORACLE_OK']} failed={failed}")
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
