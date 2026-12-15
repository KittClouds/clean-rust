"""Machine preflight: memory, CPU, GPU, disk, software versions, background workload. Writes RESOURCE-PREFLIGHT.json."""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import os  # noqa: E402
import platform  # noqa: E402
import shutil  # noqa: E402
import subprocess  # noqa: E402
import time  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402
from es00.ledger import journal, now  # noqa: E402
from es00.supervisor import machine_memory  # noqa: E402


def cpu_probe():
    """Fixed single-thread integer workload; its time is a crude background-load indicator, repeated 5 times."""
    out = []
    for _ in range(5):
        t = time.perf_counter()
        s = 0
        for i in range(2_000_000):
            s += i * i % 7
        out.append(time.perf_counter() - t)
    return out


def main():
    import numpy
    import torch
    gpu = subprocess.run(["nvidia-smi", "--query-gpu=name,memory.used,memory.total,utilization.gpu", "--format=csv,noheader"],
                         capture_output=True, text=True).stdout.strip()
    tl = subprocess.run(["tasklist", "/fo", "csv", "/nh"], capture_output=True, text=True).stdout.splitlines()
    procs = []
    for ln in tl:
        parts = [p.strip('"') for p in ln.split('","')]
        if len(parts) >= 5:
            try:
                procs.append((parts[0], int(parts[4].replace(",", "").replace(" K", "").replace("\xa0", "").strip('"K '))))
            except ValueError:
                pass
    procs.sort(key=lambda x: -x[1])
    disks = {d: {"free_gib": shutil.disk_usage(d).free / 2**30, "total_gib": shutil.disk_usage(d).total / 2**30} for d in ("C:\\", "D:\\")}
    out = {"schema": "es00.resource_preflight/1", "utc": now(), "machine_memory_mib": machine_memory(),
           "cpu_logical": os.cpu_count(), "platform": platform.platform(), "processor": platform.processor(),
           "python": sys.version, "numpy": numpy.__version__, "torch": torch.__version__,
           "torch_threads": torch.get_num_threads(), "cuda_available": torch.cuda.is_available(),
           "gpu": gpu, "disks": disks, "bank": str(paths.BANK),
           "background_top10_working_set_kib": procs[:10], "background_process_count": len(procs),
           "cpu_probe_s": cpu_probe(),
           "effective_envelope": {"per_cell_cap_mib": 4096, "headroom_margin_mib": 1536,
                                  "note": "per-cell cap 4096 MiB stays under the 6 GiB incremental ceiling; headroom guard still applies"},
           "timing_classification": "provisional (busy host, memory load high, other GPU tenants)",
           "measurement_precision": {"wall": "time.perf_counter", "cpu": "os.times (100 ns ticks, coarse)",
                                     "memory": "GetProcessMemoryInfo polled every 50 ms plus self-reported peaks at exit"}}
    (paths.MAN / "RESOURCE-PREFLIGHT.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    journal("preflight", "done", f"avail phys {out['machine_memory_mib']['avail_phys_mib']:.0f} MiB, commit avail {out['machine_memory_mib']['commit_avail_mib']:.0f} MiB")
    print(json.dumps({k: out[k] for k in ("machine_memory_mib", "cpu_logical", "gpu", "disks", "cpu_probe_s")}, indent=1))


if __name__ == "__main__":
    main()
