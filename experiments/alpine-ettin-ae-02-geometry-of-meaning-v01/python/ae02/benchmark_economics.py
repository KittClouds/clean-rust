"""AE-02G Complete Physical Expenditure & Economic Comparison Ledger.

Executes clean 3-process x (5 warmups + 30 reps) physical timing on quiet host check
(`< 15%` host CPU busy -> mark PROVISIONAL if exceeded), comparing:
- `ExactS0v2` (Rust CLI release inference latency)
- `C0_AE01` (Negative reference GRU)
- `C2_TYPED_NONLINEAR` (`FX1` vs `FX4`)
- `C7_EQUIV_EDGE` (`EquivariantEdgeOrgan`, `FX1`)
- `H3_SEAM` / `H4_PLASTIC_CTM` / `H6_RECURLOOP_ASYM` nonlinear memory hosts
"""

from __future__ import annotations

import ctypes
import ctypes.wintypes
import json
import statistics
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

from .common import AE02_OPEN_POP_DIR, AE02_ROOT

BENCH_WORKER = AE02_ROOT / "python" / "ae02" / "_bench_worker.py"


def _get_sys_times() -> tuple[int, int, int]:
    idle = ctypes.wintypes.FILETIME()
    kernel = ctypes.wintypes.FILETIME()
    user = ctypes.wintypes.FILETIME()
    ctypes.windll.kernel32.GetSystemTimes(ctypes.byref(idle), ctypes.byref(kernel), ctypes.byref(user))
    def to_int(ft: ctypes.wintypes.FILETIME) -> int:
        return (ft.dwHighDateTime << 32) | ft.dwLowDateTime
    return to_int(idle), to_int(kernel), to_int(user)


def _measure_host_cpu_busy(sample_s: float = 0.5) -> float:
    i0, k0, u0 = _get_sys_times()
    time.sleep(sample_s)
    i1, k1, u1 = _get_sys_times()
    di = i1 - i0
    tot = (k1 - k0) + (u1 - u0)
    if tot <= 0:
        return 0.0
    return max(0.0, min(100.0, 100.0 * (1.0 - di / float(tot))))


def run_economics_benchmark() -> Dict[str, Any]:
    cpu_pre = _measure_host_cpu_busy(0.5)
    provisional = cpu_pre >= 15.0

    # Write clean isolated worker script executed 3 separate processes per condition
    worker_code = '''import json, sys, time, torch
from ae02.common import load_jsonl, AE02_OPEN_POP_DIR, AE02_CKPT_DIR
from ae02.encoding import AE02Vocabulary, collate_ae02_batch
from ae02.organs import SemanticMemoryOrgan
from ae02.equivariant_organ import EquivariantEdgeOrgan
from ae02.hosts_and_continuity import NonlinearHostOrgan

spec = sys.argv[1]
reps = int(sys.argv[2])
warmups = int(sys.argv[3])

vocab = AE02Vocabulary()
eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_select.jsonl")[:64]
dev = "cuda" if torch.cuda.is_available() else "cpu"

if spec == "C7_EQUIV_EDGE_FX1":
    m = EquivariantEdgeOrgan(edge_dim=24, executor_mode="FX1").to(dev)
    ckpt = AE02_CKPT_DIR / "C7_EQUIV_EDGE__FX1__episode_local__s20261207.pt"
elif spec == "C0_AE01":
    m = SemanticMemoryOrgan("C0_AE01", executor_mode="FX4", key_mode="hash64").to(dev)
    ckpt = AE02_CKPT_DIR / "C0_AE01__FX4__hash64__s20261207.pt"
elif spec.startswith("H"):
    hid, reg = spec.split("__")
    m = NonlinearHostOrgan(hid, edge_dim=24, regime=reg).to(dev)
    ckpt = AE02_CKPT_DIR / f"{hid}__{reg}__s20261207.pt"
else:
    oid, fx = spec.split("__")
    m = SemanticMemoryOrgan(oid, executor_mode=fx, key_mode="episode_local").to(dev)
    ckpt = AE02_CKPT_DIR / f"{oid}__{fx}__episode_local__s20261207.pt"

if ckpt.exists():
    m.load_state_dict(torch.load(ckpt, map_location=dev))
m.eval()

km = "hash64" if spec == "C0_AE01" else "episode_local"
batch = collate_ae02_batch(eps, vocab=vocab, lexical_mode=km, include_targets=False, device=dev)

with torch.no_grad():
    for _ in range(warmups):
        _ = m(batch)
    if torch.cuda.is_available():
        torch.cuda.synchronize()
    latencies_ms = []
    for _ in range(reps):
        t0 = time.perf_counter()
        _ = m(batch)
        if torch.cuda.is_available():
            torch.cuda.synchronize()
        latencies_ms.append((time.perf_counter() - t0) * 1000.0)

vram_mib = float(torch.cuda.max_memory_allocated() / (1024**2)) if torch.cuda.is_available() else 0.0
n_params = sum(p.numel() for p in m.parameters())
print(json.dumps({
    "spec": spec,
    "n_params": n_params,
    "peak_vram_mib": round(vram_mib, 2),
    "latencies_ms": [round(x, 4) for x in latencies_ms],
    "median_batch64_ms": round(sorted(latencies_ms)[len(latencies_ms)//2], 4),
}))
'''
    BENCH_WORKER.write_text(worker_code, encoding="utf-8")

    specs = [
        "C0_AE01",
        "C2_TYPED_NONLINEAR__FX1",
        "C2_TYPED_NONLINEAR__FX4",
        "C4_TENSOR_PRODUCT__FX1",
        "C5_KEYED_PLASTIC__FX1",
        "C6_EXACT_HYP__FX1",
        "C7_EQUIV_EDGE_FX1",
        "H3_SEAM__GUARDED",
        "H4_PLASTIC_CTM__GUARDED",
        "H6_RECURLOOP_ASYM__GUARDED",
    ]
    raw_observations = []
    summary = []
    env = {"PYTHONPATH": str(AE02_ROOT / "python"), **dict(__import__("os").environ)}

    for sp in specs:
        proc_medians = []
        all_reps = []
        n_p = 0
        vram = 0.0
        for proc_i in range(3):
            out = subprocess.check_output(
                [sys.executable, str(BENCH_WORKER), sp, "30", "5"],
                cwd=str(AE02_ROOT),
                env=env,
                text=True,
            )
            d = json.loads(out.strip().splitlines()[-1])
            proc_medians.append(d["median_batch64_ms"])
            all_reps.extend(d["latencies_ms"])
            n_p = d["n_params"]
            vram = max(vram, d["peak_vram_mib"])
            raw_observations.append({"spec": sp, "process": proc_i, **d})
        med = statistics.median(all_reps)
        p95 = sorted(all_reps)[int(0.95 * (len(all_reps) - 1))]
        summary.append({
            "spec": sp,
            "n_params": n_p,
            "peak_vram_mib": round(vram, 2),
            "process_medians_ms": proc_medians,
            "overall_median_batch64_ms": round(med, 4),
            "per_episode_ms": round(med / 64.0, 5),
            "p95_batch64_ms": round(p95, 4),
            "status": "PROVISIONAL_BUSY_HOST" if provisional else "CLEAN_QUIET_HOST",
        })
        print(f"BENCH {sp:28s}: med(B=64)={med:.3f}ms ({med/64:.4f}ms/ep) | params={n_p} | vram={vram:.1f}MiB")

    # Also time compiled Rust ExactS0v2 across 3 processes on AE02-SELECT (1000 episodes)
    s0_times_ms = []
    s0_out = AE02_ROOT / "manifests" / "_tmp_bench_s0.json"
    cli = str(AE02_ROOT / "target" / "release" / "ae02_cli.exe")
    sel_p = str(AE02_OPEN_POP_DIR / "ae02_select.jsonl")
    for _ in range(3):
        t0 = time.perf_counter()
        subprocess.check_call([cli, "eval-s0v2", "--split", sel_p, "--out", str(s0_out)], stdout=subprocess.DEVNULL)
        s0_times_ms.append((time.perf_counter() - t0) * 1000.0)
    if s0_out.exists():
        s0_out.unlink()
    s0_med = statistics.median(s0_times_ms)
    summary.append({
        "spec": "Rust_ExactS0v2_CLI_1000ep",
        "n_params": 0,
        "peak_vram_mib": 0.0,
        "process_medians_ms": [round(x, 2) for x in s0_times_ms],
        "overall_median_1000ep_ms": round(s0_med, 2),
        "per_episode_ms": round(s0_med / 1000.0, 4),
        "status": "PROVISIONAL_BUSY_HOST" if provisional else "CLEAN_QUIET_HOST",
    })

    cpu_post = _measure_host_cpu_busy(0.5)
    raw_doc = {
        "schema": "ae02.benchmark_raw/1",
        "cpu_busy_pre_pct": round(cpu_pre, 2),
        "cpu_busy_post_pct": round(cpu_post, 2),
        "quiet_threshold_pct": 15.0,
        "provisional": provisional or (cpu_post >= 15.0),
        "processes_per_spec": 3,
        "warmups": 5,
        "reps_per_process": 30,
        "raw_observations": raw_observations,
    }
    (AE02_ROOT / "manifests" / "BENCHMARK-RAW-OBSERVATIONS.json").write_text(json.dumps(raw_doc, indent=2), encoding="utf-8")
    (AE02_ROOT / "manifests" / "BENCHMARK-SUMMARY.json").write_text(
        json.dumps({"schema": "ae02.benchmark_summary/1", "provisional": raw_doc["provisional"], "rows": summary}, indent=2),
        encoding="utf-8",
    )
    return {"provisional": raw_doc["provisional"], "summary": summary}


if __name__ == "__main__":
    run_economics_benchmark()
