"""Clean-room Python verifier for vitalis-a001 checking bit-for-bit Python-to-Odin parity & VT-G0..G7 invariants."""
import json
import os
import sys


def main():
    target_dir = sys.argv[1]
    py_receipt_path = sys.argv[2]
    od = json.load(open(os.path.join(target_dir, "VT-A001-RECEIPT.json"), encoding="utf-8"))
    py = json.load(open(py_receipt_path, encoding="utf-8"))

    checks = []
    mismatches = 0

    def chk(name, ok, detail=""):
        nonlocal mismatches
        checks.append({"check": name, "pass": bool(ok), "detail": detail})
        if not ok:
            mismatches += 1

    # 1. ABI & core ceiling
    abi = od["abi_bytes"]
    chk("abi_zero_padding",
        abi["receipt32"] == 32 and abi["treasury64"] == 64 and abi["regulator64"] == 64
        and abi["mother64"] == 64 and abi["core_bytes"] <= 16384 and abi["ocellus_slots_allocated"] == 0,
        str(abi))

    # 2. Stage 1 Sigma III verbatim reproduction
    chk("s1_repro_verbatim", py["s1_repro"]["mismatches"] == 0, f"mismatches={py['s1_repro']['mismatches']}")

    # 3. VT-G2 1,000,000-tick endurance
    e1 = od["vt_g2_endurance_1m"]
    chk("vt_g2_1m_conservation",
        e1["ticks"] == 1000000 and e1["conserv_viols"] == 0 and e1["neg_balance_viols"] == 0
        and e1["dup_rejected"] > 1000 and e1["drought_lux_ops"] > 10000 and e1["total_reclaimed"] > 0,
        f"dup={e1['dup_rejected']} drought_lux={e1['drought_lux_ops']} reclaimed={e1['total_reclaimed']}")

    # 4. VT-G3 V7 equal-byte 256 B + bit-exact Python-to-Odin parity
    v7_eq = (od["vt_g3_v7_eqbyte"] == py["v7_eqbyte"])
    lru = od["vt_g3_v7_eqbyte"][0]
    adm = od["vt_g3_v7_eqbyte"][3]
    chk("vt_g3_v7_parity_and_gates",
        v7_eq and adm["bytes"] == 256 and lru["bytes"] == 256
        and adm["hit_bp"] >= lru["hit_bp"] + 150
        and adm["writes"] * 4 <= lru["writes"],
        f"parity={v7_eq} lru_bp={lru['hit_bp']} adm_bp={adm['hit_bp']} writes={adm['writes']}/{lru['writes']}")

    # 5. VT-G4 V8-A parity
    v8a_ok = True
    for w in ("stable", "switch", "hidden", "partial", "drought"):
        for m in ("fixed_lease", "fixed_adaptive", "sigma_reg"):
            if od["vt_g4_v8a"][w][m]["util_per_1000"] != py["v8a_winner"][w][m]["util_per_1000"]:
                v8a_ok = False
            if od["vt_g4_v8a"][w][m]["viol"] != 0:
                v8a_ok = False
    chk("vt_g4_v8a_parity", v8a_ok, f"drought_lux={od['vt_g4_v8a']['drought']['sigma_reg']['drought_lux_ops']}")

    # 6. VT-G4 V8-B/C parity & gates
    bc_ok = True
    for m in ("uniform", "local", "joint", "lease_coalition", "adaptive_joint", "fac_lease_adaptive"):
        if od["vt_g4_v8bc"][m] != py["v8bc"][m]:
            bc_ok = False
        if od["vt_g4_v8bc"][m]["conserv_viol"] != 0 or od["vt_g4_v8bc"][m]["credit_viol"] != 0:
            bc_ok = False
    top = od["vt_g4_v8bc"]["fac_lease_adaptive"]
    aj = od["vt_g4_v8bc"]["adaptive_joint"]
    chk("vt_g4_v8bc_parity_and_gates",
        bc_ok and top["fac_maxgap"] <= 128 and top["total_util"] > aj["total_util"],
        f"parity={bc_ok} top={top['total_util']} aj={aj['total_util']} fac_gap={top['fac_maxgap']}")

    # 7. VT-G5 V8-D parity & gates
    d_od = od["vt_g5_v8d"]
    d_py = py["v8d_winner"]
    d_ok = (
        d_od["recurring_96_gate_roi"] == d_py["recurring_96"]["vitalis_gate"]["net_roi"]
        and d_od["transient_8_gate_roi"] == d_py["transient_8"]["vitalis_gate"]["net_roi"]
        and d_od["b_24_gate_roi"] == d_py["b_24"]["vitalis_gate"]["net_roi"]
        and d_od["b_32_gate_roi"] == d_py["b_32"]["vitalis_gate"]["net_roi"]
        and d_od["b_40_gate_roi"] == d_py["b_40"]["vitalis_gate"]["net_roi"]
        and d_od["recurring_96_gate_roi"] > 0
        and d_od["transient_8_inv"] == 0
    )
    chk("vt_g5_v8d_parity_and_gates", d_ok, f"rec={d_od['recurring_96_gate_roi']} trans_inv={d_od['transient_8_inv']}")

    # 8. VT-G5 V8-E parity & gates
    e_od = od["vt_g5_v8e"]
    e_py = py["v8e"]
    e_ok = (
        e_od["naive_util"] == e_py["naive_conf"]["util_per_1000"]
        and e_od["guarded_util"] == e_py["vitalis_cal_trust"]["util_per_1000"]
        and e_od["guarded_fraud_picks"] == e_py["vitalis_cal_trust"]["fraud_picks"]
        and e_od["guarded_mean_trust"] == e_py["vitalis_cal_trust"]["mean_trust"]
        and e_od["guarded_fraud_exploit_picks"] < e_od["naive_fraud_exploit_picks"]
    )
    chk("vt_g5_v8e_parity_and_gates", e_ok,
        f"exploit_fraud={e_od['naive_fraud_exploit_picks']}->{e_od['guarded_fraud_exploit_picks']} trust={e_od['guarded_mean_trust']}")

    # 9. VT-G6 V5 deliberation + fair KV + V9-C PRISM debt
    v5 = od["vt_g6_v5_v9c"]
    chk("vt_g6_v5_v9c",
        v5["conserv_viols"] == 0 and v5["chain_exact_vt"] == 192
        and v5["cycles_killed"] == 32 and v5["bogus_refused"] == 32
        and v5["vita_reclaimed"] > 0 and v5["ow_mutable_kv"] == v5["ow_total_bits"]
        and v5["ow_generation_kv"] == v5["ow_total_bits"] and v5["ow_recency_kv"] == v5["ow_total_bits"]
        and v5["prism_vol"] == [1, 5, 16, 45] and v5["prism_lux_debt"] == 44,
        f"chains={v5['chain_exact_vt']}/192 cyc={v5['cycles_killed']}/32 bog={v5['bogus_refused']}/32 vol={v5['prism_vol']}")

    # 10. VT-G6 V9-B virgin transplant exact parity (honest negative result preserved!)
    b_od = od["vt_g6_v9b"]
    b_py = py["v9b"]
    b_ok = (
        b_od["newborn_total"] == b_py["newborn_total_util"]
        and b_od["transplant_total"] == b_py["transplant_total_util"]
        and b_od["newborn_early"] == b_py["newborn_early_util"]
        and b_od["transplant_early"] == b_py["transplant_early_util"]
        and b_od["transplant_init"] == b_py["transplanted_init"]
    )
    chk("vt_g6_v9b_parity", b_ok, f"delta_total={b_od['delta_total']} delta_early={b_od['delta_early']}")

    out = {
        "schema": "vitalis-a001-oracle-verify-v1",
        "passed": sum(1 for c in checks if c["pass"]),
        "total": len(checks),
        "mismatches": mismatches,
        "checks": checks,
    }
    print(json.dumps(out, indent=2))
    if mismatches != 0:
        sys.exit(1)


if __name__ == "__main__":
    main()
