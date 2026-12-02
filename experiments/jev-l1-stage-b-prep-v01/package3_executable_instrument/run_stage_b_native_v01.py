"""JEV-L1 Stage B: Single versioned native GPU entry point (v02 — closed end-to-end execution path).

Two strictly decoupled, separately authorized phases:
  1. `--mode predict` (Target-Free Prediction Worker):
     - Accepts NO target path and NO target hash. Fails closed (`EARLY_TARGET_ACCESS`) if any
       target file or target-probability field exists anywhere inside `--dev-manifest-dir`.
     - Verifies scoped `jev-l1-stage-b-predict-grant-v01` (binding exact admitted code SHA-256s,
       Package 1 binding SHA-256, completed blinded adjudication PASS, development panel seal,
       feature cache seal, per-row feature SHA-256s, independent extraction repeat <= 1e-5,
       and exact candidate semantic ordering).
     - Loads ONLY the 128 development step-120 checkpoints using the exact frozen R3 schema
       (`jev-r3-head-snapshot-v01` with `head_state`, `cohort=="balanced"`, exact `seed`, `branch`,
       `global_step==120`, `auxiliary_multiplier`, `panel_opened is False`, `head_sha256`, exact
       590,081 parameters, and strict key-set validation — zero permissive fallback).
     - Enforces offline HF env vars, `allow_tf32_matmul = False`, `cudnn_benchmark = False`,
       8,704 MiB free VRAM admission gate (without terminating unrelated GPU workloads), and
       in-process 8 GiB PyTorch VRAM fraction cap.
     - Produces and SHA-256-seals `prediction-seal-v01.json`, `raw-logits-v01.npy`,
       `join-keys-v01.jsonl`, `dev-fit-objects-v01.json`, then STOPS.

  2. `--mode score` (Separately Authorized Post-Seal Scoring & Replay):
     - Invoked ONLY AFTER Chief verifies `prediction-seal-v01.json`, releases the separately
       custodied `dev-panel-targets-v01.jsonl`, and issues a scoped `jev-l1-stage-b-score-grant-v01`
       binding `prediction_seal_root_sha256`, `join_table_sha256`, `target_join_sha256`, and
       admitted analyzer code SHA-256.
     - Never touches checkpoints, LFM weights, or GPU.
     - Executes `stage_b_analyze_and_replay_v01.py` to produce the development analysis and
       independent replay verification (`max_diff <= 1e-7`).

  3. `--mode preflight`:
     - Verifies pinned runtime, TF32 flags, Package 1 binding, and 8,704 MiB free VRAM floor
       without touching real checkpoints or populations.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import subprocess
import sys
from pathlib import Path
from typing import Any

import numpy as np
import tokenizers
import torch
import transformers

import stage_b_analyze_and_replay_v01 as analyzer
import stage_b_instrument_v01 as inst


ROOT = Path(__file__).resolve().parents[3]
PREP_ROOT = Path(__file__).resolve().parents[1]
PKG1_BINDING = PREP_ROOT / "package1_checkpoint_identity/stage-b-checkpoint-and-backbone-binding-v01.json"
PKG2_ADJ_VERIFIER = PREP_ROOT / "package2_scientific_population/verify_adjudication_v01.py"
PKG3_INSTRUMENT = Path(__file__).resolve().parent / "stage_b_instrument_v01.py"
PKG3_ANALYZER = Path(__file__).resolve().parent / "stage_b_analyze_and_replay_v01.py"
FROZEN_PROBE = ROOT / "experiments/jev-frozen-readout-v01/probe.py"
LFM_ADAPTER = ROOT / "experiments/jev-lfm-variable-v07/extract_lfm.py"

EXPECTED_PKG1_BINDING_SHA256 = "ffde7d51610275c925e0014eeb06f4d720309683cc6360c037df2069e78e4fb4"
EXPECTED_DEV_CKPTS_ROOT = "37e435579cae1c67768c4724679aa0a846cc35b7533bbc424c93bbbd6d1e19d8"
EXPECTED_PROBE_SHA256 = "a3049d52e1183c806c84522a617a05646eb86fbcb69af72b5bb26f4808852cb1"
EXPECTED_LFM_ADAPTER_SHA256 = "b8cd79a9a3265eca0fde5f509ba7c058bc2065d7747efe17ff7c7c1f6335b2d0"

REQUIRED_FREE_VRAM_MIB = 8704.0  # Exact 8.5 GiB = 8,704 MiB
MAX_GPU_ALLOC_MIB = 8192.0       # Exact 8.0 GiB = 8,192 MiB
FEATURE_REPEAT_MAX_ABS_TOL = 1e-5
COMPAT_HEAD_PARAM_COUNT = 590_081

# Exact frozen R3 checkpoint schema keys (`run_r3_confirmatory_training_v01.py` lines 228-233)
FROZEN_CHECKPOINT_KEYS = frozenset(
    {
        "schema",
        "cohort",
        "seed",
        "branch",
        "global_step",
        "head_state",
        "head_sha256",
        "auxiliary_multiplier",
        "schedule_step_sha256",
        "panel_opened",
    }
)
FROZEN_HEAD_STATE_KEYS = frozenset(
    {
        "state_projection.weight",
        "candidate_projection.weight",
        "mlp.0.weight",
        "mlp.0.bias",
        "mlp.2.weight",
        "mlp.2.bias",
    }
)


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def tensor_sha(tensor: torch.Tensor) -> str:
    arr = tensor.detach().cpu().contiguous().numpy()
    return sha_bytes(memoryview(arr).cast("B").tobytes())


def probe_state_sha(state: dict[str, torch.Tensor]) -> str:
    """Exact state-dict hash matching `evaluate_r3_confirmatory_matrix_v01.py` lines 139-146."""
    digest = hashlib.sha256()
    for name, value in sorted(state.items()):
        t = value.detach().cpu().contiguous()
        digest.update(name.encode("utf-8") + b"\0" + str(t.dtype).encode("utf-8") + b"\0")
        digest.update(json.dumps(list(t.shape), separators=(",", ":")).encode("utf-8") + b"\0")
        digest.update(memoryview(t.numpy()).cast("B"))
    return digest.hexdigest()


def require(cond: bool, msg: str) -> None:
    if not cond:
        raise RuntimeError(msg)


def _reject_dup_json_keys(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for k, v in pairs:
        if k in out:
            raise RuntimeError(f"GRANT_OR_MANIFEST_INVALID: duplicate JSON key '{k}'")
        out[k] = v
    return out


def read_strict_json(path: Path) -> Any:
    require(path.is_file(), f"MISSING_REQUIRED_FILE: {path}")
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_reject_dup_json_keys)


def load_verified_r3_step120_checkpoint(
    path: Path,
    expected_file_sha256: str,
    expected_seed: int,
    expected_branch: str,
) -> dict[str, torch.Tensor]:
    """Load and strictly validate a frozen `jev-r3-head-snapshot-v01` step-120 checkpoint.

    No permissive fallback: rejects unknown keys, missing keys, wrong schema/cohort/seed/branch/step,
    wrong auxiliary multiplier, `panel_opened != False`, parameter count != 590,081, nonfinite weights,
    or `head_sha256` mismatch.
    """
    require(expected_branch in ("ONE_X", "HALF"), f"CHECKPOINT_INVALID: bad expected_branch {expected_branch}")
    require(path.is_file(), f"CHECKPOINT_INVALID: missing file {path}")
    actual_file_sha = sha_file(path)
    require(actual_file_sha == expected_file_sha256, f"CHECKPOINT_INVALID: file SHA-256 mismatch at {path}")

    payload = torch.load(path, map_location="cpu", weights_only=True)
    require(isinstance(payload, dict), f"CHECKPOINT_INVALID: payload is not a dict at {path}")
    actual_keys = frozenset(payload.keys())
    require(
        actual_keys == FROZEN_CHECKPOINT_KEYS,
        f"CHECKPOINT_INVALID: schema keys mismatch at {path}; missing={sorted(FROZEN_CHECKPOINT_KEYS - actual_keys)}, "
        f"unexpected={sorted(actual_keys - FROZEN_CHECKPOINT_KEYS)}",
    )

    require(payload["schema"] == "jev-r3-head-snapshot-v01", f"CHECKPOINT_INVALID: bad schema {payload['schema']}")
    require(payload["cohort"] == "balanced", f"CHECKPOINT_INVALID: bad cohort {payload['cohort']}")
    require(
        type(payload["seed"]) is int and payload["seed"] == expected_seed,
        f"CHECKPOINT_INVALID: seed mismatch {payload['seed']} != {expected_seed}",
    )
    require(
        payload["branch"] == expected_branch,
        f"CHECKPOINT_INVALID: branch mismatch {payload['branch']} != {expected_branch}",
    )
    require(
        type(payload["global_step"]) is int and payload["global_step"] == 120,
        f"CHECKPOINT_INVALID: global_step must be 120, got {payload['global_step']}",
    )
    expected_mult = 1.0 if expected_branch == "ONE_X" else 0.5
    require(
        isinstance(payload["auxiliary_multiplier"], (int, float))
        and float(payload["auxiliary_multiplier"]) == expected_mult,
        f"CHECKPOINT_INVALID: auxiliary_multiplier mismatch {payload['auxiliary_multiplier']} != {expected_mult}",
    )
    require(payload["panel_opened"] is False, "CHECKPOINT_INVALID: checkpoint has panel_opened != False")
    sched_sha = payload["schedule_step_sha256"]
    require(
        isinstance(sched_sha, str) and len(sched_sha) == 64 and all(c in "0123456789abcdef" for c in sched_sha),
        "CHECKPOINT_INVALID: malformed schedule_step_sha256",
    )

    head_state = payload["head_state"]
    require(isinstance(head_state, dict), "CHECKPOINT_INVALID: head_state must be a dict")
    require(
        frozenset(head_state.keys()) == FROZEN_HEAD_STATE_KEYS,
        f"CHECKPOINT_INVALID: head_state keys mismatch: {sorted(head_state.keys())}",
    )
    total_params = 0
    for k, v in head_state.items():
        require(isinstance(v, torch.Tensor), f"CHECKPOINT_INVALID: head_state[{k}] is not a Tensor")
        require(v.dtype == torch.float32, f"CHECKPOINT_INVALID: head_state[{k}] dtype {v.dtype} != float32")
        require(bool(torch.isfinite(v).all()), f"CHECKPOINT_INVALID: nonfinite tensor in head_state[{k}]")
        total_params += v.numel()
    require(
        total_params == COMPAT_HEAD_PARAM_COUNT,
        f"CHECKPOINT_INVALID: parameter count {total_params} != {COMPAT_HEAD_PARAM_COUNT}",
    )
    recomputed_head_sha = probe_state_sha(head_state)
    require(
        recomputed_head_sha == payload["head_sha256"],
        f"CHECKPOINT_INVALID: head_sha256 mismatch {recomputed_head_sha} != {payload['head_sha256']}",
    )
    return head_state


def verify_admitted_code_hashes(grant: dict[str, Any], required_keys: tuple[str, ...]) -> dict[str, str]:
    """Verify every admitted code artifact matches the exact SHA-256 pinned in the scoped grant."""
    code_map = {
        "run_stage_b_native_v01.py": Path(__file__).resolve(),
        "stage_b_instrument_v01.py": PKG3_INSTRUMENT.resolve(),
        "stage_b_analyze_and_replay_v01.py": PKG3_ANALYZER.resolve(),
        "verify_adjudication_v01.py": PKG2_ADJ_VERIFIER.resolve(),
        "probe.py": FROZEN_PROBE.resolve(),
        "extract_lfm.py": LFM_ADAPTER.resolve(),
    }
    admitted = grant.get("admitted_code_sha256s")
    require(isinstance(admitted, dict), "GRANT_INVALID: admitted_code_sha256s missing")
    verified: dict[str, str] = {}
    for name in required_keys:
        require(name in admitted and name in code_map, f"GRANT_INVALID: missing code binding for {name}")
        actual = sha_file(code_map[name])
        require(actual == admitted[name], f"GRANT_INVALID: code SHA-256 drift for {name}: {actual} != {admitted[name]}")
        verified[name] = actual
    if "probe.py" in verified:
        require(verified["probe.py"] == EXPECTED_PROBE_SHA256, "GRANT_INVALID: probe.py does not match frozen canon")
    if "extract_lfm.py" in verified:
        require(verified["extract_lfm.py"] == EXPECTED_LFM_ADAPTER_SHA256, "GRANT_INVALID: extract_lfm.py drift")
    return verified


def verify_pinned_runtime_and_vram(
    enforce_vram_floor: bool = True,
    apply_gpu_cap: bool = True,
    device_override: str | None = None,
) -> dict[str, Any]:
    os.environ["HF_HUB_OFFLINE"] = "1"
    os.environ["TRANSFORMERS_OFFLINE"] = "1"

    require(platform.python_version() == "3.13.15", f"Python mismatch: {platform.python_version()}")
    require(torch.__version__ == "2.11.0+cu128", f"Torch mismatch: {torch.__version__}")
    require(transformers.__version__ == "5.17.0", f"Transformers mismatch: {transformers.__version__}")
    require(tokenizers.__version__ == "0.23.2", f"Tokenizers mismatch: {tokenizers.__version__}")
    require(np.__version__ == "2.5.3", f"NumPy mismatch: {np.__version__}")

    use_cuda = (device_override != "cpu") and torch.cuda.is_available()
    if use_cuda:
        require(torch.version.cuda == "12.8", f"CUDA mismatch: {torch.version.cuda}")
        require(torch.cuda.get_device_name(0) == "NVIDIA GeForce RTX 3080", "GPU identity mismatch")
        torch.backends.cuda.matmul.allow_tf32 = False
        torch.backends.cudnn.benchmark = False
        require(torch.backends.cuda.matmul.allow_tf32 is False, "allow_tf32_matmul must be False")
        require(torch.backends.cudnn.benchmark is False, "cudnn_benchmark must be False")
        free_bytes, total_bytes = torch.cuda.mem_get_info(0)
        free_mib = free_bytes / (1024.0 ** 2)
        total_mib = total_bytes / (1024.0 ** 2)
        frac = min(1.0, MAX_GPU_ALLOC_MIB / total_mib)
        if apply_gpu_cap:
            torch.cuda.set_per_process_memory_fraction(frac, 0)
        return {
            "python": platform.python_version(),
            "torch": torch.__version__,
            "transformers": transformers.__version__,
            "tokenizers": tokenizers.__version__,
            "numpy": np.__version__,
            "device": "cuda",
            "cuda": torch.version.cuda,
            "gpu_name": torch.cuda.get_device_name(0),
            "allow_tf32_matmul": False,
            "cudnn_benchmark": False,
            "cuda_free_mib": round(free_mib, 2),
            "cuda_total_mib": round(total_mib, 2),
            "pytorch_mem_fraction_cap": round(frac, 4) if apply_gpu_cap else None,
            "meets_8704_mib_floor": free_mib >= REQUIRED_FREE_VRAM_MIB,
            "vram_floor_enforced": enforce_vram_floor,
        }
    return {
        "python": platform.python_version(),
        "torch": torch.__version__,
        "transformers": transformers.__version__,
        "tokenizers": tokenizers.__version__,
        "numpy": np.__version__,
        "device": "cpu",
        "meets_8704_mib_floor": True,
        "vram_floor_enforced": False,
    }


def verify_target_free_dev_inputs(
    dev_manifest_dir: Path,
    grant: dict[str, Any],
    expected_neighborhood_count: int = 640,
) -> tuple[tuple[str, ...], tuple[tuple[str, str, str, str], ...], list[dict[str, str]], np.ndarray, np.ndarray, dict[str, Any]]:
    """Verify dev panel seal, feature cache seal, per-row feature hashes, repeat receipt, candidate ordering,
    and absence of ANY target artifact inside `dev_manifest_dir`."""
    require(dev_manifest_dir.is_dir(), f"DEV_INPUT_INVALID: missing {dev_manifest_dir}")

    # Hard guard: NO target file may exist anywhere inside the target-free worker input directory!
    for p in dev_manifest_dir.rglob("*"):
        if p.is_file() and "target" in p.name.lower():
            raise RuntimeError(f"EARLY_TARGET_ACCESS: prohibited target file present in worker input dir: {p.name}")

    # 1. Verify panel seal, feature seal, and independent repeat receipt against scoped grant
    panel_seal_path = dev_manifest_dir / "dev-panel-seal-v01.json"
    feat_seal_path = dev_manifest_dir / "dev-feature-cache-seal-v01.json"
    repeat_path = dev_manifest_dir / "dev-feature-repeat-receipt-v01.json"

    require(sha_file(panel_seal_path) == grant["dev_panel_seal_sha256"], "DEV_INPUT_INVALID: panel seal SHA mismatch")
    require(sha_file(feat_seal_path) == grant["feature_cache_seal_sha256"], "DEV_INPUT_INVALID: feature seal SHA mismatch")
    require(sha_file(repeat_path) == grant["feature_repeat_receipt_sha256"], "DEV_INPUT_INVALID: repeat receipt SHA mismatch")

    panel_seal = read_strict_json(panel_seal_path)
    feat_seal = read_strict_json(feat_seal_path)
    repeat_rec = read_strict_json(repeat_path)

    require(panel_seal.get("targets_present_in_dir") is False, "EARLY_TARGET_ACCESS: panel seal flags targets present")
    require(feat_seal.get("panel_seal_sha256") == grant["dev_panel_seal_sha256"], "DEV_INPUT_INVALID: feature seal panel binding mismatch")
    require(
        repeat_rec.get("status") == "FEATURE_REPEAT_PASS"
        and repeat_rec.get("feature_cache_seal_sha256") == grant["feature_cache_seal_sha256"]
        and float(repeat_rec.get("max_abs_error", 1.0)) <= FEATURE_REPEAT_MAX_ABS_TOL,
        "DEV_INPUT_INVALID: independent feature repeat failed or exceeds 1e-5 tolerance",
    )

    # 2. Verify target-free inference manifest & file hashes
    manifest_path = dev_manifest_dir / "dev-inference-manifest-v01.json"
    state_path = dev_manifest_dir / "dev-state-features-v01.npy"
    cand_path = dev_manifest_dir / "dev-candidate-features-v01.npy"
    require(sha_file(manifest_path) == panel_seal["inference_manifest_sha256"], "DEV_INPUT_INVALID: inference manifest drift")
    require(sha_file(state_path) == feat_seal["state_features_sha256"], "DEV_INPUT_INVALID: state features SHA drift")
    require(sha_file(cand_path) == feat_seal["candidate_features_sha256"], "DEV_INPUT_INVALID: candidate features SHA drift")

    manifest = read_strict_json(manifest_path)
    forbidden_manifest_keys = {"targets", "anchor_targets", "fact_targets", "gold_targets", "target_join_path"}
    require(set(manifest.keys()).isdisjoint(forbidden_manifest_keys), "EARLY_TARGET_ACCESS: target key in inference manifest")

    nids = tuple(manifest["neighborhood_ids"])
    cids = tuple(tuple(row) for row in manifest["candidate_semantic_ids"])
    fit_role_pairs = manifest["dev_fit_role_pairs"]
    require(len(nids) == expected_neighborhood_count, f"DEV_INPUT_INVALID: expected {expected_neighborhood_count} neighborhoods, got {len(nids)}")
    require(len(set(nids)) == expected_neighborhood_count, "DEV_INPUT_INVALID: duplicate neighborhood_id")
    require(len(cids) == expected_neighborhood_count, "DEV_INPUT_INVALID: candidate_semantic_ids count mismatch")

    # 3. Verify feature arrays, candidate ordering, and per-row feature digests
    state_feats = np.load(state_path)
    cand_feats = np.load(cand_path)
    require(state_feats.shape == (expected_neighborhood_count, 2, 2048) and state_feats.dtype == np.float32, "DEV_INPUT_INVALID: state feature shape/dtype")
    require(cand_feats.shape == (expected_neighborhood_count, 4, 2048) and cand_feats.dtype == np.float32, "DEV_INPUT_INVALID: candidate feature shape/dtype")
    require(bool(np.isfinite(state_feats).all() and np.isfinite(cand_feats).all()), "DEV_INPUT_INVALID: nonfinite feature tensor")

    # Verify candidate semantic ordering matches the feature seal's exact per-neighborhood candidate order
    require(
        feat_seal.get("candidate_order_per_neighborhood") == [list(r) for r in cids],
        "DEV_INPUT_INVALID: candidate semantic ordering mismatch between panel manifest and feature cache",
    )
    row_state_shas = feat_seal["state_row_sha256s"]
    row_cand_shas = feat_seal["candidate_row_sha256s"]
    require(len(row_state_shas) == expected_neighborhood_count and len(row_cand_shas) == expected_neighborhood_count, "DEV_INPUT_INVALID: row sha count")
    for i in range(expected_neighborhood_count):
        a_sha = sha_bytes(np.ascontiguousarray(state_feats[i, 0], dtype=np.float32).tobytes())
        f_sha = sha_bytes(np.ascontiguousarray(state_feats[i, 1], dtype=np.float32).tobytes())
        require([a_sha, f_sha] == row_state_shas[i], f"DEV_INPUT_INVALID: state feature row hash mismatch at {i}")
        c_shas = [sha_bytes(np.ascontiguousarray(cand_feats[i, c], dtype=np.float32).tobytes()) for c in range(4)]
        require(c_shas == row_cand_shas[i], f"DEV_INPUT_INVALID: candidate feature row hash mismatch at {i}")

    summary = {
        "dev_panel_seal_sha256": grant["dev_panel_seal_sha256"],
        "feature_cache_seal_sha256": grant["feature_cache_seal_sha256"],
        "feature_repeat_receipt_sha256": grant["feature_repeat_receipt_sha256"],
        "feature_repeat_max_abs_error": float(repeat_rec["max_abs_error"]),
        "neighborhood_count": expected_neighborhood_count,
    }
    return nids, cids, fit_role_pairs, state_feats, cand_feats, summary


def run_predict_phase(
    run_dir: Path,
    grant_path: Path,
    completed_adjudication_path: Path,
    dev_manifest_dir: Path,
    checkpoint_binding_path: Path | None = None,
    device_override: str | None = None,
    allow_synthetic_scale: bool = False,
) -> dict[str, Any]:
    """Execute Phase 1 (`PREDICT_ONLY`): target-free, fails closed on any target presence."""
    grant = read_strict_json(grant_path)
    grant_sha = sha_file(grant_path)
    require(grant.get("schema") == "jev-l1-stage-b-predict-grant-v01", "GRANT_INVALID: bad predict grant schema")
    require(grant.get("phase") == "PREDICT_ONLY" and grant.get("status") == "AUTHORIZED", "GRANT_INVALID: grant not authorized for PREDICT_ONLY")
    require("target_join_path" not in grant and "target_join_sha256" not in grant, "EARLY_TARGET_ACCESS: target fields prohibited in predict grant")

    verified_code = verify_admitted_code_hashes(
        grant,
        ("run_stage_b_native_v01.py", "stage_b_instrument_v01.py", "verify_adjudication_v01.py", "probe.py", "extract_lfm.py"),
    )

    # Verify independent blinded adjudication PASS
    adj_proc = subprocess.run(
        [sys.executable, "-I", "-B", str(PKG2_ADJ_VERIFIER), "verify", str(completed_adjudication_path)],
        capture_output=True,
        text=True,
        check=False,
    )
    if adj_proc.returncode != 0:
        raise RuntimeError(f"CANDIDATE_IDENTITIES_UNAVAILABLE: {adj_proc.stdout}\n{adj_proc.stderr}")
    adj_res = json.loads(adj_proc.stdout)
    require(adj_res.get("status") == "CANDIDATE_ADJUDICATION_PASS", "CANDIDATE_IDENTITIES_UNAVAILABLE: non-PASS status")
    require(
        sha_file(completed_adjudication_path) == grant["completed_adjudication_sha256"],
        "GRANT_INVALID: completed adjudication SHA-256 does not match grant",
    )

    # Verify checkpoint binding manifest against grant
    binding_path = checkpoint_binding_path or PKG1_BINDING
    binding_sha = sha_file(binding_path)
    require(binding_sha == grant["checkpoint_binding_sha256"], "GRANT_INVALID: checkpoint binding SHA mismatch")
    binding = read_strict_json(binding_path)
    if not allow_synthetic_scale:
        require(binding_sha == EXPECTED_PKG1_BINDING_SHA256, "GRANT_INVALID: non-canonical Package 1 binding")
        require(binding["development_checkpoints"]["dev_checkpoints_root_sha256"] == EXPECTED_DEV_CKPTS_ROOT, "GRANT_INVALID: dev checkpoints root mismatch")
        require(binding["development_checkpoints"]["history_count"] == 64, "Expected 64 dev histories")
        require(binding["split_rule"]["held_out_count"] == 128 and binding["split_rule"]["held_out_checkpoints_opened_or_bound"] is False, "Held-out boundary violation")

    expected_n = int(grant.get("expected_neighborhood_count", 640))
    if not allow_synthetic_scale:
        require(expected_n == 640, "Production Stage B requires exactly 640 development neighborhoods")

    runtime = verify_pinned_runtime_and_vram(
        enforce_vram_floor=(not allow_synthetic_scale),
        apply_gpu_cap=(not allow_synthetic_scale),
        device_override=device_override,
    )
    if not allow_synthetic_scale and not runtime["meets_8704_mib_floor"]:
        raise RuntimeError(f"STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM: {runtime['cuda_free_mib']} < {REQUIRED_FREE_VRAM_MIB} MiB")

    nids, cids, fit_role_pairs, state_feats, cand_feats, input_summary = verify_target_free_dev_inputs(
        dev_manifest_dir, grant, expected_neighborhood_count=expected_n
    )

    # Load ONLY the bound development step-120 checkpoints via strict frozen schema loader
    hids: list[str] = []
    ckpts_1x: list[dict[str, torch.Tensor]] = []
    shas_1x: list[str] = []
    ckpts_half: list[dict[str, torch.Tensor]] = []
    shas_half: list[str] = []
    for hrow in binding["development_checkpoints"]["histories"]:
        seed = int(hrow["seed"])
        hids.append(f"seed-{seed}")
        for branch, out_ckpts, out_shas in (("ONE_X", ckpts_1x, shas_1x), ("HALF", ckpts_half, shas_half)):
            meta = hrow["checkpoints_step120"][branch]
            state_dict = load_verified_r3_step120_checkpoint(
                path=Path(meta["absolute_path"]),
                expected_file_sha256=meta["sha256"],
                expected_seed=seed,
                expected_branch=branch,
            )
            out_ckpts.append(state_dict)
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
        vector_cap=int(grant.get("vector_cap", inst.STAGE_B_VECTOR_CAP)),
    )

    peak_gpu_bytes = int(torch.cuda.max_memory_allocated(0)) if runtime["device"] == "cuda" else 0
    predict_receipt = {
        "schema": "jev-l1-stage-b-predict-phase-receipt-v01",
        "status": "STAGE_B_PREDICT_PHASE_SEALED_AWAITING_CUSTODY_SCORING_GRANT",
        "predict_grant_sha256": grant_sha,
        "checkpoint_binding_sha256": binding_sha,
        "completed_adjudication_sha256": grant["completed_adjudication_sha256"],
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
    receipt_path = run_dir / "predict-phase-receipt-v01.json"
    receipt_path.write_text(json.dumps(predict_receipt, indent=2) + "\n", encoding="utf-8")
    return predict_receipt


def run_score_phase(
    run_dir: Path,
    scoring_grant_path: Path,
    prediction_seal_path: Path,
    target_join_path: Path,
) -> dict[str, Any]:
    """Execute Phase 2 (`SCORE_AND_REPLAY`) under a separate post-seal scoring grant (CPU-only, no checkpoints)."""
    grant = read_strict_json(scoring_grant_path)
    grant_sha = sha_file(scoring_grant_path)
    require(grant.get("schema") == "jev-l1-stage-b-score-grant-v01", "GRANT_INVALID: bad score grant schema")
    require(grant.get("phase") == "SCORE_AND_REPLAY" and grant.get("status") == "AUTHORIZED", "GRANT_INVALID: grant not authorized for SCORE_AND_REPLAY")

    verified_code = verify_admitted_code_hashes(
        grant,
        ("run_stage_b_native_v01.py", "stage_b_analyze_and_replay_v01.py"),
    )

    seal, _, _ = analyzer.verify_prediction_seal(prediction_seal_path)
    require(
        seal["seal_root_sha256"] == grant["prediction_seal_root_sha256"],
        "GRANT_INVALID: prediction_seal_root_sha256 does not match scoring grant",
    )
    require(
        seal["join_table_sha256"] == grant["join_table_sha256"],
        "GRANT_INVALID: join_table_sha256 does not match scoring grant",
    )
    expected_target_sha = grant["target_join_sha256"]

    analysis_dir = run_dir / "analysis-v01"
    analysis_dir.mkdir(parents=True, exist_ok=False)
    analysis_out = analysis_dir / "dev-analysis-v01.json"
    replay_out = analysis_dir / "independent-replay-receipt-v01.json"

    analyzer.analyze_sealed_predictions(prediction_seal_path, target_join_path, expected_target_sha, analysis_out)
    replay = analyzer.independent_replay_verify(prediction_seal_path, target_join_path, expected_target_sha, analysis_out)
    replay_out.write_text(json.dumps(replay, indent=2) + "\n", encoding="utf-8")

    score_receipt = {
        "schema": "jev-l1-stage-b-score-phase-receipt-v01",
        "status": "STAGE_B_SCORE_AND_REPLAY_PASS",
        "scoring_grant_sha256": grant_sha,
        "verified_code_sha256s": verified_code,
        "prediction_seal_root_sha256": seal["seal_root_sha256"],
        "join_table_sha256": seal["join_table_sha256"],
        "target_join_sha256": expected_target_sha,
        "analysis_path": str(analysis_out),
        "analysis_sha256": sha_file(analysis_out),
        "replay_receipt_path": str(replay_out),
        "replay_receipt_sha256": sha_file(replay_out),
        "replay_summary": replay,
    }
    (analysis_dir / "score-phase-receipt-v01.json").write_text(json.dumps(score_receipt, indent=2) + "\n", encoding="utf-8")
    return score_receipt


def main() -> None:
    parser = argparse.ArgumentParser(description="JEV-L1 Stage B Native Entry Point v02")
    parser.add_argument("--mode", required=True, choices=("preflight", "predict", "score"))
    parser.add_argument("--run-dir", required=True, type=Path)
    parser.add_argument("--grant-path", type=Path)
    parser.add_argument("--completed-adjudication", type=Path)
    parser.add_argument("--dev-manifest-dir", type=Path)
    parser.add_argument("--prediction-seal-path", type=Path)
    parser.add_argument("--target-join-path", type=Path)
    args = parser.parse_args()

    if args.mode == "preflight":
        runtime = verify_pinned_runtime_and_vram(enforce_vram_floor=True, apply_gpu_cap=False)
        require(sha_file(PKG1_BINDING) == EXPECTED_PKG1_BINDING_SHA256, "Package 1 binding SHA drift")
        if not runtime["meets_8704_mib_floor"]:
            print(
                json.dumps(
                    {
                        "schema": "jev-l1-stage-b-native-preflight-v02",
                        "status": "STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM",
                        "required_free_vram_mib": REQUIRED_FREE_VRAM_MIB,
                        "runtime": runtime,
                        "unrelated_gpu_workloads_terminated": False,
                        "checkpoints_loaded": False,
                    },
                    indent=2,
                )
            )
            sys.exit(2)
        print(
            json.dumps(
                {
                    "schema": "jev-l1-stage-b-native-preflight-v02",
                    "status": "STAGE_B_NATIVE_PREFLIGHT_PASS",
                    "required_free_vram_mib": REQUIRED_FREE_VRAM_MIB,
                    "runtime": runtime,
                    "checkpoints_loaded": False,
                },
                indent=2,
            )
        )
        return

    if args.mode == "predict":
        require(args.grant_path is not None and args.completed_adjudication is not None and args.dev_manifest_dir is not None,
                "predict mode requires --grant-path, --completed-adjudication, and --dev-manifest-dir (NO target args permitted)")
        require(args.target_join_path is None, "EARLY_TARGET_ACCESS: --target-join-path is prohibited in predict mode")
        res = run_predict_phase(args.run_dir, args.grant_path, args.completed_adjudication, args.dev_manifest_dir)
        print(json.dumps(res, indent=2))
        return

    if args.mode == "score":
        require(args.grant_path is not None and args.prediction_seal_path is not None and args.target_join_path is not None,
                "score mode requires --grant-path, --prediction-seal-path, and --target-join-path")
        res = run_score_phase(args.run_dir, args.grant_path, args.prediction_seal_path, args.target_join_path)
        print(json.dumps(res, indent=2))
        return


if __name__ == "__main__":
    main()
