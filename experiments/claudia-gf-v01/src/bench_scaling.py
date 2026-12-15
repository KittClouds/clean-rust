"""Scaling benchmark & encode-once vs re-encode telemetry suite for CLAUDIA-GF.

Dynamically discovers registered models across:
  - Baselines      (models.baselines: typed_mlp, ruler_baseline)
  - TP lineage     (models.tp_lineage.TP_LINEAGE_MODELS: tp_v0, tp_v0_wide, tp_v1, tp_v2, plus tp_v3 if registered)
  - R-GCN lineage  (models.rgcn_lineage.RGCN_LINEAGE_ARCHS / RGCN_LINEAGE_MODELS)
  - Hybrid lineage (models.hybrid_lineage.HYBRID_LINEAGE_MODELS: e1..e4)
  - Unified BANK   (models.hybrid_lineage.BankUnifiedModel on BANK-v5 TRAIN slices)

Measures (using ONLY synthetic batches derived from TRAIN items; zero DEV/forbidden contact):
  1. Parameter counts, parameter bytes, and unique runtime world-state tensor bytes at N=8 & N=48.
  2. Candidate-query scaling (K = 1, 4, 16, 64, 83): full batched latency, separated
     encode_world vs query_candidates latency, and measured encode-once reuse speedup vs
     re-encoding K sequential queries (contrasted against non-encode-once recurrent_cond_v0).
  3. Entity scaling (N = 8, 16, 32, 48, 64): latency (ms/root), peak RSS MB, peak CUDA MB.
  4. Depth scaling (R = 1, 2, 4, 6, 8 rounds): latency (ms/root) on depth-adaptive models.
  5. Optional unified BANK-v5 scaling across BankUnifiedModel backbones.

Modes:
  --mode cpu-verify : Strict CPU-only end-to-end check (cuda_initialized=False) ->
                      D:\\codex-runs\\claudia-gf-v01\\runs\\scaling\\cpu_verify_receipt.json
  --mode run        : Full CPU/CUDA benchmark suite ->
                      D:\\codex-runs\\claudia-gf-v01\\runs\\scaling\\scaling_benchmark.json
"""
from __future__ import annotations

import argparse
import copy
import datetime as dt
import gc
import inspect
import json
import os
import sys
import time
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

sys.dont_write_bytecode = True


def _early_cpu_guard() -> None:
    """Force CPU-only before importing torch when --mode cpu-verify or --device cpu."""
    argv = sys.argv[1:]
    req_cpu = ("--device" in argv and len(argv) > argv.index("--device") + 1 and argv[argv.index("--device") + 1] == "cpu")
    if "--device=cpu" in argv:
        req_cpu = True
    if "--devices" in argv and len(argv) > argv.index("--devices") + 1 and argv[argv.index("--devices") + 1] == "cpu":
        req_cpu = True
    if "--devices=cpu" in argv:
        req_cpu = True
    is_verify = "--mode" not in argv or ("--mode" in argv and len(argv) > argv.index("--mode") + 1 and argv[argv.index("--mode") + 1] == "cpu-verify") or "--mode=cpu-verify" in argv
    if req_cpu or is_verify:
        os.environ["CUDA_VISIBLE_DEVICES"] = "-1"


_early_cpu_guard()

SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402

from bank_adapters import bank_abi as ba  # noqa: E402
from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from models import baselines as bl  # noqa: E402
from models import hybrid_lineage as hl  # noqa: E402
from models import rgcn_lineage as rl  # noqa: E402
from models import tp_lineage as tl  # noqa: E402
import run_bank_benchmarks as rbb  # noqa: E402
import train_utils as tu  # noqa: E402

RUNS_DIR = Path(r"D:\codex-runs\claudia-gf-v01\runs\scaling")

K_CAND_GRID = (1, 4, 16, 64, 83)
N_ENT_GRID = (8, 16, 32, 48, 64)
R_DEPTH_GRID = (1, 2, 4, 6, 8)
BANK_K_GRID = (1, 4, 16, 64)

CPU_VERIFY_MODELS = (
    "typed_mlp",
    "tp_v2",
    "rgcn_v3",
    "recurrent_cond_v0",
    "e1_tp_to_rgcn",
    "e2_rgcn_to_tp",
    "e3_parallel_fusion",
    "e4_coupled_recurrent",
)
DEFAULT_BANK_SCALING_BACKBONES = (
    "typed_mlp",
    "tp_v2",
    "rgcn_v3",
    "e1_tp_to_rgcn",
    "e2_rgcn_to_tp",
    "e3_parallel_fusion",
    "e4_coupled_recurrent",
)

# Canonical hyperparameters matching each lineage's benchmark configuration
DEFAULT_CFGS: Dict[str, dict] = {
    "typed_mlp": {"d": 128, "ffn_mult": 2},
    "ruler_baseline": {"d": 128, "heads": 4, "layers": 1, "enc_layers": 0},
    "tp_v0": {"d": 128, "heads": 8, "hidden": 256, "gate_hop": True},
    "tp_v0_wide": {"d": 208, "heads": 12, "hidden": 416, "gate_hop": True},
    "tp_v1": {"d": 128, "heads": 8, "hidden": 256},
    "tp_v2": {"d": 128, "heads": 8, "hidden": 256, "train_rounds": (4, 6), "eval_rounds": 6},
    "rgcn_v0": {"d": 128, "rounds": 3},
    "recurrent_graph_v0": {"d": 128, "train_max": 4, "eval_rounds": 4},
    "recurrent_cond_v0": {"d": 128, "train_max": 4, "eval_rounds": 4, "chunk_size": 64},
    "rgcn_v1": {"d": 128, "d_e": 48, "layers": 3, "b_basis": 8, "r_comp": 16},
    "rgcn_v2": {"d": 128, "d_e": 48, "train_max": 6, "eval_rounds": 6, "b_basis": 8, "r_comp": 16, "heads": 4},
    "rgcn_v3": {"d": 128, "d_e": 48, "train_max": 6, "eval_rounds": 6, "b_basis": 8, "r_comp": 16, "r_att": 8, "heads": 4},
    "e1_tp_to_rgcn": {},
    "e2_rgcn_to_tp": {},
    "e3_parallel_fusion": {},
    "e4_coupled_recurrent": {},
}


def discover_models(include_oracle: bool = False) -> Dict[str, Dict[str, Any]]:
    """Dynamically discover all registered baselines, TP, R-GCN, and Hybrid models."""
    reg: Dict[str, Dict[str, Any]] = {}

    for name, fn in bl.BASELINES.items():
        if name == "oracle_ref" and not include_oracle:
            continue
        reg[name] = {
            "family": "baseline",
            "builder": fn,
            "cfg": dict(DEFAULT_CFGS.get(name, {})),
        }

    tp_reg = getattr(tl, "TP_LINEAGE_MODELS", {})
    for name in tp_reg:
        reg[name] = {
            "family": "tp",
            "builder": lambda _n=name, **kw: tl.build_tp_model(_n, **kw),
            "cfg": dict(DEFAULT_CFGS.get(name, {})),
        }

    rgcn_reg = getattr(rl, "RGCN_LINEAGE_MODELS", getattr(rl, "RGCN_LINEAGE_ARCHS", {}))
    for name in rgcn_reg:
        reg[name] = {
            "family": "rgcn",
            "builder": lambda _n=name, **kw: rl.build_rgcn_model(_n, **kw),
            "cfg": dict(DEFAULT_CFGS.get(name, {})),
        }

    hyb_reg = getattr(hl, "HYBRID_LINEAGE_MODELS", {})
    for name in hyb_reg:
        reg[name] = {
            "family": "hybrid",
            "builder": lambda _n=name, **kw: hl.build_hybrid_model(_n, **kw),
            "cfg": dict(DEFAULT_CFGS.get(name, {})),
        }
    return reg


def _supports_depth_rounds(model: nn.Module) -> bool:
    return any(hasattr(model, attr) for attr in ("eval_rounds", "train_rounds", "train_max", "eval_max", "max_rounds"))


def _build_model_from_registry(spec: Dict[str, Any]) -> nn.Module:
    return spec["builder"](**spec["cfg"])


def _tensor_bytes_unique(obj: Any) -> Tuple[int, Dict[str, int]]:
    """Sum unique tensor storage bytes inside nested state objects plus per-key sizes."""
    seen: set = set()
    by_key: Dict[str, int] = {}

    def _walk(val: Any, prefix: str) -> int:
        if torch.is_tensor(val):
            b = int(val.numel() * val.element_size())
            if prefix:
                by_key[prefix] = by_key.get(prefix, 0) + b
            key = (int(val.data_ptr()), int(val.numel()), int(val.element_size()))
            if key in seen:
                return 0
            seen.add(key)
            return b
        if isinstance(val, dict):
            tot = 0
            for k, v in val.items():
                kp = f"{prefix}.{k}" if prefix else str(k)
                tot += _walk(v, kp)
            return tot
        if isinstance(val, (list, tuple)):
            tot = 0
            for i, v in enumerate(val):
                tot += _walk(v, prefix)
            return tot
        return 0

    total = _walk(obj, "")
    return total, by_key


def _zero_targets_for_item(it: dict, c_len: int, q_len: int) -> None:
    it["y_clause"] = np.full((c_len, abi.N_CLAUSE), -1, dtype=np.int8)
    it["y_perm"] = np.zeros(c_len, dtype=np.int8)
    it["y_c_conflict"] = np.zeros(c_len, dtype=np.int8)
    it["y_q"] = np.zeros(q_len, dtype=np.int8)
    it["y_q_conflict"] = np.zeros(q_len, dtype=np.int8)


def make_synthetic_k_candidate_batch(
    train_items: List[dict],
    k_cands: int,
    *,
    batch_size: int = 1,
    device: str = "cpu",
    seed: int = 0,
) -> Tuple[dict, torch.Tensor]:
    """Construct a valid public-only curriculum batch with exact candidate count K from TRAIN roots."""
    assert k_cands >= 1
    chosen: List[dict] = []
    # Prefer B1/B3 TRAIN roots with rich candidate & entity tables
    pool = [it for it in train_items if int(it["n_ent"]) >= 8 and len(it["c_type"]) >= 1]
    for i in range(batch_size):
        base = copy.deepcopy(pool[i % len(pool)])
        orig_c = len(base["c_type"])
        idx = np.arange(k_cands) % orig_c
        base["c_type"] = base["c_type"][idx].copy()
        base["c_role"] = base["c_role"][idx].copy()
        base["c_ent"] = base["c_ent"][idx].copy()
        _zero_targets_for_item(base, k_cands, len(base["q"]))
        chosen.append(base)
    b = abi.collate(chosen, device=device, include_targets=False)
    assert b["c_mask"].shape == (batch_size, k_cands)
    assert bool(b["c_mask"].all().item())
    ids = abi.make_ids(b, torch.Generator().manual_seed(seed + k_cands), device=device)
    return b, ids


def make_synthetic_n_entity_batch(
    train_items: List[dict],
    n_ent: int,
    *,
    batch_size: int = 1,
    k_cands: int = 16,
    device: str = "cpu",
    seed: int = 0,
) -> Tuple[dict, torch.Tensor]:
    """Construct a valid public-only curriculum batch with exact n_ent == N (8..64) from TRAIN roots."""
    assert 4 <= n_ent <= abi.MAX_ENT, f"n_ent={n_ent} exceeds MAX_ENT={abi.MAX_ENT}"
    rng = np.random.default_rng(seed + n_ent)
    # Prefer TRAIN roots whose natural n_ent <= n_ent (e.g. n_ent==8 has 120 real roots in TRAIN)
    le_pool = [it for it in train_items if int(it["n_ent"]) <= n_ent and it["module"] == "B3_DEPTH"]
    if not le_pool:
        le_pool = [it for it in train_items if int(it["n_ent"]) <= n_ent]
    pool = le_pool if le_pool else train_items

    k_fact = float(abi.KIND_INDEX["FACT"])
    p_state = float(abi.PRED_INDEX["STATE"])
    p_conn = float(abi.PRED_INDEX["CONNECTED"])
    pol_pos = float(abi.POLARITY_INDEX["PRESENT_POS"])
    state_aux_vals = [float(v) for k, v in abi.AUX.items() if isinstance(k, tuple)] or [1.0, 2.0, 3.0, 4.0]
    none_aux = float(abi.AUX.get(None, 0))

    chosen: List[dict] = []
    for i in range(batch_size):
        it = copy.deepcopy(pool[i % len(pool)])
        if int(it["n_ent"]) > n_ent:
            ptrs = it["tok"][:, 4:7]
            tok_ok = np.all(ptrs < n_ent, axis=1)
            it["tok"] = it["tok"][tok_ok].copy()
            if len(it["tok"]) == 0:
                it["tok"] = np.array([[k_fact, p_state, state_aux_vals[0], pol_pos, 0.0, -1.0, -1.0, 0.0, 0.0]], dtype=np.float32)
            c_ok = np.all(it["c_ent"] < n_ent, axis=1)
            if c_ok.any():
                for key in ("c_type", "c_role", "c_ent"):
                    it[key] = it[key][c_ok].copy()
            else:
                j_w = it["c_role"].shape[1]
                it["c_type"] = np.zeros(1, dtype=it["c_type"].dtype)
                it["c_role"] = np.full((1, j_w), -1, dtype=it["c_role"].dtype)
                it["c_ent"] = np.full((1, j_w), -1, dtype=it["c_ent"].dtype)
                it["c_role"][0, 0] = 0
                it["c_ent"][0, 0] = 0
            q_ok = (it["q"][:, 2] < n_ent) & (it["q"][:, 3] < n_ent)
            if q_ok.any():
                it["q"] = it["q"][q_ok].copy()
            else:
                it["q"] = np.array([[abi.PRED_INDEX["STATE"], int(state_aux_vals[0]), 0, -1, 0]], dtype=it["q"].dtype)
        elif int(it["n_ent"]) < n_ent:
            orig_n = int(it["n_ent"])
            extra = []
            for e in range(orig_n, n_ent):
                aux_v = float(state_aux_vals[int(rng.integers(0, len(state_aux_vals)))])
                extra.append([k_fact, p_state, aux_v, pol_pos, float(e), -1.0, -1.0, 0.0, 0.0])
                nbr = float(rng.integers(0, e))
                extra.append([k_fact, p_conn, none_aux, pol_pos, float(e), nbr, -1.0, 0.0, 0.0])
            extra_arr = np.array(extra, dtype=np.float32)
            it["tok"] = np.concatenate([it["tok"], extra_arr], axis=0)

        it["n_ent"] = int(n_ent)
        orig_c = len(it["c_type"])
        idx = np.arange(k_cands) % orig_c
        it["c_type"] = it["c_type"][idx].copy()
        it["c_role"] = it["c_role"][idx].copy()
        it["c_ent"] = it["c_ent"][idx].copy()
        _zero_targets_for_item(it, k_cands, len(it["q"]))
        chosen.append(it)

    b = abi.collate(chosen, device=device, include_targets=False)
    assert int(b["n_ent"].max().item()) == n_ent
    assert bool((b["n_ent"] == n_ent).all().item())
    ids = abi.make_ids(b, torch.Generator().manual_seed(seed + 1000 + n_ent), device=device)
    return b, ids


def _sync(device: str) -> None:
    if device == "cuda":
        torch.cuda.synchronize()


def _timed_ms(fn: Callable[[], Any], *, device: str, warmup: int, iters: int) -> Tuple[float, Any]:
    last = None
    with torch.no_grad():
        for _ in range(max(1, warmup)):
            last = fn()
        _sync(device)
        t0 = time.perf_counter()
        for _ in range(max(1, iters)):
            last = fn()
        _sync(device)
        elapsed_ms = (time.perf_counter() - t0) * 1000.0 / max(1, iters)
    return elapsed_ms, last


def _check_finite_out(out: Any) -> bool:
    if torch.is_tensor(out):
        return bool(torch.isfinite(out).all().item())
    if isinstance(out, dict):
        return all(_check_finite_out(v) for v in out.values())
    if isinstance(out, (list, tuple)):
        return all(_check_finite_out(v) for v in out)
    return True


def _measure_state_bytes(model: nn.Module, train_items: List[dict], device: str) -> dict:
    """Measure explicit runtime world-state tensor bytes at N=8 and N=48."""
    res = {}
    model.eval()
    with torch.no_grad():
        for n_ent in (8, 48):
            b, ids = make_synthetic_n_entity_batch(train_items, n_ent=n_ent, batch_size=1, k_cands=16, device=device)
            if hl.supports_encode_once(model):
                ws = hl.encode_world_dispatch(model, b, ids)
                total_b, by_key = _tensor_bytes_unique(ws)
                res[f"N{n_ent}"] = {
                    "state_bytes": total_b,
                    "state_kib": round(total_b / 1024.0, 2),
                    "breakdown_bytes": by_key,
                }
            else:
                # RecurrentCondv0 builds candidate-conditioned graph state per chunk
                g = rl.build_graph_v0(b)
                h0 = model.init_state(b, ids, g)
                chunk_h = torch.empty((min(model.chunk_size, 16), rl.M_NODES_V0, model.d), dtype=h0.dtype, device=device)
                total_b, by_key = _tensor_bytes_unique({"g_rel": g["rel"], "g_nf": g["nf"], "hq": h0, "cand_chunk_h": chunk_h})
                res[f"N{n_ent}"] = {
                    "state_bytes": total_b,
                    "state_kib": round(total_b / 1024.0, 2),
                    "breakdown_bytes": by_key,
                    "note": "candidate-conditioned graph state (chunked per candidate)",
                }
    return res


def benchmark_model_on_device(
    name: str,
    spec: Dict[str, Any],
    train_items: List[dict],
    *,
    device: str,
    k_grid: Sequence[int] = K_CAND_GRID,
    n_grid: Sequence[int] = N_ENT_GRID,
    r_grid: Sequence[int] = R_DEPTH_GRID,
    warmup: int = 2,
    iters: int = 5,
    include_seq_k: bool = True,
) -> dict:
    torch.manual_seed(0)
    model = _build_model_from_registry(spec).to(device).eval()
    total_params = sum(p.numel() for p in model.parameters())
    trainable_params = sum(p.numel() for p in model.parameters() if p.requires_grad)
    param_bytes = sum(p.numel() * p.element_size() for p in model.parameters())
    enc_once = hl.supports_encode_once(model)
    has_depth = _supports_depth_rounds(model)

    state_footprint = _measure_state_bytes(model, train_items, device=device)

    # 1. Candidate-query scaling (K = 1, 4, 16, 64, 83)
    b1, ids1 = make_synthetic_k_candidate_batch(train_items, k_cands=1, batch_size=1, device=device)
    full_1_ms, _ = _timed_ms(lambda: model(b1, ids1), device=device, warmup=warmup, iters=iters)
    if enc_once:
        with torch.no_grad():
            ws1 = hl.encode_world_dispatch(model, b1, ids1)
        enc_1_ms, _ = _timed_ms(lambda: hl.encode_world_dispatch(model, b1, ids1), device=device, warmup=warmup, iters=iters)
        qc_1_ms, _ = _timed_ms(lambda: hl.query_candidates_dispatch(model, b1, ws1), device=device, warmup=warmup, iters=iters)
    else:
        enc_1_ms, qc_1_ms = None, None

    cand_scaling: Dict[str, dict] = {}
    all_finite = True
    for k in k_grid:
        bk, idsk = make_synthetic_k_candidate_batch(train_items, k_cands=k, batch_size=1, device=device)
        k_iters = max(1, iters if (enc_once or k <= 16 or device == "cuda") else min(2, iters))
        full_ms, out_k = _timed_ms(lambda: model(bk, idsk), device=device, warmup=1, iters=k_iters)
        all_finite = all_finite and _check_finite_out(out_k) and (out_k["clause"].shape[1] == k)

        entry: Dict[str, Any] = {
            "K": k,
            "full_batched_ms": round(full_ms, 4),
        }
        if enc_once:
            enc_ms, ws_k = _timed_ms(lambda: hl.encode_world_dispatch(model, bk, idsk), device=device, warmup=1, iters=k_iters)
            qc_ms, cand_rep = _timed_ms(lambda: hl.query_candidates_dispatch(model, bk, ws_k), device=device, warmup=1, iters=k_iters)
            all_finite = all_finite and _check_finite_out(cand_rep) and (cand_rep.shape[1] == k)
            # Measured sequential encode-once (1 world encode + K individual candidate queries) vs K full re-encodes
            if include_seq_k and (k <= 16 or device == "cuda" or k in (64, 83)):
                def _seq_enc_once():
                    ws_s = hl.encode_world_dispatch(model, b1, ids1)
                    for _ in range(k):
                        hl.query_candidates_dispatch(model, b1, ws_s)

                seq_iters = 1 if (device == "cpu" and k >= 64) else min(2, k_iters)
                seq_enc_ms, _ = _timed_ms(_seq_enc_once, device=device, warmup=1, iters=seq_iters)
                seq_reenc_ms = k * full_1_ms
                seq_speedup = seq_reenc_ms / max(seq_enc_ms, 1e-6)
                batched_vs_reenc_speedup = seq_reenc_ms / max(full_ms, 1e-6)
            else:
                seq_enc_ms = enc_1_ms + k * qc_1_ms
                seq_reenc_ms = k * full_1_ms
                seq_speedup = seq_reenc_ms / max(seq_enc_ms, 1e-6)
                batched_vs_reenc_speedup = seq_reenc_ms / max(full_ms, 1e-6)

            entry.update({
                "encode_world_ms": round(enc_ms, 4),
                "query_candidates_batched_ms": round(qc_ms, 4),
                "encode_once_seq_k_ms": round(seq_enc_ms, 4),
                "reencode_seq_k_ms": round(seq_reenc_ms, 4),
                "encode_once_seq_reuse_speedup": round(seq_speedup, 3),
                "batched_vs_reencode_speedup": round(batched_vs_reenc_speedup, 3),
            })
        else:
            entry.update({
                "encode_world_ms": None,
                "query_candidates_batched_ms": None,
                "encode_once_seq_k_ms": None,
                "reencode_seq_k_ms": round(k * full_1_ms, 4),
                "encode_once_seq_reuse_speedup": 1.0,
                "batched_vs_reencode_speedup": round((k * full_1_ms) / max(full_ms, 1e-6), 3),
            })
        cand_scaling[str(k)] = entry

    k1_ms = cand_scaling[str(k_grid[0])]["full_batched_ms"]
    kmax_ms = cand_scaling[str(k_grid[-1])]["full_batched_ms"]
    cand_kmax_over_k1 = round(kmax_ms / max(k1_ms, 1e-6), 3)

    # 2. Entity scaling (N = 8, 16, 32, 48, 64)
    ent_scaling: Dict[str, dict] = {}
    for n_ent in n_grid:
        bn, idsn = make_synthetic_n_entity_batch(train_items, n_ent=n_ent, batch_size=1, k_cands=16, device=device)
        if device == "cuda":
            torch.cuda.reset_peak_memory_stats()
        n_iters = max(1, iters if (device == "cuda" or enc_once or n_ent <= 32) else 1)
        n_ms, out_n = _timed_ms(lambda: model(bn, idsn), device=device, warmup=1, iters=n_iters)
        all_finite = all_finite and _check_finite_out(out_n)
        cur_rss_mb, peak_rss_mb = tu.get_process_ram_mb()
        ent_scaling[str(n_ent)] = {
            "N": n_ent,
            "ms_per_root": round(n_ms, 4),
            "rss_mb": round(cur_rss_mb, 2),
            "peak_rss_mb": round(peak_rss_mb, 2),
            "peak_vram_mb": tu.get_peak_vram_mb(device),
        }

    # 3. Depth scaling (R = 1, 2, 4, 6, 8)
    depth_scaling: Optional[Dict[str, dict]] = None
    if has_depth:
        depth_scaling = {}
        bd, idsd = make_synthetic_n_entity_batch(train_items, n_ent=16, batch_size=1, k_cands=16, device=device)
        for r in r_grid:
            r_iters = max(1, min(iters, 3) if device == "cpu" else iters)
            r_ms, out_r = _timed_ms(lambda _r=r: model(bd, idsd, rounds=_r), device=device, warmup=1, iters=r_iters)
            all_finite = all_finite and _check_finite_out(out_r)
            depth_scaling[str(r)] = {"R": r, "ms_per_root": round(r_ms, 4)}

    return {
        "model": name,
        "family": spec["family"],
        "class_name": type(model).__name__,
        "device": device,
        "supports_encode_once": enc_once,
        "supports_depth_rounds": has_depth,
        "total_params": total_params,
        "trainable_params": trainable_params,
        "param_bytes": param_bytes,
        "param_mib": round(param_bytes / (1024.0 * 1024.0), 3),
        "state_footprint": state_footprint,
        "candidate_scaling": cand_scaling,
        "cand_kmax_over_k1_ratio": cand_kmax_over_k1,
        "entity_scaling": ent_scaling,
        "depth_scaling": depth_scaling,
        "all_outputs_finite": all_finite,
    }


def make_synthetic_bank_k_batch(
    v5_train_slice: List[dict],
    k_cands: int,
    *,
    device: str = "cpu",
    seed: int = 0,
) -> Tuple[dict, dict]:
    """Build a valid public-only BANK-v5 batch resized cleanly to k_cands candidates."""
    it = copy.deepcopy(v5_train_slice[0])
    orig_c = int(it["n_cands"])
    idx = np.arange(k_cands) % orig_c
    it["cand_act_idx"] = it["cand_act_idx"][idx].copy()
    it["cand_pre_slot"] = it["cand_pre_slot"][idx].copy()
    it["cand_pre_op"] = it["cand_pre_op"][idx].copy()
    it["cand_pre_val"] = it["cand_pre_val"][idx].copy()
    it["cand_perm_slot"] = it["cand_perm_slot"][idx].copy()
    it["cand_perm_op"] = it["cand_perm_op"][idx].copy()
    it["cand_perm_val"] = it["cand_perm_val"][idx].copy()
    it["n_cands"] = int(k_cands)
    b, ids = ba.collate_bank([it], generator=torch.Generator().manual_seed(seed + k_cands), device=device, include_targets=False, return_ids=True)
    return b, ids


def benchmark_bank_unified(
    backbones: Sequence[str],
    *,
    device: str = "cpu",
    k_grid: Sequence[int] = BANK_K_GRID,
    warmup: int = 1,
    iters: int = 3,
) -> dict:
    """Measure BankUnifiedModel scaling on a BANK-v5 TRAIN slice (zero DEV contact)."""
    v5_sub, load_meta = rbb.load_bank_train_subset_fast("v5", n_roots=12, entry="integrated", allow_diagnostic=False, seed=0)
    res: Dict[str, dict] = {}
    for bb in backbones:
        torch.manual_seed(0)
        m = hl.BankUnifiedModel(backbone=bb, d=96, d_e=32).to(device).eval()
        total_params = sum(p.numel() for p in m.parameters())
        param_bytes = sum(p.numel() * p.element_size() for p in m.parameters())
        b0, ids0 = make_synthetic_bank_k_batch(v5_sub, k_cands=max(4, min(k_grid)), device=device)
        with torch.no_grad():
            ws0 = m.encode_world(b0, ids0)
            st_bytes, _ = _tensor_bytes_unique(ws0)

        k_map = {}
        all_finite = True
        b1, ids1 = make_synthetic_bank_k_batch(v5_sub, k_cands=1, device=device)
        full1_ms, _ = _timed_ms(lambda: m(b1, ids1), device=device, warmup=warmup, iters=iters)
        with torch.no_grad():
            ws_b1 = m.encode_world(b1, ids1)
        qc1_ms, _ = _timed_ms(lambda: m.heads(m.query_candidates(b1, ws_b1), b1), device=device, warmup=warmup, iters=iters)
        for k in k_grid:
            bk, idsk = make_synthetic_bank_k_batch(v5_sub, k_cands=k, device=device)
            full_ms, out_k = _timed_ms(lambda: m(bk, idsk), device=device, warmup=warmup, iters=iters)
            enc_ms, ws_k = _timed_ms(lambda: m.encode_world(bk, idsk), device=device, warmup=warmup, iters=iters)
            qc_ms, _ = _timed_ms(lambda: m.heads(m.query_candidates(bk, ws_k), bk), device=device, warmup=warmup, iters=iters)
            all_finite = all_finite and _check_finite_out(out_k) and (out_k["cand_legality"].shape[1] == k)
            seq_enc_ms = enc_ms + k * qc1_ms
            k_map[str(k)] = {
                "K": k,
                "full_batched_ms": round(full_ms, 4),
                "encode_world_ms": round(enc_ms, 4),
                "query_candidates_plus_heads_ms": round(qc_ms, 4),
                "encode_once_seq_k_est_ms": round(seq_enc_ms, 4),
                "reencode_seq_k_ms": round(k * full1_ms, 4),
                "encode_once_seq_reuse_speedup": round((k * full1_ms) / max(seq_enc_ms, 1e-6), 3),
            }
        res[bb] = {
            "backbone": bb,
            "params": total_params,
            "param_bytes": param_bytes,
            "world_state_bytes": st_bytes,
            "world_state_kib": round(st_bytes / 1024.0, 2),
            "candidate_scaling": k_map,
            "all_outputs_finite": all_finite,
        }
        print(
            f"  [BANK-v5 {bb:22s}] params={total_params:,} state={st_bytes/1024:.1f}KiB "
            f"K=1:{k_map['1']['full_batched_ms']:.2f}ms K=64:{k_map['64']['full_batched_ms']:.2f}ms "
            f"seq_speedup@64={k_map['64']['encode_once_seq_reuse_speedup']:.2f}x",
            flush=True,
        )
    return {"load_meta": load_meta, "backbones": res}


def _resolve_model_list(arg: str, reg: Dict[str, Any], default_list: Sequence[str]) -> List[str]:
    s = arg.strip().lower()
    if s == "all":
        return list(reg.keys())
    if s == "verify-default":
        return [m for m in default_list if m in reg]
    names = [x.strip() for x in arg.split(",") if x.strip()]
    for n in names:
        if n not in reg:
            raise KeyError(f"Unknown model '{n}'. Discovered: {list(reg.keys())}")
    return names


def run_benchmark(
    *,
    mode: str,
    model_arg: str,
    bank_arg: str,
    devices: Sequence[str],
    out_dir: Path,
    cache_dir: Path,
    include_bank: bool = True,
) -> dict:
    reg = discover_models(include_oracle=False)
    models = _resolve_model_list(
        model_arg,
        reg,
        CPU_VERIFY_MODELS if mode == "cpu-verify" else list(reg.keys()),
    )
    bank_backbones = rbb._select_backbones(bank_arg)

    if mode == "cpu-verify":
        assert devices == ["cpu"], f"cpu-verify requires device=['cpu'], got {devices}"
        assert not torch.cuda.is_initialized(), "CUDA initialized during bench_scaling cpu-verify!"

    out_dir.mkdir(parents=True, exist_ok=True)
    train_items = curr.load_split("TRAIN", cache_dir)
    warmup = 1 if mode == "cpu-verify" else 3
    iters = 2 if mode == "cpu-verify" else 10

    payload: Dict[str, Any] = {
        "schema": "claudia-gf.scaling_benchmark.v1",
        "mode": mode,
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "cuda_initialized": bool(torch.cuda.is_initialized()),
        "devices": list(devices),
        "discovered_registry_models": {k: v["family"] for k, v in reg.items()},
        "selected_models": models,
        "k_grid": list(K_CAND_GRID),
        "n_grid": list(N_ENT_GRID),
        "r_grid": list(R_DEPTH_GRID),
        "dev_or_forbidden_splits_touched": False,
        "results": {},
    }

    t_start = time.time()
    all_passed = True
    for dev in devices:
        if dev == "cuda":
            sel_dev, gpu_info = tu.select_device("cuda")
            assert sel_dev == "cuda"
            payload.setdefault("gpu_telemetry", {})["cuda"] = gpu_info
        dev_res = {}
        print(f"\n=== Scaling Benchmark ({mode}, device={dev}, models={models}) ===", flush=True)
        for mname in models:
            mres = benchmark_model_on_device(
                mname,
                reg[mname],
                train_items,
                device=dev,
                k_grid=K_CAND_GRID,
                n_grid=N_ENT_GRID,
                r_grid=R_DEPTH_GRID,
                warmup=warmup,
                iters=iters,
                include_seq_k=True,
            )
            ok = bool(
                mres["all_outputs_finite"]
                and mres["total_params"] > 0
                and mres["state_footprint"]["N8"]["state_bytes"] > 0
                and mres["state_footprint"]["N48"]["state_bytes"] > 0
            )
            mres["passed"] = ok
            all_passed = all_passed and ok
            dev_res[mname] = mres
            cs = mres["candidate_scaling"]
            print(
                f"  [{dev} {mname:20s}] params={mres['total_params']:,} "
                f"state(N8/N48)=({mres['state_footprint']['N8']['state_kib']:.1f}/{mres['state_footprint']['N48']['state_kib']:.1f})KiB "
                f"K1={cs['1']['full_batched_ms']:.2f}ms K83={cs['83']['full_batched_ms']:.2f}ms "
                f"(x{mres['cand_kmax_over_k1_ratio']:.2f}) seq_sp@83={cs['83']['encode_once_seq_reuse_speedup']:.2f}x "
                f"N48={mres['entity_scaling']['48']['ms_per_root']:.2f}ms",
                flush=True,
            )
        payload["results"][dev] = dev_res

        if include_bank:
            print(f"\n--- BANK-v5 Unified Scaling ({dev}) ---", flush=True)
            bres = benchmark_bank_unified(bank_backbones, device=dev, k_grid=BANK_K_GRID, warmup=1, iters=iters)
            for bres_d in bres["backbones"].values():
                all_passed = all_passed and bool(bres_d["all_outputs_finite"] and bres_d["world_state_bytes"] > 0)
            payload.setdefault("bank_unified_scaling", {})[dev] = bres

    if mode == "cpu-verify":
        assert not torch.cuda.is_initialized(), "CUDA initialized after bench_scaling cpu-verify!"
        payload["cuda_initialized"] = bool(torch.cuda.is_initialized())
    payload["elapsed_s"] = round(time.time() - t_start, 2)
    payload["all_passed"] = bool(all_passed)

    out_name = "cpu_verify_receipt.json" if mode == "cpu-verify" else "scaling_benchmark.json"
    out_path = out_dir / out_name
    out_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved {out_path} (sha256={tu.sha256_file(out_path)}, all_passed={all_passed}, elapsed={payload['elapsed_s']}s)", flush=True)
    if not all_passed:
        raise SystemExit(1)
    return payload


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", default="cpu-verify", choices=["cpu-verify", "run"])
    ap.add_argument("--models", default="verify-default")
    ap.add_argument("--bank_backbones", default=",".join(DEFAULT_BANK_SCALING_BACKBONES))
    ap.add_argument("--skip_bank", action="store_true")
    ap.add_argument("--devices", default="auto", help="Comma-separated devices: cpu, cuda, cpu,cuda, or auto")
    ap.add_argument("--device", default="auto", choices=["auto", "cpu", "cuda"])
    ap.add_argument("--out", default=str(RUNS_DIR))
    ap.add_argument("--cache", default=str(curr.CACHE_DIR))
    args = ap.parse_args()

    if args.mode == "cpu-verify" or args.device == "cpu" or args.devices == "cpu":
        devices = ["cpu"]
    elif args.devices != "auto":
        devices = [d.strip() for d in args.devices.split(",") if d.strip()]
    elif args.device == "cuda":
        devices = ["cuda"]
    else:
        devices = ["cpu", "cuda"] if torch.cuda.is_available() else ["cpu"]

    model_arg = args.models
    if args.mode == "run" and model_arg == "verify-default":
        model_arg = "all"

    run_benchmark(
        mode=args.mode,
        model_arg=model_arg,
        bank_arg=args.bank_backbones,
        devices=devices,
        out_dir=Path(args.out),
        cache_dir=Path(args.cache),
        include_bank=not args.skip_bank,
    )


if __name__ == "__main__":
    main()
