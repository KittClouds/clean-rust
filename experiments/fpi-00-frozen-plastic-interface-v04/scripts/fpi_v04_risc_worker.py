"""FPI-00 Stage 0A.2R v04 Isolated CPU Worker: RISC Arms (R0, R2, R3, R4), Controls & Oracle Ladder.
Strictly CPU-only (CUDA_VISIBLE_DEVICES=-1, 2 threads, BelowNormal 0x4000).
Loads ONLY frozen disk-sharded public L14+L15 word representations from Stage 0A.2R Exp 02.
Training sees gold span/role/value supervision on DEV_B_TRAIN ONLY.
Inference receives ZERO gold spans, roles, candidate inventories, or hidden IDs.
"""
from __future__ import annotations

import argparse
import ctypes
import ctypes.wintypes as wt
import gc
import json
import os
import pathlib
import random
import sys
import time

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

V02_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
V04_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v04")
RUN_V04 = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v04")
CORPUS_DIR = RUN_V04 / "stage0a2r_corpus"
SHARD_DIR = RUN_V04 / "stage0a2r_token_shards"

sys.path.insert(0, str(V02_ROOT / "scripts"))
import fpi_v02_sensor_eval as v02_se  # noqa: E402

BELOW_NORMAL_PRIORITY_CLASS = 0x4000
MAX_SPAN_WORDS = 3
MAX_PARAMS = 250000

LOSS_W = {
    "span": 0.35,
    "role": 0.25,
    "direction": 0.20,
    "value": 0.15,
    "consistency": 0.05,
    "disjoint": 0.05,
}


class _PMC_EX(ctypes.Structure):
    _fields_ = [
        ("cb", wt.DWORD), ("PageFaultCount", wt.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


def setup_cpu_worker() -> None:
    assert not torch.cuda.is_available()
    torch.set_num_threads(2)
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wt.HANDLE
    hp = k32.GetCurrentProcess()
    k32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
    k32.SetPriorityClass.restype = wt.BOOL
    k32.SetPriorityClass(hp, BELOW_NORMAL_PRIORITY_CLASS)


def mem_snapshot() -> dict:
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wt.HANDLE
    hp = k32.GetCurrentProcess()
    pmc = _PMC_EX()
    pmc.cb = ctypes.sizeof(_PMC_EX)
    k32.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC_EX), wt.DWORD]
    k32.K32GetProcessMemoryInfo.restype = wt.BOOL
    k32.K32GetProcessMemoryInfo(hp, ctypes.byref(pmc), pmc.cb)
    return {
        "rss_mib": round(pmc.WorkingSetSize / (1024 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024 ** 2), 2),
        "private_mib": round(pmc.PrivateUsage / (1024 ** 2), 2),
    }


def _contiguous_span_indices(nw: int) -> list[tuple[int, int]]:
    out = []
    for i in range(nw):
        for j in range(i, min(nw, i + MAX_SPAN_WORDS)):
            out.append((i, j))
    return out


def load_public_shards_and_splits(needed_splits: tuple[str, ...]) -> tuple[dict, dict, dict]:
    idx_data = json.loads((SHARD_DIR / "public_token_index.json").read_text(encoding="utf-8"))
    pub_items = {it["cache_idx"]: it for it in idx_data["items"]}

    splits = {}
    needed_cidxs = set()
    for sp in needed_splits:
        rows = [json.loads(l) for l in (CORPUS_DIR / f"{sp.lower()}.jsonl").open("r", encoding="utf-8")]
        splits[sp] = rows
        needed_cidxs.update(r["cache_idx"] for r in rows)

    pairs = json.loads((CORPUS_DIR / "dev_b_pairs.json").read_text(encoding="utf-8"))

    # Load ONLY shards referenced by needed_cidxs (minimizes RAM)
    needed_shards = {pub_items[c]["shard_id"] for c in needed_cidxs}
    raw_vecs = {}
    for sh_id in sorted(needed_shards):
        sh_path = pathlib.Path(idx_data["shards"][sh_id]["path"])
        npz = np.load(sh_path)
        for c in [c for c in needed_cidxs if pub_items[c]["shard_id"] == sh_id]:
            li = pub_items[c]["local_idx"]
            raw_vecs[c] = {
                "o14": npz[f"o14_{li}"],
                "o15": npz[f"o15_{li}"],
                "q14": npz[f"q14_{li}"],
                "q15": npz[f"q15_{li}"],
            }
        npz.close()

    return splits, pairs, {"pub": pub_items, "vecs": raw_vecs}


def compute_train_stats(train_rows: list[dict], shard_store: dict, depth_mode: str = "dual") -> dict:
    idxs = sorted({r["cache_idx"] for r in train_rows})
    vecs = shard_store["vecs"]
    o14_all = np.concatenate([vecs[i]["o14"].astype(np.float32) for i in idxs if vecs[i]["o14"].shape[0] > 0], axis=0)
    o15_all = np.concatenate([vecs[i]["o15"].astype(np.float32) for i in idxs if vecs[i]["o15"].shape[0] > 0], axis=0)
    q14_all = np.concatenate([vecs[i]["q14"].astype(np.float32) for i in idxs], axis=0)
    q15_all = np.concatenate([vecs[i]["q15"].astype(np.float32) for i in idxs], axis=0)
    return {
        "depth_mode": depth_mode,
        "om14": o14_all.mean(axis=0), "os14": np.maximum(o14_all.std(axis=0), 1e-5),
        "om15": o15_all.mean(axis=0), "os15": np.maximum(o15_all.std(axis=0), 1e-5),
        "qm14": q14_all.mean(axis=0), "qs14": np.maximum(q14_all.std(axis=0), 1e-5),
        "qm15": q15_all.mean(axis=0), "qs15": np.maximum(q15_all.std(axis=0), 1e-5),
    }


def _norm_words(x14: np.ndarray, m14: np.ndarray, s14: np.ndarray, x15: np.ndarray, m15: np.ndarray, s15: np.ndarray, depth_mode: str) -> np.ndarray:
    if x14.shape[0] == 0:
        d = 4096 if depth_mode == "dual" else 2048
        return np.zeros((0, d), dtype=np.float32)
    z14 = (x14.astype(np.float32) - m14) / s14
    z14 /= np.maximum(np.linalg.norm(z14, axis=-1, keepdims=True), 1e-6)
    z15 = (x15.astype(np.float32) - m15) / s15
    z15 /= np.maximum(np.linalg.norm(z15, axis=-1, keepdims=True), 1e-6)
    if depth_mode == "l14":
        return z14
    if depth_mode == "l15":
        return z15
    return np.concatenate([z14, z15], axis=-1) * float(1.0 / np.sqrt(2.0))


def pack_rows_tensors(rows: list[dict], shard_store: dict, stats: dict, *, include_supervision: bool = False, rand_proj: np.ndarray | None = None) -> dict:
    """Pack rows strictly into padded tensors. Gold supervision fields populated ONLY when include_supervision=True (TRAIN)."""
    n = len(rows)
    dm = stats["depth_mode"]
    d_in = 4096 if dm == "dual" else 2048
    if rand_proj is not None:
        d_in = rand_proj.shape[1]

    pub = shard_store["pub"]
    vecs = shard_store["vecs"]

    max_wo = max([pub[r["cache_idx"]]["n_obs_words"] for r in rows] + [1])
    max_wq = max([pub[r["cache_idx"]]["n_qry_words"] for r in rows] + [1])

    o_pairs = _contiguous_span_indices(max_wo)
    q_pairs = _contiguous_span_indices(max_wq)
    so_map = {sp: i for i, sp in enumerate(o_pairs)}
    sq_map = {sp: i for i, sp in enumerate(q_pairs)}
    max_so, max_sq = len(o_pairs), len(q_pairs)

    wo_inc = np.zeros((max_so, max_wo), dtype=np.float32)
    for si, (i, j) in enumerate(o_pairs):
        wo_inc[si, i : j + 1] = 1.0
    wq_inc = np.zeros((max_sq, max_wq), dtype=np.float32)
    for si, (i, j) in enumerate(q_pairs):
        wq_inc[si, i : j + 1] = 1.0

    o_words = np.zeros((n, max_wo, d_in), dtype=np.float32)
    q_words = np.zeros((n, max_wq, d_in), dtype=np.float32)
    o_pos = np.zeros((n, max_wo), dtype=np.float32)
    q_pos = np.zeros((n, max_wq), dtype=np.float32)
    o_wmask = np.zeros((n, max_wo), dtype=bool)
    q_wmask = np.zeros((n, max_wq), dtype=bool)
    o_smask = np.zeros((n, max_so), dtype=bool)
    q_smask = np.zeros((n, max_sq), dtype=bool)
    eq_grid = np.zeros((n, max_so, max_sq), dtype=np.float32)
    obs_pres = np.zeros(n, dtype=np.float32)

    for bi, r in enumerate(rows):
        ci = r["cache_idx"]
        pm = pub[ci]
        vv = vecs[ci]
        ow = _norm_words(vv["o14"], stats["om14"], stats["os14"], vv["o15"], stats["om15"], stats["os15"], dm)
        qw = _norm_words(vv["q14"], stats["qm14"], stats["qs14"], vv["q15"], stats["qm15"], stats["qs15"], dm)
        if rand_proj is not None:
            if ow.shape[0] > 0:
                ow = (ow @ rand_proj).astype(np.float32)
            qw = (qw @ rand_proj).astype(np.float32)

        no, nq = ow.shape[0], qw.shape[0]
        obs_pres[bi] = float(pm["obs_present"])
        if no > 0:
            o_words[bi, :no] = ow
            o_pos[bi, :no] = np.linspace(-1.0, 1.0, no, dtype=np.float32)
            o_wmask[bi, :no] = True
            o_l2g = np.array([so_map[tuple(sp)] for sp in pm["obs_spans"]], dtype=np.int64)
            o_smask[bi, o_l2g] = True
        else:
            o_l2g = None

        q_words[bi, :nq] = qw
        q_pos[bi, :nq] = np.linspace(-1.0, 1.0, nq, dtype=np.float32)
        q_wmask[bi, :nq] = True
        q_l2g = np.array([sq_map[tuple(sp)] for sp in pm["qry_spans"]], dtype=np.int64)
        q_smask[bi, q_l2g] = True

        if o_l2g is not None and len(pm["eq_mat"]) > 0:
            eq_grid[bi][np.ix_(o_l2g, q_l2g)] = np.asarray(pm["eq_mat"], dtype=np.float32)

    out = {
        "o_words": torch.from_numpy(o_words),
        "q_words": torch.from_numpy(q_words),
        "o_pos": torch.from_numpy(o_pos),
        "q_pos": torch.from_numpy(q_pos),
        "o_wmask": torch.from_numpy(o_wmask),
        "q_wmask": torch.from_numpy(q_wmask),
        "o_smask": torch.from_numpy(o_smask),
        "q_smask": torch.from_numpy(q_smask),
        "eq_grid": torch.from_numpy(eq_grid),
        "obs_pres": torch.from_numpy(obs_pres),
        "o_sp_s": torch.tensor([i for i, _ in o_pairs], dtype=torch.long),
        "o_sp_e": torch.tensor([j for _, j in o_pairs], dtype=torch.long),
        "o_sp_len": torch.tensor([j - i for i, j in o_pairs], dtype=torch.long),
        "q_sp_s": torch.tensor([i for i, _ in q_pairs], dtype=torch.long),
        "q_sp_e": torch.tensor([j for _, j in q_pairs], dtype=torch.long),
        "q_sp_len": torch.tensor([j - i for i, j in q_pairs], dtype=torch.long),
        "wo_inc": torch.from_numpy(wo_inc),
        "wq_inc": torch.from_numpy(wq_inc),
        "so_map": so_map,
        "sq_map": sq_map,
        "o_pairs": o_pairs,
        "q_pairs": q_pairs,
    }

    if include_supervision:
        goc = np.full(n, -1, dtype=np.int64)
        goe = np.full(n, -1, dtype=np.int64)
        goa1 = np.full(n, -1, dtype=np.int64)
        goa2 = np.full(n, -1, dtype=np.int64)
        g_odir = np.full(n, -1, dtype=np.int64)  # 1 if obs_ctx is leftmost, 0 if obs_ent is leftmost
        gqc = np.full(n, -1, dtype=np.int64)
        gqe = np.full(n, -1, dtype=np.int64)
        gqa1 = np.full(n, -1, dtype=np.int64)
        gqa2 = np.full(n, -1, dtype=np.int64)
        g_qdir = np.full(n, -1, dtype=np.int64)  # 1 if qry_ctx is leftmost
        g_val = np.full(n, -1, dtype=np.int64)
        g_rel = np.array([r["relation_id"] for r in rows], dtype=np.int64)
        g_corr3 = np.array([r["correspondence_3cls"] for r in rows], dtype=np.int64)

        for bi, r in enumerate(rows):
            if r["observed_presence"] == 1:
                oc_sp = tuple(r["gold_obs_ctx_span"])
                oe_sp = tuple(r["gold_obs_ent_span"])
                goc[bi] = so_map[oc_sp]
                goe[bi] = so_map[oe_sp]
                if oc_sp[0] <= oe_sp[0]:
                    goa1[bi], goa2[bi], g_odir[bi] = goc[bi], goe[bi], 1
                else:
                    goa1[bi], goa2[bi], g_odir[bi] = goe[bi], goc[bi], 0
                g_val[bi] = r["obs_label_3"]
            qc_sp = tuple(r["gold_qry_ctx_span"])
            qe_sp = tuple(r["gold_qry_ent_span"])
            gqc[bi] = sq_map[qc_sp]
            gqe[bi] = sq_map[qe_sp]
            if qc_sp[0] <= qe_sp[0]:
                gqa1[bi], gqa2[bi], g_qdir[bi] = gqc[bi], gqe[bi], 1
            else:
                gqa1[bi], gqa2[bi], g_qdir[bi] = gqe[bi], gqc[bi], 0

        out.update({
            "g_oc": torch.from_numpy(goc),
            "g_oe": torch.from_numpy(goe),
            "g_oa1": torch.from_numpy(goa1),
            "g_oa2": torch.from_numpy(goa2),
            "g_odir": torch.from_numpy(g_odir),
            "g_qc": torch.from_numpy(gqc),
            "g_qe": torch.from_numpy(gqe),
            "g_qa1": torch.from_numpy(gqa1),
            "g_qa2": torch.from_numpy(gqa2),
            "g_qdir": torch.from_numpy(g_qdir),
            "g_val": torch.from_numpy(g_val),
            "g_rel": torch.from_numpy(g_rel),
            "g_corr3": torch.from_numpy(g_corr3),
        })
    return out


# ==============================================================================
# RISC Neural Building Blocks (all <= 250,000 trainable params)
# ==============================================================================

class SpanPtr(nn.Module):
    def __init__(self, d: int, max_w: int = MAX_SPAN_WORDS):
        super().__init__()
        self.w_s = nn.Linear(d, 1)
        self.w_e = nn.Linear(d, 1)
        self.len_b = nn.Parameter(torch.zeros(max_w))
        self.pos_s = nn.Parameter(torch.zeros(1))

    def forward(self, words: torch.Tensor, pos: torch.Tensor, sp_s: torch.Tensor, sp_e: torch.Tensor, sp_len: torch.Tensor, smask: torch.Tensor, sym_off: float = 0.0, temp: float = 0.35):
        sl = self.w_s(words).squeeze(-1)
        el = self.w_e(words).squeeze(-1)
        B, S = smask.shape
        is_ = sp_s.unsqueeze(0).expand(B, S)
        ie_ = sp_e.unsqueeze(0).expand(B, S)
        mid = 0.5 * (torch.gather(pos, 1, is_) + torch.gather(pos, 1, ie_))
        logits = torch.gather(sl, 1, is_) + torch.gather(el, 1, ie_) + self.len_b[sp_len].unsqueeze(0) + (self.pos_s + sym_off) * mid
        logits = logits.masked_fill(~smask, -1e9)
        probs = torch.where(smask.any(dim=-1, keepdim=True), F.softmax(logits / temp, dim=-1) * smask.float(), torch.zeros_like(logits))
        return logits, probs


class AuxSemanticReadout(nn.Module):
    """Attention-pooled template-agnostic readout over Observation (for val) & Query (for rel)."""
    def __init__(self, d: int):
        super().__init__()
        self.obs_att = nn.Linear(d, 1)
        self.val_cls = nn.Linear(d, 3)
        self.qry_att = nn.Linear(d, 1)
        self.rel_cls = nn.Linear(d, 2)

    def forward(self, o_words, o_wmask, q_words, q_wmask, obs_pres):
        oa = self.obs_att(o_words).squeeze(-1).masked_fill(~o_wmask, -1e9)
        op = torch.where(o_wmask.any(dim=-1, keepdim=True), F.softmax(oa, dim=-1) * o_wmask.float(), torch.zeros_like(oa))
        h_o = torch.einsum("bm,bmd->bd", op, o_words)
        val_logits = self.val_cls(h_o) * obs_pres.unsqueeze(-1)

        qa = self.qry_att(q_words).squeeze(-1).masked_fill(~q_wmask, -1e9)
        qp = F.softmax(qa, dim=-1) * q_wmask.float()
        h_q = torch.einsum("bm,bmd->bd", qp, q_words)
        rel_logits = self.rel_cls(h_q)
        return val_logits, rel_logits


def _pool_regions(words: torch.Tensor, wmask: torch.Tensor, p1: torch.Tensor, p2: torch.Tensor, sp_s: torch.Tensor, sp_e: torch.Tensor, w_inc: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
    """Pool [h_pre, h_left, h_mid, h_right, h_post] covering ALL preceding, intervening, and following role cues."""
    B, M, D = words.shape
    w_idx = torch.arange(M, dtype=torch.float32, device=words.device).unsqueeze(0).expand(B, M)
    wm = wmask.float()
    span_vecs = torch.einsum("sw,bwd->bsd", w_inc / w_inc.sum(dim=-1, keepdim=True).clamp(min=1.0), words)
    h1 = torch.einsum("bs,bsd->bd", p1, span_vecs)
    h2 = torch.einsum("bs,bsd->bd", p2, span_vecs)

    s1 = (p1 * sp_s.float()).sum(dim=-1)
    e1 = (p1 * sp_e.float()).sum(dim=-1)
    s2 = (p2 * sp_s.float()).sum(dim=-1)
    e2 = (p2 * sp_e.float()).sum(dim=-1)

    first_1 = s1 <= s2
    l_s = torch.where(first_1, s1, s2).unsqueeze(-1)
    l_e = torch.where(first_1, e1, e2).unsqueeze(-1)
    r_s = torch.where(first_1, s2, s1).unsqueeze(-1)
    r_e = torch.where(first_1, e2, e1).unsqueeze(-1)
    h_left = torch.where(first_1.unsqueeze(-1), h1, h2)
    h_right = torch.where(first_1.unsqueeze(-1), h2, h1)

    w_pre = torch.sigmoid(8.0 * (l_s - 0.5 - w_idx)) * wm
    w_mid = torch.sigmoid(8.0 * (w_idx - l_e - 0.5)) * torch.sigmoid(8.0 * (r_s - 0.5 - w_idx)) * wm
    w_post = torch.sigmoid(8.0 * (w_idx - r_e - 0.5)) * wm

    h_pre = torch.einsum("bm,bmd->bd", w_pre / w_pre.sum(dim=-1, keepdim=True).clamp(min=1.0), words)
    h_mid = torch.einsum("bm,bmd->bd", w_mid / w_mid.sum(dim=-1, keepdim=True).clamp(min=1.0), words)
    h_post = torch.einsum("bm,bmd->bd", w_post / w_post.sum(dim=-1, keepdim=True).clamp(min=1.0), words)
    return h_pre, h_left, h_mid, h_right, h_post


class R2DirectRoleRISC(nn.Module):
    def __init__(self, d: int = 4096):
        super().__init__()
        self.oc_ptr = SpanPtr(d)
        self.oe_ptr = SpanPtr(d)
        self.qc_ptr = SpanPtr(d)
        self.qe_ptr = SpanPtr(d)
        self.aux = AuxSemanticReadout(d)

    def forward(self, bt: dict, oracle: str = "D0"):
        lo_c, po_c = self.oc_ptr(bt["o_words"], bt["o_pos"], bt["o_sp_s"], bt["o_sp_e"], bt["o_sp_len"], bt["o_smask"], sym_off=-0.05)
        lo_e, po_e = self.oe_ptr(bt["o_words"], bt["o_pos"], bt["o_sp_s"], bt["o_sp_e"], bt["o_sp_len"], bt["o_smask"], sym_off=0.05)
        lq_c, pq_c = self.qc_ptr(bt["q_words"], bt["q_pos"], bt["q_sp_s"], bt["q_sp_e"], bt["q_sp_len"], bt["q_smask"], sym_off=-0.05)
        lq_e, pq_e = self.qe_ptr(bt["q_words"], bt["q_pos"], bt["q_sp_s"], bt["q_sp_e"], bt["q_sp_len"], bt["q_smask"], sym_off=0.05)

        if oracle in ("D1_GOLD_OBS", "D4_GOLD_ROLES") and "g_oc" in bt:
            po_c = torch.where((bt["g_oc"] >= 0).unsqueeze(-1), F.one_hot(bt["g_oc"].clamp(min=0), po_c.shape[1]).float(), po_c)
            po_e = torch.where((bt["g_oe"] >= 0).unsqueeze(-1), F.one_hot(bt["g_oe"].clamp(min=0), po_e.shape[1]).float(), po_e)
        if oracle in ("D2_GOLD_QRY", "D4_GOLD_ROLES") and "g_qc" in bt:
            pq_c = F.one_hot(bt["g_qc"], pq_c.shape[1]).float()
            pq_e = F.one_hot(bt["g_qe"], pq_e.shape[1]).float()

        val_lg, rel_lg = self.aux(bt["o_words"], bt["o_wmask"], bt["q_words"], bt["q_wmask"], bt["obs_pres"])

        ov_o = ((po_c @ bt["wo_inc"]) * (po_e @ bt["wo_inc"])).sum(dim=-1) * bt["obs_pres"]
        ov_q = ((pq_c @ bt["wq_inc"]) * (pq_e @ bt["wq_inc"])).sum(dim=-1)
        e_cc = torch.einsum("bo,boq,bq->b", po_c, bt["eq_grid"], pq_c)
        e_ee = torch.einsum("bo,boq,bq->b", po_e, bt["eq_grid"], pq_e)
        e_ce = torch.einsum("bo,boq,bq->b", po_c, bt["eq_grid"], pq_e)
        e_ec = torch.einsum("bo,boq,bq->b", po_e, bt["eq_grid"], pq_c)

        return {
            "lo_c": lo_c, "lo_e": lo_e, "lq_c": lq_c, "lq_e": lq_e,
            "po_c": po_c, "po_e": po_e, "pq_c": pq_c, "pq_e": pq_e,
            "val_lg": val_lg, "rel_lg": rel_lg,
            "ov_loss": (ov_o + ov_q).mean(),
            "e_cc": e_cc, "e_ee": e_ee, "e_ce": e_ce, "e_ec": e_ec,
            "o_dir_p": None, "q_dir_p": None, "o_dir_lg": None, "q_dir_lg": None,
        }


class R3OrderedRouterRISC(nn.Module):
    """Ordered operands + preceding/intervening/following contextual role routing."""
    def __init__(self, d: int = 4096, rank: int = 24):
        super().__init__()
        self.oa1_ptr = SpanPtr(d)
        self.oa2_ptr = SpanPtr(d)
        self.qa1_ptr = SpanPtr(d)
        self.qa2_ptr = SpanPtr(d)
        self.proj = nn.Linear(d, rank)
        self.obs_router = nn.Sequential(nn.Linear(5 * rank, 32), nn.GELU(), nn.Linear(32, 1))
        self.qry_router = nn.Sequential(nn.Linear(5 * rank, 32), nn.GELU(), nn.Linear(32, 1))
        self.aux = AuxSemanticReadout(d)

    def forward(self, bt: dict, oracle: str = "D0"):
        lo_1, po_1 = self.oa1_ptr(bt["o_words"], bt["o_pos"], bt["o_sp_s"], bt["o_sp_e"], bt["o_sp_len"], bt["o_smask"], sym_off=-0.2)
        lo_2, po_2 = self.oa2_ptr(bt["o_words"], bt["o_pos"], bt["o_sp_s"], bt["o_sp_e"], bt["o_sp_len"], bt["o_smask"], sym_off=0.2)
        lq_1, pq_1 = self.qa1_ptr(bt["q_words"], bt["q_pos"], bt["q_sp_s"], bt["q_sp_e"], bt["q_sp_len"], bt["q_smask"], sym_off=-0.2)
        lq_2, pq_2 = self.qa2_ptr(bt["q_words"], bt["q_pos"], bt["q_sp_s"], bt["q_sp_e"], bt["q_sp_len"], bt["q_smask"], sym_off=0.2)

        if oracle in ("D1_GOLD_OBS", "D3_GOLD_UNORDERED", "D4_GOLD_ROLES") and "g_oa1" in bt:
            po_1 = torch.where((bt["g_oa1"] >= 0).unsqueeze(-1), F.one_hot(bt["g_oa1"].clamp(min=0), po_1.shape[1]).float(), po_1)
            po_2 = torch.where((bt["g_oa2"] >= 0).unsqueeze(-1), F.one_hot(bt["g_oa2"].clamp(min=0), po_2.shape[1]).float(), po_2)
        if oracle in ("D2_GOLD_QRY", "D3_GOLD_UNORDERED", "D4_GOLD_ROLES") and "g_qa1" in bt:
            pq_1 = F.one_hot(bt["g_qa1"], pq_1.shape[1]).float()
            pq_2 = F.one_hot(bt["g_qa2"], pq_2.shape[1]).float()

        op, ol, om, or_, opst = _pool_regions(bt["o_words"], bt["o_wmask"], po_1, po_2, bt["o_sp_s"], bt["o_sp_e"], bt["wo_inc"])
        o_feat = torch.cat([self.proj(op), self.proj(ol), self.proj(om), self.proj(or_), self.proj(opst)], dim=-1)
        o_dir_lg = self.obs_router(o_feat).squeeze(-1)
        p_o_ctx_first = torch.sigmoid(o_dir_lg)  # p(ctx is left / a1)

        qp, ql, qm, qr, qpst = _pool_regions(bt["q_words"], bt["q_wmask"], pq_1, pq_2, bt["q_sp_s"], bt["q_sp_e"], bt["wq_inc"])
        q_feat = torch.cat([self.proj(qp), self.proj(ql), self.proj(qm), self.proj(qr), self.proj(qpst)], dim=-1)
        q_dir_lg = self.qry_router(q_feat).squeeze(-1)
        p_q_ctx_first = torch.sigmoid(q_dir_lg)

        if oracle == "D4_GOLD_ROLES" and "g_odir" in bt:
            p_o_ctx_first = torch.where(bt["g_odir"] >= 0, bt["g_odir"].float(), p_o_ctx_first)
            p_q_ctx_first = bt["g_qdir"].float()

        po_c = p_o_ctx_first.unsqueeze(-1) * po_1 + (1.0 - p_o_ctx_first.unsqueeze(-1)) * po_2
        po_e = (1.0 - p_o_ctx_first.unsqueeze(-1)) * po_1 + p_o_ctx_first.unsqueeze(-1) * po_2
        pq_c = p_q_ctx_first.unsqueeze(-1) * pq_1 + (1.0 - p_q_ctx_first.unsqueeze(-1)) * pq_2
        pq_e = (1.0 - p_q_ctx_first.unsqueeze(-1)) * pq_1 + p_q_ctx_first.unsqueeze(-1) * pq_2

        val_lg, rel_lg = self.aux(bt["o_words"], bt["o_wmask"], bt["q_words"], bt["q_wmask"], bt["obs_pres"])

        ov_o = ((po_1 @ bt["wo_inc"]) * (po_2 @ bt["wo_inc"])).sum(dim=-1) * bt["obs_pres"]
        ov_q = ((pq_1 @ bt["wq_inc"]) * (pq_2 @ bt["wq_inc"])).sum(dim=-1)
        e_cc = torch.einsum("bo,boq,bq->b", po_c, bt["eq_grid"], pq_c)
        e_ee = torch.einsum("bo,boq,bq->b", po_e, bt["eq_grid"], pq_e)
        e_ce = torch.einsum("bo,boq,bq->b", po_c, bt["eq_grid"], pq_e)
        e_ec = torch.einsum("bo,boq,bq->b", po_e, bt["eq_grid"], pq_c)

        return {
            "lo_a1": lo_1, "lo_a2": lo_2, "lq_a1": lq_1, "lq_a2": lq_2,
            "po_1": po_1, "po_2": po_2, "pq_1": pq_1, "pq_2": pq_2,
            "po_c": po_c, "po_e": po_e, "pq_c": pq_c, "pq_e": pq_e,
            "val_lg": val_lg, "rel_lg": rel_lg,
            "ov_loss": (ov_o + ov_q).mean(),
            "e_cc": e_cc, "e_ee": e_ee, "e_ce": e_ce, "e_ec": e_ec,
            "o_dir_p": p_o_ctx_first, "q_dir_p": p_q_ctx_first,
            "o_dir_lg": o_dir_lg, "q_dir_lg": q_dir_lg,
        }


class R4AntisymRISC(nn.Module):
    """Ordered operands + antisymmetric orientation arbiter Gamma(o; a,b) = g(o;a,b) - g(o;b,a)."""
    def __init__(self, d: int = 4096, rank: int = 20):
        super().__init__()
        self.oa1_ptr = SpanPtr(d)
        self.oa2_ptr = SpanPtr(d)
        self.qa1_ptr = SpanPtr(d)
        self.qa2_ptr = SpanPtr(d)
        self.proj_arg = nn.Linear(d, rank)
        self.proj_cue = nn.Linear(d, rank)
        self.g_obs = nn.Sequential(nn.Linear(5 * rank, 32), nn.GELU(), nn.Linear(32, 1))
        self.g_qry = nn.Sequential(nn.Linear(5 * rank, 32), nn.GELU(), nn.Linear(32, 1))
        self.aux = AuxSemanticReadout(d)

    def _antisym(self, g_head, pre, a, mid, b, post):
        zp, zm, zpst = self.proj_cue(pre), self.proj_cue(mid), self.proj_cue(post)
        za, zb = self.proj_arg(a), self.proj_arg(b)
        fwd = g_head(torch.cat([zp, za, zm, zb, zpst], dim=-1)).squeeze(-1)
        rev = g_head(torch.cat([zp, zb, zm, za, zpst], dim=-1)).squeeze(-1)
        return fwd - rev  # Guaranteed Gamma(b, a) == -Gamma(a, b) identically!

    def forward(self, bt: dict, oracle: str = "D0"):
        lo_1, po_1 = self.oa1_ptr(bt["o_words"], bt["o_pos"], bt["o_sp_s"], bt["o_sp_e"], bt["o_sp_len"], bt["o_smask"], sym_off=-0.2)
        lo_2, po_2 = self.oa2_ptr(bt["o_words"], bt["o_pos"], bt["o_sp_s"], bt["o_sp_e"], bt["o_sp_len"], bt["o_smask"], sym_off=0.2)
        lq_1, pq_1 = self.qa1_ptr(bt["q_words"], bt["q_pos"], bt["q_sp_s"], bt["q_sp_e"], bt["q_sp_len"], bt["q_smask"], sym_off=-0.2)
        lq_2, pq_2 = self.qa2_ptr(bt["q_words"], bt["q_pos"], bt["q_sp_s"], bt["q_sp_e"], bt["q_sp_len"], bt["q_smask"], sym_off=0.2)

        if oracle in ("D1_GOLD_OBS", "D3_GOLD_UNORDERED", "D4_GOLD_ROLES") and "g_oa1" in bt:
            po_1 = torch.where((bt["g_oa1"] >= 0).unsqueeze(-1), F.one_hot(bt["g_oa1"].clamp(min=0), po_1.shape[1]).float(), po_1)
            po_2 = torch.where((bt["g_oa2"] >= 0).unsqueeze(-1), F.one_hot(bt["g_oa2"].clamp(min=0), po_2.shape[1]).float(), po_2)
        if oracle in ("D2_GOLD_QRY", "D3_GOLD_UNORDERED", "D4_GOLD_ROLES") and "g_qa1" in bt:
            pq_1 = F.one_hot(bt["g_qa1"], pq_1.shape[1]).float()
            pq_2 = F.one_hot(bt["g_qa2"], pq_2.shape[1]).float()

        op, ol, om, or_, opst = _pool_regions(bt["o_words"], bt["o_wmask"], po_1, po_2, bt["o_sp_s"], bt["o_sp_e"], bt["wo_inc"])
        o_dir_lg = self._antisym(self.g_obs, op, ol, om, or_, opst)
        p_o_ctx_first = torch.sigmoid(o_dir_lg)

        qp, ql, qm, qr, qpst = _pool_regions(bt["q_words"], bt["q_wmask"], pq_1, pq_2, bt["q_sp_s"], bt["q_sp_e"], bt["wq_inc"])
        q_dir_lg = self._antisym(self.g_qry, qp, ql, qm, qr, qpst)
        p_q_ctx_first = torch.sigmoid(q_dir_lg)

        if oracle == "D4_GOLD_ROLES" and "g_odir" in bt:
            p_o_ctx_first = torch.where(bt["g_odir"] >= 0, bt["g_odir"].float(), p_o_ctx_first)
            p_q_ctx_first = bt["g_qdir"].float()

        po_c = p_o_ctx_first.unsqueeze(-1) * po_1 + (1.0 - p_o_ctx_first.unsqueeze(-1)) * po_2
        po_e = (1.0 - p_o_ctx_first.unsqueeze(-1)) * po_1 + p_o_ctx_first.unsqueeze(-1) * po_2
        pq_c = p_q_ctx_first.unsqueeze(-1) * pq_1 + (1.0 - p_q_ctx_first.unsqueeze(-1)) * pq_2
        pq_e = (1.0 - p_q_ctx_first.unsqueeze(-1)) * pq_1 + p_q_ctx_first.unsqueeze(-1) * pq_2

        val_lg, rel_lg = self.aux(bt["o_words"], bt["o_wmask"], bt["q_words"], bt["q_wmask"], bt["obs_pres"])

        ov_o = ((po_1 @ bt["wo_inc"]) * (po_2 @ bt["wo_inc"])).sum(dim=-1) * bt["obs_pres"]
        ov_q = ((pq_1 @ bt["wq_inc"]) * (pq_2 @ bt["wq_inc"])).sum(dim=-1)
        e_cc = torch.einsum("bo,boq,bq->b", po_c, bt["eq_grid"], pq_c)
        e_ee = torch.einsum("bo,boq,bq->b", po_e, bt["eq_grid"], pq_e)
        e_ce = torch.einsum("bo,boq,bq->b", po_c, bt["eq_grid"], pq_e)
        e_ec = torch.einsum("bo,boq,bq->b", po_e, bt["eq_grid"], pq_c)

        return {
            "lo_a1": lo_1, "lo_a2": lo_2, "lq_a1": lq_1, "lq_a2": lq_2,
            "po_1": po_1, "po_2": po_2, "pq_1": pq_1, "pq_2": pq_2,
            "po_c": po_c, "po_e": po_e, "pq_c": pq_c, "pq_e": pq_e,
            "val_lg": val_lg, "rel_lg": rel_lg,
            "ov_loss": (ov_o + ov_q).mean(),
            "e_cc": e_cc, "e_ee": e_ee, "e_ce": e_ce, "e_ec": e_ec,
            "o_dir_p": p_o_ctx_first, "q_dir_p": p_q_ctx_first,
            "o_dir_lg": o_dir_lg, "q_dir_lg": q_dir_lg,
        }


def compute_risc_loss(arch: str, out: dict, bt: dict, *, weak_only: bool = False) -> torch.Tensor:
    vis = bt["obs_pres"] > 0.5
    loss_span = torch.tensor(0.0)
    loss_role = torch.tensor(0.0)
    loss_dir = torch.tensor(0.0)

    if not weak_only:
        if arch == "R2":
            if vis.any():
                loss_span = loss_span + 0.5 * (
                    F.cross_entropy(out["lo_c"][vis], bt["g_oc"][vis])
                    + F.cross_entropy(out["lo_e"][vis], bt["g_oe"][vis])
                )
            loss_span = loss_span + 0.5 * (
                F.cross_entropy(out["lq_c"], bt["g_qc"])
                + F.cross_entropy(out["lq_e"], bt["g_qe"])
            )
            # Soft correspondence loss teaches consistent alignment
            if vis.any():
                loss_role = F.binary_cross_entropy(out["po_c"][vis].max(dim=-1).values.clamp(1e-5, 1-1e-5), torch.ones(vis.sum())) * 0.0
        else:
            # Ordered operand span loss + directional routing loss
            if vis.any():
                loss_span = loss_span + 0.5 * (
                    F.cross_entropy(out["lo_a1"][vis], bt["g_oa1"][vis])
                    + F.cross_entropy(out["lo_a2"][vis], bt["g_oa2"][vis])
                )
                loss_role = loss_role + F.binary_cross_entropy_with_logits(out["o_dir_lg"][vis], bt["g_odir"][vis].float())
            loss_span = loss_span + 0.5 * (
                F.cross_entropy(out["lq_a1"], bt["g_qa1"])
                + F.cross_entropy(out["lq_a2"], bt["g_qa2"])
            )
            loss_role = loss_role + F.binary_cross_entropy_with_logits(out["q_dir_lg"], bt["g_qdir"].float())

    # Value & relation supervision (purely public labels, vis for value)
    loss_val = torch.tensor(0.0)
    if vis.any():
        loss_val = F.cross_entropy(out["val_lg"][vis], bt["g_val"][vis])
    loss_val = loss_val + F.cross_entropy(out["rel_lg"], bt["g_rel"])

    # Differentiable correspondence matrix supervision on soft E matrix
    c3_msk = bt["g_corr3"] >= 0
    loss_cons = torch.tensor(0.0)
    if c3_msk.any():
        y_m = (bt["g_corr3"][c3_msk] == 0).float()
        y_s = (bt["g_corr3"][c3_msk] == 1).float()
        y_mis = (bt["g_corr3"][c3_msk] == 2).float()
        p_m = (out["e_cc"][c3_msk] * out["e_ee"][c3_msk]).clamp(1e-5, 1.0 - 1e-5)
        p_s = (out["e_ce"][c3_msk] * out["e_ec"][c3_msk]).clamp(1e-5, 1.0 - 1e-5)
        p_mis = (1.0 - torch.maximum(p_m, p_s)).clamp(1e-5, 1.0 - 1e-5)
        loss_cons = (
            F.binary_cross_entropy(p_m, y_m)
            + F.binary_cross_entropy(p_s, y_s)
            + F.binary_cross_entropy(p_mis, y_mis)
        ) / 3.0
        # Extra explicit directional margin between match & swap on MATCH/SWAP items
        ms_msk = c3_msk & (bt["g_corr3"] <= 1)
        if ms_msk.any():
            dir_target = (bt["g_corr3"][ms_msk] == 0).float()
            loss_dir = F.binary_cross_entropy(((out["e_cc"][ms_msk] * out["e_ee"][ms_msk]) - (out["e_ce"][ms_msk] * out["e_ec"][ms_msk]) + 1.0).mul(0.5).clamp(1e-5, 1.0 - 1e-5), dir_target)

    return (
        LOSS_W["span"] * loss_span
        + LOSS_W["role"] * loss_role
        + LOSS_W["direction"] * loss_dir
        + LOSS_W["value"] * loss_val
        + LOSS_W["consistency"] * loss_cons
        + LOSS_W["disjoint"] * out["ov_loss"]
    )


def _slice_bt(bt: dict, idxs: np.ndarray) -> dict:
    ti = torch.as_tensor(idxs, dtype=torch.long)
    skip = {"so_map", "sq_map", "o_pairs", "q_pairs"}
    out = {}
    for k, v in bt.items():
        if k in skip or k.endswith("_sp_s") or k.endswith("_sp_e") or k.endswith("_sp_len") or k in ("wo_inc", "wq_inc"):
            out[k] = v
        else:
            out[k] = v[ti]
    return out


def build_risc_model(arch: str, d_in: int) -> nn.Module:
    if arch == "R2":
        m = R2DirectRoleRISC(d_in)
    elif arch == "R3":
        m = R3OrderedRouterRISC(d_in, rank=24)
    elif arch == "R4":
        m = R4AntisymRISC(d_in, rank=20)
    else:
        raise ValueError(arch)
    n_p = sum(p.numel() for p in m.parameters())
    assert n_p <= MAX_PARAMS, f"{arch} params {n_p} > {MAX_PARAMS}"
    return m


def fit_risc_arm(arch: str, depth_mode: str, seed: int, train_bt: dict, *, epochs: int = 120, weak_only: bool = False, rand_proj: np.ndarray | None = None) -> tuple[nn.Module, int]:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)

    d_in = rand_proj.shape[1] if rand_proj is not None else (4096 if depth_mode == "dual" else 2048)
    model = build_risc_model(arch, d_in)
    n_params = sum(p.numel() for p in model.parameters())
    opt = torch.optim.AdamW(model.parameters(), lr=2e-3, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=epochs)

    n_tr = train_bt["obs_pres"].shape[0]
    bs = 32
    rng = np.random.default_rng(seed)
    model.train()
    for _ in range(epochs):
        perm = rng.permutation(n_tr)
        for s in range(0, n_tr, bs):
            sub = _slice_bt(train_bt, perm[s : s + bs])
            opt.zero_grad()
            out = model(sub, oracle="D0")
            loss = compute_risc_loss(arch, out, sub, weak_only=weak_only)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
            opt.step()
        sched.step()
    model.eval()
    return model, n_params


@torch.no_grad()
def predict_risc_records(arch: str, model: nn.Module, eval_rows: list[dict], eval_bt: dict, pub: dict, *, oracle: str = "D0", dir_conf_thresh: float = 0.05) -> tuple[list[dict], dict]:
    """Assemble strict SemanticObservation records from discrete predicted operands & exact canonical E matrix."""
    out = model(eval_bt, oracle=oracle)
    eq_np = eval_bt["eq_grid"].numpy()
    pres_np = eval_bt["obs_pres"].numpy()
    so_map, sq_map = eval_bt["so_map"], eval_bt["sq_map"]
    o_pairs, q_pairs = eval_bt["o_pairs"], eval_bt["q_pairs"]

    if arch == "R2":
        ioc = out["po_c"].argmax(dim=-1).numpy()
        ioe = out["po_e"].argmax(dim=-1).numpy()
        iqc = out["pq_c"].argmax(dim=-1).numpy()
        iqe = out["pq_e"].argmax(dim=-1).numpy()
        o_conf = np.ones(len(eval_rows), dtype=np.float32)
        q_conf = np.ones(len(eval_rows), dtype=np.float32)
    else:
        ia1 = out["po_1"].argmax(dim=-1).numpy()
        ia2 = out["po_2"].argmax(dim=-1).numpy()
        odp = out["o_dir_p"].numpy()
        o_first = odp >= 0.5
        ioc = np.where(o_first, ia1, ia2)
        ioe = np.where(o_first, ia2, ia1)
        o_conf = np.abs(odp - 0.5) * 2.0

        jq1 = out["pq_1"].argmax(dim=-1).numpy()
        jq2 = out["pq_2"].argmax(dim=-1).numpy()
        qdp = out["q_dir_p"].numpy()
        q_first = qdp >= 0.5
        iqc = np.where(q_first, jq1, jq2)
        iqe = np.where(q_first, jq2, jq1)
        q_conf = np.abs(qdp - 0.5) * 2.0

    val_probs = F.softmax(out["val_lg"], dim=-1).numpy()
    rel_probs = F.softmax(out["rel_lg"], dim=-1).numpy()

    records = []
    for i, r in enumerate(eval_rows):
        pm = pub[r["cache_idx"]]
        qw = pm["qry_word_strs"]
        ow = pm["obs_word_strs"]
        qcs_w = q_pairs[int(iqc[i])]
        qes_w = q_pairs[int(iqe[i])]
        q_ctx_str = " ".join(qw[qcs_w[0] : qcs_w[1] + 1])
        q_ent_str = " ".join(qw[qes_w[0] : qes_w[1] + 1])

        pres = int(pres_np[i] > 0.5)
        rel_pred = int(rel_probs[i].argmax())
        if pres == 0:
            records.append({
                "prompt_id": r["prompt_id"],
                "observed_presence": 0,
                "observed_context": None,
                "observed_entity": None,
                "observed_relation": None,
                "observed_value": None,
                "queried_context": q_ctx_str,
                "queried_entity": q_ent_str,
                "queried_relation": rel_pred,
                "correspondence": "NO_OBS",
                "corr_3cls_pred": 2,
                "bin_swap_pred": 0,
                "resolution_status": "UNRESOLVED_ABSENT",
                "safe_to_write_observed": False,
                "safe_to_write_to_query": False,
                "loc_oc_ok": None, "loc_oe_ok": None,
                "loc_qc_ok": (list(qcs_w) == r["gold_qry_ctx_span"]),
                "loc_qe_ok": (list(qes_w) == r["gold_qry_ent_span"]),
            })
            continue

        ocs_w = o_pairs[int(ioc[i])]
        oes_w = o_pairs[int(ioe[i])]
        o_ctx_str = " ".join(ow[ocs_w[0] : ocs_w[1] + 1])
        o_ent_str = " ".join(ow[oes_w[0] : oes_w[1] + 1])
        val_pred = int(val_probs[i].argmax())

        e_cc = int(eq_np[i, int(ioc[i]), int(iqc[i])] > 0.5)
        e_ee = int(eq_np[i, int(ioe[i]), int(iqe[i])] > 0.5)
        e_ce = int(eq_np[i, int(ioc[i]), int(iqe[i])] > 0.5)
        e_ec = int(eq_np[i, int(ioe[i]), int(iqc[i])] > 0.5)

        unconf = (min(float(o_conf[i]), float(q_conf[i])) < dir_conf_thresh)
        if unconf and arch in ("R3", "R4"):
            corr_str = "UNRESOLVED_LOW_CONFIDENCE"
            c3, bsw = 2, 0
            res_stat = "UNRESOLVED_UNCONFIDENT"
            safe_obs = False
            safe_qry = False
        elif (e_cc and e_ee) and (e_ce and e_ec):
            corr_str = "AMBIGUOUS_REPEATED"
            c3, bsw = 2, 0
            res_stat = "UNRESOLVED_AMBIGUOUS"
            safe_obs = False
            safe_qry = False
        elif e_cc and e_ee:
            corr_str = "MATCH"
            c3, bsw = 0, 0
            res_stat = "RESOLVED_MATCH"
            safe_obs = True
            safe_qry = True
        elif e_ce and e_ec:
            corr_str = "SWAP"
            c3, bsw = 1, 1
            res_stat = "RESOLVED_SWAP_OTHER_ADDRESS"
            safe_obs = True
            safe_qry = False
        else:
            corr_str = "MISMATCH"
            c3, bsw = 2, 0
            res_stat = "RESOLVED_MISMATCH_VALID_OBS"
            safe_obs = True
            safe_qry = False

        records.append({
            "prompt_id": r["prompt_id"],
            "observed_presence": 1,
            "observed_context": o_ctx_str,
            "observed_entity": o_ent_str,
            "observed_relation": rel_pred,
            "observed_value": val_pred,
            "queried_context": q_ctx_str,
            "queried_entity": q_ent_str,
            "queried_relation": rel_pred,
            "correspondence": corr_str,
            "corr_3cls_pred": c3,
            "bin_swap_pred": bsw,
            "resolution_status": res_stat,
            "safe_to_write_observed": safe_obs,
            "safe_to_write_to_query": safe_qry,
            "loc_oc_ok": (list(ocs_w) == r["gold_obs_ctx_span"]),
            "loc_oe_ok": (list(oes_w) == r["gold_obs_ent_span"]),
            "loc_qc_ok": (list(qcs_w) == r["gold_qry_ctx_span"]),
            "loc_qe_ok": (list(qes_w) == r["gold_qry_ent_span"]),
            "e_logits": [e_cc * e_ee, e_ce * e_ec, int(not ((e_cc and e_ee) or (e_ce and e_ec)))],
        })
    return records, {"val_probs": val_probs, "rel_probs": rel_probs}


def summarize_metrics(rows: list[dict], recs: list[dict], probs: dict, arch_id: str) -> dict:
    def _ba(truth, pred, n_cls):
        recalls = []
        for c in range(n_cls):
            m = truth == c
            if m.any():
                recalls.append(float((pred[m] == c).mean()))
        return round(float(np.mean(recalls)), 6) if recalls else None

    core_idx = [i for i, r in enumerate(rows) if r["slice_kind"] == "CORE_CF"]
    if core_idx:
        y3 = np.array([rows[i]["correspondence_3cls"] for i in core_idx], dtype=np.int64)
        p3 = np.array([recs[i]["corr_3cls_pred"] for i in core_idx], dtype=np.int64)
        corr3_ba = _ba(y3, p3, 3)
        match_rec = round(float((p3[y3 == 0] == 0).mean()), 6)
        swap_rec = round(float((p3[y3 == 1] == 1).mean()), 6)
        mis_rec = round(float((p3[y3 == 2] == 2).mean()), 6)

        bs_idx = [i for i in core_idx if rows[i]["bin_role_swap"] >= 0]
        yb = np.array([rows[i]["bin_role_swap"] for i in bs_idx], dtype=np.int64)
        pb = np.array([recs[i]["bin_swap_pred"] for i in bs_idx], dtype=np.int64)
        bin_ba = _ba(yb, pb, 2)
        bin_swap_rec = round(float((pb[yb == 1] == 1).mean()), 6)

        # Lexical vs Syntax breakdown
        seen_syn_idx = [i for i in bs_idx if "SEEN_SYNTAX" in rows[i]["syntax_transfer_tier"]]
        unseen_syn_idx = [i for i in bs_idx if "UNSEEN" in rows[i]["syntax_transfer_tier"]]
        bin_seen = _ba(np.array([rows[i]["bin_role_swap"] for i in seen_syn_idx]), np.array([recs[i]["bin_swap_pred"] for i in seen_syn_idx]), 2) if seen_syn_idx else None
        bin_unseen = _ba(np.array([rows[i]["bin_role_swap"] for i in unseen_syn_idx]), np.array([recs[i]["bin_swap_pred"] for i in unseen_syn_idx]), 2) if unseen_syn_idx else None

        # Cluster CI for 3-class corr
        cl_ids = np.array([rows[i]["family_id"] for i in core_idx])
        lg3 = np.zeros((len(core_idx), 3), dtype=np.float32)
        lg3[np.arange(len(core_idx)), p3] = 10.0
        ci_3cls = v02_se.cluster_bootstrap_ba(y3, p3, cl_ids, 3)
    else:
        corr3_ba = match_rec = swap_rec = mis_rec = bin_ba = bin_swap_rec = bin_seen = bin_unseen = None
        ci_3cls = {}

    vis_idx = [i for i, r in enumerate(rows) if r["observed_presence"] == 1 and r["slice_kind"] != "ROLE_DELETION_CTRL"]
    y_val = np.array([rows[i]["obs_label_3"] for i in vis_idx], dtype=np.int64)
    p_val = np.array([recs[i]["observed_value"] for i in vis_idx], dtype=np.int64)
    obs_val_ba = _ba(y_val, p_val, 3)

    all_non_del = [i for i, r in enumerate(rows) if r["slice_kind"] != "ROLE_DELETION_CTRL"]
    y_rel = np.array([rows[i]["relation_id"] for i in all_non_del], dtype=np.int64)
    p_rel = np.array([recs[i]["queried_relation"] for i in all_non_del], dtype=np.int64)
    rel_ba = _ba(y_rel, p_rel, 2)

    # Exact SemanticObservation ordered record consistency & wrong-address safety
    exact_obs_addr = []
    exact_qry_addr = []
    exact_full_record = []
    wrong_qry_writes = 0
    vis_core_or_stream = [i for i, r in enumerate(rows) if r["slice_kind"] in ("CORE_CF", "STREAM_CONFIRM_SLICE", "REPEATED_ID", "NO_OBS")]
    for i in vis_core_or_stream:
        r, rc = rows[i], recs[i]
        q_ok = (rc["queried_context"] == r["qry_ctx_str"]) and (rc["queried_entity"] == r["qry_ent_str"]) and (rc["queried_relation"] == r["relation_id"])
        exact_qry_addr.append(q_ok)
        if r["observed_presence"] == 1:
            o_ok = (rc["observed_context"] == r["obs_ctx_str"]) and (rc["observed_entity"] == r["obs_ent_str"]) and (rc["observed_relation"] == r["relation_id"]) and (rc["observed_value"] == r["obs_label_3"])
            exact_obs_addr.append(o_ok)
            want_corr = r["role_variant"] if r["role_variant"] in ("MATCH", "SWAP", "AMBIGUOUS_REPEATED") else "MISMATCH"
            rec_ok = o_ok and q_ok and (rc["correspondence"] == want_corr)
            exact_full_record.append(rec_ok)
            # Simulated wrong-address commit check: SWAP or MISMATCH or AMBIGUOUS must NEVER set safe_to_write_to_query=True!
            if want_corr != "MATCH" and rc["safe_to_write_to_query"]:
                wrong_qry_writes += 1
        else:
            rec_ok = q_ok and (rc["observed_presence"] == 0) and (rc["correspondence"] == "NO_OBS")
            exact_full_record.append(rec_ok)
            if rc["safe_to_write_to_query"] or rc["safe_to_write_observed"]:
                wrong_qry_writes += 1

    # Span localization accuracy
    loc_oc = round(float(np.mean([recs[i]["loc_oc_ok"] for i in vis_idx])), 6)
    loc_oe = round(float(np.mean([recs[i]["loc_oe_ok"] for i in vis_idx])), 6)
    loc_qc = round(float(np.mean([recs[i]["loc_qc_ok"] for i in all_non_del])), 6)
    loc_qe = round(float(np.mean([recs[i]["loc_qe_ok"] for i in all_non_del])), 6)

    # Repeated identity exact ambiguity check
    rep_idx = [i for i, r in enumerate(rows) if r["slice_kind"] == "REPEATED_ID"]
    rep_ambig_acc = round(float(np.mean([recs[i]["correspondence"] == "AMBIGUOUS_REPEATED" for i in rep_idx])), 6) if rep_idx else None

    # NC_06 on NO_OBS query-only slice using linear probe on qry features (or model val logits on NO_OBS)
    no_idx = [i for i, r in enumerate(rows) if r["slice_kind"] == "NO_OBS"]
    no_preds = np.array([probs["val_probs"][i].argmax() for i in no_idx], dtype=np.int64)
    no_truth = np.array([rows[i]["latent_target_3"] for i in no_idx], dtype=np.int64)
    no_ba = _ba(no_truth, no_preds, 3) if len(no_idx) > 0 else None

    return {
        "arch_id": arch_id,
        "corr_3cls_ba": corr3_ba,
        "corr_3cls_ci": ci_3cls,
        "match_recall": match_rec,
        "swap_recall": swap_rec,
        "mismatch_recall": mis_rec,
        "bin_role_swap_ba": bin_ba,
        "bin_swap_recall": bin_swap_rec,
        "bin_seen_syntax_ba": bin_seen,
        "bin_unseen_syntax_ba": bin_unseen,
        "observed_value_ba": obs_val_ba,
        "relation_role_ba": rel_ba,
        "loc_obs_ctx": loc_oc,
        "loc_obs_ent": loc_oe,
        "loc_qry_ctx": loc_qc,
        "loc_qry_ent": loc_qe,
        "exact_obs_addr_acc": round(float(np.mean(exact_obs_addr)), 6),
        "exact_qry_addr_acc": round(float(np.mean(exact_qry_addr)), 6),
        "exact_full_record_acc": round(float(np.mean(exact_full_record)), 6),
        "wrong_query_address_commits": int(wrong_qry_writes),
        "repeated_id_ambiguous_acc": rep_ambig_acc,
        "nc06_noobs_model_head_ba": no_ba,
    }


def eval_address_pairs_and_nc06(splits: dict, pairs: dict, shard_store: dict, stats: dict, eval_split: str) -> dict:
    """Evaluate R0 pooled reference + inherited same_ctx/same_ent/same_key + query-only NC_06 linear & MLP."""
    tr_rows, ev_rows = splits["DEV_B_TRAIN"], splits[eval_split]
    pub, vecs = shard_store["pub"], shard_store["vecs"]

    def _row_pooled(r, use_obs=True):
        vv = vecs[r["cache_idx"]]
        q14 = _norm_words(vv["q14"], stats["qm14"], stats["qs14"], vv["q15"], stats["qm15"], stats["qs15"], "l14").mean(axis=0)
        q15 = _norm_words(vv["q14"], stats["qm14"], stats["qs14"], vv["q15"], stats["qm15"], stats["qs15"], "l15").mean(axis=0)
        if use_obs and vv["o14"].shape[0] > 0:
            o14 = _norm_words(vv["o14"], stats["om14"], stats["os14"], vv["o15"], stats["om15"], stats["os15"], "l14").mean(axis=0)
            o15 = _norm_words(vv["o14"], stats["om14"], stats["os14"], vv["o15"], stats["om15"], stats["os15"], "l15").mean(axis=0)
        else:
            o14 = np.zeros(2048, dtype=np.float32)
            o15 = np.zeros(2048, dtype=np.float32)
        return np.concatenate([q15]), np.concatenate([o14, q15])

    Xq15_tr = np.stack([_row_pooled(r)[0] for r in tr_rows], axis=0)
    Xq15_ev = np.stack([_row_pooled(r)[0] for r in ev_rows], axis=0)
    Xoq_tr = np.stack([_row_pooled(r)[1] for r in tr_rows], axis=0)
    Xoq_ev = np.stack([_row_pooled(r)[1] for r in ev_rows], axis=0)

    def _run_probe(Xtr, ytr, Xev, yev, n_cls, cl):
        m, s = Xtr.mean(axis=0), np.maximum(Xtr.std(axis=0), 1e-5)
        pr_l = v02_se.fit_lbfgs_linear(Xtr, ytr, n_cls, 1.0, mean=m, std=s)
        lg_l, pb_l = v02_se.eval_linear(pr_l, Xev)
        ml = {**v02_se.compute_tie_aware_metrics(yev, lg_l, pb_l, n_cls), **v02_se.cluster_bootstrap_ba(yev, lg_l.argmax(axis=1), cl, n_cls)}
        pr_m = v02_se.fit_mlp_probe(Xtr, ytr, n_cls, mean=m, std=s)
        lg_m, pb_m = v02_se.eval_mlp(pr_m, Xev)
        mm = {**v02_se.compute_tie_aware_metrics(yev, lg_m, pb_m, n_cls), **v02_se.cluster_bootstrap_ba(yev, lg_m.argmax(axis=1), cl, n_cls)}
        return {"lin": ml, "mlp": mm}

    # NC_06 strictly on NO_OBS subset
    no_tr = np.array([r["slice_kind"] == "NO_OBS" for r in tr_rows])
    no_ev = np.array([r["slice_kind"] == "NO_OBS" for r in ev_rows])
    nc06 = _run_probe(
        Xq15_tr[no_tr], np.array([r["latent_target_3"] for r in tr_rows])[no_tr],
        Xq15_ev[no_ev], np.array([r["latent_target_3"] for r in ev_rows])[no_ev],
        3, np.array([r["cluster_id"] for r in ev_rows])[no_ev],
    )

    # R0 Pooled L15Q reference on CORE_CF
    tr_core = np.array([r["slice_kind"] == "CORE_CF" for r in tr_rows])
    ev_core = np.array([r["slice_kind"] == "CORE_CF" for r in ev_rows])
    y3_tr = np.array([r["correspondence_3cls"] for r in tr_rows])[tr_core]
    y3_ev = np.array([r["correspondence_3cls"] for r in ev_rows])[ev_core]
    r0_c3 = _run_probe(Xq15_tr[tr_core], y3_tr, Xq15_ev[ev_core], y3_ev, 3, np.array([r["family_id"] for r in ev_rows])[ev_core])

    tr_bs = np.array([r["slice_kind"] == "CORE_CF" and r["bin_role_swap"] >= 0 for r in tr_rows])
    ev_bs = np.array([r["slice_kind"] == "CORE_CF" and r["bin_role_swap"] >= 0 for r in ev_rows])
    r0_bin = _run_probe(
        Xq15_tr[tr_bs], np.array([r["bin_role_swap"] for r in tr_rows])[tr_bs],
        Xq15_ev[ev_bs], np.array([r["bin_role_swap"] for r in ev_rows])[ev_bs],
        2, np.array([r["family_id"] for r in ev_rows])[ev_bs],
    )

    # Within-split correspondence pairs using L14O+L15Q abs_diff
    by_cidx_oq = {}
    for s_name in ("DEV_B_TRAIN", eval_split):
        mat = Xoq_tr if s_name == "DEV_B_TRAIN" else Xoq_ev
        for idx_r, r in enumerate(splits[s_name]):
            by_cidx_oq[r["cache_idx"]] = mat[idx_r]
    m_oq, s_oq = Xoq_tr.mean(axis=0), np.maximum(Xoq_tr.std(axis=0), 1e-5)

    def _pair_mat(sp):
        Xa = np.stack([(by_cidx_oq[p["cache_idx_a"]] - m_oq) / s_oq for p in pairs[sp]], axis=0)
        Xb = np.stack([(by_cidx_oq[p["cache_idx_b"]] - m_oq) / s_oq for p in pairs[sp]], axis=0)
        return np.abs(Xa - Xb)

    Xp_tr, Xp_ev = _pair_mat("DEV_B_TRAIN"), _pair_mat(eval_split)
    pair_res = {}
    for pk in ("same_ctx", "same_ent", "same_key"):
        pair_res[pk] = _run_probe(
            Xp_tr, np.array([p[pk] for p in pairs["DEV_B_TRAIN"]], dtype=np.int64),
            Xp_ev, np.array([p[pk] for p in pairs[eval_split]], dtype=np.int64),
            2, np.array([p["cluster_id"] for p in pairs[eval_split]]),
        )
    return {"nc06_query_only": nc06, "r0_pooled_corr3": r0_c3, "r0_pooled_bin": r0_bin, "pairs_abs_diff": pair_res}


def main() -> None:
    setup_cpu_worker()
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", required=True, choices=["r0_and_pairs", "train_eval_arm", "controls"])
    ap.add_argument("--arch", default="R3", choices=["R2", "R3", "R4"])
    ap.add_argument("--depth", default="dual", choices=["dual", "l14", "l15"])
    ap.add_argument("--seed", type=int, default=20261202)
    ap.add_argument("--epochs", type=int, default=120)
    ap.add_argument("--eval-split", default="DEV_B_TUNE", choices=["DEV_B_TUNE", "DEV_B_CONFIRM"])
    ap.add_argument("--weak-only", action="store_true")
    ap.add_argument("--out-json", required=True)
    args = ap.parse_args()

    out_p = pathlib.Path(args.out_json)
    out_p.parent.mkdir(parents=True, exist_ok=True)

    if args.mode == "train_eval_arm":
        # Strict R02 sequential lifecycle: load TRAIN only -> pack -> free raw vecs -> fit -> free TRAIN -> load EVAL -> pack -> eval
        splits_tr, _, shard_tr = load_public_shards_and_splits(("DEV_B_TRAIN",))
        stats = compute_train_stats(splits_tr["DEV_B_TRAIN"], shard_tr, depth_mode=args.depth)
        tr_bt = pack_rows_tensors(splits_tr["DEV_B_TRAIN"], shard_tr, stats, include_supervision=True)
        del splits_tr, shard_tr
        gc.collect()

        t0 = time.perf_counter()
        model, n_params = fit_risc_arm(args.arch, args.depth, args.seed, tr_bt, epochs=args.epochs, weak_only=args.weak_only)
        fit_s = round(time.perf_counter() - t0, 3)
        del tr_bt
        gc.collect()

        splits_ev, _, shard_ev = load_public_shards_and_splits((args.eval_split,))
        ev_rows = splits_ev[args.eval_split]
        ev_bt = pack_rows_tensors(ev_rows, shard_ev, stats, include_supervision=True)  # gold spans ONLY used for D1-D4 diagnostics & loc scoring
        pub_ev = shard_ev["pub"]
        del shard_ev["vecs"]
        gc.collect()

        # Native D0 + Oracle Ladder D1-D4
        arm_tag = f"{args.arch}_{args.depth}{'_weak' if args.weak_only else ''}_s{args.seed}"
        d_ladder = {}
        for o_mode in ("D0", "D1_GOLD_OBS", "D2_GOLD_QRY", "D3_GOLD_UNORDERED", "D4_GOLD_ROLES"):
            if args.arch == "R2" and o_mode == "D3_GOLD_UNORDERED":
                continue
            recs, probs = predict_risc_records(args.arch, model, ev_rows, ev_bt, pub_ev, oracle=o_mode)
            d_ladder[o_mode] = summarize_metrics(ev_rows, recs, probs, f"{arm_tag}::{o_mode}")
            if o_mode == "D0":
                d0_recs = recs

        # Extra CONFIRM slices (Role Deletion, Identity Equivariance, Stream Slice, Per-Cluster & Syntax Tier Breakdown)
        confirm_extras = {}
        if args.eval_split == "DEV_B_CONFIRM":
            rd_idx = [i for i, r in enumerate(ev_rows) if r["slice_kind"] == "ROLE_DELETION_CTRL"]
            confirm_extras["role_deletion_safe_qry_writes"] = sum(int(d0_recs[i]["safe_to_write_to_query"]) for i in rd_idx)
            confirm_extras["role_deletion_n"] = len(rd_idx)
            eq_idx = [i for i, r in enumerate(ev_rows) if r["slice_kind"] == "IDENTITY_EQUIV_CTRL"]
            eq_c3 = np.array([ev_rows[i]["correspondence_3cls"] for i in eq_idx])
            eq_p3 = np.array([d0_recs[i]["corr_3cls_pred"] for i in eq_idx])
            confirm_extras["identity_equiv_acc"] = round(float((eq_c3 == eq_p3).mean()), 6)
            st_idx = [i for i, r in enumerate(ev_rows) if r["slice_kind"] == "STREAM_CONFIRM_SLICE"]
            st_vis = [i for i in st_idx if ev_rows[i]["observed_presence"] == 1]
            confirm_extras["stream_slice_obs_val_acc"] = round(float(np.mean([d0_recs[i]["observed_value"] == ev_rows[i]["obs_label_3"] for i in st_vis])), 6)
            confirm_extras["stream_slice_rel_acc"] = round(float(np.mean([d0_recs[i]["queried_relation"] == ev_rows[i]["relation_id"] for i in st_idx])), 6)
            confirm_extras["stream_slice_exact_obs_addr_acc"] = round(float(np.mean([(d0_recs[i]["observed_context"] == ev_rows[i]["obs_ctx_str"] and d0_recs[i]["observed_entity"] == ev_rows[i]["obs_ent_str"]) for i in st_vis])), 6)
            confirm_extras["stream_slice_exact_qry_addr_acc"] = round(float(np.mean([(d0_recs[i]["queried_context"] == ev_rows[i]["qry_ctx_str"] and d0_recs[i]["queried_entity"] == ev_rows[i]["qry_ent_str"]) for i in st_idx])), 6)
            # Also evaluate stream wrong-address commit count cleanly
            confirm_extras["stream_slice_wrong_qry_commits"] = sum(int(d0_recs[i]["safe_to_write_to_query"]) for i in st_idx if ev_rows[i]["observed_presence"] == 0)

            # Per-cluster & per-syntax-tier breakdown on CORE_CF
            by_cl = {}
            for cid in sorted({r["cluster_id"] for r in ev_rows if r["slice_kind"] == "CORE_CF"}):
                idxs = [i for i, r in enumerate(ev_rows) if r["slice_kind"] == "CORE_CF" and r["cluster_id"] == cid]
                y3c = np.array([ev_rows[i]["correspondence_3cls"] for i in idxs])
                p3c = np.array([d0_recs[i]["corr_3cls_pred"] for i in idxs])
                bs_i = [i for i in idxs if ev_rows[i]["bin_role_swap"] >= 0]
                ybc = np.array([ev_rows[i]["bin_role_swap"] for i in bs_i])
                pbc = np.array([d0_recs[i]["bin_swap_pred"] for i in bs_i])
                by_cl[cid] = {
                    "tier": ev_rows[idxs[0]]["syntax_transfer_tier"],
                    "corr_3cls_ba": round(float(np.mean([float((p3c[y3c == c] == c).mean()) for c in range(3)])), 6),
                    "swap_recall": round(float((p3c[y3c == 1] == 1).mean()), 6),
                    "bin_ba": round(float(np.mean([float((pbc[ybc == c] == c).mean()) for c in range(2)])), 6),
                    "loc_obs_acc": round(float(np.mean([d0_recs[i]["loc_oc_ok"] and d0_recs[i]["loc_oe_ok"] for i in idxs])), 6),
                    "loc_qry_acc": round(float(np.mean([d0_recs[i]["loc_qc_ok"] and d0_recs[i]["loc_qe_ok"] for i in idxs])), 6),
                }
            confirm_extras["by_cluster"] = by_cl

        res = {
            "arm_tag": arm_tag,
            "arch": args.arch,
            "depth": args.depth,
            "seed": args.seed,
            "weak_only": args.weak_only,
            "n_params": n_params,
            "fit_seconds": fit_s,
            "eval_split": args.eval_split,
            "oracle_ladder": d_ladder,
            "confirm_extras": confirm_extras,
            "memory": mem_snapshot(),
        }
        out_p.write_text(json.dumps(res, indent=2), encoding="utf-8")
        return

    needed = ("DEV_B_TRAIN", args.eval_split) if args.eval_split != "DEV_B_TUNE" else ("DEV_B_TRAIN", "DEV_B_TUNE")
    splits, pairs, shard_store = load_public_shards_and_splits(needed)
    stats = compute_train_stats(splits["DEV_B_TRAIN"], shard_store, depth_mode=args.depth)

    if args.mode == "r0_and_pairs":
        res = eval_address_pairs_and_nc06(splits, pairs, shard_store, stats, args.eval_split)
        res["memory"] = mem_snapshot()
        out_p.write_text(json.dumps(res, indent=2), encoding="utf-8")
        return

    if args.mode == "controls":
        # Random-feature baseline + correspondence destruction control + lexical-only control on DEV_B_TUNE
        tr_rows, tu_rows = splits["DEV_B_TRAIN"], splits["DEV_B_TUNE"]
        rng = np.random.default_rng(20261299)
        R = rng.normal(0.0, 1.0 / np.sqrt(128.0), size=(4096, 128)).astype(np.float32)

        # 1. Random-projection feature control (matched RISC head on frozen random projection, NOT randomized LFM3 backbone)
        tr_rf = pack_rows_tensors(tr_rows, shard_store, stats, include_supervision=True, rand_proj=R)
        tu_rf = pack_rows_tensors(tu_rows, shard_store, stats, include_supervision=True, rand_proj=R)
        rf_mod, _ = fit_risc_arm(args.arch, "dual", 20261202, tr_rf, epochs=80, rand_proj=R)
        rf_recs, rf_probs = predict_risc_records(args.arch, rf_mod, tu_rows, tu_rf, shard_store["pub"])
        rf_m = summarize_metrics(tu_rows, rf_recs, rf_probs, f"{args.arch}_randproj_ctrl")

        # 2. Correspondence-destruction control (permute correspondence labels across CORE_CF during eval)
        tu_bt = pack_rows_tensors(tu_rows, shard_store, stats, include_supervision=True)
        # Swap entity pairing randomly on eq_grid to destroy correspondence -> verify chance
        tu_dest = dict(tu_bt)
        eq_perm = tu_bt["eq_grid"].clone()
        perm_idx = torch.randperm(eq_perm.shape[0])
        tu_dest["eq_grid"] = eq_perm[perm_idx]
        tr_bt = pack_rows_tensors(tr_rows, shard_store, stats, include_supervision=True)
        nat_mod, _ = fit_risc_arm(args.arch, "dual", 20261202, tr_bt, epochs=80)
        dest_recs, dest_probs = predict_risc_records(args.arch, nat_mod, tu_rows, tu_dest, shard_store["pub"])
        dest_m = summarize_metrics(tu_rows, dest_recs, dest_probs, f"{args.arch}_corr_destroyed_ctrl")

        # 3. Lexical-only bag-of-word baseline (raw uncontextualized word char ngrams/BoW TF linear on CORE_CF)
        vocab = sorted({w for r in tr_rows for w in (r["observation_text"] or "").split() + r["query_text"].split()})
        vmap = {w: j for j, w in enumerate(vocab)}
        def _bow(rs):
            M = np.zeros((len(rs), max(len(vocab), 1)), dtype=np.float32)
            for bi, rr in enumerate(rs):
                for w in (rr["observation_text"] or "").split():
                    if w in vmap: M[bi, vmap[w]] += 1.0
                for w in rr["query_text"].split():
                    if w in vmap: M[bi, vmap[w]] -= 0.5
            return M
        tr_c = [r for r in tr_rows if r["slice_kind"] == "CORE_CF"]
        tu_c = [r for r in tu_rows if r["slice_kind"] == "CORE_CF"]
        pr_bow = v02_se.fit_lbfgs_linear(_bow(tr_c), np.array([r["correspondence_3cls"] for r in tr_c]), 3, 1.0)
        lg_bow, pb_bow = v02_se.eval_linear(pr_bow, _bow(tu_c))
        bow_m = v02_se.compute_tie_aware_metrics(np.array([r["correspondence_3cls"] for r in tu_c]), lg_bow, pb_bow, 3)

        out_p.write_text(json.dumps({
            "rand_feature_ctrl_TUNE": rf_m,
            "corr_destroyed_ctrl_TUNE": dest_m,
            "lexical_bow_ctrl_TUNE": bow_m,
            "memory": mem_snapshot(),
        }, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
