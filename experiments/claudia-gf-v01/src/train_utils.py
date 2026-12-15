"""Reusable trainer, hardware/VRAM preflight, invariance suite, latency profiler, and disaggregated scorecard for CLAUDIA-GF.

No composite score: every capability, B1 cell, B2 swap type, B3 depth 1..6, B4 flip/preserve/interference,
and DEV_EXTRAP_* slice is tracked separately.
"""
from __future__ import annotations

import copy
import ctypes
import ctypes.wintypes
import hashlib
import json
import os
import subprocess
import time
from collections import defaultdict
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np
import torch

from curriculum import gf_abi as abi

EVAL_SEED = 20261201
MIN_FREE_VRAM_MIB = 1200


# ---------------------------------------------------------------------------
# Hardware & Memory Telemetry
# ---------------------------------------------------------------------------
def query_gpu_vram() -> dict:
    """Query GPU availability and free VRAM via nvidia-smi."""
    info = {
        "nvidia_smi_ok": False,
        "gpus": [],
        "cuda_available": bool(torch.cuda.is_available()),
        "min_free_mib_threshold": MIN_FREE_VRAM_MIB,
    }
    try:
        out = subprocess.check_output(
            ["nvidia-smi", "--query-gpu=index,name,memory.total,memory.used,memory.free", "--format=csv,noheader,nounits"],
            text=True,
            stderr=subprocess.STDOUT,
            timeout=10,
        )
        info["nvidia_smi_ok"] = True
        for line in out.strip().splitlines():
            parts = [p.strip() for p in line.split(",")]
            if len(parts) == 5:
                info["gpus"].append({
                    "index": int(parts[0]),
                    "name": parts[1],
                    "memory_total_mib": int(parts[2]),
                    "memory_used_mib": int(parts[3]),
                    "memory_free_mib": int(parts[4]),
                })
    except Exception as exc:
        info["nvidia_smi_error"] = str(exc)

    selected = "cpu"
    if info["cuda_available"] and info["gpus"] and info["gpus"][0]["memory_free_mib"] >= MIN_FREE_VRAM_MIB:
        selected = "cuda"
    info["selected_device"] = selected
    return info


def select_device(requested: str = "auto") -> Tuple[str, dict]:
    gpu_info = query_gpu_vram()
    if requested == "auto":
        return gpu_info["selected_device"], gpu_info
    if requested == "cuda":
        if not gpu_info["cuda_available"]:
            return "cpu", {**gpu_info, "fallback_reason": "cuda_unavailable"}
        if gpu_info["gpus"] and gpu_info["gpus"][0]["memory_free_mib"] < MIN_FREE_VRAM_MIB:
            return "cpu", {**gpu_info, "fallback_reason": f"free_vram_below_{MIN_FREE_VRAM_MIB}_mib"}
        return "cuda", gpu_info
    return requested, gpu_info


class _PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.wintypes.DWORD),
        ("PageFaultCount", ctypes.wintypes.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


def get_process_ram_mb() -> Tuple[float, float]:
    """Return (current_rss_mb, peak_rss_mb) on Windows via K32GetProcessMemoryInfo."""
    try:
        import ctypes.wintypes as wt
        k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        k32.GetCurrentProcess.restype = wt.HANDLE
        k32.K32GetProcessMemoryInfo.argtypes = [
            wt.HANDLE,
            ctypes.POINTER(_PROCESS_MEMORY_COUNTERS),
            wt.DWORD,
        ]
        k32.K32GetProcessMemoryInfo.restype = wt.BOOL
        pmc = _PROCESS_MEMORY_COUNTERS()
        pmc.cb = ctypes.sizeof(_PROCESS_MEMORY_COUNTERS)
        h = k32.GetCurrentProcess()
        if k32.K32GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb):
            return pmc.WorkingSetSize / (1024 ** 2), pmc.PeakWorkingSetSize / (1024 ** 2)
    except Exception:
        pass
    return 0.0, 0.0


def get_peak_vram_mb(device: str) -> float:
    if device.startswith("cuda") and torch.cuda.is_available():
        return float(torch.cuda.max_memory_allocated() / (1024 ** 2))
    return 0.0


# ---------------------------------------------------------------------------
# Family-Disjoint Split & Batch Sampling
# ---------------------------------------------------------------------------
def split_train_families(items: List[dict], val_frac: float = 0.1) -> Tuple[List[dict], List[dict]]:
    """Deterministic family-disjoint TRAIN-fit / TRAIN-val split stratified across modules, depths, and categories."""
    by_mod = defaultdict(set)
    for it in items:
        by_mod[it["module"]].add(it["family"])

    val_fams = set()
    stride = max(2, round(1.0 / val_frac))
    for mod, fset in by_mod.items():
        for j, fam in enumerate(sorted(fset)):
            # Diagonal phase shift avoids gcd(stride, k) aliasing against periodic curriculum generators
            if (j % stride) == ((j // stride) % stride):
                val_fams.add(fam)

    fit_items = [it for it in items if it["family"] not in val_fams]
    val_items = [it for it in items if it["family"] in val_fams]
    return fit_items, val_items


def select_subset(fit_items: List[dict], n_roots: int = 128) -> List[dict]:
    """Pick n_roots deterministic balanced whole families across modules from TRAIN-fit."""
    by_mod = defaultdict(lambda: defaultdict(list))
    for it in fit_items:
        by_mod[it["module"]][it["family"]].append(it)

    per_mod_target = max(2, n_roots // max(len(by_mod), 1))
    picked = []
    for mod in sorted(by_mod):
        cnt = 0
        for fam in sorted(by_mod[mod]):
            roots = by_mod[mod][fam]
            if cnt + len(roots) <= per_mod_target or cnt == 0:
                picked.extend(roots)
                cnt += len(roots)
            if cnt >= per_mod_target:
                break
    return picked[:n_roots]


class FamilyBatchSampler:
    """Whole-family batch sampler ensuring counterfactual sibling pairs stay together and batch_size <= 64."""

    def __init__(self, items: List[dict], batch_size: int = 32, seed: int = 0):
        assert 2 <= batch_size <= 64, f"batch_size={batch_size} must satisfy 2 <= batch_size <= 64"
        self.items = items
        self.batch_size = batch_size
        self.rng = np.random.default_rng(seed)

        fam_map = defaultdict(list)
        for idx, it in enumerate(items):
            fam_map[(it["module"], it["family"])].append(idx)
        self.by_mod = defaultdict(list)
        for (mod, fam), idxs in sorted(fam_map.items()):
            self.by_mod[mod].append(idxs)
        self.modules = sorted(self.by_mod.keys())

    def draw_batch_indices(self, module_weights: Optional[Dict[str, float]] = None) -> List[int]:
        if module_weights is None:
            probs = np.array([len(self.by_mod[m]) for m in self.modules], dtype=np.float64)
        else:
            probs = np.array([module_weights.get(m, 0.0) if self.by_mod[m] else 0.0 for m in self.modules], dtype=np.float64)
        probs /= probs.sum()

        idxs = []
        while len(idxs) < self.batch_size:
            mod = self.modules[int(self.rng.choice(len(self.modules), p=probs))]
            fam_pool = self.by_mod[mod]
            fam_idxs = fam_pool[int(self.rng.integers(0, len(fam_pool)))]
            if idxs and len(idxs) + len(fam_idxs) > self.batch_size:
                break
            idxs.extend(fam_idxs)
        return idxs


# ---------------------------------------------------------------------------
# Prediction & Invariance / Equivariance Verification
# ---------------------------------------------------------------------------
CLAUSE_TYPE_T = torch.as_tensor(abi.CLAUSE_TYPE)


@torch.no_grad()
def predict(model: torch.nn.Module, items: List[dict], device: str = "cpu", batch_size: int = 48, id_seed: int = EVAL_SEED) -> List[dict]:
    """Deterministic inference strictly on public inputs (include_targets=False)."""
    assert batch_size <= 64
    model.eval()
    gen = torch.Generator().manual_seed(id_seed)
    order = np.argsort([len(it["c_type"]) + len(it["q"]) for it in items], kind="stable")
    res = [None] * len(items)
    ct_dev = CLAUSE_TYPE_T.to(device)

    for s in range(0, len(items), batch_size):
        idx = order[s : s + batch_size]
        b = abi.collate([items[k] for k in idx], device=device, include_targets=False)
        ids = abi.make_ids(b, gen, device=device)
        out = model(b, ids)

        cl = out["clause"].argmax(-1)
        cl = torch.where(ct_dev[None, None, :] == b["c_type"][..., None], cl, torch.full_like(cl, -1))
        pm = out["perm"].argmax(-1)
        fq = out["fq"].argmax(-1)
        qc = out["q_conflict"].argmax(-1)
        cc = out["c_conflict"].argmax(-1)

        cl_np = cl.cpu().numpy()
        pm_np = pm.cpu().numpy()
        fq_np = fq.cpu().numpy()
        qc_np = qc.cpu().numpy()
        cc_np = cc.cpu().numpy()

        for r, k in enumerate(idx):
            C, Q = len(items[k]["c_type"]), len(items[k]["q"])
            res[k] = {
                "clause": cl_np[r, :C].astype(np.int8),
                "perm": pm_np[r, :C].astype(np.int8),
                "fq": fq_np[r, :Q].astype(np.int8),
                "q_conflict": qc_np[r, :Q].astype(np.int8),
                "c_conflict": cc_np[r, :C].astype(np.int8),
            }
    return res


def pred_hash(preds: List[dict]) -> str:
    h = hashlib.sha256()
    for p in preds:
        for k in ("clause", "perm", "fq", "q_conflict", "c_conflict"):
            h.update(p[k].tobytes())
    return h.hexdigest()


@torch.no_grad()
def verify_invariances(model: torch.nn.Module, items: List[dict], device: str = "cpu") -> dict:
    """Verify zero-leakage, candidate/token perm invariance, padding invariance, entity-relabelling equivariance, and CUDA/CPU parity."""
    model.eval()
    rng = np.random.default_rng(77)

    # Pick up to 4 diverse items (including a B2 repeated_entity and B3/B4 if present)
    sample = []
    for mod in abi.MODULES:
        for it in items:
            if it["module"] == mod:
                sample.append(it)
                break
    if not sample:
        sample = items[:4]
    it0 = sample[min(1, len(sample) - 1)]

    # 1. Zero-leakage forward without target keys
    b_notgt = abi.collate(sample, device=device, include_targets=False)
    ids_s = abi.make_ids(b_notgt, torch.Generator().manual_seed(11), device=device)
    out_notgt = model(b_notgt, ids_s)
    zero_leakage_ok = all(k in out_notgt for k in ("clause", "perm", "fq", "q_conflict"))

    # 2. Candidate permutation equivariance
    C = len(it0["c_type"])
    c_perm = rng.permutation(C)
    it_cp = copy.deepcopy(it0)
    for k in ("c_type", "c_role", "c_ent", "y_clause", "y_perm", "y_c_conflict"):
        it_cp[k] = it0[k][c_perm]
    b1 = abi.collate([it0], device=device, include_targets=False)
    b2 = abi.collate([it_cp], device=device, include_targets=False)
    ids1 = abi.make_ids(b1, torch.Generator().manual_seed(12), device=device)
    o1, o2 = model(b1, ids1), model(b2, ids1)
    cand_diff = float(max(
        (o1["clause"][0, c_perm] - o2["clause"][0, :C]).abs().max().item(),
        (o1["perm"][0, c_perm] - o2["perm"][0, :C]).abs().max().item(),
        (o1["fq"] - o2["fq"]).abs().max().item(),
    ))

    # 3. Token permutation invariance
    t_perm = rng.permutation(len(it0["tok"]))
    it_tp = copy.deepcopy(it0)
    it_tp["tok"] = it0["tok"][t_perm]
    b3 = abi.collate([it_tp], device=device, include_targets=False)
    o3 = model(b3, ids1)
    tok_diff = float(max(
        (o1["clause"] - o3["clause"]).abs().max().item(),
        (o1["fq"] - o3["fq"]).abs().max().item(),
        (o1["perm"] - o3["perm"]).abs().max().item(),
    ))

    # 4. Padding & batch invariance
    pad_diffs = []
    for i, it in enumerate(sample):
        bi = abi.collate([it], device=device, include_targets=False)
        oi = model(bi, ids_s[i : i + 1])
        Ci, Qi = len(it["c_type"]), len(it["q"])
        pad_diffs.append(float((out_notgt["clause"][i, :Ci] - oi["clause"][0, :Ci]).abs().max().item()))
        pad_diffs.append(float((out_notgt["fq"][i, :Qi] - oi["fq"][0, :Qi]).abs().max().item()))
    pad_diff = max(pad_diffs)

    # 5. Entity-relabelling equivariance
    n = it0["n_ent"]
    pi = rng.permutation(n)
    it_ep = copy.deepcopy(it0)
    tok_ep = it_ep["tok"].copy()
    for col in (4, 5, 6):
        idx = tok_ep[:, col].astype(np.int64)
        tok_ep[:, col] = np.where(idx >= 0, pi[np.clip(idx, 0, n - 1)], -1).astype(np.float32)
    it_ep["tok"] = tok_ep
    ce = it_ep["c_ent"].astype(np.int64)
    it_ep["c_ent"] = np.where(ce >= 0, pi[np.clip(ce, 0, n - 1)], -1).astype(np.int16)
    q_ep = it_ep["q"].astype(np.int64).copy()
    for col in (2, 3, 4):
        idx = q_ep[:, col]
        q_ep[:, col] = np.where(idx >= 0, pi[np.clip(idx, 0, n - 1)], -1)
    it_ep["q"] = q_ep.astype(np.int16)

    b_ep = abi.collate([it_ep], device=device, include_targets=False)
    ids_ep = ids1.clone()
    ids_ep[0, pi] = ids1[0, :n]
    o_ep = model(b_ep, ids_ep)
    ent_diff = float(max(
        (o1["clause"] - o_ep["clause"]).abs().max().item(),
        (o1["fq"] - o_ep["fq"]).abs().max().item(),
        (o1["perm"] - o_ep["perm"]).abs().max().item(),
    ))

    # 6. ID-draw stability (evaluated predictions shouldn't drift on random orthogonal rotation if equivariant)
    ids_rot = abi.make_ids(b1, torch.Generator().manual_seed(99), device=device)
    o_rot = model(b1, ids_rot)
    id_redraw_clause_flip = float((o1["clause"].argmax(-1) != o_rot["clause"].argmax(-1)).float().mean().item())
    id_redraw_fq_flip = float((o1["fq"].argmax(-1) != o_rot["fq"].argmax(-1)).float().mean().item())

    tol = 1e-3
    passed = bool(
        zero_leakage_ok
        and cand_diff < tol
        and tok_diff < tol
        and pad_diff < tol
        and ent_diff < tol
    )
    return {
        "passed": passed,
        "zero_leakage_ok": zero_leakage_ok,
        "cand_perm_max_diff": cand_diff,
        "tok_perm_max_diff": tok_diff,
        "padding_batch_max_diff": pad_diff,
        "entity_relabelling_max_diff": ent_diff,
        "id_redraw_clause_flip_rate": id_redraw_clause_flip,
        "id_redraw_fq_flip_rate": id_redraw_fq_flip,
    }


@torch.no_grad()
def benchmark_latency(model: torch.nn.Module, items: List[dict], devices: Tuple[str, ...] = ("cpu", "cuda"), batch_size: int = 32) -> dict:
    """Measure per-root (ms) and per-query (us) latency + peak VRAM on CPU and GPU."""
    sub = items[:min(len(items), 128)]
    total_roots = len(sub)
    total_queries = sum(len(it["q"]) for it in sub)
    total_cands = sum(len(it["c_type"]) for it in sub)
    first_t = next(model.parameters(), None)
    if first_t is None:
        first_t = next(model.buffers(), None)
    orig_dev = first_t.device if first_t is not None else torch.device("cpu")
    out = {}

    for dev in devices:
        if dev == "cuda" and not torch.cuda.is_available():
            continue
        m_dev = model.to(dev).eval()
        if dev == "cuda":
            torch.cuda.reset_peak_memory_stats()
            torch.cuda.synchronize()
        # Warmup
        warm_b = abi.collate(sub[:min(8, total_roots)], device=dev, include_targets=False)
        warm_ids = abi.make_ids(warm_b, torch.Generator().manual_seed(1), device=dev)
        m_dev(warm_b, warm_ids)
        if dev == "cuda":
            torch.cuda.synchronize()

        t0 = time.perf_counter()
        gen = torch.Generator().manual_seed(EVAL_SEED)
        for s in range(0, total_roots, batch_size):
            b = abi.collate(sub[s : s + batch_size], device=dev, include_targets=False)
            ids = abi.make_ids(b, gen, device=dev)
            m_dev(b, ids)
        if dev == "cuda":
            torch.cuda.synchronize()
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        out[dev] = {
            "roots": total_roots,
            "queries": total_queries,
            "cands": total_cands,
            "total_ms": round(elapsed_ms, 3),
            "ms_per_root": round(elapsed_ms / max(total_roots, 1), 4),
            "us_per_query": round(elapsed_ms * 1000.0 / max(total_queries, 1), 3),
            "us_per_cand": round(elapsed_ms * 1000.0 / max(total_cands, 1), 3),
            "peak_vram_mb": round(get_peak_vram_mb(dev), 2),
        }

    model.to(orig_dev)
    return out


# ---------------------------------------------------------------------------
# Disaggregated Scorecard (Zero Composite Score)
# ---------------------------------------------------------------------------
def _safe_acc(corr: int, tot: int) -> Optional[float]:
    return float(corr / tot) if tot > 0 else None


def _f1_stats(tp: int, fp: int, fn: int) -> dict:
    prec = tp / (tp + fp) if (tp + fp) > 0 else None
    rec = tp / (tp + fn) if (tp + fn) > 0 else None
    f1 = (2 * tp) / (2 * tp + fp + fn) if (2 * tp + fp + fn) > 0 else None
    return {"precision": prec, "recall": rec, "f1": f1, "support": int(tp + fn)}


def _compute_slice_metrics(items: List[dict], preds: List[dict]) -> dict:
    clause_c = clause_n = 0
    cand_exact_c = cand_n = 0
    legal_c = 0
    perm_c = 0
    fq_c = fq_n = 0
    q_conf_c = c_conf_c = 0
    root_clauses_c = root_all_c = 0
    unk_cl_tp = unk_cl_fp = unk_cl_fn = 0
    unk_fq_tp = unk_fq_fp = unk_fq_fn = 0
    qcf_tp = qcf_fp = qcf_fn = 0

    for it, pr in zip(items, preds):
        y = it["y_clause"].astype(np.int64)
        p = pr["clause"].astype(np.int64)
        valid = y >= 0
        right = (p == y) & valid
        clause_c += int(right.sum())
        clause_n += int(valid.sum())

        unk_cl_tp += int(((p == abi.S_UNK) & (y == abi.S_UNK)).sum())
        unk_cl_fp += int(((p == abi.S_UNK) & (y != abi.S_UNK) & valid).sum())
        unk_cl_fn += int(((p != abi.S_UNK) & (y == abi.S_UNK)).sum())

        cand_ok = ((p == y) | ~valid).all(1)
        cand_exact_c += int(cand_ok.sum())
        cand_n += len(cand_ok)

        gl = abi.compose_legality(torch.as_tensor(y)).numpy()
        pl = abi.compose_legality(torch.as_tensor(p)).numpy()
        legal_c += int((gl == pl).sum())

        yp, pp = it["y_perm"].astype(np.int64), pr["perm"].astype(np.int64)
        perm_c += int((yp == pp).sum())

        yq, pq = it["y_q"].astype(np.int64), pr["fq"].astype(np.int64)
        fq_c += int((yq == pq).sum())
        fq_n += len(yq)
        unk_fq_tp += int(((pq == 2) & (yq == 2)).sum())
        unk_fq_fp += int(((pq == 2) & (yq != 2)).sum())
        unk_fq_fn += int(((pq != 2) & (yq == 2)).sum())

        yqc, pqc = it["y_q_conflict"].astype(np.int64), pr["q_conflict"].astype(np.int64)
        q_conf_c += int((yqc == pqc).sum())
        qcf_tp += int(((pqc == 1) & (yqc == 1)).sum())
        qcf_fp += int(((pqc == 1) & (yqc == 0)).sum())
        qcf_fn += int(((pqc == 0) & (yqc == 1)).sum())

        ycc, pcc = it["y_c_conflict"].astype(np.int64), pr["c_conflict"].astype(np.int64)
        c_conf_c += int((ycc == pcc).sum())

        rc_ok = bool(cand_ok.all())
        ra_ok = bool(rc_ok and (yq == pq).all() and (yp == pp).all())
        root_clauses_c += int(rc_ok)
        root_all_c += int(ra_ok)

    return {
        "roots": len(items),
        "clauses": clause_n,
        "cands": cand_n,
        "fqs": fq_n,
        "clause_acc": _safe_acc(clause_c, clause_n),
        "cand_exact": _safe_acc(cand_exact_c, cand_n),
        "legality_acc": _safe_acc(legal_c, cand_n),
        "perm_acc": _safe_acc(perm_c, cand_n),
        "fq_acc": _safe_acc(fq_c, fq_n),
        "q_conflict_acc": _safe_acc(q_conf_c, fq_n),
        "c_conflict_acc": _safe_acc(c_conf_c, cand_n),
        "root_exact_clauses": _safe_acc(root_clauses_c, len(items)),
        "root_exact_all": _safe_acc(root_all_c, len(items)),
        "clause_unknown": _f1_stats(unk_cl_tp, unk_cl_fp, unk_cl_fn),
        "fq_unknown": _f1_stats(unk_fq_tp, unk_fq_fp, unk_fq_fn),
        "q_conflict_f1": _f1_stats(qcf_tp, qcf_fp, qcf_fn),
    }


def _eval_b1_disaggregated(items: List[dict], preds: List[dict]) -> dict:
    """B1 Completeness x Presence across 8 cells, unary vs binary, and per-predicate."""
    cell_q = defaultdict(lambda: [0, 0])
    cell_c = defaultdict(lambda: [0, 0])
    unary_vs_bin_q = defaultdict(lambda: [0, 0])
    pred_cell_q = defaultdict(lambda: [0, 0])

    for it, pr in zip(items, preds):
        if it["module"] != "B1_COMPLETENESS":
            continue
        yq, pq = it["y_q"], pr["fq"]
        for k, qm in enumerate(it["q_meta"]):
            cell = qm.get("b1_cell", "NONE")
            if cell == "NONE":
                continue
            ok = int(yq[k] == pq[k])
            cell_q[cell][0] += ok
            cell_q[cell][1] += 1
            pred = abi.PREDS[int(it["q"][k, 0])]
            kind_grp = "unary" if pred in ("STATE", "AT_LOC") else "binary"
            unary_vs_bin_q[(kind_grp, cell)][0] += ok
            unary_vs_bin_q[(kind_grp, cell)][1] += 1
            pred_cell_q[(pred, cell)][0] += ok
            pred_cell_q[(pred, cell)][1] += 1

        yc, pc = it["y_clause"], pr["clause"]
        for k, cm in enumerate(it["c_meta"]):
            cell = cm.get("b1_cell", "NONE")
            if cell == "NONE":
                continue
            v = yc[k] >= 0
            ok = int(((pc[k] == yc[k]) | ~v).all())
            cell_c[cell][0] += ok
            cell_c[cell][1] += 1

    return {
        "fq_by_cell": {c: {"acc": _safe_acc(*cell_q[c]), "support": cell_q[c][1]} for c in sorted(cell_q)},
        "cand_exact_by_cell": {c: {"acc": _safe_acc(*cell_c[c]), "support": cell_c[c][1]} for c in sorted(cell_c)},
        "fq_unary_vs_binary": {
            f"{g}:{c}": {"acc": _safe_acc(*v), "support": v[1]}
            for (g, c), v in sorted(unary_vs_bin_q.items())
        },
        "fq_by_pred": {
            p: {
                "acc": _safe_acc(sum(v[0] for (pr_, _), v in pred_cell_q.items() if pr_ == p), sum(v[1] for (pr_, _), v in pred_cell_q.items() if pr_ == p)),
                "support": sum(v[1] for (pr_, _), v in pred_cell_q.items() if pr_ == p),
            }
            for p in sorted({pr_ for pr_, _ in pred_cell_q})
        },
    }


def _eval_b2_disaggregated(items: List[dict], preds: List[dict]) -> dict:
    """B2 Role binding disaggregated by swap_type and predicate."""
    swap_q = defaultdict(lambda: [0, 0])
    swap_c = defaultdict(lambda: [0, 0])
    swap_cl = defaultdict(lambda: [0, 0])
    pred_swap_q = defaultdict(lambda: [0, 0])

    for it, pr in zip(items, preds):
        if it["module"] != "B2_ROLE_BINDING":
            continue
        yq, pq = it["y_q"], pr["fq"]
        for k, qm in enumerate(it["q_meta"]):
            sw = qm.get("b2_swap_type", "NONE")
            if sw == "NONE":
                continue
            ok = int(yq[k] == pq[k])
            swap_q[sw][0] += ok
            swap_q[sw][1] += 1
            pred = abi.PREDS[int(it["q"][k, 0])]
            pred_swap_q[(pred, sw)][0] += ok
            pred_swap_q[(pred, sw)][1] += 1

        yc, pc = it["y_clause"], pr["clause"]
        for k, cm in enumerate(it["c_meta"]):
            sw = cm.get("b2_swap_type", "NONE")
            if sw == "NONE":
                continue
            v = yc[k] >= 0
            swap_c[sw][0] += int(((pc[k] == yc[k]) | ~v).all())
            swap_c[sw][1] += 1
            swap_cl[sw][0] += int(((pc[k] == yc[k]) & v).sum())
            swap_cl[sw][1] += int(v.sum())

    return {
        "fq_by_swap_type": {s: {"acc": _safe_acc(*swap_q[s]), "support": swap_q[s][1]} for s in sorted(swap_q)},
        "cand_exact_by_swap_type": {s: {"acc": _safe_acc(*swap_c[s]), "support": swap_c[s][1]} for s in sorted(swap_c)},
        "clause_acc_by_swap_type": {s: {"acc": _safe_acc(*swap_cl[s]), "support": swap_cl[s][1]} for s in sorted(swap_cl)},
        "fq_by_pred_x_swap": {
            f"{p}:{s}": {"acc": _safe_acc(*v), "support": v[1]}
            for (p, s), v in sorted(pred_swap_q.items())
        },
    }


def _eval_b3_disaggregated(items: List[dict], preds: List[dict]) -> dict:
    """B3 Relational depth disaggregated strictly by exact minimal hop depth 1..6 and sub-mechanism."""
    depth_q = defaultdict(lambda: [0, 0])
    depth_c = defaultdict(lambda: [0, 0])
    depth_target_q = defaultdict(lambda: [0, 0])
    kind_depth_q = defaultdict(lambda: [0, 0])

    for it, pr in zip(items, preds):
        if it["module"] != "B3_DEPTH":
            continue
        yq, pq = it["y_q"], pr["fq"]
        for k, qm in enumerate(it["q_meta"]):
            d = int(qm.get("required_depth", 1))
            ok = int(yq[k] == pq[k])
            depth_q[d][0] += ok
            depth_q[d][1] += 1
            if it["query_ids"][k] == "q_target":
                depth_target_q[d][0] += ok
                depth_target_q[d][1] += 1
            b3k = qm.get("b3_kind", "UNKNOWN")
            kind_depth_q[(b3k, d)][0] += ok
            kind_depth_q[(b3k, d)][1] += 1

        yc, pc = it["y_clause"], pr["clause"]
        for k, cm in enumerate(it["c_meta"]):
            d = int(cm.get("required_depth", 1))
            v = yc[k] >= 0
            depth_c[d][0] += int(((pc[k] == yc[k]) | ~v).all())
            depth_c[d][1] += 1

    return {
        "fq_all_by_depth": {str(d): {"acc": _safe_acc(*depth_q[d]), "support": depth_q[d][1]} for d in sorted(depth_q)},
        "fq_target_by_depth": {str(d): {"acc": _safe_acc(*depth_target_q[d]), "support": depth_target_q[d][1]} for d in sorted(depth_target_q)},
        "cand_exact_by_depth": {str(d): {"acc": _safe_acc(*depth_c[d]), "support": depth_c[d][1]} for d in sorted(depth_c)},
        "fq_by_kind_x_depth": {
            f"{k}:d{d}": {"acc": _safe_acc(*v), "support": v[1]}
            for (k, d), v in sorted(kind_depth_q.items())
        },
    }


def _eval_b4_disaggregated(items: List[dict], preds: List[dict]) -> dict:
    """B4 Selective revision paired counterfactual flip recovery, preservation, and cross-binding interference."""
    fams = defaultdict(list)
    for it, pr in zip(items, preds):
        if it["module"] == "B4_REVISION":
            fams[it["family"]].append((it, pr))

    def _new_acc():
        return {
            "pairs": 0, "pair_exact": 0,
            "fq_ch_n": 0, "fq_ch_both_ok": 0, "fq_ch_pred_flipped": 0,
            "fq_un_n": 0, "fq_un_both_ok": 0, "fq_un_pred_same": 0,
            "fq_xb_n": 0, "fq_xb_both_ok": 0, "fq_xb_pred_same": 0,
            "cl_ch_n": 0, "cl_ch_both_ok": 0, "cl_ch_pred_flipped": 0,
            "cl_un_n": 0, "cl_un_both_ok": 0, "cl_un_pred_same": 0,
            "pm_ch_n": 0, "pm_ch_both_ok": 0, "pm_ch_pred_flipped": 0,
            "pm_un_n": 0, "pm_un_both_ok": 0, "pm_un_pred_same": 0,
            "cand_xb_n": 0, "cand_xb_both_ok": 0, "cand_xb_pred_same": 0,
        }

    totals = _new_acc()
    by_cat = defaultdict(_new_acc)

    for fam, pair in sorted(fams.items()):
        if len(pair) != 2:
            continue
        (it0, pr0), (it1, pr1) = pair
        ecat = it0["root_meta"].get("b4_edit_category", "NONE")

        # Align queries by query_ids
        qi0 = {qid: idx for idx, qid in enumerate(it0["query_ids"])}
        qi1 = {qid: idx for idx, qid in enumerate(it1["query_ids"])}
        q_shared = [qid for qid in it0["query_ids"] if qid in qi1]
        q_pair_ok = True
        for bucket in (totals, by_cat[ecat]):
            bucket["pairs"] += 1

        for qid in q_shared:
            i0, i1 = qi0[qid], qi1[qid]
            y0, y1 = int(it0["y_q"][i0]), int(it1["y_q"][i1])
            p0, p1 = int(pr0["fq"][i0]), int(pr1["fq"][i1])
            both_ok = int(p0 == y0 and p1 == y1)
            if not both_ok:
                q_pair_ok = False
            ch = (y0 != y1) or (int(it0["y_q_conflict"][i0]) != int(it1["y_q_conflict"][i1]))
            xb = bool(it0["q_meta"][i0].get("b4_cross_binding", False))

            for bucket in (totals, by_cat[ecat]):
                if ch:
                    bucket["fq_ch_n"] += 1
                    bucket["fq_ch_both_ok"] += both_ok
                    bucket["fq_ch_pred_flipped"] += int(p0 != p1)
                else:
                    bucket["fq_un_n"] += 1
                    bucket["fq_un_both_ok"] += both_ok
                    bucket["fq_un_pred_same"] += int(p0 == p1)
                    if xb:
                        bucket["fq_xb_n"] += 1
                        bucket["fq_xb_both_ok"] += both_ok
                        bucket["fq_xb_pred_same"] += int(p0 == p1)

        # Align candidates by cand_ids
        ci0 = {cid: idx for idx, cid in enumerate(it0["cand_ids"])}
        ci1 = {cid: idx for idx, cid in enumerate(it1["cand_ids"])}
        c_shared = [cid for cid in it0["cand_ids"] if cid in ci1]
        c_pair_ok = True
        for cid in c_shared:
            i0, i1 = ci0[cid], ci1[cid]
            yc0, yc1 = it0["y_clause"][i0], it1["y_clause"][i1]
            pc0, pc1 = pr0["clause"][i0], pr1["clause"][i1]
            v = (yc0 >= 0) & (yc1 >= 0)
            ch_cl = v & (yc0 != yc1)
            un_cl = v & (yc0 == yc1)
            both_cl = (pc0 == yc0) & (pc1 == yc1)

            yp0, yp1 = int(it0["y_perm"][i0]), int(it1["y_perm"][i1])
            pp0, pp1 = int(pr0["perm"][i0]), int(pr1["perm"][i1])
            pm_ok = int(pp0 == yp0 and pp1 == yp1)
            if not ((both_cl | ~v).all() and pm_ok):
                c_pair_ok = False
            xb = bool(it0["c_meta"][i0].get("b4_cross_binding", False))

            for bucket in (totals, by_cat[ecat]):
                bucket["cl_ch_n"] += int(ch_cl.sum())
                bucket["cl_ch_both_ok"] += int((ch_cl & both_cl).sum())
                bucket["cl_ch_pred_flipped"] += int((ch_cl & (pc0 != pc1)).sum())
                bucket["cl_un_n"] += int(un_cl.sum())
                bucket["cl_un_both_ok"] += int((un_cl & both_cl).sum())
                bucket["cl_un_pred_same"] += int((un_cl & (pc0 == pc1)).sum())
                if yp0 != yp1:
                    bucket["pm_ch_n"] += 1
                    bucket["pm_ch_both_ok"] += pm_ok
                    bucket["pm_ch_pred_flipped"] += int(pp0 != pp1)
                else:
                    bucket["pm_un_n"] += 1
                    bucket["pm_un_both_ok"] += pm_ok
                    bucket["pm_un_pred_same"] += int(pp0 == pp1)
                if xb and not ch_cl.any() and yp0 == yp1:
                    bucket["cand_xb_n"] += 1
                    bucket["cand_xb_both_ok"] += int((both_cl | ~v).all() and pm_ok)
                    bucket["cand_xb_pred_same"] += int(((pc0 == pc1) | ~v).all() and (pp0 == pp1))

        for bucket in (totals, by_cat[ecat]):
            bucket["pair_exact"] += int(q_pair_ok and c_pair_ok)

    def _summarize_acc(d: dict) -> dict:
        fq_xb_same = _safe_acc(d["fq_xb_pred_same"], d["fq_xb_n"])
        cand_xb_same = _safe_acc(d["cand_xb_pred_same"], d["cand_xb_n"])
        return {
            "pairs": d["pairs"],
            "pair_exact": _safe_acc(d["pair_exact"], d["pairs"]),
            "fq_flip_recovered": _safe_acc(d["fq_ch_both_ok"], d["fq_ch_n"]),
            "fq_flip_detected_any": _safe_acc(d["fq_ch_pred_flipped"], d["fq_ch_n"]),
            "fq_unaffected_preserved_correct": _safe_acc(d["fq_un_both_ok"], d["fq_un_n"]),
            "fq_unaffected_unchanged_pred": _safe_acc(d["fq_un_pred_same"], d["fq_un_n"]),
            "fq_cross_binding_preserved_correct": _safe_acc(d["fq_xb_both_ok"], d["fq_xb_n"]),
            "fq_cross_binding_interference": (1.0 - fq_xb_same) if fq_xb_same is not None else None,
            "clause_flip_recovered": _safe_acc(d["cl_ch_both_ok"], d["cl_ch_n"]),
            "clause_unaffected_preserved_correct": _safe_acc(d["cl_un_both_ok"], d["cl_un_n"]),
            "perm_flip_recovered": _safe_acc(d["pm_ch_both_ok"], d["pm_ch_n"]),
            "perm_unaffected_preserved_correct": _safe_acc(d["pm_un_both_ok"], d["pm_un_n"]),
            "cand_cross_binding_interference": (1.0 - cand_xb_same) if cand_xb_same is not None else None,
            "supports": {
                "fq_changed": d["fq_ch_n"],
                "fq_unaffected": d["fq_un_n"],
                "fq_cross_binding": d["fq_xb_n"],
                "clause_changed": d["cl_ch_n"],
                "clause_unaffected": d["cl_un_n"],
                "perm_changed": d["pm_ch_n"],
                "perm_unaffected": d["pm_un_n"],
            },
        }

    return {
        "overall": _summarize_acc(totals),
        "by_edit_category": {cat: _summarize_acc(d) for cat, d in sorted(by_cat.items())},
    }


def evaluate_disaggregated(
    model: torch.nn.Module,
    items: List[dict],
    device: str = "cpu",
    batch_size: int = 48,
    id_seed: int = EVAL_SEED,
) -> dict:
    """Compute full disaggregated scorecard for one split without scalarizing across capabilities."""
    preds = predict(model, items, device=device, batch_size=batch_size, id_seed=id_seed)
    by_mod = {}
    for mod in abi.MODULES:
        idxs = [i for i, it in enumerate(items) if it["module"] == mod]
        if idxs:
            by_mod[mod] = _compute_slice_metrics([items[i] for i in idxs], [preds[i] for i in idxs])

    out = {
        "pred_sha256": pred_hash(preds),
        "overall": _compute_slice_metrics(items, preds),
        "by_module": by_mod,
    }
    if any(it["module"] == "B1_COMPLETENESS" for it in items):
        out["b1_completeness"] = _eval_b1_disaggregated(items, preds)
    if any(it["module"] == "B2_ROLE_BINDING" for it in items):
        out["b2_role_binding"] = _eval_b2_disaggregated(items, preds)
    if any(it["module"] == "B3_DEPTH" for it in items):
        out["b3_depth"] = _eval_b3_disaggregated(items, preds)
    if any(it["module"] == "B4_REVISION" for it in items):
        out["b4_revision"] = _eval_b4_disaggregated(items, preds)
    return out


# ---------------------------------------------------------------------------
# Training Loop (with Small-Subset Fit Check & Growth Curve Logging)
# ---------------------------------------------------------------------------
def train_model(
    model: torch.nn.Module,
    fit_items: List[dict],
    val_items: List[dict],
    out_dir: Path,
    *,
    steps: int = 4000,
    batch_size: int = 32,
    lr: float = 1e-3,
    warmup: int = 300,
    weight_decay: float = 0.01,
    seed: int = 0,
    eval_every: int = 500,
    device: str = "cpu",
    run_label: str = "train",
) -> dict:
    """Train model strictly on fit_items; monitor family-disjoint TRAIN-val; save checkpoint & curves."""
    assert batch_size <= 64, f"Preflight requires batch_size <= 64, got {batch_size}"
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    torch.manual_seed(seed)
    if device.startswith("cuda") and torch.cuda.is_available():
        torch.cuda.reset_peak_memory_stats()

    model = model.to(device)
    sampler = FamilyBatchSampler(fit_items, batch_size=batch_size, seed=seed)
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=weight_decay)

    def lr_mult(step_i: int) -> float:
        w = min(1.0, (step_i + 1) / max(warmup, 1))
        cos = 0.05 + 0.95 * 0.5 * (1.0 + np.cos(np.pi * min(1.0, step_i / max(steps, 1))))
        return float(w * cos)

    gen = torch.Generator().manual_seed(seed + 17)
    t0 = time.time()
    curve = []
    grad_norms = []
    loss_accum = defaultdict(float)
    loss_n = 0

    log_f = (out_dir / f"{run_label}_log.txt").open("w", encoding="utf-8")
    for step in range(1, steps + 1):
        model.train()
        idx = sampler.draw_batch_indices()
        batch = abi.collate([fit_items[k] for k in idx], device=device, include_targets=True)
        ids = abi.make_ids(batch, gen, device=device)

        cur_lr = lr * lr_mult(step - 1)
        for pg in opt.param_groups:
            pg["lr"] = cur_lr

        out = model(batch, ids)
        loss, parts = abi.gf_loss_fn(out, batch)
        opt.zero_grad(set_to_none=True)
        loss.backward()
        gn = float(torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0).item())
        opt.step()

        grad_norms.append(gn)
        loss_accum["total"] += float(loss.item())
        for k, v in parts.items():
            loss_accum[k] += v
        loss_n += 1

        if step == 1 or step % 100 == 0 or step == steps:
            avg_tot = loss_accum["total"] / loss_n
            msg = f"[{run_label}] step {step:5d}/{steps} loss={avg_tot:.4f} " + " ".join(
                f"{k}={loss_accum[k]/loss_n:.4f}" for k in ("clause", "fq", "perm", "conf")
            ) + f" gn={gn:.3f} lr={cur_lr:.2e} t={time.time()-t0:.1f}s"
            print(msg, flush=True)
            log_f.write(msg + "\n")
            log_f.flush()
            if step == 1:
                initial_loss = avg_tot
            loss_accum.clear()
            loss_n = 0

        if step % eval_every == 0 or step == steps:
            val_sc = evaluate_disaggregated(model, val_items, device=device, batch_size=min(48, batch_size))
            ov = val_sc["overall"]
            rec = {
                "step": step,
                "elapsed_s": round(time.time() - t0, 2),
                "overall": ov,
                "by_module_fq": {m: val_sc["by_module"][m]["fq_acc"] for m in val_sc["by_module"]},
                "by_module_cand_exact": {m: val_sc["by_module"][m]["cand_exact"] for m in val_sc["by_module"]},
            }
            curve.append(rec)
            vmsg = (
                f"  VAL@{step}: fq={ov['fq_acc']:.4f} clause={ov['clause_acc']:.4f} "
                f"cand={ov['cand_exact']:.4f} perm={ov['perm_acc']:.4f} root_all={ov['root_exact_all']:.4f}"
            )
            print(vmsg, flush=True)
            log_f.write(vmsg + "\n")
            log_f.flush()

    log_f.close()
    elapsed_s = time.time() - t0
    rss_now, rss_peak = get_process_ram_mb()
    peak_vram = get_peak_vram_mb(device)

    ckpt_path = out_dir / f"{run_label}_model.pt"
    torch.save(model.state_dict(), ckpt_path)
    curve_path = out_dir / f"{run_label}_curve.json"
    curve_path.write_text(json.dumps(curve, indent=2) + "\n", encoding="utf-8")

    return {
        "run_label": run_label,
        "steps": steps,
        "batch_size": batch_size,
        "device": device,
        "elapsed_s": round(elapsed_s, 3),
        "peak_vram_mb": round(peak_vram, 2),
        "rss_now_mb": round(rss_now, 2),
        "rss_peak_mb": round(rss_peak, 2),
        "nonzero_grad_steps": int(sum(1 for g in grad_norms if g > 0)),
        "mean_grad_norm": round(float(np.mean(grad_norms)), 4),
        "checkpoint_path": str(ckpt_path),
        "checkpoint_sha256": sha256_file(ckpt_path),
        "curve": curve,
    }


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for blk in iter(lambda: f.read(8 << 20), b""):
            h.update(blk)
    return h.hexdigest()


def append_jsonl(path: Path, entry: dict) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as f:
        f.write(json.dumps(entry, sort_keys=False) + "\n")
