"""FIREFLY XVII · CA-3 Orchestrator (`sbp-15-ca03-adaptive-experience-selection-v01`):
1. Verifies Stage P-a002 Gate P clearance & readback BEFORE touching any CA-3 EVAL.
2. `--preflight-dev`: runs full DEV smoke suite across Stages A, Phase B, C, D, E, F strictly on DEV seeds [13111,13222,13333].
3. `--full`: calibrates DEV thresholds for Stage D, cryptographically freezes FROZEN-EXPERIMENTAL-DESIGN.json,
   executes locked CA-3 EVAL across Stages A -> Phase B -> C -> D -> E -> F -> G under Win32 0x4000 & <= 0.8s RSS monitor.
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "NUMEXPR_NUM_THREADS", "VECLIB_MAXIMUM_THREADS"):
    os.environ[_env_k] = "1"
sys.dont_write_bytecode = True

import json
import pathlib
import time

from ca03_closeout import run_stage_g
from ca03_common import (
    CA3_DEV_SEEDS,
    CA3_EVAL_SEEDS,
    ResourceLedgerMonitor,
    enforce_below_normal_priority,
    sha256_file,
    write_json_checked,
)
from ca03_continuity_econ import run_stage_f
from ca03_exp_basis import run_phase_b
from ca03_func_info import run_stage_c
from ca03_geom_ref import run_stage_a
from ca03_nonmyopic import calibrate_dev_stage_d, run_stage_d
from ca03_reciprocal import run_stage_e

ROOT = pathlib.Path(__file__).resolve().parent.parent
STAGE_P_A002_DIR = ROOT.parent / "sbp-15-ca02-audit-admission-v01-a002"
SRC_FILES = [
    "ca03_common.py",
    "ca03_worker_abi.py",
    "ca03_geom_ref.py",
    "ca03_exp_basis.py",
    "ca03_func_info.py",
    "ca03_nonmyopic.py",
    "ca03_reciprocal.py",
    "ca03_continuity_econ.py",
    "ca03_closeout.py",
    "ca03_run.py",
]


def _assert_stage_p_gate_cleared() -> pathlib.Path:
    gate_p = STAGE_P_A002_DIR / "STAGE-P-GATE-DISPOSITION.json"
    src_rb = STAGE_P_A002_DIR / "SOURCE-READBACK-VERIFICATION.json"
    raw_rb = STAGE_P_A002_DIR / "RAW-EVIDENCE-READBACK-VERIFICATION.json"
    gdoc = json.loads(gate_p.read_text(encoding="utf-8"))
    if not (gdoc.get("pass") and gdoc.get("ca3_eval_unblocked")):
        raise RuntimeError(f"Gate P not cleared! {gdoc}")
    if not (json.loads(src_rb.read_text(encoding="utf-8")).get("all_verified") and json.loads(raw_rb.read_text(encoding="utf-8")).get("all_verified")):
        raise RuntimeError("Stage P-a002 Library readback verification missing!")
    return gate_p


def run_dev_preflight() -> dict:
    _assert_stage_p_gate_cleared()
    a = run_stage_a(ROOT, None)
    b = run_phase_b(ROOT, "DEV", CA3_DEV_SEEDS, n_per_fam=1, monitor=None)
    c = run_stage_c(ROOT, "DEV", CA3_DEV_SEEDS, n_per_fam=1, monitor=None)
    cal_d = calibrate_dev_stage_d(ROOT)
    d = run_stage_d(ROOT, "DEV", CA3_DEV_SEEDS, cal_d, n_per_fam=1, monitor=None)
    e = run_stage_e(ROOT, "DEV", CA3_DEV_SEEDS, n_per_fam=1, monitor=None)
    f = run_stage_f(ROOT, "DEV", CA3_DEV_SEEDS, a, b, c, d, e, n_per_fam=1, monitor=None)
    assert not (ROOT / "EXPOSURE-LEDGER.jsonl").exists(), "Unexpected EVAL exposure ledger during DEV preflight!"
    doc = {
        "preflight_pass": True,
        "a_pass": bool(a["A1_transported_rank"]["exact_match_blind"] and a["A2_matroid_cost"]["greedy_matches_bruteforce"]),
        "b_cells": len(b["cells"]), "c_cells": len(c["cells"]),
        "d_cal": cal_d, "d_cells": len(d["cells"]), "e_cells": len(e["cells"]),
        "f_pres": f["preservation_forks"],
    }
    write_json_checked(ROOT / "DEV-PREFLIGHT-SUMMARY.json", doc)
    return doc


def main() -> None:
    mode = sys.argv[1] if len(sys.argv) > 1 else "--full"
    prio = enforce_below_normal_priority()
    assert prio["priority_verified"], f"Priority check failed: {prio}"
    gate_p_path = _assert_stage_p_gate_cleared()

    if mode in ("--preflight-dev", "--full"):
        pre = run_dev_preflight()
        if mode == "--preflight-dev":
            print(json.dumps({"preflight_pass": pre["preflight_pass"], "priority": prio["priority_class_hex"], "d_cal": pre["d_cal"]}))
            return

    freeze_path = ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json"
    if freeze_path.exists():
        raise RuntimeError("FROZEN-EXPERIMENTAL-DESIGN.json already exists! Halting to forbid post-exposure refreeze.")

    cal_doc = calibrate_dev_stage_d(ROOT)
    write_json_checked(freeze_path, {
        "campaign": "sbp-15-ca03-adaptive-experience-selection-v01",
        "prerequisite_gate_p_a002": str(gate_p_path),
        "qualification": "HOLD",
        "review": "ai_only",
        "frozen_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "dev_seeds": CA3_DEV_SEEDS,
        "eval_seeds": CA3_EVAL_SEEDS,
        "dev_calibrated_stage_d": cal_doc,
        "source_sha256": {fn: sha256_file(ROOT / "src" / fn) for fn in SRC_FILES},
    })

    t0_eval = time.perf_counter()
    mon = ResourceLedgerMonitor(sample_interval_s=0.8)
    mon.start_background_sampler()
    try:
        res_a = run_stage_a(ROOT, mon)
        res_b = run_phase_b(ROOT, "EVAL", CA3_EVAL_SEEDS, n_per_fam=24, monitor=mon)
        res_c = run_stage_c(ROOT, "EVAL", CA3_EVAL_SEEDS, n_per_fam=24, monitor=mon)
        res_d = run_stage_d(ROOT, "EVAL", CA3_EVAL_SEEDS, cal_doc, n_per_fam=24, monitor=mon)
        res_e = run_stage_e(ROOT, "EVAL", CA3_EVAL_SEEDS, n_per_fam=24, monitor=mon)
        res_f = run_stage_f(ROOT, "EVAL", CA3_EVAL_SEEDS, res_a, res_b, res_c, res_d, res_e, n_per_fam=4, monitor=mon)
    finally:
        mon.stop_background_sampler()
    env_doc = mon.snapshot_summary()
    write_json_checked(ROOT / "ENVIRONMENT-AND-MONITOR-RECEIPTS.json", env_doc)
    total_wall_s = time.perf_counter() - t0_eval

    gates_doc = run_stage_g(
        ROOT, gate_p_path, freeze_path, SRC_FILES,
        res_a, res_b, res_c, res_d, res_e, res_f, env_doc, total_wall_s,
    )
    print(json.dumps({"ca3_all_gates_pass": gates_doc["all_gates_pass"], "wall_s": round(total_wall_s, 3), "peak_mib": env_doc["conservative_process_tree_peak_mib"]}))


if __name__ == "__main__":
    main()
