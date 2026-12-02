"""JEV-L1 Stage B Package 2: Frozen LFM feature extractor & independent repeat verifier (PREPARED ONLY).

DO NOT EXECUTE UNTIL STAGE B ADMISSION IS GRANTED AND RTX 3080 HAS >= 8,704 MiB FREE VRAM.
Uses the exact pinned R3 extraction contract:
- Frozen backbone: `D:\\codex-runs\\jev-lfm-variable-v07\\models\\lfm2.5-1.2b-base`
  (revision `7453bca97ca1e67754c4035a4b4c584e1c9dd725`, all 5 model files SHA-256 verified before & after).
- Pinned adapter: `experiments/jev-lfm-variable-v07/extract_lfm.py` (`b8cd79a9...`).
- Policy: `mean_full@16`, BF16 backbone -> FP32 2048-d output, `batch_size=1`, `padding=False`,
  exact-length single-row tokenization, original pass + 1 independent repeat pass (`max_abs_error <= 1e-5`).
- Emits `dev-state-features-v01.npy` ([640, 2, 2048] FP32), `dev-candidate-features-v01.npy` ([640, 4, 2048] FP32),
  `dev-feature-cache-seal-v01.json`, and `dev-feature-repeat-receipt-v01.json` directly into `--dev-manifest-dir`
  (verified byte-for-byte by `run_stage_b_native_v01.py`).
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import platform
import sys
import time
from pathlib import Path
from typing import Any

import numpy as np
import tokenizers
import torch
import transformers


ROOT = Path(__file__).resolve().parents[3]
MODEL_ROOT = Path(r"D:\codex-runs\jev-lfm-variable-v07\models")
MODEL_DIR = MODEL_ROOT / "lfm2.5-1.2b-base"
ADAPTER_PATH = ROOT / "experiments/jev-lfm-variable-v07/extract_lfm.py"
EXPECTED_ADAPTER_SHA256 = "b8cd79a9a3265eca0fde5f509ba7c058bc2065d7747efe17ff7c7c1f6335b2d0"
REVISION = "7453bca97ca1e67754c4035a4b4c584e1c9dd725"
FEATURE_KEY = "mean_full@16"
REPEAT_MAX_ABS_TOL = 1e-5
REQUIRED_FREE_VRAM_MIB = 8704.0

MODEL_FILES = {
    "config.json": "15d6157fb6df3f8272e2fe90e18f57727ccf02a125c94469198b0f3281510185",
    "model.safetensors": "7678ab9546a0c51c1fca161876b1efc4f0906277f170b5822045f40fdaf9eeff",
    "tokenizer.json": "d7a0ab0fc22e41ec8c6d7450a9ff9ce40e196ec5e5a2fa6a2105e064e0514ed7",
    "tokenizer_config.json": "8cba5b0c7acab23a0d4cc9ac587346c9220a1b6d288fc5346fe118202fd6f43e",
    "special_tokens_map.json": "742aefe2b7dec496e8caffdba03a75d0c1a9925d53bd3f3e0d388c96b591b6f4",
}


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def require(cond: bool, msg: str) -> None:
    if not cond:
        raise RuntimeError(msg)


def model_param_sha(model: Any) -> str:
    h = hashlib.sha256()
    for name, p in model.named_parameters():
        v = p.detach().cpu().contiguous()
        h.update(name.encode("utf-8") + b"\0" + str(v.dtype).encode("utf-8") + b"\0")
        h.update(json.dumps(list(v.shape), separators=(",", ":")).encode("utf-8") + b"\0")
        h.update(v.view(torch.uint8).numpy().tobytes(order="C"))
    return h.hexdigest()


def encode_texts(adapter: Any, model: Any, tokenizer: Any, texts: list[str]) -> np.ndarray:
    chunks: list[np.ndarray] = []
    for start in range(0, len(texts), 128):
        end = min(start + 128, len(texts))
        t = adapter.encode_lfm_texts(model, tokenizer, texts[start:end], ["mean_full"], [16], 1, "cuda", adapter.MODEL_SPEC)[FEATURE_KEY]
        require(tuple(t.shape) == (end - start, 2048) and t.dtype == torch.float32 and bool(torch.isfinite(t).all()), "invalid LFM feature chunk")
        chunks.append(t.detach().cpu().contiguous().numpy())
    return np.concatenate(chunks, axis=0)


def extract_and_seal(dev_manifest_dir: Path) -> None:
    os.environ["HF_HUB_OFFLINE"] = "1"
    os.environ["TRANSFORMERS_OFFLINE"] = "1"

    require(dev_manifest_dir.is_dir(), f"missing dev_manifest_dir: {dev_manifest_dir}")
    for p in dev_manifest_dir.rglob("*"):
        if p.is_file() and "target" in p.name.lower():
            raise RuntimeError(f"EARLY_TARGET_ACCESS: target file present in {dev_manifest_dir}: {p.name}")

    # Verify runtime & >= 8,704 MiB free VRAM
    require(
        platform.python_version() == "3.13.15"
        and torch.__version__ == "2.11.0+cu128"
        and transformers.__version__ == "5.17.0"
        and tokenizers.__version__ == "0.23.2"
        and np.__version__ == "2.5.3"
        and torch.cuda.is_available()
        and torch.version.cuda == "12.8"
        and torch.cuda.get_device_name(0) == "NVIDIA GeForce RTX 3080",
        "pinned LFM CUDA runtime mismatch",
    )
    free_b, _ = torch.cuda.mem_get_info(0)
    require(free_b / (1024.0 ** 2) >= REQUIRED_FREE_VRAM_MIB, "STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM")

    # Verify panel seal & target-free inputs
    panel_seal_path = dev_manifest_dir / "dev-panel-seal-v01.json"
    panel_seal = json.loads(panel_seal_path.read_text(encoding="utf-8"))
    panel_seal_sha = sha_file(panel_seal_path)
    require(panel_seal.get("status") == "L1_DEV_PANEL_SEALED_TARGET_FREE" and panel_seal.get("targets_present_in_dir") is False, "invalid panel seal")

    inf_path = dev_manifest_dir / "dev-inference-manifest-v01.json"
    texts_path = dev_manifest_dir / "dev-panel-texts-target-free-v01.jsonl"
    cands_path = dev_manifest_dir / "candidate-texts-v01.jsonl"
    require(sha_file(inf_path) == panel_seal["inference_manifest_sha256"], "inference manifest SHA mismatch")
    require(sha_file(texts_path) == panel_seal["texts_target_free_sha256"], "texts SHA mismatch")
    require(sha_file(cands_path) == panel_seal["candidate_texts_sha256"], "candidate texts SHA mismatch")

    manifest = json.loads(inf_path.read_text(encoding="utf-8"))
    text_rows = [json.loads(line) for line in texts_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    cand_rows = [json.loads(line) for line in cands_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    require(len(text_rows) == 1280 and len(cand_rows) == 24 and len(manifest["neighborhood_ids"]) == 640, "input cardinality mismatch")

    # Verify frozen LFM model files & adapter
    require(sha_file(ADAPTER_PATH) == EXPECTED_ADAPTER_SHA256, "extract_lfm.py SHA mismatch")
    observed_model_shas = {k: sha_file(MODEL_DIR / k) for k in MODEL_FILES}
    require(observed_model_shas == MODEL_FILES, "LFM model file hash drift")

    spec = importlib.util.spec_from_file_location("jev_l1_stage_b_lfm_adapter", ADAPTER_PATH)
    adapter = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = adapter
    spec.loader.exec_module(adapter)
    require(adapter.MODEL_SPEC["revision"] == REVISION, "LFM revision mismatch")

    state_texts = [row["text"] for row in text_rows]
    cand_texts = [row["text"] for row in cand_rows]
    cand_id_to_idx = {row["candidate_semantic_id"]: i for i, row in enumerate(cand_rows)}

    t0 = time.perf_counter()
    tokenizer, model = adapter.load_model(MODEL_ROOT, "cuda")
    require(int(model.config.hidden_size) == 2048 and int(model.config.num_hidden_layers) == 16, "LFM arch mismatch")
    require(not any(p.requires_grad for p in model.parameters()), "LFM backbone not frozen")

    param_sha_before = model_param_sha(model)
    st_pass1 = encode_texts(adapter, model, tokenizer, state_texts)
    cand_pass1 = encode_texts(adapter, model, tokenizer, cand_texts)
    # Independent repeat pass
    st_pass2 = encode_texts(adapter, model, tokenizer, state_texts)
    cand_pass2 = encode_texts(adapter, model, tokenizer, cand_texts)
    param_sha_after = model_param_sha(model)
    require(param_sha_before == param_sha_after, "LFM parameters mutated during extraction")
    require({k: sha_file(MODEL_DIR / k) for k in MODEL_FILES} == MODEL_FILES, "LFM model files changed during extraction")

    max_abs_err = float(max(np.max(np.abs(st_pass1 - st_pass2)), np.max(np.abs(cand_pass1 - cand_pass2))))
    require(max_abs_err <= REPEAT_MAX_ABS_TOL, f"FEATURE_REPEAT_FAIL: max_abs_error {max_abs_err} > {REPEAT_MAX_ABS_TOL}")

    # Reshape states -> [640, 2, 2048] and gather per-neighborhood candidates -> [640, 4, 2048]
    st_arr = st_pass1.reshape(640, 2, 2048).astype(np.float32)
    cids_per_n = manifest["candidate_semantic_ids"]
    cand_arr = np.empty((640, 4, 2048), dtype=np.float32)
    for i, cids in enumerate(cids_per_n):
        for c, cid in enumerate(cids):
            cand_arr[i, c] = cand_pass1[cand_id_to_idx[cid]]

    state_out = dev_manifest_dir / "dev-state-features-v01.npy"
    cand_out = dev_manifest_dir / "dev-candidate-features-v01.npy"
    np.save(state_out, st_arr)
    np.save(cand_out, cand_arr)

    feat_seal = {
        "schema": "jev-l1-stage-b-feature-cache-seal-v01",
        "panel_seal_sha256": panel_seal_sha,
        "backbone_revision": REVISION,
        "feature_key": FEATURE_KEY,
        "model_param_sha256_before": param_sha_before,
        "model_param_sha256_after": param_sha_after,
        "state_features_sha256": sha_file(state_out),
        "candidate_features_sha256": sha_file(cand_out),
        "candidate_order_per_neighborhood": cids_per_n,
        "state_row_sha256s": [
            [
                sha_bytes(np.ascontiguousarray(st_arr[i, 0], dtype=np.float32).tobytes()),
                sha_bytes(np.ascontiguousarray(st_arr[i, 1], dtype=np.float32).tobytes()),
            ]
            for i in range(640)
        ],
        "candidate_row_sha256s": [
            [sha_bytes(np.ascontiguousarray(cand_arr[i, c], dtype=np.float32).tobytes()) for c in range(4)]
            for i in range(640)
        ],
    }
    feat_seal_path = dev_manifest_dir / "dev-feature-cache-seal-v01.json"
    feat_seal_path.write_text(json.dumps(feat_seal, indent=2) + "\n", encoding="utf-8")
    feat_seal_sha = sha_file(feat_seal_path)

    repeat_receipt = {
        "schema": "jev-l1-stage-b-feature-repeat-receipt-v01",
        "status": "FEATURE_REPEAT_PASS",
        "feature_cache_seal_sha256": feat_seal_sha,
        "max_abs_error": max_abs_err,
        "tolerance": REPEAT_MAX_ABS_TOL,
        "elapsed_seconds": round(time.perf_counter() - t0, 2),
        "state_rows_encoded_per_pass": 1280,
        "candidate_rows_encoded_per_pass": 24,
        "passes": 2,
    }
    repeat_path = dev_manifest_dir / "dev-feature-repeat-receipt-v01.json"
    repeat_path.write_text(json.dumps(repeat_receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"feature_cache_seal_sha256": feat_seal_sha, "repeat_receipt_sha256": sha_file(repeat_path), **repeat_receipt}, indent=2))


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] != "--authorized-dev-manifest-dir":
        raise SystemExit(
            "PREPARED ONLY — requires Stage B Chief admission & >= 8,704 MiB free VRAM.\n"
            "Usage: extract_stage_b_dev_features_v01.py --authorized-dev-manifest-dir <dir>"
        )
    extract_and_seal(Path(sys.argv[2]))
