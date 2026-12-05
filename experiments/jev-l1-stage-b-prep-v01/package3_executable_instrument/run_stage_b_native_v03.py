"""Custody-bound Windows launcher for the frozen Stage B development flight."""

from __future__ import annotations

import argparse
import ctypes
import hashlib
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from stage_b_controls_v03 import (
    CPU_LIMIT_MS, GPU_PHASES, PHASES, approved_policy, current_process_sid,
    finish, flight_lock, require, require_custody_canary, require_custody_denial,
    require_free_gpu, reserve, sha_file, verified_grant,
)
from stage_b_job_v03 import child_environment, read_platform_helper, run_job

EXPERIMENTS = HERE.parents[1]
PKG2 = HERE.parent / "package2_scientific_population"
PKG1 = HERE.parent / "package1_checkpoint_identity/stage-b-checkpoint-and-backbone-binding-v01.json"
JOB_HELPER = EXPERIMENTS / "e012-stage5/run_confined_job.py"
GENERATOR = Path("D:/cargo-targets/jev-l1-stage-b-generator-dev-v02/release/jev-l1-stage-b-dev-panel-generator-v01.exe")
GENERATOR_SHA = "0542a21b873e4a962df99ffb24902db35d6663949ee8622af25abb092cd80f59"
CATALOG = PKG2 / "candidate-catalog-proposal-v01.json"
PROJECTION = "l1-field-exclusion-domain-hashes-v01.json"
CANARY = "custody/compute-denial-canary.bin"
PANEL_FILES = ("dev-panel-targets-v01.jsonl", "dev-targets-seal-v01.json")


def code_files(python):
    driver_files = (
        "run_stage_b_native_v03.py", "stage_b_controls_v03.py", "stage_b_job_v03.py",
        "stage_b_worker_v03.py", "run_stage_b_native_v01.py", "run_stage_b_native_v02.py",
        "stage_b_instrument_v01.py", "stage_b_analyze_and_replay_v01.py",
    )
    return {
        **{name: HERE / name for name in driver_files},
        "python.exe": python,
        "generator_dev_v02_release.exe": GENERATOR,
        "run_confined_job.py": JOB_HELPER,
        "extract_stage_b_dev_features_v02.py": PKG2 / "extract_stage_b_dev_features_v02.py",
        "verify_adjudication_v01.py": PKG2 / "verify_adjudication_v01.py",
        "pkg2_catalog.json": CATALOG,
        "pkg1_binding.json": PKG1,
        "probe.py": EXPERIMENTS / "jev-frozen-readout-v01/probe.py",
        "extract_lfm.py": EXPERIMENTS / "jev-lfm-variable-v07/extract_lfm.py",
    }


def path_within(root, relative):
    path = root / relative
    require(path == path.resolve(strict=False) and path.is_relative_to(root), f"Noncanonical flight path: {relative}")
    return path


def launch(phase, policy):
    require(not ctypes.windll.shell32.IsUserAnAdmin(), "Stage B requires a non-admin execution principal")
    python = Path(sys.executable).resolve()
    root, grant, digest = verified_grant(policy, phase, current_process_sid(), code_files(python))
    require(
        grant.get("network_control") == "APPLICATION_OFFLINE_FLAGS_ACCEPTED"
        and grant.get("scratch_control") == "CUMULATIVE_POST_RUN_MEASUREMENT_ACCEPTED"
        and grant.get("cpu_control") == "JOB_USER_TIME_WITH_TOTAL_CPU_SUPERVISION_ACCEPTED",
        "Actual Stage B resource controls require a scoped custody binding",
    )
    require(grant.get("custody_canary_sha256") == policy["custody_canary_sha256"], "Custody canary scope drift")
    immutable_binding = {
        key: policy[key] for key in ("flight_id", "flight_root", "actor_sids", "custody_canary_sha256")
    }
    binding_digest = hashlib.sha256(json.dumps(immutable_binding, sort_keys=True).encode()).hexdigest()
    private = phase == "ScoreAndReplay"
    run_dir = path_within(root, f"{'custody' if private else 'runs'}/{phase}")
    dev = path_within(root, "public/dev")
    state_dir = path_within(root, "state")
    journal = state_dir / "aggregate-resource-journal-v03.json"
    deny_verdicts = {}
    if phase in GPU_PHASES:
        # Custody validates the same canary's existence and digest during BuildDevPanel.
        deny_verdicts["canary"] = require_custody_denial(root / CANARY)
        for item in PANEL_FILES:
            # Paths derive from the protected deployment root. A worker may lack
            # permission to resolve the custody directory, so probe directly.
            deny_verdicts[item] = require_custody_denial(root / "custody/panel" / item)
        require_free_gpu()
    else:
        require_custody_canary(path_within(root, CANARY), grant["custody_canary_sha256"])

    command = [
        python, "-I", "-B", HERE / "stage_b_worker_v03.py", phase, root, run_dir,
        Path(policy["grants"][phase]["path"]), digest,
    ]
    outputs = (run_dir,)
    if phase == "BuildDevPanel":
        projected = path_within(root, f"inputs/{PROJECTION}")
        projection_sha = grant["exclusion_projection_sha256"]
        require(sha_file(projected) == projection_sha, "Custody exclusion projection drift")
        require(sha_file(GENERATOR) == GENERATOR_SHA, "Frozen development generator drift")
        custody_panel = path_within(root, "custody/panel")
        require(not dev.exists() and not custody_panel.exists(), "Development outputs already exist")
        command = [GENERATOR, dev, custody_panel, projected, projection_sha, CATALOG, grant["admitted_code_sha256s"]["pkg2_catalog.json"]]
        outputs = (run_dir, dev, custody_panel)
    elif phase == "ExtractFeatures":
        outputs = (run_dir, dev)
    elif phase == "PredictOnly":
        blind = path_within(root, "inputs/blind-comparison-receipt-v01.json")
        require(Path(grant["blind_comparison_receipt_path"]) == blind, "Unapproved blind receipt path")
        require(sha_file(blind) == grant["blind_comparison_receipt_sha256"], "Blind comparison receipt drift")

    with flight_lock(state_dir):
        require(approved_policy() == policy, "Custody policy changed during phase admission")
        require(not run_dir.exists(), f"Phase output already exists: {phase}")
        helper = read_platform_helper(JOB_HELPER)
        record, cpu_left, gpu_left = reserve(
            journal, policy["flight_id"], binding_digest, phase, digest,
            allow_initialize=policy.get("allow_initialize") is True,
        )
        run_dir.mkdir()
        scratch = run_dir / "scratch"
        scratch.mkdir()
        if deny_verdicts:
            with (run_dir / "target-custody-probe.json").open("x", encoding="utf-8") as output:
                json.dump({"results": deny_verdicts, "actor_sid": grant["actor_sid"],
                           "canary_sha256": grant["custody_canary_sha256"],
                           "grant_sha256": digest}, output)
        gpu = phase in GPU_PHASES
        env = child_environment(python, scratch, gpu)
        report = run_job(helper, command, run_dir, env, cpu_left, gpu_left if gpu else CPU_LIMIT_MS)
        if phase == "BuildDevPanel" and report["exit_code"] == 0 and report["stop"] is None:
            require(all((custody_panel / item).is_file() for item in PANEL_FILES), "Custody panel output missing")
        if not finish(journal, record, report, (*outputs, state_dir)):
            raise RuntimeError(f"Stage B phase stopped: {phase}. See protected accounting and phase logs.")
        return {"phase": phase, "status": "PASS", "grant_sha256": digest,
                "library_event": grant["library_event"], "job": report}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("phase", choices=PHASES)
    phase = parser.parse_args().phase
    try:
        print(json.dumps(launch(phase, approved_policy()), indent=2))
    except (RuntimeError, OSError, ValueError, KeyError) as exc:
        sys.exit(str(exc))


if __name__ == "__main__":
    main()
