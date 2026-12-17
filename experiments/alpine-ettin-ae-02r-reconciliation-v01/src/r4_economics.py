"""AE-02R R4: separate single-request latency from batch throughput.

Each condition runs in three fresh processes (5 warm-ups, 30 timed repeats).
Everything is marked PROVISIONAL when host CPU load is 15 % or more.
"""
from __future__ import annotations

import ctypes
import ctypes.wintypes as wt
import io
import json
import os
import random
import statistics
import subprocess
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parents[1]
POPS = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02\open_populations")
BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02R")
CKPT = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02\checkpoints")
PROBE_EXE = HERE / "s0probe" / "target" / "release" / "ae02r-s0probe.exe"
SPECS = [f"{m}:{d}:{b}" for m in ("C7", "H3") for d in ("cpu", "cuda") for b in (1, 64)]


def host_busy(sample: float = 1.0) -> float:
    def times():
        idle, kernel, user = wt.FILETIME(), wt.FILETIME(), wt.FILETIME()
        ctypes.windll.kernel32.GetSystemTimes(ctypes.byref(idle), ctypes.byref(kernel), ctypes.byref(user))
        return [(t.dwHighDateTime << 32) | t.dwLowDateTime for t in (idle, kernel, user)]
    a = times()
    time.sleep(sample)
    b = times()
    total = (b[1] - a[1]) + (b[2] - a[2])
    return 100.0 * (1 - (b[0] - a[0]) / total) if total else 0.0


def quantiles(xs):
    s = sorted(xs)
    return {"median_ms": round(statistics.median(s), 4), "p95_ms": round(s[int(0.95 * (len(s) - 1))], 4)}


def peak_working_set_mib() -> float:
    class Counters(ctypes.Structure):
        _fields_ = [("cb", wt.DWORD), ("PageFaultCount", wt.DWORD)] + [(n, ctypes.c_size_t) for n in (
            "PeakWorkingSetSize", "WorkingSetSize", "QuotaPeakPagedPoolUsage", "QuotaPagedPoolUsage",
            "QuotaPeakNonPagedPoolUsage", "QuotaNonPagedPoolUsage", "PagefileUsage", "PeakPagefileUsage")]
    c = Counters(cb=ctypes.sizeof(Counters))
    kernel32 = ctypes.windll.kernel32
    kernel32.GetCurrentProcess.restype = wt.HANDLE
    kernel32.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.c_void_p, wt.DWORD]
    kernel32.K32GetProcessMemoryInfo(kernel32.GetCurrentProcess(), ctypes.byref(c), c.cb)
    return round(c.PeakWorkingSetSize / 2**20, 1)


def worker(spec: str) -> None:
    import torch
    torch.set_num_threads(4)
    sys.path.insert(0, str(HERE.parent / "alpine-ettin-ae-02-geometry-of-meaning-v01" / "python"))
    model_name, dev, batch = spec.split(":")
    batch = int(batch)
    if model_name == "C7":
        from ae02.encoding import AE02Vocabulary
        from ae02.equivariant_organ import EquivariantEdgeOrgan
        from ae02.functional_factorial import execute_ast_batch
        m = EquivariantEdgeOrgan(edge_dim=24, executor_mode="FX1").to(dev)
        m.load_state_dict(torch.load(CKPT / "C7_EQUIV_EDGE__FX1__episode_local__s20261207.pt", map_location=dev))
        eps = [json.loads(l) for l in open(POPS / "ae02_select.jsonl", encoding="utf-8")]
        eps = [e for e in eps if e["level"] == "L1"][:batch]
        vocab = AE02Vocabulary()

        def call():
            execute_ast_batch(m, eps, vocab=vocab, device=dev, factorial_mode="FX1")
    else:
        sys.path.insert(0, str(HERE / "src"))
        from r1r2_continuity import load_model, make_event, to_batch, OPS
        m = load_model(20261207).to(dev)
        rng = random.Random(0)
        b = to_batch([make_event(rng, 0, OPS["SWAP"]) for _ in range(batch)])
        b = {k: (v.to(dev) if hasattr(v, "to") else v) for k, v in b.items()}
        state = m.init_three_clock_state(batch, dev)

        def call():
            m.step_experience(b, init_state=state, trust_gated_plasticity=True)

    times = []
    with torch.no_grad():
        for i in range(35):
            if dev == "cuda":
                torch.cuda.synchronize()
            t0 = time.perf_counter()
            call()
            if dev == "cuda":
                torch.cuda.synchronize()
            if i >= 5:
                times.append((time.perf_counter() - t0) * 1000)
    print(json.dumps({"times_ms": times, "peak_working_set_mib": peak_working_set_mib(),
                      "peak_vram_mib": round(torch.cuda.max_memory_allocated() / 2**20, 2) if dev == "cuda" else 0.0}))


def cold_child(path: str) -> None:
    """Fresh process: import, load weights, restore a state bundle, exit."""
    import torch
    sys.path.insert(0, str(HERE.parent / "alpine-ettin-ae-02-geometry-of-meaning-v01" / "python"))
    sys.path.insert(0, str(HERE / "src"))
    from r1r2_continuity import load_model
    load_model(20261207)
    torch.load(io.BytesIO(Path(path).read_bytes()), weights_only=True)


def main() -> None:
    import torch
    env = {**os.environ, "PYTHONDONTWRITEBYTECODE": "1", "OMP_NUM_THREADS": "4"}
    out = {"schema": "ae02r.r4_economics/1", "host_cpu_busy_pre_pct": round(host_busy(), 1), "conditions": {}}
    for spec in SPECS:
        runs = []
        for _ in range(3):
            r = subprocess.run([sys.executable, __file__, "worker", spec], capture_output=True, text=True, env=env, timeout=600)
            if r.returncode:
                runs = [{"error": r.stderr[-600:]}]
                break
            runs.append(json.loads(r.stdout.strip().splitlines()[-1]))
        if "error" in runs[0]:
            out["conditions"][spec] = runs[0]
            continue
        times = [t for run in runs for t in run["times_ms"]]
        batch = int(spec.split(":")[2])
        q = quantiles(times)
        out["conditions"][spec] = {**q, "amortised_per_episode_ms": round(q["median_ms"] / batch, 4),
                                   "peak_working_set_mib": max(r["peak_working_set_mib"] for r in runs),
                                   "peak_vram_mib": max(r["peak_vram_mib"] for r in runs)}
    # ExactS0v2: in-process per-request latency, three processes over SELECT.
    us = []
    for k in range(3):
        dst = BANK / f"r4_exact_{k}.jsonl"
        subprocess.run([str(PROBE_EXE), str(POPS / "ae02_select.jsonl"), str(dst)], check=True)
        us += [json.loads(l)["us"] / 1000 for l in open(dst, encoding="utf-8")]
    out["conditions"]["ExactS0v2:cpu:1"] = quantiles(us)
    # State serialisation, restore, and cold process start.
    d_state = {"e_fast": torch.zeros(1, 8, 480), "e_slow": torch.zeros(1, 8, 480), "d": torch.zeros(1, 8, 3)}
    sys.path.insert(0, str(HERE.parent / "alpine-ettin-ae-02-geometry-of-meaning-v01" / "python"))
    sys.path.insert(0, str(HERE / "src"))
    from r1r2_continuity import load_model
    real = load_model(20261207).init_three_clock_state(1, "cpu")
    d_state = {f"s{i}": v for i, v in enumerate(real.values() if isinstance(real, dict) else real) if hasattr(v, "shape")} or d_state
    ser, deser = [], []
    for _ in range(30):
        t0 = time.perf_counter()
        buf = io.BytesIO()
        torch.save(d_state, buf)
        ser.append((time.perf_counter() - t0) * 1000)
        t0 = time.perf_counter()
        torch.load(io.BytesIO(buf.getvalue()), weights_only=True)
        deser.append((time.perf_counter() - t0) * 1000)
    state_path = BANK / "r4_state.pt"
    state_path.write_bytes(buf.getvalue())
    cold = []
    for _ in range(3):
        t0 = time.perf_counter()
        subprocess.run([sys.executable, __file__, "cold", str(state_path)], check=True, env=env, capture_output=True)
        cold.append((time.perf_counter() - t0) * 1000)
    out["state"] = {"bytes": len(buf.getvalue()), "serialise": quantiles(ser), "restore": quantiles(deser), "cold_process_to_restored_ms": quantiles(cold)}
    out["host_cpu_busy_post_pct"] = round(host_busy(), 1)
    out["status"] = "PROVISIONAL_BUSY_HOST" if max(out["host_cpu_busy_pre_pct"], out["host_cpu_busy_post_pct"]) >= 15 else "QUIET_HOST"
    # Fit cost: only what file timestamps preserve (not isolated wall-clock per model).
    ck = sorted(CKPT.glob("*.pt"), key=lambda p: p.stat().st_mtime)
    out["fit_cost_from_timestamps"] = {"checkpoints": len(ck), "first_to_last_checkpoint_s": round(ck[-1].stat().st_mtime - ck[0].stat().st_mtime, 1),
                                       "bytes_total": sum(p.stat().st_size for p in ck), "per_model_fit_seconds": "not recorded by AE-02"}
    (HERE / "receipts" / "R4-ECONOMICS-RECEIPT.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    print(json.dumps(out, indent=1))


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "worker":
        worker(sys.argv[2])
    elif len(sys.argv) > 1 and sys.argv[1] == "cold":
        cold_child(sys.argv[2])
    else:
        main()
