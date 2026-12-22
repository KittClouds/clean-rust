#!/usr/bin/env python3
"""Clean-room independent Python oracle for bionic_metasurface_ocellus (a001)."""

import argparse
import hashlib
import json
import sys
import numpy as np


def hadamard(n: int) -> np.ndarray:
    H = np.array([[1]], dtype=np.int64)
    while H.shape[0] < n:
        H = np.block([[H, H], [H, -H]])
    return H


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

    # 1. G1 compiler
    g1 = cand["g1_compiler"]
    check("g1_3p8_zero_violations", g1["optimality_violations"] == 0)
    check("g1_nb2_g1_zero_mismatches", g1["nb2_g1_mismatches"] == 0)
    check("g1_fused_spells_fog_exact", g1["wavelet_53_fog_exact"] is True and g1["laplacian_2d_fog_exact"] is True)

    # 2. G2 literal Hadamard 2^32 determinant
    g2 = cand["g2_bareiss"]
    check("g2_hadamard_2p32_exact", g2["hadamard_16x32_rank"] == 16 and g2["hadamard_16x32_d_final"] == 2 ** 32 and g2["hadamard_kernel_ok"] is True)
    check("g2_headroom_in_i128", g2["hadamard_max_pre_div_bits"] <= 64, f"bits={g2['hadamard_max_pre_div_bits']}")

    # 3. G3 S-matrix shot-noise crossover & halo
    g3 = cand["g3_shot_crosstalk"]
    H16 = hadamard(16)
    S15 = (1 - H16[1:, 1:]) // 2
    S15_inv = (2.0 / 16.0) * (2.0 * S15.T - np.ones((15, 15)))
    assert np.max(np.abs(S15_inv @ S15 - np.eye(15))) < 1e-13
    for bg, key_p, key_s, key_m, exp_m in [
        (0.1, "var_pin_bg01", "var_s_bg01", "mode_bg01", "Mode_Multiplex_S_Matrix"),
        (1.0, "var_pin_bg1", "var_s_bg1", "mode_bg1", "Mode_Multiplex_S_Matrix"),
        (10.0, "var_pin_bg10", "var_s_bg10", "mode_bg10", "Mode_Sparse_Foveal_Pinhole"),
        (50.0, "var_pin_bg50", "var_s_bg50", "mode_bg50", "Mode_Sparse_Foveal_Pinhole"),
    ]:
        xv = np.array([1.0] + [bg] * 14)
        vp = 4.0 + xv[0]
        vs = float(np.sum((S15_inv[0, :] ** 2) * (4.0 + S15 @ xv)))
        check(f"g3_smatrix_bg_{bg}", abs(g3[key_p] - vp) < 1e-9 and abs(g3[key_s] - vs) < 1e-9 and g3[key_m] == exp_m,
              f"odin=({g3[key_p]:.4f},{g3[key_s]:.4f},{g3[key_m]}) py=({vp:.4f},{vs:.4f})")
    check("g3_halo_mask_exact", g3["dead_halo_mask"] == ((1 << 4) | (1 << 5) | (1 << 6)))

    # 4. G4 SEAM-02 outer "GOLDMETA1" SHA-256 MAC byte-for-byte parity!
    h = hashlib.sha256()
    h.update(b"GOLDMETA1")
    w_stable = (2).to_bytes(8, "little") + (7).to_bytes(8, "little") + bytes(16)
    wc_bytes = (3).to_bytes(8, "little") + (12).to_bytes(8, "little")
    pt_bytes = b""
    d_seam = bytes(64)
    for part in (w_stable, wc_bytes, pt_bytes, d_seam):
        h.update(len(part).to_bytes(4, "little"))
        h.update(part)
    py_mac = h.hexdigest()
    g4 = cand["g4_seam02"]
    check("g4_goldmeta1_mac_exact", g4["outer_mac_hex"] == py_mac and g4["mac_tamper_caught"] is True,
          f"odin={g4['outer_mac_hex']} py={py_mac}")

    # 5. G5 spellbook, <= 1.5D cap, Cold-H, SOMNIUM, ABI v2
    g5 = cand["g5_spellbook"]
    check("g5_all_spellbook_gates", (
        g5["reserve_cap_ok"] is True
        and g5["worst_case_cost"] == 48
        and g5["lossy_refused"] is True
        and g5["envelope_handoff_ok"] is True
        and g5["cold_h_opened"] is True
        and g5["reopen_payload_bytes"] == 0
        and g5["chunks_skipped"] > 0
        and g5["spell_archived_mac_ok"] is True
        and g5["spell_retrieved_mac_ok"] is True
        and g5["regime_aba_exact_match"] is True
        and g5["redundant_retired_ok"] is True
        and g5["rank_before_retire"] == 2
        and g5["rank_after_retire"] == 2
        and g5["proposer_accepted"] is True
        and g5["radius_allowed_committed"] is True
        and g5["radius_blocked_secret"] is True
        and g5["radius_blocked_exceeded"] is True
        and g5["abi_v2_receipt_ok"] is True
        and g5["abi_v2_ocellus_kind"] == 9
        and g5["abi_v2_belnap"] == "True"
    ))

    report = {
        "schema": "BIONIC-METASURFACE-OCELLUS-A001-ORACLE-VERIFY-V01",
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
