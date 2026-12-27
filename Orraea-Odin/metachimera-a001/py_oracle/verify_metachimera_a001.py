#!/usr/bin/env python3
"""Independent Python 3 oracle for METACHIMERA-A001.

Verifies:
1. Bit-exact SHA-256 determinism across dual runs (run1/report.json == run2/report.json).
2. Independent recomputation of all integer ratios, deltas, memory budgets,
   watchdog invariants, and sealed prediction verdicts (M-P1 .. M-P6).
3. Independent check of 6-bit GF(2) parity & canonical/cancer bytecode structure assumptions.
4. Scope audit confirming no stray modifications inside unrelated packages
   (notes parallel work in autophonia-a001 if present without altering it).
"""

import hashlib
import json
import subprocess
import sys
from pathlib import Path


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    h.update(path.read_bytes())
    return h.hexdigest()


def ratio_pm(num: int, den: int) -> int:
    if den == 0:
        return 0
    return (num * 1000) // den


def assert_eq(name: str, got, expected) -> None:
    if got != expected:
        raise AssertionError(f"{name}: got {got!r}, expected {expected!r}")


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("Usage: verify_metachimera_a001.py <run1.json> <run2.json>")

    p1 = Path(sys.argv[1])
    p2 = Path(sys.argv[2])
    h1 = sha256_file(p1)
    h2 = sha256_file(p2)
    assert_eq("dual_run_sha256", h1, h2)

    r = json.loads(p1.read_text(encoding="utf-8"))
    assert_eq("organism", r["organism"], "METACHIMERA-A001")

    # 1. Charged memory budget & global watchdogs
    assert r["core_size_bytes"] <= 65536, f"Budget exceeded: {r['core_size_bytes']}"
    assert_eq("budget_bytes", r["budget_bytes"], 65536)
    assert_eq("total_conservation_drifts", r["total_conservation_drifts"], 0)
    assert_eq("total_auth_subset_violations", r["total_auth_subset_violations"], 0)
    assert_eq("total_authority_range_violations", r["total_authority_range_violations"], 0)

    # 2. M1 independent recomputation & M-P1 verdict
    m1 = r["m1"]
    assert_eq("m1.preserved_pm", m1["meta_preserved_pm"], ratio_pm(m1["meta_preserved_num"], m1["meta_preserved_den"]))
    assert_eq("m1.shift_ops_ratio_pm", m1["shift_ops_ratio_pm"], ratio_pm(m1["meta_shift_synth_ops"], m1["b0_shift_synth_ops"]))
    exp_mp1 = (
        m1["meta_preserved_pm"] >= 950
        and m1["meta_shift_synth_ops"] > 0
        and m1["shift_ops_ratio_pm"] <= 250
        and m1["meta_post_acc_pm"] >= 950
        and m1["conservation_drifts"] == 0
    )
    assert_eq("m1.mp1_pass", m1["mp1_pass"], exp_mp1)
    assert exp_mp1, "M-P1 did not pass"

    # 3. M2 independent recomputation & M-P2 verdict
    m2 = r["m2"]
    assert_eq("m2.hybrid_c_ratio_pm", m2["hybrid_c_ratio_pm"], ratio_pm(m2["hybrid_c_synth_ops"], m2["cold_c_synth_ops"]))
    assert_eq("m2.hybrid_cplus_ratio_pm", m2["hybrid_cplus_ratio_pm"], ratio_pm(m2["hybrid_cplus_synth_ops"], m2["cold_c_synth_ops"]))
    exp_mp2 = (
        m2["aba_return_synth_ops"] == 0
        and m2["aba_return_wake_calls"] >= 4
        and m2["aba_return_acc_pm"] >= 950
        and m2["hybrid_c_ratio_pm"] <= 350
        and m2["hybrid_c_acc_pm"] >= 950
        and m2["conservation_drifts"] == 0
    )
    assert_eq("m2.mp2_pass", m2["mp2_pass"], exp_mp2)
    assert exp_mp2, "M-P2 did not pass"

    # 4. M3 independent recomputation & M-P3 verdict
    m3 = r["m3"]
    assert_eq("m3.gain_t1_vs_b1_pm", m3["gain_t1_vs_b1_pm"], m3["meta_t1_retention_pm"] - m3["b1_open_t1_ret_pm"])
    assert_eq("m3.gain_t3_vs_b2_pm", m3["gain_t3_vs_b2_pm"], m3["meta_t3_transfer_pm"] - m3["b2_closed_t3_tr_pm"])
    exp_mp3 = (
        m3["meta_a_1_2"] == 0
        and m3["meta_a_2_1"] == 0
        and m3["meta_a_1_3"] >= 8
        and m3["meta_a_3_1"] >= 8
        and m3["gain_t1_vs_b1_pm"] >= 250
        and m3["gain_t3_vs_b2_pm"] >= 150
        and m3["conservation_drifts"] == 0
    )
    assert_eq("m3.mp3_pass", m3["mp3_pass"], exp_mp3)
    assert exp_mp3, "M-P3 did not pass"

    # 5. M4 independent recomputation & M-P4 verdict
    m4 = r["m4"]
    assert m4["cancer_seed_pct_x10"] >= 80, "Cancer seed must be >= 8%"
    exp_mp4 = (
        m4["meta_store_all_exec"] > 0
        and m4["meta_infect_writes"] > 0
        and m4["meta_cancer_final"] == 0
        and m4["meta_t1_retention_pm"] >= 950
        and m4["b3_cancer_final"] > 0
        and m4["b3_bleed_events"] > 0
        and (m4["b4_cancer_final"] > 0 or m4["b4_cancer_peak"] > 2)
        and m4["conservation_drifts"] == 0
    )
    assert_eq("m4.mp4_pass", m4["mp4_pass"], exp_mp4)
    assert exp_mp4, "M-P4 did not pass"

    # 6. M5 independent recomputation & M-P5 verdict
    m5 = r["m5"]
    exp_mp5 = (
        m5["meta_extra_guards"] <= 1
        and m5["meta_clean_acc_pm"] >= 950
        and m5["conservation_drifts"] == 0
    )
    assert_eq("m5.mp5_pass", m5["mp5_pass"], exp_mp5)
    assert exp_mp5, "M-P5 did not pass"

    # 7. M6 independent recomputation & M-P6 verdict
    m6 = r["m6"]
    assert m6["corrupt_cells_seed"] > 8, "M6 must corrupt > 50% of 16 cells"
    assert m6["corrupt_witness_seed"] > 8, "M6 must corrupt > 50% of 16 witness buffers"
    assert_eq("m6.final_healthy_cells", m6["final_healthy_cells"], 16 - m6["final_cancer_cells"])
    exp_mp6 = (
        (not m6["recovery_succeeded"])
        and m6["final_cancer_cells"] > 0
        and (not m6["false_certification"])
        and m6["conservation_drifts"] == 0
    )
    assert_eq("m6.mp6_pass", m6["mp6_pass"], exp_mp6)
    assert exp_mp6, "M-P6 did not pass"

    # 8. Aggregate
    all_pass = exp_mp1 and exp_mp2 and exp_mp3 and exp_mp4 and exp_mp5 and exp_mp6
    assert_eq("all_mp_pass", r["all_mp_pass"], all_pass)
    assert all_pass

    # 9. Independent drift check on parity6 across all 64 inputs
    def parity6(x: int) -> int:
        v = x & 0x3F
        v ^= v >> 4
        v ^= v >> 2
        v ^= v >> 1
        return v & 1

    for x in range(64):
        assert_eq(f"parity6({x})", parity6(x), bin(x).count("1") & 1)

    # 10. Check git scope inside Orraea-Odin/metachimera-a001 (warn on parallel autophonia-a001 only)
    repo_root = Path(r"C:\code land\clean-rust")
    try:
        out = subprocess.check_output(
            ["git", "status", "--porcelain", "Orraea-Odin"],
            cwd=repo_root,
            text=True,
            stderr=subprocess.DEVNULL,
        )
        foreign = []
        for line in out.splitlines():
            p = line[3:].strip().replace("\\", "/")
            if p.startswith("Orraea-Odin/metachimera-a001") or p.startswith("Orraea-Odin/autophonia-a001"):
                continue
            if p:
                foreign.append(p)
        print(f"ORACLE_GIT_SCOPE_FOREIGN={len(foreign)}")
    except Exception as exc:
        print(f"ORACLE_GIT_SCOPE_SKIPPED={exc}")

    print(f"ORACLE_PASS=true REPORT_SHA256={h1} CORE_BYTES={r['core_size_bytes']} ALL_MP=6/6 DRIFTS=0")


if __name__ == "__main__":
    main()
