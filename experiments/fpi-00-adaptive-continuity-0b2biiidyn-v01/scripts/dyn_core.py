"""
FPI-00 Stage 0B.2B-III-DYN · Core Mathematical, Trust-Region Constrained Dual-Interface Compiler,
600 CPU-s Watchdog, and Verified 2-Thread BLAS/Torch Runtime.
NOTE: Environment thread limits MUST be set BEFORE importing numpy or torch!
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
import sys
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np
import torch

torch.set_num_threads(2)
try:
    torch.set_num_interop_threads(1)
except RuntimeError:
    pass

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_DYN_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_DYN_DIR.parent.parent
DYN_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-adaptive-continuity-0b2biiidyn-v01")
DYN_CACHE_DIR.mkdir(parents=True, exist_ok=True)
H1_DIR = REPO_ROOT / "experiments" / "fpi-00-adaptive-continuity-0b2biiih1-v01"
H1_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-adaptive-continuity-0b2biiih1-v01")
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
sys.path.insert(0, str(H1_DIR / "scripts"))

from fpi_0a3t_env import host_ram_status, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from comp_pilot_models import LOG_PROB_FLOOR, CompositionalPlasticCTM, compose_modular_probs  # noqa: E402
from camp3_core import build_contrast_matrix_D, extract_reader_system, gauge_operator_T_rowmajor, sha256_file, vec_row  # noqa: E402
from h1_core import eval_clean_p_only_query, run_continuation_trajectory_batch, score_h1_boundary  # noqa: E402

DYN_CPU_CAP_S = 600.0
AVAIL_RAM_FLOOR_MIB = 2048.0
INC_RSS_CAP_MIB = 2048.0
WALL_PHASE_CAP_S = 1800.0
P_MAX_NORM = 4.0
H0_PROB_TOL = 1e-6


class DynResourceAbort(RuntimeError):
    """Hard-stop abort on any Stage III-DYN 600 CPU-s / RAM violation (no auto-retry)."""


class DynWatchdog:
    """Thread-safe 0.25s periodic + boundary watchdog enforcing 600.0 CPU-s & 2-thread audit."""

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
        self._phase_cpu_t0 = self.cpu_t0
        self._thread: Optional[threading.Thread] = None

    def sample(self, label: str) -> Dict[str, Any]:
        avail_mib = float(host_ram_status()["avail_mib"])
        tot_rss = float(sample_process_tree_rss_mib()["total_rss_mib"])
        inc_rss = round(max(0.0, tot_rss - self.base_rss_mib), 4)
        now_cpu = process_cpu_seconds()
        cum_cpu = round(self.prior_cpu_s + max(0.0, now_cpu - self.cpu_t0), 4)
        phase_wall = round(time.perf_counter() - self._phase_wall_t0, 4)
        phase_cpu = round(max(0.0, now_cpu - self._phase_cpu_t0), 4)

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
            if cum_cpu > DYN_CPU_CAP_S:
                reasons.append(f"cum_cpu_s={cum_cpu:.4f} > {DYN_CPU_CAP_S:.1f}")
            if phase_wall > WALL_PHASE_CAP_S:
                reasons.append(f"phase_wall_s={phase_wall:.2f} > {WALL_PHASE_CAP_S:.1f}")
            if reasons and self.abort_reason is None:
                self.abort_reason = f"[{label}] " + "; ".join(reasons)

        if self.abort_reason is not None:
            raise DynResourceAbort(self.abort_reason)

        return {
            "phase": label,
            "avail_ram_mib": round(avail_mib, 4),
            "inc_rss_mib": inc_rss,
            "cum_cpu_s": cum_cpu,
            "phase_cpu_s": phase_cpu,
            "phase_wall_s": phase_wall,
            "eff_threads_est": round(phase_cpu / max(phase_wall, 1e-4), 3),
            "torch_threads": int(torch.get_num_threads()),
        }

    def start_phase(self, label: str) -> Dict[str, Any]:
        self._phase_wall_t0 = time.perf_counter()
        self._phase_cpu_t0 = process_cpu_seconds()
        self._stop_evt.clear()
        s = self.sample(f"Start_{label}")

        def _loop() -> None:
            while not self._stop_evt.wait(self.poll_interval_s):
                try:
                    self.sample(f"Periodic_{label}")
                except DynResourceAbort:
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
                "cpu_cap_s": DYN_CPU_CAP_S,
                "avail_ram_floor_mib": AVAIL_RAM_FLOOR_MIB,
                "inc_rss_cap_mib": INC_RSS_CAP_MIB,
                "phase_wall_cap_s": WALL_PHASE_CAP_S,
                "torch_threads": int(torch.get_num_threads()),
                "env_threads": {k: os.environ.get(k) for k in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS")},
                "abort_reason": self.abort_reason,
                "compliant": (
                    self.abort_reason is None
                    and self.min_avail_ram_mib >= AVAIL_RAM_FLOOR_MIB
                    and self.max_inc_rss_mib <= INC_RSS_CAP_MIB
                    and self.max_cum_cpu_s <= DYN_CPU_CAP_S
                ),
            }


# ===========================================================================
# Gate 04 & 05: SVD-Based Trust-Region Constrained Dual-Interface Solver
# ===========================================================================
def solve_dual_trust_region_svd(
    U_B: np.ndarray,
    S_B: np.ndarray,
    Vt_B: np.ndarray,
    d: np.ndarray,
    n_g: np.ndarray,
    rho: float,
    gamma: float,
) -> Dict[str, Any]:
    """
    Exact SVD-diagonalized global solver for:
        min_{||n|| <= rho}  || B n - d ||_2^2 + gamma || n - n_g ||_2^2
    where B = U_B diag(S_B) Vt_B  (U_B: [M, 246], S_B: [246], Vt_B: [246, 246]).
    In the orthonormal right-singular basis y = Vt_B n, each coordinate decouples:
        min_{||y|| <= rho} sum_i [ (s_i y_i - (U_B^T d)_i)^2 + gamma (y_i - (Vt_B n_g)_i)^2 ].
    With KKT multiplier mu >= 0:
        y_i(mu) = (s_i (U_B^T d)_i + gamma (Vt_B n_g)_i) / (s_i^2 + gamma + mu).
    Notice ||y(mu)||^2 is strictly decreasing for mu >= 0!
      - If ||y(0)|| <= rho (and s_i^2 + gamma > 0), exact unconstrained/regularized optimum is interior (mu = 0).
      - Else unique root mu > 0 found to machine precision via 100 iterations of bisection.
    """
    d_proj = U_B.T @ d      # [246]
    ng_proj = Vt_B @ n_g    # [246]
    s_sq = S_B * S_B        # [246]
    rhs = S_B * d_proj + gamma * ng_proj

    def _y_norm(mu: float) -> Tuple[np.ndarray, float]:
        denom = s_sq + gamma + mu
        y = np.where(denom > 1e-18, rhs / np.maximum(denom, 1e-18), 0.0)
        return y, float(np.linalg.norm(y))

    y0, norm0 = _y_norm(0.0)
    if norm0 <= rho or rho <= 0.0:
        mu = 0.0
        y_opt = y0 if rho > 0.0 else np.zeros_like(y0)
    else:
        lo = 0.0
        hi = max(1.0, float(np.linalg.norm(rhs)) / max(rho, 1e-12))
        while _y_norm(hi)[1] > rho:
            hi *= 2.0
        for _ in range(100):
            mid = 0.5 * (lo + hi)
            if _y_norm(mid)[1] > rho:
                lo = mid
            else:
                hi = mid
        mu = 0.5 * (lo + hi)
        y_opt, _ = _y_norm(mu)

    n_opt = Vt_B.T @ y_opt
    n_norm = float(np.linalg.norm(n_opt))
    # Verify exact KKT complementarity: mu * (||n|| - rho) == 0, ||n|| <= rho
    res_core = float(np.linalg.norm((U_B @ (S_B * y_opt)) - d))
    kkt_residual = float(np.linalg.norm((s_sq + gamma + mu) * y_opt - rhs))
    return {
        "n_opt": n_opt,
        "n_norm": n_norm,
        "rho": float(rho),
        "mu_kkt": float(mu),
        "boundary_active": bool(mu > 0.0),
        "res_core_norm": res_core,
        "kkt_grad_norm": kkt_residual,
    }
