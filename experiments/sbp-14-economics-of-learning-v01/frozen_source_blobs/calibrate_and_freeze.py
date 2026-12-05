#!/usr/bin/env python3
"""Stage 0/A verification + DEV-only calibration + pre-EVAL cryptographic source freeze."""

from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import datetime
import json
import shutil
import time
from pathlib import Path
from typing import Any, Dict, List

from sbp14_common import (
    CAMPAIGN,
    DEV_SEEDS,
    EVAL_FAMILIES,
    EXP_ROOT,
    SRC_DIR,
    append_dev_iteration,
    append_exposure_ledger,
    enforce_cpu_priority_and_limits,
    file_sha256,
    update_results_section,
    write_json_checked,
    write_jsonl,
)
import stage0_and_stage_a
import stage_b_optimizer_economics
import stage_c_adaptation_necessity
import stage_d_continuity_economics
import stage_e_learning_economy


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()

    # 1. Stage 0 + Stage A Exact References
    res_file = EXP_ROOT / "RESULTS.json"
    need_stage_0_a = True
    if res_file.exists():
        cur = json.loads(res_file.read_text(encoding="utf-8"))
        if cur.get("stage_0_a", {}).get("gate_a_pass") is True:
            need_stage_0_a = False
    if need_stage_0_a:
        stage0_and_stage_a.main()

    cur_res = json.loads((EXP_ROOT / "RESULTS.json").read_text(encoding="utf-8"))
    if not cur_res.get("stage_0_a", {}).get("gate_a_pass", False):
        raise RuntimeError("Stage 0 / Stage A exact verification failed; halting before DEV calibration.")

    # 2. Strictly DEV-only calibration across Stages B, C, D, E (zero EVAL exposure)
    append_exposure_ledger("PreEval_DEV_Calibration", "ALL_STAGES_DEV_ONLY", "DEV", list(DEV_SEEDS), "Running DEV-only calibration before source freeze")
    b_sel, b_rows = stage_b_optimizer_economics.calibrate_stage_b_dev()
    c_sel, c_rows = stage_c_adaptation_necessity.calibrate_stage_c_dev()
    d_sel, d_rows = stage_d_continuity_economics.calibrate_stage_d_dev()
    e_sel, e_rows = stage_e_learning_economy.calibrate_stage_e_dev()

    dev_ledger = b_rows + c_rows + d_rows + e_rows
    write_jsonl(EXP_ROOT / "DEV-CALIBRATION-LEDGER.jsonl", dev_ledger)

    # 3. Copy exact source blobs into frozen_source_blobs/ and compute SHA-256
    blob_dir = EXP_ROOT / "frozen_source_blobs"
    blob_dir.mkdir(parents=True, exist_ok=True)
    source_hashes: Dict[str, str] = {}
    for py_path in sorted(SRC_DIR.glob("*.py")):
        shutil.copy2(py_path, blob_dir / py_path.name)
        source_hashes[py_path.name] = file_sha256(py_path)

    frozen_design: Dict[str, Any] = {
        "campaign": CAMPAIGN,
        "status": "FROZEN_PRE_EVAL",
        "eval_unexposed_prior_to_freeze": True,
        "frozen_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "env": env,
        "dev_seeds": list(DEV_SEEDS),
        "eval_families": {f: s for f, s in EVAL_FAMILIES},
        "eval_episodes_per_family": 24,
        "total_eval_episodes_per_cell": 120,
        "dev_selections": {
            "stage_b": b_sel,
            "stage_c": c_sel,
            "stage_d": d_sel,
            "stage_e": e_sel,
        },
        "source_hashes_sha256": source_hashes,
        "frozen_blob_dir": str(blob_dir),
    }
    write_json_checked(EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json", frozen_design)

    md_lines = [
        "# FROZEN EXPERIMENTAL DESIGN (`SBP-14 · FIREFLY XVI`)", "",
        f"- **Campaign:** `{CAMPAIGN}`",
        f"- **Freeze Timestamp (UTC):** `{frozen_design['frozen_utc']}`",
        f"- **Status:** `{frozen_design['status']}` (`eval_unexposed_prior_to_freeze = True`)",
        f"- **DEV Seeds:** `{list(DEV_SEEDS)}` (`60` episodes/config)",
        f"- **Locked EVAL Families:** `{dict(EVAL_FAMILIES)}` (`120` paired episodes/cell)",
        "",
        "## DEV-Selected Hyperparameters & Comparators",
        f"- **Stage B:** `{json.dumps(b_sel, sort_keys=True)}`",
        f"- **Stage C:** `{json.dumps(c_sel, sort_keys=True)}`",
        f"- **Stage D:** `{json.dumps(d_sel, sort_keys=True)}`",
        f"- **Stage E:** `{json.dumps(e_sel, sort_keys=True)}`",
        "",
        "## Frozen Source File SHA-256 Hashes",
        "| File | SHA-256 |", "|---|---|",
        *[f"| `src/{name}` | `{digest}` |" for name, digest in source_hashes.items()],
    ]
    (EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text("\n".join(md_lines) + "\n", encoding="utf-8")

    update_results_section("freeze", frozen_design)
    append_dev_iteration("PreEval_Freeze", f"Frozen {len(source_hashes)} scripts pre-EVAL cleanly", f"stage_e_best_ord={e_sel['strongest_dev_ord']}")
    print(json.dumps({
        "freeze_status": "FROZEN_PRE_EVAL",
        "files_frozen": len(source_hashes),
        "elapsed_s": round(time.perf_counter() - t0, 3),
        "stage_e_dev_ord": e_sel["strongest_dev_ord"],
        "stage_e_ctrl_cfg": e_sel["controller_cfg"],
    }, indent=2))


if __name__ == "__main__":
    main()
