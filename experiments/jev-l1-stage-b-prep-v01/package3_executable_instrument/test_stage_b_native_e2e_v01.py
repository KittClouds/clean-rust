"""JEV-L1 Stage B: End-to-end synthetic verification of the closed native execution path (v02).

Strictly synthetic — ZERO real R3 checkpoints opened, ZERO LFM weights loaded, ZERO real populations.
Demonstrates all positive and negative paths required by Chief:
  - Frozen `jev-r3-head-snapshot-v01` checkpoint loader (valid + 7 malformed/tampered rejections)
  - Scoped grant & code-hash binding (invalid grant + drifted code hash rejections)
  - Feature seal, per-row feature hash, repeat <= 1e-5, and candidate-order binding (3 rejections)
  - Early target access rejection (planted target file in dev_manifest_dir + target key in predict grant)
  - Full two-phase run: `run_predict_phase` (target-free, 320 synthetic vectors) -> separate
    custody target staging -> `run_score_phase` (CPU-only, independent replay `max_abs_diff == 0.0`)
  - Altered scoring join & mismatched scoring grant rejections
  - Actual `Run-StageBNative-v01.ps1 -Phase ScoreAndReplay` invocation inside Win32 Job Object!
"""
from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

import numpy as np
import torch

import run_stage_b_native_v01 as native
import stage_b_instrument_v01 as inst


PRIOR_CUMULATIVE_VECTORS = 748  # 76 Stage A + 32 + 320 v01 + 320 v02
V02_FIXTURE_CAP = 4096
PREP_ROOT = Path(__file__).resolve().parents[1]
LAUNCHER_PS1 = Path(__file__).resolve().parent / "Run-StageBNative-v01.ps1"


def make_invented_r3_checkpoint(
    path: Path,
    seed: int,
    branch: str,
    state_dict: dict[str, torch.Tensor],
    overrides: dict[str, Any] | None = None,
    drop_keys: tuple[str, ...] = (),
) -> str:
    payload: dict[str, Any] = {
        "schema": "jev-r3-head-snapshot-v01",
        "cohort": "balanced",
        "seed": seed,
        "branch": branch,
        "global_step": 120,
        "head_state": {k: v.detach().cpu().clone() for k, v in state_dict.items()},
        "head_sha256": native.probe_state_sha(state_dict),
        "auxiliary_multiplier": 1.0 if branch == "ONE_X" else 0.5,
        "schedule_step_sha256": native.sha_bytes(f"syn-sched-{seed}-{branch}".encode()),
        "panel_opened": False,
    }
    if overrides:
        payload.update(overrides)
    for k in drop_keys:
        payload.pop(k, None)
    torch.save(payload, path)
    return native.sha_file(path)


def current_admitted_code_hashes() -> dict[str, str]:
    return {
        "run_stage_b_native_v01.py": native.sha_file(Path(__file__).resolve().parent / "run_stage_b_native_v01.py"),
        "stage_b_instrument_v01.py": native.sha_file(native.PKG3_INSTRUMENT),
        "stage_b_analyze_and_replay_v01.py": native.sha_file(native.PKG3_ANALYZER),
        "verify_adjudication_v01.py": native.sha_file(native.PKG2_ADJ_VERIFIER),
        "probe.py": native.sha_file(native.FROZEN_PROBE),
        "extract_lfm.py": native.sha_file(native.LFM_ADAPTER),
        "Run-StageBNative-v01.ps1": native.sha_file(LAUNCHER_PS1),
    }


def main() -> None:
    out_path = Path(__file__).resolve().parent / "stage-b-native-e2e-verification-v01.json"
    checks: dict[str, bool] = {}

    rng = np.random.default_rng(20261123)
    torch.manual_seed(20261123)

    with tempfile.TemporaryDirectory(prefix="jev_l1_stage_b_e2e_") as tmp:
        tmp_dir = Path(tmp)
        ckpts_dir = tmp_dir / "syn-ckpts"
        ckpts_dir.mkdir()

        # --- 1. Invented `jev-r3-head-snapshot-v01` checkpoint loader tests (0 head forwards) ---
        base_head = inst.InstrumentedCompatibilityHead()
        sd_ref = {k: v.detach().clone() for k, v in base_head.state_dict().items()}

        good_ckpt = ckpts_dir / "good-1x.pt"
        good_sha = make_invented_r3_checkpoint(good_ckpt, 12345, "ONE_X", sd_ref)
        loaded_sd = native.load_verified_r3_step120_checkpoint(good_ckpt, good_sha, 12345, "ONE_X")
        checks["ckpt_valid_frozen_schema_loads"] = (native.probe_state_sha(loaded_sd) == native.probe_state_sha(sd_ref))

        def expect_ckpt_fail(name: str, p: Path, sha: str, seed: int, branch: str) -> None:
            try:
                native.load_verified_r3_step120_checkpoint(p, sha, seed, branch)
                checks[name] = False
            except RuntimeError as exc:
                checks[name] = "CHECKPOINT_INVALID" in str(exc)

        p_legacy = ckpts_dir / "bad-legacy-key.pt"
        s_legacy = make_invented_r3_checkpoint(p_legacy, 12345, "ONE_X", sd_ref, overrides={"head_state_dict": sd_ref}, drop_keys=("head_state",))
        expect_ckpt_fail("ckpt_rejects_head_state_dict_key", p_legacy, s_legacy, 12345, "ONE_X")

        p_extra = ckpts_dir / "bad-extra-key.pt"
        s_extra = make_invented_r3_checkpoint(p_extra, 12345, "ONE_X", sd_ref, overrides={"unexpected_field": 1})
        expect_ckpt_fail("ckpt_rejects_unknown_extra_key", p_extra, s_extra, 12345, "ONE_X")

        p_seed = ckpts_dir / "bad-seed.pt"
        s_seed = make_invented_r3_checkpoint(p_seed, 99999, "ONE_X", sd_ref)
        expect_ckpt_fail("ckpt_rejects_wrong_seed", p_seed, s_seed, 12345, "ONE_X")

        p_branch = ckpts_dir / "bad-branch.pt"
        s_branch = make_invented_r3_checkpoint(p_branch, 12345, "HALF", sd_ref)
        expect_ckpt_fail("ckpt_rejects_wrong_branch", p_branch, s_branch, 12345, "ONE_X")

        p_step = ckpts_dir / "bad-step.pt"
        s_step = make_invented_r3_checkpoint(p_step, 12345, "ONE_X", sd_ref, overrides={"global_step": 100})
        expect_ckpt_fail("ckpt_rejects_non_step120", p_step, s_step, 12345, "ONE_X")

        p_opened = ckpts_dir / "bad-panel-opened.pt"
        s_opened = make_invented_r3_checkpoint(p_opened, 12345, "ONE_X", sd_ref, overrides={"panel_opened": True})
        expect_ckpt_fail("ckpt_rejects_panel_opened_true", p_opened, s_opened, 12345, "ONE_X")

        sd_tampered = {k: v.clone() for k, v in sd_ref.items()}
        sd_tampered["mlp.2.bias"] = sd_tampered["mlp.2.bias"] + 1e-4
        p_tamp = ckpts_dir / "bad-head-sha.pt"
        s_tamp = make_invented_r3_checkpoint(p_tamp, 12345, "ONE_X", sd_ref, overrides={"head_state": sd_tampered})
        expect_ckpt_fail("ckpt_rejects_tampered_head_sha256", p_tamp, s_tamp, 12345, "ONE_X")

        # --- 2. Assemble synthetic 2-history x 5-neighborhood dev workspace ---
        H, N = 2, 5
        seeds = [10001, 10002]
        hist_entries = []
        for h_idx, seed in enumerate(seeds):
            h_base = inst.InstrumentedCompatibilityHead()
            sd1 = {k: v.detach().clone() for k, v in h_base.state_dict().items()}
            sdh = {k: v.detach().clone() + 0.02 * torch.randn_like(v) for k, v in sd1.items()}
            p1 = ckpts_dir / f"seed-{seed}-ONE_X-step120.pt"
            ph = ckpts_dir / f"seed-{seed}-HALF-step120.pt"
            s1 = make_invented_r3_checkpoint(p1, seed, "ONE_X", sd1)
            sh = make_invented_r3_checkpoint(ph, seed, "HALF", sdh)
            hist_entries.append(
                {
                    "dev_rank": h_idx,
                    "seed": seed,
                    "checkpoints_step120": {
                        "ONE_X": {"absolute_path": str(p1), "sha256": s1},
                        "HALF": {"absolute_path": str(ph), "sha256": sh},
                    },
                }
            )
        syn_binding_path = tmp_dir / "syn-ckpt-binding.json"
        syn_binding_path.write_text(
            json.dumps(
                {
                    "split_rule": {"held_out_count": 128, "held_out_checkpoints_opened_or_bound": False},
                    "development_checkpoints": {"history_count": H, "histories": hist_entries},
                },
                indent=2,
            ),
            encoding="utf-8",
        )
        syn_binding_sha = native.sha_file(syn_binding_path)

        # Synthetic completed adjudication (in temp dir ONLY; repo blinded-adjudication-form stays untouched!)
        form_src = PREP_ROOT / "package2_scientific_population/blinded-adjudication-form-v01.json"
        key_src = PREP_ROOT / "package2_scientific_population/blinded-adjudication-key-v01.json"
        syn_adj = json.loads(form_src.read_text(encoding="utf-8"))
        key_data = json.loads(key_src.read_text(encoding="utf-8"))
        syn_adj["adjudicator_id"] = "synthetic-e2e-test-only"
        for row in syn_adj["items"]:
            exp = key_data["items"][row["blind_id"]]
            row["adjudicated_family"] = exp["family_slug"]
            row["adjudicated_pole"] = exp["expected_pole"]
            row["role_reverses_under_fact_flip"] = exp["expected_role_reverses"]
            row["unambiguous"] = True
        syn_adj_path = tmp_dir / "syn-completed-adjudication.json"
        syn_adj_path.write_text(json.dumps(syn_adj, indent=2), encoding="utf-8")
        syn_adj_sha = native.sha_file(syn_adj_path)

        # Target-free dev manifest dir (NO target file inside!)
        dev_dir = tmp_dir / "dev-manifest-dir"
        dev_dir.mkdir()
        state_feats = (rng.standard_normal((N, 2, 2048)) * 0.25).astype(np.float32)
        cand_feats = (rng.standard_normal((N, 4, 2048)) * 0.25).astype(np.float32)
        nids = [f"syn-dev-n{i}" for i in range(N)]
        cids = [
            ["fam::high_a", "fam::low_a", "fam::other_1", "fam::other_2"],
            ["fam::high_b", "fam::low_b", "fam::other_1", "fam::other_2"],
            ["fam::high_a", "fam::low_b", "fam::other_1", "fam::other_2"],
            ["fam::high_b", "fam::low_a", "fam::other_1", "fam::other_2"],
            ["fam::high_a", "fam::low_a", "fam::other_1", "fam::other_2"],
        ]
        old_idx = [0, 1, 0, 1, 0]
        new_idx = [1, 0, 1, 0, 1]
        fit_roles = [{"old_semantic_id": cids[i][old_idx[i]], "new_semantic_id": cids[i][new_idx[i]]} for i in range(N)]

        np.save(dev_dir / "dev-state-features-v01.npy", state_feats)
        np.save(dev_dir / "dev-candidate-features-v01.npy", cand_feats)
        inf_path = dev_dir / "dev-inference-manifest-v01.json"
        inf_path.write_text(
            json.dumps({"neighborhood_ids": nids, "candidate_semantic_ids": cids, "dev_fit_role_pairs": fit_roles}),
            encoding="utf-8",
        )
        panel_seal_path = dev_dir / "dev-panel-seal-v01.json"
        panel_seal_path.write_text(
            json.dumps({"targets_present_in_dir": False, "inference_manifest_sha256": native.sha_file(inf_path)}),
            encoding="utf-8",
        )
        panel_seal_sha = native.sha_file(panel_seal_path)

        feat_seal_path = dev_dir / "dev-feature-cache-seal-v01.json"
        feat_seal_path.write_text(
            json.dumps(
                {
                    "panel_seal_sha256": panel_seal_sha,
                    "state_features_sha256": native.sha_file(dev_dir / "dev-state-features-v01.npy"),
                    "candidate_features_sha256": native.sha_file(dev_dir / "dev-candidate-features-v01.npy"),
                    "candidate_order_per_neighborhood": cids,
                    "state_row_sha256s": [
                        [
                            native.sha_bytes(np.ascontiguousarray(state_feats[i, 0], dtype=np.float32).tobytes()),
                            native.sha_bytes(np.ascontiguousarray(state_feats[i, 1], dtype=np.float32).tobytes()),
                        ]
                        for i in range(N)
                    ],
                    "candidate_row_sha256s": [
                        [native.sha_bytes(np.ascontiguousarray(cand_feats[i, c], dtype=np.float32).tobytes()) for c in range(4)]
                        for i in range(N)
                    ],
                }
            ),
            encoding="utf-8",
        )
        feat_seal_sha = native.sha_file(feat_seal_path)

        repeat_path = dev_dir / "dev-feature-repeat-receipt-v01.json"
        repeat_path.write_text(
            json.dumps({"status": "FEATURE_REPEAT_PASS", "feature_cache_seal_sha256": feat_seal_sha, "max_abs_error": 1.2e-6}),
            encoding="utf-8",
        )
        repeat_sha = native.sha_file(repeat_path)

        code_hashes = current_admitted_code_hashes()
        predict_grant = {
            "schema": "jev-l1-stage-b-predict-grant-v01",
            "phase": "PREDICT_ONLY",
            "status": "AUTHORIZED",
            "expected_neighborhood_count": N,
            "vector_cap": 320,
            "checkpoint_binding_sha256": syn_binding_sha,
            "completed_adjudication_sha256": syn_adj_sha,
            "dev_panel_seal_sha256": panel_seal_sha,
            "feature_cache_seal_sha256": feat_seal_sha,
            "feature_repeat_receipt_sha256": repeat_sha,
            "admitted_code_sha256s": code_hashes,
        }
        predict_grant_path = tmp_dir / "predict-grant.json"
        predict_grant_path.write_text(json.dumps(predict_grant, indent=2), encoding="utf-8")

        # --- 3. Negative input/grant/early-target checks BEFORE running predict (0 head forwards!) ---
        # 3a. Unauthorized grant rejected
        bad_grant = dict(predict_grant, status="WITHHELD")
        bad_grant_p = tmp_dir / "bad-grant-status.json"
        bad_grant_p.write_text(json.dumps(bad_grant), encoding="utf-8")
        try:
            native.run_predict_phase(tmp_dir / "r-bad1", bad_grant_p, syn_adj_path, dev_dir, syn_binding_path, "cpu", True)
            checks["invalid_grant_status_rejected"] = False
        except RuntimeError as exc:
            checks["invalid_grant_status_rejected"] = "GRANT_INVALID" in str(exc)

        # 3b. Drifted code hash in grant rejected
        bad_code_grant = json.loads(json.dumps(predict_grant))
        bad_code_grant["admitted_code_sha256s"]["stage_b_instrument_v01.py"] = "0" * 64
        bad_code_p = tmp_dir / "bad-grant-code.json"
        bad_code_p.write_text(json.dumps(bad_code_grant), encoding="utf-8")
        try:
            native.run_predict_phase(tmp_dir / "r-bad2", bad_code_p, syn_adj_path, dev_dir, syn_binding_path, "cpu", True)
            checks["drifted_code_hash_rejected"] = False
        except RuntimeError as exc:
            checks["drifted_code_hash_rejected"] = "code SHA-256 drift" in str(exc)

        # 3c. Target key leaked inside predict grant rejected
        early_g = dict(predict_grant, target_join_sha256="a" * 64)
        early_g_p = tmp_dir / "bad-grant-target.json"
        early_g_p.write_text(json.dumps(early_g), encoding="utf-8")
        try:
            native.run_predict_phase(tmp_dir / "r-bad3", early_g_p, syn_adj_path, dev_dir, syn_binding_path, "cpu", True)
            checks["early_target_in_predict_grant_rejected"] = False
        except RuntimeError as exc:
            checks["early_target_in_predict_grant_rejected"] = "EARLY_TARGET_ACCESS" in str(exc)

        # 3d. Planted target file inside dev_manifest_dir rejected
        planted_tgt = dev_dir / "dev-panel-targets-v01.jsonl"
        planted_tgt.write_text("{}\n", encoding="utf-8")
        try:
            native.verify_target_free_dev_inputs(dev_dir, predict_grant, expected_neighborhood_count=N)
            checks["early_target_file_in_dev_dir_rejected"] = False
        except RuntimeError as exc:
            checks["early_target_file_in_dev_dir_rejected"] = "EARLY_TARGET_ACCESS" in str(exc)
        finally:
            planted_tgt.unlink()

        # 3e. Substituted feature tensor rejected
        orig_st_bytes = (dev_dir / "dev-state-features-v01.npy").read_bytes()
        try:
            mod_st = state_feats.copy()
            mod_st[0, 0, 0] += 0.1
            np.save(dev_dir / "dev-state-features-v01.npy", mod_st)
            native.verify_target_free_dev_inputs(dev_dir, predict_grant, expected_neighborhood_count=N)
            checks["substituted_features_rejected"] = False
        except RuntimeError as exc:
            checks["substituted_features_rejected"] = "state features SHA drift" in str(exc)
        finally:
            (dev_dir / "dev-state-features-v01.npy").write_bytes(orig_st_bytes)

        # 3f. Failed feature repeat receipt (> 1e-5) rejected
        orig_rep_bytes = repeat_path.read_bytes()
        try:
            bad_rep_obj = {"status": "FEATURE_REPEAT_PASS", "feature_cache_seal_sha256": feat_seal_sha, "max_abs_error": 5e-4}
            repeat_path.write_text(json.dumps(bad_rep_obj), encoding="utf-8")
            bad_rep_grant = dict(predict_grant, feature_repeat_receipt_sha256=native.sha_file(repeat_path))
            native.verify_target_free_dev_inputs(dev_dir, bad_rep_grant, expected_neighborhood_count=N)
            checks["failed_feature_repeat_rejected"] = False
        except RuntimeError as exc:
            checks["failed_feature_repeat_rejected"] = "feature repeat failed" in str(exc)
        finally:
            repeat_path.write_bytes(orig_rep_bytes)

        # 3g. Candidate ordering mismatch between manifest and feature cache rejected
        orig_feat_bytes = feat_seal_path.read_bytes()
        try:
            fs_obj = json.loads(orig_feat_bytes.decode("utf-8"))
            fs_obj["candidate_order_per_neighborhood"][0] = [cids[0][0], cids[0][2], cids[0][1], cids[0][3]]
            feat_seal_path.write_text(json.dumps(fs_obj), encoding="utf-8")
            bad_fs_sha = native.sha_file(feat_seal_path)
            repeat_path.write_text(
                json.dumps({"status": "FEATURE_REPEAT_PASS", "feature_cache_seal_sha256": bad_fs_sha, "max_abs_error": 1e-6}),
                encoding="utf-8",
            )
            bad_ord_grant = dict(
                predict_grant,
                feature_cache_seal_sha256=bad_fs_sha,
                feature_repeat_receipt_sha256=native.sha_file(repeat_path),
            )
            native.verify_target_free_dev_inputs(dev_dir, bad_ord_grant, expected_neighborhood_count=N)
            checks["candidate_ordering_mismatch_rejected"] = False
        except RuntimeError as exc:
            checks["candidate_ordering_mismatch_rejected"] = "candidate semantic ordering mismatch" in str(exc)
        finally:
            feat_seal_path.write_bytes(orig_feat_bytes)
            repeat_path.write_bytes(orig_rep_bytes)

        # --- 4. Positive Phase 1 (`run_predict_phase`) -> Seal -> Separate Custody Target Release -> Phase 2 (`Run-StageBNative-v01.ps1 -Phase ScoreAndReplay` inside Win32 Job Object!) ---
        predict_run_dir = tmp_dir / "phase1-predict-run"
        predict_run_dir.mkdir()
        predict_receipt = native.run_predict_phase(
            run_dir=predict_run_dir,
            grant_path=predict_grant_path,
            completed_adjudication_path=syn_adj_path,
            dev_manifest_dir=dev_dir,
            checkpoint_binding_path=syn_binding_path,
            device_override="cuda" if torch.cuda.is_available() else "cpu",
            allow_synthetic_scale=True,
        )
        checks["phase1_predict_sealed_target_free"] = (
            predict_receipt["status"] == "STAGE_B_PREDICT_PHASE_SEALED_AWAITING_CUSTODY_SCORING_GRANT"
            and predict_receipt["targets_accessed"] is False
            and predict_receipt["vectors_counted"] == 320
        )

        # Now independently stage targets under separate custody dir (ONLY AFTER prediction seal!)
        custody_dir = tmp_dir / "chief-custody-release"
        custody_dir.mkdir()
        target_join_path = custody_dir / "dev-panel-targets-v01.jsonl"
        with target_join_path.open("w", encoding="utf-8", newline="\n") as tf:
            for i in range(N):
                oi, ni = old_idx[i], new_idx[i]
                ap, fp = [0.05, 0.05, 0.05, 0.05], [0.05, 0.05, 0.05, 0.05]
                ap[oi] = 0.85
                fp[ni] = 0.85
                tf.write(
                    json.dumps(
                        {
                            "neighborhood_id": nids[i],
                            "candidate_semantic_ids": cids[i],
                            "old_semantic_id": cids[i][oi],
                            "new_semantic_id": cids[i][ni],
                            "anchor_target": ap,
                            "fact_target": fp,
                        }
                    )
                    + "\n"
                )
        target_join_sha = native.sha_file(target_join_path)

        score_grant = {
            "schema": "jev-l1-stage-b-score-grant-v01",
            "phase": "SCORE_AND_REPLAY",
            "status": "AUTHORIZED",
            "prediction_seal_root_sha256": predict_receipt["prediction_seal_root_sha256"],
            "join_table_sha256": predict_receipt["join_table_sha256"],
            "target_join_sha256": target_join_sha,
            "admitted_code_sha256s": code_hashes,
        }
        score_grant_path = custody_dir / "score-grant.json"
        score_grant_path.write_text(json.dumps(score_grant, indent=2), encoding="utf-8")

        # Execute Phase 2 via the ACTUAL PowerShell native launcher (`Run-StageBNative-v01.ps1 -Phase ScoreAndReplay`) inside Win32 Job Object!
        score_run_dir = tmp_dir / "phase2-score-run"
        ps_proc = subprocess.run(
            [
                "powershell",
                "-NoProfile",
                "-ExecutionPolicy",
                "Bypass",
                "-File",
                str(LAUNCHER_PS1),
                "-Phase",
                "ScoreAndReplay",
                "-RunDir",
                str(score_run_dir),
                "-GrantPath",
                str(score_grant_path),
                "-PredictionSealPath",
                predict_receipt["prediction_seal_path"],
                "-TargetJoinPath",
                str(target_join_path),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        native.require(ps_proc.returncode == 0, f"ScoreAndReplay launcher failed: {ps_proc.stdout}\n{ps_proc.stderr}")
        launch_rec = json.loads((score_run_dir / "logs-v01/launch-record-v02.json").read_text(encoding="utf-8"))
        score_rec = json.loads((score_run_dir / "analysis-v01/score-phase-receipt-v01.json").read_text(encoding="utf-8"))
        checks["phase2_launcher_job_object_score_and_replay_pass"] = (
            launch_rec["status"] == "STAGE_B_ScoreAndReplay_PASS"
            and launch_rec["execution"]["active_processes_at_exit"] == 0
            and score_rec["status"] == "STAGE_B_SCORE_AND_REPLAY_PASS"
            and score_rec["replay_summary"]["max_abs_diff"] == 0.0
        )

        # --- 5. Negative scoring tests: altered scoring join & mismatched scoring grant ---
        altered_tgt = custody_dir / "altered-targets.jsonl"
        lines = target_join_path.read_text(encoding="utf-8").splitlines()
        row0 = json.loads(lines[0])
        row0["candidate_semantic_ids"] = [cids[0][0], cids[0][2], cids[0][1], cids[0][3]]
        lines[0] = json.dumps(row0)
        altered_tgt.write_text("\n".join(lines) + "\n", encoding="utf-8")
        altered_grant_p = custody_dir / "altered-score-grant.json"
        altered_grant_p.write_text(json.dumps(dict(score_grant, target_join_sha256=native.sha_file(altered_tgt))), encoding="utf-8")
        try:
            native.run_score_phase(tmp_dir / "score-bad-join", altered_grant_p, Path(predict_receipt["prediction_seal_path"]), altered_tgt)
            checks["altered_scoring_join_rejected"] = False
        except RuntimeError as exc:
            checks["altered_scoring_join_rejected"] = "TARGET_JOIN_INVALID" in str(exc)

        bad_seal_grant_p = custody_dir / "bad-seal-score-grant.json"
        bad_seal_grant_p.write_text(json.dumps(dict(score_grant, prediction_seal_root_sha256="f" * 64)), encoding="utf-8")
        try:
            native.run_score_phase(tmp_dir / "score-bad-seal", bad_seal_grant_p, Path(predict_receipt["prediction_seal_path"]), target_join_path)
            checks["mismatched_scoring_grant_seal_rejected"] = False
        except RuntimeError as exc:
            checks["mismatched_scoring_grant_seal_rejected"] = "GRANT_INVALID" in str(exc)

        # --- 6. Negative launcher test: `-Phase PredictOnly` refuses `-TargetJoinPath` ---
        ps_early = subprocess.run(
            [
                "powershell",
                "-NoProfile",
                "-ExecutionPolicy",
                "Bypass",
                "-File",
                str(LAUNCHER_PS1),
                "-Phase",
                "PredictOnly",
                "-RunDir",
                str(tmp_dir / "launcher-early-target"),
                "-TargetJoinPath",
                str(target_join_path),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        checks["launcher_predict_rejects_target_arg"] = (
            ps_early.returncode != 0 and "EARLY_TARGET_ACCESS" in (ps_early.stdout + ps_early.stderr)
        )

    native.require(all(checks.values()), f"One or more E2E checks failed: {checks}")

    vectors_spent = int(predict_receipt["vectors_counted"])
    cumulative = PRIOR_CUMULATIVE_VECTORS + vectors_spent

    report = {
        "schema": "jev-l1-stage-b-native-e2e-verification-v01",
        "status": "STAGE_B_NATIVE_E2E_VERIFICATION_PASS",
        "real_checkpoints_or_populations_accessed": False,
        "checks_passed": sum(1 for v in checks.values() if v),
        "checks_total": len(checks),
        "checks": checks,
        "phase1_synthetic_summary": {
            "vectors_counted": vectors_spent,
            "prediction_seal_root_sha256": predict_receipt["prediction_seal_root_sha256"],
            "join_table_sha256": predict_receipt["join_table_sha256"],
            "targets_accessed": predict_receipt["targets_accessed"],
        },
        "phase2_launcher_summary": {
            "launcher_status": launch_rec["status"],
            "job_object_active_processes_at_exit": launch_rec["execution"]["active_processes_at_exit"],
            "replay_max_abs_diff": score_rec["replay_summary"]["max_abs_diff"],
            "resource_controls_audit": launch_rec["resource_controls_audit"],
        },
        "v02_fixture_vector_ledger": {
            "prior_cumulative_vectors_spent": PRIOR_CUMULATIVE_VECTORS,
            "native_e2e_synthetic_vectors_spent": vectors_spent,
            "cumulative_fixture_vectors_spent": cumulative,
            "v02_fixture_allowance_cap": V02_FIXTURE_CAP,
            "remaining_fixture_reserve": V02_FIXTURE_CAP - cumulative,
            "stage_b_development_planned_vectors": 1_310_720,
            "held_out_128_reserved_vectors": 2_621_440,
            "all_in_v02_ceiling": 3_936_256,
        },
    }
    out_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
