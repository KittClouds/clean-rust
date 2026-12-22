#!/usr/bin/env python3
"""Clean-room independent Python oracle for quantum_mind_ocellus (a001)."""

import argparse
import json
import math
import sys
import numpy as np
import mpmath

mpmath.mp.dps = 80

I2 = np.eye(2, dtype=complex)
X2 = np.array([[0, 1], [1, 0]], dtype=complex)
Z2 = np.array([[1, 0], [0, -1]], dtype=complex)
I4 = np.eye(4, dtype=complex)


def weyl_to_matrix(x: int, z: int, p: int, n_qubits: int) -> np.ndarray:
    mat = np.array([[1.0 + 0j]])
    for q in range(n_qubits):
        xq = (x >> q) & 1
        zq = (z >> q) & 1
        if xq and not zq:
            op = X2
        elif not xq and zq:
            op = Z2
        elif xq and zq:
            op = X2 @ Z2
        else:
            op = I2
        mat = np.kron(mat, op)
    return (1j ** (p & 3)) * mat


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    with open(args.candidate, "r", encoding="utf-8") as f:
        cand = json.load(f)

    checks = []
    mismatches = 0

    def check(name: str, ok: bool, detail: str = "") -> None:
        nonlocal mismatches
        checks.append({"check": name, "ok": bool(ok), "detail": detail})
        if not ok:
            mismatches += 1

    # 1. Exhaustive 4,096 2-qubit complex Kronecker Weyl oracle
    all_2q = [(x, z, p) for x in range(4) for z in range(4) for p in range(4)]
    mats = {w: weyl_to_matrix(*w, 2) for w in all_2q}
    mat_to_weyl = {}
    mul_xor = 0
    comm_cnt = 0
    herm_cnt = 0
    for w, m in mats.items():
        if np.allclose(m, m.conj().T) and np.allclose(m @ m, I4):
            herm_cnt += 1
    for a in all_2q:
        ma = mats[a]
        for b in all_2q:
            mb = mats[b]
            prod = ma @ mb
            found_c = None
            for c, mc in mats.items():
                if np.allclose(prod, mc):
                    found_c = c
                    break
            assert found_c is not None
            x1, z1, p1 = a
            x2, z2, p2 = b
            idx = (x1 << 10) | (z1 << 8) | (p1 << 6) | (x2 << 4) | (z2 << 2) | p2
            cx, cz, cp = found_c
            mul_xor ^= ((cx << 4) | (cz << 2) | cp) * (idx + 1)
            if np.allclose(prod, mb @ ma):
                comm_cnt += 1

    g4 = cand["g4_weyl_ladder"]
    check("weyl_4096_mul_xor_checksum", g4["weyl_mul_xor_checksum"] == mul_xor, f"odin={g4['weyl_mul_xor_checksum']} py={mul_xor}")
    check("weyl_4096_comm_count", g4["weyl_comm_count"] == comm_cnt, f"odin={g4['weyl_comm_count']} py={comm_cnt}")
    check("weyl_64_herm_count", g4["weyl_herm_count"] == herm_cnt, f"odin={g4['weyl_herm_count']} py={herm_cnt}")
    check("pm_lift_verified", g4["pm_lift_ok"] is True)
    check("star_lift_verified", g4["star_lift_ok"] is True)
    check("auto_synth_pm_ok", g4["auto_synth_pm_ok"] is True)
    check("specker_super_quantum", g4["specker_super_quantum"] is True)
    check("pm_not_super_quantum", g4["pm_super_quantum"] is False)
    check("star_not_super_quantum", g4["star_super_quantum"] is False)

    # 2. G1 F2 & exact split cost oracle
    g1 = cand["g1_f2"]
    check("g1_mus_zero_failures", g1["mus_failed"] == 0 and g1["mus_irreducible_ok"] == g1["unsat_checked"])
    check("g1_min_splits_exact", (
        g1["min_splits_specker"] == 1
        and g1["min_splits_shared2"] == 1
        and g1["min_splits_shared2_mask"] == 4
        and g1["min_splits_disjoint2"] == 2
        and g1["min_splits_peres_mermin"] == 1
        and g1["min_splits_mermin_star"] == 1
    ))

    # 3. G2 triage, exact CF values, and 80-dps mpmath Hoeffding constant
    g2 = cand["g2_triage_cf"]
    half_ln_exact = mpmath.log(10000) / 2
    half_ln_odin = float.fromhex("0x1.26bb1bbb55516p+2")
    import struct
    bits_odin = int(g2["half_ln_1e4_bits"], 16)
    val_odin = struct.unpack(">d", struct.pack(">Q", bits_odin))[0]
    eps_exact = float(mpmath.sqrt(half_ln_exact * mpmath.mpf(6) / mpmath.mpf(500)))
    cf_kcbs_exact = 2.0 * (math.sqrt(5.0) - 2.0)

    check("g2_triage_all_7_regimes", (
        g2["verdict_classical"] == "Classical_Consistent"
        and g2["verdict_causal_drift"] == "Causal_Disturbance_Or_Drift"
        and g2["verdict_signaling"] == "Observer_Disturbance_Signaling"
        and g2["verdict_hidden_history"] == "Hidden_History_Stratified"
        and g2["verdict_noisy_classical"] == "Noisy_Classical_Consistent"
        and g2["verdict_certified_pm"] == "Impossible_Tapestry_Certified"
        and g2["verdict_lossy_refused"] == "Refused_Lossy_Summary"
    ))
    check("g2_cf_pm_asym", abs(g2["cf_pm_asym"] - 0.77) < 1e-12, f"got={g2['cf_pm_asym']}")
    check("g2_cf_hardy", abs(g2["cf_hardy"] - 1.0 / 6.0) < 1e-12, f"got={g2['cf_hardy']}")
    check("g2_cf_kcbs", abs(g2["cf_kcbs"] - cf_kcbs_exact) < 1e-12, f"got={g2['cf_kcbs']} exact={cf_kcbs_exact}")
    check("g2_half_ln_1e4_sound_upper", mpmath.mpf(val_odin) >= half_ln_exact and (mpmath.mpf(val_odin) - half_ln_exact) < mpmath.mpf("1e-15"))
    check("g2_eps_joint_sound_upper", g2["eps_joint_pm_n500"] >= eps_exact and (g2["eps_joint_pm_n500"] - eps_exact) < 1e-12,
          f"odin={g2['eps_joint_pm_n500']:.15f} exact={eps_exact:.15f}")

    # 4. G3 Cech H^1
    g3 = cand["g3_cech_h1"]
    check("g3_zero_fake_coboundaries", g3["fake_coboundary_alarms"] == 0)
    check("g3_specker_h1_unsat", g3["specker_h1_status"] == "UNSAT" and g3["specker_dual_mask"] == 7)

    # 5. G5 Cold-H ANAMNESIS & ABI v2
    g5 = cand["g5_anamnesis"]
    check("g5_all_anamnesis_gates", (
        g5["lossy_refused"] is True
        and g5["marginal_collapsed_to_half"] is True
        and g5["envelope_handoff_ok"] is True
        and g5["cold_h_opened"] is True
        and g5["reopen_payload_bytes"] == 0
        and g5["chunks_skipped"] > 0
        and g5["episodes_reconstituted"] == 600
        and g5["episodes_verified_lifted"] == 600
        and g5["episodes_failed_lifted"] == 0
        and g5["proposer_accepted"] is True
        and g5["radius_allowed_committed"] is True
        and g5["radius_blocked_secret"] is True
        and g5["radius_blocked_exceeded"] is True
        and g5["zero_copy_cbwa_ok"] is True
        and g5["abi_v2_receipt_ok"] is True
        and g5["abi_v2_ocellus_kind"] == 10
        and g5["abi_v2_belnap"] == "Contested"
    ))

    report = {
        "schema": "QUANTUM-MIND-OCELLUS-A001-ORACLE-VERIFY-V01",
        "checks_total": len(checks),
        "mismatches": mismatches,
        "status": "PASS" if mismatches == 0 else "FAIL",
        "checks": checks,
    }
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)
        f.write("\n")

    print(f"ORACLE VERIFY: {report['status']} ({len(checks) - mismatches}/{len(checks)} checks, mismatches={mismatches})")
    return 0 if mismatches == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
