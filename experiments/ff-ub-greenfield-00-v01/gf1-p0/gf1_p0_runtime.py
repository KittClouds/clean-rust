"""Pinned FP32 UltraBERT feature and selector runtime for GF1-P0."""
from __future__ import annotations

import importlib.util
import os
import sys
import time
from pathlib import Path
from typing import Any

os.environ["OMP_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["NUMEXPR_NUM_THREADS"] = "1"
os.environ["TOKENIZERS_PARALLELISM"] = "false"

import numpy as np

ROOT = Path(r"C:\phoenix-target-overgraph")
BASE = ROOT / "ff-ub-01-20261014-v02"
MODEL = ROOT / "ff-ub-01-20261014-v01" / "model"
UB53 = ROOT / "ff-ub-53-20261018-v02"
UB26 = ROOT / "ff-ub-26-20261016-v01"
HEAD_PATH = UB53 / "MOVING-head.pt"
SCALER_PATH = UB53 / "SELECTOR-SCALER.npz"
SEQUENCE_LIMIT = 2048
BATCH_SIZE = 4
HEAD_BLOCK = 64


def _load_module(path: Path, name: str):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError("MODULE_LOAD_FAILED:" + str(path))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _load_native_selector(torch):
    old_path = list(sys.path)
    sys.path.insert(0, str(UB26 / "source"))
    try:
        predict = _load_module(UB26 / "source" / "predict.py", "gf1_p0_native_predict")
        return predict.Selector
    finally:
        sys.path[:] = old_path


def _load_native_model_loader():
    common_name = "common"
    old_common = sys.modules.get(common_name)
    old_path = list(sys.path)
    common = _load_module(BASE / "source" / "common.py", "gf1_p0_base_common")
    sys.modules[common_name] = common
    sys.path.insert(0, str(BASE / "source"))
    try:
        extract = _load_module(BASE / "source" / "extract.py", "gf1_p0_base_extract")
        return extract.load_model
    finally:
        if old_common is None:
            sys.modules.pop(common_name, None)
        else:
            sys.modules[common_name] = old_common
        sys.path[:] = old_path


def load_frozen_runtime() -> dict[str, Any]:
    import torch

    torch.set_num_threads(1)
    torch.set_num_interop_threads(1)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_grad_enabled(False)
    torch.cuda.set_device(0)
    torch.cuda.init()
    baseline = {
        "allocated_bytes": int(torch.cuda.memory_allocated(0)),
        "reserved_bytes": int(torch.cuda.memory_reserved(0)),
    }
    if baseline != {"allocated_bytes": 0, "reserved_bytes": 0}:
        raise RuntimeError("TORCH_ALLOCATOR_NOT_CLEAN")
    torch.cuda.reset_peak_memory_stats(0)
    post_reset = {
        "allocated_bytes": int(torch.cuda.memory_allocated(0)),
        "reserved_bytes": int(torch.cuda.memory_reserved(0)),
    }
    if post_reset != {"allocated_bytes": 0, "reserved_bytes": 0}:
        raise RuntimeError("TORCH_ALLOCATOR_POST_RESET_NOT_CLEAN")
    total_bytes = int(torch.cuda.get_device_properties(0).total_memory)
    allocator_cap = 4 * 1024**3
    torch.cuda.set_per_process_memory_fraction(allocator_cap / total_bytes, device=0)

    selector_class = _load_native_selector(torch)
    load_model = _load_native_model_loader()
    started = time.perf_counter()
    tokenizer, encoder, load_info = load_model()
    encoder.eval()
    encoder.requires_grad_(False)
    if any(parameter.requires_grad for parameter in encoder.parameters()):
        raise RuntimeError("ENCODER_NOT_FROZEN")
    selector = selector_class().to("cuda:0")
    state = torch.load(HEAD_PATH, weights_only=True, map_location="cpu")["state"]
    selector.load_state_dict(state, strict=True)
    selector.eval()
    selector.requires_grad_(False)
    if any(parameter.requires_grad for parameter in selector.parameters()):
        raise RuntimeError("SELECTOR_NOT_FROZEN")
    if sum(parameter.numel() for parameter in encoder.parameters()) != 151_032_576:
        raise RuntimeError("ENCODER_PARAMETER_COUNT_MISMATCH")
    if sum(parameter.numel() for parameter in selector.parameters()) != 98_434:
        raise RuntimeError("SELECTOR_PARAMETER_COUNT_MISMATCH")
    if load_info.get("missing_keys") or load_info.get("mismatched_keys"):
        raise RuntimeError("ENCODER_STATE_LOAD_MISMATCH")
    with np.load(SCALER_PATH) as scaler_file:
        scaler = {"mean": scaler_file["mean"].copy(), "std": scaler_file["std"].copy()}
    if not np.isfinite(scaler["mean"]).all() or not np.isfinite(scaler["std"]).all():
        raise RuntimeError("SCALER_NONFINITE")
    if scaler["mean"].shape != (1536,) or scaler["std"].shape != (1536,) or np.any(scaler["std"] == 0):
        raise RuntimeError("SCALER_SHAPE_OR_SCALE_MISMATCH")
    torch.cuda.synchronize(0)
    return {
        "torch": torch,
        "tokenizer": tokenizer,
        "encoder": encoder,
        "selector": selector,
        "mean": scaler["mean"].astype(np.float32, copy=False),
        "std": scaler["std"].astype(np.float32, copy=False),
        "stop": float(np.float32(selector.stop_bias.detach().cpu())),
        "allocator_baseline": baseline,
        "allocator_post_reset": post_reset,
        "allocator_cap_bytes": allocator_cap,
        "device_total_bytes": total_bytes,
        "load_seconds": time.perf_counter() - started,
        "environment": {
            "python": sys.version.split()[0],
            "torch": torch.__version__,
            "torch_cuda": torch.version.cuda,
            "transformers": __import__("transformers").__version__,
            "numpy": np.__version__,
            "device": torch.cuda.get_device_name(0),
            "threads": torch.get_num_threads(),
            "interop_threads": torch.get_num_interop_threads(),
            "tf32_matmul": bool(torch.backends.cuda.matmul.allow_tf32),
            "tf32_cudnn": bool(torch.backends.cudnn.allow_tf32),
            "precision": "FP32",
            "batch_size": BATCH_SIZE,
            "truncation": False,
        },
    }


def tokenize_group(tokenizer, payload: list[dict[str, Any]]):
    if len(payload) != BATCH_SIZE:
        raise RuntimeError("ENCODER_BATCH_NOT_FOUR")
    return tokenizer(
        [row["text"] for row in payload], padding=True, truncation=False,
        return_offsets_mapping=True, return_special_tokens_mask=True, return_tensors="pt",
    )


def token_lengths(tokenizer, payload: list[dict[str, Any]]) -> tuple[list[int], int]:
    encoded = tokenize_group(tokenizer, payload)
    mask = encoded["attention_mask"].numpy()
    lengths = [int(value) for value in mask.sum(axis=1)]
    if any(length > SEQUENCE_LIMIT for length in lengths):
        raise RuntimeError("INPUT_EXCEEDS_FROZEN_SEQUENCE_LIMIT")
    return lengths, int(encoded["input_ids"].shape[1])


def adapter_batch(runtime: dict[str, Any], payload: list[dict[str, Any]], expected_length: int) -> np.ndarray:
    torch = runtime["torch"]
    tokenizer = runtime["tokenizer"]
    encoded = tokenize_group(tokenizer, payload)
    if int(encoded["input_ids"].shape[1]) != expected_length:
        raise RuntimeError("TOKENIZER_BATCH_LENGTH_CHANGED")
    offsets = encoded.pop("offset_mapping").numpy()
    special = encoded.pop("special_tokens_mask").numpy().astype(bool)
    valid = encoded["attention_mask"].numpy().astype(bool) & ~special
    with torch.inference_mode():
        hidden = runtime["encoder"](**{name: value.to("cuda:0") for name, value in encoded.items()}).last_hidden_state.float()
    raw = np.empty((BATCH_SIZE, 1536), dtype=np.float32)
    for index, packet in enumerate(payload):
        fact_start = len("Premise: ")
        fact_end = fact_start + len(packet["fact"])
        question_start = len("Premise: " + packet["fact"] + "\nQuestion: ")
        question_mask = (offsets[index, :, 1] > question_start) & valid[index]
        evidence_mask = ((offsets[index, :, 1] > fact_start) &
                         (offsets[index, :, 0] < fact_end) & valid[index])
        if not question_mask.any() or not evidence_mask.any() or (question_mask & evidence_mask).any():
            raise RuntimeError("FEATURE_SPAN_ABI_FAILURE")
        question_mean = hidden[index, torch.as_tensor(question_mask, device="cuda:0")].mean(0)
        fact_mean = hidden[index, torch.as_tensor(evidence_mask, device="cuda:0")].mean(0)
        raw[index] = torch.cat((question_mean, fact_mean)).cpu().numpy()
    if not np.isfinite(raw).all():
        raise RuntimeError("FEATURE_NONFINITE")
    return raw


def load_native_engine():
    old_path = list(sys.path)
    sys.path.insert(0, str(UB53 / "source"))
    try:
        return _load_module(UB53 / "source" / "engine.py", "gf1_p0_native_engine")
    finally:
        sys.path[:] = old_path


def native_batch(runtime: dict[str, Any], native_engine, payload: list[dict[str, Any]], expected_length: int) -> np.ndarray:
    engine = native_engine.Engine.__new__(native_engine.Engine)
    engine.tokenizer = runtime["tokenizer"]
    engine.encoder = runtime["encoder"]
    return engine.batch({"payload": payload, "length": expected_length})


def score_features(runtime: dict[str, Any], features: np.ndarray) -> tuple[np.ndarray, int]:
    torch = runtime["torch"]
    selector = runtime["selector"]
    mean = runtime["mean"]
    std = runtime["std"]
    if features.ndim != 2 or features.shape[1] != 1536:
        raise RuntimeError("FEATURE_CACHE_SHAPE_MISMATCH")
    scores = np.empty((features.shape[0],), dtype=np.float32)
    blocks = 0
    for begin in range(0, len(features), HEAD_BLOCK):
        end = min(begin + HEAD_BLOCK, len(features))
        scaled = (features[begin:end] - mean) / std
        block = np.zeros((HEAD_BLOCK, 1536), dtype=np.float32)
        block[: end - begin] = scaled
        with torch.inference_mode():
            values = selector(torch.as_tensor(block, device="cuda:0")).cpu().numpy()
        scores[begin:end] = values[: end - begin]
        blocks += 1
    if not np.isfinite(scores).all():
        raise RuntimeError("SELECTOR_SCORE_NONFINITE")
    return scores, blocks

