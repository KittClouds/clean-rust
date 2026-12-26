#!/usr/bin/env python3
"""Independent Python 3 stdlib verifier & deep analyzer for heph-m3-credit-a001 (M3 Factorial)."""
import hashlib
import json
import os
import sys
from collections import defaultdict

CREDITS = [
    "C0_HARNESS_RESIDUAL",
    "C1_UNIFORM_GLOBAL",
    "C2_INT_ELIGIBILITY",
    "C3_CAUSAL_ANCESTRY",
    "C4_DYADIC_ELIGIBILITY",
    "C5_LOCAL_PERTURBATION",
    "C6_COOPERATIVE_ATTRIBUTION",
    "C7_CIRCULATING_HYBRID",
]
LATENTS = [
    "L0_VISIBLE",
    "L1_SHADOW_REV",
    "L2_EPIMASK_GATE",
    "L3_HOLO_VEIL",
    "L4_QUANT_PHASE_VEIL",
]
HABITATS = [
    "H0_CLEAN_MULTI_HOP",
    "H1_DELAYED_CREDIT",
    "H2_COOPERATIVE_XOR",
    "H3_ABA_RESP_SWITCH",
    "H4_CORRUPT_CREDIT_STRESS",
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
    return round(sum(xs) / len(xs), 2) if xs else 0.0


def main():
    out_dir = sys.argv[1]
    master = json.load(open(os.path.join(out_dir, "m3_master.json"), encoding="utf-8"))
    ckpts = [
        "ckpt_s1_chain_ring.json",
        "ckpt_s2_hub_serpent.json",
        "ckpt_s3_mesh_bus.json",
        "ckpt_s4_fano_pg22.json",
    ]
    all_cells = []
    ckpt_hashes = {}
    for name in ckpts:
        p = os.path.join(out_dir, name)
        sz, dig = sha256_file(p)
        d = json.load(open(p, encoding="utf-8"))
        ckpt_hashes[name] = {"bytes": sz, "sha256": dig, "cells": len(d["cells"]), "episodes": d["episodes_total"]}
        for c in d["cells"]:
            c["stage"] = d["stage"]
            all_cells.append(c)

    # 1. Credit x Habitat mean accuracy (%) across ALL 11 geometries & 5 latents
    cred_hab = {}
    for ck in CREDITS:
        cred_hab[ck] = {}
        for hb in HABITATS:
            vals = [c["acc_ppm"] / 10000.0 for c in all_cells if c["credit"] == ck and c["hab"] == hb]
            cred_hab[ck][hb] = avg(vals)

    # 2. Credit x Geometry mean accuracy (%) across all habitats & latents
    geoms = sorted({c["geom"] for c in all_cells})
    cred_geom = {}
    for ck in CREDITS:
        cred_geom[ck] = {}
        for gm in geoms:
            vals = [c["acc_ppm"] / 10000.0 for c in all_cells if c["credit"] == ck and c["geom"] == gm]
            cred_geom[ck][gm] = avg(vals)

    # 3. Hypothesis 1 check: Sparse Serpent with acquired credit vs Dense Network with prescribed/uniform credit
    serp_best_acq = max(
        ((ck, avg([c["acc_ppm"]/10000.0 for c in all_cells if c["geom"] == "G_SERPENT_7" and c["credit"] == ck])) for ck in CREDITS if ck not in ("C0_HARNESS_RESIDUAL", "C1_UNIFORM_GLOBAL")),
        key=lambda x: x[1],
    )
    bus_c1 = avg([c["acc_ppm"]/10000.0 for c in all_cells if c["geom"] == "G_BUS_K7" and c["credit"] == "C1_UNIFORM_GLOBAL"])
    bus_c0 = avg([c["acc_ppm"]/10000.0 for c in all_cells if c["geom"] == "G_BUS_K7" and c["credit"] == "C0_HARNESS_RESIDUAL"])
    fano28_c1 = avg([c["acc_ppm"]/10000.0 for c in all_cells if c["geom"] == "FANO_BIDIR_28" and c["credit"] == "C1_UNIFORM_GLOBAL"])

    # 4. Hypothesis 2 check: H1_DELAYED_CREDIT — C3 (wire ancestry), C4 (dyadic), C7 (hybrid) vs C1 (uniform)
    h1_c1 = cred_hab["C1_UNIFORM_GLOBAL"]["H1_DELAYED_CREDIT"]
    h1_c3 = cred_hab["C3_CAUSAL_ANCESTRY"]["H1_DELAYED_CREDIT"]
    h1_c4 = cred_hab["C4_DYADIC_ELIGIBILITY"]["H1_DELAYED_CREDIT"]
    h1_c7 = cred_hab["C7_CIRCULATING_HYBRID"]["H1_DELAYED_CREDIT"]

    # 5. Hypothesis 3 check: H2_COOPERATIVE_XOR — cooperative synergy discovered by C6 & C7 vs C1/C2/C5
    coop_by_credit = {
        ck: avg([c["coop"] for c in all_cells if c["credit"] == ck and c["hab"] == "H2_COOPERATIVE_XOR"])
        for ck in CREDITS
    }
    h2_c6 = cred_hab["C6_COOPERATIVE_ATTRIBUTION"]["H2_COOPERATIVE_XOR"]
    h2_c7 = cred_hab["C7_CIRCULATING_HYBRID"]["H2_COOPERATIVE_XOR"]
    h2_c1 = cred_hab["C1_UNIFORM_GLOBAL"]["H2_COOPERATIVE_XOR"]

    # 6. Hypothesis 4 check: Latent specialization on H4_CORRUPT_CREDIT_STRESS & C5 probe cost on L1
    lat_h4_acc = {
        lm: avg([c["acc_ppm"]/10000.0 for c in all_cells if c["latent"] == lm and c["hab"] == "H4_CORRUPT_CREDIT_STRESS"])
        for lm in LATENTS
    }
    lat_h4_tub = {
        lm: avg([c["acc_ppm"]/10000.0 for c in all_cells if c["latent"] == lm and c["hab"] == "H4_CORRUPT_CREDIT_STRESS" and c["wk"] == 4])
        for lm in LATENTS
    }
    lat_h4_cls = {
        lm: avg([c["acc_ppm"]/10000.0 for c in all_cells if c["latent"] == lm and c["hab"] == "H4_CORRUPT_CREDIT_STRESS" and c["wk"] == 1])
        for lm in LATENTS
    }
    c5_ops_l1 = avg([c["cops_ep"] for c in all_cells if c["credit"] == "C5_LOCAL_PERTURBATION" and c["latent"] == "L1_SHADOW_REV"])
    c5_ops_l0 = avg([c["cops_ep"] for c in all_cells if c["credit"] == "C5_LOCAL_PERTURBATION" and c["latent"] == "L0_VISIBLE"])

    # 7. Hypothesis 5 check: H3_ABA_RESP_SWITCH — Organ A responsibility drops in B and recovers in Return-A!
    aba_by_latent = {}
    for lm in LATENTS:
        sub = [c for c in all_cells if c["hab"] == "H3_ABA_RESP_SWITCH" and c["latent"] == lm and c["credit"] in ("C3_CAUSAL_ANCESTRY", "C4_DYADIC_ELIGIBILITY", "C6_COOPERATIVE_ATTRIBUTION", "C7_CIRCULATING_HYBRID")]
        aba_by_latent[lm] = {
            "reg_a": avg([c["ra"] for c in sub]),
            "reg_b": avg([c["rb"] for c in sub]),
            "ret_a": avg([c["rc"] for c in sub]),
            "acc_pct": avg([c["acc_ppm"]/10000.0 for c in sub]),
            "post_pct": avg([c["post_ppm"]/10000.0 for c in sub]),
        }

    # 8. Nominal 440-condition uniqueness & completeness check
    nominal_440 = {(c["credit"], c["geom"], c["latent"]) for c in all_cells}

    # 9. Verification gates (structural + parity + genuine empirical separation)
    checks = {
        "nominal_440_conditions_all_covered": len(nominal_440) == 440,
        "four_checkpoints_4400_cells_complete": len(all_cells) == 4400 and master["total_cells"] == 4400,
        "gpu_cpu_bit_exact_zero_mismatches": master["parity_mismatches"] == 0 and master["parity_audit_episodes"] == 4096,
        "vulkan_zero_validation_errors": master["vk_val_errors"] == 0,
        "all_cells_drc_valid": all(c["drc"] for c in all_cells),
        "delayed_credit_beats_uniform": h1_c3 > h1_c1 + 20.0 and h1_c7 > h1_c1 + 20.0,
        "cooperative_xor_discovers_synergy": coop_by_credit["C6_COOPERATIVE_ATTRIBUTION"] > 5.0 and coop_by_credit["C7_CIRCULATING_HYBRID"] > 5.0 and coop_by_credit["C1_UNIFORM_GLOBAL"] == 0.0,
        "l1_shadow_halves_c5_probe_ops": c5_ops_l1 < c5_ops_l0 * 0.6,
        "l4_phase_decoheres_on_classical_wire": lat_h4_cls["L4_QUANT_PHASE_VEIL"] == 0.0 and lat_h4_tub["L4_QUANT_PHASE_VEIL"] > 20.0,
        "organ_a_drops_in_b_and_recovers_in_return_a": aba_by_latent["L2_EPIMASK_GATE"]["reg_a"] > aba_by_latent["L2_EPIMASK_GATE"]["reg_b"] and aba_by_latent["L2_EPIMASK_GATE"]["ret_a"] > aba_by_latent["L2_EPIMASK_GATE"]["reg_b"],
        "within_five_minute_wall_budget": master["wall_ms"] < 300_000,
    }
    failed = [k for k, v in checks.items() if not v]

    analysis = {
        "M3_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "checkpoints": ckpt_hashes,
        "credit_x_habitat_acc_pct": cred_hab,
        "credit_x_geom_acc_pct": cred_geom,
        "h1_serpent_vs_dense": {
            "serpent_best_acquired": {"credit": serp_best_acq[0], "acc_pct": serp_best_acq[1]},
            "bus_k7_C1_uniform": bus_c1,
            "bus_k7_C0_harness": bus_c0,
            "fano28_C1_uniform": fano28_c1,
        },
        "h2_delayed_credit_summary": {"C1": h1_c1, "C3_ancestry": h1_c3, "C4_dyadic": h1_c4, "C7_hybrid": h1_c7},
        "h3_coop_synergy_by_credit": coop_by_credit,
        "h3_coop_acc": {"C1": h2_c1, "C6": h2_c6, "C7": h2_c7},
        "h4_latent_specialization": {
            "acc_all": lat_h4_acc,
            "acc_tub": lat_h4_tub,
            "acc_crc": lat_h4_cls,
            "c5_ops_l1_shadow": c5_ops_l1,
            "c5_ops_l0_visible": c5_ops_l0,
        },
        "h5_aba_responsibility_by_latent": aba_by_latent,
    }
    with open(os.path.join(out_dir, "m3_oracle_analysis.json"), "w", encoding="utf-8") as f:
        json.dump(analysis, f, indent=2)
        f.write("\n")
    print(json.dumps(analysis, indent=2))
    print(f"M3_ORACLE_OK={analysis['M3_ORACLE_OK']} failed={failed}")
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
