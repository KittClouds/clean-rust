#!/usr/bin/env python3
"""Independent pure-Python oracle for GOOV3-FOUR-MINDS-A001."""

import hashlib
import json
import subprocess
import sys
from pathlib import Path

EXE = Path(r"C:\orraea-odin-target\goov3-four-minds-a001\goov3_four_minds_a001.exe")
OUT_A = Path(r"C:\orraea-odin-target\goov3-four-minds-a001\report.json")
OUT_B = Path(r"C:\orraea-odin-target\goov3-four-minds-a001\report_replay.json")


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def independent_tt_xor6() -> int:
    tt = 0
    for x in range(64):
        a = (x >> 0) & 1
        b = (x >> 1) & 1
        if (a ^ b) & 1:
            tt |= 1 << x
    return tt


def independent_tt_bent6() -> int:
    tt = 0
    for x in range(64):
        a = (x >> 0) & 1
        b = (x >> 1) & 1
        c = (x >> 2) & 1
        d = (x >> 3) & 1
        e = (x >> 4) & 1
        f = (x >> 5) & 1
        val = ((a | b) ^ (c & d)) ^ (e & f)
        if val & 1:
            tt |= 1 << x
    return tt


def independent_permille(num: int, den: int) -> int:
    return (num * 1000) // den if den > 0 else 0


def main() -> int:
    assert EXE.exists(), f"Missing binary: {EXE}"
    r1 = subprocess.run([str(EXE), "--json", str(OUT_A)], capture_output=True, text=True)
    assert r1.returncode == 0, f"Run 1 failed: {r1.returncode}\n{r1.stdout}\n{r1.stderr}"
    r2 = subprocess.run([str(EXE), "--json", str(OUT_B)], capture_output=True, text=True)
    assert r2.returncode == 0, f"Run 2 failed: {r2.returncode}\n{r2.stdout}\n{r2.stderr}"

    h1 = sha256_file(OUT_A)
    h2 = sha256_file(OUT_B)
    assert h1 == h2, f"Dual-run JSON mismatch: {h1} != {h2}"

    data = json.loads(OUT_A.read_text(encoding="utf-8"))
    assert data["combos_ok"] == 15, f"Expected 15 combos ok, got {data['combos_ok']}"
    assert data["max_abs_lerr"] == 0, f"Conservation violated: {data['max_abs_lerr']}"
    assert data["det_ok"] is True and data["all_ok"] is True

    # Independent algebraic truth table verification
    xor6 = independent_tt_xor6()
    bent6 = independent_tt_bent6()
    assert int(data["c01"]["gw_true_tt"], 16) == xor6, "C01 GW XOR truth table mismatch"
    assert int(data["c04"]["bent_true_tt"], 16) == bent6, "C04 6-wire bent truth table mismatch"
    assert data["c04"]["symmetry_exact"] is True
    assert data["c04"]["fwd_mim_face"] == data["c04"]["rev_mim_face"]

    # Pairwise conservation & accuracy checks (C01..C06)
    assert data["c01"]["goo_scars"] == 0 and data["c01"]["pw_clean_err"] == 0 and data["c01"]["pw_poison_err"] == 0
    assert data["c02"]["pore_delivered"] == 16 and data["c02"]["pore_blocked"] == 16 and data["c02"]["mim_mistakes"] == 0
    assert data["c03"]["raw_sl_status"] == 7 and data["c03"]["xor_sl_fresh_acc_pm"] == 1000
    assert data["c05"]["sl_xor_fresh_acc_pm"] == 1000 and data["c05"]["sl_bent4_status"] == 7
    assert data["c06"]["roundtrip_exact"] is True and data["c06"]["compact_before"] == 3 and data["c06"]["compact_after"] == 1
    assert data["c06"]["lora_before"] == 2 and data["c06"]["lora_after"] == 1

    # Triples (C07..C10)
    assert data["c07"]["wires_borrowed"] >= 1 and data["c07"]["pokes_with_borrow"] < data["c07"]["pokes_no_borrow"]
    assert data["c08"]["pore_blocked"] == 16 and data["c08"]["sl_fresh_acc_pm"] == 1000
    assert data["c09"]["with_pw_err"] == 0 and data["c09"]["no_pw_mm_mistakes"] == 1
    c10 = data["c10"]
    assert c10["exact_matches"] == 64 and c10["planes_total"] == 4096
    assert c10["plane_saved_pm"] == independent_permille(c10["planes_total"] - c10["planes_used"], c10["planes_total"])

    # Full 4-tile diamond (C11)
    c11 = data["c11"]
    assert c11["drc_ok"] is True and c11["clad_scars"] == 0 and c11["pore_blocked"] == 8
    assert c11["mm_sure"] is True and c11["mm_borrowed"] >= 1
    assert c11["sl_xor_fresh_pm"] == 1000 and c11["sl_ob_fresh_pm"] == 1000
    assert c11["sl_feistel_ok"] is True and c11["feedback_verified"] is True

    # Order reversal & Ouroboros (C12..C13)
    assert data["c12"]["non_commutative"] is True and data["c12"]["rev_delta_pm"] == 1000
    assert int(data["c13"]["cert_tt"], 16) == 0x6666
    assert data["c13"]["gain_pm"] == data["c13"]["sl_student_acc_pm"] - data["c13"]["raw_student_acc_pm"]
    assert data["c13"]["gain_pm"] > 0 and data["c13"]["sl_student_acc_pm"] == 1000

    # V3 Media & Fault Torture (C14)
    c14 = data["c14"]
    assert c14["trunk_failovers"] >= 1 and c14["chiral_crater_d"] == 15 and c14["gauge_healed"] >= 1
    assert c14["feistel_repair_ok"] is True and c14["feistel_repaired_id"] == ((2 << 8) | 1)

    # Six Honest Walls & Discovered GOO V3 Seams (C15)
    c15 = data["c15"]
    assert c15["wall1_noise_mm_sure"] is False and c15["wall1_noise_sl_status"] == 7
    assert c15["wall2_mealy_mm_sure"] is True and c15["wall2_mealy_mm_kind"] == 2 and c15["wall2_mealy_sl_status"] == 7
    assert c15["wall3_bent4_pw_err"] == 0 and c15["wall3_bent4_mm_sure"] is True and c15["wall3_bent4_sl_status"] == 7
    assert c15["wall4_drc_rejected_cnt"] == 3
    # W5: stealth evaporation horizon (< 64); W6: exact RFC-1982 64-seq window with 16 interleaved drops every 4 supra:
    # First drop is at seq=1 (after supra 0). Window accepts seq in [0, 64] = 65 seq slots? Base stalls at 1 -> accepts seq <= 64 (1+63)!
    # Among seq 0..64: indices 0, 2,3,4,5, 7,8,9,10, ... (13 drops in 0..64, 52 supra in 0..64 -> EXACTLY 52!)
    seq = 0
    expected_w6 = 0
    first_drop = None
    for i in range(64):
        if first_drop is None or (seq - first_drop) < 64:
            expected_w6 += 1
        seq += 1
        if (i & 3) == 0:
            if first_drop is None:
                first_drop = seq
            seq += 1
    assert c15["wall5_stealth_evap_pkts"] == 18, f"Expected W5=18, got {c15['wall5_stealth_evap_pkts']}"
    assert c15["wall6_pore_window_deliv"] == expected_w6, f"Expected W6={expected_w6}, got {c15['wall6_pore_window_deliv']}"

    # Remove replay copy cleanly after verification
    OUT_B.unlink(missing_ok=True)

    print(f"GOOV3_FOUR_MINDS_A001_ORACLE_OK = true")
    print(f"dual_run_json_sha256 = {h1}")
    print(f"independent_xor6 = 0x{xor6:016x}  independent_bent6 = 0x{bent6:016x}")
    print(f"independent_w6_rfc1982_window = {expected_w6}/64 (matched exact!)")
    print(f"origin_root = {data['origin_root']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
