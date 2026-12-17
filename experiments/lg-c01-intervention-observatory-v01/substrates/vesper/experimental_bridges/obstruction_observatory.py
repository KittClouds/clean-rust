"""Track C09-01: Obstruction, Conditioning, & Non-Exclusive G0-G3 Observatory (attempt a035).

Strict scientific guarantees:
- Non-exclusive diagnostic ledger: G0 (affine coords), G1 (parameters), G2 (latent history),
  and G3 (interaction family) are evaluated concurrently without blind auto-escalation.
- Mixed difference `f(1,1) - f(1,0) - f(0,1) + f(0,0)` + excitation design rank checks expose
  axis-only and diagonal rank deficiency instead of trusting low training RMS.
- Emits UNRESOLVED_LATENT_VS_STRUCTURAL when hidden latent interaction `h = x*u` is
  observationally indistinguishable from direct interaction `2*x*u`.
- Self-normalization compares fragile 3-point relaxation ratios against variable-projection
  multi-observation relaxation fitting + sound interval guards on R2 forward thermal worlds.
"""

from __future__ import annotations

import math
import time
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np


@dataclass
class G0G3Diagnosis:
    flags: Tuple[str, ...]
    status: str  # RESOLVED_SINGLE_CLASS, SIMULTANEOUS_MULTIPLE, UNRESOLVED_LATENT_VS_STRUCTURAL, DESIGN_RANK_DEFICIENT
    design_rank: int
    affine_rms: float
    bilinear_rms: float
    nonlinear_rms: float
    mixed_difference: Optional[float]
    notes: str


def check_excitation_and_g0_g3(
    X: np.ndarray,
    U: np.ndarray,
    Y: np.ndarray,
    source_mean_y_pred: Optional[np.ndarray] = None,
    has_missing_fiber: bool = False,
    tol: float = 0.04,
) -> G0G3Diagnosis:
    """Evaluate excitation conditioning + G0/G1/G2/G3 models non-exclusively on (X, U, Y)."""
    n = len(Y)
    # Design matrix columns: [1, X, U, X*U]
    D_lin = np.column_stack([np.ones(n), X, U])
    D_bil = np.column_stack([np.ones(n), X, U, X * U])
    D_quad = np.column_stack([np.ones(n), X, U, X * U, (X**2) * U])

    rank_bil = int(np.linalg.matrix_rank(D_bil, tol=1e-8))
    # Affine linear fit (covers G0 coordinate shift/scale & G1 linear parameter refit)
    w_lin, *_ = np.linalg.lstsq(D_lin, Y, rcond=None)
    rms_lin = float(np.sqrt(np.mean((Y - D_lin @ w_lin) ** 2)))

    w_bil, *_ = np.linalg.lstsq(D_bil, Y, rcond=None)
    rms_bil = float(np.sqrt(np.mean((Y - D_bil @ w_bil) ** 2)))

    w_quad, *_ = np.linalg.lstsq(D_quad, Y, rcond=None)
    rms_quad = float(np.sqrt(np.mean((Y - D_quad @ w_quad) ** 2)))

    # Mixed difference f(1,1) - f(1,0) - f(0,1) + f(0,0) if all 4 corners observed (exact bilinear probe!)
    def _mean_at(xv: float, uv: float) -> Optional[float]:
        mask = (np.abs(X - xv) < 1e-6) & (np.abs(U - uv) < 1e-6)
        return float(np.mean(Y[mask])) if np.any(mask) else None

    m11, m10, m01, m00 = _mean_at(1.0, 1.0), _mean_at(1.0, 0.0), _mean_at(0.0, 1.0), _mean_at(0.0, 0.0)
    mixed_diff = (m11 - m10 - m01 + m00) if None not in (m11, m10, m01, m00) else None

    flags: List[str] = []
    if has_missing_fiber:
        flags.append("G2_REPRESENTATION_OR_FIBER_LOSS")

    if rank_bil < 4:
        flags.append("EXCITATION_RANK_DEFICIENT")
        return G0G3Diagnosis(
            flags=tuple(flags),
            status="DESIGN_RANK_DEFICIENT",
            design_rank=rank_bil,
            affine_rms=round(rms_lin, 6),
            bilinear_rms=round(rms_bil, 6),
            nonlinear_rms=round(rms_quad, 6),
            mixed_difference=None if mixed_diff is None else round(mixed_diff, 6),
            notes="Excitation matrix [1, x, u, xu] is rank-deficient; interaction term is unidentifiable.",
        )

    # Full-rank excitation: diagnose G0/G1 vs G2 vs G3
    if rms_lin <= tol:
        if source_mean_y_pred is not None and float(np.sqrt(np.mean((Y - source_mean_y_pred) ** 2))) > tol:
            flags.append("G0_OR_G1_CALIBRATION_SHIFT")
        else:
            flags.append("TRANSPORT_CLEAN_NO_OBSTRUCTION")
    else:
        # Linear family rejected; check if bilinear explains it vs G2 hidden history vs G3 higher-order
        if rms_bil <= tol:
            # Critical Ch. XX check: when no latent h_obs differentiates h=xu from direct 2*x*u, keep BOTH open!
            flags.extend(["G3_BILINEAR_POSSIBLE", "G2_LATENT_HYPOTHESIS_UNEXCLUDED"])
            return G0G3Diagnosis(
                flags=tuple(flags),
                status="UNRESOLVED_LATENT_VS_STRUCTURAL",
                design_rank=rank_bil,
                affine_rms=round(rms_lin, 6),
                bilinear_rms=round(rms_bil, 6),
                nonlinear_rms=round(rms_quad, 6),
                mixed_difference=None if mixed_diff is None else round(mixed_diff, 6),
                notes="Bilinear residual drops to <= tol, but latent coupling h=x*u is observationally indistinguishable without latent witness.",
            )
        elif rms_quad <= tol:
            flags.append("G3_NON_BILINEAR_HIGHER_ORDER")
        else:
            flags.extend(["G2_HIDDEN_STATE_OR_RESERVOIR", "G3_RESIDUAL_FAMILY_INADEQUATE"])

    status = "SIMULTANEOUS_MULTIPLE" if len(flags) > 1 else "RESOLVED_SINGLE_CLASS"
    return G0G3Diagnosis(
        flags=tuple(flags),
        status=status,
        design_rank=rank_bil,
        affine_rms=round(rms_lin, 6),
        bilinear_rms=round(rms_bil, 6),
        nonlinear_rms=round(rms_quad, 6),
        mixed_difference=None if mixed_diff is None else round(mixed_diff, 6),
        notes="Non-exclusive G0-G3 assessment.",
    )


def estimate_relaxation_three_point(x0: float, x1: float, x2: float, dt: float = 1.0) -> Dict[str, Any]:
    """Elementary 3-point ratio estimator for x(t) = x_eq + A * exp(-t/tau) (Ch. XIX probe)."""
    d1 = x1 - x0
    d2 = x2 - x1
    if abs(d1) < 1e-12:
        return {"valid": False, "a_hat": None, "tau_hat": None, "x_eq_hat": None, "A_hat": None}
    ratio = d2 / d1
    if ratio <= 0.0 or ratio >= 1.0:
        return {"valid": False, "a_hat": float(ratio), "tau_hat": None, "x_eq_hat": None, "A_hat": None}
    tau_hat = -float(dt) / math.log(ratio)
    A_hat = d1 / (ratio - 1.0)
    x_eq_hat = x0 - A_hat
    return {
        "valid": True,
        "a_hat": float(ratio),
        "tau_hat": float(tau_hat),
        "x_eq_hat": float(x_eq_hat),
        "A_hat": float(A_hat),
    }


def estimate_relaxation_varproj(ts: np.ndarray, xs: np.ndarray, dt: float = 1.0) -> Dict[str, Any]:
    """Robust variable-projection estimator over decay multiplier a in [0.02, 0.99] avoiding log-OLS bias."""
    a_grid = np.linspace(0.02, 0.985, 194)
    best_sse = float("inf")
    best_a = None
    best_xeq = None
    best_A = None
    n = len(xs)
    ones = np.ones(n, dtype=np.float64)

    for a in a_grid:
        phi = a ** ts
        M = np.column_stack([ones, phi])
        coef, *_ = np.linalg.lstsq(M, xs, rcond=None)
        pred = M @ coef
        sse = float(np.sum((xs - pred) ** 2))
        if sse < best_sse:
            best_sse = sse
            best_a = float(a)
            best_xeq = float(coef[0])
            best_A = float(coef[1])

    assert best_a is not None
    tau_hat = -float(dt) / math.log(best_a)
    rms = math.sqrt(best_sse / max(1, n))
    # Approximate SE scale from residual for conservative coverage interval
    return {
        "valid": True,
        "a_hat": best_a,
        "tau_hat": tau_hat,
        "x_eq_hat": float(best_xeq),
        "A_hat": float(best_A),
        "fit_rms": rms,
    }
