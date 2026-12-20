#!/usr/bin/env python3
"""Verify pre-EVAL freeze integrity and run Stage B -> Stage C -> Stage E -> Stage D EVAL suite."""

from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json
import time
from pathlib import Path
from typing import Any, Dict

from sbp14_common import (
    EXP_ROOT,
    SRC_DIR,
    append_dev_iteration,
    enforce_cpu_priority_and_limits,
    file_sha256,
    update_results_section,
)
import stage_b_optimizer_economics
import stage_c_adaptation_necessity
import stage_d_continuity_economics
import stage_e_learning_economy


def verify_freeze(frozen: Dict[str, Any]) -> None:
    expected = frozen["source_hashes_sha256"]
    blob_dir = EXP_ROOT / "frozen_source_blobs"
    actual_py = {p.name: file_sha256(p) for p in sorted(SRC_DIR.glob("*.py"))}
    if set(actual_py.keys()) != set(expected.keys()):
        raise RuntimeError(f"Source file list drift after freeze: {set(actual_py) ^ set(expected)}")
    for name, exp_hash in expected.items():
        if actual_py[name] != exp_hash:
            raise RuntimeError(f"Source file hash mismatch after freeze: src/{name}")
        blob_p = blob_dir / name
        if not blob_p.exists() or file_sha256(blob_p) != exp_hash:
            raise RuntimeError(f"Frozen blob mismatch: frozen_source_blobs/{name}")
    pycache = list(SRC_DIR.rglob("__pycache__"))
    if pycache:
        raise RuntimeError(f"Forbidden __pycache__ present: {pycache}")


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    frozen_path = EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json"
    if not frozen_path.exists():
        raise RuntimeError("Missing FROZEN-EXPERIMENTAL-DESIGN.json; run calibrate_and_freeze.py first.")
    frozen = json.loads(frozen_path.read_text(encoding="utf-8"))
    verify_freeze(frozen)

    # Priority order per Section 8: 1. Stage 0 -> 2. Stage A (verified pre-freeze) -> 3. Stage B -> 4. Stage C -> 5. Stage E -> 6. Stage D
    print("Running Stage B EVAL...")
    sb = stage_b_optimizer_economics.run_stage_b_eval(frozen)
    update_results_section("stage_b", sb)
    print(f"Stage B done in {sb['elapsed_s']}s | Gate B comp={sb['gate_b_compression_pass']}")

    print("Running Stage C EVAL...")
    sc = stage_c_adaptation_necessity.run_stage_c_eval(frozen)
    update_results_section("stage_c", sc)
    print(f"Stage C done in {sc['elapsed_s']}s | Gate C={sc['gate_c_pass']}")

    print("Running Stage E EVAL...")
    se = stage_e_learning_economy.run_stage_e_eval(frozen)
    update_results_section("stage_e", se)
    print(f"Stage E done in {se['elapsed_s']}s | Gate E={se['gate_e_pass']}")

    print("Running Stage D EVAL...")
    sd = stage_d_continuity_economics.run_stage_d_eval(frozen)
    update_results_section("stage_d", sd)
    print(f"Stage D done in {sd['elapsed_s']}s | Gate D exact={sd['gate_d_exact_pass']}, renewal_net={sd['gate_d_renewal_net_pass']}")

    total_eval_s = round(time.perf_counter() - t0, 3)
    update_results_section("suite_meta", {
        "env": env,
        "execution_order": ["Stage0", "StageA", "StageB", "StageC", "StageE", "StageD"],
        "eval_elapsed_s": total_eval_s,
        "within_120min_budget": total_eval_s < 7200.0,
        "freeze_verified_before_eval": True,
    })
    append_dev_iteration("XVI_EVAL_Suite", "Completed Stage B -> C -> E -> D EVAL suite cleanly", f"total_eval_s={total_eval_s}")
    print(json.dumps({
        "eval_elapsed_s": total_eval_s,
        "gate_b_comp": sb["gate_b_compression_pass"],
        "gate_c": sc["gate_c_pass"],
        "gate_e": se["gate_e_pass"],
        "gate_d_exact": sd["gate_d_exact_pass"],
        "gate_d_renewal": sd["gate_d_renewal_net_pass"],
    }, indent=2))


if __name__ == "__main__":
    main()
