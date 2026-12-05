"""CA-2R DEV Preflight/Calibration/Freeze & Monotone-Exposure Locked EVAL Runner."""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ[_env_k] = "1"
sys.dont_write_bytecode = True

import argparse
import json
import pathlib
import shutil
import time
from typing import Any, Dict

ROOT_DIR = pathlib.Path(__file__).resolve().parent.parent
SRC_DIR = pathlib.Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from ca02r_adjacent import calibrate_dev_adjacent, run_stage_r1, verify_r9_finite_diff_jacobian
from ca02r_closeout import run_stage_r5
from ca02r_common import (
    CAMPAIGN_ID,
    DEV_SEEDS,
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    PARENT_CA2_V01_RUN_KEY,
    RCOND_FIXED,
    ResourceLedgerMonitor,
    sha256_file,
    write_json_checked,
    write_jsonl,
)
from ca02r_integration import calibrate_dev_f4_adjacent, run_stage_r4
from ca02r_paired_topol import run_stage_r2
from ca02r_teach_uncert import run_stage_r3
from ca02r_topology import run_stage_r0_preflight


def _has_eval_exposure() -> bool:
    exp_p = ROOT_DIR / "EXPOSURE-LEDGER.jsonl"
    if not exp_p.exists():
        return False
    for line in exp_p.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        if json.loads(line).get("split") == "EVAL":
            return True
    return False


def run_dev_freeze() -> None:
    if _has_eval_exposure():
        raise RuntimeError("REFUSING DEV FREEZE: EXPOSURE-LEDGER.jsonl already contains EVAL access! Post-exposure repairs require explicit owner authorization.")

    monitor = ResourceLedgerMonitor(sample_interval_s=0.5)
    print(f"[CA2R-DEV] Priority verified: {monitor.priority_info['priority_verified']} ({monitor.priority_info['priority_class_hex']})")

    r0 = run_stage_r0_preflight(ROOT_DIR, monitor)
    if not r0["overall_pass"]:
        raise RuntimeError(f"Stage R0 preflight FAILED before freeze: {r0}")

    r9_check = verify_r9_finite_diff_jacobian()
    if not r9_check["pass"]:
        raise RuntimeError(f"R9 Finite-Diff Jacobian preflight FAILED: {r9_check}")

    dev_d4 = calibrate_dev_adjacent(4, ROOT_DIR)
    dev_d8 = calibrate_dev_adjacent(8, ROOT_DIR)
    dev_f4 = calibrate_dev_f4_adjacent(ROOT_DIR)

    write_jsonl(ROOT_DIR / "DEV-CALIBRATION-LEDGER.jsonl", [
        {"d": 4, **dev_d4},
        {"d": 8, **dev_d8},
        {"f4_thresh": dev_f4, "r9_fd_check": r9_check},
    ])

    registry = {
        "campaign": CAMPAIGN_ID,
        "parent_ca2_v01": PARENT_CA2_V01_RUN_KEY,
        "dev_seeds": DEV_SEEDS,
        "eval_seeds": EVAL_FAMILY_SEEDS,
        "families": FAMILIES,
        "rcond": RCOND_FIXED,
        "envelope_min": {"R0": 12, "R1": 18, "R2": 10, "R3": 12, "R4": 16, "R5": 7, "Total": 75},
        "r9_solver_note": "scipy absent; pre-freeze authorized NumPy damped analytic-Jacobian LM (max_nfev=80, tol=1e-9), finite-diff verified.",
    }
    write_json_checked(ROOT_DIR / "CA02R-CASE-REGISTRY.json", registry)

    blob_dir = ROOT_DIR / "frozen_source_blobs"
    blob_dir.mkdir(parents=True, exist_ok=True)
    src_hashes: Dict[str, str] = {}
    for p in sorted(SRC_DIR.glob("*.py")):
        shutil.copy2(p, blob_dir / p.name)
        src_hashes[p.name] = sha256_file(p)

    freeze_manifest = {
        "campaign": CAMPAIGN_ID,
        "frozen_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "eval_exposed_before_freeze": _has_eval_exposure(),
        "r0_preflight_pass": r0["overall_pass"],
        "r9_jacobian_check": r9_check,
        "dev_tuning": {"d4": dev_d4, "d8": dev_d8, "f4": dev_f4},
        "source_hashes": src_hashes,
    }
    write_json_checked(ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.json", freeze_manifest)
    (ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text(
        "\n".join([
            "# Frozen Experimental Design v2.0 — FIREFLY XVII · CA-2R",
            "",
            f"- **Frozen At:** `{freeze_manifest['frozen_at_utc']}` | **EVAL Exposed Before Freeze:** `{freeze_manifest['eval_exposed_before_freeze']}`",
            f"- **DEV Selected (`d=4`):** `ridge={dev_d4['selected_ridge_alpha_mult']}`, `tsvd={dev_d4['selected_tsvd_rel_cutoff']}`, `F4_thresh={dev_f4['selected_f4_thresh']}`",
            f"- **DEV Selected (`d=8`):** `ridge={dev_d8['selected_ridge_alpha_mult']}`, `tsvd={dev_d8['selected_tsvd_rel_cutoff']}`",
            f"- **R9 Jacobian Check:** `fd_rel_diff={r9_check['jacobian_rel_fd_diff']:.3e}`, `clean_fixture_max_relF={r9_check['clean_fixture_max_relF']:.3e}`",
            "",
            *[f"- `src/{k}`: `{v}`" for k, v in src_hashes.items()],
            "",
        ]),
        encoding="utf-8",
    )
    print(f"[CA2R-FREEZE] Frozen {len(src_hashes)} modules cleanly. d4_ridge={dev_d4['selected_ridge_alpha_mult']}, f4_thresh={dev_f4['selected_f4_thresh']}.")


def run_eval_execution() -> None:
    if _has_eval_exposure():
        raise RuntimeError("REFUSING RE-RUN: EXPOSURE-LEDGER.jsonl already has EVAL entries! Do not silently reset or overwrite EVAL exposure.")
    freeze_manifest = json.loads((ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    for fname, exp_sha in freeze_manifest["source_hashes"].items():
        if sha256_file(SRC_DIR / fname) != exp_sha:
            raise RuntimeError(f"PRE-EVAL FREEZE VIOLATION on src/{fname}")

    monitor = ResourceLedgerMonitor(sample_interval_s=0.5)
    monitor.start_background_sampler()
    print(f"[CA2R-EVAL] Running locked EVAL under priority={monitor.priority_info['priority_class_hex']}, avail_RAM={monitor.host_startup['avail_phys_gib']} GiB")

    r0 = run_stage_r0_preflight(ROOT_DIR, monitor)
    print(f"[CA2R-EVAL] Stage R0 pass={r0['overall_pass']}")

    dt = freeze_manifest["dev_tuning"]
    r1 = run_stage_r1(ROOT_DIR, EVAL_FAMILY_SEEDS, {"d4": dt["d4"], "d8": dt["d8"]}, monitor)
    print(f"[CA2R-EVAL] Stage R1 complete (clean_480_exact={r1['clean_480_all_exact_le_1e7']}, gen_fail={r1['generator_verif_failures']}).")

    r2 = run_stage_r2(ROOT_DIR, EVAL_FAMILY_SEEDS, r1, monitor)
    print(f"[CA2R-EVAL] Stage R2 complete (first_link_diff={r2['max_first_link_diff']:.2e}, clean_cancel={r2['max_clean_cancel_diff']:.2e}).")

    r3 = run_stage_r3(ROOT_DIR, EVAL_FAMILY_SEEDS, monitor)
    print(f"[CA2R-EVAL] Stage R3 complete (det_viol={r3['det_res']['violations']}, comp_incomp={r3['contingency_2880']['comp_incomp']}).")

    raw_f4 = dt["f4"]["selected_f4_thresh"]
    f4_thresh = float("inf") if raw_f4 == "inf" else float(raw_f4)
    r4 = run_stage_r4(ROOT_DIR, EVAL_FAMILY_SEEDS, f4_thresh, monitor)
    print(f"[CA2R-EVAL] Stage R4 complete (ipc_pid={r4['ipc_pid']}, fork_groups={r4['fork_summary']['total_groups']}).")

    r5 = run_stage_r5(ROOT_DIR, r0, r1, r2, r3, r4, freeze_manifest, monitor)
    print(f"[CA2R-EVAL] Stage R5 complete: all_gates_pass={r5['all_gates_pass']}, missing={len(r5['missing'])}, drift={len(r5['freeze_drift'])}.")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--phase", choices=["dev_freeze", "eval_run"], required=True)
    args = ap.parse_args()
    if args.phase == "dev_freeze":
        run_dev_freeze()
    elif args.phase == "eval_run":
        run_eval_execution()
