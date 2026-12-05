"""
FPI-00 Camp III · The Portability Atlas · Core Mathematical & Watchdog Primitives.

Includes:
- Camp3Watchdog (0.25s periodic polling + synchronous phase boundaries; 1,800 CPU-s ceiling)
- Exact Row-Major Vectorization & Kronecker Algebra: vec(G_out @ P @ G_in^-1) = kron(G_out, G_in^-T) @ vec(P)
- Exact 10x15 Contrast Matrix D, Reader A_s = D W_{s,P}, c_s = D (W_{s,h} h_init + b_s)
- Minimum-Norm Reader Bridge (G09) & Norm-Constrained Hybrid Bridge (G10) with explicit reachability & P_max=4.0 rejection
- Alignment Fitters: Signed Permutation (G02), Uncentered FP64 Orthogonal Procrustes (G03-G05),
  Alternating 2-Sided Matrix Fit (G06), Condition-Bounded Nonorthogonal GL (G07), Vectorized Centered Ridge (G08).
"""
from __future__ import annotations

import hashlib
import os
import sys
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_CAMP3_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_CAMP3_DIR.parent.parent

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
from fpi_0a3t_env import host_ram_status, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402

CPU_CAP_S = 1800.0
AVAIL_RAM_FLOOR_MIB = 2048.0
INC_RSS_CAP_MIB = 2048.0
WALL_PHASE_CAP_S = 1800.0
P_MAX_NORM = 4.0
FP64_TOL = 1e-8
H0_EXEC_TOL = 1e-6


class Camp3ResourceAbort(RuntimeError):
    """Hard-stop abort on any Camp III resource violation (no automatic retry)."""


class Camp3Watchdog:
    """Thread-safe 0.25s periodic + synchronous boundary resource watchdog."""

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
            if cum_cpu > CPU_CAP_S:
                reasons.append(f"cum_cpu_s={cum_cpu:.4f} > {CPU_CAP_S:.1f}")
            if phase_wall > WALL_PHASE_CAP_S:
                reasons.append(f"phase_wall_s={phase_wall:.2f} > {WALL_PHASE_CAP_S:.1f}")
            if reasons and self.abort_reason is None:
                self.abort_reason = f"[{label}] " + "; ".join(reasons)

        if self.abort_reason is not None:
            raise Camp3ResourceAbort(self.abort_reason)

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
                except Camp3ResourceAbort:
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
                "cpu_cap_s": CPU_CAP_S,
                "avail_ram_floor_mib": AVAIL_RAM_FLOOR_MIB,
                "inc_rss_cap_mib": INC_RSS_CAP_MIB,
                "phase_wall_cap_s": WALL_PHASE_CAP_S,
                "abort_reason": self.abort_reason,
                "compliant": (
                    self.abort_reason is None
                    and self.min_avail_ram_mib >= AVAIL_RAM_FLOOR_MIB
                    and self.max_inc_rss_mib <= INC_RSS_CAP_MIB
                    and self.max_cum_cpu_s <= CPU_CAP_S
                ),
            }


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as fh:
        while chunk := fh.read(65536):
            h.update(chunk)
    return h.hexdigest()


# ===========================================================================
# Exact Vectorization, Contrast Matrix D (10x15) & Reader Factorization (M3/M4)
# ===========================================================================
def build_contrast_matrix_D() -> np.ndarray:
    """
    10 x 15 contrast matrix D subtracting reference logit 0 within each of 5 ternary groups:
      [l_1 - l_0, l_2 - l_0] per group -> full softmax(l) recovery without common-logit shift gauge.
    """
    D3 = np.array([[-1.0, 1.0, 0.0], [-1.0, 0.0, 1.0]], dtype=np.float64)
    return np.kron(np.eye(5, dtype=np.float64), D3)  # [10, 15]


def contrast_logits_to_probs(r: np.ndarray) -> np.ndarray:
    """Convert 10-dim contrast logits [..., 10] back to exact 5x3 softmax probabilities."""
    shape_prefix = r.shape[:-1]
    r5 = r.reshape(*shape_prefix, 5, 2)
    z0 = np.zeros((*shape_prefix, 5, 1), dtype=np.float64)
    full_logits = np.concatenate([z0, r5], axis=-1)
    mx = np.max(full_logits, axis=-1, keepdims=True)
    ex = np.exp(full_logits - mx)
    return ex / np.sum(ex, axis=-1, keepdims=True)


def extract_reader_system(comp_mod: Any, h_init: Optional[np.ndarray] = None) -> Dict[str, Any]:
    """
    Extract exact FP64 reader system r_s = A_s p_s + c_s for p_s = vec_row(P_s) (256-dim),
    using C_omega: Linear(320, 15) where first 64 cols read h and last 256 cols read vec_row(P).
    """
    W = comp_mod.C_omega.weight.detach().cpu().numpy().astype(np.float64)  # [15, 320]
    b = comp_mod.C_omega.bias.detach().cpu().numpy().astype(np.float64)    # [15]
    W_h = W[:, :64]
    W_P = W[:, 64:]
    D = build_contrast_matrix_D()
    A = D @ W_P  # [10, 256]
    h0 = np.zeros(64, dtype=np.float64) if h_init is None else np.asarray(h_init, dtype=np.float64)
    c = D @ (W_h @ h0 + b)  # [10]

    U, S, Vt = np.linalg.svd(A, full_matrices=False)
    tol = max(A.shape) * np.finfo(np.float64).eps * (S[0] if len(S) else 1.0)
    rank = int(np.sum(S > tol))
    S_inv = np.zeros_like(S)
    S_inv[:rank] = 1.0 / S[:rank]
    A_pinv = (Vt.T * S_inv) @ U.T  # [256, 10]
    P_row_proj = Vt[:rank].T @ Vt[:rank]  # [256, 256] projector onto row space of A
    N_null = np.eye(256, dtype=np.float64) - P_row_proj
    left_proj = U[:, :rank] @ U[:, :rank].T  # [10, 10] range(A) projector

    return {
        "W_P": W_P,
        "W_h": W_h,
        "b": b,
        "D": D,
        "A": A,
        "c": c,
        "U": U,
        "S": S,
        "Vt": Vt,
        "svd_tol": float(tol),
        "rank": rank,
        "nullity": 256 - rank,
        "cond": float(S[0] / S[rank - 1]) if rank > 0 else float("inf"),
        "A_pinv": A_pinv,
        "P_row_proj": P_row_proj,
        "N_null": N_null,
        "left_range_proj": left_proj,
    }


def vec_row(P: np.ndarray) -> np.ndarray:
    """Row-major flattening [..., 16, 16] -> [..., 256]."""
    return np.asarray(P, dtype=np.float64).reshape(*P.shape[:-2], 256)


def unvec_row(p: np.ndarray) -> np.ndarray:
    """Row-major reshape [..., 256] -> [..., 16, 16]."""
    return np.asarray(p, dtype=np.float64).reshape(*p.shape[:-1], 16, 16)


def gauge_operator_T_rowmajor(G_out: np.ndarray, G_in: np.ndarray, *, nonorthogonal_gin: bool = False) -> np.ndarray:
    """
    Exact row-major matrix representation T in R^{256x256} for P_R = G_out @ P_D @ G_in^{-1}:
      For orthogonal G_in: G_in^{-1} = G_in^T -> (G_in^{-1})^T = G_in, so T = kron(G_out, G_in).
      For general invertible G_in: T = kron(G_out, inv(G_in).T).
    Verify: (T @ P.reshape(256)).reshape(16, 16) == G_out @ P @ inv(G_in).
    """
    if nonorthogonal_gin:
        M = np.linalg.inv(G_in).T
    else:
        M = G_in
    return np.kron(np.asarray(G_out, dtype=np.float64), np.asarray(M, dtype=np.float64))


# ===========================================================================
# Gates 06 & 07: Exact Min-Norm Reader Bridge & Hybrid Gauge-Reader Bridge
# ===========================================================================
def compile_reader_bridge_single(
    p_D: np.ndarray,
    reader_D: Dict[str, Any],
    reader_R: Dict[str, Any],
    *,
    p_max: float = P_MAX_NORM,
    reach_tol: float = 1e-7,
) -> Dict[str, Any]:
    """
    Gate 06 exact min-norm compilation:
      v = A_D p_D + c_D - c_R
      p_0 = A_R^+ v
      Exact reachability: ||(I - A_R A_R^+) v|| <= reach_tol
      Norm ceiling: ||p_0||_2 <= p_max (default 4.0); NEVER clip infeasible!
    """
    p_D_64 = np.asarray(p_D, dtype=np.float64).reshape(256)
    if not np.all(np.isfinite(p_D_64)):
        return {"admissible": False, "reason": "nonfinite_input", "p_0": None}
    r_D = reader_D["A"] @ p_D_64 + reader_D["c"]
    v = r_D - reader_R["c"]
    reach_res = float(np.linalg.norm(v - reader_R["left_range_proj"] @ v))
    p_0 = reader_R["A_pinv"] @ v
    p_0_norm = float(np.linalg.norm(p_0))
    reachable = reach_res <= reach_tol
    norm_ok = (p_0_norm <= p_max) and bool(np.all(np.isfinite(p_0)))

    # Check FP32 cast residual cleanly as well
    p_0_f32 = p_0.astype(np.float32).astype(np.float64)
    r_R_f32 = reader_R["A"] @ p_0_f32 + reader_R["c"]
    logit_err_f32 = float(np.max(np.abs(r_R_f32 - r_D)))

    admissible = reachable and norm_ok
    reason = "PASS" if admissible else ("UNREACHABLE" if not reachable else "NORM_INFEASIBLE")
    return {
        "admissible": bool(admissible),
        "reason": reason,
        "reachable": bool(reachable),
        "reach_residual": reach_res,
        "p_0_norm": p_0_norm,
        "norm_ok": bool(norm_ok),
        "logit_contrast_err_fp32": logit_err_f32,
        "p_0": (p_0.astype(np.float32) if admissible else None),
    }


def compile_hybrid_bridge_single(
    p_D: np.ndarray,
    p_gauge: np.ndarray,
    reader_D: Dict[str, Any],
    reader_R: Dict[str, Any],
    *,
    p_max: float = P_MAX_NORM,
    reach_tol: float = 1e-7,
) -> Dict[str, Any]:
    """
    Gate 07 Norm-Constrained Hybrid Bridge:
      p_0 = A_R^+ (A_D p_D + c_D - c_R)
      If admissible (||p_0|| <= p_max and reachable):
        R_N = sqrt(max(0, p_max^2 - ||p_0||^2))
        n_g = N_R @ p_gauge
        p_hybrid = p_0 + min(1, R_N / ||n_g||) * n_g
    """
    rb = compile_reader_bridge_single(p_D, reader_D, reader_R, p_max=p_max, reach_tol=reach_tol)
    if not rb["admissible"]:
        return {**rb, "p_hybrid": None, "null_scale": 0.0, "null_norm_before": 0.0, "null_norm_kept": 0.0}
    p_0_64 = rb["p_0"].astype(np.float64)
    p_g_64 = np.asarray(p_gauge, dtype=np.float64).reshape(256)
    n_g = reader_R["N_null"] @ p_g_64
    n_g_norm = float(np.linalg.norm(n_g))
    R_N = float(np.sqrt(max(0.0, p_max * p_max - float(np.dot(p_0_64, p_0_64)))))
    if n_g_norm <= 1e-12:
        p_h = p_0_64
        scale = 1.0
    else:
        scale = min(1.0, R_N / n_g_norm)
        p_h = p_0_64 + scale * n_g
    p_h_norm = float(np.linalg.norm(p_h))
    # Tiny FP32 rounding headroom check: shrink scale by (1 - 1e-6) only if exact boundary norm >= p_max
    p_h_f32 = p_h.astype(np.float32)
    if float(np.linalg.norm(p_h_f32)) > p_max and n_g_norm > 1e-12:
        scale_safe = scale * (1.0 - 1e-5)
        p_h = p_0_64 + scale_safe * n_g
        p_h_f32 = p_h.astype(np.float32)
        p_h_norm = float(np.linalg.norm(p_h_f32))
        scale = scale_safe
    return {
        "admissible": True,
        "reason": "PASS",
        "p_0_norm": rb["p_0_norm"],
        "null_budget_R_N": R_N,
        "null_norm_before": n_g_norm,
        "null_norm_kept": float(np.linalg.norm(p_h - p_0_64)),
        "null_scale": float(scale),
        "p_hybrid_norm_fp32": float(np.linalg.norm(p_h_f32)),
        "p_hybrid": p_h_f32,
    }


# ===========================================================================
# Gate 05 Alignment Fitters (Uncentered FP64, Deterministic Conventions)
# ===========================================================================
def fit_orthogonal_procrustes(X_src: np.ndarray, Y_tgt: np.ndarray) -> Dict[str, Any]:
    """
    Solve min_{G^T G = I} || Y_tgt - X_src @ G^T ||_F^2 in FP64
    (meaning G @ x_src approx y_tgt for column vectors x_src, y_tgt).
    Cross-cov C = Y_tgt.T @ X_src (d x d); C = U S Vt -> G = U @ Vt (unconstrained O(d)).
    Also enforces deterministic SVD sign convention via max-abs element per column of U.
    """
    X = np.asarray(X_src, dtype=np.float64)
    Y = np.asarray(Y_tgt, dtype=np.float64)
    C = Y.T @ X  # [16, 16]
    U, S, Vt = np.linalg.svd(C, full_matrices=True)
    # Deterministic sign convention for degenerate singular vectors
    for k in range(U.shape[1]):
        idx = int(np.argmax(np.abs(U[:, k])))
        if U[idx, k] < 0.0:
            U[:, k] *= -1.0
            Vt[k, :] *= -1.0
    G = U @ Vt
    assert np.allclose(G.T @ G, np.eye(G.shape[0]), atol=1e-10)
    pred = X @ G.T
    num = float(np.sum((Y - pred) ** 2))
    den = float(np.sum(Y ** 2))
    return {
        "G": G,
        "cross_cov_svals": S.tolist(),
        "det": float(np.linalg.det(G)),
        "fit_rel_sq_err": num / max(den, 1e-30),
        "fit_rel_rms_err": float(np.sqrt(num / max(den, 1e-30))),
    }


def _hungarian_min_cost(cost: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    """
    Exact polynomial-time O(n^3) Hungarian minimum-weight bipartite assignment (Kuhn-Munkres)
    for square matrices in pure NumPy (removes any external scipy dependency).
    """
    C = np.asarray(cost, dtype=np.float64)
    n = C.shape[0]
    assert C.shape == (n, n)
    u = np.zeros(n + 1, dtype=np.float64)
    v = np.zeros(n + 1, dtype=np.float64)
    p = np.zeros(n + 1, dtype=np.int64)
    way = np.zeros(n + 1, dtype=np.int64)
    for i in range(1, n + 1):
        p[0] = i
        j0 = 0
        minv = np.full(n + 1, float("inf"), dtype=np.float64)
        used = np.zeros(n + 1, dtype=bool)
        while True:
            used[j0] = True
            i0 = int(p[j0])
            delta = float("inf")
            j1 = 0
            for j in range(1, n + 1):
                if not used[j]:
                    cur = C[i0 - 1, j - 1] - u[i0] - v[j]
                    if cur < minv[j]:
                        minv[j] = cur
                        way[j] = j0
                    if minv[j] < delta:
                        delta = minv[j]
                        j1 = j
            for j in range(n + 1):
                if used[j]:
                    u[int(p[j])] += delta
                    v[j] -= delta
                else:
                    minv[j] -= delta
            j0 = j1
            if p[j0] == 0:
                break
        while True:
            j1 = int(way[j0])
            p[j0] = p[j1]
            j0 = j1
            if j0 == 0:
                break
    row_for_col = p[1:] - 1
    rows = row_for_col
    cols = np.arange(n, dtype=np.int64)
    order = np.argsort(rows)
    return rows[order], cols[order]


def fit_signed_permutation(X_src: np.ndarray, Y_tgt: np.ndarray) -> Dict[str, Any]:
    """
    G02 Signed-Permutation Alignment: maximize trace(S @ C) over 16x16 signed permutation matrices S
    equivalent to min_{S in B_16} ||Y_tgt - X_src @ S^T||_F^2!
    For each coordinate pair (r, c), optimal sign is +1 if C[r, c] >= 0 else -1, giving score |C[r, c]|.
    Solve exact maximum-weight bipartite matching via Hungarian algorithm (deterministic).
    """
    X = np.asarray(X_src, dtype=np.float64)
    Y = np.asarray(Y_tgt, dtype=np.float64)
    C = Y.T @ X  # [16, 16]
    cost = -np.abs(C)
    row_ind, col_ind = _hungarian_min_cost(cost)
    S = np.zeros_like(C)
    for r, c in zip(row_ind, col_ind):
        S[r, c] = 1.0 if C[r, c] >= 0.0 else -1.0
    assert np.allclose(S.T @ S, np.eye(S.shape[0]), atol=1e-12)
    pred = X @ S.T
    num = float(np.sum((Y - pred) ** 2))
    den = float(np.sum(Y ** 2))
    return {
        "S": S,
        "det": float(np.linalg.det(S)),
        "fit_rel_sq_err": num / max(den, 1e-30),
        "fit_rel_rms_err": float(np.sqrt(num / max(den, 1e-30))),
    }


def fit_two_sided_matrix_als(
    P_src_list: np.ndarray,
    P_tgt_list: np.ndarray,
    U_init: np.ndarray,
    V_init: np.ndarray,
    *,
    n_sweeps: int = 20,
) -> Dict[str, Any]:
    """
    G06 Direct Two-Sided Orthogonal Matrix Alignment:
      min_{U,V in O(16)} sum_i || P_R^{(i)} - U P_D^{(i)} V^T ||_F^2
    Initialized from (G_out, G_in) = (U_init, V_init), 20 deterministic alternating Procrustes sweeps.
    """
    PD = np.asarray(P_src_list, dtype=np.float64)  # [N, 16, 16]
    PR = np.asarray(P_tgt_list, dtype=np.float64)
    U = np.asarray(U_init, dtype=np.float64).copy()
    V = np.asarray(V_init, dtype=np.float64).copy()
    den = float(np.sum(PR ** 2))

    def _eval_obj(Um: np.ndarray, Vm: np.ndarray) -> float:
        pred = np.einsum("ab,nbc,dc->nad", Um, PD, Vm)
        return float(np.sum((PR - pred) ** 2)) / max(den, 1e-30)

    obj_hist = [_eval_obj(U, V)]
    for _ in range(n_sweeps):
        # Update U fixed V: sum_i P_R^{(i)} (V P_D^{(i)T}) = sum_i PR @ V @ PD^T ... check trace(U^T (sum_i PR @ V @ PD^T))
        C_U = np.einsum("nab,bc,ndc->ad", PR, V, PD)
        Uu, _, Vtu = np.linalg.svd(C_U, full_matrices=True)
        U = Uu @ Vtu
        # Update V fixed U: maximize trace(V^T sum_i (PR^T @ U @ PD))
        C_V = np.einsum("nba,bc,ncd->ad", PR, U, PD)
        Uv, _, Vtv = np.linalg.svd(C_V, full_matrices=True)
        V = Uv @ Vtv
        obj_hist.append(_eval_obj(U, V))

    return {
        "U": U,
        "V": V,
        "sweeps": n_sweeps,
        "init_rel_sq_err": obj_hist[0],
        "final_rel_sq_err": obj_hist[-1],
        "obj_history": [round(float(v), 8) for v in obj_hist],
    }


def fit_regularized_nonorthogonal(
    X_src: np.ndarray,
    Y_tgt: np.ndarray,
    *,
    cond_cap: float = 100.0,
    reg_frac: float = 1e-4,
) -> Dict[str, Any]:
    """
    G07 Regularized linear coordinate map G in R^{16x16}: min ||Y_tgt - X_src @ G^T||_F^2 + lam ||G||_F^2.
    Rejects singular or ill-conditioned maps (cond > cond_cap).
    """
    X = np.asarray(X_src, dtype=np.float64)
    Y = np.asarray(Y_tgt, dtype=np.float64)
    XtX = X.T @ X
    lam = reg_frac * float(np.trace(XtX)) / X.shape[1]
    G_T = np.linalg.solve(XtX + lam * np.eye(X.shape[1]), X.T @ Y)
    G = G_T.T
    svals = np.linalg.svd(G, compute_uv=False)
    rank = int(np.sum(svals > 1e-10 * svals[0])) if svals[0] > 0 else 0
    cond = float(svals[0] / svals[-1]) if svals[-1] > 1e-15 else float("inf")
    admissible = (rank == G.shape[0]) and (cond <= cond_cap)
    inv_err = float(np.max(np.abs(G @ np.linalg.inv(G) - np.eye(G.shape[0])))) if admissible else float("inf")
    pred = X @ G.T
    rel_sq = float(np.sum((Y - pred) ** 2)) / max(float(np.sum(Y ** 2)), 1e-30)
    return {
        "G": G,
        "G_inv": np.linalg.inv(G) if admissible else None,
        "admissible": bool(admissible),
        "cond": cond,
        "rank": rank,
        "eff_rank": float(np.exp(-np.sum((svals / np.sum(svals)) * np.log(np.clip(svals / np.sum(svals), 1e-15, 1.0))))),
        "svals": [round(float(s), 6) for s in svals],
        "inv_err": inv_err,
        "lam": lam,
        "fit_rel_sq_err": rel_sq,
    }


def fit_vectorized_ridge(P_src_flat: np.ndarray, P_tgt_flat: np.ndarray) -> Dict[str, Any]:
    """
    G08 Ordinary Affine Ridge Map in vec_row space: p_R = L @ p_D + d,
    with prospectively fixed lambda = 1e-3 * tr(X_c^T X_c) / 256.
    """
    X = np.asarray(P_src_flat, dtype=np.float64)  # [N, 256]
    Y = np.asarray(P_tgt_flat, dtype=np.float64)  # [N, 256]
    mx = np.mean(X, axis=0, keepdims=True)
    my = np.mean(Y, axis=0, keepdims=True)
    Xc = X - mx
    Yc = Y - my
    tr = float(np.sum(Xc * Xc))
    if tr <= 1e-12:
        return {"admissible": False, "reason": "zero_variance", "L": np.zeros((256, 256)), "d": my.squeeze(0)}
    lam = 1e-3 * (tr / 256.0)
    XtX = Xc.T @ Xc
    L_T = np.linalg.solve(XtX + lam * np.eye(256), Xc.T @ Yc)
    L = L_T.T  # [256, 256]
    d = (my - mx @ L_T).squeeze(0)  # [256]
    pred = X @ L_T + d
    rel_sq = float(np.sum((Y - pred) ** 2)) / max(float(np.sum(Y ** 2)), 1e-30)
    svals = np.linalg.svd(L, compute_uv=False)
    sv_p = svals / max(float(np.sum(svals)), 1e-12)
    mask = sv_p > 1e-12
    eff_rank = float(np.exp(-np.sum(sv_p[mask] * np.log(sv_p[mask]))))
    return {
        "admissible": True,
        "L": L,
        "d": d,
        "lam": lam,
        "param_count": 256 * 256 + 256,
        "effective_rank_L": eff_rank,
        "fit_rel_sq_err": rel_sq,
    }
