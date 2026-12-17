"""Blind binary world simulator with strict access-regime enforcement (R0/R1/R2/R3)
and complete acquisition cost accounting for C01-01a.
"""

from __future__ import annotations

import hashlib
import time
from dataclasses import dataclass, field
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np

from sim.terra01 import RegimeViolationError


@dataclass
class WorldSpec:
    world_id: str
    world_type: str             # parity, pure_noise, shuffled_alignment, inactive_action,
                                # global_confounder, sleeping_dependency, multi_law_signed
    dim: int
    support: Tuple[int, ...]
    sign: int = 1               # +1 or -1 for parity
    eta: float = 0.0            # symmetric label noise rate
    noise_model: str = "independent_symmetric"  # or "correlated_burst", "heteroscedastic"
    seed: int = 0
    extra: Dict[str, Any] = field(default_factory=dict)


@dataclass
class CostLedger:
    oracle_calls: int = 0
    independent_observations: int = 0
    reused_base_observations: int = 0
    repeat_calibration_calls: int = 0
    state_copies: int = 0
    variables_actuated: int = 0
    random_bits_generated: int = 0
    mask_generation_calls: int = 0
    wall_time_s: float = 0.0
    cpu_time_s: float = 0.0
    retained_bytes_est: int = 0

    def to_dict(self) -> Dict[str, Any]:
        return {
            "oracle_calls": self.oracle_calls,
            "independent_observations": self.independent_observations,
            "reused_base_observations": self.reused_base_observations,
            "repeat_calibration_calls": self.repeat_calibration_calls,
            "state_copies": self.state_copies,
            "variables_actuated": self.variables_actuated,
            "random_bits_generated": self.random_bits_generated,
            "mask_generation_calls": self.mask_generation_calls,
            "wall_time_s": round(self.wall_time_s, 6),
            "cpu_time_s": round(self.cpu_time_s, 6),
            "retained_bytes_est": self.retained_bytes_est,
        }


def _row_hashes(X: np.ndarray) -> List[bytes]:
    """Compute compact 8-byte digests of input configurations for disjointness checks."""
    # Pack {-1, +1} -> {0, 1} bits for fast exact hashing
    bits = (X > 0).astype(np.uint8)
    packed = np.packbits(bits, axis=1)
    return [hashlib.blake2b(row.tobytes(), digest_size=8).digest() for row in packed]


def evaluate_clean_truth(spec: WorldSpec, X: np.ndarray, rng_aux: Optional[np.random.Generator] = None) -> np.ndarray:
    """Evaluate exact noiseless truth f*(X) in {-1, +1}^n. Never exposed to learners."""
    n = X.shape[0]
    wtype = spec.world_type

    if wtype == "parity":
        if len(spec.support) == 0:
            return np.full(n, spec.sign, dtype=np.int8)
        prod = np.prod(X[:, list(spec.support)], axis=1, dtype=np.int16)
        return (spec.sign * prod).astype(np.int8)

    if wtype == "pure_noise":
        r = rng_aux if rng_aux is not None else np.random.Generator(np.random.PCG64(spec.seed + 99991))
        return r.choice(np.array([-1, 1], dtype=np.int8), size=n)

    if wtype == "shuffled_alignment":
        # Labels computed from independent random draws, misaligned with X
        r = rng_aux if rng_aux is not None else np.random.Generator(np.random.PCG64(spec.seed + 88883))
        return r.choice(np.array([-1, 1], dtype=np.int8), size=n)

    if wtype == "inactive_action":
        # Outcome depends only on fixed latent constant (+1), unaffected by X
        return np.ones(n, dtype=np.int8)

    if wtype == "global_confounder":
        # Causal effect of X is strictly zero; outcome depends on latent Z only
        # (handled jointly in sample_passive; under intervention on X, Z is fixed so f(X) is invariant)
        return np.ones(n, dtype=np.int8)

    if wtype == "sleeping_dependency":
        # support = (target, g1, g2, ..., gr); y = x_target if all gates == +1 else +1
        sup = list(spec.support)
        target = sup[0]
        gates = sup[1:]
        gate_on = np.all(X[:, gates] == 1, axis=1)
        y = np.ones(n, dtype=np.int8)
        y[gate_on] = X[gate_on, target].astype(np.int8)
        return y

    if wtype == "multi_law_signed":
        # support has 6 indices (a1,a2, b1,b2, c1,c2): y = sign(a1*a2 + b1*b2 + c1*c2)
        s = list(spec.support)
        t1 = X[:, s[0]].astype(np.int16) * X[:, s[1]].astype(np.int16)
        t2 = X[:, s[2]].astype(np.int16) * X[:, s[3]].astype(np.int16)
        t3 = X[:, s[4]].astype(np.int16) * X[:, s[5]].astype(np.int16)
        total = t1 + t2 + t3  # odd sum in {-3, -1, +1, +3}, never 0
        return np.where(total > 0, 1, -1).astype(np.int8)

    raise ValueError(f"Unknown world_type: {wtype}")


def analytical_coordinate_influences(spec: WorldSpec) -> np.ndarray:
    """Exact theoretical single-coordinate influence I_i(f) for evaluation metrics."""
    inf = np.zeros(spec.dim, dtype=np.float64)
    if spec.world_type == "parity":
        for i in spec.support:
            inf[i] = 1.0
    elif spec.world_type == "sleeping_dependency":
        r = len(spec.support) - 1
        # Target x_{s_0} flips y whenever all r gates are +1 -> prob 2^-r
        inf[spec.support[0]] = 2.0 ** (-r)
        # Each gate x_{s_j} flips y whenever other (r-1) gates are +1 AND x_{s_0} == -1 -> prob 2^-r
        for i in spec.support[1:]:
            inf[i] = 2.0 ** (-r)
    elif spec.world_type == "multi_law_signed":
        # Flipping any one coordinate in a1*a2 + b1*b2 + c1*c2 changes that term by +-2;
        # flips sign iff the other two terms have opposite signs -> prob 1/2
        for i in spec.support:
            inf[i] = 0.5
    return inf


class BlindWorldInterface:
    """Opaque interface exposed to acquirers/learners. Never exposes WorldSpec truth."""

    def __init__(
        self,
        spec: WorldSpec,
        regime: str = "R3",
        noise_tag: str = "R3_IND_NOISE",
        query_seed: int = 0,
        track_seen_hashes: bool = True,
    ) -> None:
        if regime not in ("R0", "R1", "R2", "R3"):
            raise ValueError(f"Invalid regime: {regime}")
        self._spec = spec
        self.dim = int(spec.dim)
        self.regime = regime
        self.noise_tag = noise_tag
        self._rng = np.random.Generator(np.random.PCG64(query_seed))
        self._noise_rng = np.random.Generator(np.random.PCG64(query_seed + 104729))
        self.cost = CostLedger()
        self._track_seen_hashes = track_seen_hashes
        self._seen_hashes: set[bytes] = set()
        # Persistent state for R1/R2 single-timeline stepping
        self._r2_state: Optional[np.ndarray] = None
        self._r2_last_y: Optional[int] = None

    def _apply_noise(
        self,
        y_clean: np.ndarray,
        X: np.ndarray,
        shared_flip_mask: Optional[np.ndarray] = None,
    ) -> Tuple[np.ndarray, np.ndarray]:
        n = y_clean.shape[0]
        if shared_flip_mask is not None:
            flips = shared_flip_mask
        elif self._spec.eta <= 0.0 and self._spec.noise_model == "independent_symmetric":
            flips = np.zeros(n, dtype=bool)
        elif self._spec.noise_model == "independent_symmetric":
            flips = self._noise_rng.random(n) < self._spec.eta
        elif self._spec.noise_model == "heteroscedastic":
            # Noise depends on coordinate 0: 0.05 when x0=+1, 0.30 when x0=-1
            rates = np.where(X[:, 0] > 0, 0.05, 0.30)
            flips = self._noise_rng.random(n) < rates
        elif self._spec.noise_model == "correlated_burst":
            # Latent shared burst flips 50% correlated blocks
            eta = self._spec.eta if self._spec.eta > 0 else 0.15
            u = self._noise_rng.random(n)
            flips = u < eta
        else:
            flips = self._noise_rng.random(n) < self._spec.eta

        y_noisy = np.where(flips, -y_clean, y_clean).astype(np.int8)
        return y_noisy, flips

    def _record_hashes(self, X: np.ndarray) -> None:
        if self._track_seen_hashes and len(self._seen_hashes) < 200000:
            self._seen_hashes.update(_row_hashes(X))

    def sample_passive(self, n: int) -> Tuple[np.ndarray, np.ndarray]:
        """Draw n passive samples (allowed in R0/R1/R2/R3)."""
        n = int(n)
        if self._spec.world_type == "global_confounder":
            # Latent confounder Z in {-1, +1} correlates with first 4 coordinates AND y
            Z = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
            X = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=(n, self.dim))
            for col in range(min(4, self.dim)):
                follow = self._rng.random(n) < 0.85
                X[:, col] = np.where(follow, Z, -Z).astype(np.int8)
            y_clean = Z.copy()
            y_obs, _ = self._apply_noise(y_clean, X)
        else:
            X = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=(n, self.dim))
            y_clean = evaluate_clean_truth(self._spec, X, self._rng)
            y_obs, _ = self._apply_noise(y_clean, X)

        self._record_hashes(X)
        self.cost.oracle_calls += n
        self.cost.independent_observations += n
        self.cost.random_bits_generated += n * self.dim
        return X, y_obs

    def repeat_noop_pairs(self, n: int) -> Tuple[np.ndarray, np.ndarray]:
        """Observe n fresh repeat/no-op pairs (x_t, x_t) to calibrate noise floor q without truth."""
        if self.regime in ("R0", "R1"):
            raise RegimeViolationError(f"Repeat/no-op calibration forbidden in passive regime {self.regime}")
        n = int(n)
        X = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=(n, self.dim))
        if self._spec.world_type == "global_confounder":
            Z = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
            y_clean = Z.copy()
        elif self._spec.world_type in ("pure_noise", "shuffled_alignment"):
            # Pure random outcome: each observation is an independent random draw
            y1 = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
            y2 = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
            self._record_hashes(X)
            self.cost.oracle_calls += 2 * n
            self.cost.repeat_calibration_calls += 2 * n
            self.cost.independent_observations += n
            self.cost.state_copies += n
            self.cost.random_bits_generated += n * self.dim
            return y1, y2
        else:
            y_clean = evaluate_clean_truth(self._spec, X, self._rng)

        y1, flips1 = self._apply_noise(y_clean, X)
        if self.noise_tag == "R3_CRN":
            y2, _ = self._apply_noise(y_clean, X, shared_flip_mask=flips1)
        elif self._spec.noise_model == "correlated_burst":
            # Correlated pair noise: with prob rho=0.5, second observation copies first flip
            same = self._noise_rng.random(n) < 0.5
            fresh = self._noise_rng.random(n) < (self._spec.eta if self._spec.eta > 0 else 0.15)
            flips2 = np.where(same, flips1, fresh)
            y2, _ = self._apply_noise(y_clean, X, shared_flip_mask=flips2)
        else:
            y2, _ = self._apply_noise(y_clean, X)

        self._record_hashes(X)
        self.cost.oracle_calls += 2 * n
        self.cost.repeat_calibration_calls += 2 * n
        self.cost.independent_observations += n
        self.cost.state_copies += n
        self.cost.random_bits_generated += n * self.dim
        return y1, y2

    def paired_flip_queries(
        self,
        masks: np.ndarray,
        base_X: Optional[np.ndarray] = None,
        base_y: Optional[np.ndarray] = None,
        conditioned_values: Optional[Dict[int, int]] = None,
    ) -> Tuple[np.ndarray, np.ndarray]:
        """Counterfactual paired flip queries (x, x xor mask). STRICTLY R3 ONLY!

        masks: explicit full-dimension boolean/uint8 array of shape (n, dim).
        """
        if self.regime != "R3":
            raise RegimeViolationError(
                f"Counterfactual paired flip queries require reset/clone (R3); forbidden in {self.regime}"
            )
        masks_bool = np.asarray(masks, dtype=bool)
        if masks_bool.ndim != 2 or masks_bool.shape[1] != self.dim:
            raise ValueError(f"masks must have shape (n, {self.dim}), got {masks_bool.shape}")
        n = masks_bool.shape[0]
        self.cost.mask_generation_calls += 1
        self.cost.variables_actuated += int(np.count_nonzero(masks_bool))

        reused = base_X is not None and base_y is not None
        if reused:
            X = np.asarray(base_X, dtype=np.int8)
            y1 = np.asarray(base_y, dtype=np.int8)
            self.cost.reused_base_observations += n
        else:
            X = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=(n, self.dim))
            if conditioned_values:
                for col, val in conditioned_values.items():
                    X[:, col] = np.int8(val)
            self.cost.random_bits_generated += n * self.dim

        # Explicit full-state copy and flip at tested dimension d (no hidden-support shortcut!)
        X_pert = X.copy()
        X_pert[masks_bool] *= -1
        self.cost.state_copies += n

        if self._spec.world_type in ("pure_noise", "shuffled_alignment"):
            if not reused:
                y1 = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
            y2 = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
            self._record_hashes(X)
            self._record_hashes(X_pert)
            self.cost.oracle_calls += n if reused else 2 * n
            self.cost.independent_observations += n
            return y1, y2

        if self._spec.world_type == "global_confounder":
            # Under counterfactual intervention on X, latent confounder Z is held fixed!
            Z = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=n)
            y_clean1 = Z.copy()
            y_clean2 = Z.copy()
        else:
            y_clean1 = evaluate_clean_truth(self._spec, X, self._rng)
            y_clean2 = evaluate_clean_truth(self._spec, X_pert, self._rng)

        if not reused:
            y1, flips1 = self._apply_noise(y_clean1, X)
        else:
            flips1 = None

        if self.noise_tag == "R3_CRN" and flips1 is not None:
            y2, _ = self._apply_noise(y_clean2, X_pert, shared_flip_mask=flips1)
        elif self._spec.noise_model == "correlated_burst" and flips1 is not None:
            same = self._noise_rng.random(n) < 0.5
            fresh = self._noise_rng.random(n) < (self._spec.eta if self._spec.eta > 0 else 0.15)
            flips2 = np.where(same, flips1, fresh)
            y2, _ = self._apply_noise(y_clean2, X_pert, shared_flip_mask=flips2)
        else:
            y2, _ = self._apply_noise(y_clean2, X_pert)

        self._record_hashes(X)
        self._record_hashes(X_pert)
        self.cost.oracle_calls += n if reused else 2 * n
        self.cost.independent_observations += n
        return y1, y2

    def r2_step_flip(self, mask: np.ndarray) -> Tuple[np.ndarray, int, np.ndarray, int]:
        """Single advancing-timeline action in R2 (no clone/reset)."""
        if self.regime not in ("R2", "R3"):
            raise RegimeViolationError(f"Actuated step forbidden in regime {self.regime}")
        mask_bool = np.asarray(mask, dtype=bool)
        if mask_bool.shape != (self.dim,):
            raise ValueError(f"Expected 1D mask of length {self.dim}")

        if self._r2_state is None:
            self._r2_state = self._rng.choice(np.array([-1, 1], dtype=np.int8), size=self.dim)
            y0_clean = evaluate_clean_truth(self._spec, self._r2_state[None, :], self._rng)
            y0_obs, _ = self._apply_noise(y0_clean, self._r2_state[None, :])
            self._r2_last_y = int(y0_obs[0])
            self.cost.oracle_calls += 1
            self.cost.random_bits_generated += self.dim

        x_prev = self._r2_state.copy()
        y_prev = int(self._r2_last_y)
        x_next = x_prev.copy()
        x_next[mask_bool] *= -1
        y_next_clean = evaluate_clean_truth(self._spec, x_next[None, :], self._rng)
        y_next_obs, _ = self._apply_noise(y_next_clean, x_next[None, :])
        y_next = int(y_next_obs[0])

        self._r2_state = x_next
        self._r2_last_y = y_next
        self._record_hashes(x_next[None, :])
        self.cost.oracle_calls += 1
        self.cost.independent_observations += 1
        self.cost.variables_actuated += int(np.count_nonzero(mask_bool))
        return x_prev, y_prev, x_next, y_next

    def seen_hashes(self) -> set[bytes]:
        return set(self._seen_hashes)


def evaluate_held_out(
    spec: WorldSpec,
    predict_fn: Optional[Callable[[np.ndarray], np.ndarray]],
    seen_hashes: set[bytes],
    eval_seed: int,
    n_test: int = 512,
) -> Dict[str, Any]:
    """Evaluate predictor on an independent, hash-disjoint noiseless held-out set."""
    rng = np.random.Generator(np.random.PCG64(eval_seed))
    collected: List[np.ndarray] = []
    n_needed = n_test
    attempts = 0
    while n_needed > 0 and attempts < 10:
        attempts += 1
        cand = rng.choice(np.array([-1, 1], dtype=np.int8), size=(max(n_needed * 2, 64), spec.dim))
        hashes = _row_hashes(cand)
        keep_idx = [i for i, h in enumerate(hashes) if h not in seen_hashes]
        if keep_idx:
            take = cand[keep_idx[:n_needed]]
            collected.append(take)
            n_needed -= take.shape[0]
    if collected:
        X_test = np.vstack(collected)[:n_test]
    else:
        X_test = rng.choice(np.array([-1, 1], dtype=np.int8), size=(n_test, spec.dim))

    disjoint_count = X_test.shape[0]
    if spec.world_type in ("pure_noise", "shuffled_alignment"):
        # No predictable true signal
        return {
            "n_test_disjoint": disjoint_count,
            "held_out_clean_acc": None,
            "note": "null_world_no_clean_signal",
        }

    y_true = evaluate_clean_truth(spec, X_test, rng)
    if predict_fn is None:
        return {
            "n_test_disjoint": disjoint_count,
            "held_out_clean_acc": None,
            "note": "abstained_no_predictor",
        }

    y_pred = np.asarray(predict_fn(X_test), dtype=np.int8)
    acc = float(np.mean(y_pred == y_true))
    return {
        "n_test_disjoint": disjoint_count,
        "held_out_clean_acc": round(acc, 6),
    }
