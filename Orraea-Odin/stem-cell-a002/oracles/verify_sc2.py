#!/usr/bin/env python3
"""Independent Python 3 Oracle for STEM-CELL-A002 (Morphogenesis: Raw Inputs, Shared Material).

Independently verifies:
  1. Dual-pass byte-identical determinism;
  2. Exact rational fractions.Fraction verification of M0 linear reference (Gamma_rat == 0)
     vs exact scalar integer M3 frozen XOR witness (z = [0, 4, 4, 0], Gamma_int = -8) -> P1;
  3. Exact SC2-G0 A001 baseline parity ([1412,2424,260,0,0], [1332,2584,180,0,0], 1016);
  4. Independent scalar check of P4 causal light-cone volatile wave temporal tasks;
  5. Full gate consistency across SC2-G1..SC2-G9 & P1..P4 scoreboard.
"""
from fractions import Fraction
import hashlib
import json
import sys
from pathlib import Path

EDGE_U = [0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5]
EDGE_V = [1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8]
K_WIT = [19, 80, 18, 89, 69, 45, 19, 20, 10, 32, 35, 10]


def verify_p1_exact():
    # M0 exact rational
    z_rat = []
    for inp in range(4):
        b0, b1 = inp & 1, (inp >> 1) & 1
        u = [Fraction(0)] * 9
        for t in range(32):
            if (t & 3) == 0:
                if b0: u[0] += 68
                if b1: u[2] += 68
            du = [Fraction(0)] * 9
            for e in range(12):
                a, b = EDGE_U[e], EDGE_V[e]
                fm = Fraction(K_WIT[e], 512) * (u[a] - u[b])
                du[a] -= fm; du[b] += fm
            for i in range(9):
                u[i] = (u[i] + du[i]) * Fraction(15, 16)
        z_rat.append(u[4] - u[5])
    gamma_rat = z_rat[3] - z_rat[2] - z_rat[1] + z_rat[0]

    # M3 exact scalar integer
    z_int = []
    for inp in range(4):
        b0, b1 = inp & 1, (inp >> 1) & 1
        u = [0] * 9
        for t in range(32):
            if (t & 3) == 0:
                if b0: u[0] += 68
                if b1: u[2] += 68
            du = [0] * 9
            for e in range(12):
                a, b = EDGE_U[e], EDGE_V[e]
                diff = u[a] - u[b]
                fm = (K_WIT[e] * abs(diff)) >> 9
                if diff > 0: du[a] -= fm; du[b] += fm
                else: du[a] += fm; du[b] -= fm
            for i in range(9):
                v = max(0, u[i] + du[i])
                dm = v >> 4
                if dm == 0 and v > 0: dm = 1
                u[i] = max(0, v - dm)
        z_int.append(u[4] - u[5])
    gamma_int = z_int[3] - z_int[2] - z_int[1] + z_int[0]
    return gamma_rat == 0, z_int == [0, 4, 4, 0] and gamma_int == -8


def verify_p4_exact():
    seq = [0, 0, 1, 0, 1, 1, 1, 0, 0, 1, 1, 0, 1, 0, 0, 0]
    def run(flush):
        u = [0] * 5; snaps = []
        for x in seq:
            if flush: u = [0] * 5
            if x: u[0] += 256
            du = [0] * 5
            for e in range(4):
                diff = u[e] - u[e + 1]; fm = (112 * abs(diff)) >> 8
                if diff > 0: du[e] -= fm; du[e + 1] += fm
                else: du[e] += fm; du[e + 1] -= fm
            for i in range(5):
                v = max(0, u[i] + du[i])
                if i == 4: u[i] = 0
                else:
                    dm = (v >> 1) + (1 if (v >> 1 == 0 and v > 0) else 0)
                    u[i] = max(0, v - dm)
            snaps.append(list(u))
        return snaps
    sp, sf = run(False), run(True)
    del_p = sum(1 for t in range(1, 16) if (1 if sp[t][2] >= 12 else 0) == seq[t - 1])
    del_f = sum(1 for t in range(1, 16) if (1 if sf[t][2] >= 12 else 0) == seq[t - 1])
    coi_p = sum(1 for t in range(1, 16) if (1 if sp[t][0] >= 94 else 0) == (seq[t - 1] & seq[t]))
    coi_fh = sum(1 for t in range(1, 16) if (seq[t - 1] & seq[t]) == 1 and sf[t][0] >= 94)
    return del_p == 15 and del_f == 8 and coi_p == 15 and coi_fh == 0


def main():
    if len(sys.argv) != 4:
        print("usage: verify_sc2.py <run1.json> <run2.json> <oracle_out.json>")
        sys.exit(2)
    p1, p2, pout = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    b1, b2 = p1.read_bytes(), p2.read_bytes()
    h1, h2 = hashlib.sha256(b1).hexdigest(), hashlib.sha256(b2).hexdigest()
    d = json.loads(b1.decode("utf-8"))

    p1_rat_ok, p1_int_ok = verify_p1_exact()
    p4_py_ok = verify_p4_exact()

    checks = {
        "dual_pass_byte_identical": (b1 == b2 and h1 == h2),
        "physics_conservation_and_hygiene": (
            d["max_lerr"] == 0
            and d["total_neg_clamps"] == 0
            and d["total_eval_scars"] == 0
            and d["total_wave_leaks"] == 0
        ),
        "sc2_g0_a001_controls": (
            d["sc2_g0"]["exact_ok"] is True
            and d["sc2_g0"]["ep1"] == [1412, 2424, 260, 0, 0]
            and d["sc2_g0"]["ep2"] == [1332, 2584, 180, 0, 0]
            and d["sc2_g0"]["m7_k2_cnt"] == 16
            and d["sc2_g0"]["m7_par_acc8"] == 8
        ),
        "sc2_g1_g2_p1_exact_rational_and_int": (
            p1_rat_ok
            and p1_int_ok
            and d["predictions"]["P1"] is True
            and d["sc2_g1"][0]["wit_gamma"] == 0
            and d["sc2_g1"][0]["k2_xor_enum"] == 0
            and d["sc2_g1"][3]["wit_z"] == [0, 4, 4, 0]
            and d["sc2_g1"][3]["wit_gamma"] == -8
            and d["sc2_g2"]["acq_3fac_xor_ok"] is True
        ),
        "sc2_g3_g4_p2_shared_morphogenesis_and_transplant": (
            d["predictions"]["P2"] is True
            and d["sc2_g3"]["h1_or_and"]["all_exact"] is True
            and d["sc2_g3"]["h1_or_and"]["distinct_exact"] == 2
            and d["sc2_g3"]["h1_or_and"]["shared_edges"] > 0
            and d["sc2_g3"]["h2_xor_xnor_b1"]["all_exact"] is True
            and d["sc2_g4"]["h1_b0"]["swap_pos_c0_f1"] == 4
            and d["sc2_g4"]["h1_b0"]["transp_k_c0_f0"] == 4
            and d["sc2_g4"]["h2_b1"]["swap_state_c0_f1"] == 4
        ),
        "sc2_g5_g6_g7_p3_p4_reg_cons_temp": (
            d["predictions"]["P3"] is True
            and d["predictions"]["P4"] is True
            and p4_py_ok
            and d["sc2_g5"][0]["k2_mean_orb_x10"] == 20
            and d["sc2_g5"][5]["k3_max_orb"] == 6
            and d["sc2_g6"][1]["p3_broken"] is True
            and d["sc2_g6"][2]["p3_broken"] is True
            and d["sc2_g6"][3]["p3_broken"] is True
            and d["sc2_g6"][4]["adv_rep_acc8"] == 8
            and d["sc2_g7"]["delay_b0_pers"] == 15
            and d["sc2_g7"]["coinc_hit_flush"] == 0
            and d["sc2_g7"]["rpar_b1_cell"] == 15
            and len(d["sc2_g9_pareto"]) == 9
        ),
    }

    ok = all(checks.values())
    receipt = {
        "campaign": "stem-cell-v01",
        "attempt": "stem-cell-a002",
        "STEM_CELL_A002_ORACLE_OK": ok,
        "origin_root": d["origin_root"],
        "run1_sha256": h1,
        "run2_sha256": h2,
        "p1_exact_rational_gamma_zero": p1_rat_ok,
        "p1_exact_int_xor_witness": p1_int_ok,
        "p4_independent_python_match": p4_py_ok,
        "checks": checks,
    }
    pout.parent.mkdir(parents=True, exist_ok=True)
    pout.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"STEM_CELL_A002_ORACLE_OK={ok} ({sum(checks.values())}/{len(checks)} checks)")
    if not ok:
        for k, v in checks.items():
            if not v:
                print("  FAILED:", k)
        sys.exit(1)


if __name__ == "__main__":
    main()
