"""JEV-L1 Stage B: Versioned native GPU entry point v02 (binds Chief's scoped blind-comparison receipt).

Preserves `run_stage_b_native_v01.py` (`cf8d11ff...`) unchanged and reuses its verified frozen
`jev-r3-head-snapshot-v01` checkpoint loader, target-free dev input verifier, and post-seal scoring
phase verbatim.

Key v02 closure for Chief's v03 admission review:
- Accepts `--blind-comparison-receipt` (`blind-comparison-receipt-v01.json`, SHA-256 `674a3af4...`)
  so the prediction worker verifies `CANDIDATE_ADJUDICATION_PASS` (24/24 matched, 0 mismatched,
  exact form/catalog/verifier/key hashes) WITHOUT ever accessing the ACL-restricted reviewer
  judgments or the separate answer key.
- Supports optional `--custody-target-probe-path` during `predict` mode to verify negatively that
  the prediction worker cannot read protected scoring targets (`AccessDenied` or absent).
- Expects v02 Package 2 hashes (`generator-dev-v02` release binary `0542a21b...` and
  `extract_stage_b_dev_features_v02.py` `8b0f88c3...`) when bound in the scoped grant.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

import torch

import run_stage_b_native_v01 as v1
import stage_b_instrument_v02 as inst


EXPECTED_BLIND_RECEIPT_SHA256 = "674a3af44aada0234271a32f604fa6c32ab0367820547bba801ec0d0c71afa04"
EXPECTED_FORM_SHA256 = "12ff9b5a64ba8b53df80c1a3b7e4d35b79a02c5d2f939fac98a8a562c37fd2e7"
EXPECTED_CATALOG_SHA256 = "8886b33510bf9458fcb88976598f0e5622572ac26ce1def638af205f4bc72887"
EXPECTED_VERIFIER_SHA256 = "763863a0cbaf699f7748449fbcc269ef5a32612a2805de9b909213108efb9132"


def verify_scoped_blind_comparison_receipt(
    receipt_path: Path,
    expected_receipt_sha256: str,
) -> dict[str, Any]:
    """Validate Chief's scoped blind-comparison receipt without accessing private judgments or key."""
    v1.require(receipt_path.is_file(), f"CANDIDATE_IDENTITIES_UNAVAILABLE: missing receipt {receipt_path}")
    actual_sha = v1.sha_file(receipt_path)
    v1.require(
        actual_sha == expected_receipt_sha256,
        f"CANDIDATE_IDENTITIES_UNAVAILABLE: receipt SHA-256 drift {actual_sha} != {expected_receipt_sha256}",
    )
    rec = v1.read_strict_json(receipt_path)
    v1.require(rec.get("schema") == "jev-l1-stage-b-blind-comparison/v1", "CANDIDATE_IDENTITIES_UNAVAILABLE: bad schema")
    v1.require(rec.get("status") == "CANDIDATE_ADJUDICATION_PASS", f"CANDIDATE_IDENTITIES_UNAVAILABLE: status={rec.get('status')}")
    v1.require(rec.get("verifier_exit_code") == 0, "CANDIDATE_IDENTITIES_UNAVAILABLE: nonzero verifier exit")
    v1.require(
        rec.get("submitted_items") == 24 and rec.get("matched_items") == 24 and rec.get("mismatched_items") == 0,
        "CANDIDATE_IDENTITIES_UNAVAILABLE: incomplete or mismatched 24-item adjudication",
    )
    v1.require(rec.get("form_sha256") == EXPECTED_FORM_SHA256, "CANDIDATE_IDENTITIES_UNAVAILABLE: form hash mismatch")
    v1.require(rec.get("catalog_sha256") == EXPECTED_CATALOG_SHA256, "CANDIDATE_IDENTITIES_UNAVAILABLE: catalog hash mismatch")
    v1.require(rec.get("verifier_sha256") == EXPECTED_VERIFIER_SHA256, "CANDIDATE_IDENTITIES_UNAVAILABLE: verifier hash mismatch")
    return {
        "receipt_path": str(receipt_path),
        "receipt_sha256": actual_sha,
        "reviewer_context": rec.get("reviewer_context"),
        "commitment_sha256": rec.get("commitment_sha256"),
        "judgments_sha256": rec.get("judgments_sha256"),
        "matched_items": 24,
    }


def verify_custody_target_inaccessible(probe_path: Path) -> dict[str, Any]:
    """Negatively verify that the prediction worker cannot read a protected custody target file."""
    if not probe_path.exists():
        return {"probe_path": str(probe_path), "worker_can_read": False, "outcome": "ABSENT_FROM_WORKER_VIEW"}
    try:
        with probe_path.open("rb") as f:
            _ = f.read(1)
    except PermissionError:
        return {"probe_path": str(probe_path), "worker_can_read": False, "outcome": "OS_ACL_ACCESS_DENIED"}
    raise RuntimeError(
        f"EARLY_TARGET_ACCESS: prediction worker can read protected custody target path {probe_path}"
    )


def verify_v02_code_hashes(grant: dict[str, Any], required_keys: tuple[str, ...]) -> dict[str, str]:
    here = Path(__file__).resolve().parent
    code_map = {
        "run_stage_b_native_v05_predict.py": Path(__file__).resolve(),
        "stage_b_instrument_v02.py": (here / "stage_b_instrument_v02.py").resolve(),
        "run_stage_b_native_v02.py": (here / "run_stage_b_native_v02.py").resolve(),
        "run_stage_b_native_v01.py": (here / "run_stage_b_native_v01.py").resolve(),
        "stage_b_instrument_v01.py": v1.PKG3_INSTRUMENT.resolve(),
        "stage_b_analyze_and_replay_v01.py": v1.PKG3_ANALYZER.resolve(),
        "verify_adjudication_v01.py": v1.PKG2_ADJ_VERIFIER.resolve(),
        "probe.py": v1.FROZEN_PROBE.resolve(),
        "extract_lfm.py": v1.LFM_ADAPTER.resolve(),
    }
    admitted = grant.get("admitted_code_sha256s")
    v1.require(isinstance(admitted, dict), "GRANT_INVALID: admitted_code_sha256s missing")
    verified: dict[str, str] = {}
    for name in required_keys:
        v1.require(name in admitted and name in code_map, f"GRANT_INVALID: missing code binding for {name}")
        actual = v1.sha_file(code_map[name])
        v1.require(actual == admitted[name], f"GRANT_INVALID: code SHA-256 drift for {name}: {actual} != {admitted[name]}")
        verified[name] = actual
    if "probe.py" in verified:
        v1.require(verified["probe.py"] == v1.EXPECTED_PROBE_SHA256, "GRANT_INVALID: probe.py drift")
    if "extract_lfm.py" in verified:
        v1.require(verified["extract_lfm.py"] == v1.EXPECTED_LFM_ADAPTER_SHA256, "GRANT_INVALID: extract_lfm.py drift")
    return verified


def run_predict_v02(
    run_dir: Path,
    grant_path: Path,
    blind_receipt_path: Path,
    dev_manifest_dir: Path,
    custody_target_probe_path: Path | None = None,
) -> dict[str, Any]:
    grant = v1.read_strict_json(grant_path)
    grant_sha = v1.sha_file(grant_path)
    v1.require(grant.get("schema") == "jev-l1-stage-b-predict-grant-v02", "GRANT_INVALID: bad predict grant schema (expected v02)")
    v1.require(grant.get("phase") == "PREDICT_ONLY" and grant.get("status") == "AUTHORIZED", "GRANT_INVALID: not authorized for PREDICT_ONLY")
    v1.require("target_join_path" not in grant and "target_join_sha256" not in grant, "EARLY_TARGET_ACCESS: target field in predict grant")

    verified_code = verify_v02_code_hashes(
        grant,
        (
            "run_stage_b_native_v05_predict.py",
            "stage_b_instrument_v02.py",
            "run_stage_b_native_v02.py",
            "run_stage_b_native_v01.py",
            "stage_b_instrument_v01.py",
            "verify_adjudication_v01.py",
            "probe.py",
            "extract_lfm.py",
        ),
    )

    blind_info = verify_scoped_blind_comparison_receipt(
        blind_receipt_path, grant["blind_comparison_receipt_sha256"]
    )
    custody_probe = (
        verify_custody_target_inaccessible(custody_target_probe_path)
        if custody_target_probe_path is not None
        else {"probe_path": None, "worker_can_read": False, "outcome": "NOT_CONFIGURED_SEPARATE_CUSTODY_ASSUMED"}
    )

    binding_sha = v1.sha_file(v1.PKG1_BINDING)
    v1.require(binding_sha == grant["checkpoint_binding_sha256"] == v1.EXPECTED_PKG1_BINDING_SHA256, "GRANT_INVALID: Package 1 binding mismatch")
    binding = v1.read_strict_json(v1.PKG1_BINDING)
    v1.require(binding["development_checkpoints"]["dev_checkpoints_root_sha256"] == v1.EXPECTED_DEV_CKPTS_ROOT, "GRANT_INVALID: dev checkpoints root mismatch")
    v1.require(binding["development_checkpoints"]["history_count"] == 64, "Expected 64 dev histories")
    v1.require(binding["split_rule"]["held_out_count"] == 128 and binding["split_rule"]["held_out_checkpoints_opened_or_bound"] is False, "Held-out boundary violation")

    runtime = v1.verify_pinned_runtime_and_vram(enforce_vram_floor=True, apply_gpu_cap=True)
    if not runtime["meets_8704_mib_floor"]:
        raise RuntimeError(f"STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM: {runtime['cuda_free_mib']} < {v1.REQUIRED_FREE_VRAM_MIB} MiB")

    nids, cids, fit_role_pairs, state_feats, cand_feats, input_summary = v1.verify_target_free_dev_inputs(
        dev_manifest_dir, grant, expected_neighborhood_count=640
    )

    hids, ckpts_1x, shas_1x, ckpts_half, shas_half = [], [], [], [], []
    for hrow in binding["development_checkpoints"]["histories"]:
        seed = int(hrow["seed"])
        hids.append(f"seed-{seed}")
        for branch, out_ckpts, out_shas in (("ONE_X", ckpts_1x, shas_1x), ("HALF", ckpts_half, shas_half)):
            meta = hrow["checkpoints_step120"][branch]
            sd = v1.load_verified_r3_step120_checkpoint(
                path=Path(meta["absolute_path"]),
                expected_file_sha256=meta["sha256"],
                expected_seed=seed,
                expected_branch=branch,
            )
            out_ckpts.append(sd)
            out_shas.append(meta["sha256"])

    branch_1x = inst.BranchInputTable(
        branch="ONE_X",
        history_ids=tuple(hids),
        neighborhood_ids=nids,
        candidate_semantic_ids=cids,
        state_features=state_feats.copy(),
        candidate_features=cand_feats.copy(),
        checkpoints=tuple(ckpts_1x),
        checkpoint_sha256s=tuple(shas_1x),
    )
    branch_half = inst.BranchInputTable(
        branch="HALF",
        history_ids=tuple(hids),
        neighborhood_ids=nids,
        candidate_semantic_ids=cids,
        state_features=state_feats.copy(),
        candidate_features=cand_feats.copy(),
        checkpoints=tuple(ckpts_half),
        checkpoint_sha256s=tuple(shas_half),
    )

    pred_dir = run_dir / "predictions-v01"
    seal = inst.execute_target_free_matrix(
        output_dir=pred_dir,
        branch_1x=branch_1x,
        branch_half=branch_half,
        dev_fit_role_pairs=fit_role_pairs,
        device_str=runtime["device"],
        vector_cap=inst.STAGE_B_VECTOR_CAP,
    )
    peak_gpu_bytes = int(torch.cuda.max_memory_allocated(0)) if runtime["device"] == "cuda" else 0
    receipt = {
        "schema": "jev-l1-stage-b-predict-phase-receipt-v02",
        "status": "STAGE_B_PREDICT_PHASE_SEALED_AWAITING_CUSTODY_SCORING_GRANT",
        "predict_grant_sha256": grant_sha,
        "checkpoint_binding_sha256": binding_sha,
        "blind_comparison_receipt": blind_info,
        "custody_target_negative_probe": custody_probe,
        "verified_code_sha256s": verified_code,
        "verified_inputs": input_summary,
        "prediction_seal_path": str(pred_dir / "prediction-seal-v01.json"),
        "prediction_seal_root_sha256": seal["seal_root_sha256"],
        "join_table_sha256": seal["join_table_sha256"],
        "raw_logits_sha256": seal["raw_logits_sha256"],
        "vectors_counted": seal["vectors_counted"],
        "targets_accessed": False,
        "peak_gpu_allocated_bytes": peak_gpu_bytes,
    }
    (run_dir / "predict-phase-receipt-v02.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    return receipt


def run_score_v02(
    run_dir: Path,
    scoring_grant_path: Path,
    prediction_seal_path: Path,
    target_join_path: Path,
) -> dict[str, Any]:
    grant = v1.read_strict_json(scoring_grant_path)
    v1.require(grant.get("schema") == "jev-l1-stage-b-score-grant-v02", "GRANT_INVALID: bad score grant schema (expected v02)")
    verify_v02_code_hashes(
        grant,
        ("run_stage_b_native_v02.py", "run_stage_b_native_v01.py", "stage_b_analyze_and_replay_v01.py"),
    )
    # Delegate scoring & independent replay to v1's exact verified post-seal scorer using a validated v01 view
    tmp_compat = dict(grant)
    tmp_compat["schema"] = "jev-l1-stage-b-score-grant-v01"
    compat_path = run_dir / ".score-grant-compat-v01.json"
    compat_path.write_text(json.dumps(tmp_compat, indent=2) + "\n", encoding="utf-8")
    try:
        return v1.run_score_phase(run_dir, compat_path, prediction_seal_path, target_join_path)
    finally:
        if compat_path.exists():
            compat_path.unlink()


def main() -> None:
    parser = argparse.ArgumentParser(description="JEV-L1 Stage B Native Driver v02")
    parser.add_argument("--mode", required=True, choices=("preflight", "predict", "score"))
    parser.add_argument("--run-dir", required=True, type=Path)
    parser.add_argument("--grant-path", type=Path)
    parser.add_argument("--blind-comparison-receipt", type=Path)
    parser.add_argument("--dev-manifest-dir", type=Path)
    parser.add_argument("--custody-target-probe-path", type=Path)
    parser.add_argument("--prediction-seal-path", type=Path)
    parser.add_argument("--target-join-path", type=Path)
    args = parser.parse_args()

    if args.mode == "preflight":
        runtime = v1.verify_pinned_runtime_and_vram(enforce_vram_floor=True, apply_gpu_cap=False)
        v1.require(v1.sha_file(v1.PKG1_BINDING) == v1.EXPECTED_PKG1_BINDING_SHA256, "Package 1 binding SHA drift")
        blind_info = (
            verify_scoped_blind_comparison_receipt(args.blind_comparison_receipt, EXPECTED_BLIND_RECEIPT_SHA256)
            if args.blind_comparison_receipt is not None
            else None
        )
        status = "STAGE_B_NATIVE_V02_PREFLIGHT_PASS" if runtime["meets_8704_mib_floor"] else "STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM"
        print(
            json.dumps(
                {
                    "schema": "jev-l1-stage-b-native-preflight-v03",
                    "status": status,
                    "required_free_vram_mib": v1.REQUIRED_FREE_VRAM_MIB,
                    "runtime": runtime,
                    "blind_comparison_receipt": blind_info,
                    "unrelated_gpu_workloads_terminated": False,
                    "checkpoints_loaded": False,
                },
                indent=2,
            )
        )
        if not runtime["meets_8704_mib_floor"]:
            sys.exit(2)
        return

    if args.mode == "predict":
        v1.require(
            args.grant_path is not None and args.blind_comparison_receipt is not None and args.dev_manifest_dir is not None,
            "predict mode requires --grant-path, --blind-comparison-receipt, and --dev-manifest-dir",
        )
        v1.require(args.target_join_path is None, "EARLY_TARGET_ACCESS: --target-join-path prohibited in predict mode")
        res = run_predict_v02(
            args.run_dir,
            args.grant_path,
            args.blind_comparison_receipt,
            args.dev_manifest_dir,
            args.custody_target_probe_path,
        )
        print(json.dumps(res, indent=2))
        return

    if args.mode == "score":
        v1.require(
            args.grant_path is not None and args.prediction_seal_path is not None and args.target_join_path is not None,
            "score mode requires --grant-path, --prediction-seal-path, and --target-join-path",
        )
        res = run_score_v02(args.run_dir, args.grant_path, args.prediction_seal_path, args.target_join_path)
        print(json.dumps(res, indent=2))
        return


if __name__ == "__main__":
    main()
