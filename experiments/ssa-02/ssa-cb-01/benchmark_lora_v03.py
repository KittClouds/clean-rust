"""Length-capped TRAIN-only benchmark with corrected four-fit budget arithmetic."""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SSA = ROOT.parent
for path in (SSA, SSA / "ssa-d05"):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))
import benchmark_lora as bench


MAX_TOKENS = 64


def _pad_batch_to_cap(torch):
    original = bench.build_train_batch

    def wrapped(tokenizer, rows, span_rows, target_rows, device, torch_module):
        ids, mask, roles, labels = original(
            tokenizer, rows, span_rows, target_rows, device, torch_module)
        if ids.shape[1] > MAX_TOKENS:
            raise ValueError("TRAIN_TOKEN_LENGTH_EXCEEDS_FROZEN_BENCH_CAP")
        if ids.shape[1] == MAX_TOKENS:
            return ids, mask, roles, labels
        pad = MAX_TOKENS - ids.shape[1]
        return (
            torch.nn.functional.pad(ids, (0, pad), value=tokenizer.pad_token_id),
            torch.nn.functional.pad(mask, (0, pad), value=0), roles, labels,
        )

    bench.build_train_batch = wrapped


def main() -> None:
    result_path = ROOT / "RESOURCE-BENCHMARK-v03.json"
    failure_path = ROOT / "RESOURCE-BENCHMARK-FAILURE-v03.json"
    started_path = ROOT / "RESOURCE-BENCHMARK-STARTED-v03.json"
    if any(path.exists() for path in (result_path, failure_path, started_path)):
        raise FileExistsError("BENCHMARK_V03_RECEIPT_EXISTS_PRESERVE_AND_VERSION")
    started = {"identity": "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v03",
               "status": "STARTED", "started_unix": time.time(),
               "sequence_length_cap_tokens": MAX_TOKENS,
               "gpu_before": bench.gpu_snapshot(),
               "training_sha256": {name: bench.sha(bench.D08B / name)
                                   for name in bench.TRAIN_SHA256}}
    started_path.write_text(json.dumps(started, indent=2) + "\n", encoding="utf-8")
    try:
        import torch
        _pad_batch_to_cap(torch)
        result = bench.run()
        result["identity"] = "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v03"
        result["runner_sha256"] = bench.sha(Path(__file__))
        result["benchmark_module_sha256"] = bench.sha(ROOT / "benchmark_lora.py")
        result["measurement"]["padded_sequence_length_tokens"] = MAX_TOKENS
        dose = result["prospective_dose_estimate"]
        fits = dose["treatment_runs"] + dose["frozen_runs"]
        correct_updates = fits * dose["steps_per_fit"]
        p95 = result["measurement"]["p95_step_seconds"]
        projected = correct_updates * p95
        raw_ceiling = 1.5 * projected + 600.0
        maximum = dose["hard_maximum_wall_ceiling_seconds"]
        dose.update({
            "conservative_equivalent_updates": correct_updates,
            "projected_seconds_using_p95_for_all_four_fits": round(projected, 4),
            "derived_wall_ceiling_seconds": min(maximum, math.ceil(raw_ceiling)),
            "no_go_if_projection_exceeds_hard_maximum": raw_ceiling > maximum,
            "sequence_length_cap_tokens": MAX_TOKENS,
            "ceiling_formula": "min(2700s, ceil(1.5 * (4 fits * 512 updates * measured p95 step at 64-token padded length) + 600s))",
        })
        result_path.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
        started.update({"status": "COMPLETE", "result_sha256": bench.sha(result_path),
                        "finished_unix": time.time()})
        started_path.write_text(json.dumps(started, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(result, indent=2))
    except Exception as error:
        failure = {"identity": "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v03",
                   "status": "FAILED", "error_type": type(error).__name__,
                   "error": str(error), "started_sha256": bench.sha(started_path),
                   "failed_unix": time.time()}
        failure_path.write_text(json.dumps(failure, indent=2) + "\n", encoding="utf-8")
        raise


if __name__ == "__main__":
    main()
