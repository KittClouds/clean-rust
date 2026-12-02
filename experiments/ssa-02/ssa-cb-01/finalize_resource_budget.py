"""Create canonical resource numbers from the length-capped v03 receipt."""
from __future__ import annotations

import hashlib
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SOURCE = ROOT / "RESOURCE-BENCHMARK-v03.json"
OUTPUT = ROOT / "RESOURCE-BUDGET-FINAL-v01.json"


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    if OUTPUT.exists():
        raise FileExistsError("FINAL_RESOURCE_BUDGET_EXISTS_PRESERVE_AND_VERSION")
    result = json.loads(SOURCE.read_text(encoding="utf-8"))
    if result.get("identity") != "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v03":
        raise ValueError("RESOURCE_BENCHMARK_IDENTITY")
    if result.get("evaluation_or_prediction_files_read") is not False:
        raise ValueError("RESOURCE_BENCHMARK_SCOPE")
    dose = result["prospective_dose_estimate"]
    fits = int(dose["treatment_runs"] + dose["frozen_runs"])
    updates_per_fit = int(dose["steps_per_fit"])
    if fits != 4 or updates_per_fit != 512:
        raise ValueError("RESOURCE_DOSE_MISMATCH")
    p95 = float(result["measurement"]["p95_step_seconds"])
    updates = fits * updates_per_fit
    projected = updates * p95
    max_wall = int(dose["hard_maximum_wall_ceiling_seconds"])
    proposed_wall = min(max_wall, math.ceil(1.5 * projected + 600.0))
    peak_mib = float(result["measurement"]["peak_cuda_allocated_mib"])
    peak_cap_mib = float(dose["hard_peak_allocated_vram_gib"]) * 1024.0
    canonical = {
        "identity": "SSA-CB-01-RESOURCE-BUDGET-FINAL-v01",
        "status": "PROPOSED_RESOURCE_CEILING_OWNER_APPROVAL_PENDING",
        "benchmark_identity": result["identity"],
        "benchmark_sha256": sha(SOURCE),
        "runner_sha256": result["runner_sha256"],
        "benchmark_module_sha256": result["benchmark_module_sha256"],
        "evaluation_or_prediction_files_read": False,
        "measurement": {
            "device": result["hardware"]["device"],
            "p95_seconds_per_update_at_64_tokens": p95,
            "measured_peak_allocated_mib": peak_mib,
            "training_only_examples": 64,
            "batch_size": result["treatment"]["batch_size"],
            "warmup_updates": result["treatment"]["warmup_steps"],
            "timed_updates": result["treatment"]["timed_steps"],
            "sequence_cap_tokens": result["measurement"]["padded_sequence_length_tokens"],
            "no_checkpoint_written": result["no_model_or_optimizer_checkpoint_written"],
        },
        "prospective_fit_budget": {
            "treatment_runs": int(dose["treatment_runs"]),
            "matched_frozen_runs": int(dose["frozen_runs"]),
            "seeds": int(dose["seeds"]),
            "updates_per_run": updates_per_fit,
            "conservative_total_updates_at_treatment_p95": updates,
            "projected_seconds": round(projected, 4),
            "slack_factor": 1.5,
            "fixed_overhead_seconds": 600,
            "proposed_hard_total_wall_seconds": proposed_wall,
            "absolute_maximum_wall_seconds": max_wall,
            "proposed_peak_allocated_vram_cap_gib": float(dose["hard_peak_allocated_vram_gib"]),
            "safe_start_requires_free_vram_gib_at_least": 5.0,
            "stop_if_wall_or_memory_cap_exceeded": True,
        },
        "v02_v03_arithmetic_note": "v02's estimate was double-counted. v03 also retains a legacy duplicated estimate field from the imported v01 module. This receipt recomputes from measured p95, 4 total fits, and 512 updates per fit; no benchmark measurements were altered.",
        "interpretation": "A short training-only runtime/memory cap, not training authorization, evidence of learning, or proof that 512 updates are sufficient.",
    }
    OUTPUT.write_text(json.dumps(canonical, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(canonical, indent=2))


if __name__ == "__main__":
    main()
