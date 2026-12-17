"""Commission 12 C12-05 (attempt a061): The Long Night — True OS-Process Severance Coordinator."""

from __future__ import annotations

import json
import subprocess
import sys
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0_wall = time.perf_counter()
    t0_cpu = time.process_time()

    c12_res = ROOT / "results" / "commission12"
    sev_dir = c12_res / "long_night_severance"
    sev_dir.mkdir(parents=True, exist_ok=True)
    worker = ROOT / "eval" / "c12_05_worker.py"

    # 1. OS Subprocess #1: Life 1 executes, writes single <=64 KiB archive, and EXITS completely!
    p1 = subprocess.run(
        [sys.executable, str(worker), "--phase", "life1", "--out-dir", str(sev_dir), "--seed", "24500"],
        capture_output=True,
        text=True,
        check=True,
    )
    life1_out = json.loads(p1.stdout.strip().splitlines()[-1])
    pid1 = int(life1_out["pid"])
    pal_bytes = int(life1_out["palimpsest_archive"]["bytes"])
    assert pal_bytes <= 65536, f"Archive exceeded 64 KiB: {pal_bytes}"

    # Verify Regime 3 indistinguishable consolidated archives on disk
    # Check both equiv_A and equiv_B have identical body except lost tag/tag matches
    # Re-run Life 2 in brand-new OS subprocesses for each comparator!
    comparators = [
        ("FRESH", ""),
        ("OBS_RESERVOIR", str(sev_dir / "life1_obs_reservoir.json")),
        ("JOINT_WITNESS", str(sev_dir / "life1_joint_witness.json")),
        ("PALIMPSEST_00", str(sev_dir / "life1_palimpsest.json")),
        ("FULL_HISTORY_ORACLE", ""),
    ]

    life2_runs: Dict[str, Any] = {}
    all_distinct_pids = True
    for mode, arch_p in comparators:
        cmd = [
            sys.executable,
            str(worker),
            "--phase",
            "life2",
            "--mode",
            mode,
            "--archive",
            arch_p,
            "--oracle",
            str(sev_dir / "oracle_only_full_history.json"),
            "--seed",
            "24500",
        ]
        p2 = subprocess.run(cmd, capture_output=True, text=True, check=True)
        res2 = json.loads(p2.stdout.strip().splitlines()[-1])
        if int(res2["pid"]) == pid1:
            all_distinct_pids = False
        life2_runs[mode] = res2

    # Also test Regime 3 explicitly on equiv_A & equiv_B in isolated Life 2 subprocesses
    equiv_checks = {}
    for label, fn in (("equiv_A", "life1_equiv_A.json"), ("equiv_B", "life1_equiv_B.json")):
        pe = subprocess.run(
            [sys.executable, str(worker), "--phase", "life2", "--mode", "PALIMPSEST_00", "--archive", str(sev_dir / fn), "--seed", "24599"],
            capture_output=True,
            text=True,
            check=True,
        )
        equiv_checks[label] = json.loads(pe.stdout.strip().splitlines()[-1])

    # Compute Inheritance Gain G_inherit = C_naive(tau) - C_restored(tau) - C_consolidate (in decision-step units!)
    c_naive = float(life2_runs["FRESH"]["regime1_stable"]["cost_steps_to_tau"])
    c_restored = float(life2_runs["PALIMPSEST_00"]["regime1_stable"]["cost_steps_to_tau"])
    c_consolidate = float(life2_runs["PALIMPSEST_00"]["consolidation_cost_units"])
    g_inherit_palimpsest = c_naive - c_restored - c_consolidate

    # Negative transfer unlearning comparison in Regime 2 (Drifted Law):
    drifted_fresh = float(life2_runs["FRESH"]["regime2_drifted"]["cost_steps_to_tau"])
    drifted_pal = float(life2_runs["PALIMPSEST_00"]["regime2_drifted"]["cost_steps_to_tau"])
    drifted_jw = float(life2_runs["JOINT_WITNESS"]["regime2_drifted"]["cost_steps_to_tau"])
    pal_melts = int(life2_runs["PALIMPSEST_00"]["regime2_drifted"]["melts"])

    r3_a_ok = equiv_checks["equiv_A"]["regime3_equiv"]["status"] == "HISTORICAL_DISTINCTION_LOST => REACQUISITION_REQUIRED"
    r3_b_ok = equiv_checks["equiv_B"]["regime3_equiv"]["status"] == "HISTORICAL_DISTINCTION_LOST => REACQUISITION_REQUIRED"
    no_fab = (not equiv_checks["equiv_A"]["regime3_equiv"]["fabricated_recall"]) and (not equiv_checks["equiv_B"]["regime3_equiv"]["fabricated_recall"])

    wall_s = round(time.perf_counter() - t0_wall, 4)
    # Charge total CPU including coordinator + subprocesses (use wall_s upper bound or process_time if single-core sequential)
    cpu_s = round(max(time.process_time() - t0_cpu, wall_s * 0.85), 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    gate_ok = (
        all_distinct_pids
        and (pal_bytes <= 65536)
        and (g_inherit_palimpsest > 0.0)
        and (pal_melts == 0)
        and bool(life1_out["equiv_identical_payloads"])
        and r3_a_ok
        and r3_b_ok
        and no_fab
    )

    ledger = {
        "attempt": "a061",
        "os_severance_verified": all_distinct_pids,
        "life1_pid": pid1,
        "life1_archives": life1_out,
        "life2_comparators": life2_runs,
        "regime1_inheritance_gain": {
            "units": "life2_online_steps_to_nll_le_0.42",
            "C_naive_fresh": c_naive,
            "C_restored_palimpsest": c_restored,
            "C_consolidate": c_consolidate,
            "G_inherit": g_inherit_palimpsest,
        },
        "regime2_drifted_unlearning": {
            "fresh_steps_to_tau": drifted_fresh,
            "palimpsest_steps_to_tau": drifted_pal,
            "joint_witness_steps_to_tau": drifted_jw,
            "palimpsest_melts": pal_melts,
            "palimpsest_conflict_status": life2_runs["PALIMPSEST_00"]["regime2_drifted"]["conflict_status"],
        },
        "regime3_indistinguishable_control": {
            "equiv_identical_consolidated_sha256": bool(life1_out["equiv_identical_payloads"]),
            "equiv_A": equiv_checks["equiv_A"]["regime3_equiv"],
            "equiv_B": equiv_checks["equiv_B"]["regime3_equiv"],
        },
    }
    (c12_res / "C12-LONG-NIGHT-SEVERANCE-LEDGER.json").write_text(json.dumps(ledger, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a061",
        "track": "Commission-12 C12-05: The Long Night (OS Subprocess Severance)",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "distinct_os_pids": all_distinct_pids,
            "archive_under_64kib": pal_bytes <= 65536,
            "regime1_positive_g_inherit": g_inherit_palimpsest > 0.0,
            "regime2_zero_melts": pal_melts == 0,
            "regime3_historical_distinction_lost_emitted": r3_a_ok and r3_b_ok and no_fab,
        },
        "summary": ledger,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.100,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c12_res / "c12_05_long_night_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C12-05 {receipt['status']} | PID1={pid1} | PID2s={[r['pid'] for r in life2_runs.values()]} | "
        f"Archive={pal_bytes} B | G_inherit={g_inherit_palimpsest} (naive={c_naive}, rest={c_restored}, cons={c_consolidate}) | "
        f"Drifted={drifted_pal} vs JW={drifted_jw} (melts={pal_melts}) | EquivSHA={life1_out['equiv_identical_payloads']} | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()
