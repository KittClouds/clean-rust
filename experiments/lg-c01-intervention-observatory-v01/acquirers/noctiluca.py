"""NOCTILUCA (Track B2): Persistent-surprise scouting under R3 access with estimated noise,
fixed vs adaptive confirmation policies, rare-context discovery, and sticky/correlated noise controls.
"""

from __future__ import annotations

import math
import time
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from sim.binary_world import BlindWorldInterface, WorldSpec, evaluate_clean_truth
from sim.terra01 import RegimeViolationError
from acquirers.learners import _hoeffding_radius


class StickyNoiseWorldInterface(BlindWorldInterface):
    """R3 world supporting sticky/temporally autocorrelated observation noise (rho in [0, 1))."""

    def __init__(
        self,
        spec: WorldSpec,
        regime: str = "R3",
        noise_tag: str = "R3_IND_NOISE",
        query_seed: int = 0,
        sticky_rho: float = 0.0,
    ) -> None:
        super().__init__(
            spec=spec,
            regime=regime,
            noise_tag=noise_tag,
            query_seed=query_seed,
            track_seen_hashes=False,
        )
        self.sticky_rho = float(sticky_rho)
        self._last_flip: bool = False

    def _apply_noise(
        self,
        y_clean: np.ndarray,
        X: np.ndarray,
        shared_flip_mask: Optional[np.ndarray] = None,
    ) -> Tuple[np.ndarray, np.ndarray]:
        if shared_flip_mask is not None or self.sticky_rho <= 0.0:
            return super()._apply_noise(y_clean, X, shared_flip_mask=shared_flip_mask)

        n = y_clean.shape[0]
        flips = np.zeros(n, dtype=bool)
        eta = self._spec.eta
        cur = self._last_flip
        for idx in range(n):
            if self._noise_rng.random() < self.sticky_rho:
                flips[idx] = cur
            else:
                cur = bool(self._noise_rng.random() < eta)
                flips[idx] = cur
        self._last_flip = cur
        y_noisy = np.where(flips, -y_clean, y_clean).astype(np.int8)
        return y_noisy, flips

    def repeat_noop_pairs(self, n: int) -> Tuple[np.ndarray, np.ndarray]:
        """Observe n consecutive repeat pairs (y1[i], y2[i]) adjacent in time."""
        if self.regime in ("R0", "R1"):
            raise RegimeViolationError(f"Repeat calibration forbidden in {self.regime}")
        if self.sticky_rho <= 0.0:
            return super().repeat_noop_pairs(n)

        X = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=(n, self.dim))
        if self._spec.world_type in ("pure_noise", "shuffled_alignment"):
            y1 = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
            y2 = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
        else:
            y_clean = evaluate_clean_truth(self._spec, X, self._rng)
            y1 = np.empty(n, dtype=np.int8)
            y2 = np.empty(n, dtype=np.int8)
            for i in range(n):
                yi1, _ = self._apply_noise(y_clean[i : i + 1], X[i : i + 1])
                yi2, _ = self._apply_noise(y_clean[i : i + 1], X[i : i + 1])
                y1[i] = yi1[0]
                y2[i] = yi2[0]
        self.cost.oracle_calls += 2 * n
        self.cost.repeat_calibration_calls += 2 * n
        self.cost.independent_observations += n
        self.cost.state_copies += n
        return y1, y2

    def lagged_repeat_pairs(self, n: int, lag_steps: int = 16) -> Tuple[np.ndarray, np.ndarray]:
        """R3 repeat pairs separated by lag_steps dummy ticks to decorrelate sticky noise."""
        if self.regime != "R3":
            raise RegimeViolationError("Lagged repeat pairs require R3")
        X = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=(n, self.dim))
        if self._spec.world_type in ("pure_noise", "shuffled_alignment"):
            y1 = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
            y2 = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
        else:
            y1 = np.empty(n, dtype=np.int8)
            y2 = np.empty(n, dtype=np.int8)
            y_clean = evaluate_clean_truth(self._spec, X, self._rng)
            dummy_x = X[0:1].repeat(max(1, lag_steps), axis=0)
            dummy_y = np.ones(max(1, lag_steps), dtype=np.int8)
            for i in range(n):
                yi1, _ = self._apply_noise(y_clean[i : i + 1], X[i : i + 1])
                y1[i] = yi1[0]
                if lag_steps > 0 and self.sticky_rho > 0.0:
                    _ = self._apply_noise(dummy_y, dummy_x)
                yi2, _ = self._apply_noise(y_clean[i : i + 1], X[i : i + 1])
                y2[i] = yi2[0]
        self.cost.oracle_calls += 2 * n
        self.cost.repeat_calibration_calls += 2 * n
        self.cost.state_copies += n
        return y1, y2

    def paired_flip_queries(
        self,
        masks: np.ndarray,
        base_X: Optional[np.ndarray] = None,
        base_y: Optional[np.ndarray] = None,
        conditioned_values: Optional[Dict[int, int]] = None,
    ) -> Tuple[np.ndarray, np.ndarray]:
        """Step paired queries sequentially in time when sticky_rho > 0."""
        if self.sticky_rho <= 0.0 or base_X is not None:
            return super().paired_flip_queries(
                masks, base_X=base_X, base_y=base_y, conditioned_values=conditioned_values
            )
        if self.regime != "R3":
            raise RegimeViolationError(f"Counterfactual paired flip queries require R3; got {self.regime}")
        masks_bool = np.asarray(masks, dtype=bool)
        n = masks_bool.shape[0]
        X = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=(n, self.dim))
        if conditioned_values:
            for col, val in conditioned_values.items():
                X[:, col] = np.int8(val)
        X_pert = X.copy()
        X_pert[masks_bool] *= -1

        y_clean1 = evaluate_clean_truth(self._spec, X, self._rng)
        y_clean2 = evaluate_clean_truth(self._spec, X_pert, self._rng)
        y1 = np.empty(n, dtype=np.int8)
        y2 = np.empty(n, dtype=np.int8)
        for i in range(n):
            yi1, _ = self._apply_noise(y_clean1[i : i + 1], X[i : i + 1])
            yi2, _ = self._apply_noise(y_clean2[i : i + 1], X_pert[i : i + 1])
            y1[i] = yi1[0]
            y2[i] = yi2[0]

        self.cost.mask_generation_calls += 1
        self.cost.variables_actuated += int(np.count_nonzero(masks_bool))
        self.cost.state_copies += n
        self.cost.oracle_calls += 2 * n
        self.cost.independent_observations += n
        self.cost.random_bits_generated += n * self.dim
        return y1, y2


@dataclass
class NoctilucaResult:
    policy: str
    regime: str
    noise_tag: str
    status: str                         # RESOLVED, UNRESOLVED_STICKY_NOISE, UNRESOLVED_AMBIGUOUS
    confirmed_coords: Tuple[int, ...]
    unresolved_coords: Tuple[int, ...]
    sticky_noise_detected: bool
    q_imm_hat: float
    q_lag_hat: float
    q_used: float
    surprise_scores: Dict[int, float]
    oracle_calls: int
    state_copies: int
    cpu_time_s: float


def run_noctiluca_scout(
    world: StickyNoiseWorldInterface,
    policy: str = "adaptive",              # "fixed" or "adaptive"
    sticky_guard: bool = True,
    n_episodes: int = 6,
    scout_probes_per_ep: int = 48,
    fixed_confirm_n: int = 128,
    adaptive_looks: Tuple[int, ...] = (64, 128, 256, 512, 1024),
    n_cal: int = 512,
    delta: float = 0.01,
    min_excess_m: float = 0.08,
    conditioned_values: Optional[Dict[int, int]] = None,
    seed: int = 4242,
) -> NoctilucaResult:
    """Persistent-surprise scouting with R3 estimated noise and fixed/adaptive confirmation."""
    if world.regime != "R3":
        raise RegimeViolationError(f"NOCTILUCA requires R3 access, got {world.regime}")

    t0_c = time.process_time()
    d = world.dim

    # 1. Noise floor calibration: immediate pairs vs lagged pairs (sticky-noise check)
    y_i1, y_i2 = world.repeat_noop_pairs(n_cal)
    q_imm = float(np.mean(y_i1 != y_i2))
    r_cal = _hoeffding_radius(n_cal, delta / 4.0)

    if sticky_guard:
        y_l1, y_l2 = world.lagged_repeat_pairs(min(n_cal, 256), lag_steps=16)
        q_lag = float(np.mean(y_l1 != y_l2))
        r_lag = _hoeffding_radius(min(n_cal, 256), delta / 4.0)
        sticky_detected = (q_lag - q_imm) > (r_cal + r_lag) * 0.5
        if sticky_detected:
            # Conservative effective noise floor uses decorrelated lagged estimate;
            # also estimate Markov autocorrelation rho_est to deflate effective sample count n_eff!
            q_used = max(q_imm, q_lag)
            r_cal_eff = max(r_cal, r_lag)
            rho_est = min(0.90, max(0.0, 1.0 - (q_imm / max(q_lag, 1e-6))))
            ess_factor = (1.0 - rho_est) / (1.0 + rho_est)
        else:
            q_used = q_imm
            r_cal_eff = r_cal
            ess_factor = 1.0
    else:
        q_lag = q_imm
        sticky_detected = False
        q_used = q_imm
        r_cal_eff = r_cal
        ess_factor = 1.0

    # 2. Multi-episode persistent surprise accumulation (never uses oracle eta!)
    rng = np.random.Generator(np.random.PCG64(seed))
    cum_disagree = np.zeros(d, dtype=np.int64)
    cum_probes = np.zeros(d, dtype=np.int64)
    suspects: set[int] = set()

    # Screen coordinates across episodes using modest batches; accumulate persistent excess surprise
    ep_probes = max(16, scout_probes_per_ep // n_episodes)
    alpha_ep = (delta / 4.0) / max(1, d * n_episodes)
    for _ep in range(n_episodes):
        cond = conditioned_values
        for i in range(d):
            masks = np.zeros((ep_probes, d), dtype=bool)
            masks[:, i] = True
            y1, y2 = world.paired_flip_queries(masks, conditioned_values=cond)
            cum_disagree[i] += int(np.count_nonzero(y1 != y2))
            cum_probes[i] += ep_probes

            p_cum = cum_disagree[i] / cum_probes[i]
            n_eff_ep = max(1, int(cum_probes[i] * ess_factor))
            r_s = _hoeffding_radius(n_eff_ep, alpha_ep)
            if (p_cum - q_used) > max(0.03, r_s * 0.5 + r_cal_eff * 0.5):
                suspects.add(i)

    # 3. Confirmation stage on suspects (fixed vs adaptive with explicit error budget)
    confirmed: List[int] = []
    unresolved: List[int] = []
    surprise_scores = {
        int(i): round(float(cum_disagree[i] / max(1, cum_probes[i]) - q_used), 5)
        for i in sorted(suspects)
    }

    cand_list = sorted(suspects)
    M_cand = max(1, len(cand_list))

    if policy == "fixed":
        alpha_conf = (delta / 2.0) / M_cand
        n_eff_c = max(1, int(fixed_confirm_n * ess_factor))
        r_conf = _hoeffding_radius(n_eff_c, alpha_conf) + r_cal_eff
        for i in cand_list:
            masks = np.zeros((fixed_confirm_n, d), dtype=bool)
            masks[:, i] = True
            y1, y2 = world.paired_flip_queries(masks, conditioned_values=conditioned_values)
            p_hat = float(np.mean(y1 != y2))
            d_hat = p_hat - q_used
            if d_hat - r_conf > min_excess_m:
                confirmed.append(i)
            elif d_hat + r_conf >= min_excess_m:
                unresolved.append(i)
    elif policy == "adaptive":
        L_conf = len(adaptive_looks)
        alpha_conf = (delta / 2.0) / (M_cand * L_conf)
        for i in cand_list:
            dis = 0
            n_so_far = 0
            state = "UNRESOLVED"
            for target_n in adaptive_looks:
                add_n = target_n - n_so_far
                masks = np.zeros((add_n, d), dtype=bool)
                masks[:, i] = True
                y1, y2 = world.paired_flip_queries(masks, conditioned_values=conditioned_values)
                dis += int(np.count_nonzero(y1 != y2))
                n_so_far = target_n
                p_hat = dis / n_so_far
                n_eff_a = max(1, int(n_so_far * ess_factor))
                r_tot = _hoeffding_radius(n_eff_a, alpha_conf) + r_cal_eff
                d_hat = p_hat - q_used
                if d_hat - r_tot > min_excess_m:
                    state = "CONFIRMED"
                    break
                elif d_hat + r_tot < min_excess_m:
                    state = "QUIET"
                    break
            if state == "CONFIRMED":
                confirmed.append(i)
            elif state == "UNRESOLVED":
                unresolved.append(i)
    else:
        raise ValueError(f"Unknown policy: {policy}")

    if sticky_detected and len(unresolved) > 0:
        status = "UNRESOLVED_STICKY_NOISE"
    elif len(unresolved) > 0:
        status = "UNRESOLVED_AMBIGUOUS"
    else:
        status = "RESOLVED"

    cpu_s = time.process_time() - t0_c
    return NoctilucaResult(
        policy=f"{policy}_{'guarded' if sticky_guard else 'unguarded'}",
        regime=world.regime,
        noise_tag=world.noise_tag,
        status=status,
        confirmed_coords=tuple(sorted(confirmed)),
        unresolved_coords=tuple(sorted(unresolved)),
        sticky_noise_detected=sticky_detected,
        q_imm_hat=round(q_imm, 6),
        q_lag_hat=round(q_lag, 6),
        q_used=round(q_used, 6),
        surprise_scores=surprise_scores,
        oracle_calls=world.cost.oracle_calls,
        state_copies=world.cost.state_copies,
        cpu_time_s=round(cpu_s, 6),
    )
