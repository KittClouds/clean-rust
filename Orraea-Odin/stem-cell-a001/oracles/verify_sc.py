#!/usr/bin/env python3
"""Independent Python 3 Oracle for STEM-CELL-A001 (The First Bit).

Independently recomputes SC-G0 exact finite-state enumeration & 2-bit control,
verifies theoretical 2^b state-count bounds across b=0..8, validates dual-pass
determinism, checks zero GMN ledger error / eval scars / wave leaks, and emits
oracles/ORACLE-VERIFY.json.
"""
import hashlib
import json
import sys
from pathlib import Path


def recompute_sc_g0():
    out = {}
    for epochs in (1, 2, 4):
        hist = [0, 0, 0, 0, 0]
        for f in range(256):
            for g in range(16):
                acq = 0
                for tgt in range(4):
                    ok = True
                    for order in ((0, 1), (1, 0)):
                        m = 0
                        for _ in range(epochs):
                            for x in order:
                                r = (tgt >> x) & 1
                                m = (f >> (4 * m + 2 * x + r)) & 1
                        for x in (0, 1):
                            if ((g >> (2 * m + x)) & 1) != ((tgt >> x) & 1):
                                ok = False
                                break
                        if not ok:
                            break
                    if ok:
                        acq += 1
                hist[acq] += 1
        out[epochs] = hist
    exact = 0
    total = 0
    for tgt in range(4):
        for seq in range(1, 255):
            total += 1
            m = 0
            for step in range(8):
                x = (seq >> step) & 1
                r = (tgt >> x) & 1
                m = (m & ~(1 << x)) | (r << x)
            if (m & 1) == (tgt & 1) and ((m >> 1) & 1) == ((tgt >> 1) & 1):
                exact += 1
    return out, exact, total


def main():
    if len(sys.argv) != 4:
        print("usage: verify_sc.py <run1.json> <run2.json> <oracle_out.json>")
        sys.exit(2)
    p1, p2, pout = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    b1, b2 = p1.read_bytes(), p2.read_bytes()
    h1, h2 = hashlib.sha256(b1).hexdigest(), hashlib.sha256(b2).hexdigest()
    d = json.loads(b1.decode("utf-8"))

    py_g0, py_2b_exact, py_2b_total = recompute_sc_g0()
    theo_k1 = [min(4, 1 << b) for b in range(9)]
    theo_k2 = [min(16, 1 << b) for b in range(9)]
    theo_k3 = [min(256, 1 << b) for b in range(9)]

    checks = {
        "dual_pass_byte_identical": (b1 == b2 and h1 == h2),
        "physics_conservation_and_hygiene": (
            d["max_lerr"] == 0
            and d["total_neg_clamps"] == 0
            and d["total_eval_scars"] == 0
            and d["total_wave_leaks"] == 0
        ),
        "sc_g0_exact_lacey_parity": (
            d["sc_g0"]["exact_match"] is True
            and d["sc_g0"]["ep1_hist"] == py_g0[1] == [1412, 2424, 260, 0, 0]
            and d["sc_g0"]["ep2_hist"] == py_g0[2] == [1332, 2584, 180, 0, 0]
            and d["sc_g0"]["ep4_hist"] == py_g0[4] == [1332, 2584, 180, 0, 0]
            and d["sc_g0"]["two_bit_exact"] == py_2b_exact == 1016
            and d["sc_g0"]["two_bit_total"] == py_2b_total == 1016
        ),
        "sc_g1_state_bounds_and_lifting": (
            d["sc_g1"]["iso_k1"] == theo_k1
            and d["sc_g1"]["iso_k2"] == theo_k2
            and d["sc_g1"]["iso_k3"] == theo_k3
            and d["sc_g1"]["ref_fixed_blank_k2"] == theo_k2
            and d["sc_g1"]["gmn_frozen_blank_k2"] == theo_k2
            and d["sc_g1"]["gmn_frozen_pre_k2"][0] == 1
            and d["sc_g1"]["gmn_frozen_pre_k2"][1] == 2
            and d["sc_g1"]["gmn_physis_k2"] == [16] * 9
            and d["sc_g1"]["ref_adapt_k3"] == [256] * 9
        ),
        "sc_g2_g3_g4_g5_substrate_and_transplant": (
            d["sc_g2"]["gmn_frozen"] == 4
            and d["sc_g2"]["gmn_physis"] == 8
            and d["sc_g2"]["gmn_hybrid"] == 8
            and d["sc_g2"]["gmn_max_off_rx"] == 0
            and d["sc_g3"]["b0_mat_only_gmn"] == 8
            and d["sc_g3"]["b0_cell_only_gmn"] == 4
            and d["sc_g3"]["comp_b0_gmn"] == 0
            and d["sc_g3"]["comp_reg1b_gmn"] == 8
            and d["sc_g3"]["ortho_reg1b_gmn"] == 4
            and d["sc_g4"]["gmn_order_invar_b0"] is True
            and d["sc_g5"]["perc_4b"] == [5, 8, 5]
            and d["sc_g5"]["gmn_b0"] == [8, 8, 8]
        ),
        "sc_g6_g7_g8_retention_respec_accounting": (
            d["sc_g6"]["gmn_frozen_2048"] == 8
            and d["sc_g6"]["gmn_physis_act2048"] == 4
            and d["sc_g6"]["gmn_hybrid_sil2048"] == 4
            and d["sc_g6"]["gmn_hybrid_act2048"] == 8
            and d["sc_g6"]["noise_b0_gmn"] < 8
            and d["sc_g6"]["noise_reg1b_lock"] == 8
            and d["sc_g6"]["noise_premature_b1"] < 8
            and d["sc_g7"]["a_b0_no_wipe_t2"] == 4
            and d["sc_g7"]["a_b0_wipe_t1_ret"] == 0
            and d["sc_g7"]["a_reg1b_frozen_t2"] == 8
            and d["sc_g7"]["a_reg1b_adapt_c1_t2"] == 8
            and d["sc_g7"]["a_reg1b_adapt_z0_t2"] == 7
            and d["sc_g7"]["a_reg2b_adapt_z0_t2"] == 8
            and d["sc_g7"]["b_b0_or_to_and"] == 2
            and d["sc_g7"]["b_reg1b_bank_and"] == 4
            and d["sc_g7"]["b_reg1b_bank_or_kept"] == 4
            and d["sc_g7"]["b_reg1b_xor_and_x3"] == 3
            and d["sc_g7"]["b_reg2b_xor_and_x3"] == 4
            and d["sc_g8"]["gmn_b0"]["sub_total_bits_packed"] == 3360
            and d["sc_g8"]["gmn_b1_reg"]["train_ticks"] == 0
        ),
    }

    ok = all(checks.values())
    receipt = {
        "campaign": "stem-cell-v01",
        "attempt": "stem-cell-a001",
        "STEM_CELL_A001_ORACLE_OK": ok,
        "origin_root": d["origin_root"],
        "run1_sha256": h1,
        "run2_sha256": h2,
        "checks": checks,
    }
    pout.parent.mkdir(parents=True, exist_ok=True)
    pout.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"STEM_CELL_A001_ORACLE_OK={ok} ({sum(checks.values())}/{len(checks)} checks)")
    if not ok:
        for k, v in checks.items():
            if not v:
                print("  FAILED:", k)
        sys.exit(1)


if __name__ == "__main__":
    main()
