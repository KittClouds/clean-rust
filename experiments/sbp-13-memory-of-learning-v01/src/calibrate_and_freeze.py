#!/usr/bin/env python3
"""DEV-only Calibration & Pre-EVAL Cryptographic Freeze for FIREFLY XV / SBP-13."""

from __future__ import annotations

import json
import time
from typing import Any, Dict, List

from sbp13_common import (
    CAMPAIGN,
    DEV_EPISODES_PER_SEED,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXACT_F64_TOL,
    EXP_ROOT,
    FP32_RESPONSE_TOL,
    PRIMARY_VAULT_PEAK,
    PRIMARY_VAULT_PERSIST,
    RESOURCE_TIERS,
    SRC_DIR,
    STRESS_VAULT_PEAK,
    STRESS_VAULT_PERSIST,
    T_CRIT_ONE_SIDED_DF4,
    T_CRIT_TWO_SIDED_DF4,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    file_sha256,
    write_json_checked,
    write_jsonl,
)
from stage_b_survival_and_age import calibrate_stage_b_dev
from stage_c_geometry_continuity import calibrate_stage_c_dev
from stage_d_evidence_authority import calibrate_stage_d_dev
from stage_e_continuity_vault import E_ARMS, calibrate_stage_e_dev


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("DEV_Calibrate_Freeze").start()
    append_exposure_ledger(
        "DEV_Calibrate_Freeze",
        "ALL_DEV_GRIDS",
        list(DEV_SEEDS),
        "DEV",
        "Running Section 6 DEV hyperparameter calibrations & freezing all executable + report sources before any EVAL execution",
    )

    b_sel, b_rows = calibrate_stage_b_dev()
    c_sel, c_rows = calibrate_stage_c_dev()
    d_sel, d_rows = calibrate_stage_d_dev()
    e_sel, e_rows = calibrate_stage_e_dev()

    all_dev_rows: List[Dict[str, Any]] = b_rows + c_rows + d_rows + e_rows
    write_jsonl(EXP_ROOT / "DEV-CALIBRATION-LEDGER.jsonl", all_dev_rows)

    py_files = sorted(p for p in SRC_DIR.glob("*.py"))
    src_hashes = {p.name: file_sha256(p) for p in py_files}

    frozen_design: Dict[str, Any] = {
        "campaign": CAMPAIGN,
        "qualification": "HOLD",
        "freeze_status": "UNEXPOSED_PRE_EVAL",
        "frozen_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "env": env,
        "dev_seeds": list(DEV_SEEDS),
        "dev_episodes_per_seed": DEV_EPISODES_PER_SEED,
        "eval_families": [{"family": f, "seed": s, "episodes": EVAL_EPISODES_PER_FAM} for f, s in EVAL_FAMILIES],
        "statistical_contract": {
            "df": 4,
            "t_two_sided_95": T_CRIT_TWO_SIDED_DF4,
            "t_one_sided_95": T_CRIT_ONE_SIDED_DF4,
            "paired_unit": "family",
            "equal_family_weights": True,
        },
        "resource_envelopes": {
            "tiers": [{"tier": t, "persist_bytes": p, "peak_bytes": k} for t, p, k in RESOURCE_TIERS],
            "primary_vault": {"persist_bytes": PRIMARY_VAULT_PERSIST, "peak_bytes": PRIMARY_VAULT_PEAK},
            "stress_vault": {"persist_bytes": STRESS_VAULT_PERSIST, "peak_bytes": STRESS_VAULT_PEAK},
            "neural_probe": {"persist_bytes": 16384, "peak_bytes": 32768},
        },
        "tolerances": {
            "exact_f64": EXACT_F64_TOL,
            "fp32_response": FP32_RESPONSE_TOL,
            "prior_mse_max": 0.10,
            "old_degradation_max": 0.02,
            "gate_e_overall_min": 0.90,
            "gate_e_per_family_min": 0.80,
            "gate_e_coverage_min": 0.95,
            "gate_f_gain_min": 0.05,
        },
        "cell_registry": [
            "Stage0_ABI_Isolation",
            "StageA_A0_A7_Exact_Atlas",
            "StageB1_Survival_5Schedules",
            "StageB2_B3_Neural_Age_0_10_100_500_Rescue",
            "StageC1_C4_Geometry_Forgetting",
            "StageD1_D4_Evidence_Retraction_Authority",
            "StageE1_E8_Continuity_Vault",
        ],
        "comparator_registry": list(E_ARMS),
        "dev_selections": {
            "stage_b": b_sel,
            "stage_c": c_sel,
            "stage_d": d_sel,
            "stage_e": e_sel,
        },
        "frozen_source_sha256": src_hashes,
    }
    write_json_checked(EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json", frozen_design)

    md_lines = [
        "# FROZEN EXPERIMENTAL DESIGN (`FIREFLY XV · SBP-13`)",
        "",
        f"- **Campaign:** `{CAMPAIGN}`",
        "- **Status:** `UNEXPOSED_PRE_EVAL` (All simulation and deliverable-compiler scripts hashed prior to EVAL execution)",
        f"- **Frozen At (UTC):** `{frozen_design['frozen_at_utc']}`",
        f"- **Primary Vault Cap:** `{PRIMARY_VAULT_PERSIST} B` persistent / `{PRIMARY_VAULT_PEAK} B` peak (`E7` stress `{STRESS_VAULT_PERSIST} B / {STRESS_VAULT_PEAK} B`)",
        f"- **Statistical Contract:** `df=4`, `t_two={T_CRIT_TWO_SIDED_DF4}`, `t_one={T_CRIT_ONE_SIDED_DF4}`",
        "",
        "## DEV-Selected Stage E Configurations",
        "",
        "| Arm | Selected Config | DEV Joint Success | DEV Mean MSE | DEV Persist B | DEV Peak B |",
        "|---|---|---:|---:|---:|---:|",
    ]
    for arm in E_ARMS:
        r = e_sel[arm]
        md_lines.append(f"| {arm} | `{json.dumps(r['cfg'])}` | {r['joint_success']:.4f} | {r['mean_all_mse']:.5f} | {r['persist_bytes']} | {r['peak_bytes']} |")

    md_lines += ["", "## Frozen Source SHA-256 Registry", "", "| Script | SHA-256 |", "|---|---|"]
    for fn, hx in src_hashes.items():
        md_lines.append(f"| `{fn}` | `{hx}` |")
    (EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text("\n".join(md_lines) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("DEV_Calibrate_Freeze", elapsed, mon_info, {"source_count": len(src_hashes)})
    append_dev_iteration("DEV_Calibrate_Freeze", "Completed DEV calibration & hashed all source scripts", f"files={len(src_hashes)}")
    print(json.dumps({"freeze_status": "UNEXPOSED_PRE_EVAL", "hashed_scripts": len(src_hashes), "elapsed_s": round(elapsed, 2)}, indent=2))


if __name__ == "__main__":
    main()
