"""Compact non-wave temporal mechanisms for Commission 05 Track A (C03-04A) & Track B (AMPHORA-00).

Explicitly distinguishes:
- Supplied analytical priors vs online learned transition/decay rates.
- Stale historical memory vs calibrated Bayesian Markov scalar belief vs compact [pos, vel] oscillator vs
  history-indexed relational trace.
"""

from __future__ import annotations

import math
import time
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Tuple

import numpy as np


@dataclass
class TemporalPrediction:
    prob_pos: float            # Calibrated P(y = +1)
    pred_label: Optional[int]    # +1, -1, or None if abstained
    abstained: bool
    horizon: int
    uncertainty_radius: float
    continuous_mean: float = 0.0
    continuous_std: float = 1.0


class MemorylessRef:
    """Uses only current observation (no historical retention)."""

    name = "3_MEMORYLESS_REF"
    model_kind = "reference_memoryless"

    def __init__(self) -> None:
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        return 16

    def reset_episode(self) -> None:
        pass

    def observe_reveal(self, obs_sign: int, reliability: float = 1.0) -> None:
        pass

    def step_silent(self, n_steps: int = 1) -> None:
        pass

    def predict(self, abstain_margin: float = 0.0) -> TemporalPrediction:
        return TemporalPrediction(prob_pos=0.5, pred_label=1 if abstain_margin <= 0.0 else None, abstained=abstain_margin > 0.0, horizon=0, uncertainty_radius=0.5)


class StaleHistoricalMemoryRef:
    """Remembers t=0 reveal verbatim without modeling subsequent drift or reveal noise."""

    name = "4_STALE_HISTORICAL_MEMORY"
    model_kind = "stale_memory"

    def __init__(self) -> None:
        self.latched_sign: int = 1
        self.steps_elapsed: int = 0
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        return 32

    def reset_episode(self) -> None:
        self.latched_sign = 1
        self.steps_elapsed = 0

    def observe_reveal(self, obs_sign: int, reliability: float = 1.0) -> None:
        t0 = time.process_time()
        self.latched_sign = 1 if obs_sign >= 0 else -1
        self.steps_elapsed = 0
        self.cpu_s += time.process_time() - t0

    def step_silent(self, n_steps: int = 1) -> None:
        self.steps_elapsed += n_steps

    def predict(self, abstain_margin: float = 0.0) -> TemporalPrediction:
        p = 0.99 if self.latched_sign > 0 else 0.01  # Overconfident stale probability
        return TemporalPrediction(prob_pos=p, pred_label=self.latched_sign, abstained=False, horizon=self.steps_elapsed, uncertainty_radius=0.01)


class ScalarProbabilisticBelief:
    """Exact 1-bit Markov hidden-state posterior filter (P(z_t = +1)).

    Supports BOTH:
    - supplied known (obs_noise_eta, drift_p)
    - learned online MLE estimate of drift_p / persistence from historical terminal outcomes (no truth leak!).
    """

    def __init__(self, obs_noise_eta: float = 0.0, drift_p: float = 0.0, learn_online: bool = False) -> None:
        self.obs_noise_eta = float(obs_noise_eta)
        self.drift_p = float(drift_p)
        self.learn_online = bool(learn_online)
        self.name = "5b_SCALAR_BELIEF_LEARNED" if learn_online else "5a_SCALAR_BELIEF_SUPPLIED"
        self.model_kind = "learned_probabilistic" if learn_online else "supplied_analytical"

        self.p_pos: float = 0.5
        self.steps_elapsed: int = 0
        self.last_obs_sign: Optional[int] = None
        # Online Beta empirical estimator for drift probability per silent horizon window
        self.emp_same_count: float = 2.0  # weak symmetric Beta(2,1) prior -> slight persistence
        self.emp_total_count: float = 3.0
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        return 96

    def reset_episode(self) -> None:
        self.p_pos = 0.5
        self.steps_elapsed = 0
        self.last_obs_sign = None

    def observe_reveal(self, obs_sign: int, obs_noise_eta: Optional[float] = None) -> None:
        t0 = time.process_time()
        eta = self.obs_noise_eta if obs_noise_eta is None else float(obs_noise_eta)
        s = 1 if obs_sign >= 0 else -1
        self.last_obs_sign = s
        self.steps_elapsed = 0
        # Exact Bayes update from uniform prior 0.5 under symmetric flip noise eta
        self.p_pos = (1.0 - eta) if s == 1 else eta
        self.cpu_s += time.process_time() - t0

    def step_silent(self, n_steps: int = 1, step_drift_p: Optional[float] = None) -> None:
        t0 = time.process_time()
        p_flip = self.drift_p if step_drift_p is None else float(step_drift_p)
        if self.learn_online:
            # Estimate effective per-step flip rate from empirical retention
            emp_stay = self.emp_same_count / max(1.0, self.emp_total_count)
            p_flip = float(np.clip(1.0 - emp_stay, 0.0, 0.5))
        for _ in range(n_steps):
            self.p_pos = self.p_pos * (1.0 - p_flip) + (1.0 - self.p_pos) * p_flip
            self.steps_elapsed += 1
        self.cpu_s += time.process_time() - t0

    def update_terminal_feedback(self, y_obs: int) -> None:
        """Online post-episode supervised update from observable outcome only."""
        if self.learn_online and self.last_obs_sign is not None and self.steps_elapsed > 0:
            same = 1.0 if ((1 if y_obs >= 0 else -1) == self.last_obs_sign) else 0.0
            # Approximate per-step retention via n-th root or direct horizon stats
            self.emp_same_count += same
            self.emp_total_count += 1.0

    def predict(self, abstain_margin: float = 0.10) -> TemporalPrediction:
        conf_gap = abs(self.p_pos - 0.5)
        abstain = conf_gap < abstain_margin
        lbl = None if abstain else (1 if self.p_pos >= 0.5 else -1)
        return TemporalPrediction(
            prob_pos=float(self.p_pos),
            pred_label=lbl,
            abstained=abstain,
            horizon=self.steps_elapsed,
            uncertainty_radius=float(math.sqrt(max(0.0, self.p_pos * (1.0 - self.p_pos)))),
        )


class CompactPosVelDynamicalModel:
    """Compact 2D damped linear oscillator [x, v] (+ optional Kalman covariance) using only 2 scalars.

    Directly comparable to CHLADNI-02's 28x28=784 grid on continuous tracking & discrete sign retention!
    """

    name = "6_COMPACT_POS_VEL_DYNAMICAL"
    model_kind = "compact_dynamical_learned"

    def __init__(self, omega0: float = 0.55, gamma: float = 0.08, dt: float = 0.25, learn_gain: bool = True) -> None:
        self.omega0 = float(omega0)
        self.gamma = float(gamma)
        self.dt = float(dt)
        self.learn_gain = bool(learn_gain)
        self.x: float = 0.0
        self.v: float = 0.0
        self.steps_elapsed: int = 0
        self.readout_scale: float = 1.0
        self.res_std: float = 0.25
        self._resids: List[float] = []
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        # 2 floats state + parameters (~64 bytes) vs CHLADNI 37,632 bytes
        return 64

    def reset_episode(self) -> None:
        self.x = 0.0
        self.v = 0.0
        self.steps_elapsed = 0

    def inject_signal(self, val: float, v_init: float = 0.0) -> None:
        t0 = time.process_time()
        self.x = float(val)
        self.v = float(v_init)
        self.steps_elapsed = 0
        self.cpu_s += time.process_time() - t0

    def evolve(self, n_substeps: int = 1, forcing: float = 0.0) -> None:
        t0 = time.process_time()
        h = self.dt
        for _ in range(n_substeps):
            acc = forcing - (self.omega0 ** 2) * self.x - self.gamma * self.v
            v_half = self.v + 0.5 * h * acc
            x_next = self.x + h * v_half
            acc_next = forcing - (self.omega0 ** 2) * x_next - self.gamma * v_half
            v_next = (v_half + 0.5 * h * acc_next) / (1.0 + 0.5 * h * self.gamma)
            self.x = x_next
            self.v = v_next
        self.steps_elapsed += n_substeps
        self.cpu_s += time.process_time() - t0

    def assimilate_observation(self, y_obs: float, gain_pos: float = 0.65, gain_vel: float = 0.20) -> None:
        t0 = time.process_time()
        innov = float(y_obs) - self.x
        self._resids.append(abs(innov))
        if len(self._resids) > 3:
            self.res_std = max(0.15, float(np.std(self._resids[-32:])))
        self.x += gain_pos * innov
        self.v += gain_vel * (innov / max(1e-3, self.dt))
        self.cpu_s += time.process_time() - t0

    def predict_continuous(self, n_substeps: int) -> Tuple[float, float]:
        """Imagine horizon rollout WITHOUT mutating live state."""
        t0 = time.process_time()
        x_t, v_t = self.x, self.v
        h = self.dt
        for _ in range(n_substeps):
            acc = -(self.omega0 ** 2) * x_t - self.gamma * v_t
            v_half = v_t + 0.5 * h * acc
            x_next = x_t + h * v_half
            acc_next = -(self.omega0 ** 2) * x_next - self.gamma * v_half
            v_t = (v_half + 0.5 * h * acc_next) / (1.0 + 0.5 * h * self.gamma)
            x_t = x_next
        # Propagate empirical residual uncertainty cleanly
        unc = self.res_std * math.sqrt(1.0 + 0.25 * n_substeps)
        self.cpu_s += time.process_time() - t0
        return float(x_t), float(1.96 * unc)

    def predict_binary(self, abstain_margin: float = 0.10) -> TemporalPrediction:
        # Calibrated logistic mapping from decayed state amplitude x
        logit = float(np.clip(2.0 * self.x * self.readout_scale, -8.0, 8.0))
        p_pos = 1.0 / (1.0 + math.exp(-logit))
        abstain = abs(p_pos - 0.5) < abstain_margin
        lbl = None if abstain else (1 if p_pos >= 0.5 else -1)
        return TemporalPrediction(prob_pos=p_pos, pred_label=lbl, abstained=abstain, horizon=self.steps_elapsed, uncertainty_radius=0.5 - abs(p_pos - 0.5))


class HistoryIndexedRelationalLearner:
    """VESPER-compatible timestamped EIDOLON trace + calibrated exponential-credibility decay."""

    name = "7_HISTORY_INDEXED_RELATIONAL"
    model_kind = "relational_history_learned"

    def __init__(self, half_life_steps: float = 8.0) -> None:
        self.half_life = float(half_life_steps)
        self.traces: Dict[str, Tuple[int, int, float]] = {}  # key -> (val, t_obs, reliability)
        self.current_t: int = 0
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        return 128 + len(self.traces) * 64

    def reset_episode(self) -> None:
        self.traces.clear()
        self.current_t = 0

    def record_fact(self, entity_key: str, sign_val: int, reliability: float = 1.0) -> None:
        t0 = time.process_time()
        self.traces[entity_key] = (1 if sign_val >= 0 else -1, self.current_t, float(reliability))
        self.cpu_s += time.process_time() - t0

    def step_silent(self, n_steps: int = 1) -> None:
        self.current_t += n_steps

    def predict(self, entity_key: str, drift_rate_est: float = 0.05, abstain_margin: float = 0.10) -> TemporalPrediction:
        t0 = time.process_time()
        if entity_key not in self.traces:
            self.cpu_s += time.process_time() - t0
            return TemporalPrediction(prob_pos=0.5, pred_label=None, abstained=True, horizon=0, uncertainty_radius=0.5)
        val, t_obs, rel = self.traces[entity_key]
        age = max(0, self.current_t - t_obs)
        # Markov survival probability over age with transition flip rate drift_rate_est
        stay = 0.5 + 0.5 * ((1.0 - 2.0 * min(0.5, drift_rate_est)) ** age)
        p_match = rel * stay + (1.0 - rel) * (1.0 - stay)
        p_pos = p_match if val == 1 else (1.0 - p_match)
        abstain = abs(p_pos - 0.5) < abstain_margin
        lbl = None if abstain else (1 if p_pos >= 0.5 else -1)
        self.cpu_s += time.process_time() - t0
        return TemporalPrediction(prob_pos=float(p_pos), pred_label=lbl, abstained=abstain, horizon=age, uncertainty_radius=abs(0.5 - abs(p_pos - 0.5)))
