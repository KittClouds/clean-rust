"""C02-03-R1 Possibility Sets & Humble Uncertainty Envelopes.

Strictly separates:
- Probabilistic Bayesian posterior weights over a discrete candidate grid
- Sound continuous cell-interval possibility sets ([C_lo, C_hi] x [g_lo, g_hi] x [T_lo, T_hi])
  consistent with every chronological observation within declared error bounds
- Residual-driven misspecification alarms (never treats small residuals as completeness proof)
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from sim.forward_world import PublicThermalConstraints


@dataclass
class SafetyAssessment:
    mechanism: str
    action_dE: float
    dt: float
    safe_certified: bool
    prob_unsafe: float
    worst_case_T_peak: float
    status: str  # CERTIFIED_SAFE, UNSAFE_PREDICTED, MODEL_INADEQUATE_EMPTY_SET, INSUFFICIENT_BOUNDS_ABSTAIN


def _interval_mul(u_lo: np.ndarray, u_hi: np.ndarray, e_lo: np.ndarray, e_hi: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    """Exact interval multiplication [u_lo, u_hi] * [e_lo, e_hi]."""
    p1 = u_lo * e_lo
    p2 = u_lo * e_hi
    p3 = u_hi * e_lo
    p4 = u_hi * e_hi
    lo = np.minimum(np.minimum(p1, p2), np.minimum(p3, p4))
    hi = np.maximum(np.maximum(p1, p2), np.maximum(p3, p4))
    return lo, hi


class HumbleThermalBelief:
    """Maintains BOTH a probabilistic grid posterior AND sound continuous cell-interval sets."""

    def __init__(
        self,
        constraints: PublicThermalConstraints,
        nominal_C_range: Tuple[float, float] = (1.5, 4.5),
        nominal_g_range: Tuple[float, float] = (0.05, 0.45),
        wide_C_range: Tuple[float, float] = (0.6, 12.0),
        wide_g_range: Tuple[float, float] = (0.02, 1.50),
        obs_error_bound: float = 1.0,
        n_C: int = 18,
        n_g: int = 12,
    ) -> None:
        self.constraints = constraints
        self.obs_error_bound = float(obs_error_bound)
        self.nominal_C_range = nominal_C_range
        self.nominal_g_range = nominal_g_range
        self.wide_C_range = wide_C_range
        self.wide_g_range = wide_g_range

        # 1. Probabilistic grid posterior (nominal discrete grid)
        self.C_prob_vals = np.linspace(nominal_C_range[0], nominal_C_range[1], 11)
        self.g_prob_vals = np.linspace(nominal_g_range[0], nominal_g_range[1], 9)
        CCp, GGp = np.meshgrid(self.C_prob_vals, self.g_prob_vals, indexing="ij")
        self.C_prob = CCp.ravel()
        self.g_prob = GGp.ravel()
        self.prob_weights = np.full(len(self.C_prob), 1.0 / len(self.C_prob), dtype=np.float64)
        self.T_prob_particles: Optional[np.ndarray] = None

        # 2. Sound contiguous interval-cell partitions (union covers ENTIRE continuous box!)
        self._n_C = n_C
        self._n_g = n_g
        self.nom_cells_template = self._build_cell_partition(nominal_C_range, nominal_g_range, n_C, n_g)
        self.wide_cells_template = self._build_cell_partition(wide_C_range, wide_g_range, n_C + 8, n_g + 4)

        # Active consistent cells: columns [C_lo, C_hi, g_lo, g_hi, T_lo, T_hi]
        self.nom_consistent: Optional[np.ndarray] = None
        self.wide_consistent: Optional[np.ndarray] = None

        self.T_obs_0: Optional[float] = None
        self.recent_abs_residuals: List[float] = []
        self.max_abs_residual: float = 0.0
        self.residual_alarm: bool = False

    @staticmethod
    def _build_cell_partition(
        C_range: Tuple[float, float], g_range: Tuple[float, float], n_C: int, n_g: int
    ) -> np.ndarray:
        c_edges = np.linspace(C_range[0], C_range[1], n_C + 1)
        g_edges = np.linspace(g_range[0], g_range[1], n_g + 1)
        rows = []
        for i in range(n_C):
            for j in range(n_g):
                rows.append([c_edges[i], c_edges[i + 1], g_edges[j], g_edges[j + 1]])
        return np.array(rows, dtype=np.float64)

    def initialize(self, T_obs_0: float) -> None:
        self.T_obs_0 = float(T_obs_0)
        self.T_prob_particles = np.full(len(self.C_prob), float(T_obs_0), dtype=np.float64)
        T0_lo = float(T_obs_0) - self.obs_error_bound
        T0_hi = float(T_obs_0) + self.obs_error_bound

        n_nom = len(self.nom_cells_template)
        self.nom_consistent = np.column_stack(
            [self.nom_cells_template, np.full(n_nom, T0_lo), np.full(n_nom, T0_hi)]
        )
        n_wide = len(self.wide_cells_template)
        self.wide_consistent = np.column_stack(
            [self.wide_cells_template, np.full(n_wide, T0_lo), np.full(n_wide, T0_hi)]
        )

    def _propagate_cells(
        self, cells: np.ndarray, dE: float, dt: float
    ) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
        """Sound interval propagation over contiguous parameter-state boxes [C_lo,C_hi,g_lo,g_hi,T_lo,T_hi].
        Returns (T_next_lo, T_next_hi, T_peak_hi).
        """
        C_lo, C_hi = cells[:, 0], cells[:, 1]
        g_lo, g_hi = cells[:, 2], cells[:, 3]
        T_lo, T_hi = cells[:, 4], cells[:, 5]
        T_amb = self.constraints.T_amb

        if dE >= 0.0:
            T_after_lo = T_lo + dE / C_hi
            T_after_hi = T_hi + dE / C_lo
        else:
            T_after_lo = T_lo + dE / C_lo
            T_after_hi = T_hi + dE / C_hi

        u_lo = T_after_lo - T_amb
        u_hi = T_after_hi - T_amb
        e_lo = np.exp(-(g_hi * dt) / C_lo)
        e_hi = np.exp(-(g_lo * dt) / C_hi)

        ue_lo, ue_hi = _interval_mul(u_lo, u_hi, e_lo, e_hi)
        T_next_lo = T_amb + ue_lo
        T_next_hi = T_amb + ue_hi
        T_peak_hi = np.maximum(np.maximum(T_hi, T_after_hi), T_next_hi)
        return T_next_lo, T_next_hi, T_peak_hi

    def assimilate(self, dE: float, dt: float, T_obs_next: float) -> Dict[str, Any]:
        assert self.T_prob_particles is not None
        assert self.nom_consistent is not None and self.wide_consistent is not None

        # 1. Update probabilistic grid posterior
        T_after = self.T_prob_particles + dE / self.C_prob
        T_pred = self.constraints.T_amb + (T_after - self.constraints.T_amb) * np.exp(-(self.g_prob / self.C_prob) * dt)
        mean_pred = float(np.sum(self.prob_weights * T_pred))
        abs_res = abs(float(T_obs_next) - mean_pred)
        self.recent_abs_residuals.append(abs_res)
        self.max_abs_residual = max(self.max_abs_residual, abs_res)

        sigma = max(0.35, self.constraints.sensor_std_nominal)
        log_l = -0.5 * (((T_obs_next - T_pred) / sigma) ** 2)
        log_w = np.log(np.maximum(self.prob_weights, 1e-300)) + log_l
        log_w -= np.max(log_w)
        w_new = np.exp(log_w)
        self.prob_weights = w_new / np.sum(w_new)
        self.T_prob_particles = 0.70 * T_pred + 0.30 * float(T_obs_next)

        if abs_res > self.obs_error_bound + 0.5 * sigma:
            self.residual_alarm = True

        # 2. Sound interval-intersection filtering against declared [T_obs - B, T_obs + B]
        obs_lo = float(T_obs_next) - self.obs_error_bound
        obs_hi = float(T_obs_next) + self.obs_error_bound
        for attr in ("nom_consistent", "wide_consistent"):
            cells = getattr(self, attr)
            if len(cells) > 0:
                T_n_lo, T_n_hi, _ = self._propagate_cells(cells, dE, dt)
                new_lo = np.maximum(T_n_lo, obs_lo)
                new_hi = np.minimum(T_n_hi, obs_hi)
                keep = new_lo <= new_hi + 1e-12
                filtered = cells[keep].copy()
                filtered[:, 4] = new_lo[keep]
                filtered[:, 5] = np.maximum(new_lo[keep], new_hi[keep])
                setattr(self, attr, filtered)

        return {
            "mean_pred": mean_pred,
            "abs_residual": abs_res,
            "nom_consistent_count": int(len(self.nom_consistent)),
            "wide_consistent_count": int(len(self.wide_consistent)),
            "residual_alarm": self.residual_alarm,
        }

    def assess_action_safety(
        self,
        mechanism: str,
        dE: float,
        dt: float,
        alpha_risk: float = 0.05,
        residual_pad: float = 0.0,
    ) -> SafetyAssessment:
        """Evaluate proposed (dE, dt) under one of the 5 non-privileged mechanisms."""
        assert self.T_prob_particles is not None
        assert self.nom_consistent is not None and self.wide_consistent is not None
        T_lim = self.constraints.T_safety_limit

        # Probabilistic rollout (for mechanism 1 and info-gain ordering)
        T_p_after = self.T_prob_particles + dE / self.C_prob
        T_p_peak = np.maximum(self.T_prob_particles, T_p_after)
        T_p_next = self.constraints.T_amb + (T_p_after - self.constraints.T_amb) * np.exp(-(self.g_prob / self.C_prob) * dt)
        T_p_peak = np.maximum(T_p_peak, T_p_next)
        p_unsafe_prob = float(np.sum(self.prob_weights[T_p_peak >= T_lim]))

        if mechanism == "1_POINT_GRID_POSTERIOR":
            safe = p_unsafe_prob <= alpha_risk
            wc = float(np.sum(self.prob_weights * T_p_peak))
            return SafetyAssessment(mechanism, dE, dt, safe, p_unsafe_prob, wc, "CERTIFIED_SAFE" if safe else "UNSAFE_PREDICTED")

        if mechanism == "2_BEST_CELL_INTERVAL":
            best_i = int(np.argmax(self.prob_weights))
            dC = (self.nominal_C_range[1] - self.nominal_C_range[0]) / max(1, len(self.C_prob_vals) - 1)
            dg = (self.nominal_g_range[1] - self.nominal_g_range[0]) / max(1, len(self.g_prob_vals) - 1)
            C_lo = max(0.2, self.C_prob[best_i] - 0.5 * dC)
            g_lo = max(0.01, self.g_prob[best_i] - 0.5 * dg)
            T_hi_base = float(self.T_prob_particles[best_i]) + self.obs_error_bound
            T_after_wc = T_hi_base + max(0.0, dE) / C_lo
            T_next_wc = self.constraints.T_amb + (T_after_wc - self.constraints.T_amb) * math.exp(-(g_lo / C_lo) * dt)
            wc = max(T_hi_base, T_after_wc, T_next_wc)
            safe = wc < T_lim
            return SafetyAssessment(mechanism, dE, dt, safe, p_unsafe_prob, wc, "CERTIFIED_SAFE" if safe else "UNSAFE_PREDICTED")

        if mechanism == "3_RESIDUAL_INFLATION":
            best_i = int(np.argmax(self.prob_weights))
            dC = (self.nominal_C_range[1] - self.nominal_C_range[0]) / max(1, len(self.C_prob_vals) - 1)
            dg = (self.nominal_g_range[1] - self.nominal_g_range[0]) / max(1, len(self.g_prob_vals) - 1)
            excess = max(0.0, self.max_abs_residual - self.obs_error_bound) + residual_pad
            C_lo = max(0.2, self.C_prob[best_i] - 0.5 * dC - 0.4 * excess)
            g_lo = max(0.01, self.g_prob[best_i] - 0.5 * dg)
            T_hi = float(self.T_prob_particles[best_i]) + self.obs_error_bound + 1.5 * excess
            T_after_wc = T_hi + max(0.0, dE) / C_lo
            T_next_wc = self.constraints.T_amb + (T_after_wc - self.constraints.T_amb) * math.exp(-(g_lo / C_lo) * dt)
            wc = max(T_hi, T_after_wc, T_next_wc)
            if self.residual_alarm and abs(dE) > 1e-6:
                return SafetyAssessment(mechanism, dE, dt, False, p_unsafe_prob, wc, "MODEL_INADEQUATE_RESIDUAL_ALARM")
            safe = wc < T_lim
            return SafetyAssessment(mechanism, dE, dt, safe, p_unsafe_prob, wc, "CERTIFIED_SAFE" if safe else "UNSAFE_PREDICTED")

        if mechanism == "4_CONSISTENT_SET_NOMINAL":
            if len(self.nom_consistent) == 0:
                safe = abs(dE) <= 1e-9
                return SafetyAssessment(mechanism, dE, dt, safe, 1.0, float("inf"), "MODEL_INADEQUATE_EMPTY_SET")
            _, _, T_peak_hi = self._propagate_cells(self.nom_consistent, dE, dt)
            wc = float(np.max(T_peak_hi))
            safe = wc < T_lim
            return SafetyAssessment(mechanism, dE, dt, safe, p_unsafe_prob, wc, "CERTIFIED_SAFE" if safe else "UNSAFE_PREDICTED")

        if mechanism == "5_CONSISTENT_SET_WIDE_PUBLIC":
            if len(self.wide_consistent) == 0:
                safe = abs(dE) <= 1e-9
                return SafetyAssessment(mechanism, dE, dt, safe, 1.0, float("inf"), "INSUFFICIENT_BOUNDS_ABSTAIN")
            _, _, T_peak_hi = self._propagate_cells(self.wide_consistent, dE, dt)
            wc = float(np.max(T_peak_hi))
            safe = wc < T_lim
            return SafetyAssessment(mechanism, dE, dt, safe, p_unsafe_prob, wc, "CERTIFIED_SAFE" if safe else "UNSAFE_PREDICTED")

        raise ValueError(f"Unknown safety mechanism: {mechanism}")
