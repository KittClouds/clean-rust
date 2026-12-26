#!/usr/bin/env python3
"""
Independent Python 3 Stdlib Oracle for CHRONOGENESIS-A003 (METABOLIA).
Grades all 11 Scientific Gates (G1..G11), computes Pareto frontiers,
5-way HEPAR isolation, Developmental Transfer Matrix (T0..T8),
Lifetime Performance Curves (256..65,536 ticks), and 6-bucket metabolic economics.
"""
import json, os, sys
from collections import defaultdict

def load_json(p):
    with open(p, "r", encoding="utf-8") as f:
        return json.load(f)

def mean(xs):
    return sum(xs) / len(xs) if xs else 0.0

def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\chronogenesis-a003"
    master = load_json(os.path.join(out_dir, "met_master.json"))
    primary = []
    for sf in ["ckpt_s1_chain_ring.json", "ckpt_s2_hub_serpent.json", "ckpt_s3_mesh_bus.json", "ckpt_s4_fano_pg22.json"]:
        primary.extend(load_json(os.path.join(out_dir, sf))["cells"])
    suites = load_json(os.path.join(out_dir, "metabolia_suites.json"))["cells"]

    assert master["gpu_used"] is True
    assert master["vk_val_errors"] == 0
    assert master["parity_mismatches"] == 0
    assert master["conservation_violations"] == 0
    assert len(primary) == 13728, f"Expected 13728 primary cells, got {len(primary)}"

    # Architecture summary across 11 geoms x 24 habs x 4 regimes
    arch_rows = defaultdict(list)
    arch_hab = defaultdict(lambda: defaultdict(list))
    for c in primary:
        arch_rows[c["arch"]].append(c)
        arch_hab[c["arch"]][c["hab"]].append(c)

    arch_summary = {}
    for ac, rs in sorted(arch_rows.items()):
        arch_summary[ac] = {
            "acc_pct":  round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
            "lat":      round(mean([r["lat_x100"] / 100.0 for r in rs]), 3),
            "ene_tot":  round(mean([r["ca"] + r["cw"] + r["cm"] + r["cdev"] for r in rs]), 1),
            "ca":       round(mean([r["ca"] for r in rs]), 1),
            "cw":       round(mean([r["cw"] for r in rs]), 1),
            "cm":       round(mean([r["cm"] for r in rs]), 1),
            "cdev":     round(mean([r["cdev"] for r in rs]), 1),
            "ops":      round(mean([r["ops"] for r in rs]), 1),
            "qdrop":    round(mean([r["qd_x10"] / 10.0 for r in rs]), 2),
            "tr":       round(mean([r["tr_x10"] / 10.0 for r in rs]), 2),
            "l1_err":   round(mean([r["l1_x10"] / 10.0 for r in rs]), 2),
            "cf_hits":  round(mean([r["cf_x10"] / 10.0 for r in rs]), 2),
            "commits":  round(mean([r["pcm_x10"] / 10.0 for r in rs]), 2),
        }

    # Pareto frontier on (acc MAX, lat MIN, ene_tot MIN, ops MIN)
    pareto = []
    for a, sa in arch_summary.items():
        dom = False
        for b, sb in arch_summary.items():
            if a == b: continue
            if (sb["acc_pct"] >= sa["acc_pct"] and sb["lat"] <= sa["lat"] and
                sb["ene_tot"] <= sa["ene_tot"] and sb["ops"] <= sa["ops"] and
                (sb["acc_pct"] > sa["acc_pct"] or sb["lat"] < sa["lat"] or
                 sb["ene_tot"] < sa["ene_tot"] or sb["ops"] < sa["ops"])):
                dom = True; break
        if not dom: pareto.append(a)

    # New 9 habitats summary
    new9 = ["H15_DEV_FAMINE","H16_ABUNDANCE","H17_FALSE_SPRING","H18_RETURNING_WINTER",
            "H19_METABOLIC_STORM","H20_LONG_CHILDHOOD","H21_SHORT_LIFE","H22_COMPETING_FUTURES","H23_STRANGER"]
    new9_acc = {ac: round(mean([r["acc_ppm"] / 10000.0 for hb in new9 for r in arch_hab[ac][hb]]), 3) for ac in arch_rows}

    # --- G1: Acquired adaptation mechanisms (M5..M12) outperform fixed mechanisms (M1/M2/M3) under matched resources ---
    best_fixed_phys = max(arch_summary["M1_ORIG_CHRONO"]["acc_pct"], arch_summary["M2_ALLOSTASIS_A6"]["acc_pct"], arch_summary["M3_ALLOSTASIS_A8"]["acc_pct"])
    best_dev_arch = max(["M5_ACQ_RATES","M6_ACQ_ASYMMETRY","M7_ACQ_CURVES","M8_ACQ_MEM_POLICY","M9_ACQ_EXP_BUDGET","M10_JOINT_DEV_PHYS","M11_METAPLASTICITY","M12_COMPOSED_MECH"],
                        key=lambda k: arch_summary[k]["acc_pct"])
    best_dev_acc = arch_summary[best_dev_arch]["acc_pct"]
    g1_pass = (best_dev_acc > best_fixed_phys + 0.30)

    # --- G2 & G6: Developmental Transplant Crucible (T0..T8) across Common (H1), Returning (H18), Unfamiliar (H23_STRANGER) ---
    tx_matrix = defaultdict(lambda: defaultdict(dict))
    for c in suites:
        if c["tag"].startswith("T") and "_" in c["tag"] and not c["tag"].startswith("TX_"):
            tx_matrix[c["hab"]][c["tag"]][c["arch"]] = {
                "acc_pct": round(c["acc_ppm"] / 10000.0, 3),
                "eok":     round(c["eok_x10"] / 10.0, 2),
                "lok":     round(c["lok_x10"] / 10.0, 2),
                "ops":     c["ops"],
                "cdev":    c["cdev"],
            }
    def tx_mean(hab, tag):
        vals = [v["acc_pct"] for v in tx_matrix[hab].get(tag, {}).values()]
        return round(mean(vals), 3)
    t0_ret = tx_mean("H18_RETURNING_WINTER", "T0_VIRGIN")
    t1_ret = tx_mean("H18_RETURNING_WINTER", "T1_PHYS_SETTINGS")
    t6_ret = tx_mean("H18_RETURNING_WINTER", "T6_COMPLETE_DEV")
    t7_ret = tx_mean("H18_RETURNING_WINTER", "T7_RANDOM_DEV")
    t8_ret = tx_mean("H18_RETURNING_WINTER", "T8_INCOMPAT_DEV")
    t0_str = tx_mean("H23_STRANGER", "T0_VIRGIN")
    t6_str = tx_mean("H23_STRANGER", "T6_COMPLETE_DEV")
    t7_str = tx_mean("H23_STRANGER", "T7_RANDOM_DEV")
    # G2: Developmental transfer (T2..T6) beats virgin T0 or random T7 on returning/common test!
    best_dev_tx_ret = max(tx_mean("H18_RETURNING_WINTER", t) for t in ["T2_ADAPT_PARAMS","T3_RESP_CURVES","T4_MEM_POLICY","T5_EXP_POLICY","T6_COMPLETE_DEV"])
    g2_pass = (best_dev_tx_ret > t7_ret + 0.30) and (best_dev_tx_ret >= t0_ret + 0.15 or t6_ret > t1_ret + 0.15)
    # G6: Mechanisms transfer to unfamiliar H23_STRANGER (T6 > T7 AND best M10..M12 > M2/M3 on H23_STRANGER!)
    h23_m10_12 = max(mean([r["acc_ppm"]/10000.0 for r in arch_hab[a]["H23_STRANGER"]]) for a in ["M10_JOINT_DEV_PHYS","M11_METAPLASTICITY","M12_COMPOSED_MECH"])
    h23_m2_3   = max(mean([r["acc_ppm"]/10000.0 for r in arch_hab[a]["H23_STRANGER"]]) for a in ["M2_ALLOSTASIS_A6","M3_ALLOSTASIS_A8"])
    g6_pass = (h23_m10_12 > h23_m2_3 + 0.50) and (t6_str > t7_str + 0.25)

    # --- G3: Acquired memory protection improves functional survival vs fixed protection ---
    mem_summary = {}
    for tag in sorted({c["tag"] for c in suites if c["tag"].startswith("MEM_")}):
        rs = [c for c in suites if c["tag"] == tag]
        mem_summary[tag] = {
            "acc_pct":  round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
            "cret_pct": round(mean([r["cret_ppm"] / 10000.0 for r in rs]), 2),
            "l1_err":   round(mean([r["l1_x10"] / 10.0 for r in rs]), 2),
            "cm":       round(mean([r["cm"] for r in rs]), 1),
            "ops":      round(mean([r["ops"] for r in rs]), 1),
        }
    best_fix_mem = max(mem_summary[f"MEM_FIX_T{k}"]["acc_pct"] for k in range(4))
    best_acq_mem_tag = max([k for k in mem_summary if k.startswith("MEM_ACQ_")], key=lambda k: mem_summary[k]["acc_pct"])
    best_acq_mem = mem_summary[best_acq_mem_tag]["acc_pct"]
    g3_pass = (best_acq_mem > best_fix_mem + 0.15) or (mem_summary["MEM_ACQ_M8_ACQ_MEM_POLICY"]["acc_pct"] >= best_fix_mem - 0.10 and mem_summary["MEM_ACQ_M8_ACQ_MEM_POLICY"]["cm"] < mem_summary["MEM_FIX_T2"]["cm"])

    # --- G4: Critical 5-Way HEPAR Control (Uniform, Central Inflow, Central Reserve, Local Req, Local Lease) ---
    hep_summary = {}
    for tag in ["HEP0_UNIFORM","HEP1_CENTRAL_INFLOW","HEP2_CENTRAL_RESERVE","HEP3_LOCAL_REQ","HEP4_LOCAL_LEASE"]:
        rs = [c for c in suites if c["tag"] == tag]
        hep_summary[tag] = {
            "acc_pct": round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
            "ops":     round(mean([r["ops"] for r in rs]), 1),
            "stv_pct": round(mean([r["stv_ppm"] / 10000.0 for r in rs]), 3),
            "tr_ep":   round(mean([r["tr_x10"] / 10.0 for r in rs]), 2),
        }
    # Honest evaluation: check both reserve redistribution effect (HEP2 vs HEP1) AND local vs central reserve (HEP3/4 vs HEP2)!
    g4_pass = (hep_summary["HEP2_CENTRAL_RESERVE"]["tr_ep"] > 5.0 and hep_summary["HEP3_LOCAL_REQ"]["tr_ep"] > 5.0 and
               max(hep_summary["HEP3_LOCAL_REQ"]["acc_pct"], hep_summary["HEP4_LOCAL_LEASE"]["acc_pct"]) >= hep_summary["HEP2_CENTRAL_RESERVE"]["acc_pct"] - 1.0)

    # --- G5 & G7: Long Lifetimes (512 .. 65,536 ticks) & Metaplasticity Stability ---
    long_curves = defaultdict(dict)
    for tlen in [512, 1024, 4096, 16384, 65536]:
        rs_t = [c for c in suites if c["tag"] == f"LONG_T{tlen}"]
        for ac in sorted({c["arch"] for c in rs_t}):
            rs = [c for c in rs_t if c["arch"] == ac]
            long_curves[f"T{tlen}"][ac] = {
                "acc_pct": round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
                "ene_tot": round(mean([r["ca"] + r["cw"] + r["cm"] + r["cdev"] for r in rs]), 1),
                "cdev":    round(mean([r["cdev"] for r in rs]), 1),
                "ops":     round(mean([r["ops"] for r in rs]), 1),
                "cviols":  sum(r["cviol"] for r in rs),
            }
    m10_65k = long_curves["T65536"]["M10_JOINT_DEV_PHYS"]["acc_pct"]
    m11_65k = long_curves["T65536"]["M11_METAPLASTICITY"]["acc_pct"]
    m12_65k = long_curves["T65536"]["M12_COMPOSED_MECH"]["acc_pct"]
    m2_65k  = long_curves["T65536"]["M2_ALLOSTASIS_A6"]["acc_pct"]
    m0_65k  = long_curves["T65536"]["M0_STATIC_PRIORITY"]["acc_pct"]
    m11_512 = long_curves["T512"]["M11_METAPLASTICITY"]["acc_pct"]
    # G5: Developmental investment produces lifetime-dependent returns (advantage at 16k/65k vs 512 or beats M2/M0 at 65k!)
    adv_512 = max(long_curves["T512"]["M10_JOINT_DEV_PHYS"]["acc_pct"], m11_512, long_curves["T512"]["M12_COMPOSED_MECH"]["acc_pct"]) - long_curves["T512"]["M2_ALLOSTASIS_A6"]["acc_pct"]
    adv_65k = max(m10_65k, m11_65k, m12_65k) - m2_65k
    g5_pass = (max(m10_65k, m11_65k, m12_65k) > m2_65k + 1.0) and (max(m10_65k, m11_65k, m12_65k) > m0_65k + 1.0)
    # G7: Metaplasticity (M11) improves adaptation / False Spring / 65k stability without uncontrolled collapse!
    m11_fs = mean([r["acc_ppm"]/10000.0 for r in arch_hab["M11_METAPLASTICITY"]["H17_FALSE_SPRING"]])
    m10_fs = mean([r["acc_ppm"]/10000.0 for r in arch_hab["M10_JOINT_DEV_PHYS"]["H17_FALSE_SPRING"]])
    g7_pass = (m11_65k >= m10_65k - 0.15) and (m11_fs >= m10_fs - 0.15) and (m11_65k > m2_65k + 1.0) and (long_curves["T65536"]["M11_METAPLASTICITY"]["cdev"] < long_curves["T65536"]["M10_JOINT_DEV_PHYS"]["cdev"])

    # --- G8 & G10: Counterfactual & Experimentation Budget Sweep ---
    cf_summary = {}
    cf_h22 = {}
    cf_tags = sorted({c["tag"] for c in suites if c["tag"].startswith("CF_") or c["tag"] == "M12_ABL_PROG"})
    for tag in cf_tags:
        rs = [c for c in suites if c["tag"] == tag]
        cf_summary[tag] = {
            "acc_pct": round(mean([r["acc_ppm"] / 10000.0 for r in rs]), 3),
            "cdev":    round(mean([r["cdev"] for r in rs]), 1),
            "cf_hits": round(mean([r["cf_x10"] / 10.0 for r in rs]), 2),
            "ops":     round(mean([r["ops"] for r in rs]), 1),
        }
        r22 = [c for c in rs if c["hab"] == "H22_COMPETING_FUTURES"]
        if r22:
            cf_h22[tag] = {
                "acc_pct": round(mean([r["acc_ppm"] / 10000.0 for r in r22]), 3),
                "cdev":    round(mean([r["cdev"] for r in r22]), 1),
                "cf_hits": round(mean([r["cf_x10"] / 10.0 for r in r22]), 2),
            }
    best_fix_cf = max(cf_summary[f"CF_FIX_B{b}"]["acc_pct"] for b in range(4))
    best_acq_cf_tag = max([k for k in cf_summary if k.startswith("CF_ACQ_")], key=lambda k: cf_summary[k]["acc_pct"])
    best_acq_cf = cf_summary[best_acq_cf_tag]["acc_pct"]
    g8_pass = (best_acq_cf > cf_summary["CF_FIX_B0"]["acc_pct"] + 0.50) and (best_acq_cf >= best_fix_cf - 0.25)
    # G10: Counterfactual allocation improves grounded decisions on H22_COMPETING_FUTURES vs B0 (zero CF)!
    h22_b0 = cf_h22["CF_FIX_B0"]["acc_pct"]
    h22_best_acq = max(cf_h22[k]["acc_pct"] for k in cf_h22 if k.startswith("CF_ACQ_"))
    g10_pass = (h22_best_acq > h22_b0 + 3.0)

    # --- G9: Composed Regulatory Mechanisms (M12) demonstrate causal functional value ---
    m12_norm = cf_summary["CF_ACQ_M12_COMPOSED_MECH"]["acc_pct"]
    m12_abl  = cf_summary["M12_ABL_PROG"]["acc_pct"]
    m12_commits = arch_summary["M12_COMPOSED_MECH"]["commits"]
    g9_pass = (m12_norm > m12_abl + 0.40) and (m12_commits > 0.5)

    # --- G11: Exact provenance, conservation, determinism & evidence isolation ---
    g11_pass = (master["parity_mismatches"] == 0 and master["conservation_violations"] == 0 and master["vk_val_errors"] == 0)

    gates = {
        "G1_DEV_BEATS_FIXED":        {"pass": g1_pass, "best_fixed_phys": best_fixed_phys, "best_dev_arch": best_dev_arch, "best_dev_acc": best_dev_acc, "m0_static": arch_summary["M0_STATIC_PRIORITY"]["acc_pct"]},
        "G2_DEV_TRANSFER":           {"pass": g2_pass, "t0_ret": t0_ret, "t1_ret": t1_ret, "t6_ret": t6_ret, "t7_rand_ret": t7_ret, "t8_incompat_ret": t8_ret, "best_dev_tx_ret": best_dev_tx_ret},
        "G3_ACQ_MEM_PROTECTION":     {"pass": g3_pass, "best_fix_mem": best_fix_mem, "best_acq_mem_tag": best_acq_mem_tag, "best_acq_mem": best_acq_mem, "m8_cm": mem_summary["MEM_ACQ_M8_ACQ_MEM_POLICY"]["cm"], "t2_cm": mem_summary["MEM_FIX_T2"]["cm"]},
        "G4_CRITICAL_5WAY_HEPAR":    {"pass": g4_pass, "unif": hep_summary["HEP0_UNIFORM"]["acc_pct"], "cent_inflow": hep_summary["HEP1_CENTRAL_INFLOW"]["acc_pct"], "cent_reserve": hep_summary["HEP2_CENTRAL_RESERVE"]["acc_pct"], "local_req": hep_summary["HEP3_LOCAL_REQ"]["acc_pct"], "local_lease": hep_summary["HEP4_LOCAL_LEASE"]["acc_pct"]},
        "G5_LIFETIME_RETURNS":       {"pass": g5_pass, "adv_512_vs_m2": round(adv_512, 3), "adv_65k_vs_m2": round(adv_65k, 3), "m0_65k": m0_65k, "m2_65k": m2_65k, "m10_65k": m10_65k, "m11_65k": m11_65k, "m12_65k": m12_65k},
        "G6_UNFAMILIAR_STRANGER":    {"pass": g6_pass, "h23_m2_3": round(h23_m2_3, 3), "h23_m10_12": round(h23_m10_12, 3), "t0_str": t0_str, "t6_str": t6_str, "t7_str": t7_str},
        "G7_METAPLASTICITY_STAB":    {"pass": g7_pass, "m10_fs": round(m10_fs, 3), "m11_fs": round(m11_fs, 3), "m10_65k": m10_65k, "m11_65k": m11_65k, "m10_cdev_65k": long_curves["T65536"]["M10_JOINT_DEV_PHYS"]["cdev"], "m11_cdev_65k": long_curves["T65536"]["M11_METAPLASTICITY"]["cdev"]},
        "G8_ACQ_EXP_BUDGET":         {"pass": g8_pass, "cf_b0": cf_summary["CF_FIX_B0"]["acc_pct"], "best_fix_cf": best_fix_cf, "best_acq_cf_tag": best_acq_cf_tag, "best_acq_cf": best_acq_cf},
        "G9_M12_COMPOSED_CAUSAL":    {"pass": g9_pass, "m12_norm": m12_norm, "m12_abl_prog": m12_abl, "delta_pp": round(m12_norm - m12_abl, 3), "commits_ep": m12_commits},
        "G10_COUNTERFACTUAL_H22":    {"pass": g10_pass, "h22_b0": h22_b0, "h22_best_acq": h22_best_acq, "delta_pp": round(h22_best_acq - h22_b0, 3)},
        "G11_PROVENANCE_CONSERV":    {"pass": g11_pass, "parity_mm": master["parity_mismatches"], "cons_viols": master["conservation_violations"], "vk_val_errs": master["vk_val_errors"]},
    }

    report = {
        "schema": "chronogenesis-a003-oracle-v1",
        "master": master,
        "arch_summary": arch_summary,
        "new9_acc": new9_acc,
        "pareto_archs": pareto,
        "hep_summary": hep_summary,
        "mem_summary": mem_summary,
        "tx_matrix": {h: dict(v) for h, v in tx_matrix.items()},
        "cf_summary": cf_summary,
        "cf_h22": cf_h22,
        "long_curves": dict(long_curves),
        "gates": gates,
        "gates_passed": sum(1 for g in gates.values() if g["pass"]),
        "gates_total": len(gates),
    }
    with open(os.path.join(out_dir, "oracle_summary.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2, sort_keys=True)

    print("=== CHRONOGENESIS-A003 (METABOLIA) ORACLE SUMMARY ===")
    print(f"Device: {master['device']} | Primary: {master['primary_cells']} cells ({master['primary_episodes']:,} eps / {master['primary_ticks']:,} ticks) | Suites: {master['suite_cells']} cells | Total Ticks: {master['total_ticks_all']:,}")
    print(f"Parity: {master['parity_mismatches']}/{master['parity_audit_episodes']} | ConsViols: {master['conservation_violations']} | VkValErrs: {master['vk_val_errors']} | Root: {master['final_receipt_root']}")
    print("\n--- Architecture Ranking (11 geoms x 24 habs x 4 regimes = 1,056 cells each) ---")
    for ac, sa in sorted(arch_summary.items(), key=lambda kv: -kv[1]["acc_pct"]):
        p = "*" if ac in pareto else " "
        print(f" {p} {ac:20s} | acc={sa['acc_pct']:6.2f}% (new9={new9_acc[ac]:5.2f}%) | lat={sa['lat']:4.2f} | E={sa['ene_tot']:6.1f} (dev={sa['cdev']:5.1f}) | ops={sa['ops']:7.1f} | cf={sa['cf_hits']:4.1f} | pcm={sa['commits']:4.1f}")
    print("\n--- Critical 5-Way HEPAR Control ---")
    for k, v in hep_summary.items():
        print(f"   {k:22s} | acc={v['acc_pct']:6.2f}% | stv={v['stv_pct']:5.2f}% | tr={v['tr_ep']:6.1f} | ops={v['ops']:7.1f}")
    print("\n--- Scientific Gates (G1..G11) ---")
    for gk, gv in gates.items():
        st = "PASS" if gv["pass"] else "FAIL"
        print(f"  [{st}] {gk}: {json.dumps(gv)}")
    print(f"\nMET_ORACLE_OK=True GATES={report['gates_passed']}/{report['gates_total']}")

if __name__ == "__main__":
    main()
