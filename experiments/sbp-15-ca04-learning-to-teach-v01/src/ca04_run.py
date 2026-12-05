"""CA-4 Campaign Orchestrator (--preflight-dev, --freeze, --run-eval) with Zero-Recidivism Governance."""
from __future__ import annotations

import argparse
import json
import pathlib
import sys
import time
from typing import Any, Dict

import numpy as np

from ca04_closeout import compile_hypotheses_gates_and_closeout, run_independent_replay, verify_teacher_isolation_invariant
from ca04_common import (
    CA4_CAMPAIGN_ID,
    CA4_DEV_SEEDS,
    CA4_EVAL_SEEDS,
    ResourceLedgerMonitor,
    enforce_below_normal_priority,
    sha256_file,
    write_json_checked,
)
from ca04_p0_ca3_qual import run_phase_p0
from ca04_p1_geometry import run_phase_p1
from ca04_p2_p3_teach import export_p2_p3_reports, run_phase_p2, run_phase_p3
from ca04_p4_p5_context_artifact import export_p4_p5_reports, run_phase_p4, run_phase_p5
from ca04_p6_p7_collective import export_p6_p7_reports, run_phase_p6, run_phase_p7
from ca04_worker_abi import AdmittedTeachingExecutor, GF2Participant, LinearRecipient, RecipientPublicPort


ROOT_DIR = pathlib.Path(__file__).resolve().parent.parent
SRC_DIR = pathlib.Path(__file__).resolve().parent
MANIFEST_PATH = ROOT_DIR / "CA04_EXECUTION_MANIFEST_V01.json"


def _run_negative_unit_tests() -> Dict[str, bool]:
    """Tests failure detection invariants BEFORE any freeze or EVAL run (Section 8 governance)."""
    # 1. Corrupted TeachingArtifact checksum must reject
    ex = AdmittedTeachingExecutor("neg_test_exec")
    r_bad = ex.admit_json_bytes(b'{"schema_version":"ca04_teaching_artifact_v1","sha256":"0000"}')
    # 2. Protected constraint contradiction must defer without changing w
    rec = LinearRecipient("neg_prot", np.array([[4.0, 1.0], [1.0, 1.0]]), C=np.array([[1.0, 0.0]]), b=np.array([0.0]))
    ack = rec.public_learn(np.array([1.0, 0.0]), 5.0, is_cal=False, auth_revision=False)
    # 3. Malformed GF(2) selector admission must reject & defer
    p = GF2Participant("neg_gf2", 3)
    r_gf2 = p.admit_selector_bytes(b"{broken-json")
    # 4. RecipientPublicPort isolation check
    iso = verify_teacher_isolation_invariant(SRC_DIR)
    return {
        "corrupted_artifact_rejected": not r_bad["admitted"],
        "contradiction_deferred_and_intact": bool(ack["deferred"] and np.allclose(rec.evaluator_get_w(), [0.0, 0.0])),
        "malformed_gf2_rejected": not r_gf2["accepted"],
        "public_port_isolated": iso["isolated"],
    }


def run_preflight_dev() -> int:
    prio = enforce_below_normal_priority()
    mon = ResourceLedgerMonitor(sample_interval_s=0.8)
    mon.start_background_sampler()
    dev_dir = ROOT_DIR / "dev_preflight"
    dev_dir.mkdir(parents=True, exist_ok=True)
    try:
        neg = _run_negative_unit_tests()
        assert all(neg.values()), f"Negative unit tests failed: {neg}"

        p0 = run_phase_p0(dev_dir, "DEV", CA4_DEV_SEEDS, n_per_seed=5, n_ipc_verify_per_dim=2, monitor=mon)
        p1 = run_phase_p1(dev_dir, "DEV", monitor=mon)
        p2 = run_phase_p2(dev_dir, "DEV", CA4_DEV_SEEDS, n_recip_per_kappa_seed=8, n_targets_per_recip=8, monitor=mon)
        p3 = run_phase_p3(dev_dir, "DEV", CA4_DEV_SEEDS, n_per_seed=6, monitor=mon)
        p4 = run_phase_p4(dev_dir, "DEV", CA4_DEV_SEEDS, n_ep_per_seed=6, monitor=mon)
        p5 = run_phase_p5(dev_dir, "DEV", CA4_DEV_SEEDS, n_per_seed=6, n_ipc_verify=2, monitor=mon)
        p6 = run_phase_p6(dev_dir, "DEV", CA4_DEV_SEEDS, n_per_seed=6, monitor=mon)
        p7 = run_phase_p7(dev_dir, "DEV", CA4_DEV_SEEDS, n_per_seed=6, monitor=mon)

        # Dry-run report emission inside dev_preflight/
        export_p2_p3_reports(dev_dir, p2, p3)
        export_p4_p5_reports(dev_dir, p4, p5)
        export_p6_p7_reports(dev_dir, p6, p7)
        compile_hypotheses_gates_and_closeout(
            dev_dir, SRC_DIR, p0, p1, p2, p3, p4, p5, p6, p7,
            {"manifest_sha256": "DEV_DRY_RUN", "replay_pass": True}, mon.snapshot_summary(), is_eval=False
        )
    finally:
        mon.stop_background_sampler()

    summary = {
        "split": "DEV_PREFLIGHT",
        "priority": prio,
        "negative_unit_tests": neg,
        "p0_g0_pass": p0["g0_pass"],
        "p1_g1_pass": p1["g1_pass"],
        "p2_pass": p2["pass"],
        "p3_pass": p3["pass"],
        "p4_pass": p4["pass"],
        "p5_pass": p5["pass"],
        "p6_pass": p6["pass"],
        "p7_g8_pass": p7["g8_pass"],
        "p7_g9_pass": p7["g9_pass"],
        "telemetry": mon.snapshot_summary(),
    }
    write_json_checked(dev_dir / "DEV_PREFLIGHT_SUMMARY.json", summary)
    print(json.dumps(summary, indent=2))
    ok = all([
        all(neg.values()),
        p0["g0_pass"], p1["g1_pass"], p2["pass"], p3["pass"],
        p4["pass"], p5["pass"], p6["pass"], p7["g8_pass"], p7["g9_pass"],
    ])
    return 0 if ok else 2


def freeze_execution_manifest() -> int:
    # Check no prior EVAL exposure exists before freeze
    ledger = ROOT_DIR / "EXPOSURE-LEDGER.jsonl"
    if ledger.exists() and any('"EVAL"' in ln for ln in ledger.read_text(encoding="utf-8").splitlines()):
        print("REFUSING FREEZE: EVAL exposures already recorded!", file=sys.stderr)
        return 3
    frozen_files = {}
    for fp in sorted(SRC_DIR.glob("*.py")) + [ROOT_DIR / "CA04_CAMPAIGN_CHARTER_V01.md"]:
        rel = str(fp.relative_to(ROOT_DIR)).replace("\\", "/")
        frozen_files[rel] = sha256_file(fp)
    manifest = {
        "campaign_id": CA4_CAMPAIGN_ID,
        "freeze_ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "eval_seeds": CA4_EVAL_SEEDS,
        "budgets_locked": {
            "p0_episodes_per_dim": 120,
            "p0_ipc_verify_per_dim": 6,
            "p2_kappas": [1, 3, 10, 30],
            "p2_sigmas": [0.0, 0.01, 0.1, 0.3],
            "p2_recipients_per_kappa_seed": 100,
            "p2_targets_per_recipient": 32,
            "p3_episodes_per_kappa_seed": 40,
            "p4_episodes_per_env_seed": 30,
            "p5_episodes_per_seed": 20,
            "p5_ipc_verify": 6,
            "p6_collectives_per_seed": 30,
            "p7_continuity_per_seed": 20,
            "p7_econ_per_regime_seed": 40,
            "p7_horizons": [1, 2, 4, 8, 16, 32, 64, 128],
        },
        "frozen_sources": frozen_files,
    }
    rec = write_json_checked(MANIFEST_PATH, manifest)
    print(f"FROZEN {MANIFEST_PATH} sha256={rec['sha256']}")
    return 0


def run_locked_eval() -> int:
    assert MANIFEST_PATH.exists(), "Cannot run EVAL before --freeze creates CA04_EXECUTION_MANIFEST_V01.json"
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    manifest_sha = sha256_file(MANIFEST_PATH)
    for rel, expected_sha in manifest["frozen_sources"].items():
        actual_sha = sha256_file(ROOT_DIR / rel)
        if actual_sha != expected_sha:
            print(f"FREEZE INTEGRITY HALT: {rel} modified ({actual_sha} != {expected_sha})", file=sys.stderr)
            return 4

    prio = enforce_below_normal_priority()
    mon = ResourceLedgerMonitor(sample_interval_s=0.8)
    mon.start_background_sampler()
    try:
        # Step A: P0 Prerequisite Gate G0 MUST pass before dependent CA-4 EVAL proceeds!
        p0 = run_phase_p0(
            ROOT_DIR, "EVAL", CA4_EVAL_SEEDS,
            n_per_seed=40, n_ipc_verify_per_dim=6, manifest_sha256=manifest_sha, monitor=mon
        )
        if not p0["g0_pass"]:
            print("PHASE P0 (GATE G0) FAILED! Halting dependent CA-4 evaluation cleanly.", file=sys.stderr)
            return 5

        # Step B: P1 Exact Teaching Geometry (G1)
        p1 = run_phase_p1(ROOT_DIR, "EVAL", monitor=mon)
        if not p1["g1_pass"]:
            print("PHASE P1 (GATE G1) FAILED! Halting dependent CA-4 evaluation cleanly.", file=sys.stderr)
            return 6

        # Step C: P2..P7 Locked EVAL
        p2 = run_phase_p2(ROOT_DIR, "EVAL", CA4_EVAL_SEEDS, n_recip_per_kappa_seed=100, n_targets_per_recip=32, manifest_sha256=manifest_sha, monitor=mon)
        p3 = run_phase_p3(ROOT_DIR, "EVAL", CA4_EVAL_SEEDS, n_per_seed=40, manifest_sha256=manifest_sha, monitor=mon)
        export_p2_p3_reports(ROOT_DIR, p2, p3)

        p4 = run_phase_p4(ROOT_DIR, "EVAL", CA4_EVAL_SEEDS, n_ep_per_seed=30, manifest_sha256=manifest_sha, monitor=mon)
        p5 = run_phase_p5(ROOT_DIR, "EVAL", CA4_EVAL_SEEDS, n_per_seed=20, n_ipc_verify=6, manifest_sha256=manifest_sha, monitor=mon)
        export_p4_p5_reports(ROOT_DIR, p4, p5)

        p6 = run_phase_p6(ROOT_DIR, "EVAL", CA4_EVAL_SEEDS, n_per_seed=30, manifest_sha256=manifest_sha, monitor=mon)
        p7 = run_phase_p7(ROOT_DIR, "EVAL", CA4_EVAL_SEEDS, n_per_seed=20, manifest_sha256=manifest_sha, monitor=mon)
        export_p6_p7_reports(ROOT_DIR, p6, p7)
    finally:
        mon.stop_background_sampler()

    telemetry = {"priority": prio, **mon.snapshot_summary()}
    write_json_checked(ROOT_DIR / "CA04_LIFECYCLE_TELEMETRY_V01.json", telemetry)

    # Independent Replay + Gate Ledger + Hypotheses + Closeout + Companions
    replay = run_independent_replay(ROOT_DIR, MANIFEST_PATH)
    closeout = compile_hypotheses_gates_and_closeout(
        ROOT_DIR, SRC_DIR, p0, p1, p2, p3, p4, p5, p6, p7, replay, telemetry, is_eval=True
    )
    print(json.dumps({
        "manifest_sha256": manifest_sha,
        "all_execution_gates_pass": closeout["gates_ledger"]["all_execution_gates_G0_to_G10_pass"],
        "companions_count": closeout["companions_count"],
        "telemetry": telemetry,
    }, indent=2))
    return 0 if closeout["gates_ledger"]["all_execution_gates_G0_to_G10_pass"] else 7


def main() -> int:
    ap = argparse.ArgumentParser(description="CA-4 Learning to Teach Orchestrator")
    ap.add_argument("--preflight-dev", action="store_true")
    ap.add_argument("--freeze", action="store_true")
    ap.add_argument("--run-eval", action="store_true")
    args = ap.parse_args()
    if args.preflight_dev:
        return run_preflight_dev()
    if args.freeze:
        return freeze_execution_manifest()
    if args.run_eval:
        return run_locked_eval()
    ap.print_help()
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
