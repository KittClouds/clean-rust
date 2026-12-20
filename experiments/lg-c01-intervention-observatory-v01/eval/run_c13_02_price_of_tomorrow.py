"""Commission 13 C13-02 (attempt a067): Price of Tomorrow Under True Severance & Rare-Event Quota."""

from __future__ import annotations

import json
import subprocess
import sys
import time
import tracemalloc
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0_wall = time.perf_counter()
    t0_cpu = time.process_time()

    c13_res = ROOT / "results" / "commission13"
    work_dir = c13_res / "price_of_tomorrow_sev"
    work_dir.mkdir(parents=True, exist_ok=True)
    worker = ROOT / "eval" / "c13_02_worker.py"

    # Separate OS Process 1: Life 1 generates equal-cap <=2,816 B archives & exits
    p1 = subprocess.run(
        [sys.executable, str(worker), "--phase", "life1", "--dir", str(work_dir), "--seed", "26200"],
        capture_output=True,
        text=True,
        check=True,
    )
    out1 = json.loads(p1.stdout.strip().splitlines()[-1])

    # Separate OS Process 2: Blind goals revealed only here, evaluates Life 2 recoverability & regret
    p2 = subprocess.run(
        [sys.executable, str(worker), "--phase", "life2", "--dir", str(work_dir), "--seed", "26200"],
        capture_output=True,
        text=True,
        check=True,
    )
    out2 = json.loads(p2.stdout.strip().splitlines()[-1])

    cpu_s = round(max(time.process_time() - t0_cpu, (time.perf_counter() - t0_wall) * 0.90), 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    pid_diff = int(out1["pid"]) != int(out2["pid"])
    hybrid = out2["policies"]["Hybrid_RareQuota"]
    dreamer = out2["policies"]["Dreamer"]
    minimalist = out2["policies"]["Minimalist"]
    impossible_ok = out2["impossible_identical_bytes"] and (out2["impossible_false_seals"] == 0)
    rare_quota_wins = hybrid["rare_retained"] == hybrid["rare_tot"] and dreamer["rare_retained"] == 0
    hybrid_beats_minimal = hybrid["struct_coverage_pct"] > minimalist["struct_coverage_pct"] + 40.0
    no_sig_ok = all(v["no_signal_false_seals"] == 0 for v in out2["policies"].values())

    gate_ok = pid_diff and impossible_ok and rare_quota_wins and hybrid_beats_minimal and no_sig_ok

    audit = {
        "attempt": "a067",
        "pid_life1": out1["pid"],
        "pid_life2": out2["pid"],
        "os_severance_verified": pid_diff,
        "byte_audit_sample_rare_world": out1["byte_audit_rare"],
        "life2_policy_matrix": out2["policies"],
        "impossible_history_control": {
            "identical_bytes": out2["impossible_identical_bytes"],
            "false_historical_seals": out2["impossible_false_seals"],
        },
    }
    (c13_res / "C13-PRICE-OF-TOMORROW-AUDIT.json").write_text(json.dumps(audit, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a067",
        "track": "Commission-13 C13-02: Price of Tomorrow Under True Severance",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "distinct_os_pids": pid_diff,
            "zero_false_historical_seals": out2["impossible_false_seals"] == 0,
            "protected_rare_quota_rescues_singletons": rare_quota_wins,
            "hybrid_beats_minimalist_structural": hybrid_beats_minimal,
            "zero_no_signal_false_seals": no_sig_ok,
        },
        "summary": audit,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.045,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c13_res / "c13_02_price_of_tomorrow_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C13-02 {receipt['status']} | PID1={out1['pid']} -> PID2={out2['pid']} | ImpFalse={out2['impossible_false_seals']} | CPU={cpu_s}s")
    for pol, r in out2["policies"].items():
        print(f"  {pol:16s} | B={r['mean_bytes']:6.1f} | struct={r['struct_coverage_pct']:5.2f}% | parity={r['parity_coverage_pct']:5.2f}% | rare={r['rare_singleton_recall']} | shuf={r['shuffled_struct_cov_pct']:5.2f}% | ns_fp={r['no_signal_false_seals']}")


if __name__ == "__main__":
    main()
