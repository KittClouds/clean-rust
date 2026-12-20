"""JEV-L1 Stage B Package 1: Resolve metadata-only seed roster, deterministic 64/128 split,
128 development terminal step-120 checkpoint hashes, and frozen backbone/extractor bindings.

Strictly read-only metadata/hash verification:
- Never opens or evaluates any checkpoint tensors (no torch.load).
- Never touches, lists, or emits paths/hashes for the 128 held-out histories' checkpoints.
- Never opens the 4,000-row R3 evaluation panel or R3 targets.
"""
from __future__ import annotations

import hashlib
import json
import platform
import struct
import sys
from pathlib import Path
from typing import Any

import numpy as np
import tokenizers
import torch
import transformers


ROOT = Path(__file__).resolve().parents[3]
R3_RUN = Path(r"D:\codex-runs\jev-information-density-v08q-r3-selectivity-v03")
SEED_MANIFEST = R3_RUN / "training-v01/preflight-v01/seed-manifest.json"
TRAINING_BINDING = R3_RUN / "training-v01/execution-fix-v03-account-switch-resume-v01/training-output-binding-v01.json"
TRAINING_ARTIFACTS = R3_RUN / "training-v01/account-switch-resume-v01/artifacts-v01"
TRAINING_SEAL = TRAINING_ARTIFACTS / "training-seal-v01.json"

LFM_DIR = Path(r"D:\codex-runs\jev-lfm-variable-v07\models\lfm2.5-1.2b-base")
LFM_ADAPTER = ROOT / "experiments/jev-lfm-variable-v07/extract_lfm.py"
R3_EXTRACTOR = ROOT / "experiments/jev-information-density-v08q-r3-selectivity/source/extract_r3_confirmatory_features_v01.py"
FROZEN_PROBE = ROOT / "experiments/jev-frozen-readout-v01/probe.py"
R3_PHASE_LOCK = ROOT / "experiments/jev-information-density-v08q-r3-selectivity/seals/r3-phase-packet-seal-v01.json"

EXPECTED_TRAINING_SEAL_SHA256 = "b434f5137c16e0ffeb08d874571e5ddd957ef42277e386fde624ac57f9e5d5b6"
EXPECTED_TRAINING_ENTRIES_ROOT = "8ebb5d9c0bbe2d66aaab14381be4e2a6c753d12bdab8e058f41ff7c9f6a21674"
EXPECTED_LFM_ADAPTER_SHA256 = "b8cd79a9a3265eca0fde5f509ba7c058bc2065d7747efe17ff7c7c1f6335b2d0"
EXPECTED_R3_EXTRACTOR_SHA256 = "e99a230632ce8a8c05447ec6a840bd10e84ce764a2dfefd2b301384f7fd53c04"
EXPECTED_PROBE_SHA256 = "a3049d52e1183c806c84522a617a05646eb86fbcb69af72b5bb26f4808852cb1"
EXPECTED_LFM_REVISION = "7453bca97ca1e67754c4035a4b4c584e1c9dd725"
EXPECTED_LFM_FILES = {
    "config.json": "15d6157fb6df3f8272e2fe90e18f57727ccf02a125c94469198b0f3281510185",
    "model.safetensors": "7678ab9546a0c51c1fca161876b1efc4f0906277f170b5822045f40fdaf9eeff",
    "tokenizer.json": "d7a0ab0fc22e41ec8c6d7450a9ff9ce40e196ec5e5a2fa6a2105e064e0514ed7",
    "tokenizer_config.json": "8cba5b0c7acab23a0d4cc9ac587346c9220a1b6d288fc5346fe118202fd6f43e",
    "special_tokens_map.json": "742aefe2b7dec496e8caffdba03a75d0c1a9925d53bd3f3e0d388c96b591b6f4",
}

SPLIT_PREFIX = "JEV-L1-split-v01|"
SEED_LABEL_FMT = "jev-information-density-v08q-r3-selectivity-v03/balanced-history/{index}"


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def require(cond: bool, msg: str) -> None:
    if not cond:
        raise RuntimeError(msg)


def main() -> None:
    out_path = Path(__file__).resolve().parent / "stage-b-checkpoint-and-backbone-binding-v01.json"

    # 1. Verify seed manifest against deterministic R3 contract derivation
    seed_manifest_sha = sha_file(SEED_MANIFEST)
    seed_manifest = json.loads(SEED_MANIFEST.read_text(encoding="utf-8"))
    seeds: list[int] = seed_manifest["seeds"]
    require(len(seeds) == 192, f"expected 192 balanced seeds, got {len(seeds)}")
    require(len(set(seeds)) == 192, "duplicate seed in balanced R3 roster")
    for idx, seed in enumerate(seeds):
        label = SEED_LABEL_FMT.format(index=idx).encode("utf-8")
        derived = struct.unpack("<I", hashlib.sha256(label).digest()[:4])[0]
        require(derived == seed, f"seed derivation mismatch at index {idx}: {derived} != {seed}")

    # 2. Compute normative v01 SHA-256 split: first 64 dev, remaining 128 held-out
    ranked = []
    for r3_index, seed in enumerate(seeds):
        split_digest = sha_bytes(f"{SPLIT_PREFIX}{seed}".encode("utf-8"))
        ranked.append((split_digest, seed, r3_index))
    ranked.sort(key=lambda row: (row[0], row[1]))

    dev_ranked = ranked[:64]
    held_out_ranked = ranked[64:]
    require(len(dev_ranked) == 64 and len(held_out_ranked) == 128, "split cardinality error")
    require(
        set(r[1] for r in dev_ranked).isdisjoint(set(r[1] for r in held_out_ranked)),
        "dev/held-out seed overlap",
    )

    # Record only an aggregate digest of the 128 held-out seeds (never emit held-out paths/checkpoints)
    held_out_seed_digest = sha_bytes(
        "\n".join(str(seed) for _, seed, _ in held_out_ranked).encode("utf-8")
    )

    # 3. Verify authoritative R3 training seal metadata (no checkpoint tensor loading)
    binding_sha = sha_file(TRAINING_BINDING)
    binding = json.loads(TRAINING_BINDING.read_text(encoding="utf-8"))
    require(binding["training_seal_sha256"] == EXPECTED_TRAINING_SEAL_SHA256, "training binding seal hash mismatch")
    require(binding["training_entries_root_sha256"] == EXPECTED_TRAINING_ENTRIES_ROOT, "training binding root mismatch")

    actual_seal_sha = sha_file(TRAINING_SEAL)
    require(actual_seal_sha == EXPECTED_TRAINING_SEAL_SHA256, "training-seal-v01.json SHA-256 mismatch")
    seal = json.loads(TRAINING_SEAL.read_text(encoding="utf-8"))
    require(
        seal.get("status") == "R3_V03_ALL_TRAINING_TRAJECTORIES_SEALED_PRE_EVALUATION",
        "unexpected training seal status",
    )
    entries = seal["entries"]
    entries_body = "".join(f"{e['path']}\t{e['bytes']}\t{e['sha256']}\n" for e in entries)
    require(sha_bytes(entries_body.encode("utf-8")) == EXPECTED_TRAINING_ENTRIES_ROOT, "training entries root mismatch")
    entry_map = {e["path"]: e for e in entries}

    # 4. Hash ONLY the 128 development step-120 checkpoint files on disk (64 dev histories x {ONE_X, HALF})
    dev_histories: list[dict[str, Any]] = []
    checkpoint_manifest_lines: list[str] = []
    for dev_rank, (split_digest, seed, r3_index) in enumerate(dev_ranked):
        branch_records: dict[str, dict[str, Any]] = {}
        for branch in ("ONE_X", "HALF"):
            rel = f"balanced/seed-{seed}/branches/{branch}/step-120.pt"
            require(rel in entry_map, f"missing sealed dev checkpoint entry: {rel}")
            sealed_item = entry_map[rel]
            full_path = TRAINING_ARTIFACTS / rel
            require(full_path.is_file(), f"missing dev checkpoint on disk: {full_path}")
            actual_bytes = full_path.stat().st_size
            actual_sha = sha_file(full_path)
            require(
                actual_bytes == sealed_item["bytes"] and actual_sha == sealed_item["sha256"],
                f"dev checkpoint hash/size mismatch for {rel}",
            )
            branch_records[branch] = {
                "relative_path": rel,
                "absolute_path": str(full_path),
                "bytes": actual_bytes,
                "sha256": actual_sha,
            }
            checkpoint_manifest_lines.append(f"{dev_rank:02d}\t{seed}\t{branch}\t{actual_bytes}\t{actual_sha}\n")
        dev_histories.append(
            {
                "dev_rank": dev_rank,
                "r3_balanced_index": r3_index,
                "seed": seed,
                "split_sha256": split_digest,
                "checkpoints_step120": branch_records,
            }
        )

    dev_checkpoints_root = sha_bytes("".join(checkpoint_manifest_lines).encode("utf-8"))

    # 5. Verify frozen LFM backbone, extractor, head source, and pinned runtime
    lfm_observed: dict[str, dict[str, Any]] = {}
    for fname, expected_sha in EXPECTED_LFM_FILES.items():
        fpath = LFM_DIR / fname
        require(fpath.is_file(), f"missing LFM model file: {fpath}")
        actual_sha = sha_file(fpath)
        require(actual_sha == expected_sha, f"LFM file hash mismatch: {fname}")
        lfm_observed[fname] = {
            "path": str(fpath),
            "bytes": fpath.stat().st_size,
            "sha256": actual_sha,
        }

    adapter_sha = sha_file(LFM_ADAPTER)
    extractor_sha = sha_file(R3_EXTRACTOR)
    probe_sha = sha_file(FROZEN_PROBE)
    require(adapter_sha == EXPECTED_LFM_ADAPTER_SHA256, "LFM adapter SHA-256 mismatch")
    require(extractor_sha == EXPECTED_R3_EXTRACTOR_SHA256, "R3 extractor SHA-256 mismatch")
    require(probe_sha == EXPECTED_PROBE_SHA256, "CompatibilityHead probe.py SHA-256 mismatch")

    runtime_info = {
        "python_executable": sys.executable,
        "python_version": platform.python_version(),
        "torch_version": torch.__version__,
        "transformers_version": transformers.__version__,
        "tokenizers_version": tokenizers.__version__,
        "numpy_version": np.__version__,
        "cuda_available": torch.cuda.is_available(),
        "cuda_version": torch.version.cuda,
        "gpu_name": torch.cuda.get_device_name(0) if torch.cuda.is_available() else None,
        "gpu_compute_capability": list(torch.cuda.get_device_capability(0)) if torch.cuda.is_available() else None,
        "matches_r3_pinned_runtime": (
            platform.python_version() == "3.13.15"
            and torch.__version__ == "2.11.0+cu128"
            and transformers.__version__ == "5.17.0"
            and tokenizers.__version__ == "0.23.2"
            and np.__version__ == "2.5.3"
            and torch.cuda.is_available()
            and torch.version.cuda == "12.8"
            and torch.cuda.get_device_name(0) == "NVIDIA GeForce RTX 3080"
        ),
    }

    payload = {
        "schema": "jev-l1-stage-b-checkpoint-and-backbone-binding-v01",
        "status": "PREPARED_METADATA_AND_DEV_HASHES_VERIFIED_UNEXECUTED",
        "split_rule": {
            "prefix": SPLIT_PREFIX,
            "sort_order": "SHA256(prefix + canonical_decimal_seed) ascending, tie-break by numeric seed",
            "total_balanced_r3_histories": 192,
            "development_count": 64,
            "held_out_count": 128,
            "held_out_checkpoints_opened_or_bound": False,
            "held_out_seed_list_sha256": held_out_seed_digest,
            "r3_evaluation_panel_opened": False,
        },
        "source_bindings": {
            "seed_manifest_path": str(SEED_MANIFEST),
            "seed_manifest_sha256": seed_manifest_sha,
            "training_output_binding_path": str(TRAINING_BINDING),
            "training_output_binding_sha256": binding_sha,
            "training_seal_path": str(TRAINING_SEAL),
            "training_seal_sha256": actual_seal_sha,
            "training_entries_root_sha256": EXPECTED_TRAINING_ENTRIES_ROOT,
            "r3_phase_lock_sha256": sha_file(R3_PHASE_LOCK),
        },
        "development_checkpoints": {
            "history_count": len(dev_histories),
            "checkpoint_file_count": len(dev_histories) * 2,
            "all_128_verified_on_disk_against_r3_seal": True,
            "checkpoint_tensors_loaded": False,
            "dev_checkpoints_root_sha256": dev_checkpoints_root,
            "histories": dev_histories,
        },
        "frozen_backbone_and_head": {
            "backbone_revision": EXPECTED_LFM_REVISION,
            "representation": "mean_full@16",
            "backbone_dtype": "BF16",
            "output_dtype": "FP32",
            "dimension": 2048,
            "batch_size": 1,
            "padding": False,
            "independent_repeat_max_abs_error": 1e-5,
            "model_files": lfm_observed,
            "lfm_adapter_path": str(LFM_ADAPTER),
            "lfm_adapter_sha256": adapter_sha,
            "r3_extractor_reference_path": str(R3_EXTRACTOR),
            "r3_extractor_reference_sha256": extractor_sha,
            "compatibility_head_path": str(FROZEN_PROBE),
            "compatibility_head_sha256": probe_sha,
        },
        "runtime_identity": runtime_info,
    }

    out_path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(
        json.dumps(
            {
                "output_path": str(out_path),
                "output_sha256": sha_file(out_path),
                "dev_histories": len(dev_histories),
                "dev_checkpoint_files_verified": len(dev_histories) * 2,
                "dev_checkpoints_root_sha256": dev_checkpoints_root,
                "held_out_count_excluded": len(held_out_ranked),
                "held_out_seed_list_sha256": held_out_seed_digest,
                "first_dev_seed": dev_histories[0]["seed"],
                "last_dev_seed": dev_histories[-1]["seed"],
                "matches_r3_pinned_runtime": runtime_info["matches_r3_pinned_runtime"],
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
