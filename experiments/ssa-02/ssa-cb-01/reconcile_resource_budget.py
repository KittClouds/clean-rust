"""Reconcile the v02 benchmark's conservative-update arithmetic, without GPU use."""
from __future__ import annotations

import hashlib
import json
import math
from pathlib import Path


ROOT = Path(__file__).resolve().parent
SOURCE = ROOT / "RESOURCE-BENCHMARK-v02.json"
OUTPUT = ROOT / "RESOURCE-BUDGET-RECONCILIATION-v01.json"


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    if OUTPUT.exists():
        raise FileExistsError("RECONCILIATION_EXISTS_PRESERVE_AND_VERSION")
    raw = json.loads(SOURCE.read_text(encoding="utf-8"))
    if raw.get("identity") != "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v02":
        raise ValueError("RESOURCE_BENCHMARK_IDENTITY")
    if raw.get("evaluation_or_prediction_files_read") is not False:
        raise ValueError("RESOURCE_BENCHMARK_SCOPE")
    dose = raw["prospective_dose_estimate"]
    total_fits = dose["treatment_runs"] + dose["frozen_runs"]
    correct_updates = total_fits * dose["steps_per_fit"]
    if total_fits != 4 or dose["steps_per_fit"] != 512:
        raise ValueError("RESOURCE_BUDGET_CONTRACT")
    p95 = raw["measurement"]["p95_step_seconds"]
    raw_formula_updates = dose["conservative_equivalent_updates"]
    if raw_formula_updates != 2 * correct_updates:
        raise ValueError("EXPECTED_V02_DOUBLE_COUNT_NOT_FOUND")
    corrected_projection = correct_updates * p95
    overhead_formula = 1.5 * corrected_projection + 600.0
    ceiling = min(dose["hard_maximum_wall_ceiling_seconds"], math.ceil(overhead_formula))
    cap = dose["hard_peak_allocated_vram_gib"] * 1024.0
    peak = raw["measurement"]["peak_cuda_allocated_mib"]
    result = {
        "identity": "SSA-CB-01-RESOURCE-BUDGET-RECONCILIATION-v01",
        "status": "ARITHMETIC_CORRECTION_ONLY_NO_NEW_BENCHMARK",
        "source_benchmark_sha256": sha(SOURCE),
        "source_benchmark_identity": raw["identity"],
        "evaluation_or_prediction_files_read": False,
        "discrepancy": {
            "raw_v02_conservative_equivalent_updates": raw_formula_updates,
            "correct_total_fit_updates": correct_updates,
            "error": "The v02 code multiplied by four fits and then by two a second time. The measured step times and GPU allocation remain unchanged; only the extrapolated update count and derived ceiling were double-counted.",
        },
        "corrected_budget": {
            "measured_p95_seconds_per_treatment_step": p95,
            "steps_per_fit": dose["steps_per_fit"],
            "treatment_fits": dose["treatment_runs"],
            "matched_frozen_fits": dose["frozen_runs"],
            "conservative_updates_at_treatment_p95_for_all_fits": correct_updates,
            "projected_seconds": round(corrected_projection, 4),
            "ceiling_formula": "min(2700s, ceil(1.5 * projected_seconds + 600s))",
            "derived_total_wall_ceiling_seconds": ceiling,
            "hard_total_wall_ceiling_seconds": dose["hard_maximum_wall_ceiling_seconds"],
            "peak_allocated_vram_mib_measured": peak,
            "peak_allocated_vram_gib_hard_cap": dose["hard_peak_allocated_vram_gib"],
            "peak_memory_gate_passes": peak <= cap,
        },
        "interpretation": "This conservative ceiling is a proposed D09 resource cap only. It does not authorize the experiment or claim that the fit dose is sufficient.",
    }
    OUTPUT.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
