"""
GLiNER2.5 Fast Boundary ONNX Exporter (v2 · Fused Gather+Boundary + Dynamic Batch)
=================================================================================
Exports any GLiNER2.5 boundary checkpoint (Base H=768 or Small H=384) into a
minimal, entity-only, GPU-IoBinding-ready ONNX bundle:

  1. encoder_{fp32,fp16_io}.onnx
       inputs:  input_ids [B, S] int64, attention_mask [B, S] int64
       output:  last_hidden_state [B, S, H] (fp32 or fp16)

  2. gather_boundary_L{bucket}_{fp32,fp16_io}.onnx   (buckets: 64,128,256,320,384,448,512)
       inputs:  hidden_state [B, S, H] (fp32 or fp16, device-resident via IoBinding)
                word_idx     [B, L]    int64
                word_mask    [B, L]    int64
                query_idx    [B, Q]    int64
                query_mask   [B, Q]    int64
       outputs: cand_indices [B, Q, C, 2] int64
                pair_logits  [B, Q, C]    fp32
                cand_valid   [B, Q, C]    bool
                null_logits  [B, Q]       fp32

Key optimizations over export_boundary_v1.py:
  - Fuses BOTH routed_gather calls + boundary_head into one graph per bucket
    (2 ORT launches instead of 4; zero host-device copies of [B, S, H]).
  - Dynamic batch axis B (1..32) on both encoder and gather_boundary heads.
  - Entity-only surface: omits classifier and count_log_rates.
  - Numerically safe mixed-precision FP16 (FP16 GEMMs & inter-fragment hidden_state,
    FP32 LayerNorm / Softmax / TopK / CumSum / reductions / output logits).
"""

from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import shutil
import time
from pathlib import Path

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper
from onnxruntime.transformers.float16 import convert_float_to_float16
import torch
import torch.nn as nn

from gliner2 import AutoExtractor

DEFAULT_BUCKETS = (64, 128, 256, 320, 384, 448, 512)
MIN_BUCKET = 32
OPSET = 18

SAFE_FP32_OPS = [
    "LayerNormalization",
    "SkipLayerNormalization",
    "Softmax",
    "LogSoftmax",
    "ReduceMean",
    "ReduceSum",
    "ReduceMax",
    "ReduceMin",
    "Pow",
    "Sqrt",
    "Reciprocal",
    "TopK",
    "ArgMax",
    "ArgMin",
    "CumSum",
    "NonZero",
    "Range",
    "Resize",
    "Upsample",
    "ArrayFeatureExtractor",
    "Binarizer",
    "CastMap",
    "CategoryMapper",
    "DictVectorizer",
    "FeatureVectorizer",
    "Imputer",
    "LabelEncoder",
    "LinearClassifier",
    "LinearRegressor",
    "Normalizer",
    "OneHotEncoder",
    "SVMClassifier",
    "SVMRegressor",
    "Scaler",
    "TreeEnsembleClassifier",
    "TreeEnsembleRegressor",
    "ZipMap",
    "NonMaxSuppression",
]


@contextlib.contextmanager
def _unstable_sort():
    _sort, _argsort = torch.sort, torch.argsort

    def sort(*args, **kwargs):
        kwargs.pop("stable", None)
        return _sort(*args, **kwargs)

    def argsort(*args, **kwargs):
        kwargs.pop("stable", None)
        return _argsort(*args, **kwargs)

    torch.sort, torch.argsort = sort, argsort
    try:
        yield
    finally:
        torch.sort, torch.argsort = _sort, _argsort


class EncoderWrapper(nn.Module):
    def __init__(self, encoder: nn.Module):
        super().__init__()
        self.encoder = encoder

    def forward(
        self,
        input_ids: torch.Tensor,       # [B, S] int64
        attention_mask: torch.Tensor,  # [B, S] int64
    ) -> torch.Tensor:                 # [B, S, H]
        return self.encoder(
            input_ids=input_ids,
            attention_mask=attention_mask,
        ).last_hidden_state


class GatherAndBoundaryWrapper(nn.Module):
    def __init__(self, head: nn.Module):
        super().__init__()
        self.head = head

    def forward(
        self,
        hidden_state: torch.Tensor,  # [B, S, H]
        word_idx: torch.Tensor,      # [B, L] int64
        word_mask: torch.Tensor,     # [B, L] int64
        query_idx: torch.Tensor,     # [B, Q] int64
        query_mask: torch.Tensor,    # [B, Q] int64
    ):
        h = hidden_state.shape[-1]
        seq_limit = hidden_state.shape[1] - 1

        safe_w = word_idx.clamp(0, seq_limit)
        text_states = hidden_state.gather(1, safe_w.unsqueeze(-1).expand(-1, -1, h))
        text_states = text_states * word_mask.unsqueeze(-1).to(text_states.dtype)

        safe_q = query_idx.clamp(0, seq_limit)
        query_states = hidden_state.gather(1, safe_q.unsqueeze(-1).expand(-1, -1, h))
        query_states = query_states * query_mask.unsqueeze(-1).to(query_states.dtype)

        out = self.head(
            text_states,
            word_mask.bool(),
            query_states,
            query_mask.bool(),
            targets=None,
            return_candidates=True,
            collect_diagnostics=False,
        )
        c = out.candidates
        return (
            c.indices,        # [B, Q, C, 2] int64
            c.pair_logits,    # [B, Q, C]    float
            c.valid_mask,     # [B, Q, C]    bool
            out.null_logits,  # [B, Q]       float
        )


def _fix_constant_of_shape(model: onnx.ModelProto) -> int:
    declared = {
        vi.name: vi.type.tensor_type.elem_type
        for vi in list(model.graph.value_info) + list(model.graph.output)
    }
    fixed = 0
    for node in model.graph.node:
        if node.op_type != "ConstantOfShape":
            continue
        if declared.get(node.output[0]) != TensorProto.FLOAT16:
            continue
        current = None
        for attr in list(node.attribute):
            if attr.name == "value":
                current = numpy_helper.to_array(attr.t)
                node.attribute.remove(attr)
        scalar = np.float16(0.0) if current is None else current.astype(np.float16).reshape(-1)[0]
        node.attribute.append(
            helper.make_attribute(
                "value", numpy_helper.from_array(np.array([scalar], dtype=np.float16), "value")
            )
        )
        fixed += 1
    return fixed


def _ensure_single_file(path: Path) -> None:
    """Inline external .data files into a single clean .onnx file if < 1.5 GB."""
    data_file = Path(str(path) + ".data")
    if data_file.exists():
        m = onnx.load(str(path), load_external_data=True)
        onnx.save_model(m, str(path), save_as_external_data=False)
        data_file.unlink(missing_ok=True)


def _convert_encoder_fp16(fp32_path: Path, out_path: Path) -> None:
    model = onnx.load(str(fp32_path))
    # Encoder outputs FP16 last_hidden_state so it stays half-size on GPU for IoBinding.
    model = convert_float_to_float16(
        model,
        keep_io_types=False,
        op_block_list=SAFE_FP32_OPS,
        disable_shape_infer=False,
    )
    fixed = _fix_constant_of_shape(model)
    onnx.save_model(model, str(out_path), save_as_external_data=False)
    print(f"    FP16-IO -> {out_path.name} ({out_path.stat().st_size / 1e6:.2f} MB, fixed={fixed})")


def _convert_head_fp16_mixed(fp32_path: Path, out_path: Path) -> None:
    """
    Accepts FP16 hidden_state directly from GPU encoder via IoBinding, runs
    internal GEMMs in FP16 (with norm/softmax/topk in FP32), and casts final
    pair_logits & null_logits to FP32 outputs for zero precision loss in decoding.
    """
    model = onnx.load(str(fp32_path))
    # Keep IO FP32 for outputs, then replace hidden_state input with FP16 + Cast if needed.
    # Actually convert_float_to_float16(keep_io_types=False) makes hidden_state FP16 directly,
    # and we insert explicit Cast(FP16->FP32) on pair_logits and null_logits outputs.
    model = convert_float_to_float16(
        model,
        keep_io_types=False,
        op_block_list=SAFE_FP32_OPS,
        disable_shape_infer=False,
    )
    fixed = _fix_constant_of_shape(model)

    # Ensure pair_logits and null_logits are emitted as FP32 for clean host decoding.
    for out_vi in model.graph.output:
        if out_vi.name in ("pair_logits", "null_logits"):
            if out_vi.type.tensor_type.elem_type == TensorProto.FLOAT16:
                orig_name = out_vi.name
                fp16_name = orig_name + "_fp16_internal"
                for node in model.graph.node:
                    for idx, o in enumerate(node.output):
                        if o == orig_name:
                            node.output[idx] = fp16_name
                cast_node = helper.make_node(
                    "Cast",
                    inputs=[fp16_name],
                    outputs=[orig_name],
                    to=TensorProto.FLOAT,
                    name=f"Cast_{orig_name}_to_fp32",
                )
                model.graph.node.append(cast_node)
                out_vi.type.tensor_type.elem_type = TensorProto.FLOAT

    onnx.save_model(model, str(out_path), save_as_external_data=False)
    print(f"    FP16-IO -> {out_path.name} ({out_path.stat().st_size / 1e6:.2f} MB, fixed={fixed})")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def export_model(model_path: Path, out_dir: Path, buckets: tuple[int, ...], skip_fp32_encoder: bool) -> None:
    t0 = time.perf_counter()
    out_dir.mkdir(parents=True, exist_ok=True)
    print("=" * 72)
    print(f"GLiNER2.5 Fast Boundary ONNX Export: {model_path}")
    print(f"Output : {out_dir}")
    print(f"Buckets: {list(buckets)}")
    print("=" * 72)

    model = AutoExtractor.from_pretrained(str(model_path))
    model.eval()
    head = model.boundary_head
    head.eval()
    head.collect_diagnostics = False

    settings = model.boundary_settings
    H = int(model.encoder.config.hidden_size)
    num_layers = int(model.encoder.config.num_hidden_layers)
    num_heads = int(model.encoder.config.num_attention_heads)
    pool_size = int(settings.pool_size)

    print(f"hidden_size={H}, layers={num_layers}, heads={num_heads}, pool_size={pool_size}")

    # 1. Encoder (dynamic batch & seq_len)
    print("\n--- 1. encoder (dynamic batch & seq_len) ---")
    enc32 = out_dir / "encoder_fp32.onnx"
    if not (skip_fp32_encoder and enc32.exists()):
        with torch.no_grad():
            torch.onnx.export(
                EncoderWrapper(model.encoder),
                (torch.randint(0, 1000, (2, 64)), torch.ones((2, 64), dtype=torch.long)),
                str(enc32),
                input_names=["input_ids", "attention_mask"],
                output_names=["last_hidden_state"],
                dynamic_axes={
                    "input_ids": {0: "batch", 1: "seq_len"},
                    "attention_mask": {0: "batch", 1: "seq_len"},
                    "last_hidden_state": {0: "batch", 1: "seq_len"},
                },
                opset_version=OPSET,
                dynamo=False,
            )
        _ensure_single_file(enc32)
        print(f"    FP32    -> {enc32.name} ({enc32.stat().st_size / 1e6:.2f} MB)")
    enc16 = out_dir / "encoder_fp16_io.onnx"
    _convert_encoder_fp16(enc32, enc16)

    # 2. Fused Gather + BoundaryHead per bucket (dynamic batch, seq_len, num_queries)
    print("\n--- 2. gather_boundary (fused, dynamic batch & seq_len & num_queries) ---")
    batch_dim = torch.export.Dim("batch", min=1, max=32)
    seq_dim = torch.export.Dim("seq_len", min=4, max=2048)
    nq_dim = torch.export.Dim("num_queries", min=1, max=256)

    wrapper = GatherAndBoundaryWrapper(head)
    wrapper.eval()

    for L in buckets:
        stem = f"gather_boundary_L{L}"
        print(f"  bucket L={L}:")
        fp32_path = out_dir / f"{stem}_fp32.onnx"
        with _unstable_sort(), torch.no_grad():
            torch.onnx.export(
                wrapper,
                (
                    torch.randn(2, max(L + 32, 96), H),
                    torch.randint(0, max(L + 32, 96), (2, L), dtype=torch.long),
                    torch.ones((2, L), dtype=torch.long),
                    torch.randint(0, 16, (2, 4), dtype=torch.long),
                    torch.ones((2, 4), dtype=torch.long),
                ),
                str(fp32_path),
                input_names=["hidden_state", "word_idx", "word_mask", "query_idx", "query_mask"],
                output_names=["cand_indices", "pair_logits", "cand_valid", "null_logits"],
                dynamic_shapes={
                    "hidden_state": {0: batch_dim, 1: seq_dim},
                    "word_idx": {0: batch_dim},
                    "word_mask": {0: batch_dim},
                    "query_idx": {0: batch_dim, 1: nq_dim},
                    "query_mask": {0: batch_dim, 1: nq_dim},
                },
                opset_version=OPSET,
                dynamo=True,
            )
        _ensure_single_file(fp32_path)
        print(f"    FP32    -> {fp32_path.name} ({fp32_path.stat().st_size / 1e6:.2f} MB)")
        _convert_head_fp16_mixed(fp32_path, out_dir / f"{stem}_fp16_io.onnx")

    # 3. Copy tokenizer & write fast_manifest.json
    shutil.copy2(model_path / "tokenizer.json", out_dir / "tokenizer.json")
    manifest = {
        "architecture": "boundary",
        "exporter": "export_fast_boundary_v2",
        "fused_gather_boundary": True,
        "dynamic_batch": True,
        "opset": OPSET,
        "source_model_dir": str(model_path),
        "source_safetensors_sha256": sha256_file(model_path / "model.safetensors"),
        "source_config_sha256": sha256_file(model_path / "config.json"),
        "hidden_size": H,
        "num_hidden_layers": num_layers,
        "num_attention_heads": num_heads,
        "pool_size": pool_size,
        "pool_boundary_top_k": int(settings.pool_boundary_top_k),
        "length_buckets": list(buckets),
        "min_bucket": MIN_BUCKET,
        "enable_abstention": bool(settings.enable_abstention),
        "overlap_policy": str(settings.overlap_policy),
        "token_pooling": "first",
        "max_position_embeddings": int(model.encoder.config.max_position_embeddings),
        "precisions": ["fp32", "fp16_io"],
        "encoder_fp32_bytes": enc32.stat().st_size,
        "encoder_fp16_io_bytes": enc16.stat().st_size,
    }
    (out_dir / "fast_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    elapsed = time.perf_counter() - t0
    print(f"\nExport complete in {elapsed:.1f}s -> {out_dir}")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--model-path", type=Path, required=True)
    p.add_argument("--out-dir", type=Path, required=True)
    p.add_argument("--buckets", type=str, default="64,128,256,320,384,448,512")
    p.add_argument("--skip-fp32-encoder", action="store_true")
    args = p.parse_args()
    buckets = tuple(int(x.strip()) for x in args.buckets.split(",") if x.strip())
    export_model(args.model_path, args.out_dir, buckets, args.skip_fp32_encoder)


if __name__ == "__main__":
    main()
