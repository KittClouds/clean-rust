"""LG-C01 Camp 01 acquirers and learners:
- R0 passive baselines: bit-packed GF(2) elimination (with unknown sign/intercept),
  passive sparse regression, uniform random search, exhaustive moments (when tractable)
- R3 coordinate flip scouts: Pyrlar original median floor vs repeat-calibrated 3-state
- R3 SCINTILLA-01: Luz/Pylara amended 3-state (RING / QUIET_AT_RESOLUTION / UNRESOLVED)
  hierarchical randomized group scout + fixed-mask ablation + dense escape route
- R3 ceiling-only oracle support baseline
"""

from __future__ import annotations

import math
import time
from dataclasses import dataclass, field
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np

from sim.binary_world import BlindWorldInterface


@dataclass
class DiscoveryResult:
    method: str
    regime: str
    noise_tag: str
    status: str                         # RESOLVED, UNRESOLVED_BUDGET_CAP, UNRESOLVED_AMBIGUOUS,
                                        # UNRESOLVED_RANK_DEFICIENT, UNRESOLVED_INCONSISTENT,
                                        # INTRACTABLE_SKIPPED
    discovered_support: Tuple[int, ...]
    unresolved_coords: Tuple[int, ...] = ()
    unresolved_groups: List[Tuple[int, int]] = field(default_factory=list)
    recovered_sign: Optional[int] = None
    recovered_law_kind: str = "none"
    predict_fn: Optional[Callable[[np.ndarray], np.ndarray]] = None
    metadata: Dict[str, Any] = field(default_factory=dict)
    cost: Dict[str, Any] = field(default_factory=dict)


def _hoeffding_radius(n: int, alpha: float) -> float:
    """Two-sided Hoeffding radius sqrt(log(2/alpha) / (2n)) for Bernoulli mean in [0,1]."""
    if n <= 0:
        return 1.0
    return math.sqrt(math.log(2.0 / alpha) / (2.0 * n))


def _fit_stage2_bounded_law(
    world: BlindWorldInterface,
    support: Sequence[int],
    n_samples: int = 256,
    delta: float = 0.01,
) -> Tuple[Optional[int], str, Optional[Callable[[np.ndarray], np.ndarray]], Dict[str, Any]]:
    """Bounded Stage-2 law reconstruction on discovered support (NO unlimited 2^k closure!)."""
    sup = tuple(sorted(set(int(i) for i in support)))
    if len(sup) == 0:
        # Null support -> check constant bias on passive samples
        X, y = world.sample_passive(min(n_samples, 64))
        mean_y = float(np.mean(y))
        c_sign = 1 if mean_y >= 0.0 else -1
        return c_sign, "constant", (lambda X_in, c=c_sign: np.full(X_in.shape[0], c, dtype=np.int8)), {
            "stage2_samples": len(y),
            "constant_mean": mean_y,
        }

    X, y = world.sample_passive(n_samples)
    y_f = y.astype(np.float64)

    # 1. Direct full-support parity check (O(n * |S|) — safe even for dense |S|=153!)
    prod = np.prod(X[:, list(sup)], axis=1, dtype=np.int16).astype(np.float64)
    parity_moment = float(np.mean(y_f * prod))
    eps_p = math.sqrt(2.0 * math.log(4.0 / delta) / n_samples)

    if abs(parity_moment) > max(0.25, eps_p):
        sign = 1 if parity_moment >= 0.0 else -1

        def pred_parity(X_in: np.ndarray, s_idx=list(sup), sgn=sign) -> np.ndarray:
            p = np.prod(X_in[:, s_idx], axis=1, dtype=np.int16)
            return (sgn * p).astype(np.int8)

        return sign, "parity_monomial", pred_parity, {
            "stage2_samples": n_samples,
            "parity_moment": round(parity_moment, 6),
            "hoeffding_eps": round(eps_p, 6),
            "closure_mode": "direct_full_support_parity",
        }

    # 2. Bounded low-order polynomial ridge fit ONLY when |S| <= 12 (never 2^k enumeration!)
    if len(sup) <= 12:
        Xs = X[:, list(sup)].astype(np.float64)
        feats = [np.ones((n_samples, 1), dtype=np.float64), Xs]
        pair_indices: List[Tuple[int, int]] = []
        for a in range(len(sup)):
            for b in range(a + 1, len(sup)):
                pair_indices.append((a, b))
                feats.append((Xs[:, a] * Xs[:, b])[:, None])
        Phi = np.hstack(feats)
        reg = 1e-2 * np.eye(Phi.shape[1], dtype=np.float64)
        w = np.linalg.solve(Phi.T @ Phi + reg, Phi.T @ y_f)

        def pred_poly(X_in: np.ndarray, s_idx=list(sup), pairs=pair_indices, weights=w) -> np.ndarray:
            Xs_in = X_in[:, s_idx].astype(np.float64)
            f_in = [np.ones((X_in.shape[0], 1), dtype=np.float64), Xs_in]
            for a, b in pairs:
                f_in.append((Xs_in[:, a] * Xs_in[:, b])[:, None])
            scores = np.hstack(f_in) @ weights
            return np.where(scores >= 0.0, 1, -1).astype(np.int8)

        return None, "bounded_quadratic_ridge", pred_poly, {
            "stage2_samples": n_samples,
            "parity_moment": round(parity_moment, 6),
            "num_poly_features": int(Phi.shape[1]),
            "closure_mode": "bounded_deg2_ridge",
        }

    # 3. Dense non-parity fallback: abstain from exponential closure
    return None, "abstained_dense_nonparity", None, {
        "stage2_samples": n_samples,
        "parity_moment": round(parity_moment, 6),
        "closure_mode": "abstained_no_2_to_k_closure",
    }


# ----------------------------------------------------------------------
# 1. R0 Passive Bit-Packed GF(2) Gaussian Elimination (with unknown sign)
# ----------------------------------------------------------------------
def run_r0_gf2_passive(world: BlindWorldInterface, n_samples: int) -> DiscoveryResult:
    """Bit-packed GF(2) solver over F_2 with unknown intercept/sign column.

    Map x_i in {-1,+1} -> u_i = (1 - x_i)//2 in {0,1}; y in {-1,+1} -> b = (1 - y)//2 in {0,1}.
    Then y = s * prod_{i in S} x_i  <=>  sum_{i in S} u_i + c = b (mod 2), where c = (1 - s)//2.
    """
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d = world.dim
    X, y = world.sample_passive(n_samples)

    # Bit-pack each row as an integer of (d + 2) bits:
    # bits [0..d-1] = u_0..u_{d-1}, bit d = intercept 1, bit (d+1) = rhs b
    U = ((1 - X) // 2).astype(np.uint8)
    B = ((1 - y) // 2).astype(np.uint8)

    rows: List[int] = []
    intercept_bit = 1 << d
    rhs_bit = 1 << (d + 1)
    for r_idx in range(n_samples):
        val = intercept_bit
        if B[r_idx]:
            val |= rhs_bit
        # Fast integer bit-packing via nonzero indices
        ones = np.flatnonzero(U[r_idx])
        for col in ones:
            val |= 1 << int(col)
        rows.append(val)

    # Gauss-Jordan elimination over columns 0..d
    pivots: Dict[int, int] = {}
    inconsistent = False
    for row in rows:
        cur = row
        # Eliminate against existing pivots
        while cur:
            # Find lowest set bit in variable/intercept columns [0..d]
            var_part = cur & ((1 << (d + 1)) - 1)
            if var_part == 0:
                if cur & rhs_bit:
                    inconsistent = True
                break
            lsb = (var_part & -var_part).bit_length() - 1
            if lsb in pivots:
                cur ^= pivots[lsb]
            else:
                pivots[lsb] = cur
                break
        if inconsistent:
            break

    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = len(pivots) * ((d + 64) // 8)

    if inconsistent:
        return DiscoveryResult(
            method="R0_GF2_PASSIVE",
            regime=world.regime,
            noise_tag=world.noise_tag,
            status="UNRESOLVED_INCONSISTENT",
            discovered_support=(),
            unresolved_coords=tuple(range(d)),
            recovered_law_kind="none",
            predict_fn=None,
            metadata={"n_samples": n_samples, "rank": len(pivots), "inconsistent": True},
            cost=world.cost.to_dict(),
        )

    if len(pivots) < d + 1:
        return DiscoveryResult(
            method="R0_GF2_PASSIVE",
            regime=world.regime,
            noise_tag=world.noise_tag,
            status="UNRESOLVED_RANK_DEFICIENT",
            discovered_support=(),
            unresolved_coords=tuple(range(d)),
            recovered_law_kind="none",
            predict_fn=None,
            metadata={"n_samples": n_samples, "rank": len(pivots), "required_rank": d + 1},
            cost=world.cost.to_dict(),
        )

    # Back-substitute in descending pivot column order
    sol = [0] * (d + 1)
    for col in range(d, -1, -1):
        row = pivots[col]
        rhs = 1 if (row & rhs_bit) else 0
        # XOR with already-solved higher columns
        higher_mask = row >> (col + 1)
        higher_mask &= (1 << (d - col)) - 1
        acc = rhs
        c_idx = col + 1
        while higher_mask:
            if higher_mask & 1:
                acc ^= sol[c_idx]
            higher_mask >>= 1
            c_idx += 1
        sol[col] = acc

    support = tuple(i for i in range(d) if sol[i] == 1)
    sign = -1 if sol[d] == 1 else 1

    def pred_gf2(X_in: np.ndarray, s_idx=list(support), sgn=sign) -> np.ndarray:
        if len(s_idx) == 0:
            return np.full(X_in.shape[0], sgn, dtype=np.int8)
        p = np.prod(X_in[:, s_idx], axis=1, dtype=np.int16)
        return (sgn * p).astype(np.int8)

    return DiscoveryResult(
        method="R0_GF2_PASSIVE",
        regime=world.regime,
        noise_tag=world.noise_tag,
        status="RESOLVED",
        discovered_support=support,
        recovered_sign=sign,
        recovered_law_kind="parity_monomial",
        predict_fn=pred_gf2,
        metadata={"n_samples": n_samples, "rank": len(pivots)},
        cost=world.cost.to_dict(),
    )


# ----------------------------------------------------------------------
# 2. R0 Passive Sparse Regression (singletons + bounded random pairs)
# ----------------------------------------------------------------------
def run_r0_passive_sparse_reg(
    world: BlindWorldInterface,
    n_samples: int,
    delta: float = 0.01,
) -> DiscoveryResult:
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d = world.dim
    X, y = world.sample_passive(n_samples)
    Xf = X.astype(np.float64)
    yf = y.astype(np.float64)

    # Singleton moments with Hoeffding union bound
    scores = (Xf.T @ yf) / n_samples
    eps = math.sqrt(2.0 * math.log(2.0 * d / delta) / n_samples)
    selected = tuple(int(i) for i in np.flatnonzero(np.abs(scores) > eps))

    # Ridge regression over all singletons for prediction baseline
    reg = 1.0 * np.eye(d, dtype=np.float64)
    w = np.linalg.solve(Xf.T @ Xf + reg, Xf.T @ yf)

    def pred_lin(X_in: np.ndarray, weights=w) -> np.ndarray:
        return np.where(X_in.astype(np.float64) @ weights >= 0.0, 1, -1).astype(np.int8)

    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = int(w.nbytes + scores.nbytes)

    return DiscoveryResult(
        method="R0_PASSIVE_SPARSE_REG",
        regime=world.regime,
        noise_tag=world.noise_tag,
        status="RESOLVED",
        discovered_support=selected,
        recovered_law_kind="linear_ridge",
        predict_fn=pred_lin,
        metadata={
            "n_samples": n_samples,
            "hoeffding_eps": round(eps, 6),
            "max_abs_singleton_moment": round(float(np.max(np.abs(scores))), 6),
        },
        cost=world.cost.to_dict(),
    )


# ----------------------------------------------------------------------
# 3. R0 Uniform Random Feature Search
# ----------------------------------------------------------------------
def run_r0_uniform_random_search(
    world: BlindWorldInterface,
    n_samples: int,
    n_candidates: int = 2048,
    order: int = 4,
    delta: float = 0.01,
    seed: int = 12345,
) -> DiscoveryResult:
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d = world.dim
    X, y = world.sample_passive(n_samples)
    yf = y.astype(np.float64)
    rng = np.random.Generator(np.random.PCG64(seed))

    eps = math.sqrt(2.0 * math.log(2.0 * n_candidates / delta) / n_samples)
    best_abs = 0.0
    best_mom = 0.0
    best_subset: Tuple[int, ...] = ()
    k_use = min(order, d)

    for _ in range(n_candidates):
        sub = tuple(sorted(int(i) for i in rng.choice(d, size=k_use, replace=False)))
        prod = np.prod(X[:, list(sub)], axis=1, dtype=np.int16).astype(np.float64)
        mom = float(np.mean(yf * prod))
        if abs(mom) > best_abs:
            best_abs = abs(mom)
            best_mom = mom
            best_subset = sub

    promoted = best_subset if best_abs > eps else ()
    sign = (1 if best_mom >= 0.0 else -1) if promoted else None
    if promoted:
        def pred_fn(X_in: np.ndarray, s_idx=list(promoted), sgn=sign) -> np.ndarray:
            return (sgn * np.prod(X_in[:, s_idx], axis=1, dtype=np.int16)).astype(np.int8)
    else:
        pred_fn = None

    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = n_candidates * k_use * 8

    return DiscoveryResult(
        method="R0_UNIFORM_RANDOM_SEARCH",
        regime=world.regime,
        noise_tag=world.noise_tag,
        status="RESOLVED" if promoted else "UNRESOLVED_AMBIGUOUS",
        discovered_support=promoted,
        recovered_sign=sign,
        recovered_law_kind="parity_monomial" if promoted else "none",
        predict_fn=pred_fn,
        metadata={
            "n_samples": n_samples,
            "n_candidates": n_candidates,
            "order": k_use,
            "hoeffding_eps": round(eps, 6),
            "best_abs_moment": round(best_abs, 6),
        },
        cost=world.cost.to_dict(),
    )


# ----------------------------------------------------------------------
# 4. R0 Exhaustive Monomial Moments (tractable low-order only!)
# ----------------------------------------------------------------------
def run_r0_exhaustive_moments(
    world: BlindWorldInterface,
    n_samples: int,
    order: int = 2,
    max_feasible_candidates: int = 5000,
    delta: float = 0.01,
) -> DiscoveryResult:
    d = world.dim
    n_comb = math.comb(d, order) if order <= d else 0
    if n_comb > max_feasible_candidates or n_comb == 0:
        return DiscoveryResult(
            method="R0_EXHAUSTIVE_MOMENTS",
            regime=world.regime,
            noise_tag=world.noise_tag,
            status="INTRACTABLE_SKIPPED",
            discovered_support=(),
            metadata={
                "dim": d,
                "order": order,
                "num_candidates": n_comb,
                "max_feasible_candidates": max_feasible_candidates,
            },
            cost=world.cost.to_dict(),
        )

    t0_w, t0_c = time.perf_counter(), time.process_time()
    X, y = world.sample_passive(n_samples)
    yf = y.astype(np.float64)
    eps = math.sqrt(2.0 * math.log(2.0 * n_comb / delta) / n_samples)

    best_abs = 0.0
    best_mom = 0.0
    best_sub: Tuple[int, ...] = ()
    if order == 2:
        # Vectorized pairwise moment matrix
        # M[i,j] = mean(y * x_i * x_j) = (X^T @ diag(y) @ X) / n
        Xy = X.astype(np.float64) * yf[:, None]
        M = (X.astype(np.float64).T @ Xy) / n_samples
        iu, ju = np.triu_indices(d, k=1)
        vals = M[iu, ju]
        idx = int(np.argmax(np.abs(vals)))
        best_mom = float(vals[idx])
        best_abs = abs(best_mom)
        best_sub = (int(iu[idx]), int(ju[idx]))

    promoted = best_sub if best_abs > eps else ()
    sign = (1 if best_mom >= 0.0 else -1) if promoted else None
    if promoted:
        def pred_fn(X_in: np.ndarray, s_idx=list(promoted), sgn=sign) -> np.ndarray:
            return (sgn * np.prod(X_in[:, s_idx], axis=1, dtype=np.int16)).astype(np.int8)
    else:
        pred_fn = None

    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = d * d * 8

    return DiscoveryResult(
        method="R0_EXHAUSTIVE_MOMENTS",
        regime=world.regime,
        noise_tag=world.noise_tag,
        status="RESOLVED",
        discovered_support=promoted,
        recovered_sign=sign,
        recovered_law_kind="parity_monomial" if promoted else "none",
        predict_fn=pred_fn,
        metadata={
            "n_samples": n_samples,
            "order": order,
            "num_candidates": n_comb,
            "hoeffding_eps": round(eps, 6),
            "best_abs_moment": round(best_abs, 6),
        },
        cost=world.cost.to_dict(),
    )


# ----------------------------------------------------------------------
# 5. R3 Coordinate Flip Scout — Original Median Floor (Pyrlar Ch. VI)
# ----------------------------------------------------------------------
def run_r3_coord_median(
    world: BlindWorldInterface,
    probes_per_dim: int = 128,
    stage2_samples: int = 256,
    delta: float = 0.01,
) -> DiscoveryResult:
    """Preserved Pyrlar median-floor coordinate scout (exposes dense-support failure!)."""
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d = world.dim
    inf_hat = np.zeros(d, dtype=np.float64)

    for i in range(d):
        masks = np.zeros((probes_per_dim, d), dtype=bool)
        masks[:, i] = True
        y1, y2 = world.paired_flip_queries(masks)
        inf_hat[i] = float(np.mean(y1 != y2))

    noise_floor = float(np.median(inf_hat))
    eps = math.sqrt(math.log(2.0 * d / delta) / (2.0 * probes_per_dim))
    promoted = tuple(int(i) for i in np.flatnonzero(inf_hat > noise_floor + eps))

    sign, law_kind, pred_fn, s2_meta = _fit_stage2_bounded_law(world, promoted, stage2_samples, delta)
    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = int(inf_hat.nbytes)

    return DiscoveryResult(
        method="R3_COORD_MEDIAN",
        regime=world.regime,
        noise_tag=world.noise_tag,
        status="RESOLVED",
        discovered_support=promoted,
        recovered_sign=sign,
        recovered_law_kind=law_kind,
        predict_fn=pred_fn,
        metadata={
            "probes_per_dim": probes_per_dim,
            "median_noise_floor": round(noise_floor, 6),
            "hoeffding_eps": round(eps, 6),
            **s2_meta,
        },
        cost=world.cost.to_dict(),
    )


# ----------------------------------------------------------------------
# 6. R3 Coordinate Flip Scout — Independent Repeat Calibration (3-State)
# ----------------------------------------------------------------------
def run_r3_coord_repeat_cal(
    world: BlindWorldInterface,
    probes_per_dim: int = 128,
    n_cal: int = 256,
    stage2_samples: int = 256,
    delta: float = 0.01,
    min_excess_m: float = 0.05,
    conditioned_values: Optional[Dict[int, int]] = None,
) -> DiscoveryResult:
    """Repeat-calibrated coordinate flip scout with 3-state (RING / QUIET / UNRESOLVED)."""
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d = world.dim

    # Independent repeat/no-op noise floor calibration (delta_cal = delta / 2)
    y_c1, y_c2 = world.repeat_noop_pairs(n_cal)
    q_hat = float(np.mean(y_c1 != y_c2))
    r_cal = _hoeffding_radius(n_cal, delta / 2.0)

    alpha_coord = delta / (2.0 * d)
    r_coord = _hoeffding_radius(probes_per_dim, alpha_coord)
    r_tot = r_coord + r_cal

    ring: List[int] = []
    quiet: List[int] = []
    unresolved: List[int] = []
    inf_hat = np.zeros(d, dtype=np.float64)

    for i in range(d):
        masks = np.zeros((probes_per_dim, d), dtype=bool)
        masks[:, i] = True
        y1, y2 = world.paired_flip_queries(masks, conditioned_values=conditioned_values)
        p_hat = float(np.mean(y1 != y2))
        inf_hat[i] = p_hat
        d_hat = p_hat - q_hat
        if d_hat - r_tot > min_excess_m:
            ring.append(i)
        elif d_hat + r_tot < min_excess_m:
            quiet.append(i)
        else:
            unresolved.append(i)

    status = "RESOLVED" if len(unresolved) == 0 else "UNRESOLVED_AMBIGUOUS"
    sign, law_kind, pred_fn, s2_meta = _fit_stage2_bounded_law(world, ring, stage2_samples, delta)
    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = int(inf_hat.nbytes)

    return DiscoveryResult(
        method="R3_COORD_REPEAT_CAL",
        regime=world.regime,
        noise_tag=world.noise_tag,
        status=status,
        discovered_support=tuple(ring),
        unresolved_coords=tuple(unresolved),
        recovered_sign=sign,
        recovered_law_kind=law_kind,
        predict_fn=pred_fn,
        metadata={
            "probes_per_dim": probes_per_dim,
            "n_cal": n_cal,
            "q_hat": round(q_hat, 6),
            "r_cal": round(r_cal, 6),
            "r_coord": round(r_coord, 6),
            "r_total": round(r_tot, 6),
            "min_excess_m": min_excess_m,
            "quiet_count": len(quiet),
            "unresolved_count": len(unresolved),
            **s2_meta,
        },
        cost=world.cost.to_dict(),
    )


# ----------------------------------------------------------------------
# 7. R3 SCINTILLA-01 — Amended 3-State Hierarchical Group Scout
# ----------------------------------------------------------------------
def run_r3_scintilla_01(
    world: BlindWorldInterface,
    delta: float = 0.01,
    min_excess_m: float = 0.04,
    look_schedule: Tuple[int, ...] = (64, 128, 256, 512),
    n_cal: int = 512,
    max_node_visits: int = 160,
    mask_mode: str = "randomized",       # "randomized" or "fixed" (ablation)
    dense_policy: str = "coord_fallback",  # "coord_fallback" or "abstain"
    stage2_samples: int = 256,
    scout_seed: int = 20261215,
) -> DiscoveryResult:
    """SCINTILLA-01 implementing Luz & Pylara's Addendum §2:
    - Independent repeat/no-op calibration q_hat (delta_cal = delta / 2)
    - Predeclared max node visits M and look schedule L -> alpha_look = delta / (2*M*L)
    - Exact 3-state chamber: RING / QUIET_AT_RESOLUTION / UNRESOLVED
    - Explicit full-dimension mask construction (no hidden-support projection!)
    - Explicit dense escape route (charged coordinate fallback OR honest UNRESOLVED_BUDGET_CAP)
    """
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d = world.dim
    rng = np.random.Generator(np.random.PCG64(scout_seed))

    # 1. Independent repeat calibration
    y_c1, y_c2 = world.repeat_noop_pairs(n_cal)
    q_hat = float(np.mean(y_c1 != y_c2))
    r_cal = _hoeffding_radius(n_cal, delta / 2.0)

    M = int(max_node_visits)
    L = len(look_schedule)
    # Strict FWER union-bound budget: delta_cal = delta/2;
    # if coord_fallback is enabled, split remaining delta/2 into delta/4 (tree) + delta/4 (fallback)
    delta_tree = (delta / 4.0) if dense_policy == "coord_fallback" else (delta / 2.0)
    delta_fb = (delta / 4.0) if dense_policy == "coord_fallback" else 0.0
    alpha_look = delta_tree / (M * L)

    queue: List[Tuple[int, int]] = [(0, d)]
    ring_coords: List[int] = []
    quiet_groups: List[Tuple[int, int]] = []
    unresolved_groups: List[Tuple[int, int]] = []
    nodes_visited = 0
    total_looks = 0
    fallback_triggered = False

    def probe_group(lo: int, hi: int) -> Tuple[str, float, float, int]:
        """Adaptive cumulative-look probe on fixed group interval [lo, hi)."""
        nonlocal total_looks
        disagreements = 0
        n_so_far = 0
        width = hi - lo
        state = "UNRESOLVED"
        d_hat = 0.0
        r_tot = 1.0

        for target_n in look_schedule:
            add_n = target_n - n_so_far
            total_looks += 1
            masks = np.zeros((add_n, d), dtype=bool)
            if width == 1 or mask_mode == "fixed":
                masks[:, lo:hi] = True
            else:
                # Randomized collective perturbation: flip each coord in G independently w.p. 1/2
                sub_mask = rng.random((add_n, width)) < 0.5
                masks[:, lo:hi] = sub_mask
                world.cost.random_bits_generated += add_n * width

            y1, y2 = world.paired_flip_queries(masks)
            disagreements += int(np.count_nonzero(y1 != y2))
            n_so_far = target_n

            p_hat = disagreements / n_so_far
            r_g = _hoeffding_radius(n_so_far, alpha_look)
            r_tot = r_g + r_cal
            d_hat = p_hat - q_hat

            if d_hat - r_tot > min_excess_m:
                state = "RING"
                break
            elif d_hat + r_tot < min_excess_m:
                state = "QUIET_AT_RESOLUTION"
                break
            else:
                state = "UNRESOLVED"
        return state, d_hat, r_tot, n_so_far

    # BFS/DFS tree search bounded by M node visits
    while queue:
        if nodes_visited >= M:
            # Budget cap hit!
            if dense_policy == "coord_fallback":
                fallback_triggered = True
                remaining_coords: List[int] = []
                for lo, hi in queue:
                    remaining_coords.extend(range(lo, hi))
                queue.clear()
                # Explicitly charged coordinate fallback on remaining unresolved coordinates
                n_fb = look_schedule[-1]
                alpha_fb = delta_fb / max(1, len(remaining_coords))
                r_fb = _hoeffding_radius(n_fb, alpha_fb) + r_cal
                for c in remaining_coords:
                    masks = np.zeros((n_fb, d), dtype=bool)
                    masks[:, c] = True
                    y1, y2 = world.paired_flip_queries(masks)
                    p_hat = float(np.mean(y1 != y2))
                    d_hat = p_hat - q_hat
                    if d_hat - r_fb > min_excess_m:
                        ring_coords.append(c)
                    elif d_hat + r_fb < min_excess_m:
                        quiet_groups.append((c, c + 1))
                    else:
                        unresolved_groups.append((c, c + 1))
                break
            else:
                # Honest abstention: retain every unvisited branch as UNRESOLVED
                unresolved_groups.extend(queue)
                queue.clear()
                break

        lo, hi = queue.pop(0)
        nodes_visited += 1
        decision, d_hat, r_tot, n_used = probe_group(lo, hi)

        if decision == "RING":
            if hi - lo == 1:
                ring_coords.append(lo)
            else:
                mid = (lo + hi) // 2
                queue.append((lo, mid))
                queue.append((mid, hi))
        elif decision == "QUIET_AT_RESOLUTION":
            quiet_groups.append((lo, hi))
        else:
            # UNRESOLVED: never silently prune!
            unresolved_groups.append((lo, hi))

    ring_sorted = tuple(sorted(set(ring_coords)))
    unresolved_coords = tuple(
        sorted(set(c for lo, hi in unresolved_groups for c in range(lo, hi)))
    )

    if len(unresolved_coords) == 0:
        status = "RESOLVED"
    elif nodes_visited >= M and not fallback_triggered:
        status = "UNRESOLVED_BUDGET_CAP"
    else:
        status = "UNRESOLVED_AMBIGUOUS"

    sign, law_kind, pred_fn, s2_meta = _fit_stage2_bounded_law(world, ring_sorted, stage2_samples, delta)
    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = (nodes_visited + len(unresolved_groups) + len(ring_sorted)) * 64

    method_name = (
        "R3_SCINTILLA_01"
        if mask_mode == "randomized" and dense_policy == "coord_fallback"
        else f"R3_SCINTILLA_01_{mask_mode.upper()}_{dense_policy.upper()}"
    )

    return DiscoveryResult(
        method=method_name,
        regime=world.regime,
        noise_tag=world.noise_tag,
        status=status,
        discovered_support=ring_sorted,
        unresolved_coords=unresolved_coords,
        unresolved_groups=unresolved_groups,
        recovered_sign=sign,
        recovered_law_kind=law_kind,
        predict_fn=pred_fn,
        metadata={
            "q_hat": round(q_hat, 6),
            "r_cal": round(r_cal, 6),
            "min_excess_m": min_excess_m,
            "look_schedule": list(look_schedule),
            "max_node_visits": M,
            "nodes_visited": nodes_visited,
            "total_looks": total_looks,
            "quiet_groups_count": len(quiet_groups),
            "unresolved_groups_count": len(unresolved_groups),
            "unresolved_coords_count": len(unresolved_coords),
            "mask_mode": mask_mode,
            "dense_policy": dense_policy,
            "dense_fallback_triggered": fallback_triggered,
            **s2_meta,
        },
        cost=world.cost.to_dict(),
    )


# ----------------------------------------------------------------------
# 8. R3 Oracle Support Ceiling (CEILING_ONLY — never a fair learner!)
# ----------------------------------------------------------------------
def run_r3_oracle_support_ceiling(
    world: BlindWorldInterface,
    true_support: Sequence[int],
    stage2_samples: int = 256,
    delta: float = 0.01,
) -> DiscoveryResult:
    """Ceiling-only Stage-2 law recovery given true support (support search cost = 0)."""
    t0_w, t0_c = time.perf_counter(), time.process_time()
    sup = tuple(sorted(set(int(i) for i in true_support)))
    sign, law_kind, pred_fn, s2_meta = _fit_stage2_bounded_law(world, sup, stage2_samples, delta)
    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = len(sup) * 8

    return DiscoveryResult(
        method="R3_ORACLE_SUPPORT_CEILING",
        regime="CEILING_ONLY",
        noise_tag=world.noise_tag,
        status="RESOLVED",
        discovered_support=sup,
        recovered_sign=sign,
        recovered_law_kind=law_kind,
        predict_fn=pred_fn,
        metadata={"ceiling_only": True, **s2_meta},
        cost=world.cost.to_dict(),
    )
