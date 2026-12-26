"""Independent clean-room Python 3 stdlib oracle & Pareto-landscape analyzer for HEPH-MAHORAGA-A001."""
import hashlib
import json
import os
import sys
from collections import defaultdict

ORRAEA = r"C:\code land\clean-rust\Orraea-Odin"
EXPECTED_HEPH_SHA = "6725f793228ea689eb9d26bc0772c3f7600a0dbe8b69c4453792b9383c75f409"

A_NAMES = ["A0_STATIC", "A1_CW15", "A2_NEMESIS", "A3_CW+NEM"]
B_NAMES = ["B0_FWD", "B1_JANUS", "B2_SPLICE", "B3_MT4X"]
C_NAMES = ["C0_NONE", "C1_JESTER2", "C2_LIQ_VISC", "C3_QMIND"]
D_NAMES = ["D0_REG1", "D1_BANK4", "D2_MORPH"]
E_NAMES = ["E0_CLEAN", "E1_NOISE20"]
H_NAMES = ["H0_FAST", "H1_AMBUSH", "H2_RETRO", "H3_CTX", "H4_COMP", "H5_NOISE"]


def verify_frozen_hephaestus():
    p = os.path.join(ORRAEA, "hephaestus", "src")
    files = sorted(f for f in os.listdir(p) if os.path.isfile(os.path.join(p, f)))
    lines = [
        f"{hashlib.sha256(open(os.path.join(p, fn), 'rb').read()).hexdigest().upper()} {fn}"
        for fn in files
    ]
    got = hashlib.sha256("\n".join(lines).encode("utf-8")).hexdigest().lower()
    assert got == EXPECTED_HEPH_SHA, f"hephaestus/src hash mismatch: {got} != {EXPECTED_HEPH_SHA}"


def arch_label(k):
    a, b, c, d = k
    return f"{A_NAMES[a]} | {B_NAMES[b]} | {C_NAMES[c]} | {D_NAMES[d]}"


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\heph-mahoraga-a001"
    verify_frozen_hephaestus()

    jpath = os.path.join(out_dir, "mahoraga_results.json")
    data = json.load(open(jpath, "r", encoding="utf-8"))

    assert data["num_archs"] == 384
    assert data["num_habitats"] == 6
    assert data["num_cells"] == 2304
    assert data["episodes_per_cell"] == 4096
    assert data["total_episodes"] == 9437184
    assert data["total_ticks"] == 1207959552
    assert data["parity_tested"] == 4096
    assert data["parity_mismatches"] == 0
    assert data["dual_run_exact"] is True
    assert len(data["cells"]) == 2304

    denom = float(data["episodes_per_cell"] * data["ticks_per_episode"])
    denom_post = float(data["episodes_per_cell"] * (data["ticks_per_episode"] // 2))
    eps = float(data["episodes_per_cell"])

    # Index by (a,b,c,d,e,h)
    grid = {}
    for row in data["cells"]:
        grid[(row["a"], row["b"], row["c"], row["d"], row["e"], row["h"])] = row

    # Aggregate each 192-arch (a,b,c,d) across E0/E1 and H0..H5
    profiles = {}
    for a in range(4):
        for b in range(4):
            for c in range(4):
                for d in range(3):
                    k = (a, b, c, d)
                    h_clean = [100.0 * grid[(a, b, c, d, 0, h)]["corr_all"] / denom for h in range(6)]
                    h_noisy = [100.0 * grid[(a, b, c, d, 1, h)]["corr_all"] / denom for h in range(6)]
                    h4_post_clean = 100.0 * grid[(a, b, c, d, 0, 4)]["corr_post"] / denom_post
                    ops_ep = sum(grid[(a, b, c, d, e, h)]["work_ops"] for e in range(2) for h in range(5)) / (10.0 * eps)
                    h5_thrash = grid[(a, b, c, d, 0, 5)]["switches"] / eps
                    mean_clean_5 = sum(h_clean[:5]) / 5.0
                    mean_noisy_5 = sum(h_noisy[:5]) / 5.0
                    mean_all_10 = 0.5 * (mean_clean_5 + mean_noisy_5)
                    profiles[k] = {
                        "h_clean": h_clean,
                        "h_noisy": h_noisy,
                        "h4_post_clean": h4_post_clean,
                        "ops_ep": ops_ep,
                        "h5_thrash": h5_thrash,
                        "mean_clean_5": mean_clean_5,
                        "mean_noisy_5": mean_noisy_5,
                        "mean_all_10": mean_all_10,
                    }

    # Verify core scientific hypotheses (non-trivial separation on every axis)
    mean_by_c_h3 = defaultdict(list)
    mean_by_b_h2 = defaultdict(list)
    mean_by_c_h1 = defaultdict(list)
    mean_by_c_h5 = defaultdict(list)
    mean_by_ad_h4 = defaultdict(list)
    for k, p in profiles.items():
        a, b, c, d = k
        mean_by_c_h3[c].append(p["h_clean"][3])
        mean_by_b_h2[b].append(p["h_clean"][2])
        mean_by_c_h1[c].append(p["h_clean"][1])
        mean_by_c_h5[c].append(p["h5_thrash"])
        mean_by_ad_h4[(a, d)].append(p["h4_post_clean"])

    avg = lambda xs: sum(xs) / len(xs)
    assert avg(mean_by_c_h3[3]) > avg(mean_by_c_h3[0]) + 10.0, "C3_QMIND must beat C0 on H3_CTX"
    assert avg(mean_by_b_h2[1]) > avg(mean_by_b_h2[0]) + 5.0, "B1_JANUS must beat B0 on H2_RETRO"
    assert avg(mean_by_c_h1[1]) > avg(mean_by_c_h1[0]) + 2.0, "C1_JESTER2 must beat C0 on H1_AMBUSH"
    assert avg(mean_by_c_h5[2]) < avg(mean_by_c_h5[0]), "C2_LIQ_VISC must cut H5 thrash"
    assert avg(mean_by_ad_h4[(3, 2)]) > avg(mean_by_ad_h4[(0, 0)]) + 15.0, "A3+D2 must beat A0+D0 on H4_COMP"

    # Compute Pareto frontier on (maximize mean_all_10, minimize ops_ep, minimize h5_thrash)
    keys = list(profiles.keys())
    pareto = []
    for k in keys:
        pk = profiles[k]
        dom = False
        for o in keys:
            if o == k:
                continue
            po = profiles[o]
            if (po["mean_all_10"] >= pk["mean_all_10"] and
                po["ops_ep"] <= pk["ops_ep"] and
                po["h5_thrash"] <= pk["h5_thrash"] and
                (po["mean_all_10"] > pk["mean_all_10"] or po["ops_ep"] < pk["ops_ep"] or po["h5_thrash"] < pk["h5_thrash"])):
                dom = True
                break
        if not dom:
            pareto.append(k)
    pareto.sort(key=lambda k: -profiles[k]["mean_all_10"])

    min_ops = min(profiles[k]["ops_ep"] for k in keys)
    lean_cap = min_ops * 1.5
    lean_pool = [k for k in keys if profiles[k]["ops_ep"] <= lean_cap]

    # Export clean summary JSON for RESULTS.md
    summary = {
        "final_receipt_root": data["final_receipt_root"],
        "pareto_count": len(pareto),
        "min_ops_ep": round(min_ops, 1),
        "lean_ops_cap": round(lean_cap, 1),
        "pareto_top12": [
            {
                "arch": arch_label(k),
                "mean_all_10": round(profiles[k]["mean_all_10"], 2),
                "mean_clean_5": round(profiles[k]["mean_clean_5"], 2),
                "mean_noisy_5": round(profiles[k]["mean_noisy_5"], 2),
                "h_clean": [round(x, 2) for x in profiles[k]["h_clean"]],
                "h_noisy": [round(x, 2) for x in profiles[k]["h_noisy"]],
                "h4_post_clean": round(profiles[k]["h4_post_clean"], 2),
                "ops_ep": round(profiles[k]["ops_ep"], 1),
                "h5_thrash": round(profiles[k]["h5_thrash"], 2),
            }
            for k in pareto[:12]
        ],
        "niche_champions": {
            "overall_all_10": arch_label(max(keys, key=lambda k: profiles[k]["mean_all_10"])),
            "overall_clean_5": arch_label(max(keys, key=lambda k: profiles[k]["mean_clean_5"])),
            "overall_noisy_5": arch_label(max(keys, key=lambda k: profiles[k]["mean_noisy_5"])),
            "H0_fast_switch": arch_label(max(keys, key=lambda k: profiles[k]["h_clean"][0])),
            "H1_ambush_storm": arch_label(max(keys, key=lambda k: profiles[k]["h_clean"][1])),
            "H2_counterfactual_retro": arch_label(max(keys, key=lambda k: profiles[k]["h_clean"][2])),
            "H3_contextual_paradox": arch_label(max(keys, key=lambda k: profiles[k]["h_clean"][3])),
            "H4_compound_escalation": arch_label(max(keys, key=lambda k: profiles[k]["h4_post_clean"])),
            "H5_lowest_noise_thrash": arch_label(min(keys, key=lambda k: (profiles[k]["h5_thrash"], -profiles[k]["mean_all_10"]))),
            "lean_budget_champion": arch_label(max(lean_pool, key=lambda k: profiles[k]["mean_all_10"])),
        },
        "factor_marginals": {
            "A_core_mean_all_10": {A_NAMES[i]: round(avg([profiles[k]["mean_all_10"] for k in keys if k[0] == i]), 2) for i in range(4)},
            "B_temp_H2_retro_clean": {B_NAMES[i]: round(avg(mean_by_b_h2[i]), 2) for i in range(4)},
            "C_shield_H1_ambush_clean": {C_NAMES[i]: round(avg(mean_by_c_h1[i]), 2) for i in range(4)},
            "C_shield_H3_ctx_clean": {C_NAMES[i]: round(avg(mean_by_c_h3[i]), 2) for i in range(4)},
            "C_shield_H5_thrash": {C_NAMES[i]: round(avg(mean_by_c_h5[i]), 2) for i in range(4)},
            "D_mem_H4_post_clean": {D_NAMES[i]: round(avg([profiles[k]["h4_post_clean"] for k in keys if k[3] == i]), 2) for i in range(3)},
        },
    }
    spath = os.path.join(out_dir, "mahoraga_pareto_summary.json")
    json.dump(summary, open(spath, "w", encoding="utf-8"), indent=2)

    print(f"MAHORAGA_ORACLE_OK=True (2304/2304 cells, 9437184 eps, 0/4096 parity mm, pareto={len(pareto)}, frozen hephaestus verified)")
    print("PARETO TOP 8:")
    for row in summary["pareto_top12"][:8]:
        print(f"  {row['arch']:44s} | all10={row['mean_all_10']:5.2f}% (cln={row['mean_clean_5']:5.2f}%, n20={row['mean_noisy_5']:5.2f}%) | ops={row['ops_ep']:6.1f} | H5_sw={row['h5_thrash']:5.2f}")
    print("NICHE CHAMPIONS:")
    for nk, nv in summary["niche_champions"].items():
        print(f"  {nk:26s}: {nv}")


if __name__ == "__main__":
    main()
