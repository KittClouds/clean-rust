"""Pre-EVAL DEV Calibration and Cryptographic Source/Config Freeze for FIREFLY XIV / SBP-12."""
from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp12_common import (
    CAMPAIGN,
    DEV_EPISODES_PER_SEED,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXACT_F64_TOL,
    EXP_ROOT,
    PRIMARY_PEAK_CAP,
    PRIMARY_PERSIST_CAP,
    RESOURCE_TIERS,
    ResourceMonitor,
    SRC_DIR,
    T_CRIT_ONE_SIDED_DF4,
    T_CRIT_TWO_SIDED_DF4,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    file_sha256,
    utc_now,
    write_json_checked,
    write_jsonl,
)
from stage_b_compact_geometry import STAGE_B_CELLS, calibrate_stage_b_dev
from stage_c_credit_geometry import calibrate_stage_c4_dev, run_c5_c7_delayed_and_shadows
from stage_d_selective_plasticity import calibrate_stage_d_dev, run_d5_nonlinear_cells
from stage_e_learning_compass import STAGE_E_ARMS, calibrate_stage_e_dev


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("DEV_Calibrate_Freeze").start()
    append_exposure_ledger("DEV_CALIBRATE_FREEZE", "PRE_EVAL_CALIBRATION", DEV_SEEDS, "DEV", "Selecting Stage B/C/D/E hyperparameters strictly on DEV_SEEDS before EVAL exposure")

    b_sel, b_rows = calibrate_stage_b_dev()
    c4_sel, c4_rows = calibrate_stage_c4_dev()
    d_sel, d_rows = calibrate_stage_d_dev()
    e_sel, e_rows = calibrate_stage_e_dev()

    # DEV-only code-path smoke verification for C5 and D5 (zero EVAL access)
    c5_dev, _ = run_c5_c7_delayed_and_shadows(eval_mode=False)
    d5_dev = run_d5_nonlinear_cells(eval_mode=False)

    all_dev_rows = b_rows + c4_rows + d_rows + e_rows
    write_jsonl(EXP_ROOT / "DEV-CALIBRATION-LEDGER.jsonl", all_dev_rows)

    # Hash ALL Stage A-E + deliverable executable sources BEFORE any EVAL execution
    src_files = sorted(p for p in SRC_DIR.glob("*.py"))
    src_hashes = {f"src/{p.name}": file_sha256(p) for p in src_files}

    frozen_design: Dict[str, Any] = {
        "campaign": CAMPAIGN,
        "frozen_at_utc": utc_now(),
        "evaluation_exposure_status": "UNEXPOSED_PRE_EVAL",
        "dev_seeds": DEV_SEEDS,
        "dev_episodes_per_seed": DEV_EPISODES_PER_SEED,
        "eval_families": [{"family": f, "seed": s, "episodes": EVAL_EPISODES_PER_FAM} for f, s in EVAL_FAMILIES],
        "resource_tiers": [{"tier": t, "persist_cap": p, "peak_cap": pk} for t, p, pk in RESOURCE_TIERS],
        "primary_cap": {"persist_cap": PRIMARY_PERSIST_CAP, "peak_cap": PRIMARY_PEAK_CAP},
        "stats_contract": {
            "df": 4,
            "n_families": len(EVAL_FAMILIES),
            "t_two_sided_95": T_CRIT_TWO_SIDED_DF4,
            "t_one_sided_95": T_CRIT_ONE_SIDED_DF4,
            "exact_f64_tol": EXACT_F64_TOL,
        },
        "stage_b_cells": [c.__dict__ for c in STAGE_B_CELLS],
        "stage_e_arms": list(STAGE_E_ARMS),
        "dev_smoke_checks": {"c5_delay_0_src": c5_dev["delay_0"]["arm_means"]["source_time_residual"], "d5_clean_rollback": d5_dev["nl_clean_anchors"]["trust_region_backtrack_rollback"]["anchor_max_drift"]},
        "dev_selections": {
            "stage_b": b_sel,
            "stage_c4": c4_sel,
            "stage_d": d_sel,
            "stage_e": e_sel,
        },
        "executable_source_sha256": src_hashes,
        "env": env,
    }
    write_json_checked(EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json", frozen_design)

    md_lines = [
        "# FROZEN EXPERIMENTAL DESIGN (`PRE-EVAL LOCKED`)",
        "",
        f"- **Campaign:** `{CAMPAIGN}`",
        f"- **Frozen Timestamp (UTC):** `{frozen_design['frozen_at_utc']}`",
        f"- **Exposure Status:** `{frozen_design['evaluation_exposure_status']}`",
        f"- **Primary Compact Envelope:** `{PRIMARY_PERSIST_CAP} B` persistent / `{PRIMARY_PEAK_CAP} B` peak (`T8K`).",
        f"- **Statistical Contract:** `n=5` structural families (`F1..F5 x 24 = 120` eps/cell), `df=4`, two-sided `t={T_CRIT_TWO_SIDED_DF4}`, one-sided `t={T_CRIT_ONE_SIDED_DF4}`.",
        "",
        "## Cryptographic Hashes of All Executable Stage Sources (`SHA-256`)",
        "| File | SHA-256 |",
        "|---|---|",
        *[f"| `{k}` | `{v}` |" for k, v in src_hashes.items()],
        "",
        "## DEV-Selected Stage B (`T8K, d=64`) Configs",
        "| Arm | Feasible | Selected Config | DEV MSE | Persist B | Peak B |",
        "|---|:---:|---|---:|---:|---:|",
        *[
            f"| `{arm}` | {ad['feasible']} | `{json.dumps(ad['cfg'])}` | {ad.get('dev_mse', '-')} | {ad.get('persist_bytes', '-')} | {ad.get('peak_bytes', '-')} |"
            for arm, ad in b_sel["T8K"]["64"].items()
        ],
        "",
        "## DEV-Selected Stage E (`8 KiB / 16 KiB` w/ Queue) Configs",
        "| Arm | Feasible | Selected Config | DEV MSE | Persist B | Peak B |",
        "|---|:---:|---|---:|---:|---:|",
        *[
            f"| `{arm}` | {ad['feasible']} | `{json.dumps(ad['cfg'])}` | {ad.get('dev_mse', '-')} | {ad.get('persist_bytes', '-')} | {ad.get('peak_bytes', '-')} |"
            for arm, ad in e_sel.items()
        ],
    ]
    (EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text("\n".join(md_lines) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("DEV_Calibrate_Freeze", elapsed, mon_info, {"dev_trials": len(all_dev_rows), "source_files_hashed": len(src_hashes)})
    append_dev_iteration("PreEvalFreeze", f"Calibrated {len(all_dev_rows)} DEV trials & hashed {len(src_hashes)} sources", "UNEXPOSED_PRE_EVAL_LOCKED")
    print(json.dumps({"stage": "PreEvalFreeze", "dev_trials": len(all_dev_rows), "source_files": len(src_hashes), "elapsed_s": round(elapsed, 2)}, indent=2))


if __name__ == "__main__":
    main()
