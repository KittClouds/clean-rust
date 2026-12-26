#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for SYNAPTOGENESIS-a003 (CAP)."""
import json
import sys


def main():
    if len(sys.argv) != 3:
        print("usage: verify_cap.py <cap_raw.json> <oracle_verify.json>")
        sys.exit(2)
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        data = json.load(f)

    failed = []
    checks = {}

    # 1. Verify exact struct sizes and zero-dense model constraint.
    ok_sizes = (
        data["size_of_cap_factor"] == 26
        and data["size_of_cap_sparse_e"] == 770
        and data["size_of_cap_omega"] == 32
        and data["size_of_cap_joint_lr"] == 192
        and data["size_of_cap_receipt_64"] == 64
        and data["size_of_cap_model"] < 1100
    )
    checks["struct_sizes_exact_no_dense"] = ok_sizes
    if not ok_sizes:
        failed.append("struct_sizes_exact_no_dense")

    by_key = {(r["scenario"], r["arm"]): r for r in data["results"]}
    seeds = data["seeds"]

    # 2. Verify ZERO conservation drift on EVERY (scenario, arm) across ALL seeds.
    total_checks = sum(r["checks_sum"] for r in data["results"])
    total_drifts = sum(r["drifts_sum"] for r in data["results"])
    ok_conserve = (total_drifts == 0) and (total_checks > 0)
    checks["exact_conservation_zero_drift"] = ok_conserve
    checks["total_conserve_checks"] = total_checks
    checks["total_conserve_drifts"] = total_drifts
    if not ok_conserve:
        failed.append("exact_conservation_zero_drift")

    # 3. Independently verify packed byte accounting identity for every CAP arm.
    fac_b = data["fac_pack_b"]
    ent_b = data["ent_pack_b"]
    omg_b = data["omg_pack_b"]
    byte_mismatches = 0
    for r in data["results"]:
        if r["arm"] == "JOINT_LR_SPARSE":
            exp = seeds * (data["size_of_cap_joint_lr"] + omg_b) + r["n_e_sum"] * ent_b
        else:
            exp = r["active_f_sum"] * fac_b + r["n_e_sum"] * ent_b + seeds * omg_b
        if exp != r["packed_b_sum"]:
            byte_mismatches += 1
    checks["packed_byte_identity_mismatches"] = byte_mismatches
    if byte_mismatches != 0:
        failed.append("packed_byte_identity_mismatches")

    # 4. S1: ONLINE_CAP_FULL beats DIRECT_SPARSE and JOINT_LR_SPARSE on unseen MAE and shrinks packed bytes!
    def mae(r, field="un"):
        n = r[f"{field}_n"]
        return 0.0 if n == 0 else r[f"{field}_sum"] / n

    s1_dir = by_key[("S1_SHARED_LAW_EXC", "DIRECT_SPARSE")]
    s1_jlr = by_key[("S1_SHARED_LAW_EXC", "JOINT_LR_SPARSE")]
    s1_bat = by_key[("S1_SHARED_LAW_EXC", "BATCH_L1_CRYST")]
    s1_cap = by_key[("S1_SHARED_LAW_EXC", "ONLINE_CAP_FULL")]
    ok_s1 = (
        mae(s1_cap, "un") < mae(s1_dir, "un")
        and mae(s1_cap, "un") < mae(s1_jlr, "un")
        and mae(s1_cap, "un") <= mae(s1_bat, "un")
        and mae(s1_cap, "ex") == 0.0
        and s1_cap["packed_b_sum"] < s1_dir["packed_b_sum"]
    )
    checks["s1_cap_beats_baselines_and_compresses"] = ok_s1
    checks["s1_unseen_mae"] = {
        "DIRECT_SPARSE": round(mae(s1_dir, "un"), 4),
        "JOINT_LR_SPARSE": round(mae(s1_jlr, "un"), 4),
        "BATCH_L1_CRYST": round(mae(s1_bat, "un"), 4),
        "ONLINE_CAP_FULL": round(mae(s1_cap, "un"), 4),
    }
    if not ok_s1:
        failed.append("s1_cap_beats_baselines_and_compresses")

    # 5. S2: ONLINE_CAP_FULL refuses spurious crystallization on pure random noise!
    s2_cap = by_key[("S2_PURE_NOISE_REFUSE", "ONLINE_CAP_FULL")]
    ok_s2 = s2_cap["births_sum"] == 0
    checks["s2_pure_noise_refused"] = ok_s2
    checks["s2_cap_births"] = s2_cap["births_sum"]
    if not ok_s2:
        failed.append("s2_pure_noise_refused")

    # 6. S5: ONLINE_CAP_FULL reverses factor(s) cleanly with 0 drift and beats ONLINE_MDL_CRYST (no rev) on Phase 2!
    s5_mdl = by_key[("S5_FACTOR_CHANGE_REV", "ONLINE_MDL_CRYST")]
    s5_cap = by_key[("S5_FACTOR_CHANGE_REV", "ONLINE_CAP_FULL")]
    ok_s5 = (s5_cap["reversals_sum"] > 0) and (mae(s5_cap, "p2_un") <= mae(s5_mdl, "p2_un"))
    checks["s5_reversible_beats_norev"] = ok_s5
    checks["s5_cap_reversals"] = s5_cap["reversals_sum"]
    checks["s5_p2_un_mae"] = {
        "ONLINE_MDL_CRYST": round(mae(s5_mdl, "p2_un"), 4),
        "ONLINE_CAP_FULL": round(mae(s5_cap, "p2_un"), 4),
    }
    if not ok_s5:
        failed.append("s5_reversible_beats_norev")

    # 7. S6: ONLINE_CAP_FULL wakes sheltered factors on recurring law return!
    s6_cap = by_key[("S6_RECURRING_LAW_WAKE", "ONLINE_CAP_FULL")]
    ok_s6 = (s6_cap["reversals_sum"] > 0) and (s6_cap["wakes_sum"] > 0)
    checks["s6_recurring_wake_observed"] = ok_s6
    checks["s6_cap_reversals"] = s6_cap["reversals_sum"]
    checks["s6_cap_wakes"] = s6_cap["wakes_sum"]
    if not ok_s6:
        failed.append("s6_recurring_wake_observed")

    # 8. Paired-seed denominator identity: every arm in a scenario sees exact same (tr_n, un_n, ex_n)!
    den_mismatches = 0
    for sc in set(r["scenario"] for r in data["results"]):
        ref = by_key[(sc, "DIRECT_SPARSE")]
        for arm in ("JOINT_LR_SPARSE", "BATCH_L1_CRYST", "ONLINE_MDL_CRYST", "ONLINE_CAP_FULL"):
            rr = by_key[(sc, arm)]
            if (rr["tr_n"], rr["un_n"], rr["ex_n"]) != (ref["tr_n"], ref["un_n"], ref["ex_n"]):
                den_mismatches += 1
    checks["paired_seed_denominator_mismatches"] = den_mismatches
    if den_mismatches != 0:
        failed.append("paired_seed_denominator_mismatches")

    # 9. Re-verify bijective origin_root chain independently!
    MASK64 = (1 << 64) - 1
    def chain_root(prev, a, b, c):
        h = (prev ^ 0xCBF29CE484222325) & MASK64
        h = ((h ^ a) * 0x100000001B3) & MASK64
        h = ((h ^ b) * 0x100000001B3) & MASK64
        h = ((h ^ c) * 0x100000001B3) & MASK64
        h = ((h ^ (h >> 33)) * 0xFF51AFD7ED558CCD) & MASK64
        h = ((h ^ (h >> 33)) * 0xC4CEB9FE1A85EC53) & MASK64
        return (h ^ (h >> 33)) & MASK64

    sc_id = {
        "S1_SHARED_LAW_EXC": 0,
        "S2_PURE_NOISE_REFUSE": 1,
        "S3_OVERLAPPING_RANK3": 2,
        "S4_MIGRATING_EXCEPTIONS": 3,
        "S5_FACTOR_CHANGE_REV": 4,
        "S6_RECURRING_LAW_WAKE": 5,
    }
    arm_id = {
        "DIRECT_SPARSE": 0,
        "JOINT_LR_SPARSE": 1,
        "BATCH_L1_CRYST": 2,
        "ONLINE_MDL_CRYST": 3,
        "ONLINE_CAP_FULL": 4,
    }
    root = 0x57414E47A0030001
    for r in data["results"]:
        root = chain_root(
            root,
            (sc_id[r["scenario"]] << 8) | arm_id[r["arm"]],
            r["un_sum"] ^ ((r["packed_b_sum"] << 16) & MASK64),
            r["reversals_sum"] ^ ((r["wakes_sum"] << 16) & MASK64) ^ ((r["births_sum"] << 32) & MASK64) ^ ((r["drifts_sum"] << 48) & MASK64),
        )
        if f"0x{root:016x}" != r["origin_root"]:
            failed.append(f"origin_root_{r['scenario']}_{r['arm']}")
            break
    checks["final_root_match"] = (f"0x{root:016x}" == data["final_receipt_root"])
    if not checks["final_root_match"]:
        failed.append("final_root_match")

    out = {"CAP_ORACLE_OK": len(failed) == 0, "failed": failed, "checks": checks}
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"CAP_ORACLE_OK={out['CAP_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["CAP_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
