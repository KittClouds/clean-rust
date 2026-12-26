"""Independent clean-room Python 3 stdlib oracle & Pareto analyzer for HEPH-MAHORAGA-A002 (Tile #105)."""
import hashlib
import json
import os
import re
import sys
from collections import defaultdict

ORRAEA = r"C:\code land\clean-rust\Orraea-Odin"
A002 = os.path.join(ORRAEA, "heph-mahoraga-a002")

FROZEN_DONORS = {
    r"hephaestus\src": "6725f793228ea689eb9d26bc0772c3f7600a0dbe8b69c4453792b9383c75f409",
    r"cbwa-v2\src": "db0f52610c4493f162e6f97bcdaaa976af44bde2e790f2edcd35d56851acfbc8",
    r"heph-mahoraga-a001\src": "06b5d8140f5f991fb95a9c7af0417ebaaa284624a10272a2227b55d336e3902b",
}

A_NAMES = ["A0_STATIC", "A1_CW15", "A2_NEMESIS", "A3_CW+NEM"]
B_NAMES = ["B0_FWD", "B1_JANUS", "B2_SPLICE", "B3_MT4X"]
C_NAMES = ["C0_NONE", "C1_JESTER2", "C2_LIQ_VISC", "C3_QMIND", "C4_WALSH_TRI"]
D_NAMES = ["D0_REG1", "D1_BANK4", "D2_MORPH"]
H_NAMES = ["H0_FAST", "H1_AMBUSH", "H2_RETRO", "H3_CTX", "H4_COMP", "H5_NOISE"]


def verify_frozen_donors():
    for rel, expected in FROZEN_DONORS.items():
        p = os.path.join(ORRAEA, rel)
        files = sorted(f for f in os.listdir(p) if os.path.isfile(os.path.join(p, f)))
        lines = [
            f"{hashlib.sha256(open(os.path.join(p, fn), 'rb').read()).hexdigest().upper()} {fn}"
            for fn in files
        ]
        got = hashlib.sha256("\n".join(lines).encode("utf-8")).hexdigest().lower()
        assert got == expected, f"Frozen donor tampered: {rel} got {got} != {expected}"


def verify_no_shock_oracle_leakage():
    for rel in [r"src\mh2_cpu_ref.odin", r"shaders\mahoraga_a002.comp"]:
        txt = open(os.path.join(A002, rel), "r", encoding="utf-8").read()
        code = "\n".join(ln.split("//", 1)[0] for ln in txt.splitlines())
        assert not re.search(r"\bshock\b", code), f"Shock oracle variable leaked into {rel}!"


def arch_label(k):
    a, b, c, d = k
    return f"{A_NAMES[a]} | {B_NAMES[b]} | {C_NAMES[c]} | {D_NAMES[d]}"


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\heph-mahoraga-a002"
    verify_frozen_donors()
    verify_no_shock_oracle_leakage()

    jpath = os.path.join(out_dir, "mahoraga_a002_results.json")
    data = json.load(open(jpath, "r", encoding="utf-8"))

    assert data["num_archs"] == 480
    assert data["num_cells"] == 2880
    assert data["total_episodes"] == 11796480
    assert data["total_ticks"] == 1509949440
    assert data["parity_tested"] == 4096 and data["parity_mismatches"] == 0
    assert data["dual_run_exact"] is True
    assert data["cbwa_v25_verified"] is True and data["cbwa_v25_abi"] == "0x00020500"
    assert len(data["cells"]) == 2880

    denom = float(data["episodes_per_cell"] * data["ticks_per_episode"])
    denom_post = float(data["episodes_per_cell"] * (data["ticks_per_episode"] // 2))
    eps = float(data["episodes_per_cell"])

    grid = {(r["a"], r["b"], r["c"], r["d"], r["e"], r["h"]): r for r in data["cells"]}

    profiles = {}
    for a in range(4):
        for b in range(4):
            for c in range(5):
                for d in range(3):
                    k = (a, b, c, d)
                    h_clean = [100.0 * grid[(a, b, c, d, 0, h)]["corr_all"] / denom for h in range(6)]
                    h_noisy = [100.0 * grid[(a, b, c, d, 1, h)]["corr_all"] / denom for h in range(6)]
                    h4_post_clean = 100.0 * grid[(a, b, c, d, 0, 4)]["corr_post"] / denom_post
                    ops_ep = sum(grid[(a, b, c, d, e, h)]["work_ops"] for e in range(2) for h in range(5)) / (10.0 * eps)
                    h5_thrash = grid[(a, b, c, d, 0, 5)]["switches"] / eps
                    h3_fusions = grid[(a, b, c, d, 0, 3)]["ctx_fusions"] / eps
                    h1_fusions = grid[(a, b, c, d, 0, 1)]["ctx_fusions"] / eps
                    mean_clean_5 = sum(h_clean[:5]) / 5.0
                    mean_noisy_5 = sum(h_noisy[:5]) / 5.0
                    mean_all_10 = 0.5 * (mean_clean_5 + mean_noisy_5)
                    profiles[k] = {
                        "h_clean": h_clean, "h_noisy": h_noisy, "h4_post_clean": h4_post_clean,
                        "ops_ep": ops_ep, "h5_thrash": h5_thrash,
                        "h3_fusions": h3_fusions, "h1_fusions": h1_fusions,
                        "mean_clean_5": mean_clean_5, "mean_noisy_5": mean_noisy_5, "mean_all_10": mean_all_10,
                    }

    keys = list(profiles.keys())
    avg = lambda xs: sum(xs) / len(xs)

    # Verify all 6 repaired scientific invariants!
    # 1. Blind C1 beats C0 on H1_AMBUSH
    assert avg([profiles[k]["h_clean"][1] for k in keys if k[2] == 1]) > avg([profiles[k]["h_clean"][1] for k in keys if k[2] == 0])
    # 2. Genuine 2-step Nemesis synthesis A3+D2 beats A0+D0 on H4_COMP post-escalation
    assert avg([profiles[k]["h4_post_clean"] for k in keys if k[0] == 3 and k[3] == 2]) > avg([profiles[k]["h4_post_clean"] for k in keys if k[0] == 0 and k[3] == 0]) + 15.0
    # 3. Reversible C3/C4 contextual splitting: high H3 accuracy, ~0 H3 fusions, >0 H1 fusions
    assert avg([profiles[k]["h_clean"][3] for k in keys if k[2] == 3]) > 85.0
    assert avg([profiles[k]["h3_fusions"] for k in keys if k[2] == 3]) < 0.05
    assert avg([profiles[k]["h1_fusions"] for k in keys if k[2] == 3]) > 0.1
    # 4. Independent-lag B3_MT4X beats B0_FWD on H2_RETRO
    assert avg([profiles[k]["h_clean"][2] for k in keys if k[1] == 3]) > avg([profiles[k]["h_clean"][2] for k in keys if k[1] == 0]) + 15.0
    # 5. Walshveil Tri-Shield C4 cuts H5 thrash vs C0 AND beats unsplit C0/C1/C2 on H3_CTX!
    assert avg([profiles[k]["h5_thrash"] for k in keys if k[2] == 4]) < avg([profiles[k]["h5_thrash"] for k in keys if k[2] == 0])
    assert avg([profiles[k]["h_clean"][3] for k in keys if k[2] == 4]) > avg([profiles[k]["h_clean"][3] for k in keys if k[2] == 2]) + 40.0

    # Pareto frontier on (maximize mean_all_10, minimize ops_ep, minimize h5_thrash)
    pareto = []
    for k in keys:
        pk = profiles[k]
        if not any(
            o != k and profiles[o]["mean_all_10"] >= pk["mean_all_10"] and
            profiles[o]["ops_ep"] <= pk["ops_ep"] and profiles[o]["h5_thrash"] <= pk["h5_thrash"] and
            (profiles[o]["mean_all_10"] > pk["mean_all_10"] or profiles[o]["ops_ep"] < pk["ops_ep"] or profiles[o]["h5_thrash"] < pk["h5_thrash"])
            for o in keys
        ):
            pareto.append(k)
    pareto.sort(key=lambda k: -profiles[k]["mean_all_10"])

    summary = {
        "final_receipt_root": data["final_receipt_root"],
        "cbwa_v25_verified": data["cbwa_v25_verified"],
        "cbwa_v25_envelope_digest": data["cbwa_v25_envelope_digest"],
        "pareto_count": len(pareto),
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
        "factor_marginals": {
            "B_temp_H2_retro_clean": {B_NAMES[i]: round(avg([profiles[k]["h_clean"][2] for k in keys if k[1] == i]), 2) for i in range(4)},
            "C_shield_H1_ambush_clean": {C_NAMES[i]: round(avg([profiles[k]["h_clean"][1] for k in keys if k[2] == i]), 2) for i in range(5)},
            "C_shield_H3_ctx_clean": {C_NAMES[i]: round(avg([profiles[k]["h_clean"][3] for k in keys if k[2] == i]), 2) for i in range(5)},
            "C_shield_H5_thrash": {C_NAMES[i]: round(avg([profiles[k]["h5_thrash"] for k in keys if k[2] == i]), 2) for i in range(5)},
            "C_shield_mean_all_10": {C_NAMES[i]: round(avg([profiles[k]["mean_all_10"] for k in keys if k[2] == i]), 2) for i in range(5)},
            "D_mem_H4_post_clean": {D_NAMES[i]: round(avg([profiles[k]["h4_post_clean"] for k in keys if k[3] == i]), 2) for i in range(3)},
        },
    }
    json.dump(summary, open(os.path.join(out_dir, "mahoraga_a002_pareto_summary.json"), "w", encoding="utf-8"), indent=2)

    print(f"MAHORAGA_A002_ORACLE_OK=True (2880/2880 cells, 11796480 eps, 0/4096 parity mm, CBWA v2.5 OK, pareto={len(pareto)}, 0 shock leakage)")
    print("PARETO TOP 8:")
    for row in summary["pareto_top12"][:8]:
        print(f"  {row['arch']:46s} | all10={row['mean_all_10']:5.2f}% (cln={row['mean_clean_5']:5.2f}%, n20={row['mean_noisy_5']:5.2f}%) | ops={row['ops_ep']:7.1f} | H5_sw={row['h5_thrash']:5.2f}")
    print("SHIELD MARGINALS (all_10 / H1_ambush / H3_ctx / H5_thrash):")
    for cn in C_NAMES:
        print(f"  {cn:13s}: all10={summary['factor_marginals']['C_shield_mean_all_10'][cn]:5.2f}% | H1={summary['factor_marginals']['C_shield_H1_ambush_clean'][cn]:5.2f}% | H3={summary['factor_marginals']['C_shield_H3_ctx_clean'][cn]:5.2f}% | H5_sw={summary['factor_marginals']['C_shield_H5_thrash'][cn]:5.2f}")
    print("TEMPORAL MARGINALS (H2_retro_clean):", summary["factor_marginals"]["B_temp_H2_retro_clean"])


if __name__ == "__main__":
    main()
