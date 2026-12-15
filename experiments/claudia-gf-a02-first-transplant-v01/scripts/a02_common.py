"""Shared CPU-enforced runtime, custody loader, modular E1/TPv2/TPv3 seam wrappers,
locked gather-permutation engine, tie-guarded evaluator, and resource ledger for CLAUDIA-GF-A02 / A02-CS.
"""
from __future__ import annotations

import copy
import ctypes
import ctypes.wintypes as wt
import datetime as dt
import hashlib
import itertools
import json
import os
import sys
import time
from collections import defaultdict
from pathlib import Path
from typing import Callable, Dict, List, Optional, Sequence, Tuple

sys.dont_write_bytecode = True

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

A02_ROOT = Path(r"C:\code land\clean-rust\experiments\claudia-gf-a02-first-transplant-v01")
RUN_ROOT = Path(r"D:\codex-runs\claudia-gf-a02-first-transplant-v01")
CL_SRC = Path(r"C:\code land\clean-rust\experiments\claudia-gf-v01\src")
A01_ROOT = Path(r"C:\code land\clean-rust\experiments\claudia-gf-a01-computational-anatomy-v01")

if str(CL_SRC) not in sys.path:
    sys.path.insert(0, str(CL_SRC))

import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402
import torch.nn.functional as F  # noqa: E402

torch.set_num_threads(2)
try:
    torch.set_num_interop_threads(1)
except RuntimeError:
    pass

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from models import hybrid_lineage as hl  # noqa: E402
from models import rgcn_lineage as rl  # noqa: E402
from models import tp_lineage as tl  # noqa: E402
import train_utils as tu  # noqa: E402

EVAL_SEED = tu.EVAL_SEED
BELOW_NORMAL_PRIORITY_CLASS = 0x4000

CUSTODY_TARGETS = {
    "e1_tp_to_rgcn": {
        "ckpt": Path(r"D:\codex-runs\claudia-gf-v01\runs\hybrid_lineage\e1_tp_to_rgcn\full\e1_tp_to_rgcn_model.pt"),
        "ckpt_sha256": "f995f456def7b5c1a2537ec2243a7c50757f53e5b7e9d0435091468a49410610",
        "ckpt_bytes": 4370409,
        "source": CL_SRC / "models" / "hybrid_lineage.py",
        "source_sha256": "d41db67bb2f0a6efb07aab17fe2a4a5dfea60ad69a8f2ebc1b6f1eb5a9f4865f",
    },
    "tp_v2": {
        "ckpt": Path(r"D:\codex-runs\claudia-gf-v01\runs\tp_lineage\tp_v2\tp_v2_model.pt"),
        "ckpt_sha256": "ea18b6e340bca24cde654af844e6a6751a383c0c6ca5f43e443a6b30adeeccac",
        "ckpt_bytes": 4346227,
        "source": CL_SRC / "models" / "tp_lineage.py",
        "source_sha256": "e96d75629965510b5743bf1254690f068408834d256ad666a8f5b4b0df0c0ac5",
    },
    "tp_v3": {
        "ckpt": Path(r"D:\codex-runs\claudia-gf-v01\runs\tp_lineage\tp_v3\tp_v3_model.pt"),
        "ckpt_sha256": "64b15fdc21d997f103affb60183c507717162b51d9d8d91040dfc7262907187e",
        "ckpt_bytes": 5378880,
        "source": CL_SRC / "models" / "tp_lineage.py",
        "source_sha256": "e96d75629965510b5743bf1254690f068408834d256ad666a8f5b4b0df0c0ac5",
    },
}

COMPOSER_KEYS = (
    "reach_edge_net.0.weight", "reach_edge_net.0.bias", "reach_edge_net.2.weight", "reach_edge_net.2.bias",
    "cont_edge_net.0.weight", "cont_edge_net.0.bias", "cont_edge_net.2.weight", "cont_edge_net.2.bias",
    "gate_edge_net.0.weight", "gate_edge_net.0.bias", "gate_edge_net.2.weight", "gate_edge_net.2.bias",
    "upstream_net.0.weight", "upstream_net.0.bias", "upstream_net.2.weight", "upstream_net.2.bias",
    "raw_gamma_r", "raw_gamma_c", "raw_cap_step", "raw_cap_total",
)


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def sha256_file(path: Path) -> str:
    return sha256_bytes(Path(path).read_bytes())


def enforce_cpu_priority_and_ram() -> dict:
    """Enforce Windows below-normal priority, 2 CPU threads, no CUDA, and >= 2 GiB free RAM."""
    RUN_ROOT.mkdir(parents=True, exist_ok=True)
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wt.HANDLE
    hproc = k32.GetCurrentProcess()
    k32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
    k32.SetPriorityClass.restype = wt.BOOL
    k32.GetPriorityClass.argtypes = [wt.HANDLE]
    k32.GetPriorityClass.restype = wt.DWORD
    ok_set = bool(k32.SetPriorityClass(hproc, BELOW_NORMAL_PRIORITY_CLASS))
    prio = int(k32.GetPriorityClass(hproc))

    class _MEMSTATUSEX(ctypes.Structure):
        _fields_ = [
            ("dwLength", wt.DWORD), ("dwMemoryLoad", wt.DWORD),
            ("ullTotalPhys", ctypes.c_uint64), ("ullAvailPhys", ctypes.c_uint64),
            ("ullTotalPageFile", ctypes.c_uint64), ("ullAvailPageFile", ctypes.c_uint64),
            ("ullTotalVirtual", ctypes.c_uint64), ("ullAvailVirtual", ctypes.c_uint64),
            ("ullAvailExtendedVirtual", ctypes.c_uint64),
        ]

    ms = _MEMSTATUSEX()
    ms.dwLength = ctypes.sizeof(_MEMSTATUSEX)
    k32.GlobalMemoryStatusEx(ctypes.byref(ms))
    avail_mib = ms.ullAvailPhys / (1024 ** 2)
    cuda_init = bool(torch.cuda.is_initialized())
    assert not cuda_init, "CUDA must remain uninitialized"
    assert prio == BELOW_NORMAL_PRIORITY_CLASS, f"Expected BELOW_NORMAL (0x4000), got {hex(prio)}"
    assert avail_mib >= 2048.0, f"Available RAM {avail_mib:.1f} MiB < 2048 MiB floor"
    rss_now, rss_peak = tu.get_process_ram_mb()
    return {
        "priority_set_ok": ok_set,
        "priority_hex": hex(prio),
        "threads": torch.get_num_threads(),
        "cuda_initialized": cuda_init,
        "host_avail_ram_mib": round(avail_mib, 2),
        "proc_rss_mib": round(rss_now, 2),
        "proc_peak_rss_mib": round(rss_peak, 2),
    }


class ResourceTracker:
    """Tracks incremental RSS and CPU/wall seconds per expedition stage."""

    def __init__(self, stage: str, task: str):
        self.stage = stage
        self.task = task
        self.env0 = enforce_cpu_priority_and_ram()
        self.t_wall0 = time.perf_counter()
        self.t_cpu0 = time.process_time()

    def finish(self, extra: Optional[dict] = None) -> dict:
        wall_s = time.perf_counter() - self.t_wall0
        cpu_s = time.process_time() - self.t_cpu0
        rss_now, rss_peak = tu.get_process_ram_mb()
        inc_peak = max(0.0, rss_peak - self.env0["proc_rss_mib"])
        rec = {
            "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
            "stage": self.stage,
            "task": self.task,
            "wall_s": round(wall_s, 3),
            "cpu_s": round(cpu_s, 3),
            "priority_hex": self.env0["priority_hex"],
            "threads": self.env0["threads"],
            "cuda_initialized": bool(torch.cuda.is_initialized()),
            "start_rss_mib": self.env0["proc_rss_mib"],
            "end_rss_mib": round(rss_now, 2),
            "peak_rss_mib": round(rss_peak, 2),
            "incremental_peak_rss_mib": round(inc_peak, 2),
            "rss_within_2gib_target": bool(inc_peak < 2048.0),
            "host_avail_start_mib": self.env0["host_avail_ram_mib"],
        }
        if extra:
            rec.update(extra)
        tu.append_jsonl(RUN_ROOT / "RESOURCE-LEDGER.jsonl", rec)
        return rec


# ---------------------------------------------------------------------------
# Custody Verification & Read-Only Model/Composer Extraction
# ---------------------------------------------------------------------------
def verify_custody() -> dict:
    report = {}
    for k, spec in CUSTODY_TARGETS.items():
        ckpt_sha = sha256_file(spec["ckpt"])
        ckpt_bytes = spec["ckpt"].stat().st_size
        src_sha = sha256_file(spec["source"])
        assert ckpt_sha == spec["ckpt_sha256"], f"{k} ckpt sha mismatch"
        assert ckpt_bytes == spec["ckpt_bytes"], f"{k} ckpt bytes mismatch"
        assert src_sha == spec["source_sha256"], f"{k} src sha mismatch"
        report[k] = {
            "ckpt_path": str(spec["ckpt"]),
            "ckpt_sha256": ckpt_sha,
            "ckpt_bytes": ckpt_bytes,
            "source_path": str(spec["source"]),
            "source_sha256": src_sha,
            "verified": True,
        }
    return report


class UnifiedTPComposer(nn.Module):
    """Extracted stateless TP composer preserving exact native semantics (1x vs 2x logits, caps)."""

    def __init__(self, *, logit_scale: float, cap_step_base: float, cap_total_base: float, default_rounds: int, c_trans: int = tl.C_TRANS):
        super().__init__()
        self.c_trans = c_trans
        self.logit_scale = float(logit_scale)
        self.cap_step_base = float(cap_step_base)
        self.cap_total_base = float(cap_total_base)
        self.default_rounds = int(default_rounds)

        self.reach_edge_net = nn.Sequential(nn.Linear(18, 48), nn.GELU(), nn.Linear(48, c_trans))
        self.cont_edge_net = nn.Sequential(nn.Linear(18, 48), nn.GELU(), nn.Linear(48, c_trans))
        self.gate_edge_net = nn.Sequential(nn.Linear(10, 32), nn.GELU(), nn.Linear(32, c_trans))
        self.upstream_net = nn.Sequential(nn.Linear(c_trans * 8 + 2, 48), nn.GELU(), nn.Linear(48, 3))
        self.raw_gamma_r = nn.Parameter(torch.zeros(1, c_trans, 1, 1))
        self.raw_gamma_c = nn.Parameter(torch.zeros(1, c_trans, 1, 1))
        self.raw_cap_step = nn.Parameter(torch.tensor(0.0))
        self.raw_cap_total = nn.Parameter(torch.tensor(0.0))

    def prepare_world(self, b: dict, ids: torch.Tensor) -> dict:
        w = tl._extract_epistemic_world(b, ids)
        U = w["U"]
        B, E, D = U.shape
        dev, dtype = ids.device, U.dtype
        kind, label, aux, pol_tok = b["tok_kind"], b["tok_label"], b["tok_aux"], b["tok_polarity"]
        ptr, mask = b["tok_ptr"], b["tok_mask"]
        p0, p1 = ptr[..., 0], ptr[..., 1]
        bi = torch.arange(B, device=dev)[:, None].expand_as(kind)

        ent_mask = (torch.arange(E, device=dev)[None, :] < b["n_ent"][:, None]).to(dtype)
        I_ent = torch.einsum("bie,bi,bif->bef", U, ent_mask, U)
        v_ent = torch.einsum("bie,bi->be", U, ent_mask)

        out_conn_open = ent_mask * (1.0 - w["nf_slot"][:, :, tl.SLOT_OUT_CONNECTED])
        out_cont_open = ent_mask * (1.0 - w["nf_slot"][:, :, tl.SLOT_OUT_CONTAINS])
        D_open_conn = torch.einsum("bie,bi,bif->bef", U, out_conn_open, U)
        D_open_cont = torch.einsum("bie,bi,bif->bef", U, out_cont_open, U)

        rel_pos, rel_neg, rel_slot = w["rel_pos"], w["rel_neg"], w["rel_slot"]
        conn_blk = ((rel_neg[..., tl.CH_CONNECTED] > 0.5) | (rel_slot[..., tl.CH_CONNECTED] > 0.5) | ((rel_pos[..., tl.CH_BLOCKED] > 0.5) & (rel_neg[..., tl.CH_BLOCKED] < 0.5))).to(dtype)
        cont_blk = ((rel_neg[..., tl.CH_CONTAINS] > 0.5) | (rel_slot[..., tl.CH_CONTAINS] > 0.5)).to(dtype)
        diag_zero = 1.0 - torch.eye(E, device=dev, dtype=dtype)[None]
        M2_conn_blk = torch.einsum("bie,bij,bjf->bef", U, conn_blk * diag_zero, U)
        M2_cont_blk = torch.einsum("bie,bij,bjf->bef", U, cont_blk * diag_zero, U)

        k_fact = abi.KIND_INDEX["FACT"]
        is_rc = mask & (kind == k_fact) & (label == abi.PRED_INDEX["CONNECTED"]) & (pol_tok == abi.POL_POS) & (p0 >= 0) & (p1 >= 0) & (p0 != p1)
        is_ct = mask & (kind == k_fact) & (label == abi.PRED_INDEX["CONTAINS"]) & (pol_tok == abi.POL_POS) & (p0 >= 0) & (p1 >= 0) & (p0 != p1)

        def _build_base_edges(sel_tok: torch.Tensor, edge_net: nn.Module) -> torch.Tensor:
            n_max = int(sel_tok.sum(1).max().item())
            if n_max == 0:
                return torch.zeros(B, self.c_trans, D, D, device=dev, dtype=dtype)
            cnt = torch.zeros(B, E, E, device=dev, dtype=dtype)
            cnt.index_put_((bi[sel_tok], p0[sel_tok], p1[sel_tok]), torch.ones_like(p0[sel_tok], dtype=dtype), accumulate=True)
            order = (sel_tok.long().cumsum(1) - 1).clamp(0, n_max - 1)
            ux = torch.zeros(B, n_max, D, device=dev, dtype=dtype)
            uy = torch.zeros(B, n_max, D, device=dev, dtype=dtype)
            inv_cnt = torch.zeros(B, n_max, device=dev, dtype=dtype)
            tmask = torch.zeros(B, n_max, device=dev, dtype=dtype)
            vx = torch.gather(U, 1, p0.clamp_min(0)[..., None].expand(-1, -1, D))
            vy = torch.gather(U, 1, p1.clamp_min(0)[..., None].expand(-1, -1, D))
            ux[bi[sel_tok], order[sel_tok]] = vx[sel_tok]
            uy[bi[sel_tok], order[sel_tok]] = vy[sel_tok]
            inv_cnt[bi[sel_tok], order[sel_tok]] = 1.0 / cnt[bi[sel_tok], p0[sel_tok], p1[sel_tok]].clamp_min(1.0)
            tmask[bi[sel_tok], order[sel_tok]] = 1.0
            bundle = tl._read_local_edge_bundle(ux, uy, w)
            weights = torch.sigmoid(self.logit_scale * edge_net(bundle)) * (tmask * inv_cnt)[..., None]
            return torch.einsum("btc,btd,bte->bcde", weights, ux, uy)

        E_reach_base = _build_base_edges(is_rc, self.reach_edge_net)
        E_cont = _build_base_edges(is_ct, self.cont_edge_net)

        k_gate = abi.KIND_INDEX["GATE"]
        is_gu = mask & (kind == k_gate) & ((label == abi.GATE_LABEL["GATE_UPSTREAM_REACH"]) | (label == abi.GATE_LABEL["GATE_UPSTREAM_CONTAINS"]))
        gu_max = max(1, int(is_gu.sum(1).max().item()))
        gu_order = (is_gu.long().cumsum(1) - 1).clamp(0, gu_max - 1)
        gu_u = torch.zeros(B, gu_max, 3, D, device=dev, dtype=dtype)
        gu_a = torch.zeros(B, gu_max, 4, device=dev, dtype=dtype)
        gu_kind = torch.zeros(B, gu_max, 2, device=dev, dtype=dtype)
        gu_mask = torch.zeros(B, gu_max, device=dev, dtype=torch.bool)
        if is_gu.any():
            for j in range(3):
                v = torch.gather(U, 1, ptr[..., j].clamp_min(0)[..., None].expand(-1, -1, D))
                v = v * (ptr[..., j] >= 0)[..., None].to(dtype)
                gu_u[bi[is_gu], gu_order[is_gu], j] = v[is_gu]
            gu_a[bi[is_gu], gu_order[is_gu], (aux[is_gu] - 1).clamp(0, 3)] = 1.0
            is_ur = (label[is_gu] == abi.GATE_LABEL["GATE_UPSTREAM_REACH"]).to(dtype)
            gu_kind[bi[is_gu], gu_order[is_gu], 0] = is_ur
            gu_kind[bi[is_gu], gu_order[is_gu], 1] = 1.0 - is_ur
            gu_mask[bi[is_gu], gu_order[is_gu]] = True

        M1_up_has_rule = torch.einsum("bga,bgd->bad", gu_a * gu_mask[..., None].to(dtype), gu_u[:, :, 0])
        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        ge_base_w = torch.einsum("bgd,bcde,bge->bgc", ge_u[:, :, 0], E_reach_base, ge_u[:, :, 1])
        same_0 = torch.einsum("bgd,bhd->bgh", ge_u[:, :, 0], ge_u[:, :, 0]) > 0.5
        same_1 = torch.einsum("bgd,bhd->bgh", ge_u[:, :, 1], ge_u[:, :, 1]) > 0.5
        same_ge = same_0 & same_1 & (ge_mask[:, :, None] & ge_mask[:, None, :])
        same_ge_cnt = same_ge.to(dtype).sum(-1, keepdim=True).clamp_min(1.0)

        w.update({
            "I_ent": I_ent, "v_ent": v_ent, "D_open_conn": D_open_conn, "D_open_cont": D_open_cont,
            "M2_conn_blk": M2_conn_blk, "M2_cont_blk": M2_cont_blk,
            "E_reach_base": E_reach_base, "E_cont": E_cont,
            "gu_u": gu_u, "gu_a": gu_a, "gu_kind": gu_kind, "gu_mask": gu_mask,
            "M1_up_has_rule": M1_up_has_rule, "ge_base_w": ge_base_w,
            "same_ge": same_ge, "same_ge_cnt": same_ge_cnt,
        })
        return w

    def _gate_edge_features(self, w: dict, M1_up: torch.Tensor) -> torch.Tensor:
        return tl.TPv2._gate_edge_features(self, w, M1_up)

    def _open_frontier_pair(self, x, y, T, I_ent, D_open, M2_blk, v_ent):
        return tl.TPv2._open_frontier_pair(self, x, y, T, I_ent, D_open, M2_blk, v_ent)

    def step_compose(self, w: dict, T_reach: torch.Tensor, T_cont: torch.Tensor, M1_up: torch.Tensor,
                     *, zero_gate_edge: bool = False) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        B, _, D = w["U"].shape
        dtype = w["U"].dtype
        gamma_r = torch.sigmoid(self.raw_gamma_r)
        gamma_c = torch.sigmoid(self.raw_gamma_c)
        cap_step = self.cap_step_base + F.softplus(self.raw_cap_step)
        cap_total = self.cap_total_base + F.softplus(self.raw_cap_total)

        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        same_ge, same_ge_cnt = w["same_ge"], w["same_ge_cnt"]
        gu_u, gu_a, gu_kind, gu_mask = w["gu_u"], w["gu_a"], w["gu_kind"], w["gu_mask"]

        if ge_mask.any() and not zero_gate_edge:
            gf = self._gate_edge_features(w, M1_up)
            g_mult = torch.sigmoid(self.logit_scale * self.gate_edge_net(gf))
            g_m_mat = torch.where(same_ge[..., None], g_mult[:, None, :, :], torch.ones_like(g_mult[:, None, :, :]))
            prod_mult = g_m_mat.prod(dim=2)
            sub_w = ((1.0 - prod_mult) / same_ge_cnt) * w["ge_base_w"] * ge_mask[..., None].to(dtype)
            E_reach_k = w["E_reach_base"] - torch.einsum("bgc,bgd,bge->bcde", sub_w, ge_u[:, :, 0], ge_u[:, :, 1])
        else:
            E_reach_k = w["E_reach_base"]

        d_reach = tl._frobenius_cap(torch.einsum("bcde,bcef->bcdf", T_reach, E_reach_k), E_reach_k, cap_step)
        T_reach = tl._frobenius_cap(E_reach_k + gamma_r * d_reach, E_reach_k, cap_total)

        d_cont = tl._frobenius_cap(torch.einsum("bcde,bcef->bcdf", T_cont, w["E_cont"]), w["E_cont"], cap_step)
        T_cont = tl._frobenius_cap(w["E_cont"] + gamma_c * d_cont, w["E_cont"], cap_total)

        if gu_mask.any():
            ux_u, uy_u = gu_u[:, :, 1], gu_u[:, :, 2]
            sr_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_reach, uy_u)
            sc_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_cont, uy_u)
            _, _, open_r = self._open_frontier_pair(ux_u, uy_u, T_reach, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
            _, _, open_c = self._open_frontier_pair(ux_u, uy_u, T_cont, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])
            kr, kc = gu_kind[:, :, 0:1], gu_kind[:, :, 1:2]
            u_in = torch.cat([
                sr_u * kr, (sr_u / (0.25 + sr_u.abs())) * kr,
                open_r * kr, (open_r / (0.25 + open_r.abs())) * kr,
                sc_u * kc, (sc_u / (0.25 + sc_u.abs())) * kc,
                open_c * kc, (open_c / (0.25 + open_c.abs())) * kc,
                gu_kind,
            ], dim=-1)
            up_scores = torch.sigmoid(self.logit_scale * self.upstream_net(u_in)) * gu_mask[..., None].to(dtype)
            M1_up = torch.einsum("bga,bgk,bgd->bkad", gu_a, up_scores, gu_u[:, :, 0]).reshape(B, 12, D)

        return T_reach, T_cont, M1_up, E_reach_k

    def compose_rounds(self, w: dict, n_rounds: Optional[int] = None, *, return_trace: bool = False,
                       zero_gate_edge: bool = False):
        B, _, D = w["U"].shape
        dev, dtype = w["U"].device, w["U"].dtype
        rounds = self.default_rounds if n_rounds is None else int(n_rounds)
        T_reach = torch.zeros(B, self.c_trans, D, D, device=dev, dtype=dtype)
        T_cont = torch.zeros(B, self.c_trans, D, D, device=dev, dtype=dtype)
        M1_up = torch.zeros(B, 12, D, device=dev, dtype=dtype)
        trace = []
        for _ in range(rounds):
            T_reach, T_cont, M1_up, E_reach_k = self.step_compose(w, T_reach, T_cont, M1_up, zero_gate_edge=zero_gate_edge)
            if return_trace:
                trace.append({"T_reach": T_reach, "T_cont": T_cont, "M1_up": M1_up, "E_reach_k": E_reach_k})
        if return_trace:
            return T_reach, T_cont, M1_up, trace
        return T_reach, T_cont, M1_up


def extract_composer(arch: str, state_dict: dict) -> UnifiedTPComposer:
    if arch == "e1":
        comp = UnifiedTPComposer(logit_scale=1.0, cap_step_base=0.5, cap_total_base=1.0, default_rounds=2)
        prefix = "tp_core."
    elif arch == "tp_v2":
        comp = UnifiedTPComposer(logit_scale=1.0, cap_step_base=0.5, cap_total_base=1.0, default_rounds=6)
        prefix = ""
    elif arch == "tp_v3":
        comp = UnifiedTPComposer(logit_scale=2.0, cap_step_base=1.5, cap_total_base=4.0, default_rounds=6)
        prefix = ""
    else:
        raise ValueError(arch)
    sub = {k: state_dict[prefix + k].clone() for k in COMPOSER_KEYS}
    comp.load_state_dict(sub, strict=True)
    comp.eval()
    return comp


def load_custody_models() -> dict:
    """Load frozen read-only parent models and extracted composers without mutating parent files."""
    e1_sd = torch.load(CUSTODY_TARGETS["e1_tp_to_rgcn"]["ckpt"], map_location="cpu", weights_only=False)
    v2_sd = torch.load(CUSTODY_TARGETS["tp_v2"]["ckpt"], map_location="cpu", weights_only=False)
    v3_sd = torch.load(CUSTODY_TARGETS["tp_v3"]["ckpt"], map_location="cpu", weights_only=False)

    e1_model = hl.E1_TPToRGCN()
    e1_model.load_state_dict(e1_sd, strict=True)
    e1_model.eval()

    tpv2_full = tl.TPv2()
    tpv2_full.load_state_dict(v2_sd, strict=True)
    tpv2_full.eval()

    tpv3_full = tl.TPv3()
    tpv3_full.load_state_dict(v3_sd, strict=True)
    tpv3_full.eval()

    return {
        "e1_model": e1_model,
        "tpv2_full": tpv2_full,
        "tpv3_full": tpv3_full,
        "comp_e1": extract_composer("e1", e1_sd),
        "comp_v2": extract_composer("tp_v2", v2_sd),
        "comp_v3": extract_composer("tp_v3", v3_sd),
        "e1_sd": e1_sd,
    }


def recompute_seam_derived(w: dict, T_reach: torch.Tensor, T_cont: torch.Tensor, M1_up: torch.Tensor, g: dict) -> Tuple[torch.Tensor, torch.Tensor]:
    """Source-exact E1._unbind_tp_onto_graph from (w, T_reach, T_cont, M1_up, g)."""
    N = g["n_cur"]
    U = w["U"][:, :N]
    B, _, D = U.shape
    dtype = U.dtype
    ent_mask = g["ent_mask"]
    pair_mask = g["pair_mask"]

    u_pos = torch.einsum("bnd,bkd->bnk", U, w["M1_pos"])
    u_neg = torch.einsum("bnd,bkd->bnk", U, w["M1_neg"])
    u_slot = torch.einsum("bnd,bkd->bnk", U, w["M1_slot"])
    u_goal = torch.einsum("bnd,bkd->bnk", U, w["M1_goal"])
    u_conf, u_comp_abs = tl._unary_conflict_and_comp_abs(u_pos, u_neg, u_slot)
    M1_up_full = torch.cat([w["M1_up_has_rule"], M1_up], dim=1)
    u_up = torch.einsum("bnd,bkd->bnk", U, M1_up_full)
    has_r, up_S, up_P, up_Pnc = u_up[..., 0:4], u_up[..., 4:8], u_up[..., 8:12], u_up[..., 12:16]
    up_dir = (u_neg[..., :4] * up_S) + (u_pos[..., :4] * has_r * (1.0 - up_P).clamp(0.0, 1.0))
    up_opp = torch.cat([up_S[..., 0:1] * up_S[..., 1:2], up_S[..., 2:3] * up_S[..., 3:4]], dim=-1)
    up_pnc = torch.cat([
        (up_P[..., :2] * (1.0 - up_Pnc[..., :2]).clamp(0.0, 1.0)).max(-1, keepdim=True).values,
        (up_P[..., 2:4] * (1.0 - up_Pnc[..., 2:4]).clamp(0.0, 1.0)).max(-1, keepdim=True).values,
    ], dim=-1)

    s_r = torch.einsum("bid,bcde,bje->bijc", U, T_reach, U)
    s_c = torch.einsum("bid,bcde,bje->bijc", U, T_cont, U)
    s_r_sat = (s_r / (0.25 + s_r.abs())).max(dim=-1, keepdim=True).values
    s_c_sat = (s_c / (0.25 + s_c.abs())).max(dim=-1, keepdim=True).values
    ux = U[:, :, None, :].expand(-1, -1, N, -1)
    uy = U[:, None, :, :].expand(-1, N, -1, -1)
    dummy = UnifiedTPComposer(logit_scale=1.0, cap_step_base=0.5, cap_total_base=1.0, default_rounds=2)
    or_tot, _, or_unblk = dummy._open_frontier_pair(ux, uy, T_reach, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
    oc_tot, _, oc_unblk = dummy._open_frontier_pair(ux, uy, T_cont, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])

    pm = pair_mask[..., None].to(dtype)
    r_max_out = (s_r * pm).max(dim=2).values
    c_max_out = (s_c * pm).max(dim=2).values

    tp_node = torch.cat([
        u_pos, u_neg, u_slot, u_goal, u_conf, u_comp_abs, u_up,
        up_dir, up_opp, up_pnc, r_max_out, c_max_out,
    ], dim=-1) * ent_mask[..., None].to(dtype)
    tp_edge = torch.cat([
        s_r, s_c, or_tot, or_unblk, oc_tot, oc_unblk, s_r_sat, s_c_sat,
    ], dim=-1) * pm
    return tp_node, tp_edge


def run_e1_recipient_from_seam(e1_model: hl.E1_TPToRGCN, b: dict, g: dict, tp_node: torch.Tensor, tp_edge: torch.Tensor,
                               rounds: Optional[int] = None) -> dict:
    """Run frozen E1 ORG-02 -> ORG-03 strictly from (b, g, tp_node, tp_edge)."""
    B, N = g["nf"].shape[0], g["n_cur"]
    tp_node_pad = torch.cat([tp_node, tp_node.new_zeros(B, rl.G_MAX, hl._N_E1_NODE)], dim=1)
    base = torch.cat([
        e1_model.ent_bias[None].expand(B, N, -1),
        e1_model.gate_bias[None].expand(B, rl.G_MAX, -1),
    ], dim=1)
    h0 = (base + e1_model.node_in(torch.cat([g["nf"], tp_node_pad], dim=-1))) * g["node_mask"][..., None]
    E = e1_model.edge_in(torch.cat([g["e_ep"], tp_edge], dim=-1)) * g["pair_mask"][..., None]
    n_rounds = e1_model.eval_rounds if rounds is None else int(rounds)
    h = h0
    for step_idx in range(n_rounds):
        h, E = e1_model.layer(h, E, g, h0=h0, step_idx=step_idx)
    E_gate = torch.einsum(
        "bgs,bgd,bge->bsde",
        g["rel"][:, N:, :N, rl.CH_EP["GS"]],
        g["rel"][:, N:, :N, rl.CH_EP["GD"]],
        e1_model.e_gate_out(h[:, N:]),
    )
    ws = {"h": h, "E": E, "E_gate": E_gate, "g": g}
    return e1_model.heads(e1_model.query_candidates(b, ws), e1_model.query_fact_queries(b, ws))


# ---------------------------------------------------------------------------
# Locked Uniform Gather Permutation Engine (Clarification #1 & #2)
# ---------------------------------------------------------------------------
S4_PERMS: List[Tuple[int, int, int, int]] = list(itertools.permutations(range(4)))


def invert_perm(perm: Sequence[int]) -> List[int]:
    inv = [0] * len(perm)
    for i, p in enumerate(perm):
        inv[p] = i
    return inv


def expand_block_perm(perm: Sequence[int], n_blocks: int = 4, offset: int = 0) -> List[int]:
    return [offset + b * 4 + int(p) for b in range(n_blocks) for p in perm]


@torch.no_grad()
def permute_composer_gather(comp: UnifiedTPComposer, pi_r: Sequence[int], pi_c: Sequence[int]) -> UnifiedTPComposer:
    """Return isolated composer copy reparameterized under z_new = z[perm], V_new = V[perm,:], W_new = W[:,perm]."""
    out = copy.deepcopy(comp)
    pr = torch.tensor(list(pi_r), dtype=torch.long)
    pc = torch.tensor(list(pi_c), dtype=torch.long)

    # Producer rows V_new = V[perm, :], c_new = c[perm]
    for net, idx in ((out.reach_edge_net[2], pr), (out.gate_edge_net[2], pr), (out.cont_edge_net[2], pc)):
        net.weight.copy_(net.weight.data[idx, :])
        net.bias.copy_(net.bias.data[idx])

    out.raw_gamma_r.copy_(out.raw_gamma_r.data[:, pr, :, :])
    out.raw_gamma_c.copy_(out.raw_gamma_c.data[:, pc, :, :])

    # Compensate downstream linear inputs W_new = W[:, perm] across disjoint upstream_net[0] cols 0:16 (r) & 16:32 (c)
    col_perm = list(range(34))
    col_perm[0:16] = expand_block_perm(pi_r, 4, 0)
    col_perm[16:32] = expand_block_perm(pi_c, 4, 16)
    cp_t = torch.tensor(col_perm, dtype=torch.long)
    out.upstream_net[0].weight.copy_(out.upstream_net[0].weight.data[:, cp_t])
    return out


@torch.no_grad()
def compensate_e1_recipient_gather(e1_model: hl.E1_TPToRGCN, pi_r: Sequence[int], pi_c: Sequence[int]) -> hl.E1_TPToRGCN:
    """Return isolated E1 copy with node_in/edge_in weights compensated as W_new = W[:, perm]."""
    out = copy.deepcopy(e1_model)
    fn = rl.F_NODE_EP
    de = rl.D_EDGE_EP
    nw = out.node_in.weight.data.clone()
    ew = out.edge_in.weight.data.clone()

    pr = list(pi_r)
    pc = list(pi_c)
    node_cols = list(range(nw.shape[1]))
    node_cols[fn + 59 : fn + 63] = [fn + 59 + p for p in pr]
    node_cols[fn + 63 : fn + 67] = [fn + 63 + p for p in pc]
    out.node_in.weight.copy_(nw[:, torch.tensor(node_cols, dtype=torch.long)])

    edge_cols = list(range(ew.shape[1]))
    edge_cols[de + 0 : de + 4] = [de + 0 + p for p in pr]
    edge_cols[de + 4 : de + 8] = [de + 4 + p for p in pc]
    edge_cols[de + 8 : de + 12] = [de + 8 + p for p in pr]
    edge_cols[de + 12 : de + 16] = [de + 12 + p for p in pr]
    edge_cols[de + 16 : de + 20] = [de + 16 + p for p in pc]
    edge_cols[de + 20 : de + 24] = [de + 20 + p for p in pc]
    out.edge_in.weight.copy_(ew[:, torch.tensor(edge_cols, dtype=torch.long)])
    return out


def gather_seam_channels(tp_node: torch.Tensor, tp_edge: torch.Tensor, pi_r: Sequence[int], pi_c: Sequence[int]) -> Tuple[torch.Tensor, torch.Tensor]:
    """Apply channel gather z_new = z[perm] directly on tp_node / tp_edge seam outputs."""
    tn = tp_node.clone()
    te = tp_edge.clone()
    pr = torch.tensor(list(pi_r), dtype=torch.long, device=tn.device)
    pc = torch.tensor(list(pi_c), dtype=torch.long, device=tn.device)
    tn[..., 59:63] = tp_node[..., 59:63][..., pr]
    tn[..., 63:67] = tp_node[..., 63:67][..., pc]
    te[..., 0:4] = tp_edge[..., 0:4][..., pr]
    te[..., 4:8] = tp_edge[..., 4:8][..., pc]
    te[..., 8:12] = tp_edge[..., 8:12][..., pr]
    te[..., 12:16] = tp_edge[..., 12:16][..., pr]
    te[..., 16:20] = tp_edge[..., 16:20][..., pc]
    te[..., 20:24] = tp_edge[..., 20:24][..., pc]
    return tn, te


# ---------------------------------------------------------------------------
# Tie-Guarded Prediction, Disaggregated Scoring & Family-Cluster Paired CIs
# ---------------------------------------------------------------------------
CLAUSE_TYPE_T = torch.as_tensor(abi.CLAUSE_TYPE)


def _tie_guarded_argmax(logits: torch.Tensor) -> Tuple[torch.Tensor, int, int]:
    """Return argmax indices with exact-tie rows replaced by -1 (refuses index-0 credit per NC-A04)."""
    mx = logits.max(dim=-1, keepdim=True).values
    tied = (logits == mx).sum(dim=-1) > 1
    zeroed = (logits.abs().sum(dim=-1) == 0.0)
    pred = logits.argmax(dim=-1)
    pred = torch.where(tied, torch.full_like(pred, -1), pred)
    return pred, int(tied.sum().item()), int(zeroed.sum().item())


@torch.no_grad()
def predict_from_forward(
    items: List[dict],
    forward_batch_fn: Callable[[dict, torch.Tensor], dict],
    *,
    batch_size: int = 48,
    id_seed: int = EVAL_SEED,
    return_logits: bool = False,
) -> Tuple[List[dict], dict, Optional[List[dict]]]:
    """Deterministic inference on public inputs (include_targets=False) with NC-A04 tie/zero guard."""
    gen = torch.Generator().manual_seed(id_seed)
    order = np.argsort([len(it["c_type"]) + len(it["q"]) for it in items], kind="stable")
    res = [None] * len(items)
    raw_logs = [None] * len(items) if return_logits else None
    tie_counts = defaultdict(int)
    zero_counts = defaultdict(int)
    ct_dev = CLAUSE_TYPE_T

    t0 = time.perf_counter()
    for s in range(0, len(items), batch_size):
        idx = order[s : s + batch_size]
        b = abi.collate([items[k] for k in idx], device="cpu", include_targets=False)
        ids = abi.make_ids(b, gen, device="cpu")
        out = forward_batch_fn(b, ids)

        cl_raw, cl_t, cl_z = _tie_guarded_argmax(out["clause"])
        cl = torch.where(ct_dev[None, None, :] == b["c_type"][..., None], cl_raw, torch.full_like(cl_raw, -1))
        pm, pm_t, pm_z = _tie_guarded_argmax(out["perm"])
        fq, fq_t, fq_z = _tie_guarded_argmax(out["fq"])
        qc, qc_t, qc_z = _tie_guarded_argmax(out["q_conflict"])
        cc, cc_t, cc_z = _tie_guarded_argmax(out["c_conflict"])

        tie_counts["clause"] += cl_t
        tie_counts["perm"] += pm_t
        tie_counts["fq"] += fq_t
        tie_counts["q_conflict"] += qc_t
        tie_counts["c_conflict"] += cc_t
        zero_counts["clause"] += cl_z
        zero_counts["fq"] += fq_z

        cl_np, pm_np, fq_np, qc_np, cc_np = cl.numpy(), pm.numpy(), fq.numpy(), qc.numpy(), cc.numpy()
        for r, k in enumerate(idx):
            C, Q = len(items[k]["c_type"]), len(items[k]["q"])
            res[k] = {
                "clause": cl_np[r, :C].astype(np.int8),
                "perm": pm_np[r, :C].astype(np.int8),
                "fq": fq_np[r, :Q].astype(np.int8),
                "q_conflict": qc_np[r, :Q].astype(np.int8),
                "c_conflict": cc_np[r, :C].astype(np.int8),
            }
            if return_logits:
                raw_logs[k] = {
                    "clause": out["clause"][r, :C].numpy(),
                    "perm": out["perm"][r, :C].numpy(),
                    "fq": out["fq"][r, :Q].numpy(),
                    "q_conflict": out["q_conflict"][r, :Q].numpy(),
                    "c_conflict": out["c_conflict"][r, :C].numpy(),
                }
    elapsed_s = time.perf_counter() - t0
    diag = {
        "ms_per_root": round(1000.0 * elapsed_s / max(1, len(items)), 4),
        "elapsed_s": round(elapsed_s, 4),
        "ties": dict(tie_counts),
        "zero_rows": dict(zero_counts),
        "total_ties": int(sum(tie_counts.values())),
    }
    return res, diag, raw_logs


def score_predictions(items: List[dict], preds: List[dict], diag: Optional[dict] = None) -> dict:
    by_mod = {}
    for mod in abi.MODULES:
        idxs = [i for i, it in enumerate(items) if it["module"] == mod]
        if idxs:
            by_mod[mod] = tu._compute_slice_metrics([items[i] for i in idxs], [preds[i] for i in idxs])
    out = {
        "pred_sha256": tu.pred_hash(preds),
        "overall": tu._compute_slice_metrics(items, preds),
        "by_module": by_mod,
    }
    if diag is not None:
        out["diag"] = diag
    if any(it["module"] == "B1_COMPLETENESS" for it in items):
        out["b1_completeness"] = tu._eval_b1_disaggregated(items, preds)
    if any(it["module"] == "B2_ROLE_BINDING" for it in items):
        out["b2_role_binding"] = tu._eval_b2_disaggregated(items, preds)
    if any(it["module"] == "B3_DEPTH" for it in items):
        out["b3_depth"] = tu._eval_b3_disaggregated(items, preds)
    if any(it["module"] == "B4_REVISION" for it in items):
        out["b4_revision"] = tu._eval_b4_disaggregated(items, preds)
    return out


def _per_root_exact_flags(items: List[dict], preds: List[dict]) -> np.ndarray:
    flags = np.zeros(len(items), dtype=np.float64)
    for i, (it, pr) in enumerate(zip(items, preds)):
        y, p = it["y_clause"].astype(np.int64), pr["clause"].astype(np.int64)
        valid = y >= 0
        cand_ok = ((p == y) | ~valid).all(1)
        yq, pq = it["y_q"].astype(np.int64), pr["fq"].astype(np.int64)
        yp, pp = it["y_perm"].astype(np.int64), pr["perm"].astype(np.int64)
        flags[i] = float(cand_ok.all() and (yq == pq).all() and (yp == pp).all())
    return flags


def paired_family_bootstrap(
    items: List[dict],
    cand_preds: List[dict],
    ref_preds: List[dict],
    margin_pp: float,
    n_boot: int = 1000,
    seed: int = 20261202,
) -> dict:
    """Family-cluster paired 95% CI on root_exact_all delta (cand - ref) in percentage points."""
    c_ok = _per_root_exact_flags(items, cand_preds)
    r_ok = _per_root_exact_flags(items, ref_preds)
    fam_map = defaultdict(list)
    for idx, it in enumerate(items):
        fam_map[it.get("family_id", idx)].append(idx)
    fams = list(fam_map.values())
    n_fam = len(fams)
    fam_diff = np.array([100.0 * (c_ok[idxs].mean() - r_ok[idxs].mean()) for idxs in fams], dtype=np.float64)
    fam_cand = np.array([100.0 * c_ok[idxs].mean() for idxs in fams], dtype=np.float64)
    fam_ref = np.array([100.0 * r_ok[idxs].mean() for idxs in fams], dtype=np.float64)
    # Weighted by cluster size
    sizes = np.array([len(idxs) for idxs in fams], dtype=np.float64)
    w_tot = sizes.sum()
    point_diff = float((fam_diff * sizes).sum() / w_tot)
    rng = np.random.default_rng(seed)
    boot = np.empty(n_boot, dtype=np.float64)
    for b in range(n_boot):
        pick = rng.integers(0, n_fam, size=n_fam)
        sw = sizes[pick]
        boot[b] = float((fam_diff[pick] * sw).sum() / sw.sum())
    lo, hi = float(np.percentile(boot, 2.5)), float(np.percentile(boot, 97.5))
    thr = -float(margin_pp)
    if lo >= thr:
        screen = "WITHIN_NONINFERIORITY_MARGIN"
    elif hi < thr:
        screen = "BELOW_MARGIN_REGRESSED"
    else:
        screen = "UNCERTAIN_AT_CURRENT_N"
    return {
        "n_roots": len(items),
        "n_families": n_fam,
        "cand_pct": round(float((fam_cand * sizes).sum() / w_tot), 4),
        "ref_pct": round(float((fam_ref * sizes).sum() / w_tot), 4),
        "delta_pp": round(point_diff, 4),
        "ci95_pp": [round(lo, 4), round(hi, 4)],
        "margin_pp": thr,
        "screen_disposition": screen,
    }


def max_logit_diff(logs_a: List[dict], logs_b: List[dict]) -> float:
    mx = 0.0
    for a, b in zip(logs_a, logs_b):
        for k in ("clause", "perm", "fq", "q_conflict", "c_conflict"):
            d = float(np.max(np.abs(a[k] - b[k])))
            if d > mx:
                mx = d
    return mx
