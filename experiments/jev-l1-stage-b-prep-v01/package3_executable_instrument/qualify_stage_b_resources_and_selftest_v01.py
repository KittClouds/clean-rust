"""JEV-L1 Stage B Package 3: GPU/Resource qualification & corrected v02 regression self-test.

Strictly synthetic — zero real R3 checkpoints, zero LFM weights loaded, zero R3/dev/held-out populations.
Tests all three Chief-identified defects:
  1. Genuine cross-branch donor/recipient provenance join (rejecting self-comparison, candidate swaps,
     feature-byte drift, early target access, and pre-seal substitution for post-seal target join).
  2. Blinded adjudication verifier hardening (rejecting duplicate blind IDs, altered surface text
     with spoofed surface_text_sha256, duplicate JSON keys, and incomplete forms).
  3. Host GPU/VRAM telemetry against exact 8,704 MiB (8.5 GiB) admission floor without killing any
     unrelated host GPU workload.

Honest v02 fixture-vector accounting:
- Prior spent: 76 (Stage A) + 32 (v01 attempt-01) + 320 (v01 pass) = 428
- This v02 test: 320 (2 histories x 5 neighborhoods x 2 views x 16 conditions)
- Cumulative: 748 / 4,096 (3,348 reserve remaining)
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import platform
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

import numpy as np
import torch

import stage_b_analyze_and_replay_v01 as analyzer
import stage_b_instrument_v01 as inst


PRIOR_CUMULATIVE_VECTORS = 428  # 76 Stage A + 32 v01 attempt-01 + 320 v01 pass
V02_FIXTURE_CAP = 4096
REQUIRED_FREE_VRAM_MIB = 8704.0  # Exact 8.5 GiB = 8,704 MiB
REQUIRED_FREE_DISK_GIB = 10.0


def query_gpu_telemetry() -> dict[str, Any]:
    out = subprocess.check_output(
        [
            "nvidia-smi",
            "--query-gpu=name,driver_version,memory.total,memory.free,memory.used",
            "--format=csv,noheader,nounits",
        ],
        text=True,
    ).strip()
    parts = [p.strip() for p in out.split(",")]
    total_mib = float(parts[2])
    free_mib = float(parts[3])
    used_mib = float(parts[4])
    return {
        "gpu_name": parts[0],
        "driver_version": parts[1],
        "vram_total_mib": total_mib,
        "vram_free_mib": free_mib,
        "vram_used_mib": used_mib,
        "required_free_vram_mib": REQUIRED_FREE_VRAM_MIB,
        "deficit_mib": round(max(0.0, REQUIRED_FREE_VRAM_MIB - free_mib), 2),
        "meets_8704_mib_admission_floor_now": free_mib >= REQUIRED_FREE_VRAM_MIB,
    }


def load_adj_verifier() -> Any:
    adj_script = Path(__file__).resolve().parents[1] / "package2_scientific_population/verify_adjudication_v01.py"
    spec = importlib.util.spec_from_file_location("verify_adj_v02", adj_script)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main() -> None:
    out_path = Path(__file__).resolve().parent / "stage-b-resource-and-selftest-qualification-v01.json"

    gpu_info = query_gpu_telemetry()
    disk_d = shutil.disk_usage("D:\\")
    disk_d_free_gib = round(disk_d.free / (1024 ** 3), 2)
    device_str = "cuda" if torch.cuda.is_available() else "cpu"

    rng = np.random.default_rng(20261122)
    torch.manual_seed(20261122)

    H, N = 2, 5
    state_features = rng.standard_normal((N, 2, 2048)).astype(np.float32) * 0.25
    candidate_features = rng.standard_normal((N, 4, 2048)).astype(np.float32) * 0.25
    new_idx = np.array([1, 0, 1, 0, 1], dtype=np.int64)
    old_idx = np.array([0, 1, 0, 1, 0], dtype=np.int64)

    ckpts_1x, ckpts_half = [], []
    shas_1x, shas_half = [], []
    for h in range(H):
        base_head = inst.InstrumentedCompatibilityHead()
        sd_1x = {k: v.detach().clone() for k, v in base_head.state_dict().items()}
        sd_half = {k: v.detach().clone() + 0.02 * torch.randn_like(v) for k, v in sd_1x.items()}
        ckpts_1x.append(sd_1x)
        ckpts_half.append(sd_half)
        shas_1x.append(inst.sha_bytes(f"syn-1x-{h}".encode()))
        shas_half.append(inst.sha_bytes(f"syn-half-{h}".encode()))

    history_ids = ("syn-dev-h0", "syn-dev-h1")
    neighborhood_ids = tuple(f"syn-dev-n{i}" for i in range(N))
    candidate_semantic_ids = (
        ("fam::high_a", "fam::low_a", "fam::other_1", "fam::other_2"),
        ("fam::high_b", "fam::low_b", "fam::other_1", "fam::other_2"),
        ("fam::high_a", "fam::low_b", "fam::other_1", "fam::other_2"),
        ("fam::high_b", "fam::low_a", "fam::other_1", "fam::other_2"),
        ("fam::high_a", "fam::low_a", "fam::other_1", "fam::other_2"),
    )
    dev_fit_role_pairs = [
        {"old_semantic_id": candidate_semantic_ids[i][int(old_idx[i])], "new_semantic_id": candidate_semantic_ids[i][int(new_idx[i])]}
        for i in range(N)
    ]

    branch_1x = inst.BranchInputTable(
        branch="ONE_X",
        history_ids=history_ids,
        neighborhood_ids=neighborhood_ids,
        candidate_semantic_ids=candidate_semantic_ids,
        state_features=state_features.copy(),
        candidate_features=candidate_features.copy(),
        checkpoints=tuple(ckpts_1x),
        checkpoint_sha256s=tuple(shas_1x),
    )
    branch_half = inst.BranchInputTable(
        branch="HALF",
        history_ids=history_ids,
        neighborhood_ids=neighborhood_ids,
        candidate_semantic_ids=candidate_semantic_ids,
        state_features=state_features.copy(),
        candidate_features=candidate_features.copy(),
        checkpoints=tuple(ckpts_half),
        checkpoint_sha256s=tuple(shas_half),
    )

    neg_checks: dict[str, bool] = {}

    t0 = time.perf_counter()
    with tempfile.TemporaryDirectory(prefix="jev_l1_stage_b_selftest_v02_") as tmp:
        tmp_dir = Path(tmp)
        pred_dir = tmp_dir / "sealed-predictions"

        # --- Positive end-to-end run (320 vectors) ---
        seal = inst.execute_target_free_matrix(
            output_dir=pred_dir,
            branch_1x=branch_1x,
            branch_half=branch_half,
            dev_fit_role_pairs=dev_fit_role_pairs,
            device_str=device_str,
            vector_cap=320,
        )
        elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 2)
        seal_path = pred_dir / "prediction-seal-v01.json"

        # Create physically separate sealed post-seal target-join JSONL
        targets_dir = tmp_dir / "sealed-targets"
        targets_dir.mkdir()
        target_join_path = targets_dir / "dev-panel-targets-v01.jsonl"
        with target_join_path.open("w", encoding="utf-8", newline="\n") as tf:
            for i in range(N):
                oi, ni = int(old_idx[i]), int(new_idx[i])
                a_probs = [0.05, 0.05, 0.05, 0.05]
                f_probs = [0.05, 0.05, 0.05, 0.05]
                a_probs[oi] = 0.85
                f_probs[ni] = 0.85
                tf.write(
                    json.dumps(
                        {
                            "neighborhood_id": neighborhood_ids[i],
                            "candidate_semantic_ids": list(candidate_semantic_ids[i]),
                            "old_semantic_id": candidate_semantic_ids[i][oi],
                            "new_semantic_id": candidate_semantic_ids[i][ni],
                            "anchor_target": a_probs,
                            "fact_target": f_probs,
                        }
                    )
                    + "\n"
                )
        target_join_sha = analyzer.sha_file(target_join_path)

        analysis_path = tmp_dir / "dev-analysis-v02.json"
        analysis = analyzer.analyze_sealed_predictions(seal_path, target_join_path, target_join_sha, analysis_path)
        replay = analyzer.independent_replay_verify(seal_path, target_join_path, target_join_sha, analysis_path)

        # --- Negative Check 1a: Self-comparison of join key list rejected (0 head forwards) ---
        k1 = inst.derive_branch_join_keys_for_history(branch_1x, 0)
        try:
            inst.verify_cross_branch_join_keys(k1, k1)
            neg_checks["self_compared_join_keys_rejected"] = False
        except RuntimeError as exc:
            neg_checks["self_compared_join_keys_rejected"] = "independently derived" in str(exc)

        # --- Negative Check 1b: Cross-branch candidate swap rejected before any head forward (0 head forwards) ---
        swapped_cids = list(candidate_semantic_ids)
        swapped_cids[0] = (swapped_cids[0][0], swapped_cids[0][2], swapped_cids[0][1], swapped_cids[0][3])
        bad_half_cand = inst.BranchInputTable(
            branch="HALF",
            history_ids=history_ids,
            neighborhood_ids=neighborhood_ids,
            candidate_semantic_ids=tuple(swapped_cids),
            state_features=state_features.copy(),
            candidate_features=candidate_features.copy(),
            checkpoints=tuple(ckpts_half),
            checkpoint_sha256s=tuple(shas_half),
        )
        try:
            inst.execute_target_free_matrix(
                output_dir=tmp_dir / "bad-cand-out",
                branch_1x=branch_1x,
                branch_half=bad_half_cand,
                dev_fit_role_pairs=dev_fit_role_pairs,
                device_str=device_str,
                vector_cap=320,
            )
            neg_checks["cross_branch_candidate_swap_rejected"] = False
        except RuntimeError as exc:
            neg_checks["cross_branch_candidate_swap_rejected"] = "cross-branch join mismatch" in str(exc)

        # --- Negative Check 1c: Cross-branch state feature byte drift rejected (0 head forwards) ---
        perturbed_st = state_features.copy()
        perturbed_st[0, 0, 0] += 1e-3
        bad_half_feat = inst.BranchInputTable(
            branch="HALF",
            history_ids=history_ids,
            neighborhood_ids=neighborhood_ids,
            candidate_semantic_ids=candidate_semantic_ids,
            state_features=perturbed_st,
            candidate_features=candidate_features.copy(),
            checkpoints=tuple(ckpts_half),
            checkpoint_sha256s=tuple(shas_half),
        )
        try:
            inst.execute_target_free_matrix(
                output_dir=tmp_dir / "bad-feat-out",
                branch_1x=branch_1x,
                branch_half=bad_half_feat,
                dev_fit_role_pairs=dev_fit_role_pairs,
                device_str=device_str,
                vector_cap=320,
            )
            neg_checks["cross_branch_feature_drift_rejected"] = False
        except RuntimeError as exc:
            neg_checks["cross_branch_feature_drift_rejected"] = "cross-branch join mismatch" in str(exc)

        # --- Negative Check 1d: Early target key inside dev_fit_role_pairs rejected (0 head forwards) ---
        bad_roles = [dict(r) for r in dev_fit_role_pairs]
        bad_roles[0]["anchor_target"] = [0.85, 0.05, 0.05, 0.05]
        try:
            inst.resolve_dev_fit_role_indices(candidate_semantic_ids, bad_roles)
            neg_checks["early_target_in_fit_metadata_rejected"] = False
        except RuntimeError as exc:
            neg_checks["early_target_in_fit_metadata_rejected"] = "EARLY_TARGET_ACCESS" in str(exc)

        # --- Negative Check 1e: Pre-seal artifact (dev-fit-objects) cannot substitute for post-seal target file ---
        dev_fit_path = Path(seal["dev_fit_objects_path"])
        try:
            analyzer.analyze_sealed_predictions(
                seal_path, dev_fit_path, analyzer.sha_file(dev_fit_path), tmp_dir / "bad-sub.json"
            )
            neg_checks["preseal_substitution_for_targets_rejected"] = False
        except RuntimeError as exc:
            neg_checks["preseal_substitution_for_targets_rejected"] = "TARGET_JOIN_INVALID" in str(exc)

        # --- Negative Check 1f: Tampered join-keys-v01.jsonl rejected by seal verification ---
        jk_path = Path(seal["join_keys_path"])
        orig_jk = jk_path.read_bytes()
        try:
            jk_path.write_bytes(orig_jk + b" ")
            analyzer.verify_prediction_seal(seal_path)
            neg_checks["tampered_join_keys_rejected"] = False
        except RuntimeError as exc:
            neg_checks["tampered_join_keys_rejected"] = "SEAL_INVALID" in str(exc)
        finally:
            jk_path.write_bytes(orig_jk)

        # --- Negative Check 1g: Permuted activations marked UNALIGNED ---
        z_a = rng.standard_normal((20, 128)).astype(np.float32)
        align_neg = inst.fit_native_alignment(z_a, z_a[:, ::-1].copy())
        neg_checks["permuted_activations_marked_UNALIGNED"] = (align_neg["status"] == "UNALIGNED")

        # --- Negative Checks 2a/2b/2c: Hardened blinded adjudication verifier ---
        adj_mod = load_adj_verifier()
        form_src = Path(__file__).resolve().parents[1] / "package2_scientific_population/blinded-adjudication-form-v01.json"
        key_src = Path(__file__).resolve().parents[1] / "package2_scientific_population/blinded-adjudication-key-v01.json"
        base_form = json.loads(form_src.read_text(encoding="utf-8"))
        key_data = json.loads(key_src.read_text(encoding="utf-8"))

        # Helper: construct a synthetic completed form for negative tampering tests ONLY (never written to repo!)
        def make_synthetic_filled() -> dict[str, Any]:
            f = json.loads(json.dumps(base_form))
            f["adjudicator_id"] = "synthetic-negative-test-only"
            for row in f["items"]:
                exp = key_data["items"][row["blind_id"]]
                row["adjudicated_family"] = exp["family_slug"]
                row["adjudicated_pole"] = exp["expected_pole"]
                row["role_reverses_under_fact_flip"] = exp["expected_role_reverses"]
                row["unambiguous"] = True
            return f

        # 2a: Duplicate blind_id (replace last item with duplicate of first -> still 24 items, or append -> 25 items)
        dup_form = make_synthetic_filled()
        dup_form["items"].append(dict(dup_form["items"][0]))
        dup_path = tmp_dir / "adj-dup.json"
        dup_path.write_text(json.dumps(dup_form), encoding="utf-8")
        dup_res = adj_mod.verify_completed_form(dup_path)
        neg_checks["adjudication_duplicate_blind_id_rejected"] = (
            dup_res["status"] == "CANDIDATE_IDENTITIES_UNAVAILABLE" and dup_res.get("reason") == "duplicate_blind_ids"
        )

        # 2b: Altered surface_text with spoofed (unchanged) surface_text_sha256
        spoof_form = make_synthetic_filled()
        spoof_form["items"][0]["surface_text"] = spoof_form["items"][0]["surface_text"] + " [ALTERED]"
        spoof_path = tmp_dir / "adj-spoof-text.json"
        spoof_path.write_text(json.dumps(spoof_form), encoding="utf-8")
        spoof_res = adj_mod.verify_completed_form(spoof_path)
        neg_checks["adjudication_altered_surface_text_rejected"] = (
            spoof_res["status"] == "CANDIDATE_IDENTITIES_UNAVAILABLE"
            and spoof_res.get("failure_count") == 1
            and spoof_res["failures"][0]["text_hash_ok"] is False
        )

        # 2c: Duplicate JSON key rejected
        dup_key_path = tmp_dir / "adj-dup-key.json"
        dup_key_path.write_text('{"catalog_sha256":"a","catalog_sha256":"b"}', encoding="utf-8")
        try:
            adj_mod.verify_completed_form(dup_key_path)
            neg_checks["adjudication_duplicate_json_key_rejected"] = False
        except RuntimeError as exc:
            neg_checks["adjudication_duplicate_json_key_rejected"] = "duplicate JSON key" in str(exc)

    inst.require(all(neg_checks.values()), f"One or more negative checks failed: {neg_checks}")

    vectors_spent_here = int(seal["vectors_counted"])
    cumulative_fixture_vectors = PRIOR_CUMULATIVE_VECTORS + vectors_spent_here

    report = {
        "schema": "jev-l1-stage-b-resource-and-selftest-qualification-v02",
        "status": "STAGE_B_INSTRUMENT_V02_SELFTEST_PASS",
        "real_checkpoints_or_populations_accessed": False,
        "runtime_and_gpu": {
            "python": platform.python_version(),
            "torch": torch.__version__,
            "cuda_version": torch.version.cuda,
            "device_tested": device_str,
            "allow_tf32_matmul": torch.backends.cuda.matmul.allow_tf32 if device_str == "cuda" else None,
            "cudnn_benchmark": torch.backends.cudnn.benchmark if device_str == "cuda" else None,
            "gpu_telemetry": gpu_info,
            "disk_d_free_gib": disk_d_free_gib,
            "meets_10_gib_scratch_cap": disk_d_free_gib >= REQUIRED_FREE_DISK_GIB,
            "unrelated_gpu_workloads_terminated": False,
        },
        "selftest_results": {
            "synthetic_vectors_executed": vectors_spent_here,
            "elapsed_ms": elapsed_ms,
            "cross_branch_join_verified": seal["cross_branch_join_verified"],
            "join_table_sha256": seal["join_table_sha256"],
            "parity_and_midpoint": seal["parity_and_midpoint"],
            "max_cell_contrast_identity_residual": analysis["metrics"]["max_cell_contrast_identity_residual"],
            "max_history_contrast_identity_residual": analysis["metrics"]["max_history_contrast_identity_residual"],
            "independent_replay": replay,
            "negative_checks": neg_checks,
        },
        "v02_fixture_vector_ledger": {
            "prior_cumulative_vectors_spent": PRIOR_CUMULATIVE_VECTORS,
            "stage_b_v02_selftest_vectors_spent": vectors_spent_here,
            "cumulative_fixture_vectors_spent": cumulative_fixture_vectors,
            "v02_fixture_allowance_cap": V02_FIXTURE_CAP,
            "remaining_fixture_reserve": V02_FIXTURE_CAP - cumulative_fixture_vectors,
            "stage_b_development_planned_vectors": 1_310_720,
            "held_out_128_reserved_vectors": 2_621_440,
            "all_in_v02_ceiling": 3_936_256,
        },
    }

    out_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
