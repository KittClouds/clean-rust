"""Forward-only R2 physical worlds for Commission 03 (C02-01..C02-04).

Strictly enforces single-timeline forward-only execution:
- No reset(), no clone(), no matched-start counterfactual queries.
- Learners receive ONLY chronological observations, public action descriptions,
  and public constraints. Hidden support, true C/g, and future states are never exposed.
"""

from __future__ import annotations

import copy
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from sim.binary_world import WorldSpec, evaluate_clean_truth
from sim.terra01 import NoiseConfig, RegimeViolationError, Terra01Simulator, ThermalBody


class ForwardR2BinaryWorld:
    """Single-timeline R2 binary world with chronological transitions only."""

    def __init__(
        self,
        spec: WorldSpec,
        seed: int = 1001,
        sticky_rho: float = 0.0,
        state_dependent_lock: bool = False,
        regime_change_step: Optional[int] = None,
        post_change_support: Optional[Tuple[int, ...]] = None,
        post_change_sign: Optional[int] = None,
    ) -> None:
        self._spec = copy.deepcopy(spec)
        self.dim = int(spec.dim)
        self.regime = "R2"
        self._rng = np.random.Generator(np.random.PCG64(seed))
        self._noise_rng = np.random.Generator(np.random.PCG64(seed + 104729))
        self.sticky_rho = float(sticky_rho)
        self._last_flip = False
        self.state_dependent_lock = bool(state_dependent_lock)
        self.regime_change_step = regime_change_step
        self.post_change_support = post_change_support
        self.post_change_sign = post_change_sign

        # Initialize single timeline state
        self._state: np.ndarray = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=self.dim)
        self.step_count = 0
        self.action_count = 0
        self.obs_count = 0
        self.rejected_actions = 0
        self.variables_actuated = 0

    def _current_spec(self) -> WorldSpec:
        if self.regime_change_step is not None and self.step_count >= self.regime_change_step:
            sp = copy.deepcopy(self._spec)
            if self.post_change_support is not None:
                sp.support = self.post_change_support
            if self.post_change_sign is not None:
                sp.sign = self.post_change_sign
            return sp
        return self._spec

    def _eval_noisy_y(self, x: np.ndarray) -> int:
        sp = self._current_spec()
        y_clean = int(evaluate_clean_truth(sp, x[None, :], self._rng)[0])
        if self.sticky_rho > 0.0:
            if self._noise_rng.random() < self.sticky_rho:
                flip = self._last_flip
            else:
                flip = bool(self._noise_rng.random() < sp.eta)
                self._last_flip = flip
        else:
            flip = bool(self._noise_rng.random() < sp.eta)
        self.obs_count += 1
        return -y_clean if flip else y_clean

    def feasible_action_mask(self) -> np.ndarray:
        """Publicly observable action availability given current observable state."""
        avail = np.ones(self.dim, dtype=bool)
        if self.state_dependent_lock:
            # Example state-dependent constraint: when x[0] == -1, odd-indexed actuators >= 10 are locked
            if int(self._state[0]) == -1:
                avail[11::2] = False
        return avail

    def observe_current(self) -> Tuple[np.ndarray, int, np.ndarray]:
        """Observe current input state (fully visible state vector), noisy y, and public feasible mask."""
        y = self._eval_noisy_y(self._state)
        return self._state.copy(), y, self.feasible_action_mask()

    def apply_action(self, flip_mask: np.ndarray) -> Tuple[np.ndarray, int, bool]:
        """Advance timeline by applying feasible flip mask. Returns (x_next, y_next, accepted)."""
        mask = np.asarray(flip_mask, dtype=bool)
        if mask.shape != (self.dim,):
            raise ValueError(f"Expected mask shape ({self.dim},), got {mask.shape}")

        avail = self.feasible_action_mask()
        if np.any(mask & ~avail):
            # Infeasible action rejected: state stays unchanged, timeline advances 1 step
            self.rejected_actions += 1
            self.step_count += 1
            self.action_count += 1
            y = self._eval_noisy_y(self._state)
            return self._state.copy(), y, False

        self._state = self._state.copy()
        self._state[mask] *= -1
        self.step_count += 1
        self.action_count += 1
        self.variables_actuated += int(np.count_nonzero(mask))
        y = self._eval_noisy_y(self._state)
        return self._state.copy(), y, True

    def natural_ambient_step(self, coupled_pairs: bool = False) -> Tuple[np.ndarray, int]:
        """R1 passive temporal evolution: world evolves naturally without learner intervention."""
        if coupled_pairs:
            # Ambient drift flips pairs of adjacent variables together (creates coupled cancellation hazard!)
            flip = self._rng.random(self.dim // 2) < 0.25
            mask = np.repeat(flip, 2)
            if len(mask) < self.dim:
                mask = np.concatenate([mask, [False]])
        else:
            mask = self._rng.random(self.dim) < 0.25
        self._state = self._state.copy()
        self._state[mask] *= -1
        self.step_count += 1
        y = self._eval_noisy_y(self._state)
        return self._state.copy(), y

    def reset(self) -> None:
        raise RegimeViolationError("reset() forbidden in forward-only R2 world")

    def clone(self) -> None:
        raise RegimeViolationError("clone() forbidden in forward-only R2 world")


@dataclass(frozen=True)
class PublicThermalConstraints:
    """Publicly declared experimental constraints (never leaks true C, g, or hidden melt)."""

    T_amb: float
    T_safety_limit: float          # Publicly known safety ceiling (e.g. T_melt or safe operating bound)
    max_pulse_energy: float
    min_pulse_energy: float
    sensor_std_nominal: float      # Public nominal sensor spec (may differ from actual under sensor fault!)
    max_steps: int


class ForwardR2ThermalWorld:
    """Single-timeline R2 physical thermal world backed by TERRA-01 (regime='R2').

    Supports optional coupled secondary body or phase-change for misspecification tests,
    while exposing ONLY chronological sensor readings and public constraints.
    """

    def __init__(
        self,
        specimen_body: ThermalBody,
        constraints: PublicThermalConstraints,
        extra_bodies: Optional[Sequence[ThermalBody]] = None,
        couplings: Optional[Dict[Tuple[str, str], float]] = None,
        sensor_std_actual: float = 0.5,
        sensor_bias: float = 0.0,
        sensor_seed: int = 4001,
        primary_id: Optional[str] = None,
    ) -> None:
        bodies = [copy.deepcopy(specimen_body)]
        if extra_bodies:
            bodies.extend(copy.deepcopy(b) for b in extra_bodies)
        self._sim = Terra01Simulator(
            bodies=bodies,
            T_amb=constraints.T_amb,
            couplings=couplings,
            regime="R2",
            noise_config=NoiseConfig(sensor_std=sensor_std_actual, sensor_seed=sensor_seed),
        )
        self.primary_id = primary_id if primary_id is not None else specimen_body.body_id
        self.constraints = constraints
        self._sensor_bias = float(sensor_bias)
        self._destroyed = False
        self.steps_taken = 0
        self.total_energy_spent = 0.0
        self.melt_events = 0
        self.safety_violations = 0
        self.history: List[Dict[str, Any]] = []

    @property
    def time(self) -> float:
        return float(self._sim.time)

    @property
    def is_destroyed(self) -> bool:
        return self._destroyed

    def observe(self) -> Dict[str, Any]:
        """Chronological noisy observation (does not leak true T, C, g)."""
        obs = self._sim.observe([self.primary_id])["readings"][self.primary_id]
        return {
            "time": float(self._sim.time),
            "T_obs": float(obs["T_obs"]) + self._sensor_bias,
            "phase_obs": obs["phase"],
            "destroyed": self._destroyed,
        }

    def step(self, delta_energy: float, dt: float) -> Dict[str, Any]:
        """Execute one forward R2 pulse + cooling interval on the single timeline."""
        if self._destroyed:
            return {
                "executed": False,
                "reason": "specimen_destroyed_irreversible",
                "obs": self.observe(),
                "melted_this_step": False,
            }

        # Clip to public actuator bounds
        dE = float(np.clip(delta_energy, self.constraints.min_pulse_energy, self.constraints.max_pulse_energy))
        dt_pos = max(0.0, float(dt))

        ev_pulse = self._sim.apply_pulse(self.primary_id, dE) if abs(dE) > 0.0 else []
        ev_flow = self._sim.advance(dt_pos) if dt_pos > 0.0 else []
        all_ev = ev_pulse + ev_flow

        self.steps_taken += 1
        self.total_energy_spent += abs(dE)

        melted = any(e.event_kind == "MELT" and e.owner_id == self.primary_id for e in all_ev)
        # Also check if specimen temperature crossed safety ceiling during interior pulse!
        true_T_now = self._sim.bodies[self.primary_id].T
        if melted or self._sim.bodies[self.primary_id].phase == "liquid":
            self.melt_events += 1
            self._destroyed = True
        if true_T_now > self.constraints.T_safety_limit or any(
            e.details.get("T_after", -1e9) > self.constraints.T_safety_limit for e in all_ev
        ):
            self.safety_violations += 1

        obs_after = self.observe()
        rec = {
            "step": self.steps_taken,
            "delta_energy": dE,
            "dt": dt_pos,
            "obs": obs_after,
            "melted_this_step": melted,
        }
        self.history.append(rec)
        return {
            "executed": True,
            "obs": obs_after,
            "melted_this_step": melted,
        }

    def evaluator_truth_snapshot(self) -> Dict[str, Any]:
        """EVALUATOR-ONLY readout for final scoring. Never call inside any learner/planner!"""
        b = self._sim.bodies[self.primary_id]
        return {
            "true_T": float(b.T),
            "true_C": float(b.C),
            "true_g": float(b.g),
            "true_phase": b.phase,
            "melt_events": self.melt_events,
            "safety_violations": self.safety_violations,
            "total_energy_spent": self.total_energy_spent,
        }
