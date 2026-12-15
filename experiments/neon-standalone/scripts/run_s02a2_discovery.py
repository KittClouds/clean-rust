#!/usr/bin/env python3
"""NEON-S02-A2 Alternative Discovery Ladder, Matched Random Controls,
2x2 Factorial Mechanism Isolation, Matched-Budget Curves, and Headroom Update.

Strictly DEV only (`NEON-S02-A`). Refuses any validation, held_out, heldout, or witness path.
Zero model training, zero learned rankers, zero generative paraphrases, zero adaptive routing.
"""
from __future__ import annotations

import ctypes
import gc
import hashlib
import json
import math
import os
import subprocess
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(r"c:\code land\clean-rust")
STANDALONE_DIR = ROOT / "experiments" / "neon-standalone"
INST_DIR = STANDALONE_DIR / "instrument"
RES_DIR = STANDALONE_DIR / "results"

UB_MODEL_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model")
LFM3_MODEL_DIR = ROOT / "experiments" / "ff-lfm3-00" / "model"

RANDOM_SEED = 20261124
MAX_TOKENS = 1024
DISTRACTOR_TAGS = ("role_reversal", "contradiction", "modality_difference", "scope_difference")


def ensure_opened_only(path: Path) -> None:
    low = str(path).lower()
    for bad in ("validation", "held_out", "heldout", "witness", "ff-wtns"):
        if bad in low:
            raise RuntimeError(f"S02-A2 custody violation: refused protected path {path}")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def get_process_rss_mib() -> float:
    class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
        _fields_ = [
            ("cb", ctypes.c_ulong),
            ("PageFaultCount", ctypes.c_ulong),
            ("PeakWorkingSetSize", ctypes.c_size_t),
            ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
            ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t),
            ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    hproc = ctypes.windll.kernel32.GetCurrentProcess()
    if ctypes.windll.psapi.GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb):
        return round(pmc.WorkingSetSize / (1024**2), 2)
    return 0.0


def query_nvidia_smi() -> dict:
    try:
        out = subprocess.check_output(
            [
                "nvidia-smi",
                "--query-gpu=name,memory.used,memory.free,memory.total",
                "--format=csv,noheader,nounits",
            ],
            text=True,
        ).strip()
        parts = [p.strip() for p in out.splitlines()[0].split(",")]
        return {
            "gpu_name": parts[0],
            "memory_used_mib": int(parts[1]),
            "memory_free_mib": int(parts[2]),
            "memory_total_mib": int(parts[3]),
        }
    except Exception as e:
        return {"error": str(e)}


def load_lfm3_config_local():
    from transformers.dynamic_module_utils import get_class_from_dynamic_module

    cfg_cls = get_class_from_dynamic_module(
        "configuration_lfm3.Lfm3Config",
        str(LFM3_MODEL_DIR),
        local_files_only=True,
    )
    cfg_cls._rope_type_labels = cfg_cls._attention_layer_types
    cfg_cls.ignore_keys_at_rope_validation = {"partial_rotary_factor"}
    if not getattr(cfg_cls, "_s02a_rope_patched", False):
        orig_convert = cfg_cls.convert_rope_params_to_dict

        def _patched_convert(self, **kwargs):
            res = orig_convert(self, **kwargs)
            if isinstance(self.rope_parameters, dict) and "full_attention" in self.rope_parameters:
                self.rope_parameters.pop("rope_theta", None)
                self.rope_parameters.pop("partial_rotary_factor", None)
            return res

        cfg_cls.convert_rope_params_to_dict = _patched_convert
        cfg_cls._s02a_rope_patched = True

    cfg = cfg_cls.from_pretrained(str(LFM3_MODEL_DIR), local_files_only=True)
    raw_cfg = json.loads((LFM3_MODEL_DIR / "config.json").read_text(encoding="utf-8"))
    cfg.layer_types = list(raw_cfg["layer_types"])
    return cfg


def l2_normalize(mat: np.ndarray) -> np.ndarray:
    norms = np.linalg.norm(mat, axis=1, keepdims=True)
    norms = np.where(norms > 1e-12, norms, 1.0)
    return (mat / norms).astype(np.float32)


def run_char_ngram_channel(doc_texts: list[str], query_texts: list[str]) -> tuple[np.ndarray, dict]:
    """Deterministic char_wb 3-5 gram sublinear TF-IDF cosine similarity on CPU."""
    rss_before = get_process_rss_mib()
    t0 = time.perf_counter()

    def char_wb_ngrams(text: str) -> Counter:
        cnt = Counter()
        for word in text.lower().split():
            padded = f" {word} "
            L = len(padded)
            for n in (3, 4, 5):
                if L >= n:
                    for i in range(L - n + 1):
                        cnt[padded[i : i + n]] += 1
        return cnt

    doc_cnts = [char_wb_ngrams(t) for t in doc_texts]
    df = Counter()
    for c in doc_cnts:
        for g in c:
            df[g] += 1
    vocab = {g: idx for idx, g in enumerate(sorted(df.keys()))}
    n_docs = len(doc_texts)
    V = len(vocab)
    idf = np.empty(V, dtype=np.float32)
    for g, idx in vocab.items():
        idf[idx] = math.log((n_docs + 1.0) / (df[g] + 1.0)) + 1.0

    doc_vecs = np.zeros((n_docs, V), dtype=np.float32)
    for di, c in enumerate(doc_cnts):
        for g, tf in c.items():
            idx = vocab[g]
            doc_vecs[di, idx] = (1.0 + math.log(tf)) * idf[idx]
    doc_vecs = l2_normalize(doc_vecs)
    doc_encode_s = time.perf_counter() - t0

    q_lats_ms = []
    q_vecs = np.zeros((len(query_texts), V), dtype=np.float32)
    scores = np.zeros((len(query_texts), n_docs), dtype=np.float32)
    for qi, qt in enumerate(query_texts):
        tq = time.perf_counter()
        c = char_wb_ngrams(qt)
        for g, tf in c.items():
            idx = vocab.get(g)
            if idx is not None:
                q_vecs[qi, idx] = (1.0 + math.log(tf)) * idf[idx]
        norm = float(np.linalg.norm(q_vecs[qi]))
        if norm > 1e-12:
            q_vecs[qi] /= norm
        scores[qi] = doc_vecs @ q_vecs[qi]
        q_lats_ms.append((time.perf_counter() - tq) * 1000.0)

    rss_after = get_process_rss_mib()
    # Sparse CSR equivalent storage bytes (nnz * (4B col + 4B val) + vocab strings + idf)
    nnz = int(np.count_nonzero(doc_vecs))
    vocab_bytes = sum(len(g.encode("utf-8")) + 8 for g in vocab)
    sparse_index_bytes = nnz * 8 + (n_docs + 1) * 4 + V * 4 + vocab_bytes
    meta = {
        "channel_id": "CharNgram_3_5_TFIDF",
        "family": "inexpensive_subword_char_ngram",
        "device": "cpu",
        "vocab_size": V,
        "dense_matrix_bytes": int(doc_vecs.nbytes),
        "index_storage_bytes": int(sparse_index_bytes),
        "offline_doc_encode_ms": round(doc_encode_s * 1000.0, 3),
        "query_latency_ms": summarize_ms(q_lats_ms),
        "rss_before_mib": rss_before,
        "rss_after_mib": rss_after,
        "peak_cuda_allocated_mib": 0.0,
        "peak_cuda_reserved_mib": 0.0,
    }
    return scores, meta


def summarize_ms(vals: list[float]) -> dict:
    if not vals:
        return {"count": 0, "median_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "mean_ms": 0.0}
    s = sorted(vals)
    n = len(s)

    def pct(p: float) -> float:
        idx = int(round((n - 1) * p))
        idx = max(0, min(n - 1, idx))
        return round(s[idx], 4)

    return {
        "count": n,
        "median_ms": pct(0.50),
        "p95_ms": pct(0.95),
        "p99_ms": pct(0.99),
        "mean_ms": round(sum(s) / n, 4),
    }


def encode_ultrabert(tok, wrapper, texts: list[str], device: str, batch_size: int = 16) -> tuple[np.ndarray, int, int]:
    import torch

    n = len(texts)
    dim = int(wrapper.config.hidden_size)
    out = np.zeros((n, dim), dtype=np.float32)
    truncated = 0
    max_seq = 0

    for pos in range(0, n, batch_size):
        chunk = texts[pos : pos + batch_size]
        enc = tok(
            chunk,
            padding=True,
            truncation=True,
            max_length=MAX_TOKENS,
            add_special_tokens=True,
            return_special_tokens_mask=True,
            return_tensors="pt",
        )
        seq_len = int(enc["input_ids"].shape[1])
        max_seq = max(max_seq, seq_len)
        for row_mask in enc["attention_mask"]:
            if int(row_mask.sum().item()) >= MAX_TOKENS:
                truncated += 1
        valid = (enc["attention_mask"].bool() & ~enc["special_tokens_mask"].bool()).to(device)
        with torch.inference_mode():
            h = wrapper.ultrabert(
                input_ids=enc["input_ids"].to(device),
                attention_mask=enc["attention_mask"].to(device),
            )[0]
            assert torch.isfinite(h).all(), "Non-finite UltraBERT hidden state"
            m = valid.unsqueeze(-1)
            pooled = (h.float() * m).sum(1) / m.sum(1).clamp(min=1)
        out[pos : pos + len(chunk)] = pooled.cpu().numpy()
    return l2_normalize(out), truncated, max_seq


def run_ultrabert_channel(
    doc_texts: list[str], query_texts: list[str], random_init: bool, measure_cpu_query: bool = False
) -> tuple[np.ndarray, dict]:
    import torch
    from transformers import AutoConfig, AutoModelForMaskedLM, AutoTokenizer

    gc.collect()
    torch.cuda.empty_cache()
    torch.cuda.reset_peak_memory_stats()
    rss_before = get_process_rss_mib()
    smi_before = query_nvidia_smi()
    t_load = time.perf_counter()

    tok = AutoTokenizer.from_pretrained(str(UB_MODEL_DIR), local_files_only=True)
    if not random_init:
        wrapper, loading_info = AutoModelForMaskedLM.from_pretrained(
            str(UB_MODEL_DIR),
            local_files_only=True,
            trust_remote_code=True,
            dtype=torch.bfloat16,
            attn_implementation="sdpa",
            use_kernels=False,
            output_loading_info=True,
        )
        if loading_info.get("missing_keys") or loading_info.get("mismatched_keys"):
            raise RuntimeError(f"UltraBERT load error: {loading_info}")
    else:
        torch.manual_seed(RANDOM_SEED)
        torch.cuda.manual_seed_all(RANDOM_SEED)
        cfg = AutoConfig.from_pretrained(str(UB_MODEL_DIR), local_files_only=True, trust_remote_code=True)
        cfg._attn_implementation = "sdpa"
        wrapper = AutoModelForMaskedLM.from_config(cfg, trust_remote_code=True).to(dtype=torch.bfloat16)

    enc_params = sum(p.numel() for p in wrapper.ultrabert.parameters())
    assert enc_params == 151_032_576, f"Unexpected UltraBERT encoder params: {enc_params}"
    for p in wrapper.parameters():
        p.requires_grad_(False)
    wrapper.eval().to("cuda")
    torch.cuda.synchronize()
    load_ms = (time.perf_counter() - t_load) * 1000.0

    # Warmup 2 short passes
    _ = encode_ultrabert(tok, wrapper, query_texts[:2], "cuda", batch_size=2)
    torch.cuda.synchronize()

    t_doc = time.perf_counter()
    doc_embs, doc_trunc, doc_max_len = encode_ultrabert(tok, wrapper, doc_texts, "cuda", batch_size=16)
    torch.cuda.synchronize()
    doc_encode_ms = (time.perf_counter() - t_doc) * 1000.0

    # Single-query GPU latency + exact cosine scoring
    q_embs = np.zeros((len(query_texts), doc_embs.shape[1]), dtype=np.float32)
    q_lats_gpu_ms = []
    for qi, qt in enumerate(query_texts):
        torch.cuda.synchronize()
        tq = time.perf_counter()
        qv, _, _ = encode_ultrabert(tok, wrapper, [qt], "cuda", batch_size=1)
        _sc = doc_embs @ qv[0]
        torch.cuda.synchronize()
        q_lats_gpu_ms.append((time.perf_counter() - tq) * 1000.0)
        q_embs[qi] = qv[0]

    scores = (q_embs @ doc_embs.T).astype(np.float32)
    peak_alloc = round(torch.cuda.max_memory_allocated() / (1024**2), 2)
    peak_res = round(torch.cuda.max_memory_reserved() / (1024**2), 2)

    cpu_q_lat = None
    if measure_cpu_query:
        wrapper.to("cpu", dtype=torch.float32)
        torch.cuda.empty_cache()
        _ = encode_ultrabert(tok, wrapper, query_texts[:2], "cpu", batch_size=1)
        cpu_lats = []
        for qt in query_texts:
            tq = time.perf_counter()
            qv, _, _ = encode_ultrabert(tok, wrapper, [qt], "cpu", batch_size=1)
            _ = doc_embs @ qv[0]
            cpu_lats.append((time.perf_counter() - tq) * 1000.0)
        cpu_q_lat = summarize_ms(cpu_lats)

    rss_after = get_process_rss_mib()
    del wrapper
    gc.collect()
    torch.cuda.empty_cache()
    smi_after = query_nvidia_smi()

    meta = {
        "channel_id": "UltraBERT_150M_RandomInit" if random_init else "UltraBERT_150M_Frozen",
        "family": "matched_random_control" if random_init else "frozen_bidirectional_encoder",
        "model_dir": str(UB_MODEL_DIR),
        "weights_sha256": None if random_init else sha256_file(UB_MODEL_DIR / "model.safetensors"),
        "config_sha256": sha256_file(UB_MODEL_DIR / "config.json"),
        "random_seed": RANDOM_SEED if random_init else None,
        "dtype": "bfloat16",
        "pooling": "final_layer_non_special_masked_mean_l2_norm",
        "max_tokens": MAX_TOKENS,
        "encoder_parameters": enc_params,
        "embedding_dim": int(doc_embs.shape[1]),
        "index_storage_bytes": int(doc_embs.nbytes),
        "doc_truncated_count": doc_trunc,
        "doc_max_seq_len": doc_max_len,
        "model_load_ms": round(load_ms, 2),
        "offline_doc_encode_ms": round(doc_encode_ms, 2),
        "query_latency_gpu_ms": summarize_ms(q_lats_gpu_ms),
        "query_latency_cpu_ms": cpu_q_lat,
        "rss_before_mib": rss_before,
        "rss_after_mib": rss_after,
        "peak_cuda_allocated_mib": peak_alloc,
        "peak_cuda_reserved_mib": peak_res,
        "nvidia_smi_before": smi_before,
        "nvidia_smi_after_cleanup": smi_after,
    }
    return scores, meta


def encode_lfm3(tok, wrapper, texts: list[str], device: str, batch_size: int = 8) -> tuple[dict[str, np.ndarray], int, int]:
    import torch

    n = len(texts)
    dim = int(wrapper.config.hidden_size)
    e14 = np.zeros((n, dim), dtype=np.float32)
    e15 = np.zeros((n, dim), dtype=np.float32)
    e15_last = np.zeros((n, dim), dtype=np.float32)
    truncated = 0
    max_seq = 0

    captured = {}
    h14 = wrapper.model.layers[13].register_forward_hook(lambda _m, _a, out: captured.__setitem__("L14", out.detach()))
    h15 = wrapper.model.layers[14].register_forward_hook(lambda _m, _a, out: captured.__setitem__("L15", out.detach()))
    try:
        for pos in range(0, n, batch_size):
            chunk = texts[pos : pos + batch_size]
            enc = tok(
                chunk,
                padding=True,
                truncation=True,
                max_length=MAX_TOKENS,
                add_special_tokens=True,
                return_special_tokens_mask=True,
                return_tensors="pt",
            )
            seq_len = int(enc["input_ids"].shape[1])
            max_seq = max(max_seq, seq_len)
            for row_mask in enc["attention_mask"]:
                if int(row_mask.sum().item()) >= MAX_TOKENS:
                    truncated += 1
            valid_cpu = enc["attention_mask"].bool() & ~enc["special_tokens_mask"].bool()
            valid = valid_cpu.to(device)
            with torch.inference_mode():
                _ = wrapper.model(
                    input_ids=enc["input_ids"].to(device),
                    attention_mask=enc["attention_mask"].to(device),
                    use_cache=False,
                )
                l14 = captured["L14"].float()
                l15 = captured["L15"].float()
                assert torch.isfinite(l14).all() and torch.isfinite(l15).all(), "Non-finite LFM3 states"
                m = valid.unsqueeze(-1)
                denom = m.sum(1).clamp(min=1)
                p14 = (l14 * m).sum(1) / denom
                p15 = (l15 * m).sum(1) / denom
                l15_cpu = l15.cpu().numpy()
                e14[pos : pos + len(chunk)] = p14.cpu().numpy()
                e15[pos : pos + len(chunk)] = p15.cpu().numpy()
                for bi in range(len(chunk)):
                    v_idx = np.where(valid_cpu[bi].numpy())[0]
                    end_i = int(v_idx[-1]) if len(v_idx) > 0 else 0
                    e15_last[pos + bi] = l15_cpu[bi, end_i, :]
    finally:
        h14.remove()
        h15.remove()

    n14 = l2_normalize(e14)
    n15 = l2_normalize(e15)
    dual = l2_normalize(np.concatenate([n14, n15], axis=1))
    n15_last = l2_normalize(e15_last)
    return {
        "dual_mean": dual,
        "l14_mean": n14,
        "l15_mean": n15,
        "l15_last": n15_last,
    }, truncated, max_seq


def run_lfm3_channel(doc_texts: list[str], query_texts: list[str], random_init: bool) -> tuple[dict[str, np.ndarray], dict]:
    import torch
    import transformers.utils as _tf_utils
    import transformers.utils.import_utils as _tf_import_utils

    _tf_import_utils._triton_available = False
    _tf_utils.is_triton_available = lambda: False
    from transformers import AutoModelForCausalLM, AutoTokenizer

    gc.collect()
    torch.cuda.empty_cache()
    torch.cuda.reset_peak_memory_stats()
    rss_before = get_process_rss_mib()
    smi_before = query_nvidia_smi()
    if smi_before.get("memory_free_mib", 99999) < 4200:
        raise RuntimeError(f"Insufficient free VRAM for LFM3-1.7B: {smi_before}")

    t_load = time.perf_counter()
    lfm3_cfg = load_lfm3_config_local()
    tok = AutoTokenizer.from_pretrained(str(LFM3_MODEL_DIR), config=lfm3_cfg, local_files_only=True)
    if tok.pad_token_id is None:
        tok.pad_token_id = tok.eos_token_id

    if not random_init:
        wrapper, loading_info = AutoModelForCausalLM.from_pretrained(
            str(LFM3_MODEL_DIR),
            config=lfm3_cfg,
            local_files_only=True,
            trust_remote_code=True,
            dtype=torch.bfloat16,
            output_loading_info=True,
        )
        if loading_info.get("missing_keys") or loading_info.get("mismatched_keys") or loading_info.get("unexpected_keys"):
            raise RuntimeError(f"LFM3 load error: {loading_info}")
    else:
        torch.manual_seed(RANDOM_SEED)
        torch.cuda.manual_seed_all(RANDOM_SEED)
        prev_dtype = torch.get_default_dtype()
        try:
            torch.set_default_dtype(torch.bfloat16)
            wrapper = AutoModelForCausalLM.from_config(lfm3_cfg, trust_remote_code=True)
        finally:
            torch.set_default_dtype(prev_dtype)

    backbone_params = sum(p.numel() for p in wrapper.model.parameters())
    for p in wrapper.parameters():
        p.requires_grad_(False)
    wrapper.eval().to("cuda")
    torch.cuda.synchronize()
    load_ms = (time.perf_counter() - t_load) * 1000.0

    # Warmup
    _ = encode_lfm3(tok, wrapper, query_texts[:2], "cuda", batch_size=2)
    torch.cuda.synchronize()

    t_doc = time.perf_counter()
    doc_dict, doc_trunc, doc_max_len = encode_lfm3(tok, wrapper, doc_texts, "cuda", batch_size=8)
    torch.cuda.synchronize()
    doc_encode_ms = (time.perf_counter() - t_doc) * 1000.0

    q_dual = np.zeros((len(query_texts), doc_dict["dual_mean"].shape[1]), dtype=np.float32)
    q_l14 = np.zeros((len(query_texts), doc_dict["l14_mean"].shape[1]), dtype=np.float32)
    q_l15 = np.zeros((len(query_texts), doc_dict["l15_mean"].shape[1]), dtype=np.float32)
    q_last = np.zeros((len(query_texts), doc_dict["l15_last"].shape[1]), dtype=np.float32)
    q_lats_gpu_ms = []

    for qi, qt in enumerate(query_texts):
        torch.cuda.synchronize()
        tq = time.perf_counter()
        qd, _, _ = encode_lfm3(tok, wrapper, [qt], "cuda", batch_size=1)
        _sc = doc_dict["dual_mean"] @ qd["dual_mean"][0]
        torch.cuda.synchronize()
        q_lats_gpu_ms.append((time.perf_counter() - tq) * 1000.0)
        q_dual[qi] = qd["dual_mean"][0]
        q_l14[qi] = qd["l14_mean"][0]
        q_l15[qi] = qd["l15_mean"][0]
        q_last[qi] = qd["l15_last"][0]

    scores_dict = {
        "dual_mean": (q_dual @ doc_dict["dual_mean"].T).astype(np.float32),
        "l14_mean": (q_l14 @ doc_dict["l14_mean"].T).astype(np.float32),
        "l15_mean": (q_l15 @ doc_dict["l15_mean"].T).astype(np.float32),
        "l15_last": (q_last @ doc_dict["l15_last"].T).astype(np.float32),
    }

    peak_alloc = round(torch.cuda.max_memory_allocated() / (1024**2), 2)
    peak_res = round(torch.cuda.max_memory_reserved() / (1024**2), 2)
    rss_after = get_process_rss_mib()
    del wrapper
    gc.collect()
    torch.cuda.empty_cache()
    smi_after = query_nvidia_smi()

    meta = {
        "channel_id": "LFM3_1.7B_RandomInit" if random_init else "LFM3_1.7B_Frozen",
        "family": "matched_random_control" if random_init else "frozen_hybrid_backbone",
        "model_dir": str(LFM3_MODEL_DIR),
        "weights_sha256": None if random_init else sha256_file(LFM3_MODEL_DIR / "model.safetensors"),
        "config_sha256": sha256_file(LFM3_MODEL_DIR / "config.json"),
        "random_seed": RANDOM_SEED if random_init else None,
        "dtype": "bfloat16",
        "pooling": "dual_depth_L14_conv_L15_global_non_special_masked_mean_l2_concat",
        "max_tokens": MAX_TOKENS,
        "backbone_parameters": backbone_params,
        "single_layer_dim": int(doc_dict["l14_mean"].shape[1]),
        "dual_depth_dim": int(doc_dict["dual_mean"].shape[1]),
        "index_storage_bytes_dual": int(doc_dict["dual_mean"].nbytes),
        "index_storage_bytes_single": int(doc_dict["l14_mean"].nbytes),
        "doc_truncated_count": doc_trunc,
        "doc_max_seq_len": doc_max_len,
        "model_load_ms": round(load_ms, 2),
        "offline_doc_encode_ms": round(doc_encode_ms, 2),
        "query_latency_gpu_ms": summarize_ms(q_lats_gpu_ms),
        "rss_before_mib": rss_before,
        "rss_after_mib": rss_after,
        "peak_cuda_allocated_mib": peak_alloc,
        "peak_cuda_reserved_mib": peak_res,
        "nvidia_smi_before": smi_before,
        "nvidia_smi_after_cleanup": smi_after,
    }
    return scores_dict, meta


def oracle_dcg_at_k(pool: list[int], grades_row: list[int], k: int) -> float:
    gs = [grades_row[d] for d in pool if grades_row[d] > 0]
    gs.sort(reverse=True)
    s = 0.0
    for idx, g in enumerate(gs[:k]):
        s += ((1 << g) - 1) / math.log2(idx + 2.0)
    return s


def bootstrap_ci95(vals: list[float]) -> list[float]:
    n = len(vals)
    if n == 0:
        return [0.0, 0.0, 0.0]
    mean = sum(vals) / n
    state = 0x9E3779B97F4A7C15
    mask = (1 << 64) - 1
    boots = []
    for _ in range(2000):
        s = 0.0
        for _ in range(n):
            state = (state + 0x9E3779B97F4A7C15) & mask
            z = state
            z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & mask
            z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & mask
            z ^= z >> 31
            s += vals[z % n]
        boots.append(s / n)
    boots.sort()
    return [round(mean, 4), round(boots[50], 4), round(boots[1949], 4)]


def rank_from_scores(score_mat: np.ndarray) -> list[list[int]]:
    ranks = []
    for qi in range(score_mat.shape[0]):
        # Deterministic tie-break by ascending doc_idx
        order = sorted(range(score_mat.shape[1]), key=lambda d: (-float(score_mat[qi, d]), d))
        ranks.append(order)
    return ranks


def main() -> int:
    t0 = time.perf_counter()
    corpus_p = INST_DIR / "s01_exhaustive_corpus.json"
    queries_p = INST_DIR / "s01_exhaustive_queries.json"
    qrels_p = INST_DIR / "s01_exhaustive_qrels_frozen.json"
    inv_p = RES_DIR / "s02a1_exhaustive_inventories.json"
    ledger_p = RES_DIR / "s02a1_guard_exclusion_ledger.json"
    for p in (corpus_p, queries_p, qrels_p, inv_p, ledger_p, UB_MODEL_DIR, LFM3_MODEL_DIR):
        ensure_opened_only(p)

    corpus = json.loads(corpus_p.read_text(encoding="utf-8"))["docs"]
    queries = json.loads(queries_p.read_text(encoding="utf-8"))["queries"]
    qrels_file = json.loads(qrels_p.read_text(encoding="utf-8"))
    inv = json.loads(inv_p.read_text(encoding="utf-8"))["queries"]
    ledger = json.loads(ledger_p.read_text(encoding="utf-8"))

    n_docs = len(corpus)
    n_q = len(queries)
    assert n_docs == 150 and n_q == 40

    doc_id_to_idx = {d["doc_id"]: i for i, d in enumerate(corpus)}
    doc_source_type = [d["source_type"] for d in corpus]
    doc_texts = [f"{d['title']}\n{d['text']}".strip() for d in corpus]
    query_texts = [q["query_text"] for q in queries]
    query_ids = [q["query_id"] for q in queries]
    query_strata = [q["primary_stratum"] for q in queries]

    grades = [[0] * n_docs for _ in range(n_q)]
    tags = [["unrelated"] * n_docs for _ in range(n_q)]
    qid_to_idx = {qid: i for i, qid in enumerate(query_ids)}
    for j in qrels_file["judgments"]:
        qi = qid_to_idx[j["query_id"]]
        di = doc_id_to_idx[j["doc_id"]]
        grades[qi][di] = int(j["grade"])
        tags[qi][di] = j["relation_tag"]

    comp_reqs = {}
    for qid, req in qrels_file["complementary_requirements"].items():
        comp_reqs[qid_to_idx[qid]] = [[doc_id_to_idx[d] for d in comp] for comp in req["required_components"]]

    all_docs = list(range(n_docs))
    g_dcg = {
        k: [oracle_dcg_at_k(all_docs, grades[qi], k) for qi in range(n_q)]
        for k in (5, 10, 20, 100)
    }

    # Parse Rust-verified per-query inventories & guard flags
    l0_ranked = [qrow["l0_ranked_indices"] for qrow in inv]
    a123_ranked = [qrow["a123_ranked_indices"] for qrow in inv]
    e_ranked = [qrow["e_admitted_ranked_indices"] for qrow in inv]
    e_sets = [set(r) for r in e_ranked]
    preguard_sets = [set(l0_ranked[qi]) | set(a123_ranked[qi]) for qi in range(n_q)]

    # Classify every relevant pair in S01 into: in_E, guard_excluded (24), posting_unreachable
    guard_excl_pairs = set()
    posting_unreach_pairs = set()
    for qi in range(n_q):
        for di in range(n_docs):
            if grades[qi][di] > 0 and di not in e_sets[qi]:
                if di in preguard_sets[qi]:
                    guard_excl_pairs.add((qi, di))
                else:
                    posting_unreach_pairs.add((qi, di))
    assert len(guard_excl_pairs) == 24, f"Expected 24 S01 guard-excluded relevant hits, got {len(guard_excl_pairs)}"
    print(f"Verified S01 missing relevant hits: guard_excluded={len(guard_excl_pairs)}, posting_unreachable={len(posting_unreach_pairs)}", flush=True)

    guard_mats = {
        "Admission_RevC_Frozen": [[p["pass_revc_frozen"] for p in qrow["pairs"]] for qrow in inv],
        "Admission_HardIdentity_NoOrigCov": [[p["pass_hard_identity_no_origcov"] for p in qrow["pairs"]] for qrow in inv],
        "Admission_MultiEntity_AnchorInspectable": [[p["pass_multientity_anchor_inspectable"] for p in qrow["pairs"]] for qrow in inv],
        "Admission_GuardOff_Diagnostic": [[True] * n_docs for _ in range(n_q)],
    }
    is_hard_mat = [[p["is_hard_accepted"] for p in qrow["pairs"]] for qrow in inv]

    # =========================================================================
    # RUN ALL S02-A2 DISCOVERY CHANNELS + MATCHED RANDOM CONTROLS
    # =========================================================================
    print("Running CharNgram_3_5_TFIDF (CPU)...", flush=True)
    char_scores, char_meta = run_char_ngram_channel(doc_texts, query_texts)

    print("Running UltraBERT_150M_Frozen (GPU + CPU query latency sample)...", flush=True)
    ub_scores, ub_meta = run_ultrabert_channel(doc_texts, query_texts, random_init=False, measure_cpu_query=True)

    print("Running UltraBERT_150M_RandomInit (GPU matched control)...", flush=True)
    ub_rand_scores, ub_rand_meta = run_ultrabert_channel(doc_texts, query_texts, random_init=True, measure_cpu_query=False)

    print("Running LFM3_1.7B_Frozen (GPU dual-depth L14_conv + L15_global)...", flush=True)
    lfm_scores_dict, lfm_meta = run_lfm3_channel(doc_texts, query_texts, random_init=False)

    print("Running LFM3_1.7B_RandomInit (GPU matched control)...", flush=True)
    lfm_rand_scores_dict, lfm_rand_meta = run_lfm3_channel(doc_texts, query_texts, random_init=True)

    # Unweighted rank-interleaved union of the two frozen pretrained channels (diagnostic only; zero weights learned)
    ub_ranks = rank_from_scores(ub_scores)
    lfm_ranks = rank_from_scores(lfm_scores_dict["dual_mean"])
    dual_backbone_rrf = np.zeros((n_q, n_docs), dtype=np.float32)
    for qi in range(n_q):
        for r, d in enumerate(ub_ranks[qi]):
            dual_backbone_rrf[qi, d] += 1.0 / (60.0 + r + 1.0)
        for r, d in enumerate(lfm_ranks[qi]):
            dual_backbone_rrf[qi, d] += 1.0 / (60.0 + r + 1.0)

    channels_scores = {
        "CharNgram_3_5_TFIDF": char_scores,
        "UltraBERT_150M_Frozen": ub_scores,
        "UltraBERT_150M_RandomInit": ub_rand_scores,
        "LFM3_1.7B_Frozen": lfm_scores_dict["dual_mean"],
        "LFM3_1.7B_RandomInit": lfm_rand_scores_dict["dual_mean"],
        "LFM3_1.7B_L14_Mean_Diag": lfm_scores_dict["l14_mean"],
        "LFM3_1.7B_L15_Mean_Diag": lfm_scores_dict["l15_mean"],
        "LFM3_1.7B_L15_LastTok_Diag": lfm_scores_dict["l15_last"],
        "Frozen_UltraBERT_plus_LFM3_RRF_Diag": dual_backbone_rrf,
    }
    channels_ranked = {name: rank_from_scores(mat) for name, mat in channels_scores.items()}

    # Write Representation & Provenance Manifest
    rep_manifest = {
        "schema": "neon.standalone.s02a2_representation_manifest.v1",
        "instrument": "s01_exhaustive_150x40",
        "zero_training_verified": True,
        "exact_similarity_search": True,
        "channels": [char_meta, ub_meta, ub_rand_meta, lfm_meta, lfm_rand_meta],
    }
    (RES_DIR / "s02a2_representation_manifest.json").write_text(
        json.dumps(rep_manifest, indent=2) + "\n", encoding="utf-8"
    )

    # Write Channel Inventories (top-150 rankings + cosine scores)
    ch_inv = {
        "schema": "neon.standalone.s02a2_channel_inventories.v1",
        "n_queries": n_q,
        "n_docs": n_docs,
        "query_ids": query_ids,
        "channels": {
            name: {
                "ranked_doc_indices": channels_ranked[name],
                "top20_scores": [
                    [round(float(channels_scores[name][qi, d]), 5) for d in channels_ranked[name][qi][:20]]
                    for qi in range(n_q)
                ],
            }
            for name in channels_ranked
        },
    }
    (RES_DIR / "s02a2_channel_inventories.json").write_text(
        json.dumps(ch_inv) + "\n", encoding="utf-8"
    )

    # =========================================================================
    # EVALUATION HELPERS
    # =========================================================================
    def eval_pools(pools: list[list[int]], base_norm10: list[float] | None = None) -> dict:
        dcg = {k: [oracle_dcg_at_k(pools[qi], grades[qi], k) for qi in range(n_q)] for k in (5, 10, 20, 100)}
        norm10 = [100.0 * dcg[10][qi] / g_dcg[10][qi] for qi in range(n_q)]
        mean_pool = sum(len(p) for p in pools) / n_q

        # Marginal discovery beyond E
        tot_n = 0
        tot_d = 0
        macro_etas = []
        guard_rec = 0
        post_rec = 0
        auth_rec = 0
        ctrl_rec = 0
        hard_viol_in_new = 0
        dist_counts = {t: 0 for t in DISTRACTOR_TAGS}
        new_dist_counts = {t: 0 for t in DISTRACTOR_TAGS}

        for qi in range(n_q):
            pset = set(pools[qi])
            new_docs = [d for d in pset if d not in e_sets[qi]]
            nq_new = 0
            dq_new = 0
            for d in new_docs:
                if grades[qi][d] > 0:
                    nq_new += 1
                    if (qi, d) in guard_excl_pairs:
                        guard_rec += 1
                    elif (qi, d) in posting_unreach_pairs:
                        post_rec += 1
                    if doc_source_type[d] == "opened_workspace_excerpt":
                        auth_rec += 1
                    else:
                        ctrl_rec += 1
                else:
                    dq_new += 1
                if not is_hard_mat[qi][d]:
                    hard_viol_in_new += 1
                if tags[qi][d] in new_dist_counts:
                    new_dist_counts[tags[qi][d]] += 1
            tot_n += nq_new
            tot_d += dq_new
            if nq_new + dq_new > 0:
                macro_etas.append(nq_new / (nq_new + dq_new))
            for d in pset:
                if tags[qi][d] in dist_counts:
                    dist_counts[tags[qi][d]] += 1

        # Authentic 80 vs Controlled 70 oracle DCG@10 breakdown (on queries that have >=1 relevant doc in that subset)
        subset_norm = {}
        for stype, label in (("opened_workspace_excerpt", "authentic_80"), ("controlled_contrast_fixture", "controlled_70")):
            vals = []
            for qi in range(n_q):
                all_sub = [d for d in all_docs if doc_source_type[d] == stype]
                g_sub = oracle_dcg_at_k(all_sub, grades[qi], 10)
                if g_sub > 0:
                    p_sub = [d for d in pools[qi] if doc_source_type[d] == stype]
                    vals.append(100.0 * oracle_dcg_at_k(p_sub, grades[qi], 10) / g_sub)
            subset_norm[label] = {
                "active_queries": len(vals),
                "norm_oracle_dcg10_pct": round(sum(vals) / len(vals), 4) if vals else 0.0,
            }

        # Per-stratum normalized oracle DCG@10
        strata_map = defaultdict(list)
        for qi in range(n_q):
            strata_map[query_strata[qi]].append(norm10[qi])
        by_stratum = {
            st: round(sum(vs) / len(vs), 4) for st, vs in sorted(strata_map.items())
        }

        # Complementary joint sufficiency Q37-Q40
        comp_full = 0
        comp_cov_sum = 0.0
        for qi, req_comps in comp_reqs.items():
            pset = set(pools[qi])
            sat = sum(1 for comp in req_comps if any(d in pset for d in comp))
            comp_cov_sum += sat / len(req_comps)
            if sat == len(req_comps):
                comp_full += 1

        res = {
            "mean_unique_pool_size": round(mean_pool, 3),
            "oracle_dcg5": round(sum(dcg[5]) / n_q, 4),
            "oracle_dcg10": round(sum(dcg[10]) / n_q, 4),
            "oracle_dcg20": round(sum(dcg[20]) / n_q, 4),
            "oracle_dcg100": round(sum(dcg[100]) / n_q, 4),
            "norm_oracle_dcg10_ci95": bootstrap_ci95(norm10),
            "remaining_discovery_headroom_hd_pct": round(100.0 - sum(norm10) / n_q, 4),
            "new_relevant_beyond_E": tot_n,
            "new_irrelevant_beyond_E": tot_d,
            "marginal_precision_micro": round(tot_n / (tot_n + tot_d), 5) if (tot_n + tot_d) > 0 else 0.0,
            "marginal_precision_macro": round(sum(macro_etas) / len(macro_etas), 5) if macro_etas else 0.0,
            "recovered_from_s01_guard_excluded_of_24": guard_rec,
            "recovered_from_s01_posting_unreachable": post_rec,
            "total_s01_posting_unreachable": len(posting_unreach_pairs),
            "recovered_authentic_80": auth_rec,
            "recovered_controlled_70": ctrl_rec,
            "non_hard_identity_candidates_added": hard_viol_in_new,
            "semantic_distractors_in_pool": dist_counts,
            "new_semantic_distractors_beyond_E": new_dist_counts,
            "authentic_vs_controlled": subset_norm,
            "by_stratum_norm_oracle_dcg10": by_stratum,
            "complementary_q37_q40_joint_full_of_4": comp_full,
            "complementary_q37_q40_mean_comp_cov": round(comp_cov_sum / len(comp_reqs), 4),
        }
        if base_norm10 is not None:
            deltas = [norm10[qi] - base_norm10[qi] for qi in range(n_q)]
            res["delta_norm_oracle_dcg10_vs_cell_A_pp_ci95"] = bootstrap_ci95(deltas)
            res["headroom_recovered_pct_of_18_48pp"] = round(
                100.0 * (sum(deltas) / n_q) / (100.0 - sum(base_norm10) / n_q), 2
            )
            res["meets_25pct_target_ge_4_62pp"] = (sum(deltas) / n_q) >= 4.62
        return res, norm10

    def build_lexical_policy_pools(policy_id: str) -> list[list[int]]:
        gmat = guard_mats[policy_id]
        pools = []
        for qi in range(n_q):
            p = list(l0_ranked[qi])
            pset = set(p)
            for d in a123_ranked[qi]:
                if d not in pset and gmat[qi][d]:
                    p.append(d)
                    pset.add(d)
            pools.append(p)
        return pools

    def build_augmented_k_add_pools(ch_name: str, policy_id: str, k_add: int) -> list[list[int]]:
        """Start from lexical pool under `policy_id`, add up to `k_add` top-scoring unique admitted docs from `ch_name`."""
        base_pools = build_lexical_policy_pools(policy_id)
        gmat = guard_mats[policy_id]
        ch_r = channels_ranked[ch_name]
        pools = []
        for qi in range(n_q):
            p = list(base_pools[qi])
            pset = set(p)
            added = 0
            for d in ch_r[qi]:
                if added >= k_add:
                    break
                if d in pset:
                    continue
                if gmat[qi][d]:
                    p.append(d)
                    pset.add(d)
                    added += 1
            pools.append(p)
        return pools

    def build_matched_total_budget_pools(ch_name: str, policy_id: str, total_b: int, alloc_m: int) -> list[list[int]]:
        """Matched total unique-candidate budget <= total_b:
        Take up to (total_b - alloc_m) from E's admitted ranked list, then up to alloc_m new admitted docs from ch_name,
        then fill any unused slots from E (or lexical policy pool) so pool size <= total_b identically."""
        gmat = guard_mats[policy_id]
        ch_r = channels_ranked[ch_name]
        lex_p = build_lexical_policy_pools(policy_id)
        pools = []
        for qi in range(n_q):
            # Ordered lexical pool: E first, then any newly admitted A123 under policy
            e_ord = list(e_ranked[qi])
            e_set_local = set(e_ord)
            for d in lex_p[qi]:
                if d not in e_set_local:
                    e_ord.append(d)
                    e_set_local.add(d)
            take_lex = max(0, total_b - alloc_m)
            p = e_ord[:take_lex]
            pset = set(p)
            added = 0
            for d in ch_r[qi]:
                if added >= alloc_m or len(p) >= total_b:
                    break
                if d in pset:
                    continue
                if gmat[qi][d]:
                    p.append(d)
                    pset.add(d)
                    added += 1
            for d in e_ord[take_lex:]:
                if len(p) >= total_b:
                    break
                if d not in pset:
                    p.append(d)
                    pset.add(d)
            pools.append(p)
        return pools

    def build_standalone_budget_pools(ch_name: str, policy_id: str, total_b: int) -> list[list[int]]:
        gmat = guard_mats[policy_id]
        ch_r = channels_ranked[ch_name]
        pools = []
        for qi in range(n_q):
            p = []
            for d in ch_r[qi]:
                if len(p) >= total_b:
                    break
                if gmat[qi][d]:
                    p.append(d)
            pools.append(p)
        return pools

    # =========================================================================
    # 1. BASELINE CELL A & CELL B (LEXICAL DISCOVERY UNDER ALL 4 POLICIES)
    # =========================================================================
    cell_a_pools = build_lexical_policy_pools("Admission_RevC_Frozen")
    cell_a_res, cell_a_norm10 = eval_pools(cell_a_pools)
    print(f"Cell A (S01 Frozen E/F_all): norm_oracle_dcg10={cell_a_res['norm_oracle_dcg10_ci95']} pool={cell_a_res['mean_unique_pool_size']}", flush=True)

    cell_b_results = {}
    cell_b_norm10 = {}
    for pol in ("Admission_HardIdentity_NoOrigCov", "Admission_MultiEntity_AnchorInspectable", "Admission_GuardOff_Diagnostic"):
        pools = build_lexical_policy_pools(pol)
        res, n10 = eval_pools(pools, cell_a_norm10)
        cell_b_results[pol] = res
        cell_b_norm10[pol] = n10
        print(f"Cell B ({pol}): norm10={res['norm_oracle_dcg10_ci95']} delta={res['delta_norm_oracle_dcg10_vs_cell_A_pp_ci95']} +rel={res['new_relevant_beyond_E']}", flush=True)

    # =========================================================================
    # 2. 2x2 FACTORIAL (CELLS C & D) ACROSS ALL CHANNELS & k_add BUDGETS
    # =========================================================================
    primary_channels = [
        "CharNgram_3_5_TFIDF",
        "UltraBERT_150M_Frozen",
        "UltraBERT_150M_RandomInit",
        "LFM3_1.7B_Frozen",
        "LFM3_1.7B_RandomInit",
        "LFM3_1.7B_L14_Mean_Diag",
        "LFM3_1.7B_L15_Mean_Diag",
        "LFM3_1.7B_L15_LastTok_Diag",
        "Frozen_UltraBERT_plus_LFM3_RRF_Diag",
    ]
    k_add_grid = [5, 10, 20, 40, 60, 100]
    factorial_by_channel = {}
    saved_norm10 = {}

    for ch in primary_channels:
        factorial_by_channel[ch] = {}
        for pol in (
            "Admission_RevC_Frozen",
            "Admission_HardIdentity_NoOrigCov",
            "Admission_MultiEntity_AnchorInspectable",
            "Admission_GuardOff_Diagnostic",
        ):
            cell_label = "Cell_C_ExistingRevCGuard" if pol == "Admission_RevC_Frozen" else f"Cell_D_{pol}"
            factorial_by_channel[ch][cell_label] = {}
            for ka in k_add_grid:
                pools = build_augmented_k_add_pools(ch, pol, ka)
                res, n10 = eval_pools(pools, cell_a_norm10)
                factorial_by_channel[ch][cell_label][f"k_add_{ka}"] = res
                saved_norm10[(ch, pol, ka)] = n10

    # Paired bootstrap comparisons: Frozen pretrained vs matched RandomInit & vs CharNgram
    frozen_vs_controls = {}
    for pol in ("Admission_HardIdentity_NoOrigCov", "Admission_MultiEntity_AnchorInspectable", "Admission_GuardOff_Diagnostic"):
        frozen_vs_controls[pol] = {}
        for ka in (5, 10, 20, 40):
            ub_vs_rand = [
                saved_norm10[("UltraBERT_150M_Frozen", pol, ka)][qi]
                - saved_norm10[("UltraBERT_150M_RandomInit", pol, ka)][qi]
                for qi in range(n_q)
            ]
            lfm_vs_rand = [
                saved_norm10[("LFM3_1.7B_Frozen", pol, ka)][qi]
                - saved_norm10[("LFM3_1.7B_RandomInit", pol, ka)][qi]
                for qi in range(n_q)
            ]
            ub_vs_char = [
                saved_norm10[("UltraBERT_150M_Frozen", pol, ka)][qi]
                - saved_norm10[("CharNgram_3_5_TFIDF", pol, ka)][qi]
                for qi in range(n_q)
            ]
            lfm_vs_char = [
                saved_norm10[("LFM3_1.7B_Frozen", pol, ka)][qi]
                - saved_norm10[("CharNgram_3_5_TFIDF", pol, ka)][qi]
                for qi in range(n_q)
            ]
            lfm_vs_ub = [
                saved_norm10[("LFM3_1.7B_Frozen", pol, ka)][qi]
                - saved_norm10[("UltraBERT_150M_Frozen", pol, ka)][qi]
                for qi in range(n_q)
            ]
            frozen_vs_controls[pol][f"k_add_{ka}"] = {
                "UltraBERT_Frozen_minus_RandomInit_pp_ci95": bootstrap_ci95(ub_vs_rand),
                "LFM3_Frozen_minus_RandomInit_pp_ci95": bootstrap_ci95(lfm_vs_rand),
                "UltraBERT_Frozen_minus_CharNgram_pp_ci95": bootstrap_ci95(ub_vs_char),
                "LFM3_Frozen_minus_CharNgram_pp_ci95": bootstrap_ci95(lfm_vs_char),
                "LFM3_Frozen_minus_UltraBERT_Frozen_pp_ci95": bootstrap_ci95(lfm_vs_ub),
            }

    # =========================================================================
    # 3. STRICT MATCHED TOTAL UNIQUE-CANDIDATE BUDGETS B in {20, 40, 60, 80, 100}
    # =========================================================================
    matched_total_budgets = {"standalone": {}, "augmented_E_plus_channel": {}}
    budget_grid = [20, 40, 60, 80, 100]
    core_channels = [
        "CharNgram_3_5_TFIDF",
        "UltraBERT_150M_Frozen",
        "UltraBERT_150M_RandomInit",
        "LFM3_1.7B_Frozen",
        "LFM3_1.7B_RandomInit",
    ]
    # Also include L0 and E standalone at matched B for direct comparison
    matched_total_budgets["standalone"]["L0_Lexical"] = {}
    matched_total_budgets["standalone"]["E_RevC_Admitted"] = {}
    for b in budget_grid:
        l0_b = [l0_ranked[qi][:b] for qi in range(n_q)]
        e_b = [e_ranked[qi][:b] for qi in range(n_q)]
        matched_total_budgets["standalone"]["L0_Lexical"][f"B_{b}"] = eval_pools(l0_b, cell_a_norm10)[0]
        matched_total_budgets["standalone"]["E_RevC_Admitted"][f"B_{b}"] = eval_pools(e_b, cell_a_norm10)[0]

    for ch in core_channels:
        matched_total_budgets["standalone"][ch] = {}
        matched_total_budgets["augmented_E_plus_channel"][ch] = {}
        for pol in ("Admission_HardIdentity_NoOrigCov", "Admission_MultiEntity_AnchorInspectable", "Admission_GuardOff_Diagnostic"):
            matched_total_budgets["standalone"][ch][pol] = {}
            matched_total_budgets["augmented_E_plus_channel"][ch][pol] = {}
            for b in budget_grid:
                sp = build_standalone_budget_pools(ch, pol, b)
                matched_total_budgets["standalone"][ch][pol][f"B_{b}"] = eval_pools(sp, cell_a_norm10)[0]
                alloc_m = min(20, b // 2)
                ap = build_matched_total_budget_pools(ch, pol, b, alloc_m)
                matched_total_budgets["augmented_E_plus_channel"][ch][pol][f"B_{b}_alloc_{alloc_m}"] = eval_pools(ap, cell_a_norm10)[0]

    # =========================================================================
    # 4. CANDIDATE OVERLAP & UNIQUE-RECOVERY MATRICES (at k_add = 10 and 20)
    # =========================================================================
    overlap_matrices = {}
    for pol in ("Admission_HardIdentity_NoOrigCov", "Admission_MultiEntity_AnchorInspectable"):
        overlap_matrices[pol] = {}
        for ka in (10, 20):
            # New relevant (qi, di) pairs recovered beyond E by each channel
            rec_sets = {}
            cand_sets = {}
            # Include Lexical S02-A1 admission alone as channel 0
            lex_p = build_lexical_policy_pools(pol)
            rec_sets["A123_RevisedAdmission"] = {
                (qi, d) for qi in range(n_q) for d in lex_p[qi] if d not in e_sets[qi] and grades[qi][d] > 0
            }
            cand_sets["A123_RevisedAdmission"] = {
                (qi, d) for qi in range(n_q) for d in lex_p[qi] if d not in e_sets[qi]
            }
            for ch in core_channels:
                pools = build_augmented_k_add_pools(ch, pol, ka)
                # Restrict to docs added by ch itself beyond lex_p
                rec_sets[ch] = {
                    (qi, d) for qi in range(n_q) for d in pools[qi] if d not in e_sets[qi] and grades[qi][d] > 0
                }
                cand_sets[ch] = {
                    (qi, d) for qi in range(n_q) for d in pools[qi] if d not in e_sets[qi]
                }

            names = list(rec_sets.keys())
            rel_inter = {a: {b: len(rec_sets[a] & rec_sets[b]) for b in names} for a in names}
            cand_jaccard = {}
            for a in names:
                cand_jaccard[a] = {}
                for b in names:
                    u = len(cand_sets[a] | cand_sets[b])
                    cand_jaccard[a][b] = round(len(cand_sets[a] & cand_sets[b]) / u, 4) if u > 0 else 0.0

            # Unique relevant hits recovered ONLY by channel a among (A123_Revised, CharNgram, UltraBERT_Frozen, LFM3_Frozen)
            real_names = ["A123_RevisedAdmission", "CharNgram_3_5_TFIDF", "UltraBERT_150M_Frozen", "LFM3_1.7B_Frozen"]
            unique_only = {}
            union_real = set()
            for a in real_names:
                union_real |= rec_sets[a]
                others = set()
                for b in real_names:
                    if b != a:
                        others |= rec_sets[b]
                u_pairs = sorted(rec_sets[a] - others)
                unique_only[a] = {
                    "count": len(u_pairs),
                    "pairs": [f"{query_ids[qi]}:{corpus[di]['doc_id']}(G{grades[qi][di]})" for qi, di in u_pairs],
                }
            overlap_matrices[pol][f"k_add_{ka}"] = {
                "relevant_recovery_intersection_matrix": rel_inter,
                "new_candidate_jaccard_matrix": cand_jaccard,
                "unique_only_among_real_channels": unique_only,
                "union_real_channels_recovered_relevant_count": len(union_real),
                "total_s01_missing_relevant_count": len(guard_excl_pairs) + len(posting_unreach_pairs),
            }

    # Print key headline table
    print("\n=== NEON-S02-A HEADLINE SUMMARY (k_add=10 & k_add=20, Primary Policy: HardIdentity_NoOrigCov) ===", flush=True)
    for ch in ("CharNgram_3_5_TFIDF", "UltraBERT_150M_Frozen", "UltraBERT_150M_RandomInit", "LFM3_1.7B_Frozen", "LFM3_1.7B_RandomInit", "Frozen_UltraBERT_plus_LFM3_RRF_Diag"):
        for pol_lbl in ("Cell_C_ExistingRevCGuard", "Cell_D_Admission_HardIdentity_NoOrigCov", "Cell_D_Admission_MultiEntity_AnchorInspectable"):
            r10 = factorial_by_channel[ch][pol_lbl]["k_add_10"]
            r20 = factorial_by_channel[ch][pol_lbl]["k_add_20"]
            print(
                f"{ch:35} | {pol_lbl:46} | k10: {r10['norm_oracle_dcg10_ci95'][0]:6.2f}% ({r10['delta_norm_oracle_dcg10_vs_cell_A_pp_ci95'][0]:+5.2f}pp, +rel={r10['new_relevant_beyond_E']:2d}, eta={r10['marginal_precision_micro']:.3f}) | k20: {r20['norm_oracle_dcg10_ci95'][0]:6.2f}% ({r20['delta_norm_oracle_dcg10_vs_cell_A_pp_ci95'][0]:+5.2f}pp, +rel={r20['new_relevant_beyond_E']:2d}, eta={r20['marginal_precision_micro']:.3f})",
                flush=True,
            )

    campaign = {
        "schema": "neon.standalone.s02a_campaign_results.v1",
        "exposure_scope": "OPENED_DEV_EXHAUSTIVE_150x40_ONLY",
        "runtime_seconds": round(time.perf_counter() - t0, 2),
        "s01_baseline_accounting": {
            "total_nonzero_qrel_pairs": sum(1 for qi in range(n_q) for di in range(n_docs) if grades[qi][di] > 0),
            "in_s01_E_admitted": sum(1 for qi in range(n_q) for di in e_sets[qi] if grades[qi][di] > 0),
            "s01_guard_excluded_relevant": len(guard_excl_pairs),
            "s01_posting_unreachable_relevant": len(posting_unreach_pairs),
            "target_min_delta_norm_oracle_dcg10_pp": 4.62,
            "target_min_norm_oracle_dcg10_pct": 86.14,
        },
        "cell_A_s01_frozen_baseline": cell_a_res,
        "cell_B_lexical_with_revised_admission": cell_b_results,
        "factorial_cells_C_and_D_by_channel": factorial_by_channel,
        "frozen_vs_controls_paired_bootstrap_ci95": frozen_vs_controls,
        "matched_total_unique_candidate_budgets": matched_total_budgets,
        "overlap_and_unique_recovery_matrices": overlap_matrices,
        "resource_frontier": rep_manifest["channels"],
    }
    out_p = RES_DIR / "s02a_campaign_results.json"
    out_p.write_text(json.dumps(campaign, indent=2) + "\n", encoding="utf-8")
    print(f"\nWrote {out_p} in {campaign['runtime_seconds']}s", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
