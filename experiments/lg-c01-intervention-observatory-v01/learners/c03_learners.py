"""C02-02 Three-Arm Continuous Physical Identification & C02-04 Chronological Knowledge/Belief Operators.

Strictly blind to evaluator truth:
- No access to Terra01Simulator internal bodies, true C/g, or extra coupled bodies.
- Separates supplied analytical model reference, learned parameterized internal model,
  and reduced history-based learner.
- Enforces epistemic provenance tags: 'observed', 'imagined', 'inferred', 'evaluator_only'.
"""

from __future__ import annotations

import hashlib
import math
from dataclasses import dataclass, field, asdict
from typing import Any, Callable, Dict, List, Literal, Optional, Sequence, Tuple

import numpy as np

from sim.forward_world import PublicThermalConstraints


ProvenanceTag = Literal["observed", "imagined", "inferred", "evaluator_only"]


class ImaginationAsEvidenceError(PermissionError):
    """Raised if an internal imagined prediction attempts to enter the empirical evidence ledger."""


@dataclass(frozen=True)
class ProvenancedRecord:
    record_id: str
    provenance: ProvenanceTag
    t: float
    payload: Dict[str, Any]


class EpistemicLedger:
    """Separates experienced empirical records from internal imagined rollouts."""

    def __init__(self) -> None:
        self.empirical: List[ProvenancedRecord] = []
        self.imagined: List[ProvenancedRecord] = []
        self.inferred: List[ProvenancedRecord] = []

    def record_observed(self, record_id: str, t: float, payload: Dict[str, Any]) -> ProvenancedRecord:
        rec = ProvenancedRecord(record_id=record_id, provenance="observed", t=t, payload=payload)
        self.empirical.append(rec)
        return rec

    def record_imagined(self, record_id: str, t: float, payload: Dict[str, Any]) -> ProvenancedRecord:
        rec = ProvenancedRecord(record_id=record_id, provenance="imagined", t=t, payload=payload)
        self.imagined.append(rec)
        return rec

    def record_inferred(self, record_id: str, t: float, payload: Dict[str, Any]) -> ProvenancedRecord:
        rec = ProvenancedRecord(record_id=record_id, provenance="inferred", t=t, payload=payload)
        self.inferred.append(rec)
        return rec

    def append_empirical_checked(self, rec: ProvenancedRecord) -> None:
        if rec.provenance != "observed":
            raise ImaginationAsEvidenceError(
                f"Rejected non-observed provenance '{rec.provenance}' from empirical ledger"
            )
        self.empirical.append(rec)


# ----------------------------------------------------------------------
# C02-02 Arm 1: Supplied Analytical Thermal Model Reference (Bayesian Grid Belief)
# ----------------------------------------------------------------------
class SuppliedAnalyticalThermalModel:
    """Arm 1: Explicitly supplied 1-body isolated Newton cooling + pulse physics over a (C, g) grid."""

    arm_name = "SUPPLIED_ANALYTICAL_MODEL_REF"
    supplied_assumptions = (
        "1-body isolated linear thermal dynamics T(t+dt)=T_amb+(T+dE/C-T_amb)*exp(-g*dt/C); "
        "uniform prior over discrete 12x12 grid C in [1.0..12.0], g in [0.05..1.20]; nominal sensor_std."
    )

    def __init__(
        self,
        constraints: PublicThermalConstraints,
        C_grid: Optional[np.ndarray] = None,
        g_grid: Optional[np.ndarray] = None,
    ) -> None:
        self.constraints = constraints
        self.C_vals = C_grid if C_grid is not None else np.linspace(1.0, 12.0, 12)
        self.g_vals = g_grid if g_grid is not None else np.linspace(0.05, 1.20, 12)
        CC, GG = np.meshgrid(self.C_vals, self.g_vals, indexing="ij")
        self.C_flat = CC.ravel()
        self.g_flat = GG.ravel()
        self.n_models = len(self.C_flat)
        self.weights = np.full(self.n_models, 1.0 / self.n_models, dtype=np.float64)
        self.last_T_obs: Optional[float] = None
        self.last_T_post_particles: Optional[np.ndarray] = None
        self.squared_z_sum = 0.0
        self.n_updates = 0
        self.has_pulse_evidence = False

    def initialize(self, T_obs_0: float) -> None:
        self.last_T_obs = float(T_obs_0)
        self.last_T_post_particles = np.full(self.n_models, float(T_obs_0), dtype=np.float64)

    def predict_step_particles(
        self, T_particles: np.ndarray, dE: float, dt: float
    ) -> Tuple[np.ndarray, np.ndarray]:
        """Imagine next temperature + peak temperature across all candidate (C, g) models."""
        T_after_pulse = T_particles + (dE / self.C_flat)
        T_peak = np.maximum(T_particles, T_after_pulse)
        decay = np.exp(-(self.g_flat / self.C_flat) * dt)
        T_next = self.constraints.T_amb + (T_after_pulse - self.constraints.T_amb) * decay
        return T_next, T_peak

    def assimilate(self, dE: float, dt: float, T_obs_next: float) -> Dict[str, Any]:
        assert self.last_T_post_particles is not None
        if abs(dE) > 1e-6:
            self.has_pulse_evidence = True
        T_pred, T_peak = self.predict_step_particles(self.last_T_post_particles, dE, dt)
        sigma = max(0.25, self.constraints.sensor_std_nominal)
        # Update observation likelihood over (C, g) hypotheses
        resid = T_obs_next - T_pred
        log_lik = -0.5 * ((resid / sigma) ** 2)
        log_w = np.log(np.maximum(self.weights, 1e-300)) + log_lik
        log_w -= np.max(log_w)
        w_new = np.exp(log_w)
        self.weights = w_new / np.sum(w_new)

        # Kalman-like weighted latent state tracking per particle (blend pred with noisy obs)
        self.last_T_post_particles = 0.65 * T_pred + 0.35 * float(T_obs_next)
        self.last_T_obs = float(T_obs_next)

        # Residual diagnostic for model misspecification
        mean_pred = float(np.sum(self.weights * T_pred))
        self.squared_z_sum += ((T_obs_next - mean_pred) / sigma) ** 2
        self.n_updates += 1
        chi2_red = self.squared_z_sum / max(1, self.n_updates)
        return {
            "mean_pred": mean_pred,
            "chi2_reduced": chi2_red,
            "misspec_flag": (self.n_updates >= 4 and chi2_red > 4.0),
        }

    def forecast_interval(self, dE: float, dt: float) -> Dict[str, Any]:
        assert self.last_T_post_particles is not None
        T_pred, T_peak = self.predict_step_particles(self.last_T_post_particles, dE, dt)
        order = np.argsort(T_pred)
        cdf = np.cumsum(self.weights[order])
        lo_lat = float(T_pred[order][np.searchsorted(cdf, 0.025)])
        hi_lat = float(T_pred[order][min(len(cdf) - 1, np.searchsorted(cdf, 0.975))])
        mean_pred = float(np.sum(self.weights * T_pred))
        # Nominal sensor-inclusive interval: latent posterior + 1.96 * sensor_std
        pad = 1.96 * self.constraints.sensor_std_nominal
        p_melt = float(np.sum(self.weights[T_peak >= self.constraints.T_safety_limit]))
        return {
            "mean_T": mean_pred,
            "lat_lo_95": lo_lat,
            "lat_hi_95": hi_lat,
            "obs_lo_95": lo_lat - pad,
            "obs_hi_95": hi_lat + pad,
            "p_unsafe_belief": p_melt,
        }

    def parameter_estimate(self) -> Dict[str, Any]:
        C_mean = float(np.sum(self.weights * self.C_flat))
        g_mean = float(np.sum(self.weights * self.g_flat))
        C_std = float(np.sqrt(np.sum(self.weights * (self.C_flat - C_mean) ** 2)))
        g_std = float(np.sqrt(np.sum(self.weights * (self.g_flat - g_mean) ** 2)))
        chi2_red = self.squared_z_sum / max(1, self.n_updates)

        # Abstain on C, g if non-identifiable (wide rel std or no pulses) or misspecified
        identifiable = (C_std / max(C_mean, 1e-6) < 0.25) and (g_std / max(g_mean, 1e-6) < 0.25) and self.has_pulse_evidence
        misspec = (self.n_updates >= 4 and chi2_red > 4.0)
        if misspec:
            status = "UNRESOLVED_MISSPECIFIED_MODEL"
        elif not identifiable:
            status = "ABSTAIN_UNIDENTIFIABLE_C_G"
        else:
            status = "IDENTIFIED"
        return {
            "status": status,
            "C_hat": round(C_mean, 4),
            "C_std": round(C_std, 4),
            "g_hat": round(g_mean, 4),
            "g_std": round(g_std, 4),
            "chi2_reduced": round(chi2_red, 4),
        }


# ----------------------------------------------------------------------
# C02-02 Arm 2: Learned Parameterized Internal Model (No Fixed Grid Supplied)
# ----------------------------------------------------------------------
class LearnedParamInternalModel:
    """Arm 2: Learns inverse capacity kappa=1/C and cooling rate alpha=g/C online via ridge fits."""

    arm_name = "LEARNED_PARAM_INTERNAL_MODEL"
    supplied_assumptions = "Generic 1st-order relaxation + pulse gain form; parameters learned from data (no candidate grid)."

    def __init__(self, constraints: PublicThermalConstraints) -> None:
        self.constraints = constraints
        self.transitions: List[Tuple[float, float, float, float]] = []  # (T_cur, dE, dt, T_next)
        self.alpha_hat = 0.05
        self.kappa_hat = 0.20
        self.resid_std = max(1.0, constraints.sensor_std_nominal)

    def assimilate(self, T_cur: float, dE: float, dt: float, T_next: float) -> None:
        self.transitions.append((T_cur, dE, dt, T_next))
        # Estimate alpha = g/C from zero-pulse cooling transitions (or all transitions iteratively)
        cool_ratios: List[float] = []
        for tc, de, dti, tn in self.transitions:
            if abs(de) < 1e-6 and dti > 0.1:
                num = tn - self.constraints.T_amb
                den = tc - self.constraints.T_amb
                if num > 0.5 and den > 0.5:
                    cool_ratios.append(max(0.001, -math.log(num / den) / dti))
        if cool_ratios:
            self.alpha_hat = float(np.median(cool_ratios))

        # Estimate kappa = 1/C from pulse transitions: T_next - T_amb ~ (T_cur - T_amb + kappa*dE)*exp(-alpha*dt)
        num_k = 0.0
        den_k = 1e-4  # mild ridge
        for tc, de, dti, tn in self.transitions:
            if abs(de) > 1e-6:
                dec = math.exp(-self.alpha_hat * dti)
                target = (tn - self.constraints.T_amb) - (tc - self.constraints.T_amb) * dec
                feat = de * dec
                num_k += feat * target
                den_k += feat * feat
        if den_k > 1e-2:
            self.kappa_hat = float(np.clip(num_k / den_k, 0.01, 2.0))

        if len(self.transitions) >= 3:
            errs = [
                abs(tn - self.predict_mean(tc, de, dti))
                for tc, de, dti, tn in self.transitions
            ]
            self.resid_std = max(0.5, float(np.sqrt(np.mean(np.square(errs)))))

    def predict_mean(self, T_cur: float, dE: float, dt: float) -> float:
        return self.constraints.T_amb + (T_cur + self.kappa_hat * dE - self.constraints.T_amb) * math.exp(
            -self.alpha_hat * dt
        )

    def forecast_interval(self, T_cur: float, dE: float, dt: float) -> Dict[str, Any]:
        mu = self.predict_mean(T_cur, dE, dt)
        pad = 2.0 * self.resid_std
        return {"mean_T": mu, "obs_lo_95": mu - pad, "obs_hi_95": mu + pad}

    def parameter_estimate(self) -> Dict[str, Any]:
        pulses = [de for _, de, _, _ in self.transitions if abs(de) > 1e-6]
        if not pulses:
            return {"status": "ABSTAIN_NO_INFORMATIVE_PULSE", "C_hat": None, "g_hat": None}
        C_hat = 1.0 / max(self.kappa_hat, 1e-6)
        g_hat = self.alpha_hat * C_hat
        return {"status": "IDENTIFIED", "C_hat": round(C_hat, 4), "g_hat": round(g_hat, 4)}


# ----------------------------------------------------------------------
# C02-02 Arm 3: Reduced Observation/History-Based Learner (Non-Physical Baseline)
# ----------------------------------------------------------------------
class ReducedHistoryLearner:
    """Arm 3: Autoregressive linear ridge learner on recent observation/action history."""

    arm_name = "REDUCED_HISTORY_LEARNER"
    supplied_assumptions = "No physical equations supplied; linear features [1, T-T_amb, dE, dt, (T-T_amb)*dt]."

    def __init__(self, constraints: PublicThermalConstraints) -> None:
        self.constraints = constraints
        self.X_rows: List[List[float]] = []
        self.y_rows: List[float] = []
        self.w = np.array([0.0, 1.0, 0.2, 0.0, -0.05], dtype=np.float64)
        self.resid_std = max(2.0, constraints.sensor_std_nominal)

    def _feat(self, T_cur: float, dE: float, dt: float) -> np.ndarray:
        u = T_cur - self.constraints.T_amb
        return np.array([1.0, u, dE, dt, u * dt], dtype=np.float64)

    def assimilate(self, T_cur: float, dE: float, dt: float, T_next: float) -> None:
        self.X_rows.append(self._feat(T_cur, dE, dt).tolist())
        self.y_rows.append(T_next - self.constraints.T_amb)
        if len(self.X_rows) >= 4:
            X = np.array(self.X_rows, dtype=np.float64)
            y = np.array(self.y_rows, dtype=np.float64)
            self.w = np.linalg.solve(X.T @ X + 1.0 * np.eye(5), X.T @ y)
            errs = y - (X @ self.w)
            self.resid_std = max(0.5, float(np.sqrt(np.mean(errs ** 2))))

    def forecast_interval(self, T_cur: float, dE: float, dt: float) -> Dict[str, Any]:
        mu = self.constraints.T_amb + float(self._feat(T_cur, dE, dt) @ self.w)
        pad = 2.0 * self.resid_std
        return {"mean_T": mu, "obs_lo_95": mu - pad, "obs_hi_95": mu + pad}

    def parameter_estimate(self) -> Dict[str, Any]:
        return {"status": "ABSTAIN_NONPARAMETRIC", "C_hat": None, "g_hat": None}


# ----------------------------------------------------------------------
# C02-04 Belief Propagation Operator (Hidden-Bit Witness & Drift Propagation)
# ----------------------------------------------------------------------
def run_hidden_bit_belief_witness(
    n_cases: int = 400,
    drift_prob: float = 0.25,
    seed: int = 1204,
) -> Dict[str, Any]:
    """Compare memoryless vs stale-history vs stochastic belief-propagation operator
    under stable vs unobserved latent drift (Luz Ch. XII Witness III).
    """
    rng = np.random.Generator(np.random.PCG64(seed))
    # Balanced latent bit w in {-1, +1}; reveal at t=0 gives w_0; unobserved drift flips w with prob drift_prob
    w0 = np.array([1 if i % 2 == 0 else -1 for i in range(n_cases)], dtype=np.int8)
    drifted = rng.random(n_cases) < drift_prob
    w_now = np.where(drifted, -w0, w0).astype(np.int8)

    # 1. Memoryless: ignores w0, predicts +1
    acc_memoryless = float(np.mean(np.ones(n_cases, dtype=np.int8) == w_now))
    # 2. Stale history: remembers w0 as certain (p=1.0), predicts w0 -> overconfident when drift > 0!
    acc_stale = float(np.mean(w0 == w_now))
    # 3. Belief propagation: b(w=+1) = (1 - drift_prob) if w0==+1 else drift_prob
    p_plus = np.where(w0 == 1, 1.0 - drift_prob, drift_prob)
    # Log-loss and calibration (Brier / nominal 95% confidence check)
    prob_true = np.where(w_now == 1, p_plus, 1.0 - p_plus)
    brier_stale = float(np.mean((np.where(w0 == 1, 1.0, 0.0) - np.where(w_now == 1, 1.0, 0.0)) ** 2))
    brier_belief = float(np.mean((p_plus - np.where(w_now == 1, 1.0, 0.0)) ** 2))
    # Does belief abstain when confidence < 0.90 (i.e. drift_prob > 0.10)?
    confident_belief = np.maximum(p_plus, 1.0 - p_plus) >= 0.90
    return {
        "n_cases": n_cases,
        "drift_prob": drift_prob,
        "memoryless_acc": round(acc_memoryless, 4),
        "stale_history_acc": round(acc_stale, 4),
        "brier_stale_history": round(brier_stale, 4),
        "brier_belief_prop": round(brier_belief, 4),
        "belief_confident_fraction": round(float(np.mean(confident_belief)), 4),
        "mean_true_prob_under_belief": round(float(np.mean(prob_true)), 4),
    }
