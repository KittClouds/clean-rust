"""Measure First Light's pure adapter test without opening model assets."""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "python"))


def run(output_path: Path) -> dict:
    from chimera_neural.resource_metrics import process_host_snapshot

    start_mem = process_host_snapshot()
    wall_start, cpu_start = time.perf_counter(), time.process_time()
    from chimera_neural.first_light import _resource_snapshot, _self_test

    _self_test()
    import torch
    cuda_initialized = bool(torch.cuda.is_initialized())
    cpu_seconds = time.process_time() - cpu_start
    wall_seconds = time.perf_counter() - wall_start
    end_mem = _resource_snapshot(output_path)
    return {
        "format": "CHIMERA_FIRST_LIGHT_PURE_ADAPTER_SELFTEST_V02",
        "status": "PASS" if not cuda_initialized else "FAIL",
        "classification": "pure adapter self-test; no model/tokenizer files opened; no CUDA initialized",
        "resource_measurement": "production _resource_snapshot path; psutil when installed, Windows native APIs otherwise",
        "wall_seconds": wall_seconds,
        "process_cpu_seconds": cpu_seconds,
        "memory_start": start_mem,
        "memory_end": end_mem,
        "device": "CPU",
        "cuda_used": cuda_initialized,
        "cuda_initialized": cuda_initialized,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--result", type=Path, required=True)
    args = parser.parse_args()
    result = run(args.output)
    args.result.parent.mkdir(parents=True, exist_ok=True)
    args.result.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))
