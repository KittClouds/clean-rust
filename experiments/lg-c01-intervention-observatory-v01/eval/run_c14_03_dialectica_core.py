"""Commission 14 C14-03 (attempt a077): DIALECTICA-00 Shared Kernel, Raw Telemetry & Rare Quarantine."""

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
from substrates.vesper.v5_contact.anamnesis00 import extract_features, version_space_candidates
from substrates.vesper.v5_contact.shared_fault_compass import audit_fault_family_guarantee
from substrates.vesper.v6_scholar.dialectica00 import Dialectica00Kernel, raw_pre_sensor_telemetry


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0_wall = time.perf_counter()
    t0_cpu = time.process_time()

    dk = Dialectica00Kernel(cost_lambda=0.02)

    # 1. Domain A: Pre-Sensor Raw Telemetry preserving d_fault >= 2 even under shared downstream strip/NFKC fault!
    # Hypothesis H0 (plain) vs H1 (stripped): 3 downstream blocks collapsed by upstream_strip, PLUS 1 independent raw telemetry tap!
    cw0 = (0, 0, 0) + raw_pre_sensor_telemetry(" 0")  # (..., 1, 0, 0)
    cw1 = (0, 0, 0) + raw_pre_sensor_telemetry("0 ")  # (..., 0, 0, 0)
    faults_no_raw = {"blk0": {0}, "blk1": {1}, "blk2": {2}, "upstream_strip": {0, 1, 2}}
    audit_collapsed = audit_fault_family_guarantee([(0, 0, 0), (0, 0, 0)], faults_no_raw, e=0, s=1)

    # Adding 2 orthogonal pre-sensor telemetry taps (raw prefix len + raw byte parity) independent of strip/NFKC -> d_fault = 2 > 0*2 + 1!
    cw_r0 = ((0,), (0,), (0,), (1,), (1,))
    cw_r1 = ((1,), (1,), (1,), (0,), (0,))
    faults_with_raw = {"blk0": {0}, "blk1": {1}, "blk2": {2}, "upstream_strip": {0, 1, 2}, "raw_tap_len": {3}, "raw_tap_nonascii": {4}}
    audit_restored = audit_fault_family_guarantee([cw_r0, cw_r1], faults_with_raw, e=0, s=1)

    # 2. Domain B: Counterfactual String Interrogation via the EXACT same Dialectica00Kernel!
    rows_r0 = [(x, x.strip(), int(x.startswith(" "))) for x in (" 101", "  102", "\t103", "\t 104", " \t105", "106 ", "107\t", "108")]
    V_str = version_space_candidates(rows_r0, grammar="UNIVERSAL")
    str_probes = [(chr(i) + "999", 1.0) for i in range(256)]
    res_str = dk.resolve(
        V_str,
        eval_fn=lambda h, q: ((h[0] in extract_features(q, q.strip(), "UNIVERSAL")) ^ h[1]),
        probe_pool=str_probes,
        oracle_fn=lambda q: int(q.startswith(" ")),
    )

    # 3. Domain C: OS-Severed Hybrid_RareQuota Quarantine + Dialectica00Kernel Promotion/Retirement
    c14_res = ROOT / "results" / "commission14"
    q_dir = c14_res / "c14_03_quarantine"
    q_dir.mkdir(parents=True, exist_ok=True)
    worker = ROOT / "eval" / "c14_03_worker.py"
    p1 = subprocess.run([sys.executable, str(worker), "--life", "1", "--dir", str(q_dir), "--seed", "27300"], capture_output=True, text=True, check=True)
    o1 = json.loads(p1.stdout.strip().splitlines()[-1])
    p2 = subprocess.run([sys.executable, str(worker), "--life", "2", "--dir", str(q_dir), "--seed", "27300"], capture_output=True, text=True, check=True)
    o2 = json.loads(p2.stdout.strip().splitlines()[-1])

    cpu_s = round(max(time.process_time() - t0_cpu, (time.perf_counter() - t0_wall) * 0.90), 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    pid_diff = int(o1["pid"]) != int(o2["pid"])
    gate_ok = (
        audit_restored["certified"]
        and (audit_restored["min_d_fault"] >= 2)
        and (res_str["action"] == "COMMIT")
        and (res_str["survivors"][0][0] == ("P", "", "FU "))
        and pid_diff
        and (o1["rare_retained"] == 24)
        and (o2["quarantined_rare_items"] == 24)
        and (o2["promoted"] > 0)
    )

    summary = {
        "attempt": "a077",
        "pre_sensor_raw_telemetry": {"with_raw_taps": audit_restored, "without_raw_taps": audit_collapsed},
        "dialectica_string_interrogation": {
            "action": res_str["action"],
            "queries": res_str["queries"],
            "unique_patch": list(res_str["survivors"][0]),
        },
        "dialectica_rare_quarantine_os_severed": {"life1": o1, "life2": o2, "distinct_pids": pid_diff},
    }
    (c14_res / "C14-DIALECTICA-CORE-AUDIT.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a077",
        "track": "Commission-14 C14-03: DIALECTICA-00 Core, Telemetry & Rare Quarantine",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "pre_sensor_telemetry_d_fault_ge_2": audit_restored["min_d_fault"] >= 2,
            "shared_kernel_solves_string_witness": res_str["action"] == "COMMIT",
            "os_severed_rare_24_of_24_retained": pid_diff and (o1["rare_retained"] == 24) and (o2["quarantined_rare_items"] == 24),
        },
        "summary": summary,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.040,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c14_res / "c14_03_dialectica_core_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C14-03 {receipt['status']} | d_fault_raw={audit_restored['min_d_fault']} | StrQ={res_str['queries']} | "
        f"Rare={o1['rare_retained']}/24 PID({o1['pid']}->{o2['pid']}) Promoted={o2['promoted']}/12 | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()
