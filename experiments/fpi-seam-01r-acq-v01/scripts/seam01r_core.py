"""
FPI-SEAM-01R · Core Runtime, Persistent All-Attempt Watchdog (1,800 CPU-s Ceiling),
Exact Public-Evidence Target Constructor (Qry / 5-Coeff Marginals / 243 Joint),
Row-Span Identifiability Auditor, Deterministic Additive Joint Comparator,
and Complete State + Validator Custody Serialization Codec.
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

import hashlib
import json
import struct
import sys
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np
import torch
import torch.nn.functional as F

torch.set_num_threads(2)
try:
    torch.set_num_interop_threads(1)
except RuntimeError:
    pass

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_SEAM01R_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_SEAM01R_DIR.parent.parent
SEAM01R_CACHE_DIR = Path(r"D:\codex-runs\fpi-seam-01r-acq-v01")
SEAM01R_CACHE_DIR.mkdir(parents=True, exist_ok=True)
CUM01R_LEDGER_PATH = SEAM01R_CACHE_DIR / "cumulative_all_attempts_ledger.jsonl"

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-seam-01-acq-v01" / "scripts"))
import seam01_core  # noqa: E402
from seam01_core import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    AVAIL_RAM_FLOOR_MIB,
    CM_CACHE_DIR,
    H1_CACHE_DIR,
    INC_RSS_CAP_MIB,
    M11_TRAINABLE_PARAMS,
    RULE_OUT_NP,
    RULE_OUT_OH_FLAT_T,
    SEAM_CACHE_DIR as SEAM01_CACHE_DIR,
    WALL_PHASE_CAP_S,
    CompositionalPlasticCTM,
    ExperienceEvent,
    ExternalEventValidator,
    SeamSeparatedOrgan,
    compose_modular_probs,
    deserialize_seam_state,
    eval_affine,
    gf3_rref_rank,
    host_ram_status,
    inspect_loaded_threadpools,
    process_cpu_seconds,
    project_l2_ball,
    sample_process_tree_rss_mib,
    serialize_seam_state,
)
from ternary_affine_witness import _INPUT_TO_IDX  # noqa: E402

SEAM01R_CPU_CAP_S = 1800.0
BOUNDARIES_SPARSE = (2, 4, 6, 8)
BOUNDARIES_DENSE = (1, 2, 3, 4, 5, 6, 7, 8)
BETA_ADDITIVE_COMP = 8.0
ALPHA_PUBLIC_STATE = 0.2

# Precomputed [243_rules, 15] one-hot matrix over (w0, w1, w2, w3, b) in {0, 1, 2}
OMEGA_TBL_NP = np.zeros((243, 5), dtype=np.int64)
for _ri, (_w, _b) in enumerate(ALL_RULES):
    OMEGA_TBL_NP[_ri, :4] = _w
    OMEGA_TBL_NP[_ri, 4] = _b
OMEGA_OH_FLAT_NP = np.eye(3, dtype=np.float32)[OMEGA_TBL_NP].reshape(243, 15)  # [243, 15]
RULE_OUT_OH_FLAT_NP = RULE_OUT_OH_FLAT_T.numpy()  # [243, 243]


class Seam01RResourceAbort(RuntimeError):
    """Hard-stop abort on any SEAM-01R 1,800 CPU-s / RAM violation (no retries)."""


def read_prior_cum01r_cpu_s() -> float:
    if not CUM01R_LEDGER_PATH.exists():
        return 0.0
    tot = 0.0
    for ln in CUM01R_LEDGER_PATH.read_text(encoding="utf-8").splitlines():
        if ln.strip():
            tot += float(json.loads(ln).get("attempt_cpu_s", 0.0))
    return round(tot, 6)


class Seam01RWatchdog:
    """Persistent all-attempt 0.25s watchdog tracking SEAM-01R strictly under 1,800.0 CPU-s."""

    def __init__(self, *, stage_name: str, base_rss_mib: float, poll_interval_s: float = 0.25) -> None:
        self.stage_name = stage_name
        self.base_rss_mib = float(base_rss_mib)
        self.prior_cpu_s = read_prior_cum01r_cpu_s()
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
        attempt_cpu = round(max(0.0, process_cpu_seconds() - self.cpu_t0), 4)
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
            if cum_cpu > SEAM01R_CPU_CAP_S:
                reasons.append(f"cum_cpu_s={cum_cpu:.4f} > {SEAM01R_CPU_CAP_S:.1f}")
            if phase_wall > WALL_PHASE_CAP_S:
                reasons.append(f"phase_wall_s={phase_wall:.2f} > {WALL_PHASE_CAP_S:.1f}")
            if reasons and self.abort_reason is None:
                self.abort_reason = f"[{label}] " + "; ".join(reasons)

        if self.abort_reason is not None:
            raise Seam01RResourceAbort(self.abort_reason)
        return {"phase": label, "avail_ram_mib": round(avail_mib, 4), "inc_rss_mib": inc_rss, "attempt_cpu_s": attempt_cpu, "cum_cpu_s": cum_cpu}

    def start(self) -> Dict[str, Any]:
        self._stop_evt.clear()
        s = self.sample(f"Start_{self.stage_name}")

        def _loop() -> None:
            while not self._stop_evt.wait(self.poll_interval_s):
                try:
                    self.sample(f"Periodic_{self.stage_name}")
                except Seam01RResourceAbort:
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
        except Seam01RResourceAbort:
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
                and (self.prior_cpu_s + attempt_cpu) <= SEAM01R_CPU_CAP_S
                and self.threadpools["torch_num_threads"] <= 2
            ),
        }
        if not self._flushed:
            with CUM01R_LEDGER_PATH.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(rec) + "\n")
            self._flushed = True
        return rec


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        while chunk := fh.read(65536):
            h.update(chunk)
    return h.hexdigest()


# ===========================================================================
# Exact Public-Evidence Target Constructor (Gate 03)
# ===========================================================================
def compute_exact_public_targets_batch(
    supp_idx81: np.ndarray,  # [N, S] int
    supp_y: np.ndarray,      # [N, S] int
    qry_idx81: np.ndarray,   # [N, K] int
    boundaries: Sequence[int],
) -> Dict[str, np.ndarray]:
    """
    Construct exact unrestricted uniform GF(3) public-evidence targets strictly from (x_{<=t}, y_{<=t}):
      - post_qry:   [B, N, K, 3] float32
      - post_marg:  [B, N, 5, 3] float32  exact coefficient marginals p_{t,i}*(a)
      - post_joint: [B, N, 243]  float32  exact joint 243-rule posterior p_t*(h)
      - compat_cnt: [B, N]       int32    |Omega_t|
    """
    N, S = supp_idx81.shape
    K = qry_idx81.shape[1]
    B = len(boundaries)
    rule_preds = RULE_OUT_NP[:, supp_idx81].transpose(1, 0, 2)  # [N, 243, S]
    matches = (rule_preds == supp_y[:, None, :])  # [N, 243, S]

    out_qry = np.empty((B, N, K, 3), dtype=np.float32)
    out_marg = np.empty((B, N, 5, 3), dtype=np.float32)
    out_joint = np.empty((B, N, 243), dtype=np.float32)
    out_cnt = np.empty((B, N), dtype=np.int32)
    b_idx = np.arange(N)[:, None]

    for bi, b_step in enumerate(boundaries):
        if b_step == 0:
            compat = np.ones((N, 243), dtype=np.float32)
        else:
            compat = np.all(matches[:, :, :b_step], axis=-1).astype(np.float32)
        cnt = compat.sum(axis=-1)
        assert np.all(cnt >= 1.0), "Inconsistent public observation set!"
        w = compat / cnt[:, None]  # [N, 243]
        out_cnt[bi] = cnt.astype(np.int32)
        out_joint[bi] = w
        out_marg[bi] = (w @ OMEGA_OH_FLAT_NP).reshape(N, 5, 3)
        p81 = (w @ RULE_OUT_OH_FLAT_NP).reshape(N, 81, 3)
        out_qry[bi] = p81[b_idx, qry_idx81]

    return {
        "post_qry": out_qry,
        "post_marg": out_marg,
        "post_joint": out_joint,
        "compat_cnt": out_cnt,
    }


def forward_seam_objective_batch(
    m: SeamSeparatedOrgan,
    sx_t: torch.Tensor,          # [N, 8, 4]
    sy_t: torch.Tensor,          # [N, 8]
    qx_t: torch.Tensor,          # [N, K, 4]
    targets: Dict[str, np.ndarray],
    boundaries: Sequence[int],
    *,
    use_state_sup: bool = False,
    alpha_state: float = ALPHA_PUBLIC_STATE,
) -> Dict[str, Any]:
    """
    Execute 8 sequential update steps cleanly and batch query evaluation across all boundaries B at once!
    Mathematically identical to calling m.query_pure at each boundary step.
    """
    N = int(sx_t.shape[0])
    B = len(boundaries)
    b_set = set(boundaries)
    e, d = m.init_state(N)
    e_by_b: Dict[int, torch.Tensor] = {}

    for step in range(8):
        e, d, _ = m.update_step(e, d, sx_t[:, step, :], sy_t[:, step])
        st = step + 1
        if st in b_set:
            e_by_b[st] = e

    # Stack [B, N, e_dim] -> flatten [B*N, e_dim] for a single vectorized Q(e, x) pass!
    e_stack = torch.stack([e_by_b[b] for b in boundaries], dim=0)  # [B, N, e_dim]
    e_flat = e_stack.reshape(B * N, m.e_dim)
    qx_rep = qx_t.unsqueeze(0).expand(B, N, qx_t.shape[1], 4).reshape(B * N, qx_t.shape[1], 4)

    qp_flat, _ = m.query_pure(e_flat, qx_rep)  # [B*N, K, 3]
    qp_bn = qp_flat.view(B, N, qx_t.shape[1], 3)

    post_qry_t = torch.from_numpy(targets["post_qry"])  # [B, N, K, 3]
    loss_qry = -torch.sum(post_qry_t * torch.log(torch.clamp(qp_bn, 1e-12, 1.0)), dim=-1).mean()

    loss_state = torch.tensor(0.0, dtype=torch.float32)
    if use_state_sup:
        if m.family == "F":
            e5 = e_flat.view(B, N, 5, 2)
            logits_5x3 = torch.cat([torch.zeros(B, N, 5, 1, dtype=e5.dtype, device=e5.device), e5], dim=-1)
            logp_5x3 = F.log_softmax(logits_5x3, dim=-1)
            marg_t = torch.from_numpy(targets["post_marg"])  # [B, N, 5, 3]
            loss_state = -torch.sum(marg_t * logp_5x3, dim=-1).mean()
        else:
            logits_243 = torch.cat([torch.zeros(B, N, 1, dtype=e_stack.dtype, device=e_stack.device), e_stack], dim=-1)
            logp_243 = F.log_softmax(logits_243, dim=-1)
            joint_t = torch.from_numpy(targets["post_joint"])  # [B, N, 243]
            loss_state = -torch.sum(joint_t * logp_243, dim=-1).mean()

    loss_total = loss_qry + (float(alpha_state) * loss_state if use_state_sup else 0.0)
    return {
        "loss_total": loss_total,
        "loss_qry": float(loss_qry.detach().item()),
        "loss_state": float(loss_state.detach().item()),
        "qp_step8": qp_bn[-1].detach(),  # [N, K, 3] at step 8
    }


# ===========================================================================
# Gate 00 Row-Span Identifiability Auditor & Gate 09 Deterministic Baseline
# ===========================================================================
def audit_coupled_query_rowspan(
    supp_pts: Sequence[Sequence[int]],
    qry_pts: Sequence[Sequence[int]],
) -> List[bool]:
    """
    Strictly determine in GF(3)^5 whether [q, 1] lies in row_span([x_j, 1] for j in supp).
    Iff True, y(q) is uniquely determined across ALL consistent affine rules on support!
    """
    base_mat = np.array([list(p) + [1] for p in supp_pts], dtype=np.int64) % 3
    r_supp = gf3_rref_rank(base_mat)
    det_flags: List[bool] = []
    for q in qry_pts:
        aug = np.vstack([base_mat, (np.array(list(q) + [1], dtype=np.int64) % 3)[None, :]])
        det_flags.append(gf3_rref_rank(aug) == r_supp)
    return det_flags


def deterministic_additive_joint_update(
    sx_idx: np.ndarray,    # [N, S] int
    sy: np.ndarray,        # [N, S] int
    qx_idx: np.ndarray,    # [N, K] int
    boundaries: Sequence[int] = BOUNDARIES_DENSE,
    *,
    beta: float = BETA_ADDITIVE_COMP,
    apply_bound: bool = True,
) -> Dict[str, Any]:
    """
    Gate 09 Deterministic Public-Update Comparator (Family J):
      l_{t+1}(h) = l_t(h) - beta * 1[h(x_t) != y_t], l_0(h) = 0.
      Converted cleanly to J242 contrast coordinates e_h = l_{h+1} - l_0.
    """
    N, S = sx_idx.shape
    K = qx_idx.shape[1]
    C_e = 12.0 * float(np.sqrt(242.0))
    l_cur = np.zeros((N, 243), dtype=np.float32)
    b_set = set(boundaries)
    probs_by_b: Dict[int, np.ndarray] = {}
    clip_hits = 0
    max_norm = 0.0
    b_idx = np.arange(N)[:, None]

    for t in range(S):
        pred_h = RULE_OUT_NP[:, sx_idx[:, t]].T  # [N, 243]
        mismatch = (pred_h != sy[:, t][:, None]).astype(np.float32)
        l_cur = l_cur - float(beta) * mismatch
        st = t + 1
        if st in b_set:
            e = l_cur[:, 1:] - l_cur[:, :1]  # [N, 242] contrast vs h0
            norms = np.linalg.norm(e, axis=-1, keepdims=True)
            max_norm = max(max_norm, float(np.max(norms)))
            over = norms > C_e
            clip_hits += int(np.sum(over))
            if apply_bound:
                e = np.where(over, e * (C_e / np.maximum(norms, 1e-12)), e)
            logits243 = np.concatenate([np.zeros((N, 1), dtype=np.float32), e], axis=-1)
            logits243 -= np.max(logits243, axis=-1, keepdims=True)
            hyp_p = np.exp(logits243)
            hyp_p /= np.sum(hyp_p, axis=-1, keepdims=True)
            p81 = (hyp_p @ RULE_OUT_OH_FLAT_NP).reshape(N, 81, 3)
            probs_by_b[st] = p81[b_idx, qx_idx]

    return {
        "probs_by_b": probs_by_b,
        "beta": float(beta),
        "apply_bound": apply_bound,
        "C_e": round(C_e, 4),
        "max_e_norm_seen": round(max_norm, 4),
        "clip_hits": clip_hits,
    }


# ===========================================================================
# Gate 15 Full Runtime Custody Codec: (e, d) Tensor + ExternalEventValidator
# ===========================================================================
def serialize_validator_state(val: ExternalEventValidator) -> bytes:
    """Serialize seen_seq_ids (uint64[]) and public_obs_map ((idx81, y)[]) deterministically."""
    seqs = sorted(int(s) for s in val.seen_seq_ids)
    obs = sorted((_INPUT_TO_IDX[k], int(v)) for k, v in val.public_obs_map.items())
    parts = [struct.pack("<4sII", b"FVAL", len(seqs), len(obs))]
    for s in seqs:
        parts.append(struct.pack("<Q", s))
    for idx81, yv in obs:
        parts.append(struct.pack("<BB", idx81, yv))
    return b"".join(parts)


def deserialize_validator_state(blob: bytes) -> ExternalEventValidator:
    hdr_sz = struct.calcsize("<4sII")
    magic, n_seq, n_obs = struct.unpack("<4sII", blob[:hdr_sz])
    assert magic == b"FVAL"
    pos = hdr_sz
    seqs = set()
    for _ in range(n_seq):
        (s,) = struct.unpack("<Q", blob[pos : pos + 8])
        seqs.add(int(s))
        pos += 8
    obs_map: Dict[Tuple[int, int, int, int], int] = {}
    for _ in range(n_obs):
        idx81, yv = struct.unpack("<BB", blob[pos : pos + 2])
        obs_map[ALL_INPUTS[int(idx81)]] = int(yv)
        pos += 2
    assert pos == len(blob)
    return ExternalEventValidator(seen_seq_ids=seqs, public_obs_map=obs_map)


def serialize_full_custody_packet(
    e_vec: np.ndarray,
    d_vec: np.ndarray,
    val: ExternalEventValidator,
    *,
    seed_int: int,
    op_sha256: str,
) -> bytes:
    st_blob = serialize_seam_state(e_vec, d_vec, seed_int=seed_int, op_sha256=op_sha256)
    val_blob = serialize_validator_state(val)
    return struct.pack("<II", len(st_blob), len(val_blob)) + st_blob + val_blob


def deserialize_full_custody_packet(
    packet: bytes,
    *,
    expected_op_sha256: str,
) -> Tuple[np.ndarray, np.ndarray, ExternalEventValidator, Dict[str, Any]]:
    st_len, val_len = struct.unpack("<II", packet[:8])
    assert 8 + st_len + val_len == len(packet)
    e_vec, d_vec, meta = deserialize_seam_state(packet[8 : 8 + st_len], expected_op_sha256=expected_op_sha256)
    val = deserialize_validator_state(packet[8 + st_len :])
    meta["state_bytes"] = st_len
    meta["validator_blob_bytes"] = val_len
    return e_vec, d_vec, val, meta
