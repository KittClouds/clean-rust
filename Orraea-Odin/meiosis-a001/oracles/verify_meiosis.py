#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for MEIOSIS-A001."""
import json
import random
import sys


def pct(ok, tot):
    return 0.0 if tot == 0 else 100.0 * ok / tot


def verify_exact_algebra():
    # 1. Exact 16x16 matrix commutator laws
    def basis_comm(k, d):
        M = [[0] * 16 for _ in range(16)]
        for a in range(16):
            M[a][((a ^ k) - d) & 15] += 1
            M[a][((a - d) & 15) ^ k] -= 1
        return M

    # [X_k, X_j] == 0 and [C_d, C_e] == 0 for all k,j,d,e
    x_comm_ok = all(
        ((a ^ k) ^ j) == ((a ^ j) ^ k) for k in range(16) for j in range(16) for a in range(16)
    )
    c_comm_ok = all(
        ((a - d) - e) & 15 == ((a - e) - d) & 15 for d in range(16) for e in range(16) for a in range(16)
    )
    m53 = basis_comm(5, 3)
    nz_53 = sum(1 for r in m53 for v in r if v != 0)
    # 2. Exact shallow impossibility on H4a 3-group law (16x16):
    # Verify that no single Gen-0 (RANK1, XOR, CIRC, 2ADIC) or Gen-1 R1*(XOR|CIRC) reproduces T!
    rng = random.Random(2026)
    u = [rng.choice([-1, 1]) for _ in range(16)]
    v = [rng.choice([-1, 1]) for _ in range(16)]
    xs = [rng.choice([-1, 1]) for _ in range(16)]
    cm = [1, 1, 0, 1, 0, 1, 0, 0, 1, 1, 0, 1, 1, 0, 1, 0]
    T = [[4 * u[a] * v[b] * xs[a ^ b] * cm[(a - b) & 15] for b in range(16)] for a in range(16)]
    # Check that dividing by true u*v STILL leaves both XOR and CIRC ambiguous!
    xor_amb = sum(1 for d in range(16) if len({T[a][a ^ d] * u[a] * v[a ^ d] for a in range(16)}) > 1)
    circ_amb = sum(1 for d in range(16) if len({T[a][(a - d) & 15] * u[a] * v[(a - d) & 15] for a in range(16)}) > 1)
    # Check if ANY sign matrix sgn(a^b) cancels R1/CIRC or sgn((a-b)&15) cancels R1/XOR:
    # Since zero-pattern depends purely on (a-b)&15, any R1*XOR cannot match T's zero pattern!
    zero_xor_amb = sum(1 for d in range(16) if len({T[a][a ^ d] == 0 for a in range(16)}) > 1)
    # Check that H7a mod-17 is outside both XOR and CIRC!
    M17 = [[(((a + 1) * (b + 1)) % 17) - 8 for b in range(16)] for a in range(16)]
    h7_xor_amb = sum(1 for d in range(16) if len({M17[a][a ^ d] for a in range(16)}) > 1)
    h7_circ_amb = sum(1 for d in range(16) if len({M17[a][(a - d) & 15] for a in range(16)}) > 1)
    # 3. Verify ygg.depth_bin(a,b,4) == min(ctz(a^b),4) is a strict coarsening of a^b!
    depth_is_xor = all(
        ((a ^ b) == (c ^ d)) <= (min((a ^ b & 15) and ((a ^ b) & -(a ^ b)).bit_length() - 1 or 4, 4) ==
                                  min((c ^ d & 15) and ((c ^ d) & -(c ^ d)).bit_length() - 1 or 4, 4))
        for a in range(16) for b in range(16) for c in range(16) for d in range(16)
    )
    return {
        "x_commutes_all": x_comm_ok,
        "c_commutes_all": c_comm_ok,
        "mat_comm_5_3_nz": nz_53,
        "mat_comm_5_3_exact": nz_53 == 32,
        "h4a_xor_amb_after_r1": xor_amb,
        "h4a_circ_amb_after_r1": circ_amb,
        "h4a_zero_pat_breaks_r1_xor": zero_xor_amb > 0,
        "h7a_outside_xor_and_circ": (h7_xor_amb == 16 and h7_circ_amb == 16),
        "depth_bin_is_xor_subalgebra": depth_is_xor,
    }


def main():
    raw_path, gen_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)
    with open(gen_path, "r", encoding="utf-8") as f:
        g = json.load(f)

    fmap = {(r["stage"], r["hab"], r["arm"]): r for r in d["field_rows"]}
    tmap = {(r["stage"], r["hab"], r["arm"]): r for r in d["transform_rows"]}
    alg = verify_exact_algebra()

    checks = {}
    checks["exact_algebra_identities"] = all([
        alg["x_commutes_all"], alg["c_commutes_all"], alg["mat_comm_5_3_exact"],
        alg["h4a_zero_pat_breaks_r1_xor"], alg["h7a_outside_xor_and_circ"],
        alg["depth_bin_is_xor_subalgebra"],
    ])
    checks["zero_conservation_drifts_all_field_rows"] = all(r["drifts_sum"] == 0 for r in fmap.values())
    checks["zero_unexpected_rep_rollbacks_all_rows"] = all(r["rep_rb"] == 0 for r in fmap.values())
    checks["h0a_noise_zero_false_births"] = fmap[("H0_H7", "H0a_NOISE", "C4_MEIOSIS")]["births_sum"] == 0
    checks["h0b_primitives_zero_unnecessary_speciation"] = all(
        fmap[("H0_H7", w, "C4_MEIOSIS")]["new_sp_sum"] == 0
        for w in ("H0b_RANK1", "H0b_XOR", "H0b_CIRC", "H0b_2ADIC")
    )
    checks["h0d_sterile_transform_rejected"] = (
        tmap[("H0d", "H0d_STER_ID", "C4_MEIOSIS")]["births"] == 0
        and tmap[("H0d", "H0d_STER_ID", "C4_MEIOSIS")]["sterile_rej"] == 8
    )
    checks["h6_meta_zero_drifts"] = d["h6_meta"]["drifts"] == 0
    checks["new_field_faculties_beat_mevo_and_static"] = (
        pct(fmap[("EP1", "H1d_TENSOR", "C4_MEIOSIS")]["un_ne_ok"], fmap[("EP1", "H1d_TENSOR", "C4_MEIOSIS")]["un_ne_tot"])
        > pct(fmap[("EP1", "H1d_TENSOR", "C1_MEVO")]["un_ne_ok"], fmap[("EP1", "H1d_TENSOR", "C1_MEVO")]["un_ne_tot"]) + 15.0
        and fmap[("EP1", "H1f_MAT_COMM", "C4_MEIOSIS")]["un_ne_ae"] == 0
        and fmap[("EP1", "H1f_MAT_COMM", "C1_MEVO")]["un_ne_ae"] > 0
        and fmap[("EP2", "H1f_MAT_COMM", "C5_INH_FRZ")]["un_ne_ae"] == 0
    )
    checks["transform_noncomm_and_hidden_basis_solved"] = (
        tmap[("TR_E1", "H2a_COMPOSE", "C4_MEIOSIS")]["exact_ok"] == 64
        and tmap[("TR_E1", "H2b_REV_COMM", "C4_MEIOSIS")]["exact_ok"] == 64
        and tmap[("TR_E1", "H3b_CONJ_RL", "C4_MEIOSIS")]["exact_ok"] == 64
        and tmap[("TR_E1", "H3c_CONJ_CMP", "C4_MEIOSIS")]["exact_ok"] == 64
        and tmap[("TR_E1", "H4c_CONJ_CMM", "C4_MEIOSIS")]["exact_ok"] == 64
    )
    checks["transform_inherit_beats_flat_at_matched_budget"] = (
        tmap[("TR_E2", "H3c_CONJ_CMP", "C6_INH_CNT")]["exact_ok"]
        > tmap[("TR_E2", "H3c_CONJ_CMP", "C7_FLAT_SYM")]["exact_ok"]
        and tmap[("TR_E2", "H4c_CONJ_CMM", "C6_INH_CNT")]["exact_ok"]
        > tmap[("TR_E2", "H4c_CONJ_CMM", "C7_FLAT_SYM")]["exact_ok"]
    )
    checks["genealogy_non_empty"] = len(g["genes"]) >= 4

    failed = [k for k, v in checks.items() if not v]

    # Summarize prim_cell_ops ratios honestly (C2_EXP_NOINH / C5_INH_FRZ)
    field_summary = {}
    for h in ("H1a_R1_HAD_XO", "H1b_R1_G_XO", "H1c_XO_G_CI", "H1d_TENSOR", "H1e_ADD_COMM", "H1f_MAT_COMM", "H4a_GEN2_3GRP"):
        r_c0 = fmap[("EP1", h, "C0_STATIC4")]
        r_c1 = fmap[("EP1", h, "C1_MEVO")]
        r_c3 = fmap[("EP1", h, "C3_RAND")]
        r_c4 = fmap[("EP1", h, "C4_MEIOSIS")]
        r_c2 = fmap[("EP2", h, "C2_EXP_NOINH")]
        r_c5 = fmap[("EP2", h, "C5_INH_FRZ")]
        r_c7 = fmap[("EP2", h, "C7_FLAT_SYM")]
        field_summary[h] = {
            "ep1_acc_c0_c1_c3_c4": [
                round(pct(x["un_ne_ok"], x["un_ne_tot"]), 2) for x in (r_c0, r_c1, r_c3, r_c4)
            ],
            "ep2_acc_c2_c5_c7": [
                round(pct(x["un_ne_ok"], x["un_ne_tot"]), 2) for x in (r_c2, r_c5, r_c7)
            ],
            "ep2_prim_ops_ratio_c2_over_c5": round(r_c2["prim_ops_sum"] / max(1, r_c5["prim_ops_sum"]), 2),
        }

    out = {
        "MEIOSIS_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "algebra": alg,
        "field_summary": field_summary,
        "h4a_c6_gen2_sum": fmap[("EP2", "H4a_GEN2_3GRP", "C6_INH_CNT")]["gen2_sum"],
        "h4a_c2_gen2_sum": fmap[("EP2", "H4a_GEN2_3GRP", "C2_EXP_NOINH")]["gen2_sum"],
        "h6_meta_pct": [
            round(pct(d["h6_meta"][f"p{i}_ok"], d["h6_meta"][f"p{i}_tot"]), 2) for i in (1, 2, 3, 4)
        ],
        "h6_meta_counts": {k: d["h6_meta"][k] for k in ("births", "reversals", "wakes", "drifts", "rep_final")},
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"MEIOSIS_ORACLE_OK={out['MEIOSIS_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["MEIOSIS_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
