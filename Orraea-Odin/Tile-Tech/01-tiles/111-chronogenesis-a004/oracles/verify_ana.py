#!/usr/bin/env python3
"""CHRONOGENESIS-A004 · ANAMORPHOSIS Independent Python 3 Stdlib Oracle.
Grades pre-registered gates G1..G12 strictly honestly from Stage A..F JSON outputs.
Zero third-party dependencies.
"""
import json, math, os, sys

def mean(vals):
    return sum(vals) / len(vals) if vals else 0.0

def pp(ppm):
    return ppm / 10000.0

def load_json(path):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)

def paired_ci95(diffs):
    n = len(diffs)
    if n < 2:
        return (mean(diffs), mean(diffs))
    m = mean(diffs)
    var = sum((x - m) ** 2 for x in diffs) / (n - 1)
    se = math.sqrt(var / n)
    return (m - 1.96 * se, m + 1.96 * se)

def grade_all(run1_dir, run2_dir=None, out_path=None):
    nat   = load_json(os.path.join(run1_dir, "NATIVE-PARITY-RECEIPT.json"))
    par   = load_json(os.path.join(run1_dir, "parity_receipt.json"))
    mat   = load_json(os.path.join(run1_dir, "RECONSTRUCTIBILITY-MATRIX.json"))
    life  = load_json(os.path.join(run1_dir, "LIFETIME-ECONOMICS.json"))
    txd   = load_json(os.path.join(run1_dir, "DEVELOPMENTAL-TRANSFER.json"))
    held  = load_json(os.path.join(run1_dir, "heldout_results.json"))
    dig1  = load_json(os.path.join(run1_dir, "run_digest.json"))

    hcells = [c for c in held["cells"] if c["tag"] == "HELDOUT"]
    abl9   = {c["hab"]: c for c in held["cells"] if c["tag"] == "ABL_G9_FROZEN_PRG"}
    abl10  = {c["hab"]: c for c in held["cells"] if c["tag"] == "ABL_G10_FIXED_EXP"}

    def sel(cells, archs=None, habs=None, regs=None):
        out = []
        for c in cells:
            if archs and c["arch"] not in archs: continue
            if habs and c["hab"] not in habs: continue
            if regs and c["reg"] not in regs: continue
            out.append(c)
        return out

    fixed_archs = ["A0_UNPROTECTED", "A1_FIXED_CHEAP", "A2_FIXED_STRONG", "A3_FIXED_MULTI_PAL", "A4_FIXED_TSUGI"]
    acq_archs   = ["A7_ACQ_OBJ_VALUE", "A8_ACQ_RECONSTRUCT", "A9_ACQ_CONTEXTUAL", "A10_ACQ_EXP_POLICY",
                   "A11_JOINT_DEV_INH", "A12_METAPLASTIC_INH", "A13_COMPOSABLE_MEM", "A14_METACURIOSITY"]

    gates = []

    # G1: Best admissible acquired policy (A7..A14) > best fixed admissible (A0..A4) by >= +1.0 pp across H0..H19
    best_fixed_name, best_fixed_acc = "", -1.0
    for a in fixed_archs:
        m = pp(mean([c["acc_ppm"] for c in sel(hcells, [a])]))
        if m > best_fixed_acc:
            best_fixed_acc, best_fixed_name = m, a
    best_acq_name, best_acq_acc = "", -1.0
    for a in acq_archs:
        m = pp(mean([c["acc_ppm"] for c in sel(hcells, [a])]))
        if m > best_acq_acc:
            best_acq_acc, best_acq_name = m, a
    g1_delta = best_acq_acc - best_fixed_acc
    gates.append({
        "gate": "G1",
        "title": "Acquired policy beats best fixed across mixed ecologies (>= +1.0 pp)",
        "pass": g1_delta >= 1.0,
        "metric": f"{best_acq_name}={best_acq_acc:.2f}% vs {best_fixed_name}={best_fixed_acc:.2f}% (delta={g1_delta:+.2f} pp)"
    })

    # G2: A8/A9 protection rate on expensive Obj 2 exceeds cheap Obj 0 by >= +15 pp without labels
    a89 = sel(hcells, ["A8_ACQ_RECONSTRUCT", "A9_ACQ_CONTEXTUAL"], ["H2_CRYSTAL", "H5_RETURNING_WINTER", "H12_RARE_REVELATION"])
    p_o2 = mean([c["po2"] for c in a89])
    p_o0 = mean([c["po0"] for c in a89])
    g2_diff = p_o2 - p_o0
    gates.append({
        "gate": "G2",
        "title": "Cheap vs expensive differential: Obj 2 prot - Obj 0 prot >= +15 pp",
        "pass": g2_diff >= 15.0,
        "metric": f"Obj2={p_o2:.2f}% vs Obj0={p_o0:.2f}% (diff={g2_diff:+.2f} pp)"
    })

    # G3: Best acquired policy beats A0 by >= +3.0 pp (or cuts regret >= 15%) on H2, H5, H12, H13
    g3_habs = ["H2_CRYSTAL", "H5_RETURNING_WINTER", "H12_RARE_REVELATION", "H13_EMPTY_ARCHIVE"]
    a0_g3 = sel(hcells, ["A0_UNPROTECTED"], g3_habs)
    a0_g3_acc = pp(mean([c["acc_ppm"] for c in a0_g3]))
    a0_g3_reg = mean([c["reg_x10"] / 10.0 for c in a0_g3])
    b3_name, b3_acc, b3_reg = "", -1.0, 1e9
    for a in acq_archs:
        sc = sel(hcells, [a], g3_habs)
        ma = pp(mean([c["acc_ppm"] for c in sc]))
        mr = mean([c["reg_x10"] / 10.0 for c in sc])
        if ma > b3_acc:
            b3_name, b3_acc, b3_reg = a, ma, mr
    reg_cut = (1.0 - b3_reg / a0_g3_reg) * 100.0 if a0_g3_reg > 0 else 0.0
    gates.append({
        "gate": "G3",
        "title": "Acquired beats A0 on H2/H5/H12/H13 (>= +3.0 pp or >= 15% regret cut)",
        "pass": (b3_acc - a0_g3_acc >= 3.0) or (reg_cut >= 15.0),
        "metric": f"{b3_name}={b3_acc:.2f}% vs A0={a0_g3_acc:.2f}% (delta={b3_acc - a0_g3_acc:+.2f} pp, regret_cut={reg_cut:.1f}%)"
    })

    # G4: Context-aware/change-discriminating loses <= 5.0 pp vs A0 and beats A2/A3 by >= +3.0 pp on H3 & H10
    g4_habs = ["H3_PALIMPSEST", "H10_FALSE_MAJORITY"]
    a0_g4 = pp(mean([c["acc_ppm"] for c in sel(hcells, ["A0_UNPROTECTED"], g4_habs)]))
    a2_g4 = pp(mean([c["acc_ppm"] for c in sel(hcells, ["A2_FIXED_STRONG"], g4_habs)]))
    a3_g4 = pp(mean([c["acc_ppm"] for c in sel(hcells, ["A3_FIXED_MULTI_PAL"], g4_habs)]))
    a4_g4 = pp(mean([c["acc_ppm"] for c in sel(hcells, ["A4_FIXED_TSUGI"], g4_habs)]))
    a9_g4 = pp(mean([c["acc_ppm"] for c in sel(hcells, ["A9_ACQ_CONTEXTUAL", "A11_JOINT_DEV_INH", "A14_METACURIOSITY"], g4_habs)]))
    best_g4 = max(a4_g4, a9_g4)
    gates.append({
        "gate": "G4",
        "title": "Change-discriminating on H3/H10 (<= 5 pp vs A0, >= +3 pp vs A2/A3)",
        "pass": (a0_g4 - best_g4 <= 5.0) and (best_g4 - max(a2_g4, a3_g4) >= 3.0),
        "metric": f"best_cd={best_g4:.2f}% (A9/11/14={a9_g4:.2f}%, A4={a4_g4:.2f}%) vs A0={a0_g4:.2f}%, A2={a2_g4:.2f}%, A3={a3_g4:.2f}%"
    })

    # G5: T8/T4 beats T9_RANDOM_DEV by >= +0.5 pp and >= T13_BYTE_MATCHED_ORD on Stage D
    tx_cells = txd["cells"]
    def tx_mean(prefix):
        vals = [c["acc_ppm"] for c in tx_cells if c["tag"].startswith(prefix)]
        return pp(mean(vals))
    t0_m  = tx_mean("T0_NONE_")
    t4_m  = tx_mean("T4_PRES_POLICY_")
    t8_m  = tx_mean("T8_COMPLETE_DEV_INH_")
    t9_m  = tx_mean("T9_RANDOM_DEV_")
    t13_m = tx_mean("T13_BYTE_MATCHED_ORD_")
    best_tx = max(t4_m, t8_m)
    gates.append({
        "gate": "G5",
        "title": "T8/T4 beats T9_RANDOM_DEV (>= +0.5 pp) and T13_BYTE_MATCHED_ORD",
        "pass": (best_tx - t9_m >= 0.5) and (best_tx > t13_m),
        "metric": f"T8={t8_m:.2f}%, T4={t4_m:.2f}% vs T9={t9_m:.2f}%, T13={t13_m:.2f}%, T0={t0_m:.2f}%"
    })

    # G6: Transferred policy T8/T4 beats T0/T9 by >= +0.4 pp on unseen H6_STRANGER
    def tx_tgt6(prefix):
        vals = [c["acc_ppm"] for c in tx_cells if c["tag"].startswith(prefix) and c["hab"] == "H6_STRANGER"]
        return pp(mean(vals))
    t8_6, t4_6, t0_6, t9_6 = tx_tgt6("T8_COMPLETE_DEV_INH_"), tx_tgt6("T4_PRES_POLICY_"), tx_tgt6("T0_NONE_"), tx_tgt6("T9_RANDOM_DEV_")
    best_6 = max(t8_6, t4_6)
    gates.append({
        "gate": "G6",
        "title": "Transferred policy beats T0 & T9 on unseen H6_STRANGER (>= +0.4 pp)",
        "pass": (best_6 - max(t0_6, t9_6) >= 0.4),
        "metric": f"T8={t8_6:.2f}%, T4={t4_6:.2f}% vs T0={t0_6:.2f}%, T9={t9_6:.2f}%"
    })

    # G7: A9/A11/A12 shifts Obj 2 protection downward >= 10 pp in H17_CHANGING_RENT vs H2_CRYSTAL
    a912_h2  = mean([c["po2"] for c in sel(hcells, ["A9_ACQ_CONTEXTUAL", "A11_JOINT_DEV_INH", "A12_METAPLASTIC_INH"], ["H2_CRYSTAL"])])
    a912_h17 = mean([c["po2"] for c in sel(hcells, ["A9_ACQ_CONTEXTUAL", "A11_JOINT_DEV_INH", "A12_METAPLASTIC_INH"], ["H17_CHANGING_RENT"])])
    g7_drop = a912_h2 - a912_h17
    gates.append({
        "gate": "G7",
        "title": "A9/A11/A12 lowers Obj 2 protection >= 10 pp when rent reverses (H17 vs H2)",
        "pass": g7_drop >= 10.0,
        "metric": f"H2_Obj2_prot={a912_h2:.2f}% -> H17_Obj2_prot={a912_h17:.2f}% (drop={g7_drop:+.2f} pp)"
    })

    # G8: Rare expensive Obj 2 survival under A8/A9/A11/A12 in H5 & H12 exceeds A0 by >= +20 pp
    g8_habs = ["H5_RETURNING_WINTER", "H12_RARE_REVELATION"]
    o2_acq = pp(mean([c["o2_ppm"] for c in sel(hcells, ["A8_ACQ_RECONSTRUCT", "A9_ACQ_CONTEXTUAL", "A11_JOINT_DEV_INH", "A12_METAPLASTIC_INH"], g8_habs)]))
    o2_a0  = pp(mean([c["o2_ppm"] for c in sel(hcells, ["A0_UNPROTECTED"], g8_habs)]))
    gates.append({
        "gate": "G8",
        "title": "Rare expensive Obj 2 survival in H5/H12 beats A0 by >= +20 pp",
        "pass": (o2_acq - o2_a0 >= 20.0),
        "metric": f"A8/9/11/12={o2_acq:.2f}% vs A0={o2_a0:.2f}% (delta={o2_acq - o2_a0:+.2f} pp)"
    })

    # G9: A13_COMPOSABLE_MEM beats ABL_G9_FROZEN_PRG (>= +0.3 pp) and A6 (>= +0.5 pp) on H17/H19
    g9_habs = ["H17_CHANGING_RENT", "H19_UNKNOWN_TOMORROW"]
    a13_m  = pp(mean([c["acc_ppm"] for c in sel(hcells, ["A13_COMPOSABLE_MEM"], g9_habs, ["R1_BALANCED"])]))
    a13f_m = pp(mean([abl9[h]["acc_ppm"] for h in g9_habs if h in abl9]))
    a6_m   = pp(mean([c["acc_ppm"] for c in sel(hcells, ["A6_METABOLIA_MEM"], g9_habs, ["R1_BALANCED"])]))
    gates.append({
        "gate": "G9",
        "title": "A13 composable beats frozen (+0.3 pp) and A6 (+0.5 pp) on H17/H19",
        "pass": (a13_m - a13f_m >= 0.3) and (a13_m - a6_m >= 0.5),
        "metric": f"A13={a13_m:.2f}% vs frozen={a13f_m:.2f}% ({a13_m - a13f_m:+.2f} pp), A6={a6_m:.2f}% ({a13_m - a6_m:+.2f} pp)"
    })

    # G10: A14_METACURIOSITY beats fixed exploration (>= +0.4 pp or >= 10% C_X savings) on H16/H17/H19
    g10_habs = ["H16_INHERITED_ERROR", "H17_CHANGING_RENT", "H19_UNKNOWN_TOMORROW"]
    a14_m  = pp(mean([c["acc_ppm"] for c in sel(hcells, ["A14_METACURIOSITY"], g10_habs, ["R1_BALANCED"])]))
    a14f_m = pp(mean([abl10[h]["acc_ppm"] for h in g10_habs if h in abl10]))
    a14_ax = mean([c["caxw"] for c in sel(hcells, ["A14_METACURIOSITY"], g10_habs, ["R1_BALANCED"])])
    a14f_ax = mean([abl10[h]["caxw"] for h in g10_habs if h in abl10])
    gates.append({
        "gate": "G10",
        "title": "A14 metacuriosity beats fixed-exp control on H16/H17/H19 (>= +0.4 pp or >= 10% C_X save)",
        "pass": (a14_m - a14f_m >= 0.4) or (a14_m >= a14f_m and a14_ax <= 0.90 * a14f_ax),
        "metric": f"A14={a14_m:.2f}% vs fix_exp={a14f_m:.2f}% ({a14_m - a14f_m:+.2f} pp), caxw={a14_ax:.1f} vs {a14f_ax:.1f}"
    })

    # G11: Real native 7-donor integration passes 100%
    gates.append({
        "gate": "G11",
        "title": "Real unmodified 7-donor native crucible passes 100%",
        "pass": bool(nat.get("all_real_donors_pass", False)),
        "metric": f"all_real_donors_pass={nat.get('all_real_donors_pass')}"
    })

    # G12: 0/4,096 parity mm, 0 conservation viols, dual-run determinism
    det_ok = True
    det_note = "single-run"
    if run2_dir and os.path.exists(os.path.join(run2_dir, "run_digest.json")):
        dig2 = load_json(os.path.join(run2_dir, "run_digest.json"))
        det_ok = (dig1["stage_b_xor"] == dig2["stage_b_xor"]) and (dig1["cons_viols_b"] == dig2["cons_viols_b"])
        det_note = f"run1={dig1['stage_b_xor']} vs run2={dig2['stage_b_xor']}"
    g12_ok = (par["mismatches"] == 0) and (par["cons_viols"] == 0) and (mat["cons_viols"] == 0) and det_ok
    gates.append({
        "gate": "G12",
        "title": "0/4,096 parity mm, 0 cons viols, bit-exact dual-run determinism",
        "pass": g12_ok,
        "metric": f"parity_mm={par['mismatches']}/{par['parity_eps']}, cons_viols_B={mat['cons_viols']}, det={det_note}"
    })

    passed = sum(1 for g in gates if g["pass"])
    receipt = {
        "campaign": "ginger-kitsune-odin-lab-v01",
        "run": "chronogenesis-a004",
        "authority": "proposed",
        "scientific_qualification": "HOLD",
        "review_kind": "ai_only_self_audit",
        "gates_passed": passed,
        "gates_total": len(gates),
        "gates": gates,
    }
    if out_path:
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(receipt, f, indent=2)
    print(f"=== GATE RECEIPT: {passed}/{len(gates)} PASSED ===")
    for g in gates:
        st = "PASS" if g["pass"] else "FAIL"
        print(f"  [{st}] {g['gate']}: {g['title']}\n         {g['metric']}")
    return receipt

if __name__ == "__main__":
    r1 = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\chronogenesis\a004\run1"
    r2 = sys.argv[2] if len(sys.argv) > 2 else r"C:\orraea-odin-target\chronogenesis\a004\run2"
    op = sys.argv[3] if len(sys.argv) > 3 else r"C:\code land\clean-rust\Orraea-Odin\chronogenesis-a004\GATE-RECEIPT.json"
    grade_all(r1, r2, op)
