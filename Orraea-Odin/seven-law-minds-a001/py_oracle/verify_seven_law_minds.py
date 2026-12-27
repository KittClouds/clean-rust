#!/usr/bin/env python3
"""Independent pure-Python oracle for SEVEN-LAW-MINDS-A001 (main 6-organ + companion Quantum Mind Eye)."""

import hashlib
import json
import subprocess
import sys
from pathlib import Path

OUT_DIR = Path(r"C:\orraea-odin-target\seven-law-minds-a001")
MAIN_EXE = OUT_DIR / "seven_law_minds_a001.exe"
EYE_EXE = OUT_DIR / "slm_eye_a001.exe"
MAIN_A = OUT_DIR / "report.json"
MAIN_B = OUT_DIR / "report_replay.json"
EYE_A = OUT_DIR / "eye_report.json"
EYE_B = OUT_DIR / "eye_report_replay.json"


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def brute_force_peres_mermin() -> tuple[int, int]:
    """Enumerate all 2^9 = 512 assignments for the 9-variable Peres-Mermin Magic Square."""
    eqs5 = [
        (0x007, 0),
        (0x038, 0),
        (0x1C0, 0),
        (0x049, 0),
        (0x092, 0),
    ]
    eq6 = (0x124, 1)
    c5 = 0
    c6 = 0
    for v in range(512):
        ok5 = all((bin(v & m).count("1") & 1) == rhs for m, rhs in eqs5)
        if ok5:
            c5 += 1
            if (bin(v & eq6[0]).count("1") & 1) == eq6[1]:
                c6 += 1
    return c5, c6


def main() -> int:
    assert MAIN_EXE.exists() and EYE_EXE.exists()

    # Dual-run main 6-organ crucible
    for out in (MAIN_A, MAIN_B):
        r = subprocess.run([str(MAIN_EXE), "--json", str(out)], capture_output=True, text=True)
        assert r.returncode == 0, f"Main run failed: {r.returncode}\n{r.stdout}\n{r.stderr}"
    h_main_a, h_main_b = sha256_file(MAIN_A), sha256_file(MAIN_B)
    assert h_main_a == h_main_b, f"Main dual-run mismatch: {h_main_a} != {h_main_b}"

    # Dual-run companion Quantum Mind Eye
    for out in (EYE_A, EYE_B):
        r = subprocess.run([str(EYE_EXE), str(out)], capture_output=True, text=True)
        assert r.returncode == 0, f"Eye run failed: {r.returncode}\n{r.stdout}\n{r.stderr}"
    h_eye_a, h_eye_b = sha256_file(EYE_A), sha256_file(EYE_B)
    assert h_eye_a == h_eye_b, f"Eye dual-run mismatch: {h_eye_a} != {h_eye_b}"

    d = json.loads(MAIN_A.read_text(encoding="utf-8"))
    e = json.loads(EYE_A.read_text(encoding="utf-8"))

    assert d["reactions_ok"] == 10 and d["det_ok"] is True and d["all_ok"] is True
    assert e["det_ok"] is True and e["all_ok"] is True

    # Independent Peres-Mermin 2^9 brute force vs CBWA-V2 + Quantum Mind Eye cross-check!
    pm5, pm6 = brute_force_peres_mermin()
    assert pm5 == 16 and pm6 == 0
    assert d["r06"]["pm5_models"] == pm5 and d["r06"]["pm6_models"] == pm6 and d["r06"]["pm6_xor_sat"] is False
    assert e["pm_lift_ok"] is True and e["specker_nolift_ok"] is True
    assert e["imposs_belnap"] == 3 and e["betti1_12ctx"] == 2
    assert e["tab_pm_ok"] == e["tab_pm_trials"] and e["tab_ghz_ok"] == e["tab_ghz_trials"]

    # R01 Forage -> ACT
    assert d["r01"]["forage_status"] == 1 and d["r01"]["forage_quarantined"] >= 1
    assert d["r01"]["act_clean_resid"] == 0 and d["r01"]["act_raw_resid"] > 0

    # R02 ACT <-> Mimesis
    assert d["r02"]["act_resid"] == 0 and d["r02"]["fwd_mm_sure"] is True and d["r02"]["fwd_mm_mistakes"] == 0
    assert d["r02"]["rev_mm_sure"] is True and d["r02"]["rev_transmute_ok"] is True and d["r02"]["rev_transmute_res"] == 0

    # R03 GW x ACT twin continual memory + honest XOR transmute boundary
    assert d["r03"]["gw_vault_on_res_pm"] > d["r03"]["gw_vault_off_res_pm"] and d["r03"]["gw_vault_hits"] >= 1
    assert d["r03"]["act_b_sheltered"] >= 1 and d["r03"]["act_a2_woken"] >= 1 and d["r03"]["act_a2_resid"] == 0
    assert d["r03"]["gw_transmute_ok"] is False

    # R04 Exact 4-organ Shapley efficiency (4! = 24)
    r4 = d["r04"]
    assert (r4["phi_act"] + r4["phi_mm"] + r4["phi_gw"] + r4["phi_dummy"]) == 24 * r4["grand_coalition_v"]
    assert r4["phi_act"] > 0 and r4["phi_mm"] > 0 and r4["phi_dummy"] == 0

    # R05 Credit compound repair + reversible target-prop + Forage verify
    assert d["r05"]["graph_fault_code"] == 7 and d["r05"]["graph_repaired_l1"] == 0 and d["r05"]["graph_base_l1"] > 0
    assert d["r05"]["rev_tp_stage_idx"] == 2 and d["r05"]["rev_tp_repaired_err"] == 0
    assert d["r05"]["forage_verify_st"] == 1 and d["r05"]["forage_verify_win"] == 1

    # R06 CBWA + Mimesis ODD_EVEN
    assert d["r06"]["unbound_worlds"] == 4 and d["r06"]["bound_worlds"] == 2 and d["r06"]["nuis_projected"] == 2
    assert d["r06"]["mm_odd_even_sure"] is True and d["r06"]["cbwa_valid_models"] == 16 and d["r06"]["cbwa_contra_models"] == 0

    # R07 Forensic audit
    r7 = d["r07"]
    assert r7["mm_sure"] is True and r7["mm_mistakes"] == 0 and r7["efficiency_exact"] is True
    assert r7["phi_clean_mm"] > 0 and r7["phi_gw_live"] > 0 and r7["phi_sabotaged"] < 0

    # R08 Full 7-organ loop & R09 Ablations & R10 Five honest walls
    assert d["r08"]["act_resid"] == 0 and d["r08"]["credit_repaired_l1"] == 0 and d["r08"]["cbwa_consistent_m"] == 4 and d["r08"]["cbwa_adversarial_m"] == 0
    assert d["r09"]["abl_forage_on_res"] == 0 and d["r09"]["abl_forage_off_res"] > 0
    assert d["r09"]["abl_cbwa_bound"] == 2 and d["r09"]["abl_cbwa_unbound"] == 4
    assert d["r09"]["abl_credit_base"] > 0 and d["r09"]["abl_credit_repaired"] == 0

    r10 = d["r10"]
    assert r10["w1_act_status"] == 5 and r10["w1_mm_sure"] is False
    assert r10["w2_forage_status"] == 5
    assert r10["w3_strict_status"] == 4 and r10["w3_selective_st"] == 1
    assert r10["w4_cbwa_models"] == 0 and r10["w4_cbwa_sat"] is False
    assert r10["w5_transmute_ok"] is False and r10["w5_transmute_st"] == 5

    MAIN_B.unlink(missing_ok=True)
    EYE_B.unlink(missing_ok=True)

    print("SEVEN_LAW_MINDS_A001_ORACLE_OK = true")
    print(f"dual_run_main_json_sha256 = {h_main_a}")
    print(f"dual_run_eye_json_sha256  = {h_eye_a}")
    print(f"independent_pm_2pow9 = (5eq:{pm5}, 6eq:{pm6}) <-> eye_imposs_belnap={e['imposs_belnap']} betti1={e['betti1_12ctx']}")
    print(f"origin_root = {d['origin_root']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
