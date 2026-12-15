"""Pinned FF-UB loader, feature parity surface, selector, and bounded cache."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import sys
import time
from pathlib import Path
from typing import Any


CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
SOURCE_MAP_PATH = CAMPAIGN_DIR / "SOURCE-MAP-v01.json"
CAP_ENCODER_ROWS = 1_310_720
CAP_ENCODER_BATCHES = 327_680
CAP_HEAD_ROWS = 4_194_304
CAP_FEATURE_ROWS = CAP_ENCODER_ROWS
FEATURE_DIM = 1536
ROW_BYTES = FEATURE_DIM * 4
MAX_TOKENS = 2048
HEAD_BLOCK = 64


def _load_module(name: str, path: Path) -> Any:
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise ImportError("MODULE_SPEC_FAILURE:" + str(path))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _set_single_thread_environment() -> None:
    for name in ("OMP_NUM_THREADS", "MKL_NUM_THREADS", "OPENBLAS_NUM_THREADS", "NUMEXPR_NUM_THREADS"):
        os.environ[name] = "1"
    os.environ["TOKENIZERS_PARALLELISM"] = "false"


def native_feature_batch(engine_type: Any, engine: Any, packets: list[dict[str, str]], length: int):
    group = {"payload": packets, "length": length}
    return engine_type.batch(engine, group)


def adapter_feature_batch(tokenizer: Any, encoder: Any, packets: list[dict[str, str]], length: int):
    import numpy as np
    import torch

    texts = [packet["text"] for packet in packets]
    encoded = tokenizer(texts, padding=True, truncation=False, return_offsets_mapping=True,
                        return_special_tokens_mask=True, return_tensors="pt")
    if encoded["input_ids"].shape[1] != length or len(texts) != 4:
        raise ValueError("FEATURE_BATCH_SHAPE")
    offsets = encoded.pop("offset_mapping").numpy()
    special = encoded.pop("special_tokens_mask").numpy().astype(bool)
    valid = encoded["attention_mask"].numpy().astype(bool) & ~special
    with torch.inference_mode():
        hidden = encoder(**{name: value.to("cuda") for name, value in encoded.items()}).last_hidden_state.float()
    raw = np.empty((4, FEATURE_DIM), np.float32)
    for index, packet in enumerate(packets):
        fact_start = len("Premise: ")
        fact_end = fact_start + len(packet["fact"])
        question_start = len("Premise: " + packet["fact"] + "\nQuestion: ")
        question_mask = (offsets[index, :, 1] > question_start) & valid[index]
        evidence_mask = ((offsets[index, :, 1] > fact_start) &
                         (offsets[index, :, 0] < fact_end) & valid[index])
        if not question_mask.any() or not evidence_mask.any() or (question_mask & evidence_mask).any():
            raise ValueError("FEATURE_SPAN_ABI")
        question = hidden[index, torch.as_tensor(question_mask, device="cuda")].mean(0)
        evidence = hidden[index, torch.as_tensor(evidence_mask, device="cuda")].mean(0)
        raw[index] = torch.cat((question, evidence)).cpu().numpy()
    if not np.isfinite(raw).all():
        raise ValueError("NONFINITE_FEATURE")
    return raw


def load_frozen_runtime(source_map: dict[str, Any]):
    """Load only after caller has passed fresh admission and clean-allocator checks."""
    _set_single_thread_environment()
    import numpy as np
    import torch

    torch.set_num_threads(1)
    torch.set_num_interop_threads(1)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.backends.cuda.matmul.allow_fp16_reduced_precision_reduction = False
    if torch.cuda.is_initialized():
        raise RuntimeError("CUDA_ALREADY_INITIALIZED")
    torch.cuda.init()
    torch.cuda.synchronize()
    baseline = {"allocated_bytes": int(torch.cuda.memory_allocated(0)),
                "reserved_bytes": int(torch.cuda.memory_reserved(0))}
    if baseline["allocated_bytes"] != 0 or baseline["reserved_bytes"] != 0:
        raise RuntimeError("CUDA_ALLOCATOR_BASELINE_NOT_CLEAN:" + json.dumps(baseline))
    torch.cuda.reset_peak_memory_stats(0)
    after_reset = {"allocated_bytes": int(torch.cuda.memory_allocated(0)),
                   "reserved_bytes": int(torch.cuda.memory_reserved(0))}
    if after_reset != baseline:
        raise RuntimeError("CUDA_POST_RESET_BASELINE_CHANGED")

    paths = source_map
    native_root = Path(paths["native_release"]["path"])
    native_source = native_root / "source"
    loader_root = Path(paths["runtime_dependencies"]["ff_ub_01_v02_loader"]["path"])
    selector_root = Path(paths["runtime_dependencies"]["ff_ub_26_selector_and_language"]["path"])
    import_paths = [str(native_source), str(loader_root / "source"), str(selector_root / "source")]
    sys.path[:] = [path for path in sys.path if path not in import_paths]
    for path in reversed(import_paths):
        sys.path.insert(0, path)

    started = time.perf_counter()
    import importlib
    common = sys.modules.get("common") or importlib.import_module("common")
    if Path(common.__file__).resolve() != (native_source / "common.py").resolve():
        raise RuntimeError("NATIVE_COMMON_IMPORT_IDENTITY")
    parent_loader = common.frozen("extract", Path(paths["runtime_dependencies"]["ff_ub_01_v02_loader"]["path"]))
    tokenizer, encoder, loading_info = parent_loader.load_model()
    selector_module = common.frozen(
        "predict", Path(paths["runtime_dependencies"]["ff_ub_26_selector_and_language"]["path"]))
    head = selector_module.Selector().to("cuda")
    head_path = native_root / "MOVING-head.pt"
    head_record = torch.load(head_path, weights_only=True, map_location="cpu")
    head.load_state_dict(head_record["state"])
    head.eval()
    head.requires_grad_(False)
    if sum(parameter.numel() for parameter in encoder.parameters()) != 151_032_576:
        raise RuntimeError("ENCODER_PARAMETER_COUNT")
    if sum(parameter.numel() for parameter in head.parameters()) != 98_434:
        raise RuntimeError("SELECTOR_PARAMETER_COUNT")
    if any(parameter.requires_grad for parameter in encoder.parameters()):
        raise RuntimeError("ENCODER_NOT_FROZEN")
    if any(parameter.requires_grad for parameter in head.parameters()):
        raise RuntimeError("SELECTOR_NOT_FROZEN")
    scaler = np.load(native_root / "SELECTOR-SCALER.npz")
    mean, std = scaler["mean"], scaler["std"]
    if mean.shape != (FEATURE_DIM,) or std.shape != (FEATURE_DIM,) or not np.isfinite(mean).all() or not np.isfinite(std).all():
        raise RuntimeError("SCALER_ABI")
    if np.any(std == 0):
        raise RuntimeError("SCALER_ZERO_STD")

    native_engine_module = _load_module("greenfield_native_engine", native_source / "engine.py")
    engine = object.__new__(native_engine_module.Engine)
    engine.tokenizer, engine.encoder, engine.head = tokenizer, encoder, head
    engine.mean, engine.std = mean, std
    engine.stop = float(np.float32(head.stop_bias.detach().cpu()))
    engine.raw = None
    engine.catalog, engine.groups, engine.lookup = [], [], {}
    engine.load_seconds = time.perf_counter() - started
    return {
        "torch": torch, "numpy": np, "tokenizer": tokenizer, "encoder": encoder,
        "head": head, "mean": mean, "std": std, "stop": engine.stop,
        "engine": engine, "engine_type": native_engine_module.Engine,
        "contrast_choose": common.frozen("contrast", Path(paths["native_release"]["path"])).choose,
        "loading_info": loading_info, "allocator_baseline": baseline,
        "allocator_after_reset": after_reset, "load_seconds": engine.load_seconds,
        "torch_threads": torch.get_num_threads(), "interop_threads": torch.get_num_interop_threads(),
    }


class FeatureStore:
    """Append-only row cache backed by a bounded raw FP32 memmap on D:."""

    def __init__(self, runtime: dict[str, Any], path: Path, max_rows: int = CAP_FEATURE_ROWS):
        import numpy as np
        path.parent.mkdir(parents=True, exist_ok=True)
        if path.exists():
            raise FileExistsError("FEATURE_CACHE_EXISTS; preserve and version forward")
        self.runtime = runtime
        self.path = path
        self.max_rows = max_rows
        self.data = np.memmap(path, mode="w+", dtype=np.float32, shape=(max_rows, FEATURE_DIM))
        self.ids: dict[str, int] = {}
        self.packets: dict[str, dict[str, str]] = {}
        self.tokenizer_rows = 0
        self.encoder_rows = 0
        self.encoder_batches = 0
        self.padded_tokens = 0
        self.extract_seconds = 0.0
        self.max_sequence_length_seen = 0
        self.parity_rows = 0
        self.parity_batches = 0
        self.parity_seconds = 0.0
        self.head_calls = 0
        self.head_rows = 0
        self.head_seconds = 0.0
        self.feature_key_requests = 0
        self.feature_cache_hits = 0
        self.feature_cache_misses = 0
        self.resource_check = None

    def add_packets(self, packets: dict[str, dict[str, str]]) -> list[int]:
        self.feature_key_requests += len(packets)
        existing_count = sum(key in self.ids for key in packets)
        self.feature_cache_hits += existing_count
        self.feature_cache_misses += len(packets) - existing_count
        missing = [key for key in packets if key not in self.ids]
        if not missing:
            return [self.ids[key] for key in packets]
        if self.ids and self.runtime["torch"].cuda.is_initialized() is False:
            raise RuntimeError("CUDA_NOT_INITIALIZED")
        missing.sort()
        if self.next_id + len(missing) > self.max_rows:
            raise RuntimeError("ENCODER_ROW_CAPACITY_EXCEEDED")
        start_id = self.next_id
        assigned = {key: start_id + offset for offset, key in enumerate(missing)}
        tokenizer = self.runtime["tokenizer"]
        token_lengths: dict[str, int] = {}
        for key in missing:
            ids = tokenizer(packets[key]["text"], add_special_tokens=True, truncation=False)["input_ids"]
            token_lengths[key] = len(ids)
            self.tokenizer_rows += 1
            if len(ids) > MAX_TOKENS:
                raise RuntimeError("EXPLICIT_OVERLENGTH_NO_TRUNCATION:" + str(len(ids)))
            self.max_sequence_length_seen = max(self.max_sequence_length_seen, len(ids))
        ordered = sorted(missing, key=lambda key: (token_lengths[key], key))
        started = time.perf_counter()
        for begin in range(0, len(ordered), 4):
            if self.resource_check is not None:
                self.resource_check()
            keys = ordered[begin:begin + 4]
            group_keys = list(keys)
            while len(group_keys) < 4:
                group_keys.append(keys[-1])
            group_packets = [packets[key] for key in group_keys]
            length = max(token_lengths[key] for key in group_keys)
            values = adapter_feature_batch(tokenizer, self.runtime["encoder"], group_packets, length)
            for index, key in enumerate(keys):
                self.data[assigned[key]] = values[index]
            self.encoder_rows += 4
            self.encoder_batches += 1
            self.padded_tokens += 4 * length
            if self.encoder_rows > CAP_ENCODER_ROWS or self.encoder_batches > CAP_ENCODER_BATCHES:
                raise RuntimeError("ENCODER_RESOURCE_CAP_EXCEEDED")
        self.runtime["torch"].cuda.synchronize()
        self.extract_seconds += time.perf_counter() - started
        # Publish IDs only after every feature row has been materialized.
        # `next_id` is derived from `len(ids)` and intentionally read-only.
        self.ids.update(assigned)
        self.packets.update({key: packets[key] for key in missing})
        return [self.ids[key] for key in packets]

    @property
    def next_id(self) -> int:
        return len(self.ids)

    def ensure_menu(self, menu: dict[str, Any], packets: dict[str, dict[str, str]]) -> None:
        keys = {key for candidate in menu["candidates"] for key in candidate["feature_keys"].values() if key is not None}
        self.add_packets({key: packets[key] for key in keys})

    def feature_id(self, key: str | None) -> int | None:
        return None if key is None else self.ids[key]

    def parity_check(self, keys: list[str], packets: dict[str, dict[str, str]], repeat: bool = True) -> dict[str, Any]:
        if len(keys) % 4:
            raise ValueError("PARITY_PANEL_ROWS_MUST_BE_MULTIPLE_OF_FOUR")
        native = self.runtime
        deltas: list[float] = []
        compared = 0
        started = time.perf_counter()
        for begin in range(0, len(keys), 4):
            if self.resource_check is not None:
                self.resource_check()
            group = keys[begin:begin + 4]
            group_packets = [packets[key] for key in group]
            lengths = [len(native["tokenizer"](packet["text"], add_special_tokens=True,
                                               truncation=False)["input_ids"]) for packet in group_packets]
            self.tokenizer_rows += 4
            if max(lengths) > MAX_TOKENS:
                raise RuntimeError("PARITY_PANEL_OVERLENGTH")
            length = max(lengths)
            n = native_feature_batch(native["engine_type"], native["engine"], group_packets, length)
            a = adapter_feature_batch(native["tokenizer"], native["encoder"], group_packets, length)
            self.encoder_rows += 8
            self.encoder_batches += 2
            self.padded_tokens += 8 * length
            if repeat:
                again = adapter_feature_batch(native["tokenizer"], native["encoder"], group_packets, length)
                self.encoder_rows += 4
                self.encoder_batches += 1
                self.padded_tokens += 4 * length
                if not (a.view("uint32") == again.view("uint32")).all():
                    raise RuntimeError("DETERMINISTIC_REPEAT_MISMATCH")
            if not (n.view("uint32") == a.view("uint32")).all():
                raise RuntimeError("NATIVE_FEATURE_BYTE_MISMATCH")
            deltas.extend(float(abs(float(left) - float(right)))
                          for left, right in zip(n.reshape(-1), a.reshape(-1)))
            compared += 4
        if self.encoder_rows > CAP_ENCODER_ROWS or self.encoder_batches > CAP_ENCODER_BATCHES:
            raise RuntimeError("ENCODER_RESOURCE_CAP_EXCEEDED")
        self.runtime["torch"].cuda.synchronize()
        self.parity_seconds += time.perf_counter() - started
        self.parity_rows += compared
        self.parity_batches += len(keys) // 4
        return {"status": "PASS_BYTE_IDENTICAL", "rows_compared": compared,
                "encoder_rows_including_repeat": 3 * compared if repeat else 2 * compared,
                "max_abs_deviation": max(deltas, default=0.0), "exact_bytes": True}

    def finalize(self) -> dict[str, Any]:
        import os
        self.data.flush()
        self.data._mmap.close()
        byte_length = self.next_id * ROW_BYTES
        with self.path.open("r+b") as stream:
            stream.truncate(byte_length)
            stream.flush()
            os.fsync(stream.fileno())
        return {"rows": self.next_id, "dimensions": FEATURE_DIM, "dtype": "<f4",
                "bytes": byte_length, "sha256": _sha_file(self.path)}


def _sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()
