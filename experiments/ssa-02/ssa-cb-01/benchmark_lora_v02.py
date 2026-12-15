"""Versioned runner for the short TRAIN-only D09 resource benchmark."""
from __future__ import annotations

import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SSA = ROOT.parent
D05 = SSA / "ssa-d05"
for path in (SSA, D05):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))

import benchmark_lora as bench


def main() -> None:
    result_path = ROOT / "RESOURCE-BENCHMARK-v02.json"
    failure_path = ROOT / "RESOURCE-BENCHMARK-FAILURE-v02.json"
    started_path = ROOT / "RESOURCE-BENCHMARK-STARTED-v02.json"
    if any(path.exists() for path in (result_path, failure_path, started_path)):
        raise FileExistsError("BENCHMARK_V02_RECEIPT_EXISTS_PRESERVE_AND_VERSION")
    started = {"identity": "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v02",
               "status": "STARTED", "started_unix": time.time(),
               "gpu_before": bench.gpu_snapshot(),
               "source_hashes": {name: bench.sha(bench.D08B / name)
                                 for name in bench.TRAIN_SHA256}}
    started_path.write_text(json.dumps(started, indent=2) + "\n", encoding="utf-8")
    try:
        result = bench.run()
        result["identity"] = "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v02"
        result["runner_sha256"] = bench.sha(Path(__file__))
        result["benchmark_module_sha256"] = bench.sha(ROOT / "benchmark_lora.py")
        result_path.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
        started.update({"status": "COMPLETE", "result_sha256": bench.sha(result_path),
                        "finished_unix": time.time()})
        started_path.write_text(json.dumps(started, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(result, indent=2))
    except Exception as error:
        failure = {"identity": "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v02",
                   "status": "FAILED", "error_type": type(error).__name__,
                   "error": str(error), "started_sha256": bench.sha(started_path),
                   "failed_unix": time.time()}
        failure_path.write_text(json.dumps(failure, indent=2) + "\n", encoding="utf-8")
        raise


if __name__ == "__main__":
    main()
