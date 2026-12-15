"""
FPI-SEAM-01 · Core Runtime, Persistent All-Attempt Watchdog (1,800 CPU-s Ceiling),
Win32 DLL Threadpool Audit (<= 2 Threads), Explicitly Separated (e, d) ABI,
Family F (10-contrast conv3), Family J (242-contrast exact marginalization),
Residual MLP U_theta, External Event Validator, and Exact GF(3) Posterior Oracle.

NOTE: Thread environment variables MUST be exported BEFORE importing numpy or torch!
"""
from __future__ import annotations

import os

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["BLIS_NUM_THREADS"] = "2"
os.environ["VECLIB_MAXIMUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

import ctypes
import ctypes.wintypes as wintypes
import hashlib
import json
import math
import struct
import sys
import threading
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np
import torch
import torch.nn as nn

torch.set_num_threads(2)
try:
    torch.set_num_interop_threads(1)
except RuntimeError:
    pass

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_SEAM_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_SEAM_DIR.parent.parent
SEAM_CACHE_DIR = Path(r"D:\codex-runs\fpi-seam-01-acq-v01")
SEAM_CACHE_DIR.mkdir(parents=True, exist_ok=True)
CUM_LEDGER_PATH = SEAM_CACHE_DIR / "cumulative_all_attempts_ledger.jsonl"

CM_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-compositional-pilot-0b2bicm-v01")
CAMP3_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-portability-atlas-0b2biii-v02")
H1_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-adaptive-continuity-0b2biiih1-v01")

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-structured-acq-0b2bis-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-continuity-0b2biiih1-v01" / "scripts"))

from fpi_0a3t_env import host_ram_status, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from comp_pilot_models import LOG_PROB_FLOOR, CompositionalPlasticCTM, compose_modular_probs  # noqa: E402
from ternary_affine_witness import ALL_INPUTS, ALL_RULES, _INPUT_TO_IDX, _RULE_TABLE, eval_affine  # noqa: E402
from h1_core import exact_gf3_public_posterior, gf3_rref_rank  # noqa: E402

SEAM_CPU_CAP_S = 1800.0
AVAIL_RAM_FLOOR_MIB = 2048.0
INC_RSS_CAP_MIB = 2048.0
WALL_PHASE_CAP_S = 1800.0
M11_TRAINABLE_PARAMS = 48272

# Precomputed [243_rules, 81_inputs] exact outputs and one-hot [243, 81*3] lookup tensor
RULE_OUT_NP = np.asarray(_RULE_TABLE, dtype=np.int64)  # [243, 81]
RULE_OUT_OH_FLAT_T = torch.nn.functional.one_hot(
    torch.from_numpy(RULE_OUT_NP), num_classes=3
).to(dtype=torch.float32).reshape(243, 243)  # [243_rules, 81*3]
ALL_INPUTS_T = torch.tensor(ALL_INPUTS, dtype=torch.long)  # [81, 4]


def inspect_loaded_threadpools() -> Dict[str, Any]:
    """Query actual loaded Win32 C-DLL threadpool getters & PyTorch pool counts."""
    k32 = ctypes.WinDLL("kernel32")
    psapi = ctypes.WinDLL("psapi")
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    psapi.EnumProcessModules.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.HMODULE), wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]
    psapi.GetModuleFileNameExW.argtypes = [wintypes.HANDLE, wintypes.HMODULE, wintypes.LPWSTR, wintypes.DWORD]
    h = k32.GetCurrentProcess()
    arr = (wintypes.HMODULE * 1024)()
    cb = wintypes.DWORD()
    psapi.EnumProcessModules(h, arr, ctypes.sizeof(arr), ctypes.byref(cb))
    n = cb.value // ctypes.sizeof(wintypes.HMODULE)
    buf = ctypes.create_unicode_buffer(512)
    dlls: Dict[str, Any] = {}
    for i in range(n):
        if psapi.GetModuleFileNameExW(h, arr[i], buf, 512):
            p = buf.value
            low = p.lower()
            if any(k in low for k in ("openblas", "mkl", "iomp", "omp", "blis")):
                bname = os.path.basename(p)
                lib = ctypes.CDLL(p)
                counts: Dict[str, int] = {}
                for fn in ("scipy_openblas_get_num_threads64_", "openblas_get_num_threads", "omp_get_max_threads", "MKL_Get_Max_Threads"):
                    if hasattr(lib, fn):
                        try:
                            counts[fn] = int(getattr(lib, fn)())
                        except Exception:
                            pass
                dlls[bname] = counts
    return {
        "torch_num_threads": int(torch.get_num_threads()),
        "torch_num_interop_threads": int(torch.get_num_interop_threads()),
        "env": {k: os.environ.get(k) for k in ("CUDA_VISIBLE_DEVICES", "OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "BLIS_NUM_THREADS")},
        "native_dll_pools": dlls,
    }


def read_prior_cum_cpu_s() -> float:
    if not CUM_LEDGER_PATH.exists():
        return 0.0
    total = 0.0
    for line in CUM_LEDGER_PATH.read_text(encoding="utf-8").splitlines():
        if line.strip():
            total += float(json.loads(line).get("attempt_cpu_s", 0.0))
    return round(total, 6)


class SeamResourceAbort(RuntimeError):
    """Hard abort on any 1,800 CPU-s / RAM breach (no retries)."""


class Seam01Watchdog:
    """Persistent all-attempt 0.25s watchdog tracking every invocation under 1,800.0 CPU-s."""

    def __init__(self, *, stage_name: str, base_rss_mib: float, poll_interval_s: float = 0.25) -> None:
        self.stage_name = stage_name
        self.base_rss_mib = float(base_rss_mib)
        self.prior_cpu_s = read_prior_cum_cpu_s()
        self.poll_interval_s = float(poll_interval_s)
        self.cpu_t0 = process_cpu_seconds()
        self.wall_t0 = time.perf_counter()
        self.min_avail_ram_mib = float("inf")
        self.max_inc_rss_mib = 0.0
        self.max_cum_cpu_s = self.prior_cpu_s
        self.sample_count = 0
        self.abort_reason: Optional[str] = None
        self._lock = threading.Lock()
        self._stop_evt = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self._flushed = False
        self.threadpools = inspect_loaded_threadpools()

    def sample(self, label: str) -> Dict[str, Any]:
        avail_mib = float(host_ram_status()["avail_mib"])
        tot_rss = float(sample_process_tree_rss_mib()["total_rss_mib"])
        inc_rss = round(max(0.0, tot_rss - self.base_rss_mib), 4)
        now_cpu = process_cpu_seconds()
        attempt_cpu = round(max(0.0, now_cpu - self.cpu_t0), 4)
        cum_cpu = round(self.prior_cpu_s + attempt_cpu, 4)
        phase_wall = round(time.perf_counter() - self.wall_t0, 4)

        with self._lock:
            self.sample_count += 1
            self.min_avail_ram_mib = min(self.min_avail_ram_mib, avail_mib)
            self.max_inc_rss_mib = max(self.max_inc_rss_mib, inc_rss)
            self.max_cum_cpu_s = max(self.max_cum_cpu_s, cum_cpu)
            reasons: List[str] = []
            if avail_mib < AVAIL_RAM_FLOOR_MIB:
                reasons.append(f"avail_ram_mib={avail_mib:.2f} < {AVAIL_RAM_FLOOR_MIB:.1f}")
            if inc_rss > INC_RSS_CAP_MIB:
                reasons.append(f"inc_rss_mib={inc_rss:.2f} > {INC_RSS_CAP_MIB:.1f}")
            if cum_cpu > SEAM_CPU_CAP_S:
                reasons.append(f"cum_cpu_s={cum_cpu:.4f} > {SEAM_CPU_CAP_S:.1f}")
            if phase_wall > WALL_PHASE_CAP_S:
                reasons.append(f"phase_wall_s={phase_wall:.2f} > {WALL_PHASE_CAP_S:.1f}")
            if reasons and self.abort_reason is None:
                self.abort_reason = f"[{label}] " + "; ".join(reasons)

        if self.abort_reason is not None:
            raise SeamResourceAbort(self.abort_reason)
        return {"phase": label, "avail_ram_mib": round(avail_mib, 4), "inc_rss_mib": inc_rss, "attempt_cpu_s": attempt_cpu, "cum_cpu_s": cum_cpu}

    def start(self) -> Dict[str, Any]:
        self._stop_evt.clear()
        s = self.sample(f"Start_{self.stage_name}")

        def _loop() -> None:
            while not self._stop_evt.wait(self.poll_interval_s):
                try:
                    self.sample(f"Periodic_{self.stage_name}")
                except SeamResourceAbort:
                    break

        self._thread = threading.Thread(target=_loop, daemon=True)
        self._thread.start()
        return s

    def finish(self, *, status: str = "succeeded", error_msg: Optional[str] = None) -> Dict[str, Any]:
        self._stop_evt.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None
        try:
            self.sample(f"End_{self.stage_name}")
        except SeamResourceAbort:
            pass
        attempt_cpu = round(max(0.0, process_cpu_seconds() - self.cpu_t0), 4)
        attempt_wall = round(time.perf_counter() - self.wall_t0, 4)
        rec = {
            "stage": self.stage_name,
            "status": status,
            "error": error_msg,
            "prior_cum_cpu_s": self.prior_cpu_s,
            "attempt_cpu_s": attempt_cpu,
            "cum_cpu_s": round(self.prior_cpu_s + attempt_cpu, 4),
            "attempt_wall_s": attempt_wall,
            "eff_threads_est": round(attempt_cpu / max(attempt_wall, 1e-4), 3),
            "max_inc_rss_mib": round(self.max_inc_rss_mib, 4),
            "min_avail_ram_mib": round(self.min_avail_ram_mib, 4),
            "samples": self.sample_count,
            "threadpools": self.threadpools,
            "compliant": (
                self.abort_reason is None
                and self.min_avail_ram_mib >= AVAIL_RAM_FLOOR_MIB
                and self.max_inc_rss_mib <= INC_RSS_CAP_MIB
                and (self.prior_cpu_s + attempt_cpu) <= SEAM_CPU_CAP_S
                and self.threadpools["torch_num_threads"] <= 2
            ),
        }
        if not self._flushed:
            with CUM_LEDGER_PATH.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(rec) + "\n")
            self._flushed = True
        return rec


# ===========================================================================
# Lawful Event ABI & External Contradiction / Idempotence Validator
# ===========================================================================
@dataclass
class ExperienceEvent:
    operand_x: Tuple[int, int, int, int]
    feedback_y: Optional[int]
    authority: str  # "AUTHORIZED_PUBLIC_FB" | "WITHHELD" | "UNTRUSTED" | "CONTRADICTORY"
    context_id: int
    event_seq_id: int
    frame_meta: Optional[Dict[str, Any]] = None


@dataclass
class ExternalEventValidator:
    """
    Separately billed deterministic public-history validator (NOT accessible to U_theta!):
      - Enforces exact event_seq_id idempotence (replay vs repeated lawful evidence)
      - Enforces external authority gate (WITHHELD/UNTRUSTED/CONTRADICTORY -> reject)
      - Detects label contradiction across public operands seen so far
    """
    seen_seq_ids: set = field(default_factory=set)
    public_obs_map: Dict[Tuple[int, int, int, int], int] = field(default_factory=dict)

    def validate(self, ev: ExperienceEvent) -> Tuple[bool, str]:
        if ev.event_seq_id in self.seen_seq_ids:
            return False, "REPLAY_IDEMPOTENT_SKIP"
        if ev.authority == "CONTRADICTORY":
            return False, "MARKED_CONTRADICTORY_DEFER"
        if ev.authority != "AUTHORIZED_PUBLIC_FB" or ev.feedback_y is None:
            return False, f"AUTHORITY_DENIED:{ev.authority}"
        if ev.operand_x in self.public_obs_map and self.public_obs_map[ev.operand_x] != int(ev.feedback_y):
            return False, "PUBLIC_CONTRADICTION_DETECTED"
        # Lawful new or repeated consistent observation -> admit & record
        self.seen_seq_ids.add(int(ev.event_seq_id))
        self.public_obs_map[ev.operand_x] = int(ev.feedback_y)
        return True, "ADMITTED"

    def accounting_bytes(self) -> int:
        # 8 bytes per seq_id + 16 bytes per stored public pair
        return 8 * len(self.seen_seq_ids) + 16 * len(self.public_obs_map)


# ===========================================================================
# Separated Adaptive Organ Models (Family F & Family J)
# ===========================================================================
def encode_x_onehot12(x_int: torch.Tensor) -> torch.Tensor:
    """Encode integer tensor [..., 4] in {0,1,2} -> exact 12-dim concatenated one-hot."""
    return torch.nn.functional.one_hot(x_int.long(), num_classes=3).to(dtype=torch.float32).reshape(*x_int.shape[:-1], 12)


def project_l2_ball(v: torch.Tensor, radius: float) -> torch.Tensor:
    """Independent radial L2 ball bound: v * min(1, radius / ||v||_2)."""
    if v.shape[-1] == 0:
        return v
    if radius <= 0.0:
        return torch.zeros_like(v)
    norm = torch.sqrt(torch.sum(v * v, dim=-1, keepdim=True) + 1e-12)
    scale = torch.clamp(norm / float(radius), min=1.0)
    return v / scale


def _matched_hidden_width(e_dim: int, d_dim: int, target_params: int = M11_TRAINABLE_PARAMS) -> int:
    din = e_dim + d_dim + 12 + 3 + 3
    dout = e_dim + d_dim
    b = din + dout + 2
    c = dout - target_params
    return int(round((-b + math.sqrt(b * b - 4 * c)) / 2.0))


class SeamSeparatedOrgan(nn.Module):
    """
    Explicitly Separated Execution-Development Adaptive Organ:
      - Family F (`family="F"`): e in R^10 (five 2-contrast modular logits), Q uses pure conv3.
      - Family J (`family="J"`): e in R^242 (243-rule contrast logits relative to h0), Q marginalizes exact 243 table.
      - Update U_theta: Deterministic 2-hidden-layer GELU residual MLP matched to ~48,272 params.
      - Independent norm bounds: C_e = 12*sqrt(e_dim), C_d = 4.0 (zero global clipping!).
    """

    def __init__(self, family: str, d_dim: int, *, seed: int = 20261204) -> None:
        super().__init__()
        assert family in ("F", "J")
        assert d_dim in (0, 4, 8, 16, 32)
        self.family = family
        self.e_dim = 10 if family == "F" else 242
        self.d_dim = int(d_dim)
        self.C_e = 12.0 * math.sqrt(float(self.e_dim))
        self.C_d = 4.0
        self.step_scale_e = 6.0
        self.step_scale_d = 2.0

        din = self.e_dim + self.d_dim + 12 + 3 + 3
        dout = self.e_dim + self.d_dim
        self.hidden_width = _matched_hidden_width(self.e_dim, self.d_dim, M11_TRAINABLE_PARAMS)

        torch.manual_seed(int(seed))
        self.fc1 = nn.Linear(din, self.hidden_width)
        self.act1 = nn.GELU()
        self.fc2 = nn.Linear(self.hidden_width, self.hidden_width)
        self.act2 = nn.GELU()
        self.fc_out = nn.Linear(self.hidden_width, dout)
        # Small symmetric initialization so initial updates don't explode
        nn.init.normal_(self.fc_out.weight, mean=0.0, std=0.02)
        nn.init.zeros_(self.fc_out.bias)

    def init_state(self, batch_size: int) -> Tuple[torch.Tensor, torch.Tensor]:
        return (
            torch.zeros(batch_size, self.e_dim, dtype=torch.float32),
            torch.zeros(batch_size, self.d_dim, dtype=torch.float32),
        )

    def query_pure(self, e: torch.Tensor, qry_x_int: torch.Tensor) -> Tuple[torch.Tensor, Optional[torch.Tensor]]:
        """
        Pure side-effect-free query operator Q(e, x):
          NEVER receives d, labels, or host recurrence.
          Returns (qry_probs [N, K, 3], omega_probs [N, 5, 3] if Family F else hyp_probs [N, 243]).
        """
        N, K, _ = qry_x_int.shape
        z0 = torch.zeros(N, 1, dtype=e.dtype, device=e.device)
        if self.family == "F":
            e5 = e.view(N, 5, 2)
            logits_5x3 = torch.cat([torch.zeros(N, 5, 1, dtype=e.dtype, device=e.device), e5], dim=-1)
            om_probs = torch.softmax(logits_5x3, dim=-1)
            q_probs = compose_modular_probs(om_probs, qry_x_int)
            return q_probs, om_probs
        else:
            logits_243 = torch.cat([z0, e], dim=-1)
            hyp_probs = torch.softmax(logits_243, dim=-1)  # [N, 243]
            # O(1) exact marginalization across 81 inputs via precomputed RULE_OUT_OH_FLAT_T
            p_all81 = (hyp_probs @ RULE_OUT_OH_FLAT_T.to(device=e.device)).view(N, 81, 3)
            # Map integer coords [N, K, 4] -> base-3 index 0..80 cleanly (27*x0 + 9*x1 + 3*x2 + x3)
            x_idx = (qry_x_int[..., 0] * 27 + qry_x_int[..., 1] * 9 + qry_x_int[..., 2] * 3 + qry_x_int[..., 3]).long()
            b_idx = torch.arange(N, device=e.device).unsqueeze(1).expand(N, K)
            q_probs = p_all81[b_idx, x_idx]  # [N, K, 3]
            return q_probs, hyp_probs

    def update_step(
        self,
        e: torch.Tensor,
        d: torch.Tensor,
        x_supp_int: torch.Tensor,     # [N, 4]
        y_fb: Optional[torch.Tensor], # [N] int or None
        admit_mask: Optional[torch.Tensor] = None,  # [N] bool (False = WITHHELD / NO-OP)
    ) -> Tuple[torch.Tensor, torch.Tensor, Dict[str, Any]]:
        """
        Pure state update (e+, d+) = U_theta(e, d, xi) using source prediction p_src locked BEFORE feedback!
        If admit_mask[i] is False (or y_fb is None), guarantees exact bitwise equality (e+, d+) == (e, d).
        """
        N = int(e.shape[0])
        if y_fb is None or (admit_mask is not None and not bool(torch.any(admit_mask).item())):
            return e, d, {"mean_de_raw": 0.0, "mean_de_bounded": 0.0, "mean_dd_raw": 0.0, "e_clip_hits": 0, "d_clip_hits": 0}

        # 1. Source prediction strictly BEFORE inspecting feedback_y
        p_src, _ = self.query_pure(e, x_supp_int.unsqueeze(1))
        p_src = p_src.squeeze(1).detach()  # locked empirical prediction input to U_theta (matches event ABI!)

        x_oh = encode_x_onehot12(x_supp_int)  # [N, 12]
        y_oh = torch.nn.functional.one_hot(y_fb.long(), num_classes=3).to(dtype=torch.float32)  # [N, 3]
        inp = torch.cat([e, d, x_oh, p_src, y_oh], dim=-1) if self.d_dim > 0 else torch.cat([e, x_oh, p_src, y_oh], dim=-1)

        raw = self.fc_out(self.act2(self.fc2(self.act1(self.fc1(inp)))))
        de_raw = raw[:, : self.e_dim]
        dd_raw = raw[:, self.e_dim :]

        de = self.step_scale_e * torch.tanh(de_raw / self.step_scale_e)
        e_cand = e + de
        e_clip_hits = int((torch.linalg.norm(e_cand.detach(), dim=-1) > self.C_e).sum().item())
        e_next = project_l2_ball(e_cand, self.C_e)

        if self.d_dim > 0:
            dd = self.step_scale_d * torch.tanh(dd_raw / self.step_scale_d)
            d_cand = d + dd
            d_clip_hits = int((torch.linalg.norm(d_cand.detach(), dim=-1) > self.C_d).sum().item())
            d_next = project_l2_ball(d_cand, self.C_d)
        else:
            dd = dd_raw
            d_clip_hits = 0
            d_next = d

        if admit_mask is not None:
            m = admit_mask.unsqueeze(-1)
            e_next = torch.where(m, e_next, e)
            if self.d_dim > 0:
                d_next = torch.where(m, d_next, d)

        telemetry = {
            "mean_de_raw": float(torch.linalg.norm(de_raw.detach(), dim=-1).mean().item()),
            "mean_de_bounded": float(torch.linalg.norm((e_next - e).detach(), dim=-1).mean().item()),
            "mean_dd_raw": float(torch.linalg.norm(dd_raw.detach(), dim=-1).mean().item()) if self.d_dim > 0 else 0.0,
            "e_clip_hits": e_clip_hits,
            "d_clip_hits": d_clip_hits,
        }
        return e_next, d_next, telemetry


# ===========================================================================
# Canonical State Serialization / Explicit Restoration Codec (Gate 10)
# ===========================================================================
ORGAN_PKT_HDR = "<4sHIHH8s"  # magic(4), ver(2), seed(4), e_dim(2), d_dim(2), op_sha_prefix8(8) -> 22 bytes


def serialize_seam_state(
    e_vec: np.ndarray,
    d_vec: np.ndarray,
    *,
    seed_int: int,
    op_sha256: str,
) -> bytes:
    e32 = np.asarray(e_vec, dtype=np.float32).reshape(-1)
    d32 = np.asarray(d_vec, dtype=np.float32).reshape(-1)
    hdr = struct.pack(
        ORGAN_PKT_HDR,
        b"FSEM",
        1,
        int(seed_int),
        int(len(e32)),
        int(len(d32)),
        bytes.fromhex(op_sha256[:16]),
    )
    return hdr + e32.tobytes() + d32.tobytes()


def deserialize_seam_state(blob: bytes, *, expected_op_sha256: str) -> Tuple[np.ndarray, np.ndarray, Dict[str, Any]]:
    hdr_sz = struct.calcsize(ORGAN_PKT_HDR)
    magic, ver, seed_int, e_dim, d_dim, sha8 = struct.unpack(ORGAN_PKT_HDR, blob[:hdr_sz])
    assert magic == b"FSEM" and ver == 1
    assert sha8.hex() == expected_op_sha256[:16]
    payload = blob[hdr_sz:]
    assert len(payload) == 4 * (e_dim + d_dim)
    arr = np.frombuffer(payload, dtype=np.float32)
    return arr[:e_dim].copy(), arr[e_dim:].copy(), {"seed_int": seed_int, "e_dim": e_dim, "d_dim": d_dim}
