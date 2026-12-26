#!/usr/bin/env python3
"""Independent Python 3 stdlib verifier & remarkable-findings analyzer for heph-fano-mind-a001."""
import hashlib
import json
import os
import sys
from collections import defaultdict


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while True:
            b = f.read(65536)
            if not b:
                break
            h.update(b)
    return os.path.getsize(p), h.hexdigest()


def main():
    out_dir = sys.argv[1]
    master_path = os.path.join(out_dir, "hfm_master.json")
    ckpts = [
        os.path.join(out_dir, "ckpt_s1_chain_ring.json"),
        os.path.join(out_dir, "ckpt_s2_hub_serpent.json"),
        os.path.join(out_dir, "ckpt_s3_mesh_dense.json"),
        os.path.join(out_dir, "ckpt_s4_fano_factorial.json"),
    ]
    master = json.load(open(master_path, encoding="utf-8"))
    all_cells = []
    ckpt_hashes = {}
    for cp in ckpts:
        sz, dig = sha256_file(cp)
        d = json.load(open(cp, encoding="utf-8"))
        ckpt_hashes[os.path.basename(cp)] = {"bytes": sz, "sha256": dig, "cells": len(d["cells"]), "episodes": d["episodes_total"]}
        for c in d["cells"]:
            c["stage"] = d["stage"]
            all_cells.append(c)

    # ---- Independent Analysis & Remarkable Findings Discovery ----
    by_geom_hab = defaultdict(list)
    by_lat_hab = defaultdict(list)
    by_conn_hab = defaultdict(list)
    s4_cells = [c for c in all_cells if c["stage"] == 4]

    for c in all_cells:
        by_geom_hab[(c["geom"], c["hab"])].append(c["acc_ppm"])
        by_lat_hab[(c["latent"], c["hab"])].append(c["acc_ppm"])
        by_conn_hab[(c["conn"], c["hab"])].append(c["acc_ppm"])

    # 1. Stage 4 Fano Factorial: Latent x Habitat mean accuracy & Return/Shock window
    fano_lat_hab = defaultdict(list)
    fano_lat_ret = defaultdict(list)
    fano_geom_all = defaultdict(list)
    fano_conn_all = defaultdict(list)
    fano_wk_d = defaultdict(list)
    for c in s4_cells:
        fano_lat_hab[(c["latent"], c["hab"])].append(c["acc_ppm"])
        fano_lat_ret[(c["latent"], c["hab"])].append(c["ret_ppm"])
        fano_geom_all[c["geom"]].append(c["acc_ppm"])
        fano_conn_all[c["conn"]].append(c["acc_ppm"])
        fano_wk_d[(c["wk"], c["d"], c["w"])].append(c["acc_ppm"])

    def avg(xs):
        return sum(xs) / len(xs) / 10000.0 if xs else 0.0

    # 2. Exact Edge-Matched Geometry Comparisons (across common 4 connections!)
    common_conns = {"CRC_D1_W1", "3VC_D1_W2", "CRD_D2_W1", "TUB_D1_W1"}
    geom_overall = defaultdict(list)
    geom_msgs = defaultdict(list)
    for c in all_cells:
        if c["conn"] in ("CRC_D1_W1", "TUB_D1_W1"):
            geom_overall[c["geom"]].append(c["acc_ppm"])
            geom_msgs[c["geom"]].append(c["msgs_ep"])

    # 3. Exact 2x2x2-style main effects inside Stage 4 Fano Factorial:
    #    - Timing/Width factor: Fast-Narrow (d=1,w=1) vs Slow-Wide (d>=2,w=2)
    #    - Wire Kind factor: CRC(1) vs 3VC(2) vs CREDIT(3) vs TUBULINA(4)
    #    - Fano Topology: DIR_14 vs CYCLIC_21 vs BIDIR_28 vs PRUNED_10
    fast_narrow = [c["acc_ppm"] for c in s4_cells if c["d"] == 1 and c["w"] == 1]
    slow_wide   = [c["acc_ppm"] for c in s4_cells if c["d"] >= 2 and c["w"] == 2]
    wk_means = {wk: avg([c["acc_ppm"] for c in s4_cells if c["wk"] == wk]) for wk in (1, 2, 3, 4)}
    fano_topo_means = {g: avg(v) for g, v in fano_geom_all.items()}

    # 4. Habitat winners inside Fano Factorial (showing NO single mechanism wins everywhere!)
    hab_winners = {}
    for hb in ("H0_CLEAN_SYNC", "H1_NOISY_25", "H2_ABA_FORGET", "H3_MASKED_OCCLUSION", "H4_SCRIBBLE_BURST", "H5_PHASE_INTERF"):
        sub = [c for c in s4_cells if c["hab"] == hb]
        best = max(sub, key=lambda x: (x["acc_ppm"], x["ret_ppm"]))
        worst = min(sub, key=lambda x: x["acc_ppm"])
        hab_winners[hb] = {
            "best": f"{best['geom']}|{best['latent']}|{best['conn']} (acc={best['acc_ppm']/10000:.2f}%, ret={best['ret_ppm']/10000:.2f}%, msgs={best['msgs_ep']})",
            "worst": f"{worst['geom']}|{worst['latent']}|{worst['conn']} (acc={worst['acc_ppm']/10000:.2f}%)",
        }

    # 5. Specific Phase-Decoherence interaction check on H5_PHASE_INTERF
    h5_l4_tub = avg([c["acc_ppm"] for c in s4_cells if c["hab"] == "H5_PHASE_INTERF" and c["latent"] == "L4_QUANT_PHASE_VEIL" and c["wk"] == 4])
    h5_l4_cls = avg([c["acc_ppm"] for c in s4_cells if c["hab"] == "H5_PHASE_INTERF" and c["latent"] == "L4_QUANT_PHASE_VEIL" and c["wk"] != 4])
    h5_l0_all = avg([c["acc_ppm"] for c in s4_cells if c["hab"] == "H5_PHASE_INTERF" and c["latent"] == "L0_VISIBLE"])

    # 5b. Acyclic vs Cyclic Reverberatory Memory Split on H3_MASKED_OCCLUSION
    acyclic_geoms = {"G_CHAIN_7", "G_RING_DIR_7"}
    h3_acyc_l0 = avg([c["ret_ppm"] for c in all_cells if c["geom"] in acyclic_geoms and c["hab"] == "H3_MASKED_OCCLUSION" and c["latent"] == "L0_VISIBLE"])
    h3_acyc_l2 = avg([c["ret_ppm"] for c in all_cells if c["geom"] in acyclic_geoms and c["hab"] == "H3_MASKED_OCCLUSION" and c["latent"] == "L2_EPIMASK_GATE"])
    h3_acyc_l0_abs = avg([c["abs_ppm"] for c in all_cells if c["geom"] in acyclic_geoms and c["hab"] == "H3_MASKED_OCCLUSION" and c["latent"] == "L0_VISIBLE"])
    h3_fano_l0_ret = avg(fano_lat_ret[("L0_VISIBLE", "H3_MASKED_OCCLUSION")])
    h3_fano_l2_ret = avg(fano_lat_ret[("L2_EPIMASK_GATE", "H3_MASKED_OCCLUSION")])
    h3_fano_l0_abs = avg([c["abs_ppm"] for c in s4_cells if c["hab"] == "H3_MASKED_OCCLUSION" and c["latent"] == "L0_VISIBLE"])

    # 5c. Fano H5 delay sensitivity over TUBULINA_REWIND (d=1 vs d=2)
    fano_h5_delay = {}
    for fg in ("FANO_SPARSE_PRUNED_10", "FANO_DIR_14", "FANO_CYCLIC_21", "FANO_BIDIR_28"):
        d1 = avg([c["acc_ppm"] for c in s4_cells if c["geom"] == fg and c["hab"] == "H5_PHASE_INTERF" and c["latent"] == "L4_QUANT_PHASE_VEIL" and c["wk"] == 4 and c["d"] == 1])
        d2 = avg([c["acc_ppm"] for c in s4_cells if c["geom"] == fg and c["hab"] == "H5_PHASE_INTERF" and c["latent"] == "L4_QUANT_PHASE_VEIL" and c["wk"] == 4 and c["d"] == 2])
        fano_h5_delay[fg] = {"d1_acc": round(d1, 2), "d2_acc": round(d2, 2), "drop_pp": round(d2 - d1, 2)}

    # 5d. Exact unweighted economics summary
    organ_bytes_by_latent = {}
    for lm in ("L0_VISIBLE", "L1_SHADOW_REV", "L2_EPIMASK_GATE", "L3_HOLO_VEIL", "L4_QUANT_PHASE_VEIL"):
        sample = next(c for c in s4_cells if c["latent"] == lm)
        organ_bytes_by_latent[lm] = sample["org_b"]
    anat_bytes = s4_cells[0]["anat_b"]
    geom_wires = {}
    for c in all_cells:
        geom_wires[c["geom"]] = c["wires"]

    # 6. Verification Gates (honest structural, parity, DRC, causal ablation & empirical separation gates)
    checks = {
        "four_checkpoints_present_and_complete": len(all_cells) == master["total_cells"] and len(all_cells) == 1800,
        "gpu_cpu_bit_exact_zero_mismatches": master["parity_mismatches"] == 0 and master["parity_audit_episodes"] == 4096,
        "vulkan_zero_validation_errors": master["vk_val_errors"] == 0,
        "all_cells_drc_valid": all(c["drc"] for c in all_cells),
        "phase_veil_requires_tubulina_bridge_on_h5": h5_l4_tub > h5_l0_all + 20.0 and h5_l4_cls < 1.0,
        "h2_aba_epimask_beats_visible": avg(fano_lat_hab[("L2_EPIMASK_GATE", "H2_ABA_FORGET")]) > avg(fano_lat_hab[("L0_VISIBLE", "H2_ABA_FORGET")]) + 4.0,
        "h3_occlusion_acyclic_epimask_lift_and_cyclic_reverberation": (h3_acyc_l2 > h3_acyc_l0 + 8.0) and (h3_fano_l0_ret > h3_acyc_l0 + 30.0),
        "holoveil_beats_visible_on_h1_noisy_25": avg(fano_lat_hab[("L3_HOLO_VEIL", "H1_NOISY_25")]) > avg(fano_lat_hab[("L0_VISIBLE", "H1_NOISY_25")]) + 5.0,
        "shadow_and_holoveil_beat_visible_on_h4_scribble": (
            avg(fano_lat_ret[("L1_SHADOW_REV", "H4_SCRIBBLE_BURST")]) > avg(fano_lat_ret[("L0_VISIBLE", "H4_SCRIBBLE_BURST")]) + 15.0
            and avg(fano_lat_ret[("L3_HOLO_VEIL", "H4_SCRIBBLE_BURST")]) > avg(fano_lat_ret[("L0_VISIBLE", "H4_SCRIBBLE_BURST")]) + 3.0
        ),
        "within_five_minute_wall_budget": master["wall_ms"] < 300_000,
        "six_ablations_all_causally_negative": len(master["ablations"]) == 6 and all(a["delta_ppm"] < 0 for a in master["ablations"]),
    }
    failed = [k for k, v in checks.items() if not v]

    analysis = {
        "HFM_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "checkpoints": ckpt_hashes,
        "economics_unweighted": {
            "shared_tw2_anatomy_bytes": anat_bytes,
            "organ_bytes_by_latent": organ_bytes_by_latent,
            "geom_wire_counts": dict(sorted(geom_wires.items())),
        },
        "geom_matched_crc_tub_mean_acc": {g: round(avg(v), 2) for g, v in sorted(geom_overall.items())},
        "geom_matched_msgs_per_ep": {g: round(sum(v)/len(v), 1) for g, v in sorted(geom_msgs.items())},
        "h3_acyclic_vs_cyclic_split": {
            "acyclic_L0_ret_pct": round(h3_acyc_l0, 2),
            "acyclic_L2_ret_pct": round(h3_acyc_l2, 2),
            "acyclic_L2_minus_L0_pp": round(h3_acyc_l2 - h3_acyc_l0, 2),
            "acyclic_L0_abstain_pct": round(h3_acyc_l0_abs, 2),
            "fano_L0_ret_pct": round(h3_fano_l0_ret, 2),
            "fano_L2_ret_pct": round(h3_fano_l2_ret, 2),
            "fano_L0_abstain_pct": round(h3_fano_l0_abs, 2),
        },
        "fano_topo_means": {k: round(v, 2) for k, v in sorted(fano_topo_means.items())},
        "fano_wire_kind_means": {str(k): round(v, 2) for k, v in sorted(wk_means.items())},
        "fano_timing_width_effect": {"fast_d1_w1": round(avg(fast_narrow), 2), "slow_d23_w2": round(avg(slow_wide), 2)},
        "fano_h5_delay_sensitivity": fano_h5_delay,
        "fano_latent_x_habitat_acc": {
            lm: {hb: round(avg(fano_lat_hab[(lm, hb)]), 2) for hb in ("H0_CLEAN_SYNC", "H1_NOISY_25", "H2_ABA_FORGET", "H3_MASKED_OCCLUSION", "H4_SCRIBBLE_BURST", "H5_PHASE_INTERF")}
            for lm in ("L0_VISIBLE", "L1_SHADOW_REV", "L2_EPIMASK_GATE", "L3_HOLO_VEIL", "L4_QUANT_PHASE_VEIL")
        },
        "fano_latent_x_habitat_ret": {
            lm: {hb: round(avg(fano_lat_ret[(lm, hb)]), 2) for hb in ("H0_CLEAN_SYNC", "H1_NOISY_25", "H2_ABA_FORGET", "H3_MASKED_OCCLUSION", "H4_SCRIBBLE_BURST", "H5_PHASE_INTERF")}
            for lm in ("L0_VISIBLE", "L1_SHADOW_REV", "L2_EPIMASK_GATE", "L3_HOLO_VEIL", "L4_QUANT_PHASE_VEIL")
        },
        "h5_phase_interaction": {"L4_over_TUB": round(h5_l4_tub, 2), "L4_over_classical": round(h5_l4_cls, 2), "L0_visible": round(h5_l0_all, 2)},
        "fano_habitat_winners": hab_winners,
    }

    ora_path = os.path.join(out_dir, "oracle_analysis.json")
    with open(ora_path, "w", encoding="utf-8") as f:
        json.dump(analysis, f, indent=2)
        f.write("\n")

    print(json.dumps(analysis, indent=2))
    print(f"HFM_ORACLE_OK={analysis['HFM_ORACLE_OK']} failed={failed}")
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
