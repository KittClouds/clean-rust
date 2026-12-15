"""CA-2 DEV Calibration, Pre-EVAL Cryptographic Freeze, and Full Locked Execution Runner."""
from __future__ import annotations

import os
import sys

for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ.setdefault(_env_k, "1")
sys.dont_write_bytecode = True

import argparse
import pathlib
import shutil
import time
from typing import Any, Dict

ROOT_DIR = pathlib.Path(__file__).resolve().parent.parent
SRC_DIR = pathlib.Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from ca02_common import (
    CAMPAIGN_ID,
    DEV_SEEDS,
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    PARENT_RUN_KEY,
    RCOND_FIXED,
    ResourceLedgerMonitor,
    sha256_file,
    write_json_checked,
)
from ca02_closeout import run_stage_g
from stage_0_instrument import run_stage_0
from stage_a_math_atlas import run_stage_a
from stage_b_continuous import calibrate_dev_hyperparams, run_stage_b
from stage_c_uncertainty import run_stage_c
from stage_d_audits import run_stage_d
from stage_e_teaching import run_stage_e
from stage_f_integration import calibrate_dev_f4_threshold, run_stage_f


def run_freeze_phase() -> Dict[str, Any]:
    monitor = ResourceLedgerMonitor(sample_interval_s=0.5)
    t0 = time.perf_counter()
    print("[CA2-FREEZE] Running DEV calibration strictly on DEV seeds [9111, 9222, 9333]...")
    dev_d4 = calibrate_dev_hyperparams(d=4)
    dev_d8 = calibrate_dev_hyperparams(d=8)
    dev_f4 = calibrate_dev_f4_threshold()

    dev_report = {
        "campaign": CAMPAIGN_ID,
        "dev_seeds": DEV_SEEDS,
        "d4": dev_d4,
        "d8": dev_d8,
        "f4_thresh": dev_f4,
        "eval_seeds_untouched": True,
        "calibration_wall_s": round(time.perf_counter() - t0, 3),
    }
    write_json_checked(ROOT_DIR / "DEV-CALIBRATION-REPORT.json", dev_report)

    dev_diff_md = "\n".join([
        "# DEV Calibration Diff & Sensitivity Report",
        "",
        "- **Rule:** Selected minimum bounded loss across DEV noisy cells (`tie -> smallest regularization/cutoff`), ZERO EVAL seed contact.",
        "",
        "## `d=4` Ridge `alpha_mult` Grid (`trace(Z Z^T)/d * mult`)",
        "",
        *[f"- `{k}`: mean bounded loss `{v:.6f}`" for k, v in dev_d4["ridge_grid_mean_bounded_loss"].items()],
        f"- **Selected `d=4` Ridge `alpha_mult`:** `{dev_d4['selected_ridge_alpha_mult']}`",
        "",
        "## `d=4` TSVD Relative Cutoff Grid",
        "",
        *[f"- `{k}`: mean bounded loss `{v:.6f}`" for k, v in dev_d4["tsvd_grid_mean_bounded_loss"].items()],
        f"- **Selected `d=4` TSVD cutoff:** `{dev_d4['selected_tsvd_rel_cutoff']}`",
        "",
        f"## `d=8` Selected: Ridge `alpha_mult={dev_d8['selected_ridge_alpha_mult']}`, TSVD cutoff=`{dev_d8['selected_tsvd_rel_cutoff']}`",
        "",
        "## `F4` Condition Threshold Grid (`[10, 30, 100, inf]`)",
        "",
        *[f"- `{k}`: mean bounded loss `{v:.6f}`" for k, v in dev_f4["mean_novel_bounded_loss"].items()],
        f"- **Selected `F4` threshold:** `{dev_f4['selected_f4_cond_thresh']}`",
        "",
    ])
    (ROOT_DIR / "DEV-CALIBRATION-DIFF.md").write_text(dev_diff_md, encoding="utf-8")

    # Build CA02-CASE-REGISTRY.json
    registry = {
        "campaign": CAMPAIGN_ID,
        "parent": PARENT_RUN_KEY,
        "split_seeds": {"DEV": DEV_SEEDS, "EVAL_by_family": EVAL_FAMILY_SEEDS},
        "families": FAMILIES,
        "stage_budgets_min": {"0": 10, "A": 8, "B": 18, "C": 14, "D": 14, "E": 10, "F": 10, "G": 6},
        "rcond_fixed": RCOND_FIXED,
        "numeric_note": "scipy is absent in local Python environment; chi2.ppf computed via 30-dps mpmath.gammainc inversion and R9 joint structured EIV solved via exact analytic-Jacobian Levenberg-Marquardt (max_nfev=80, ftol=xtol=gtol=1e-9).",
    }
    write_json_checked(ROOT_DIR / "CA02-CASE-REGISTRY.json", registry)

    # Copy all src/*.py into frozen_source_blobs and hash
    blob_dir = ROOT_DIR / "frozen_source_blobs"
    blob_dir.mkdir(parents=True, exist_ok=True)
    source_hashes: Dict[str, str] = {}
    for py_path in sorted(SRC_DIR.glob("*.py")):
        shutil.copy2(py_path, blob_dir / py_path.name)
        source_hashes[py_path.name] = sha256_file(py_path)

    freeze_manifest = {
        "campaign": CAMPAIGN_ID,
        "frozen_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "eval_seeds_touched_at_freeze": False,
        "dev_calibration": dev_report,
        "source_hashes": source_hashes,
    }
    write_json_checked(ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.json", freeze_manifest)

    freeze_md = "\n".join([
        "# Frozen Experimental Design v1.0 — FIREFLY XVII · CA-2",
        "",
        f"- **Frozen At (UTC):** `{freeze_manifest['frozen_at_utc']}`",
        f"- **Priority Verified:** `{monitor.priority_info}`",
        f"- **DEV Selected Tuning (`d=4`):** `ridge_alpha_mult={dev_d4['selected_ridge_alpha_mult']}`, `tsvd_cutoff={dev_d4['selected_tsvd_rel_cutoff']}`, `F4_thresh={dev_f4['selected_f4_cond_thresh']}`",
        f"- **DEV Selected Tuning (`d=8`):** `ridge_alpha_mult={dev_d8['selected_ridge_alpha_mult']}`, `tsvd_cutoff={dev_d8['selected_tsvd_rel_cutoff']}`",
        "- **SciPy Fallback Note:** Local Python environment lacks `scipy`; exact `mpmath.gammainc` bisection provides 15+ digit `chi2.ppf` and exact analytic-Jacobian Levenberg-Marquardt (`max_nfev=80, tol=1e-9`) implements `R9`.",
        "",
        "## Frozen Source SHA-256 Registry",
        "",
        *[f"- `src/{k}`: `{v}`" for k, v in source_hashes.items()],
        "",
    ])
    (ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text(freeze_md, encoding="utf-8")
    print(f"[CA2-FREEZE] Frozen {len(source_hashes)} files. d4_ridge={dev_d4['selected_ridge_alpha_mult']}, d4_tsvd={dev_d4['selected_tsvd_rel_cutoff']}, f4_thresh={dev_f4['selected_f4_cond_thresh']}.")
    return freeze_manifest


def run_locked_eval_phase() -> Dict[str, Any]:
    import json
    freeze_manifest = json.loads((ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    for fname, expected_sha in freeze_manifest["source_hashes"].items():
        actual_sha = sha256_file(SRC_DIR / fname)
        if actual_sha != expected_sha:
            raise RuntimeError(f"PRE-RUN FREEZE VIOLATION on src/{fname}: expected {expected_sha}, got {actual_sha}")

    monitor = ResourceLedgerMonitor(sample_interval_s=0.5)
    monitor.start_background_sampler()
    print(f"[CA2-RUN] Priority verified: {monitor.priority_info}; Host avail RAM: {monitor.host_startup['avail_phys_gib']} GiB")

    print("[CA2-RUN] Stage 0: Stateful Worker ABI & OS IPC Isolation...")
    s0 = run_stage_0(ROOT_DIR, monitor)
    print(f"[CA2-RUN] Stage 0 overall_pass={s0['overall_pass']}")

    print("[CA2-RUN] Stage A: Exact Math Witnesses A1..A9...")
    sa = run_stage_a(ROOT_DIR, monitor)
    print(f"[CA2-RUN] Stage A overall_pass={sa['overall_pass']}")

    dev_cal = freeze_manifest["dev_calibration"]
    frozen_tuning = {"d4": dev_cal["d4"], "d8": dev_cal["d8"]}
    raw_f4 = dev_cal["f4_thresh"]["selected_f4_cond_thresh"]
    f4_thresh = float("inf") if raw_f4 == "inf" else float(raw_f4)

    print("[CA2-RUN] Stage B: Primary 12 + Stress 11 Continuous Acquisition Benchmarks...")
    sb = run_stage_b(ROOT_DIR, frozen_tuning, monitor)
    print(f"[CA2-RUN] Stage B complete (12 primary + 11 stress).")

    print("[CA2-RUN] Stage C: Certified Spectral Bounds & U0/U1 Calibration...")
    sc = run_stage_c(ROOT_DIR, monitor)
    print(f"[CA2-RUN] Stage C complete (pooled valid={sc['pooled_calibrated_gaussian_600']['unconditional_valid_fraction']:.4f}, det_viol={sc['c3_deterministic_lane']['violations']}).")

    print("[CA2-RUN] Stage D: Equal-Budget Audits & Stress Noise Cells...")
    sd = run_stage_d(ROOT_DIR, monitor)
    print("[CA2-RUN] Stage D complete.")

    print("[CA2-RUN] Stage E: Teaching Competence & 720 Stateful Causal Forks...")
    se = run_stage_e(ROOT_DIR, monitor)
    print("[CA2-RUN] Stage E complete.")

    print("[CA2-RUN] Stage F: Integrated Governance Policies & Pareto Frontier...")
    sf = run_stage_f(ROOT_DIR, f4_thresh, monitor)
    print("[CA2-RUN] Stage F complete.")

    print("[CA2-RUN] Stage G: Gates, Counterexamples, Reproducibility & Handoff...")
    sg = run_stage_g(ROOT_DIR, s0, sa, sb, sc, sd, se, sf, freeze_manifest, monitor)
    print(f"[CA2-RUN] Stage G complete: all_gates_pass={sg['all_gates_pass']}, repro_ok={sg['reproducibility_verified']}")
    return sg


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--phase", choices=["freeze", "run", "all"], required=True)
    args = parser.parse_args()
    if args.phase in ("freeze", "all"):
        run_freeze_phase()
    if args.phase in ("run", "all"):
        run_locked_eval_phase()
