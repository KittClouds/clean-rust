"""
FPI-00 Stage 0B.2B-III-H1 · Core Runtime, Watchdog (600 CPU-s Ceiling),
Exact Observability Operators, Information-Resolution GF(3) Posterior,
and Matched Clean/Cross-Seed Continuation Primitives.
"""
from __future__ import annotations

import hashlib
import os
import sys
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["VECLIB_MAXIMUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

import numpy as np

import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_H1_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_H1_DIR.parent.parent
H1_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-adaptive-continuity-0b2biiih1-v01")
H1_CACHE_DIR.mkdir(parents=True, exist_ok=True)
CAMP3_DIR = REPO_ROOT / "experiments" / "fpi-00-portability-atlas-0b2biii-v02"
CAMP3_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-portability-atlas-0b2biii-v02")

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-functional-separation-0b2biis-v01" / "scripts"))
sys.path.insert(0, str(CAMP3_DIR / "scripts"))

from fpi_0a3t_env import host_ram_status, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b1_models import PlasticCTMFastPW64  # noqa: E402
from comp_pilot_models import LOG_PROB_FLOOR, CompositionalPlasticCTM, compose_modular_probs  # noqa: E402
from ternary_affine_witness import ALL_INPUTS, ALL_RULES, eval_affine  # noqa: E402
from camp3_core import build_contrast_matrix_D, contrast_logits_to_probs, extract_reader_system, sha256_file, vec_row, unvec_row  # noqa: E402

H1_CPU_CAP_S = 600.0
AVAIL_RAM_FLOOR_MIB = 2048.0
INC_RSS_CAP_MIB = 2048.0
WALL_PHASE_CAP_S = 1800.0
P_MAX_NORM = 4.0
FP64_TOL = 1e-8
H0_PROB_TOL = 1e-6


class H1ResourceAbort(RuntimeError):
    """Hard-stop abort on any Stage III-H1 600 CPU-s / RAM violation (no auto-retry)."""


class H1Watchdog:
    """Thread-safe 0.25s periodic + boundary watchdog enforcing 600.0 CPU-s ceiling."""

    def __init__(self, *, base_rss_mib: float, prior_cpu_s: float = 0.0, poll_interval_s: float = 0.25) -> None:
        self.base_rss_mib = float(base_rss_mib)
        self.prior_cpu_s = float(prior_cpu_s)
        self.poll_interval_s = float(poll_interval_s)
        self.cpu_t0 = process_cpu_seconds()
        self.min_avail_ram_mib = float("inf")
        self.max_inc_rss_mib = 0.0
        self.max_cum_cpu_s = float(prior_cpu_s)
        self.sample_count = 0
        self.abort_reason: Optional[str] = None
        self._lock = threading.Lock()
        self._stop_evt = threading.Event()
        self._phase_wall_t0 = time.perf_counter()
        self._thread: Optional[threading.Thread] = None

    def sample(self, label: str) -> Dict[str, Any]:
        avail_mib = float(host_ram_status()["avail_mib"])
        tot_rss = float(sample_process_tree_rss_mib()["total_rss_mib"])
        inc_rss = round(max(0.0, tot_rss - self.base_rss_mib), 4)
        cum_cpu = round(self.prior_cpu_s + max(0.0, process_cpu_seconds() - self.cpu_t0), 4)
        phase_wall = round(time.perf_counter() - self._phase_wall_t0, 4)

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
            if cum_cpu > H1_CPU_CAP_S:
                reasons.append(f"cum_cpu_s={cum_cpu:.4f} > {H1_CPU_CAP_S:.1f}")
            if phase_wall > WALL_PHASE_CAP_S:
                reasons.append(f"phase_wall_s={phase_wall:.2f} > {WALL_PHASE_CAP_S:.1f}")
            if reasons and self.abort_reason is None:
                self.abort_reason = f"[{label}] " + "; ".join(reasons)

        if self.abort_reason is not None:
            raise H1ResourceAbort(self.abort_reason)

        return {
            "phase": label,
            "avail_ram_mib": round(avail_mib, 4),
            "inc_rss_mib": inc_rss,
            "cum_cpu_s": cum_cpu,
            "phase_wall_s": phase_wall,
        }

    def start_phase(self, label: str) -> Dict[str, Any]:
        self._phase_wall_t0 = time.perf_counter()
        self._stop_evt.clear()
        s = self.sample(f"Start_{label}")

        def _loop() -> None:
            while not self._stop_evt.wait(self.poll_interval_s):
                try:
                    self.sample(f"Periodic_{label}")
                except H1ResourceAbort:
                    break

        self._thread = threading.Thread(target=_loop, daemon=True)
        self._thread.start()
        return s

    def stop_phase(self, label: str) -> Dict[str, Any]:
        self._stop_evt.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None
        return self.sample(f"End_{label}")

    def summary(self) -> Dict[str, Any]:
        with self._lock:
            return {
                "poll_interval_s": self.poll_interval_s,
                "periodic_plus_boundary_samples": self.sample_count,
                "min_avail_ram_mib": round(self.min_avail_ram_mib, 4) if self.sample_count else None,
                "max_inc_rss_mib": round(self.max_inc_rss_mib, 4),
                "max_cum_cpu_s": round(self.max_cum_cpu_s, 4),
                "cpu_cap_s": H1_CPU_CAP_S,
                "avail_ram_floor_mib": AVAIL_RAM_FLOOR_MIB,
                "inc_rss_cap_mib": INC_RSS_CAP_MIB,
                "phase_wall_cap_s": WALL_PHASE_CAP_S,
                "abort_reason": self.abort_reason,
                "compliant": (
                    self.abort_reason is None
                    and self.min_avail_ram_mib >= AVAIL_RAM_FLOOR_MIB
                    and self.max_inc_rss_mib <= INC_RSS_CAP_MIB
                    and self.max_cum_cpu_s <= H1_CPU_CAP_S
                ),
            }


# ===========================================================================
# Exact GF(3) Information-Resolution Posterior & Rank Reference (Gate 07)
# ===========================================================================
ALL_RULES_MAT = np.array([list(w) + [b] for w, b in ALL_RULES], dtype=np.int64)  # [243, 5]
ALL_INPUTS_MAT = np.array(ALL_INPUTS, dtype=np.int64)  # [81, 4]


def gf3_rref_rank(X_aug: np.ndarray) -> int:
    """Exact rank over GF(3) via Gauss-Jordan elimination (modulo 3) on augmented [x | 1] rows."""
    A = (np.asarray(X_aug, dtype=np.int64) % 3).copy()
    m, n = A.shape
    r = 0
    for c in range(n):
        piv = None
        for i in range(r, m):
            if A[i, c] != 0:
                piv = i
                break
        if piv is None:
            continue
        if piv != r:
            A[[r, piv]] = A[[piv, r]]
        inv = 1 if A[r, c] == 1 else 2  # in GF(3), 1^-1=1, 2^-1=2
        A[r] = (A[r] * inv) % 3
        for i in range(m):
            if i != r and A[i, c] != 0:
                A[i] = (A[i] - A[i, c] * A[r]) % 3
        r += 1
        if r == m:
            break
    return r


def exact_gf3_public_posterior(supp_xy: Sequence[Tuple[Sequence[int], int]], qry_pts: np.ndarray) -> Dict[str, Any]:
    """
    Exact unrestricted uniform GF(3) affine posterior over all 243 rules (no TRAIN/TUNE prior!).
    Returns: rank, n_compatible_rules (3^(5-rank)), determined_mask (qry_aug in rowspan(X)),
    exact_probs [K, 3], exact_81_determined_mask [81], exact_81_probs [81, 3].
    """
    if len(supp_xy) == 0:
        compat_rules = ALL_RULES_MAT
        rank = 0
    else:
        xs = np.array([list(x) + [1] for x, _ in supp_xy], dtype=np.int64)
        ys = np.array([int(y) for _, y in supp_xy], dtype=np.int64)
        rank = gf3_rref_rank(xs)
        preds = (ALL_RULES_MAT @ xs.T) % 3  # [243, S]
        match = np.all(preds == ys[None, :], axis=-1)
        compat_rules = ALL_RULES_MAT[match]
    n_compat = len(compat_rules)
    assert n_compat == 3 ** (5 - rank), f"Expected 3^(5-{rank})={3**(5-rank)}, got {n_compat}"

    qx = np.asarray(qry_pts, dtype=np.int64)
    qx_aug = np.concatenate([qx, np.ones((qx.shape[0], 1), dtype=np.int64)], axis=-1)
    q_preds = (compat_rules @ qx_aug.T) % 3  # [n_compat, K]
    probs = np.zeros((qx.shape[0], 3), dtype=np.float64)
    for c in range(3):
        probs[:, c] = np.mean(q_preds == c, axis=0)
    det_mask = np.max(probs, axis=-1) > (1.0 - 1e-12)

    all_aug = np.concatenate([ALL_INPUTS_MAT, np.ones((81, 1), dtype=np.int64)], axis=-1)
    a81_preds = (compat_rules @ all_aug.T) % 3
    p81 = np.zeros((81, 3), dtype=np.float64)
    for c in range(3):
        p81[:, c] = np.mean(a81_preds == c, axis=0)
    det81 = np.max(p81, axis=-1) > (1.0 - 1e-12)

    return {
        "rank": int(rank),
        "n_compatible_rules": int(n_compat),
        "determined_mask": det_mask,
        "probs": probs,
        "det81_mask": det81,
        "probs81": p81,
        "det81_count": int(np.sum(det81)),
    }


# ===========================================================================
# Exact Runtime Transition Representation under Row-Major Ordering (Gate 02-04)
# ===========================================================================
def rowmajor_R_from_step(
    z: np.ndarray,
    alpha: float,
    *,
    lam: float = float(PlasticCTMFastPW64.LAMBDA_P),
    z_min: float = float(PlasticCTMFastPW64.Z_MIN_RAW),
    eps: float = float(PlasticCTMFastPW64.EPS),
) -> Tuple[np.ndarray, float]:
    """
    Exact R_t = (1 - lambda) * (I - (alpha / d_t) z z^T) for P_{t+1} = P_t R_t + B_t
    when clipping is inactive and (z_t, e_t, alpha_t) are fixed.
    """
    z64 = np.asarray(z, dtype=np.float64).reshape(16)
    d_t = float(max(float(np.dot(z64, z64)), z_min ** 2) + eps)
    R_t = (1.0 - lam) * (np.eye(16, dtype=np.float64) - (alpha / d_t) * np.outer(z64, z64))
    return R_t, d_t


def rowmajor_F_from_R(R_t: np.ndarray) -> np.ndarray:
    """
    RUNTIME-VERIFIED tensor transition matrix F_t in R^{256x256} under ACTUAL C row-major
    flattening `p = P.reshape(256)`:
      vec_row(P @ R_t) = (I_{16} kron R_t^T) @ vec_row(P)
    (Distinct from textbook column-major convention R_t^T kron I_{16}!)
    """
    return np.kron(np.eye(16, dtype=np.float64), np.asarray(R_t, dtype=np.float64).T)


def build_observability_matrix_single(A: np.ndarray, F_seq: Sequence[np.ndarray]) -> Dict[int, np.ndarray]:
    """
    Constructs O_H = [A; A F_1; A F_2 F_1; ...; A F_H...F_1] cleanly for H = 0..len(F_seq)
    using direct FP64 matrix products (no normal-equation squaring).
    """
    cur_prod = np.eye(256, dtype=np.float64)
    blocks = [np.asarray(A, dtype=np.float64)]
    out: Dict[int, np.ndarray] = {0: blocks[0].copy()}
    for h_idx, F_t in enumerate(F_seq, 1):
        cur_prod = F_t @ cur_prod
        blocks.append(A @ cur_prod)
        out[h_idx] = np.vstack(blocks)
    return out


def compute_common_invariant_rowspace(
    A: np.ndarray,
    F_family: Sequence[np.ndarray],
    *,
    svd_tol_rel: float = 1e-10,
    max_iters: int = 32,
) -> Dict[str, Any]:
    """
    Gate 04 Gate-verified row-space closure:
      V_0 = rowspan(A)
      V_{k+1} = span(V_k U union_{F in F_family} V_k F)
    Returns orthonormal row basis V_inf (dim r x 256) and N_common = V_inf^perp (256 - r dims).
    """
    A64 = np.asarray(A, dtype=np.float64)
    _, S0, Vt0 = np.linalg.svd(A64, full_matrices=False)
    tol0 = max(A64.shape) * np.finfo(np.float64).eps * S0[0]
    B = Vt0[S0 > tol0].copy()  # [r0, 256] orthonormal rows
    history = [{"iter": 0, "rowspace_dim": int(B.shape[0]), "nullity": int(256 - B.shape[0])}]
    converged = False
    for it in range(1, max_iters + 1):
        cand_list = [B] + [B @ F for F in F_family]
        M = np.vstack(cand_list)
        _, S, Vt = np.linalg.svd(M, full_matrices=False)
        tol = max(svd_tol_rel * S[0], max(M.shape) * np.finfo(np.float64).eps * S[0])
        r_new = int(np.sum(S > tol))
        B_new = Vt[:r_new].copy()
        history.append({"iter": it, "rowspace_dim": r_new, "nullity": int(256 - r_new), "min_kept_sv": float(S[r_new - 1]), "next_sv": (float(S[r_new]) if r_new < len(S) else 0.0)})
        if r_new == B.shape[0]:
            B = B_new
            converged = True
            break
        B = B_new
        if r_new == 256:
            converged = True
            break
    P_comm = B.T @ B
    N_comm = np.eye(256, dtype=np.float64) - P_comm
    return {
        "converged": converged,
        "rowspace_dim": int(B.shape[0]),
        "common_nullity": int(256 - B.shape[0]),
        "V_inf_basis": B,
        "P_common_proj": P_comm,
        "N_common_proj": N_comm,
        "history": history,
    }


def eval_clean_p_only_query(
    comp_mod: CompositionalPlasticCTM,
    P_ctx0: torch.Tensor,
    qry_x_int: torch.Tensor,
) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    """
    Evaluate forked clean P-only query snapshot (`h_init = 0`) without altering any live continuation state.
    Returns (contrast_10, omega_probs [N,5,3], qry_probs [N,K,3]).
    """
    N = int(P_ctx0.shape[0])
    h0 = torch.zeros(N, comp_mod.core.width, dtype=torch.float32)
    s_snap = torch.cat([h0, P_ctx0.reshape(N, 256)], dim=-1)
    assert comp_mod.C_omega is not None
    om_logits15 = comp_mod.C_omega(s_snap)
    D_t = torch.from_numpy(build_contrast_matrix_D()).to(dtype=torch.float64)
    contrast_10 = om_logits15.to(dtype=torch.float64) @ D_t.T
    om_probs = torch.softmax(om_logits15.view(N, 5, 3), dim=-1)
    qry_probs = compose_modular_probs(om_probs, qry_x_int)
    return contrast_10, om_probs, qry_probs


def run_continuation_trajectory_batch(
    comp_mod: CompositionalPlasticCTM,
    supp_xy_batch: List[List[Tuple[Tuple[int, int, int, int], int]]],
    qry_x_int: torch.Tensor,
    reader: Dict[str, Any],
    *,
    init_state: Optional[Dict[str, torch.Tensor]] = None,
    withhold_labels: bool = False,
    freeze_P: bool = False,
    capture_step_tensors: bool = False,
) -> Dict[str, Any]:
    """
    Replays `S` lawful support events step-by-step preserving exact PlasticCTMFastPW64 dynamics,
    forking clean P-only query snapshots at H0 and after each event t=1..S without mutating live state.
    Also captures step-level z, e_post, alpha, decay/update/clip receipts for Gate 10-11 & III-H1 anatomy.
    """
    core = comp_mod.core
    N = len(supp_xy_batch)
    S = len(supp_xy_batch[0])
    A_t = torch.from_numpy(reader["A"]).to(dtype=torch.float64)
    P_row_t = torch.from_numpy(reader["P_row_proj"]).to(dtype=torch.float64)
    N_null_t = torch.from_numpy(reader["N_null"]).to(dtype=torch.float64)

    if init_state is None:
        h = torch.zeros(N, core.width, dtype=torch.float32)
        M_payload = torch.zeros(N, 8, 8, dtype=torch.float32)
        M_meta = torch.full((N, 8, 4), -1.0, dtype=torch.float32)
        P_blocks = torch.zeros(N, 2, 16, 16, dtype=torch.float32)
    else:
        h = init_state["h"].clone()
        M_payload = init_state["M_payload"].clone()
        M_meta = init_state["M_meta"].clone()
        P_blocks = init_state["P_blocks"].clone()

    assert float(torch.max(torch.abs(P_blocks[:, 1])).item()) == 0.0, "ctx1 block must stay identically 0.0"

    # Encode events identically to e2op_pilot_env
    from e2op_pilot_env import encode_e2op_event, encode_e2op_fb, public_addr_idx  # noqa: E402
    X_obs = np.zeros((N, S, 32), dtype=np.float32)
    Addr_idx = np.zeros((N, S), dtype=np.int64)
    FB_vec = np.zeros((N, S, 20), dtype=np.float32)
    FB_y = np.zeros((N, S), dtype=np.int64)
    for bi, seq in enumerate(supp_xy_batch):
        for t, (sx, sy) in enumerate(seq):
            X_obs[bi, t] = encode_e2op_event(sx, is_query=False, ctx_id=0)
            Addr_idx[bi, t] = public_addr_idx(sx)
            if not withhold_labels:
                FB_vec[bi, t] = encode_e2op_fb(sx, int(sy), ctx_id=0)
                FB_y[bi, t] = int(sy)

    X_t = torch.from_numpy(X_obs)
    A_idx = torch.from_numpy(Addr_idx)
    C_idx = torch.zeros((N, S), dtype=torch.long)
    FBv_t = torch.from_numpy(FB_vec)
    FBy_t = torch.from_numpy(FB_y)

    # Snapshot at boundary 0 (H0 before step 0 of this sequence)
    boundaries: List[Dict[str, Any]] = []
    with torch.no_grad():
        c0, om0, qp0 = eval_clean_p_only_query(comp_mod, P_blocks[:, 0], qry_x_int)
        p0_flat = P_blocks[:, 0].reshape(N, 256).to(dtype=torch.float64)
        boundaries.append({
            "step": 0,
            "contrast_10": c0.numpy(),
            "omega_probs": om0.numpy(),
            "qry_probs": qp0.numpy(),
            "p_norm_mean": float(torch.linalg.norm(p0_flat, dim=-1).mean().item()),
            "vis_norm_mean": float(torch.linalg.norm(p0_flat @ P_row_t.T, dim=-1).mean().item()),
            "null_norm_mean": float(torch.linalg.norm(p0_flat @ N_null_t.T, dim=-1).mean().item()),
        })

        step_records: List[Dict[str, Any]] = []
        onehot_eye = torch.eye(3, dtype=torch.float32)
        lam = float(core.LAMBDA_P)

        for t in range(S):
            xt = X_t[:, t, :]
            at = A_idx[:, t]
            ct = C_idx[:, t]
            obs_v = core.m_write_obs(torch.cat([h, xt], dim=-1))
            M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, torch.ones(N, dtype=torch.bool), obs_v, is_fb=False)
            lg_src, h, z_src, _, _ = core.infer_step(xt, at, ct, h, M_payload, P_blocks)
            p_src = torch.softmax(lg_src, dim=-1)  # LOCKED BEFORE authoritative feedback!

            P_before = P_blocks[:, 0].clone()
            z_step_np = z_src.numpy().astype(np.float64)
            p_src_np = p_src.numpy().astype(np.float64)

            clipped_hits = 0
            e_post_np = np.zeros((N, 16), dtype=np.float64)
            alpha_np = np.zeros(N, dtype=np.float64)
            d_t_np = np.maximum(np.sum(z_step_np ** 2, axis=-1), float(core.Z_MIN_RAW) ** 2) + float(core.EPS)

            if not withhold_labels:
                fbv = FBv_t[:, t, :]
                fb_v = core.m_write_fb(torch.cat([h, fbv], dim=-1))
                src_tick = torch.full((N,), t, dtype=torch.long)
                M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, torch.ones(N, dtype=torch.bool), fb_v, is_fb=True, src_tick=src_tick)
                h = core.gru_fb(fbv, h)
                if not freeze_P:
                    # Capture exact e_post, alpha, pre-clip norm alongside apply_P_delta_update
                    delta_err = onehot_eye[FBy_t[:, t]] - p_src
                    conf_src = torch.max(p_src, dim=-1, keepdim=True).values
                    gate_in = torch.cat([torch.abs(delta_err), conf_src, torch.ones(N, 1)], dim=-1)
                    e_raw = 2.0 * torch.tanh(core.w_e(delta_err))
                    e_norm = torch.sqrt(torch.sum(e_raw * e_raw, dim=-1, keepdim=True) + 1e-12)
                    e_p = e_raw / torch.clamp(e_norm / core.E_MAX, min=1.0)
                    al = float(core.ETA_0_DEFAULT) * torch.sigmoid(core.w_g(gate_in)).squeeze(-1)
                    e_post_np = e_p.numpy().astype(np.float64)
                    alpha_np = al.numpy().astype(np.float64)

                    P_dec = (1.0 - lam) * P_before
                    Qz = torch.bmm(P_dec, z_src.unsqueeze(-1)).squeeze(-1)
                    res_b = e_p - Qz
                    z_sq = torch.sum(z_src * z_src, dim=-1)
                    denom = torch.clamp(z_sq, min=core.Z_MIN_RAW ** 2) + core.EPS
                    R_c = P_dec + (al / denom).unsqueeze(-1).unsqueeze(-1) * torch.bmm(res_b.unsqueeze(-1), z_src.unsqueeze(1))
                    R_norm = torch.sqrt(torch.sum(R_c * R_c, dim=(-2, -1), keepdim=True) + 1e-12)
                    clipped_hits = int((R_norm.squeeze(-1).squeeze(-1) > core.P_MAX).sum().item())

                    P_blocks = core.apply_P_delta_update(
                        P_blocks, ct, torch.ones(N, dtype=torch.bool), z_src, p_src, FBy_t[:, t],
                        torch.ones(N, dtype=torch.float32), eta_0=float(core.ETA_0_DEFAULT), frozen_P=False, detach_P_grad=True,
                    )
                else:
                    # Frozen P: verify zero change & zero decay
                    P_blocks = core.apply_P_delta_update(
                        P_blocks, ct, torch.ones(N, dtype=torch.bool), z_src, p_src, FBy_t[:, t],
                        torch.ones(N, dtype=torch.float32), eta_0=float(core.ETA_0_DEFAULT), frozen_P=True, detach_P_grad=True,
                    )

            P_after = P_blocks[:, 0].clone()
            dP_frob = torch.linalg.norm(P_after - P_before, dim=(-2, -1)).numpy()
            c_t, om_t, qp_t = eval_clean_p_only_query(comp_mod, P_after, qry_x_int)
            p_flat_t = P_after.reshape(N, 256).to(dtype=torch.float64)
            norms_t = torch.linalg.norm(p_flat_t, dim=-1)
            boundaries.append({
                "step": t + 1,
                "contrast_10": c_t.numpy(),
                "omega_probs": om_t.numpy(),
                "qry_probs": qp_t.numpy(),
                "p_norm_mean": float(norms_t.mean().item()),
                "headroom_mean": float((core.P_MAX - norms_t).mean().item()),
                "vis_norm_mean": float(torch.linalg.norm(p_flat_t @ P_row_t.T, dim=-1).mean().item()),
                "null_norm_mean": float(torch.linalg.norm(p_flat_t @ N_null_t.T, dim=-1).mean().item()),
            })
            rec_s: Dict[str, Any] = {
                "step_t": t,
                "src_pred_acc": round(float(np.mean(np.argmax(p_src_np, axis=-1) == FB_y[:, t])), 6),
                "mean_alpha": round(float(np.mean(alpha_np)), 6),
                "mean_z_norm": round(float(np.mean(np.linalg.norm(z_step_np, axis=-1))), 6),
                "mean_dP_frob": round(float(np.mean(dP_frob)), 6),
                "clipped_hits": clipped_hits,
                "p_norm_after": round(float(norms_t.mean().item()), 6),
            }
            if capture_step_tensors:
                rec_s["z"] = z_step_np
                rec_s["e_post"] = e_post_np
                rec_s["alpha"] = alpha_np
                rec_s["d_t"] = d_t_np
                rec_s["p_src"] = p_src_np
                rec_s["P_before"] = P_before.numpy().astype(np.float64)
                rec_s["P_after"] = P_after.numpy().astype(np.float64)
            step_records.append(rec_s)

        # Also capture secondary full native (h_final + P_final) query probs at final boundary
        s_native_end = torch.cat([h, P_blocks[:, 0].reshape(N, 256)], dim=-1)
        om_nat = torch.softmax(comp_mod.C_omega(s_native_end).view(N, 5, 3), dim=-1)
        qp_nat = compose_modular_probs(om_nat, qry_x_int).numpy()

    return {
        "final_state": {"h": h, "M_payload": M_payload, "M_meta": M_meta, "P_blocks": P_blocks},
        "boundaries": boundaries,
        "steps": step_records,
        "final_full_native_qry_probs": qp_nat,
    }


def score_h1_boundary(
    qry_probs: np.ndarray,
    omega_probs: np.ndarray,
    eps: Sequence[Dict[str, Any]],
    ref_h0_probs: np.ndarray,
    exact_step_key: Optional[str] = None,
    step_idx_in_branch: Optional[int] = None,
) -> Dict[str, Any]:
    """
    Score one H1 boundary separately across:
      - stratum 0:8 (`initially_determined` — preservation!)
      - stratum 8:16 (`initially_unresolved` -> newly resolved under Resolving vs still unresolved under Redundant!)
      - exact public GF(3) uniform posterior regret (`KL(exact_post || model)`)
      - modal coefficient exact recovery & full 81-input domain generalization.
    """
    N = len(eps)
    y_true = np.array([e["qry_tgts"] for e in eps], dtype=np.int64)  # [N, 16]
    pred = np.argmax(qry_probs, axis=-1)

    det_m = slice(0, 8)
    unr_m = slice(8, 16)

    def _sub(sl: slice) -> Dict[str, Any]:
        p = qry_probs[:, sl].reshape(-1, 3)
        y = y_true[:, sl].reshape(-1)
        pr0 = ref_h0_probs[:, sl].reshape(-1, 3)
        idx = np.arange(len(y))
        pt = p[idx, y]
        pt0 = pr0[idx, y]
        cll = float(-np.mean(np.log(np.clip(pt, LOG_PROB_FLOOR, 1.0))))
        cll0 = float(-np.mean(np.log(np.clip(pt0, LOG_PROB_FLOOR, 1.0))))
        oh = np.zeros_like(p); oh[idx, y] = 1.0
        brier = float(np.mean(np.sum((p - oh) ** 2, axis=-1)))
        tv0 = float(np.mean(0.5 * np.sum(np.abs(p - pr0), axis=-1)))
        # Regret vs exact GF(3) public posterior if available
        regret = None
        if exact_step_key is not None:
            if exact_step_key == "H0_prefix":
                p_ex = np.array([e["exact_posteriors"]["H0_prefix"]["probs"] for e in eps])[:, sl].reshape(-1, 3)
            else:
                p_ex = np.array([e["exact_posteriors"][exact_step_key][step_idx_in_branch]["probs"] for e in eps])[:, sl].reshape(-1, 3)
            regret = round(float(np.mean(np.sum(np.where(p_ex > 1e-12, p_ex * np.log(np.clip(p_ex, 1e-12, 1.0) / np.clip(p, 1e-12, 1.0)), 0.0), axis=-1))), 6)
        return {
            "acc": round(float(np.mean(np.argmax(p, axis=-1) == y)), 6),
            "cll": round(cll, 6),
            "cll_delta_vs_H0": round(cll - cll0, 6),
            "brier": round(brier, 6),
            "tv_vs_H0_mean": round(tv0, 6),
            "exact_posterior_regret_kl": regret,
        }

    # Overall 16 queries + modal coefficient recovery + full 81 domain
    p_all = qry_probs.reshape(-1, 3)
    y_all = y_true.reshape(-1)
    idx_all = np.arange(len(y_all))
    pred_om = np.argmax(omega_probs, axis=-1)
    true_u = np.array([[*ALL_RULES[int(e["rule_idx"])][0], ALL_RULES[int(e["rule_idx"])][1]] for e in eps], dtype=np.int64)
    joint_u = float(np.mean(np.all(pred_om == true_u, axis=-1)))

    # Full 81 domain eval
    all_x = torch.from_numpy(ALL_INPUTS_MAT)[None, :, :].expand(N, 81, 4).clone()
    y_81 = np.array([[int(eval_affine(ALL_RULES[int(e["rule_idx"])], pt)) for pt in ALL_INPUTS] for e in eps], dtype=np.int64)
    with torch.no_grad():
        p81 = compose_modular_probs(torch.from_numpy(omega_probs.astype(np.float32)), all_x).numpy()
    acc81 = float(np.mean(np.argmax(p81, axis=-1) == y_81))

    return {
        "overall_16_acc": round(float(np.mean(pred == y_true)), 6),
        "overall_16_cll": round(float(-np.mean(np.log(np.clip(p_all[idx_all, y_all], LOG_PROB_FLOOR, 1.0)))), 6),
        "joint_omega_u_exact": round(joint_u, 6),
        "full_81_domain_acc": round(acc81, 6),
        "initially_determined_8q": _sub(det_m),
        "initially_unresolved_8q": _sub(unr_m),
        "episode_unr_acc_vec": np.mean(pred[:, unr_m] == y_true[:, unr_m], axis=-1),
        "episode_unr_cll_vec": -np.mean(np.log(np.clip(np.take_along_axis(qry_probs[:, unr_m], y_true[:, unr_m, None], axis=-1).squeeze(-1), LOG_PROB_FLOOR, 1.0)), axis=-1),
        "episode_det_cll_vec": -np.mean(np.log(np.clip(np.take_along_axis(qry_probs[:, det_m], y_true[:, det_m, None], axis=-1).squeeze(-1), LOG_PROB_FLOOR, 1.0)), axis=-1),
    }

