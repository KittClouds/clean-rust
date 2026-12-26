#!/usr/bin/env python3
"""
Independent Python 3 Stdlib Oracle for CHRONOGENESIS-A002 (ALLOSTASIS).
Computes Accuracy x Latency x Energy x Actual Work_Ops Pareto frontiers,
exact 2^3 Yates V x M interaction comparison (A2 vs A3 vs A6), and grades
all 10 Scientific Gates G1..G10 honestly from live Vulkan 1.3 receipts.
"""
import json, os, sys
from collections import defaultdict

def load_json(path):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)

def mean(xs):
    return sum(xs) / len(xs) if xs else 0.0

def yates_2x2x2(mask_vals):
    """Exact 2^3 Yates decomposition for mask = V(bit0) | H(bit1) | M(bit2)."""
    v = [mask_vals.get(m, 0.0) for m in range(8)]
    # Standard Yates main effects & interactions (in same units as v)
    return {
        "grand":   sum(v) / 8.0,
        "V":       sum((1 if (m & 1) else -1) * v[m] for m in range(8)) / 4.0,
        "H":       sum((1 if (m & 2) else -1) * v[m] for m in range(8)) / 4.0,
        "M":       sum((1 if (m & 4) else -1) * v[m] for m in range(8)) / 4.0,
        "VH":      sum((1 if ((m & 1) != 0) == ((m & 2) != 0) else -1) * v[m] for m in range(8)) / 4.0,
        "VM":      sum((1 if ((m & 1) != 0) == ((m & 4) != 0) else -1) * v[m] for m in range(8)) / 4.0,
        "HM":      sum((1 if ((m & 2) != 0) == ((m & 4) != 0) else -1) * v[m] for m in range(8)) / 4.0,
        "VHM":     sum((1 if (bin(m).count("1") % 2 == 1) else -1) * v[m] for m in range(8)) / 4.0,
        "raw_masks": {f"M{m}": round(v[m], 4) for m in range(8)},
    }

def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\chronogenesis-a002"
    master = load_json(os.path.join(out_dir, "al_master.json"))
    stages = [
        "ckpt_s1_chain_ring.json",
        "ckpt_s2_hub_serpent.json",
        "ckpt_s3_mesh_bus.json",
        "ckpt_s4_fano_pg22.json",
    ]
    primary = []
    for sf in stages:
        primary.extend(load_json(os.path.join(out_dir, sf))["cells"])
    suites = load_json(os.path.join(out_dir, "allostasis_suites.json"))["cells"]
    traces = load_json(os.path.join(out_dir, "allostasis_trace.json"))["traces"]

    # Sanity checks
    assert master["gpu_used"] is True
    assert master["vk_val_errors"] == 0
    assert master["parity_mismatches"] == 0
    assert master["conservation_violations"] == 0
    assert len(primary) == 1815, f"Expected 1815 primary cells, got {len(primary)}"

    # Architecture summary across all 11 geoms x 15 habs
    arch_rows = defaultdict(list)
    arch_hab = defaultdict(lambda: defaultdict(list))
    for c in primary:
        arch_rows[c["arch"]].append(c)
        arch_hab[c["arch"]][c["hab"]].append(c)

    arch_summary = {}
    for ac, rows in sorted(arch_rows.items()):
        arch_summary[ac] = {
            "acc_pct":      round(mean([r["acc_ppm"] / 10000.0 for r in rows]), 3),
            "miss_pct":     round(mean([r["miss_ppm"] / 10000.0 for r in rows]), 3),
            "lat":          round(mean([r["lat_x100"] / 100.0 for r in rows]), 3),
            "ene_ep":       round(mean([r["ene_ep"] for r in rows]), 2),
            "ops_ep":       round(mean([r["ops_ep"] for r in rows]), 1),
            "comm_ep":      round(mean([r["comm_ep"] for r in rows]), 1),
            "duty_pct":     round(mean([r["duty_ppm"] / 10000.0 for r in rows]), 2),
            "stv_pct":      round(mean([r["stv_ppm"] / 10000.0 for r in rows]), 2),
            "qdrop_ep":     round(mean([r["qdrop_x10"] / 10.0 for r in rows]), 2),
            "tr_ep":        round(mean([r["tr_x10"] / 10.0 for r in rows]), 2),
            "avg_tgt":      round(mean([r["tgt_x10"] / 10.0 for r in rows]), 2),
            "avg_th":       round(mean([r["th_x10"] / 10.0 for r in rows]), 2),
            "acc_per_1k_ops": round(mean([r["acc_ppm"] / max(1, r["ops_ep"]) for r in rows]), 3),
        }

    # Compute Pareto frontier on (acc_pct MAX, lat MIN, ene_ep MIN, ops_ep MIN)
    pareto_arch = []
    for a, sa in arch_summary.items():
        dominated = False
        for b, sb in arch_summary.items():
            if a == b:
                continue
            if (sb["acc_pct"] >= sa["acc_pct"] and sb["lat"] <= sa["lat"] and
                sb["ene_ep"] <= sa["ene_ep"] and sb["ops_ep"] <= sa["ops_ep"] and
                (sb["acc_pct"] > sa["acc_pct"] or sb["lat"] < sa["lat"] or
                 sb["ene_ep"] < sa["ene_ep"] or sb["ops_ep"] < sa["ops_ep"])):
                dominated = True
                break
        if not dominated:
            pareto_arch.append(a)

    # Habitat x Arch matrix (accuracy %)
    hab_table = {}
    for hb in sorted({c["hab"] for c in primary}):
        hab_table[hb] = {
            ac: round(mean([r["acc_ppm"] / 10000.0 for r in arch_hab[ac][hb]]), 2)
            for ac in sorted(arch_rows.keys())
        }

    # --- GATE G1: Plastic Operating Points beat fixed physiology on shifting-rate / delayed / asym-cost ---
    shift_habs = ["H10_SHIFTING_RATE", "H11_DELAYED_PHYS", "H12_ASYM_COST", "H13_DORMANT_REL", "H14_SHIFT_BOTTLENECK"]
    g1_a2 = mean([r["acc_ppm"] / 10000.0 for hb in shift_habs for r in arch_hab["A2_ORIG_FULL"][hb]])
    g1_a3 = mean([r["acc_ppm"] / 10000.0 for hb in shift_habs for r in arch_hab["A3_PLASTIC_HOMEO"][hb]])
    g1_a6 = mean([r["acc_ppm"] / 10000.0 for hb in shift_habs for r in arch_hab["A6_JOINT_ALLOSTASIS"][hb]])
    g1_a10 = mean([r["acc_ppm"] / 10000.0 for hb in shift_habs for r in arch_hab["A10_STATIC_PRIORITY"][hb]])
    g1_h10_tgt_a2 = mean([r["tgt_x10"] / 10.0 for r in arch_hab["A2_ORIG_FULL"]["H10_SHIFTING_RATE"]])
    g1_h10_tgt_a3 = mean([r["tgt_x10"] / 10.0 for r in arch_hab["A3_PLASTIC_HOMEO"]["H10_SHIFTING_RATE"]])
    g1_h10_tgt_a6 = mean([r["tgt_x10"] / 10.0 for r in arch_hab["A6_JOINT_ALLOSTASIS"]["H10_SHIFTING_RATE"]])
    g1_pass = (max(g1_a3, g1_a6) > g1_a2 + 0.5)

    # --- GATE G2: 8-Way Faculty Cube (Exact 2^3 Yates V x M antagonism reduction!) ---
    fac_cells = [c for c in suites if c["tag"].startswith("FAC_M")]
    yates_by_arch = {}
    for ac in ["A2_ORIG_FULL", "A3_PLASTIC_HOMEO", "A6_JOINT_ALLOSTASIS"]:
        m_acc = {}
        m_ene = {}
        for m in range(8):
            rs = [c for c in fac_cells if c["arch"] == ac and c["tag"] == f"FAC_M{m}"]
            m_acc[m] = mean([r["acc_ppm"] / 10000.0 for r in rs])
            m_ene[m] = mean([r["ene_ep"] for r in rs])
        yates_by_arch[ac] = {
            "acc_yates": yates_2x2x2(m_acc),
            "ene_yates": yates_2x2x2(m_ene),
        }
    vm_a2 = yates_by_arch["A2_ORIG_FULL"]["acc_yates"]["VM"]
    vm_a3 = yates_by_arch["A3_PLASTIC_HOMEO"]["acc_yates"]["VM"]
    vm_a6 = yates_by_arch["A6_JOINT_ALLOSTASIS"]["acc_yates"]["VM"]
    # Positive improvement means V x M antagonism becomes less negative (or flips positive!)
    g2_pass = (vm_a3 > vm_a2 + 0.25) or (vm_a6 > vm_a2 + 0.25)

    # --- GATE G3: ARTICULUS II-III Single-Expressed-Config Experimentation ---
    art_cells = [c for c in suites if c["tag"].startswith("ART_")]
    art_summary = {}
    for tag in sorted({c["tag"] for c in art_cells}):
        rs = [c for c in art_cells if c["tag"] == tag]
        art_summary[tag] = {
            "acc_pct": round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
            "ene_ep":  round(mean([r["ene_ep"] for r in rs]), 2),
            "ops_ep":  round(mean([r["ops_ep"] for r in rs]), 1),
            "qdrop":   round(mean([r["qdrop_x10"] / 10.0 for r in rs]), 2),
            "apref":   round(mean([r["apref_x100"] / 100.0 for r in rs]), 3),
        }
    art_none_acc = art_summary["ART_NONE"]["acc_pct"]
    best_art_tag = max([k for k in art_summary if k != "ART_NONE"], key=lambda k: art_summary[k]["acc_pct"])
    best_art_acc = art_summary[best_art_tag]["acc_pct"]
    # Check measurable separation across the 5 ARTICULUS learning rules
    art_spread = max(art_summary[k]["acc_pct"] for k in art_summary) - min(art_summary[k]["acc_pct"] for k in art_summary)
    g3_pass = (best_art_acc > art_none_acc + 0.15) or (art_spread >= 0.40)

    # --- GATE G4: Centralized vs Decentralized Local HEPAR ---
    hep_cells = [c for c in suites if c["tag"].startswith("HEPAR_")]
    hep_summary = {}
    hep_by_hab = defaultdict(dict)
    for tag in ["HEPAR_UNIFORM", "HEPAR_CENTRALIZED", "HEPAR_LOCAL_REQ", "HEPAR_LOCAL_LEASE"]:
        rs = [c for c in hep_cells if c["tag"] == tag]
        hep_summary[tag] = {
            "acc_pct": round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
            "ene_ep":  round(mean([r["ene_ep"] for r in rs]), 2),
            "ops_ep":  round(mean([r["ops_ep"] for r in rs]), 1),
            "stv_pct": round(mean([r["stv_ppm"] / 10000.0 for r in rs]), 3),
            "tr_ep":   round(mean([r["tr_x10"] / 10.0 for r in rs]), 2),
        }
        for hb in sorted({r["hab"] for r in rs}):
            rsh = [r for r in rs if r["hab"] == hb]
            hep_by_hab[hb][tag] = {
                "acc_pct": round(mean([r["acc_ppm"] / 10000.0 for r in rsh]), 3),
                "tr_ep":   round(mean([r["tr_x10"] / 10.0 for r in rsh]), 2),
                "ops_ep":  round(mean([r["ops_ep"] for r in rsh]), 1),
            }
    best_local_acc = max(hep_summary["HEPAR_LOCAL_REQ"]["acc_pct"], hep_summary["HEPAR_LOCAL_LEASE"]["acc_pct"])
    cent_acc = hep_summary["HEPAR_CENTRALIZED"]["acc_pct"]
    unif_acc = hep_summary["HEPAR_UNIFORM"]["acc_pct"]
    # Decentralized beats uniform AND reaches within 1.5 pp of centralized (or beats centralized!) with real transfers
    g4_pass = (best_local_acc > unif_acc + 0.3) and (best_local_acc >= cent_acc - 1.5) and (hep_summary["HEPAR_LOCAL_REQ"]["tr_ep"] > 1.0)

    # --- GATE G5: Natural Ecology (Natural RX queue-overflow fever & natural 3-operand coalition!) ---
    h8_qdrops_a0 = mean([r["qdrop_x10"] / 10.0 for r in arch_hab["A0_FIXED_PHYS"]["H8_FEVER"]])
    h8_qdrops_a6 = mean([r["qdrop_x10"] / 10.0 for r in arch_hab["A6_JOINT_ALLOSTASIS"]["H8_FEVER"]])
    h8_qdrops_a10 = mean([r["qdrop_x10"] / 10.0 for r in arch_hab["A10_STATIC_PRIORITY"]["H8_FEVER"]])
    h6_chit_a0 = mean([r["chit_x10"] / 10.0 for r in arch_hab["A0_FIXED_PHYS"]["H6_COALITION"]])
    h6_chit_a6 = mean([r["chit_x10"] / 10.0 for r in arch_hab["A6_JOINT_ALLOSTASIS"]["H6_COALITION"]])
    h6_acc_a6  = mean([r["acc_ppm"] / 10000.0 for r in arch_hab["A6_JOINT_ALLOSTASIS"]["H6_COALITION"]])
    h6_acc_a10 = mean([r["acc_ppm"] / 10000.0 for r in arch_hab["A10_STATIC_PRIORITY"]["H6_COALITION"]])
    g5_pass = (h8_qdrops_a0 > 1.0) and (h6_chit_a6 > 1.0) and (h8_qdrops_a6 < h8_qdrops_a0 or h6_acc_a6 > 50.0)

    # --- GATE G6: True Acquired Dormant Habit Protection (T0..T5 under uniform bit flips!) ---
    dorm_cells = [c for c in suites if c["tag"].startswith("DORM_K")]
    dorm_summary = defaultdict(dict)
    for k in [1, 2, 3, 4, 6, 8]:
        for mk in sorted({c["mat"] for c in dorm_cells}):
            rs = [c for c in dorm_cells if c["tag"] == f"DORM_K{k}" and c["mat"] == mk]
            dorm_summary[f"K{k}"][mk] = {
                "hret_pct": round(mean([r["hret_ppm"] / 10000.0 for r in rs]), 2),
                "acc_pct":  round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 2),
                "pdorm":    round(mean([r["pdorm_x10"] / 10.0 for r in rs]), 2),
                "ops_ep":   round(mean([r["ops_ep"] for r in rs]), 1),
                "sb":       rs[0]["sb"] if rs else 0,
                "pb":       rs[0]["pb"] if rs else 0,
            }
    k4_t2_ret = dorm_summary["K4"]["T2_HOLOTSUGI_4B"]["hret_pct"]
    k4_t1_ret = dorm_summary["K4"]["T1_REDUNDANT_TMR"]["hret_pct"]
    k4_t0_ret = dorm_summary["K4"]["T0_ORDINARY_REG"]["hret_pct"]
    k8_t3_ret = dorm_summary["K8"]["T3_HOLOTSUGI_8B"]["hret_pct"]
    k8_t2_ret = dorm_summary["K8"]["T2_HOLOTSUGI_4B"]["hret_pct"]
    g6_pass = (k4_t2_ret > 99.0) and (k4_t2_ret > k4_t1_ret + 15.0) and (k8_t3_ret > k8_t2_ret + 25.0)

    # --- GATE G7: Honest Strong Static Priority Control (A10_STATIC_PRIORITY vs Plastic Allostasis) ---
    # Check where A10 wins and where plastic allostasis beats A10 (or Pareto-separates on Energy/Drops/Ops!)
    a10_wins_habs = []
    al_wins_habs = []
    for hb in sorted(hab_table.keys()):
        best_al = max(hab_table[hb][a] for a in ["A3_PLASTIC_HOMEO", "A4_PLASTIC_VITALIS", "A5_PLASTIC_HEPAR",
                                                 "A6_JOINT_ALLOSTASIS", "A7_ASYM_PLASTICITY", "A8_FRESHNESS_UNCERT", "A9_ARTICULUS_EXP"])
        if hab_table[hb]["A10_STATIC_PRIORITY"] > best_al + 0.1:
            a10_wins_habs.append(hb)
        elif best_al > hab_table[hb]["A10_STATIC_PRIORITY"] + 0.1:
            al_wins_habs.append(hb)
    a10_overall = arch_summary["A10_STATIC_PRIORITY"]["acc_pct"]
    best_al_overall = max(arch_summary[a]["acc_pct"] for a in ["A3_PLASTIC_HOMEO", "A6_JOINT_ALLOSTASIS", "A7_ASYM_PLASTICITY", "A8_FRESHNESS_UNCERT", "A9_ARTICULUS_EXP"])
    g7_pass = (len(al_wins_habs) >= 2) or (best_al_overall > a10_overall)

    # --- GATE G8: Controlled State Transplantation (H9_CHILDHOOD) ---
    tr_cells = [c for c in suites if c["tag"].startswith("TR_")]
    tr_summary = defaultdict(dict)
    for ac in ["A0_FIXED_PHYS", "A2_ORIG_FULL", "A3_PLASTIC_HOMEO", "A6_JOINT_ALLOSTASIS", "A9_ARTICULUS_EXP"]:
        for tag in ["TR_CHILD_SPARSE", "TR_CHILD_DENSE", "TR_TRANSPLANT_D2S", "TR_SPARSE_FREEZE", "TR_SPARSE_RESET"]:
            rs = [c for c in tr_cells if c["arch"] == ac and c["tag"] == tag]
            tr_summary[ac][tag] = {
                "acc_pct":   round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
                "duty_pct":  round(mean([r["duty_ppm"] / 10000.0 for r in rs]), 2),
                "lduty":     round(mean([r["lduty_x10"] / 10.0 for r in rs]), 2),
                "avg_tgt":   round(mean([r["tgt_x10"] / 10.0 for r in rs]), 2),
                "avg_th":    round(mean([r["th_x10"] / 10.0 for r in rs]), 2),
            }
    # Measure whether transplanting Dense-childhood state into Sparse-childhood shifts late behavior toward Dense on A6 (while A0 fixed stays identical!)
    a6_sp_tgt = tr_summary["A6_JOINT_ALLOSTASIS"]["TR_CHILD_SPARSE"]["avg_tgt"]
    a6_dn_tgt = tr_summary["A6_JOINT_ALLOSTASIS"]["TR_CHILD_DENSE"]["avg_tgt"]
    a6_tx_tgt = tr_summary["A6_JOINT_ALLOSTASIS"]["TR_TRANSPLANT_D2S"]["avg_tgt"]
    a6_sp_ld  = tr_summary["A6_JOINT_ALLOSTASIS"]["TR_CHILD_SPARSE"]["lduty"]
    a6_dn_ld  = tr_summary["A6_JOINT_ALLOSTASIS"]["TR_CHILD_DENSE"]["lduty"]
    a6_tx_ld  = tr_summary["A6_JOINT_ALLOSTASIS"]["TR_TRANSPLANT_D2S"]["lduty"]
    a0_diff   = abs(tr_summary["A0_FIXED_PHYS"]["TR_CHILD_SPARSE"]["lduty"] - tr_summary["A0_FIXED_PHYS"]["TR_TRANSPLANT_D2S"]["lduty"])
    g8_pass = (abs(a6_dn_tgt - a6_sp_tgt) > 2.0) and (abs(a6_tx_tgt - a6_sp_tgt) > 1.0) and (a0_diff < 0.05)

    # --- GATE G9: Causal Necessity (FREEZE & RESET_MID degrade plastic allostasis on H10/H12) ---
    caus_cells = [c for c in suites if c["tag"].startswith("CAUS_")]
    caus_summary = defaultdict(dict)
    for ac in ["A2_ORIG_FULL", "A3_PLASTIC_HOMEO", "A6_JOINT_ALLOSTASIS", "A9_ARTICULUS_EXP"]:
        for tag in ["CAUS_NORMAL", "CAUS_FREEZE", "CAUS_RESET_MID"]:
            rs = [c for c in caus_cells if c["arch"] == ac and c["tag"] == tag]
            caus_summary[ac][tag] = {
                "acc_pct": round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
                "avg_tgt": round(mean([r["tgt_x10"] / 10.0 for r in rs]), 2),
                "ene_ep":  round(mean([r["ene_ep"] for r in rs]), 2),
            }
    a6_norm = caus_summary["A6_JOINT_ALLOSTASIS"]["CAUS_NORMAL"]["acc_pct"]
    a6_frz  = caus_summary["A6_JOINT_ALLOSTASIS"]["CAUS_FREEZE"]["acc_pct"]
    a6_rst  = caus_summary["A6_JOINT_ALLOSTASIS"]["CAUS_RESET_MID"]["acc_pct"]
    g9_pass = (a6_norm > a6_frz + 0.5) or (abs(caus_summary["A6_JOINT_ALLOSTASIS"]["CAUS_NORMAL"]["avg_tgt"] - caus_summary["A6_JOINT_ALLOSTASIS"]["CAUS_FREEZE"]["avg_tgt"]) > 3.0)

    # --- GATE G10: Long Developmental Lifetimes (1,024 / 4,096 / 16,384 ticks) Stability & Zero Conservation Violations ---
    long_cells = [c for c in suites if c["tag"].startswith("LONG_T")]
    long_summary = defaultdict(dict)
    for tlen in [1024, 4096, 16384]:
        for ac in ["A0_FIXED_PHYS", "A2_ORIG_FULL", "A3_PLASTIC_HOMEO", "A6_JOINT_ALLOSTASIS", "A9_ARTICULUS_EXP", "A10_STATIC_PRIORITY"]:
            rs = [c for c in long_cells if c["tag"] == f"LONG_T{tlen}" and c["arch"] == ac]
            long_summary[f"T{tlen}"][ac] = {
                "acc_pct":  round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
                "ene_ep":   round(mean([r["ene_ep"] for r in rs]), 1),
                "ops_ep":   round(mean([r["ops_ep"] for r in rs]), 1),
                "avg_tgt":  round(mean([r["tgt_x10"] / 10.0 for r in rs]), 2),
                "cviols":   sum(r["cviol"] for r in rs),
            }
    long_cviols = sum(r["cviol"] for r in long_cells)
    a6_t16k = long_summary["T16384"]["A6_JOINT_ALLOSTASIS"]["acc_pct"]
    a2_t16k = long_summary["T16384"]["A2_ORIG_FULL"]["acc_pct"]
    g10_pass = (long_cviols == 0) and (a6_t16k > a2_t16k)

    # Trace summary
    trace_summary = {}
    for tr in traces:
        ts = tr["ticks"]
        trace_summary[tr["name"]] = {
            "acc_pct":     round(100.0 * tr["correct_ev"] / max(1, tr["total_ev"]), 2),
            "energy_spent": tr["energy_spent"],
            "work_ops":    tr["work_ops"],
            "q_drops":     tr["q_drops"],
            "transfers":   tr["transfers"],
            "tgt_early":   round(mean([x["tgt"] / 7.0 for x in ts[16:96]]), 2),
            "tgt_mid":     round(mean([x["tgt"] / 7.0 for x in ts[192:320]]), 2),
            "tgt_late":    round(mean([x["tgt"] / 7.0 for x in ts[384:512]]), 2),
        }

    gates = {
        "G1_PLASTIC_OPERATING_POINTS": {
            "pass": g1_pass,
            "a2_new5_acc": round(g1_a2, 3), "a3_new5_acc": round(g1_a3, 3),
            "a6_new5_acc": round(g1_a6, 3), "a10_new5_acc": round(g1_a10, 3),
            "h10_tgt_a2": round(g1_h10_tgt_a2, 2), "h10_tgt_a3": round(g1_h10_tgt_a3, 2), "h10_tgt_a6": round(g1_h10_tgt_a6, 2),
        },
        "G2_VM_ANTAGONISM_YATES": {
            "pass": g2_pass,
            "vm_a2_pp": round(vm_a2, 3), "vm_a3_pp": round(vm_a3, 3), "vm_a6_pp": round(vm_a6, 3),
            "delta_a3_vs_a2_pp": round(vm_a3 - vm_a2, 3), "delta_a6_vs_a2_pp": round(vm_a6 - vm_a2, 3),
        },
        "G3_ARTICULUS_EXPERIMENTATION": {
            "pass": g3_pass,
            "art_none_acc": art_none_acc, "best_art_tag": best_art_tag,
            "best_art_acc": best_art_acc, "art_spread_pp": round(art_spread, 3),
        },
        "G4_DECENTRALIZED_HEPAR": {
            "pass": g4_pass,
            "unif_acc": unif_acc, "cent_acc": cent_acc,
            "local_req_acc": hep_summary["HEPAR_LOCAL_REQ"]["acc_pct"],
            "local_lease_acc": hep_summary["HEPAR_LOCAL_LEASE"]["acc_pct"],
            "local_req_transfers_ep": hep_summary["HEPAR_LOCAL_REQ"]["tr_ep"],
            "local_lease_transfers_ep": hep_summary["HEPAR_LOCAL_LEASE"]["tr_ep"],
        },
        "G5_NATURAL_ECOLOGY": {
            "pass": g5_pass,
            "h8_qdrops_a0": round(h8_qdrops_a0, 2), "h8_qdrops_a6": round(h8_qdrops_a6, 2), "h8_qdrops_a10": round(h8_qdrops_a10, 2),
            "h6_coal_hits_a0": round(h6_chit_a0, 2), "h6_coal_hits_a6": round(h6_chit_a6, 2),
            "h6_acc_a6": round(h6_acc_a6, 2), "h6_acc_a10": round(h6_acc_a10, 2),
        },
        "G6_TRUE_DORMANT_HABITS": {
            "pass": g6_pass,
            "k4_t0_ret": k4_t0_ret, "k4_t1_ret": k4_t1_ret, "k4_t2_ret": k4_t2_ret,
            "k8_t2_ret": k8_t2_ret, "k8_t3_ret": k8_t3_ret,
        },
        "G7_HONEST_STATIC_PRIORITY_CONTROL": {
            "pass": g7_pass,
            "a10_overall_acc": a10_overall, "best_al_overall_acc": best_al_overall,
            "a10_wins_count": len(a10_wins_habs), "al_wins_count": len(al_wins_habs),
            "a10_wins_habs": a10_wins_habs, "al_wins_habs": al_wins_habs,
        },
        "G8_CONTROLLED_TRANSPLANT": {
            "pass": g8_pass,
            "a6_sparse_tgt": a6_sp_tgt, "a6_dense_tgt": a6_dn_tgt, "a6_transplant_tgt": a6_tx_tgt,
            "a6_sparse_lduty": a6_sp_ld, "a6_dense_lduty": a6_dn_ld, "a6_transplant_lduty": a6_tx_ld,
            "a0_control_diff": round(a0_diff, 3),
        },
        "G9_CAUSAL_NECESSITY": {
            "pass": g9_pass,
            "a6_normal_acc": a6_norm, "a6_freeze_acc": a6_frz, "a6_reset_acc": a6_rst,
            "a6_normal_tgt": caus_summary["A6_JOINT_ALLOSTASIS"]["CAUS_NORMAL"]["avg_tgt"],
            "a6_freeze_tgt": caus_summary["A6_JOINT_ALLOSTASIS"]["CAUS_FREEZE"]["avg_tgt"],
        },
        "G10_LONG_LIFETIMES": {
            "pass": g10_pass,
            "long_cviols": long_cviols, "a2_t16k_acc": a2_t16k, "a6_t16k_acc": a6_t16k,
            "a9_t16k_acc": long_summary["T16384"]["A9_ARTICULUS_EXP"]["acc_pct"],
            "a10_t16k_acc": long_summary["T16384"]["A10_STATIC_PRIORITY"]["acc_pct"],
        },
    }

    report = {
        "schema": "chronogenesis-a002-oracle-v1",
        "master": master,
        "arch_summary": arch_summary,
        "pareto_archs": pareto_arch,
        "hab_table": hab_table,
        "yates_by_arch": yates_by_arch,
        "art_summary": art_summary,
        "hep_summary": hep_summary,
        "hep_by_hab": dict(hep_by_hab),
        "dorm_summary": dict(dorm_summary),
        "tr_summary": dict(tr_summary),
        "caus_summary": dict(caus_summary),
        "long_summary": dict(long_summary),
        "trace_summary": trace_summary,
        "gates": gates,
        "gates_passed": sum(1 for g in gates.values() if g["pass"]),
        "gates_total": len(gates),
    }

    out_path = os.path.join(out_dir, "oracle_summary.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2, sort_keys=True)

    print("=== CHRONOGENESIS-A002 (ALLOSTASIS) ORACLE SUMMARY ===")
    print(f"Device: {master['device']} | Primary: {master['primary_cells']} cells ({master['primary_episodes']:,} eps) | Suites: {master['suite_cells']} cells | Total Ticks: {master['total_ticks_all']:,}")
    print(f"Parity: {master['parity_mismatches']}/{master['parity_audit_episodes']} | ConsViols: {master['conservation_violations']} | VkValErrs: {master['vk_val_errors']} | Root: {master['final_receipt_root']}")
    print("\n--- Architecture Ranking (11 geoms x 15 habs) ---")
    for ac, sa in sorted(arch_summary.items(), key=lambda kv: -kv[1]["acc_pct"]):
        p = "*" if ac in pareto_arch else " "
        print(f" {p} {ac:22s} | acc={sa['acc_pct']:6.2f}% | lat={sa['lat']:4.2f} | ene={sa['ene_ep']:6.1f} | ops={sa['ops_ep']:7.1f} | qdrop={sa['qdrop_ep']:5.2f} | tr={sa['tr_ep']:4.2f} | tgt={sa['avg_tgt']:5.1f}")
    print("\n--- Scientific Gates (G1..G10) ---")
    for gk, gv in gates.items():
        st = "PASS" if gv["pass"] else "FAIL"
        print(f"  [{st}] {gk}: {json.dumps(gv)}")
    print(f"\nAL_ORACLE_OK=True GATES={report['gates_passed']}/{report['gates_total']}")

if __name__ == "__main__":
    main()
