#!/usr/bin/env python3
"""Independent pure-Python oracle for SEVEN-LAW-MINDS-A002 (Single-World Organism + Live Eye Handoff)."""

import hashlib
import json
import subprocess
import sys
from pathlib import Path

OUT_DIR = Path(r"C:\orraea-odin-target\seven-law-minds-a002")
MAIN_EXE = OUT_DIR / "seven_law_minds_a002.exe"
EYE_EXE = OUT_DIR / "slm2_eye_a002.exe"
MAIN_A = OUT_DIR / "report.json"
MAIN_B = OUT_DIR / "report_replay.json"
HO_A = OUT_DIR / "handoff_eqs.txt"
HO_B = OUT_DIR / "handoff_eqs_replay.txt"
EYE_A = OUT_DIR / "eye_report.json"
EYE_B = OUT_DIR / "eye_report_replay.json"


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def brute_force_gf2(n_vars: int, eqs: list[tuple[int, int]]) -> int:
    cnt = 0
    for v in range(1 << n_vars):
        if all((bin(v & r).count("1") & 1) == rhs for r, rhs in eqs):
            cnt += 1
    return cnt


def main() -> int:
    assert MAIN_EXE.exists() and EYE_EXE.exists()

    # Dual-run main organism
    for jpath, hpath in ((MAIN_A, HO_A), (MAIN_B, HO_B)):
        r = subprocess.run([str(MAIN_EXE), "--json", str(jpath), "--handoff", str(hpath)], capture_output=True, text=True)
        assert r.returncode == 0, f"Main run failed: {r.returncode}\n{r.stdout}\n{r.stderr}"
    h_main_a, h_main_b = sha256_file(MAIN_A), sha256_file(MAIN_B)
    h_ho_a, h_ho_b = sha256_file(HO_A), sha256_file(HO_B)
    assert h_main_a == h_main_b, f"Main JSON dual-run mismatch: {h_main_a} != {h_main_b}"
    assert h_ho_a == h_ho_b, f"Handoff dual-run mismatch: {h_ho_a} != {h_ho_b}"

    # Dual-run companion Quantum Mind Eye on ACTUAL serialized organism handoff!
    for epath in (EYE_A, EYE_B):
        r = subprocess.run([str(EYE_EXE), str(HO_A), str(epath)], capture_output=True, text=True)
        assert r.returncode == 0, f"Eye run failed: {r.returncode}\n{r.stdout}\n{r.stderr}"
    h_eye_a, h_eye_b = sha256_file(EYE_A), sha256_file(EYE_B)
    assert h_eye_a == h_eye_b, f"Eye JSON dual-run mismatch: {h_eye_a} != {h_eye_b}"

    # Independently parse handoff_eqs.txt and solve by 2^n brute force!
    lines = [ln.strip() for ln in HO_A.read_text(encoding="utf-8").splitlines() if ln.strip()]
    nv, n_a, n_m = map(int, lines[0].split())
    eqs_a: list[tuple[int, int]] = []
    eqs_m: list[tuple[int, int]] = []
    hists_m: list[int] = []
    for ln in lines[1:]:
        tag, row_s, rhs_s, hid_s = ln.split()
        if tag == "A":
            eqs_a.append((int(row_s), int(rhs_s)))
        elif tag == "M":
            eqs_m.append((int(row_s), int(rhs_s)))
            hists_m.append(int(hid_s))
    assert len(eqs_a) == n_a == 3 and len(eqs_m) == n_m == 3
    bf_a = brute_force_gf2(nv, eqs_a)
    bf_m = brute_force_gf2(nv, eqs_m)
    assert bf_a == 2 and bf_m == 0, f"Brute-force GF(2) mismatch: A={bf_a}, M={bf_m}"
    # Verify exact XOR cancellation of rows in M (irreducible core 0b111):
    xor_rows = eqs_m[0][0] ^ eqs_m[1][0] ^ eqs_m[2][0]
    xor_rhs = eqs_m[0][1] ^ eqs_m[1][1] ^ eqs_m[2][1]
    assert xor_rows == 0 and xor_rhs == 1 and len(set(hists_m)) == 2

    d = json.loads(MAIN_A.read_text(encoding="utf-8"))
    e = json.loads(EYE_A.read_text(encoding="utf-8"))
    assert d["gates_ok"] == 7 and d["det_ok"] is True and d["all_ok"] is True
    assert e["live_handoff_ok"] is True and e["eye_all_ok"] is True

    a0 = d["a0_full"]
    a1 = d["a1_no_quar"]
    a2 = d["a2_no_shlt"]
    a3 = d["a3_no_vlt"]
    a4 = d["a4_no_mim"]
    a5 = d["a5_no_cred"]
    a6 = d["a6_no_bind"]

    # Verify A0 full organism end-to-end invariants
    assert a0["forage_a1_quar"] == 8 and a0["forage_a1_poison_leaked"] == 0
    assert a0["act_a1_unseen_l1"] == 0 and a0["act_a2_unseen_l1"] == 0 and a0["act_a2_woken"] == 2
    assert a0["gw_a1_acc_pm"] == 1000 and a0["gw_b_acc_pm"] == 1000 and a0["gw_vault_hits"] >= 1
    assert a0["mm_gw_a_sure_wires"] == 3 and a0["mm_gw_b_sure_wires"] == 3 and a0["mm_act_sure"] is True
    assert a0["cbwa_extracted_eqs"] == 6 and a0["cbwa_reg_a_models"] == bf_a and a0["cbwa_mixed_ab_models"] == bf_m
    assert (a0["shapley_phi_act"] + a0["shapley_phi_mm"] + a0["shapley_phi_gw"] + a0["shapley_phi_forage"]) == 24 * a0["shapley_grand_v"]
    assert a0["graph_built_from_act"] is True and a0["graph_corrupted_l1"] > 0 and a0["graph_post_repair_l1"] == 0 and a0["forage_post_verify_ok"] is True

    # Verify Eye triage on serialized organism handoff:
    #   Classical_Consistent=0, Impossible_Tapestry_Certified=5, Hidden_History_Stratified=3
    assert e["verdict_a"] == 0 and e["verdict_mix_untagged"] == 5 and e["untagged_core_size"] == 3 and e["untagged_dual_mask"] == 7
    assert e["verdict_mix_tagged"] == 3

    # Verify ALL 6 causal leave-one-organ-out ablations on World W
    assert a1["forage_a1_poison_leaked"] > 0 and a1["act_a1_unseen_l1"] > a0["act_a1_unseen_l1"] and a1["graph_built_from_act"] is False
    assert a2["act_a2_woken"] == 0 and a2["act_a2_ops"] > a0["act_a2_ops"]
    assert a3["gw_a2_resurr_pm"] < a0["gw_a2_resurr_pm"] and a3["gw_vault_hits"] == 0
    assert a4["cbwa_extracted_eqs"] == 0 and a4["shapley_phi_mm"] == 0
    assert a5["graph_post_repair_l1"] == a5["graph_corrupted_l1"] and a5["forage_post_verify_ok"] is False
    assert a6["cbwa_sensor_worlds"] == 8 and a0["cbwa_sensor_worlds"] == 2

    MAIN_B.unlink(missing_ok=True)
    HO_B.unlink(missing_ok=True)
    EYE_B.unlink(missing_ok=True)

    print("SEVEN_LAW_MINDS_A002_ORACLE_OK = true")
    print(f"dual_run_main_json_sha256 = {h_main_a}")
    print(f"dual_run_handoff_sha256   = {h_ho_a}")
    print(f"dual_run_eye_json_sha256  = {h_eye_a}")
    print(f"independent_gf2_bruteforce = (A:{bf_a}, MIX:{bf_m}, core_xor_rows={xor_rows}, core_xor_rhs={xor_rhs})")
    print(f"origin_root = {d['origin_root']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
