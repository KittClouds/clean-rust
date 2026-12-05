"""Frozen LiquidAI/LFM3-1.7B-Base inspection and zero-padding exact-length extractor."""
import time
from collections import defaultdict

import numpy as np
import torch

from common import (
    ARTIFACTS_DIR,
    MODEL_DIR,
    ensure_dirs,
    read_json,
    sha256_file,
    write_json,
)
from transformers import AutoModelForCausalLM, AutoTokenizer
from transformers.dynamic_module_utils import get_class_from_dynamic_module

# 0-based decoder layer indices for strategic local (conv) vs global (full_attention) probes,
# plus the final RMSNorm after layer 23 (1-based Layer 24).
CHECKPOINT_SPECS = [
    ("L06_conv", 5),
    ("L07_global", 6),
    ("L14_conv", 13),
    ("L15_global", 14),
    ("L22_conv", 21),
    ("L23_global", 22),
    ("final_norm", None),
]
CHECKPOINT_NAMES = [name for name, _ in CHECKPOINT_SPECS]


def load_lfm3_config():
    """Load Lfm3Config with a non-invasive transformers 5.17 RoPE standardization shim."""
    cfg_cls = get_class_from_dynamic_module(
        "configuration_lfm3.Lfm3Config",
        str(MODEL_DIR),
        local_files_only=True,
    )
    cfg_cls._rope_type_labels = cfg_cls._attention_layer_types
    cfg_cls.ignore_keys_at_rope_validation = {"partial_rotary_factor"}
    orig_convert = cfg_cls.convert_rope_params_to_dict

    def _patched_convert(self, **kwargs):
        res = orig_convert(self, **kwargs)
        if isinstance(self.rope_parameters, dict) and "full_attention" in self.rope_parameters:
            self.rope_parameters.pop("rope_theta", None)
            self.rope_parameters.pop("partial_rotary_factor", None)
        return res

    cfg_cls.convert_rope_params_to_dict = _patched_convert
    cfg = cfg_cls.from_pretrained(str(MODEL_DIR), local_files_only=True)
    # Restore "conv" layer_types (transformers 5.17 validate_layer_type remaps "conv" -> "linear_attention",
    # whereas modeling_lfm3.py keys masks and layer dispatch on "conv").
    raw_cfg = read_json(MODEL_DIR / "config.json")
    cfg.layer_types = list(raw_cfg["layer_types"])
    return cfg


class LFM3Extractor:
    def __init__(self, device: str = "cuda"):
        ensure_dirs()
        self.device = device
        self.config = read_json(MODEL_DIR / "config.json")
        self.lfm3_config = load_lfm3_config()
        self.tokenizer = AutoTokenizer.from_pretrained(
            str(MODEL_DIR),
            config=self.lfm3_config,
            local_files_only=True,
        )
        wrapper, loading_info = AutoModelForCausalLM.from_pretrained(
            str(MODEL_DIR),
            config=self.lfm3_config,
            local_files_only=True,
            trust_remote_code=True,
            dtype=torch.bfloat16,
            output_loading_info=True,
        )
        assert not loading_info.get("missing_keys"), f"Missing keys: {loading_info['missing_keys']}"
        assert not loading_info.get("mismatched_keys"), f"Mismatched keys: {loading_info['mismatched_keys']}"
        unexpected = loading_info.get("unexpected_keys", [])
        assert not unexpected, f"Unexpected keys: {unexpected}"

        self.loading_info = {
            k: sorted(v) if isinstance(v, set) else v for k, v in loading_info.items()
        }
        self.total_params = sum(p.numel() for p in wrapper.parameters())
        self.model = wrapper.model
        self.backbone_params = sum(p.numel() for p in self.model.parameters())
        for p in self.model.parameters():
            p.requires_grad_(False)
        self.model.eval().to(self.device)
        # Drop causal LM wrapper reference (lm_head shares tied weight with embed_tokens).
        del wrapper

    def tokenize_with_offsets(self, text: str):
        enc = self.tokenizer(
            text,
            add_special_tokens=True,
            truncation=False,
            return_offsets_mapping=True,
            return_special_tokens_mask=True,
        )
        return enc["input_ids"], enc["offset_mapping"], enc["special_tokens_mask"]

    @staticmethod
    def span_token_mask(offsets, special_mask, char_start: int, char_end: int) -> np.ndarray:
        off = np.asarray(offsets, dtype=np.int64)
        spec = np.asarray(special_mask, dtype=bool)
        # Special tokens have (0, 0) or special_mask=True; exclude them strictly.
        mask = (off[:, 1] > char_start) & (off[:, 0] < char_end) & (~spec) & (off[:, 1] > off[:, 0])
        assert mask.any(), f"Empty token mask for span ({char_start}, {char_end}) in len={len(off)}"
        return mask

    def _run_batch(self, batch_input_ids: list[list[int]]) -> dict[str, torch.Tensor]:
        ids_tensor = torch.tensor(batch_input_ids, dtype=torch.long, device=self.device)
        captured = {}
        handles = []

        for name, layer_idx in CHECKPOINT_SPECS:
            if layer_idx is not None:
                def _make_hook(key):
                    def _hook(_module, _args, output):
                        captured[key] = output.detach()
                    return _hook
                handles.append(self.model.layers[layer_idx].register_forward_hook(_make_hook(name)))
            else:
                def _norm_hook(_module, _args, output):
                    captured[name] = output.detach()
                handles.append(self.model.embedding_norm.register_forward_hook(_norm_hook))

        try:
            with torch.inference_mode():
                _ = self.model(input_ids=ids_tensor, attention_mask=None, use_cache=False)
        finally:
            for h in handles:
                h.remove()

        return captured

    def extract_unique(
        self,
        texts: list[str],
        span_dicts: list[dict[str, tuple[int, int]]] | None = None,
        batch_size: int = 8,
        max_tokens: int = 2048,
    ):
        """
        Extract final-token features and optional character-span mean features across all
        7 strategic checkpoints, grouping by exact token length so zero padding is used.
        """
        n = len(texts)
        n_ckpts = len(CHECKPOINT_NAMES)
        hidden_size = int(self.config["hidden_size"])
        span_dicts = span_dicts if span_dicts is not None else [{} for _ in range(n)]
        assert len(span_dicts) == n

        tokenized = [self.tokenize_with_offsets(t) for t in texts]
        lengths = [len(ids) for ids, _, _ in tokenized]
        assert max(lengths) <= max_tokens, f"Sequence length {max(lengths)} exceeds max_tokens={max_tokens}"

        # Precompute token masks for every requested span key.
        all_span_keys = sorted({k for d in span_dicts for k in d})
        masks_by_idx = []
        for i, (_, offsets, special) in enumerate(tokenized):
            m = {}
            for k, (cs, ce) in span_dicts[i].items():
                m[k] = self.span_token_mask(offsets, special, cs, ce)
            masks_by_idx.append(m)

        final_tok_feats = np.empty((n, n_ckpts, hidden_size), dtype=np.float32)
        span_feats = {
            k: np.full((n, n_ckpts, hidden_size), np.nan, dtype=np.float32)
            for k in all_span_keys
        }

        # Group by exact token length to eliminate padding completely.
        by_len = defaultdict(list)
        for i, L in enumerate(lengths):
            by_len[L].append(i)

        if self.device == "cuda":
            torch.cuda.reset_peak_memory_stats()
            torch.cuda.synchronize()
        started = time.perf_counter()

        for L in sorted(by_len):
            idxs = by_len[L]
            for pos in range(0, len(idxs), batch_size):
                chunk = idxs[pos : pos + batch_size]
                batch_ids = [tokenized[i][0] for i in chunk]
                captured = self._run_batch(batch_ids)
                for c_idx, name in enumerate(CHECKPOINT_NAMES):
                    h = captured[name].float()  # (B, L, D)
                    assert torch.isfinite(h).all(), f"Non-finite hidden states at {name}"
                    final_tok_feats[chunk, c_idx, :] = h[:, -1, :].cpu().numpy()
                    for b_i, row_i in enumerate(chunk):
                        for k, mask_np in masks_by_idx[row_i].items():
                            mask_t = torch.as_tensor(mask_np, dtype=torch.bool, device=self.device)
                            span_feats[k][row_i, c_idx, :] = h[b_i, mask_t, :].mean(dim=0).cpu().numpy()

        if self.device == "cuda":
            torch.cuda.synchronize()
        elapsed = time.perf_counter() - started
        peak_vram = int(torch.cuda.max_memory_allocated()) if self.device == "cuda" else 0

        return {
            "final_token": final_tok_feats,
            "spans": span_feats,
            "lengths": lengths,
            "checkpoint_names": CHECKPOINT_NAMES,
            "extract_seconds": elapsed,
            "peak_cuda_bytes": peak_vram,
        }


def inspect_and_verify():
    ensure_dirs()
    t0 = time.perf_counter()
    ext = LFM3Extractor(device="cuda" if torch.cuda.is_available() else "cpu")
    load_seconds = time.perf_counter() - t0

    # Verify hook outputs match output_hidden_states=True and check batch=1 vs exact-length batching.
    samples = [
        "Observation: Alice holds Key. Location records are complete for: Key.\nQuestion: Does Alice hold Key?",
        "Observation: Key holds Alice. Location records are complete for: Alice.\nQuestion: Does Key hold Alice?",
        "Observation: Bob holds Lamp. Location records are complete for: Lamp.\nQuestion: Does Bob hold Lamp?",
        "Observation: Lamp holds Bob. Location records are complete for: Bob.\nQuestion: Does Lamp hold Bob?",
        "Question: Does Alice hold Key?\nObservation: Alice holds Key. Location records are complete for: Key.",
        "Question: Does Key hold Alice?\nObservation: Key holds Alice. Location records are complete for: Alice.",
    ]
    tok_samples = [ext.tokenize_with_offsets(s) for s in samples]
    lengths = [len(x[0]) for x in tok_samples]
    assert len(set(lengths)) < len(lengths), f"Expected at least one matched-length pair, got {lengths}"

    # Single-item vs grouped exact-length batch parity check on same-length pairs.
    single_res = ext.extract_unique(samples, batch_size=1)
    grouped_res = ext.extract_unique(samples, batch_size=8)
    max_batch_diff = float(np.max(np.abs(single_res["final_token"] - grouped_res["final_token"])))

    # Hook vs output_hidden_states parity check on samples[0].
    ids0 = torch.tensor([tok_samples[0][0]], dtype=torch.long, device=ext.device)
    with torch.inference_mode():
        out = ext.model(input_ids=ids0, attention_mask=None, use_cache=False, output_hidden_states=True)
    hook_vs_hs = {}
    for c_idx, (name, layer_idx) in enumerate(CHECKPOINT_SPECS):
        if layer_idx is not None:
            hs_vec = out.hidden_states[layer_idx + 1][0, -1, :].float().cpu().numpy()
        else:
            hs_vec = out.last_hidden_state[0, -1, :].float().cpu().numpy()
        diff = float(np.max(np.abs(single_res["final_token"][0, c_idx] - hs_vec)))
        hook_vs_hs[name] = diff

    from transformers.utils import is_triton_available
    triton_ok = bool(is_triton_available())

    report = {
        "model_dir": str(MODEL_DIR),
        "architectures": ext.config["architectures"],
        "dtype": ext.config["dtype"],
        "hidden_size": ext.config["hidden_size"],
        "num_hidden_layers": ext.config["num_hidden_layers"],
        "intermediate_size": ext.config["intermediate_size"],
        "num_attention_heads": ext.config["num_attention_heads"],
        "num_key_value_heads": ext.config["num_key_value_heads"],
        "head_dim": ext.config["head_dim"],
        "sliding_window": ext.config["sliding_window"],
        "conv_L_cache": ext.config["conv_L_cache"],
        "use_sandwich_norm": ext.config["use_sandwich_norm"],
        "layer_types": ext.config["layer_types"],
        "layer_type_counts": {
            t: ext.config["layer_types"].count(t) for t in sorted(set(ext.config["layer_types"]))
        },
        "global_attention_1based_layers": [
            i + 1 for i, t in enumerate(ext.config["layer_types"]) if t == "full_attention"
        ],
        "sliding_attention_1based_layers": [
            i + 1 for i, t in enumerate(ext.config["layer_types"]) if t == "sliding_attention"
        ],
        "conv_1based_layers": [
            i + 1 for i, t in enumerate(ext.config["layer_types"]) if t == "conv"
        ],
        "total_params": ext.total_params,
        "backbone_params": ext.backbone_params,
        "load_seconds": load_seconds,
        "triton_available": triton_ok,
        "tokenizer_bos_token": ext.tokenizer.bos_token,
        "tokenizer_bos_id": ext.tokenizer.bos_token_id,
        "sample_lengths": lengths,
        "sample_0_tokens": [
            ext.tokenizer.decode([tid]) for tid in tok_samples[0][0]
        ][:12],
        "max_batch1_vs_exact_len_diff": max_batch_diff,
        "hook_vs_output_hidden_states_max_diff": hook_vs_hs,
        "peak_cuda_bytes_verify": single_res["peak_cuda_bytes"],
        "file_sha256": {
            name: sha256_file(MODEL_DIR / name)
            for name in ["config.json", "configuration_lfm3.py", "lfm3_conv.py", "modeling_lfm3.py"]
            if (MODEL_DIR / name).exists()
        },
    }
    write_json(ARTIFACTS_DIR / "model_inspection.json", report)
    print("LFM3_INSPECT_OK", "max_batch_diff=", max_batch_diff, "hook_vs_hs=", hook_vs_hs, "triton=", triton_ok)


if __name__ == "__main__":
    inspect_and_verify()
