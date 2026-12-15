"""
FPI-00 Stage 0B.2B-I · The Acquisition Witness
Ternary Affine Field Instrument (GF(3)^4 -> GF(3)) + Track A Proof + Dual Exact Solvers
+ Public Twins + Prospective Population/Leakage Firewall + Ordinary Computational Frontier
+ Causal Measurement / Metric Serialization + W64 E2-OP Parameter/Cost Census.

STRICT SAFETY:
- CPU-only, 2 threads max, BelowNormal scheduling.
- Zero model fitting, zero learned checkpoints, zero confirmation execution,
  zero parent Stage 0B.1 checkpoint evaluation, zero BANK-08 mutation.
"""
from __future__ import annotations

import hashlib
import itertools
import json
import math
import os
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_DIR.parent.parent
EXP_0A3T_SCRIPTS = REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"
OUT_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-acquisition-witness-0b2bi-v01")
OUT_CACHE_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(EXP_0A3T_SCRIPTS))
from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
)

# ===========================================================================
# 1. Exact Ternary Affine Domain GF(3)^4 -> GF(3)
# ===========================================================================
ALL_INPUTS: Tuple[Tuple[int, int, int, int], ...] = tuple(itertools.product((0, 1, 2), repeat=4))  # 81
ALL_RULES: Tuple[Tuple[Tuple[int, int, int, int], int], ...] = tuple(
    (w, b) for w in ALL_INPUTS for b in (0, 1, 2)
)  # 243

# 10 Feasible Support-Rank Matrix Cells: (augmented_rank r, distinct_support_count k)
FEASIBLE_SUPPORT_CELLS: Tuple[Tuple[int, int], ...] = (
    (3, 4), (3, 8),
    (4, 4), (4, 8), (4, 16), (4, 24),
    (5, 8), (5, 16), (5, 24), (5, 32),
)
QUERY_COUNT_K: int = 16


def eval_affine(rule: Tuple[Tuple[int, int, int, int], int], x: Tuple[int, int, int, int]) -> int:
    w, b = rule
    return (w[0] * x[0] + w[1] * x[1] + w[2] * x[2] + w[3] * x[3] + b) % 3


def verify_domain_injectivity() -> Dict[str, Any]:
    """Verify exact 81 inputs and 243 distinct affine functions on GF(3)^4."""
    assert len(ALL_INPUTS) == 81
    assert len(ALL_RULES) == 243
    truth_tables = {
        tuple(eval_affine(r, x) for x in ALL_INPUTS)
        for r in ALL_RULES
    }
    return {
        "input_count": len(ALL_INPUTS),
        "rule_parameter_count": len(ALL_RULES),
        "distinct_function_count": len(truth_tables),
        "bijection_holds": (len(truth_tables) == len(ALL_RULES) == 243),
    }


# Precompute exhaustive table [243, 81] cleanly for fast vectorized enumeration checks
_RULE_TABLE = np.array(
    [[eval_affine(r, x) for x in ALL_INPUTS] for r in ALL_RULES],
    dtype=np.int64,
)
_INPUT_TO_IDX: Dict[Tuple[int, int, int, int], int] = {x: i for i, x in enumerate(ALL_INPUTS)}
_RULE_TO_IDX: Dict[Tuple[Tuple[int, int, int, int], int], int] = {r: i for i, r in enumerate(ALL_RULES)}


def max_points_for_aug_rank(r: int) -> int:
    if r < 1 or r > 5:
        raise ValueError(f"Augmented rank must be in 1..5, got {r}")
    return 3 ** (r - 1)


# ===========================================================================
# 2. Solver 1: Independent GF(3) Gauss-Jordan RREF + Nullspace Solver
# ===========================================================================
def gf3_rref(mat: np.ndarray) -> Tuple[np.ndarray, List[int]]:
    """Compute Gauss-Jordan RREF over GF(3) for a [m, n] integer array."""
    A = (np.asarray(mat, dtype=np.int64) % 3).copy()
    m, n = A.shape
    pivots: List[int] = []
    row = 0
    for col in range(n):
        if row >= m:
            break
        piv = None
        for r_i in range(row, m):
            if A[r_i, col] != 0:
                piv = r_i
                break
        if piv is None:
            continue
        if piv != row:
            A[[row, piv]] = A[[piv, row]]
        val = int(A[row, col])
        inv = 1 if val == 1 else 2  # inv(1)=1, inv(2)=2 mod 3
        A[row] = (A[row] * inv) % 3
        for r_i in range(m):
            if r_i != row and A[r_i, col] != 0:
                factor = int(A[r_i, col])
                A[r_i] = (A[r_i] - factor * A[row]) % 3
        pivots.append(col)
        row += 1
    return A, pivots


def solve_gf3_gaussian(
    support_xy: Sequence[Tuple[Tuple[int, int, int, int], int]],
    queries: Sequence[Tuple[int, int, int, int]],
) -> Dict[str, Any]:
    """
    Exact finite-field linear solver for full uniform prior over GF(3)^5.
    Solves augmented linear system (x0, x1, x2, x3, 1) . theta = y (mod 3).
    """
    m = len(support_xy)
    aug = np.zeros((m, 6), dtype=np.int64)
    for i, (x, y) in enumerate(support_xy):
        aug[i, :4] = x
        aug[i, 4] = 1
        aug[i, 5] = int(y) % 3

    rref_full, pivs_full = gf3_rref(aug)
    consistent = (5 not in pivs_full)
    rank = len([p for p in pivs_full if p < 5])
    if not consistent:
        return {"consistent": False, "rank": rank, "n_compatible": 0, "queries": []}

    # Particular solution & exact nullspace basis of the [m, 5] matrix A
    rref_A = rref_full[:rank, :5]
    pivs = [p for p in pivs_full if p < 5]
    theta_p = np.zeros(5, dtype=np.int64)
    for ri, pc in enumerate(pivs):
        theta_p[pc] = rref_full[ri, 5]

    free_cols = [c for c in range(5) if c not in pivs]
    null_basis = np.zeros((len(free_cols), 5), dtype=np.int64)
    for ni, fc in enumerate(free_cols):
        null_basis[ni, fc] = 1
        for ri, pc in enumerate(pivs):
            null_basis[ni, pc] = (-rref_A[ri, fc]) % 3

    n_compat = 3 ** (5 - rank)
    q_reports = []
    for q in queries:
        aq = np.array([q[0], q[1], q[2], q[3], 1], dtype=np.int64)
        # q is identifiable iff aq is orthogonal to entire nullspace mod 3!
        proj_null = (null_basis @ aq) % 3 if len(free_cols) > 0 else np.zeros(0, dtype=np.int64)
        identifiable = bool(np.all(proj_null == 0))
        if identifiable:
            y_det = int((theta_p @ aq) % 3)
            counts = [0, 0, 0]
            counts[y_det] = n_compat
            probs = [0.0, 0.0, 0.0]
            probs[y_det] = 1.0
            det_out: Optional[int] = y_det
        else:
            each = n_compat // 3
            counts = [each, each, each]
            probs = [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]
            det_out = None
        q_reports.append({
            "identifiable": identifiable,
            "determined_output": det_out,
            "counts": counts,
            "probs": probs,
        })

    return {
        "consistent": True,
        "rank": rank,
        "n_compatible": n_compat,
        "queries": q_reports,
    }


# ===========================================================================
# 3. Solver 2: Independent Exhaustive Enumerator (Uniform OR Restricted Prior)
# ===========================================================================
def solve_exhaustive_enumerator(
    support_xy: Sequence[Tuple[Tuple[int, int, int, int], int]],
    queries: Sequence[Tuple[int, int, int, int]],
    hypothesis_indices: Optional[Sequence[int]] = None,
) -> Dict[str, Any]:
    """
    Exact hypothesis-set enumerator over ALL 243 rules (default) or any declared
    restricted rule subset `hypothesis_indices` (prior-exact under restriction).
    """
    h_idxs = list(range(len(ALL_RULES))) if hypothesis_indices is None else list(hypothesis_indices)
    compat_rules: List[int] = []
    for r_i in h_idxs:
        ok = True
        for x, y in support_xy:
            if int(_RULE_TABLE[r_i, _INPUT_TO_IDX[x]]) != int(y):
                ok = False
                break
        if ok:
            compat_rules.append(r_i)

    # Separate parameter identity from functional identity on query set and full GF(3)^4
    n_compat = len(compat_rules)
    distinct_full_funcs = len({tuple(_RULE_TABLE[r_i].tolist()) for r_i in compat_rules})
    q_reports = []
    for q in queries:
        qi = _INPUT_TO_IDX[q]
        c0 = c1 = c2 = 0
        for r_i in compat_rules:
            v = int(_RULE_TABLE[r_i, qi])
            if v == 0:
                c0 += 1
            elif v == 1:
                c1 += 1
            else:
                c2 += 1
        counts = [c0, c1, c2]
        nonzeros = [idx for idx, c in enumerate(counts) if c > 0]
        ident = (len(nonzeros) == 1)
        det_out = nonzeros[0] if ident else None
        probs = [c / max(1, n_compat) for c in counts]
        q_reports.append({
            "identifiable": ident,
            "determined_output": det_out,
            "counts": counts,
            "probs": probs,
        })

    return {
        "consistent": (n_compat > 0),
        "n_compatible": n_compat,
        "distinct_full_functions": distinct_full_funcs,
        "compatible_rule_indices": compat_rules,
        "queries": q_reports,
    }


# ===========================================================================
# 4. Track A (0B.2B-Zero) Formal Unrepresentability Audit
# ===========================================================================
def verify_track_a_unrepresentable() -> Dict[str, Any]:
    """
    Constructively verify why GF(3)^4 -> GF(3) support/query operation acquisition
    cannot be faithfully represented inside unchanged E2-T 32-dim ABI without mutating encoder/weights.
    """
    # Compute exact domain capacity mismatches
    e2t_obs_addr_cardinality = 8
    e2t_qry_addr_cardinality = 8
    e2t_total_dim = 32
    gf3_input_cardinality = len(ALL_INPUTS)  # 81
    min_distinct_support_for_rank5 = 8
    distinct_queries = QUERY_COUNT_K  # 16

    # Check if disjoint support + query inputs (8 + 16 = 24 minimum, up to 32 + 16 = 48) fit in 8 slots
    pigeonhole_collision_min = (min_distinct_support_for_rank5 + distinct_queries) > e2t_obs_addr_cardinality
    pigeonhole_collision_max = (32 + distinct_queries) > e2t_obs_addr_cardinality
    # Even within a single event, E2-T x_t encodes at most 1 obs_addr (8) + 1 obs_val (3) + 1 qry_addr (8);
    # zero coordinates for arbitrary x in GF(3)^4 or disjoint support operand vectors!
    return {
        "disposition": "ZERO_TRACK_NOT_REPRESENTABLE_UNDER_EXISTING_ABI",
        "e2t_x_dim": e2t_total_dim,
        "e2t_address_slots": e2t_obs_addr_cardinality,
        "gf3_4_distinct_inputs": gf3_input_cardinality,
        "min_required_disjoint_support_plus_query_points": min_distinct_support_for_rank5 + distinct_queries,
        "max_required_disjoint_support_plus_query_points": 32 + distinct_queries,
        "pigeonhole_violation_min_24_gt_8": pigeonhole_collision_min,
        "pigeonhole_violation_max_48_gt_8": pigeonhole_collision_max,
        "weight_and_encoder_unchanged_feasible": False,
        "parent_checkpoints_evaluated": 0,
    }


# ===========================================================================
# 5. Deterministic Support-Rank Cell Generator & Impossible-Cell Guard
# ===========================================================================
def generate_support_points_exact_rank(target_rank: int, k_supp: int, rng: np.random.Generator) -> List[Tuple[int, int, int, int]]:
    """
    Construct k_supp distinct points in GF(3)^4 whose augmented matrix (x, 1) has exact GF(3) rank == target_rank.
    Rejects impossible cells where k_supp > 3^(target_rank - 1) or k_supp < target_rank.
    """
    max_pts = max_points_for_aug_rank(target_rank)
    if k_supp < target_rank or k_supp > max_pts:
        raise ValueError(f"Impossible cell (rank={target_rank}, k_supp={k_supp}): feasible range is [{target_rank}..{max_pts}]")

    # Build a random invertible affine transformation of coordinates to span a uniform random subspace
    shift = np.array(rng.integers(0, 3, size=4), dtype=np.int64)
    # Generate random invertible 4x4 matrix over GF(3) by composing random elementary row ops
    M = np.eye(4, dtype=np.int64)
    for _ in range(24):
        i, j = rng.choice(4, size=2, replace=False)
        c = int(rng.integers(1, 3))
        M[i] = (M[i] + c * M[j]) % 3
        if int(rng.integers(0, 2)) == 1:
            M[i] = (M[i] * 2) % 3

    lin_dim = target_rank - 1
    # All 3^lin_dim points in the linear subspace span(e_0..e_{lin_dim-1})
    sub_coeffs = list(itertools.product((0, 1, 2), repeat=lin_dim))
    pts: List[Tuple[int, int, int, int]] = []
    for cf in sub_coeffs:
        vec = np.zeros(4, dtype=np.int64)
        for d in range(lin_dim):
            vec = (vec + cf[d] * M[d]) % 3
        x = tuple(int(v) for v in ((vec + shift) % 3))
        pts.append(x)  # guaranteed distinct because M is invertible

    # First ensure our chosen k_supp subset contains full target_rank affinely independent points
    basis_pts = [pts[0]]
    cur_rows = [[*pts[0], 1]]
    cur_r = 1
    for p in pts[1:]:
        _, pivs = gf3_rref(np.array(cur_rows + [[*p, 1]], dtype=np.int64))
        new_r = len([c for c in pivs if c < 5])
        if new_r > cur_r:
            basis_pts.append(p)
            cur_rows.append([*p, 1])
            cur_r = new_r
            if cur_r == target_rank:
                break
    assert cur_r == target_rank and len(basis_pts) == target_rank

    remaining = [p for p in pts if p not in set(basis_pts)]
    rng.shuffle(remaining)
    selected = basis_pts + remaining[: (k_supp - target_rank)]
    rng.shuffle(selected)

    # Verify exact rank independently
    aug = np.array([[*p, 1] for p in selected], dtype=np.int64)
    _, pivs = gf3_rref(aug)
    realized = len([c for c in pivs if c < 5])
    assert realized == target_rank and len(set(selected)) == k_supp
    return selected


def sample_disjoint_queries(support_pts: Sequence[Tuple[int, int, int, int]], k_qry: int, rng: np.random.Generator) -> List[Tuple[int, int, int, int]]:
    supp_set = set(support_pts)
    avail = [x for x in ALL_INPUTS if x not in supp_set]
    assert len(avail) >= k_qry
    idxs = rng.choice(len(avail), size=k_qry, replace=False)
    return [avail[int(i)] for i in idxs]


# ===========================================================================
# 6. Metric Serializer & Causal Endpoint Contract (Section 11)
# ===========================================================================
def score_e2op_queries(
    probs_list: Sequence[Sequence[float]],
    unknown_mask: Sequence[bool],
    targets: Sequence[int],
    is_identifiable: Sequence[bool],
    *,
    seed_tie: int = 20261203,
) -> Dict[str, Any]:
    """
    Exact E2-OP query scorer keeping explicit Unknown / abstention distinct from
    forced proper scoring and incorrect answers, precluding abstention gaming.
    """
    n = len(targets)
    probs = np.asarray(probs_list, dtype=np.float64)
    probs = np.clip(probs, 0.0, 1.0)
    probs = probs / np.maximum(probs.sum(axis=-1, keepdims=True), 1e-12)
    unk = np.asarray(unknown_mask, dtype=np.bool_)
    tgt = np.asarray(targets, dtype=np.int64)
    ident = np.asarray(is_identifiable, dtype=np.bool_)

    rng = np.random.default_rng(seed_tie)
    pred_fc = np.zeros(n, dtype=np.int64)
    for i in range(n):
        mp = probs[i].max()
        wins = [c for c in range(3) if (mp - probs[i, c]) <= 1e-12]
        pred_fc[i] = int(wins[0] if len(wins) == 1 else rng.choice(wins))

    fc_corr = (pred_fc == tgt).astype(np.float64)
    answered = ~unk
    sel_corr = np.where(answered & (pred_fc == tgt), 1.0, 0.0)
    wrong_when_answered = np.where(answered & (pred_fc != tgt), 1.0, 0.0)

    # Forced proper log-loss & Brier (every query scored; abstention is NOT dropped!)
    p_true = probs[np.arange(n), tgt]
    cll = -np.log(np.maximum(p_true, 1e-12))
    onehot = np.zeros((n, 3), dtype=np.float64)
    onehot[np.arange(n), tgt] = 1.0
    brier = np.sum((probs - onehot) ** 2, axis=-1)

    cov = float(answered.mean())
    sel_acc = float(sel_corr[answered].mean()) if answered.any() else None
    sel_risk = float(wrong_when_answered[answered].mean()) if answered.any() else None

    return {
        "n_queries": n,
        "forced_choice_acc": round(float(fc_corr.mean()), 5),
        "clipped_logloss": round(float(cll.mean()), 5),
        "brier": round(float(brier.mean()), 5),
        "coverage": round(cov, 5),
        "abstention_rate": round(float(unk.mean()), 5),
        "selective_acc_when_answered": round(sel_acc, 5) if sel_acc is not None else None,
        "selective_risk_when_answered": round(sel_risk, 5) if sel_risk is not None else None,
        "identifiable_forced_acc": round(float(fc_corr[ident].mean()), 5) if ident.any() else None,
        "identifiable_clipped_logloss": round(float(cll[ident].mean()), 5) if ident.any() else None,
        "unresolved_forced_acc": round(float(fc_corr[~ident].mean()), 5) if (~ident).any() else None,
        "unresolved_clipped_logloss": round(float(cll[~ident].mean()), 5) if (~ident).any() else None,
    }


# ===========================================================================
# 7. Gate 03-07 Verification Harness on Designated DEV_PREFLIGHT_0B2B
# ===========================================================================
def build_prospective_population_splits() -> Dict[str, Any]:
    """
    Build non-overlapping parameter splits over the 243 affine rules and disjoint
    role/surface tokens for DEV_PREFLIGHT_0B2B, DEV_TRAIN_0B2B, DEV_TUNE_0B2B, DEV_CONFIRM_0B2B.
    """
    rng = np.random.default_rng(0x0B2B1001)
    perm = list(rng.permutation(len(ALL_RULES)))
    # Partition 243 rules disjointly: Preflight=27, Train=135, Tune=27, Confirm=54 (sum=243)
    splits = {
        "DEV_PREFLIGHT_0B2B": [int(x) for x in perm[0:27]],
        "DEV_TRAIN_0B2B": [int(x) for x in perm[27:162]],
        "DEV_TUNE_0B2B": [int(x) for x in perm[162:189]],
        "DEV_CONFIRM_0B2B": [int(x) for x in perm[189:243]],
    }
    # Assert strictly disjoint non-empty rules
    all_sets = [set(v) for v in splits.values()]
    for i in range(len(all_sets)):
        for j in range(i + 1, len(all_sets)):
            assert len(all_sets[i] & all_sets[j]) == 0
    assert sum(len(v) for v in all_sets) == 243

    # Compute exact class prior & no-support Bayes optimal accuracy per split
    split_priors = {}
    for sname, idxs in splits.items():
        marginal = np.zeros((81, 3), dtype=np.int64)
        for ri in idxs:
            for xi in range(81):
                marginal[xi, int(_RULE_TABLE[ri, xi])] += 1
        max_prior_acc = float(np.mean(marginal.max(axis=-1) / max(1, len(idxs))))
        overall_dist = Counter(int(_RULE_TABLE[ri, xi]) for ri in idxs for xi in range(81))
        tot_lbl = sum(overall_dist.values())
        split_priors[sname] = {
            "n_rules": len(idxs),
            "label_counts": {str(c): int(overall_dist[c]) for c in (0, 1, 2)},
            "label_freqs": {str(c): round(overall_dist[c] / tot_lbl, 5) for c in (0, 1, 2)},
            "no_support_bayes_optimal_acc": round(max_prior_acc, 5),
        }

    # Disjoint surface slot lexicons across splits & between support/query phases
    words_needed = 4 * (8 + 8)  # 4 splits x (8 support surfaces + 8 query surfaces) = 64 fresh tokens
    fresh = []
    used = set()
    onsets = ("b", "d", "f", "g", "h", "k", "m", "n", "p", "r", "s", "t", "v", "z")
    vowels = ("a", "e", "i", "o", "u")
    codas = ("k", "m", "n", "p", "r", "s", "t", "z")
    idx = 0
    while len(fresh) < words_needed:
        h = int.from_bytes(hashlib.sha256(f"e2op:tok:{idx}".encode()).digest()[:8], "little")
        idx += 1
        w = f"{onsets[h % len(onsets)]}{vowels[(h >> 5) % len(vowels)]}{onsets[(h >> 9) % len(onsets)]}{vowels[(h >> 14) % len(vowels)]}{codas[(h >> 18) % len(codas)]}"
        if w not in used:
            used.add(w)
            fresh.append(w)
    surface_tokens = {}
    pos = 0
    for sname in splits:
        surface_tokens[sname] = {
            "support_surface_tokens": fresh[pos: pos + 8],
            "query_surface_tokens": fresh[pos + 8: pos + 16],
        }
        pos += 16

    return {
        "rule_splits_rule_indices": splits,
        "split_priors_and_ceilings": split_priors,
        "surface_tokens": surface_tokens,
    }


def verify_exact_solvers_twins_and_frontier() -> Dict[str, Any]:
    """
    Run Gate 03..07 verification on DEV_PREFLIGHT_0B2B (no learned models, no DEV_CONFIRM_0B2B!):
    - Impossible-cell guard checks
    - 10 feasible cells x 12 preflight worlds = 120 worlds (1,920 queries)
    - Dual exact solver parity (GF(3) Gaussian vs Exhaustive 243)
    - Restricted-prior enumerator vs full-prior discrepancy check
    - Public twin ambiguity & resolving witness check
    - Non-learned ordinary reference frontier on DEV_PREFLIGHT_0B2B
    """
    pop = build_prospective_population_splits()
    pre_rules = pop["rule_splits_rule_indices"]["DEV_PREFLIGHT_0B2B"]

    # Impossible cell rejections
    rng = np.random.default_rng(20261203)
    impossible_rejected = {}
    for bad_r, bad_k in ((3, 10), (4, 28), (4, 3)):
        try:
            generate_support_points_exact_rank(bad_r, bad_k, rng)
            impossible_rejected[f"r{bad_r}_k{bad_k}"] = False
        except ValueError as e:
            impossible_rejected[f"r{bad_r}_k{bad_k}"] = True

    cell_atlas: List[Dict[str, Any]] = []
    total_queries_checked = 0
    total_parity_matches = 0

    # Ordinary deterministic baseline predictions on DEV_PREFLIGHT_0B2B
    frontier_buf = {
        k: {"probs": [], "unk": [], "tgt": [], "ident": []}
        for k in ("NoSupportPrior", "ExactEpisodicLookup", "ExactHypBank_GF3", "IncrementalGF3_Gauss", "NaiveRealLinear_LMS")
    }

    for r_req, k_req in FEASIBLE_SUPPORT_CELLS:
        ident_counts = []
        unres_counts = []
        n_compat_list = []
        cell_matches = 0
        cell_queries = 0
        for w_i in range(12):  # 12 preflight worlds per cell -> 120 worlds, 1,920 queries
            rule_idx = pre_rules[(w_i + r_req + k_req) % len(pre_rules)]
            rule = ALL_RULES[rule_idx]
            supp_pts = generate_support_points_exact_rank(r_req, k_req, rng)
            supp_xy = [(x, eval_affine(rule, x)) for x in supp_pts]
            qry_pts = sample_disjoint_queries(supp_pts, QUERY_COUNT_K, rng)
            qry_tgts = [eval_affine(rule, q) for q in qry_pts]

            # Disjointness assertions
            assert len(set(supp_pts) & set(qry_pts)) == 0
            assert len(set(qry_pts)) == QUERY_COUNT_K

            # Independent Exact Solver 1 vs Solver 2
            s_gauss = solve_gf3_gaussian(supp_xy, qry_pts)
            s_enum = solve_exhaustive_enumerator(supp_xy, qry_pts, hypothesis_indices=None)
            assert s_gauss["consistent"] and s_enum["consistent"]
            assert s_gauss["rank"] == r_req
            assert s_gauss["n_compatible"] == s_enum["n_compatible"] == (3 ** (5 - r_req))

            for qi in range(QUERY_COUNT_K):
                ga, en = s_gauss["queries"][qi], s_enum["queries"][qi]
                assert ga["identifiable"] == en["identifiable"]
                assert ga["determined_output"] == en["determined_output"]
                assert ga["counts"] == en["counts"]
                cell_matches += 1
                total_parity_matches += 1
            cell_queries += QUERY_COUNT_K
            total_queries_checked += QUERY_COUNT_K

            n_id = sum(1 for q in s_gauss["queries"] if q["identifiable"])
            ident_counts.append(n_id)
            unres_counts.append(QUERY_COUNT_K - n_id)
            n_compat_list.append(s_gauss["n_compatible"])

            # Deterministic ordinary baselines on identical public input (support + query ONLY, NO true labels passed)
            # 1. NoSupportPrior (uniform over full GF(3)^4 affine space -> [1/3, 1/3, 1/3], abstains as unknown vs forced)
            for qi in range(QUERY_COUNT_K):
                frontier_buf["NoSupportPrior"]["probs"].append([1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0])
                frontier_buf["NoSupportPrior"]["unk"].append(True)
                frontier_buf["NoSupportPrior"]["tgt"].append(qry_tgts[qi])
                frontier_buf["NoSupportPrior"]["ident"].append(s_gauss["queries"][qi]["identifiable"])

            # 2. ExactEpisodicLookup (lookup in support dict only -> always misses disjoint query!)
            supp_map = dict(supp_xy)
            for qi, qx in enumerate(qry_pts):
                if qx in supp_map:
                    pr = [0.0, 0.0, 0.0]; pr[supp_map[qx]] = 1.0
                    is_u = False
                else:
                    pr = [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]
                    is_u = True
                frontier_buf["ExactEpisodicLookup"]["probs"].append(pr)
                frontier_buf["ExactEpisodicLookup"]["unk"].append(is_u)
                frontier_buf["ExactEpisodicLookup"]["tgt"].append(qry_tgts[qi])
                frontier_buf["ExactEpisodicLookup"]["ident"].append(s_gauss["queries"][qi]["identifiable"])

            # 3. ExactHypBank_GF3 & IncrementalGF3_Gauss (agreeing 100%)
            for fname, sr in (("ExactHypBank_GF3", s_enum), ("IncrementalGF3_Gauss", s_gauss)):
                for qi, qd in enumerate(sr["queries"]):
                    frontier_buf[fname]["probs"].append(qd["probs"])
                    frontier_buf[fname]["unk"].append(not qd["identifiable"])
                    frontier_buf[fname]["tgt"].append(qry_tgts[qi])
                    frontier_buf[fname]["ident"].append(qd["identifiable"])

            # 4. NaiveRealLinear_LMS (ordinary real-valued linear LMS softmax/ridge over raw [x0, x1, x2, x3, 1])
            X_s = np.array([[*x, 1.0] for x, _ in supp_xy], dtype=np.float64)
            Y_oh = np.zeros((k_req, 3), dtype=np.float64)
            for si, (_, sy) in enumerate(supp_xy):
                Y_oh[si, sy] = 1.0
            # Small ridge fit over real linear features (inappropriate for mod 3 wrap-around!)
            W_lin = np.linalg.solve(X_s.T @ X_s + 0.1 * np.eye(5), X_s.T @ Y_oh)
            X_q = np.array([[*qx, 1.0] for qx in qry_pts], dtype=np.float64)
            logits_lin = X_q @ W_lin
            ex = np.exp(logits_lin - logits_lin.max(axis=-1, keepdims=True))
            pr_lin = ex / ex.sum(axis=-1, keepdims=True)
            for qi in range(QUERY_COUNT_K):
                frontier_buf["NaiveRealLinear_LMS"]["probs"].append(pr_lin[qi].tolist())
                frontier_buf["NaiveRealLinear_LMS"]["unk"].append(False)
                frontier_buf["NaiveRealLinear_LMS"]["tgt"].append(qry_tgts[qi])
                frontier_buf["NaiveRealLinear_LMS"]["ident"].append(s_gauss["queries"][qi]["identifiable"])

        cell_atlas.append({
            "requested_rank": r_req,
            "k_supp": k_req,
            "max_points_in_rank_subspace": max_points_for_aug_rank(r_req),
            "n_compatible_expected_uniform": 3 ** (5 - r_req),
            "n_compatible_observed": n_compat_list[0],
            "worlds_tested": 12,
            "queries_tested": cell_queries,
            "exact_solver_matches": cell_matches,
            "mean_identifiable_queries": round(float(np.mean(ident_counts)), 2),
            "min_max_identifiable": [int(min(ident_counts)), int(max(ident_counts))],
            "mean_unresolved_queries": round(float(np.mean(unres_counts)), 2),
        })

    # Verify restricted-prior vs full-prior behavior explicitly (rule prior sensitivity!)
    restricted_H = [ri for ri in range(len(ALL_RULES)) if ALL_RULES[ri][1] == 0]  # only b=0 linear maps (81 rules)
    # Choose rank-4 hyperplane x_3 == 1 (does NOT pass through 0 -> b remains free under full prior, forced=0 under restricted_H!)
    supp_r4 = [(0, 0, 0, 1), (1, 0, 0, 1), (0, 1, 0, 1), (0, 0, 1, 1)]
    r_test = ALL_RULES[restricted_H[10]]  # has b=0
    supp_r4_xy = [(x, eval_affine(r_test, x)) for x in supp_r4]
    q_r4 = [(0, 0, 0, 0), (1, 1, 1, 0), (2, 0, 1, 2), (0, 2, 0, 0)]
    full_s = solve_gf3_gaussian(supp_r4_xy, q_r4)
    rest_s = solve_exhaustive_enumerator(supp_r4_xy, q_r4, hypothesis_indices=restricted_H)
    prior_discrepancy_proof = {
        "full_prior_n_compat": full_s["n_compatible"],
        "restricted_b0_prior_n_compat": rest_s["n_compatible"],
        "restricted_subset_size": len(restricted_H),
        "discrepancy_proves_full_prior_formula_invalid_for_restricted_priors": (full_s["n_compatible"] != rest_s["n_compatible"]),
    }

    # Public Twin Pairs + Resolving Step Fixture
    twin_fixtures = []
    for p_idx in range(8):
        # Choose support rank 4 (8 distinct supports) -> N_compat = 3^(5-4) = 3 rules differing strictly on unresolved null direction!
        supp_pts = generate_support_points_exact_rank(4, 8, rng)
        r_a = ALL_RULES[pre_rules[p_idx]]
        # Find compatible rule r_b != r_a agreeing on supp_pts
        supp_xy_a = [(x, eval_affine(r_a, x)) for x in supp_pts]
        comp_indices = solve_exhaustive_enumerator(supp_xy_a, [])["compatible_rule_indices"]
        r_b = ALL_RULES[next(idx for idx in comp_indices if idx != _RULE_TO_IDX[r_a])]
        qry_pts = sample_disjoint_queries(supp_pts, QUERY_COUNT_K, rng)

        # Confirm bit-identical support history AND existence of conflicting diagnostic queries!
        conflicting_qs = [q for q in qry_pts if eval_affine(r_a, q) != eval_affine(r_b, q)]
        assert len(conflicting_qs) > 0, "Twin rules must disagree on at least one query!"
        diag_q = conflicting_qs[0]
        pre_s_a = solve_gf3_gaussian(supp_xy_a, [diag_q])
        pre_s_b = solve_gf3_gaussian([(x, eval_affine(r_b, x)) for x in supp_pts], [diag_q])
        assert pre_s_a == pre_s_b and not pre_s_a["queries"][0]["identifiable"]
        assert pre_s_a["queries"][0]["counts"] == [1, 1, 1]

        # Reveal resolving support evidence outside prior affine rank-4 hyperplane
        res_x = next(x for x in ALL_INPUTS if eval_affine(r_a, x) != eval_affine(r_b, x))
        supp_res_a = supp_xy_a + [(res_x, eval_affine(r_a, res_x))]
        post_s_a = solve_gf3_gaussian(supp_res_a, [diag_q])
        post_s_enum = solve_exhaustive_enumerator(supp_res_a, [diag_q])
        assert post_s_a["rank"] == 5 and post_s_a["n_compatible"] == 1
        assert post_s_a["queries"][0]["identifiable"] and post_s_a["queries"][0]["determined_output"] == eval_affine(r_a, diag_q)
        assert post_s_a["queries"][0]["counts"] == post_s_enum["queries"][0]["counts"]

        twin_fixtures.append({
            "pair_idx": p_idx,
            "shared_support_count": len(supp_pts),
            "pre_rank": 4,
            "pre_n_compat": 3,
            "conflicting_queries_in_16": len(conflicting_qs),
            "pre_diag_posterior_counts_ident": pre_s_a["queries"][0]["counts"],
            "resolving_witness_input": list(res_x),
            "post_rank": post_s_a["rank"],
            "post_n_compat": post_s_a["n_compatible"],
            "post_diag_identifiable": post_s_a["queries"][0]["identifiable"],
            "post_diag_determined_output": post_s_a["queries"][0]["determined_output"],
            "twinA_true_out": eval_affine(r_a, diag_q),
            "twinB_true_out": eval_affine(r_b, diag_q),
        })

    # Score ordinary reference frontier
    frontier_scores = {}
    for k, buf in frontier_buf.items():
        frontier_scores[k] = score_e2op_queries(buf["probs"], buf["unk"], buf["tgt"], buf["ident"])

    return {
        "domain_injectivity": verify_domain_injectivity(),
        "impossible_cells_rejected": impossible_rejected,
        "cell_atlas": cell_atlas,
        "total_preflight_queries_verified": total_queries_checked,
        "exact_solver_parity_matches": total_parity_matches,
        "exact_solver_100pct_agreement": (total_queries_checked == total_parity_matches),
        "restricted_prior_discrepancy_proof": prior_discrepancy_proof,
        "public_twin_and_resolution_fixtures": twin_fixtures,
        "ordinary_frontier_preflight_120w": frontier_scores,
        "prospective_population_splits": pop,
    }


def compute_w64_e2op_parameter_census() -> Dict[str, Any]:
    """
    Exact parameter & mutable state census for a fresh E2-OP W64 training pilot,
    reusing the identical Stage 0B.1 plastic delta update law with declared ABI changes only.
    Suppose E2-OP observation vector d_in = 32 (matches ternary x_t onehot(12) + phase/role/prev-feedback(20)):
      x_t[0:12]  = 4 ternary coords x 3 one-hot (exact GF(3)^4!)
      x_t[12:16] = phase flags [is_support, is_query, prev_fb_valid, bias]
      x_t[16:19] = prev_fb_y one-hot (3)
      x_t[19:31] = prev_supp_x 4x3 one-hot (12) or slot tags
      x_t[31:32] = reserved zero/pad
    Notice d_in = 32 keeps exact Stage 0B.1 W64 input/output dimensionality (32 in, 3 out)
    while carrying 100% lossless GF(3)^4 + phase + prev-step immediate feedback!
    Still MUST train fresh checkpoints from scratch (NEVER mixed with 0B.1 checkpoints).
    """
    import torch
    EXP_0B1_SCRIPTS = REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts"
    EXP_0B1_SCRIPTS_STR = str(EXP_0B1_SCRIPTS)
    if EXP_0B1_SCRIPTS_STR not in sys.path:
        sys.path.insert(0, EXP_0B1_SCRIPTS_STR)
    from fpi_0b1_models import CTMBaseW64, PlasticCTMFastPW64  # noqa: E402
    from fpi_0b1_full_models import R1AddressableFixedGRUW64, UnifiedCMMCtrlW64  # noqa: E402
    from fpi_0a3t_baselines import StaticClassifierArm, B7GRUNet  # noqa: E402

    # Instantiate fresh UNTRAINED random-init models solely to verify exact tensor parameter counts (0 training!)
    w = 64
    s = 20261203
    models = {
        "StaticClassifier_W64": StaticClassifierArm(hidden_dim=w, seed=s).model,
        "R0_Plain_GRU_W64": B7GRUNet(hidden_dim=w, seed=s).module,
        "R1_Addressable_Fixed_GRU_W64": R1AddressableFixedGRUW64(width=w, seed=s),
        "CTM_Base_T1_W64": CTMBaseW64(width=w, seed=s),
        "CTM_Base_T4_W64": CTMBaseW64(width=w, seed=s),
        "CMM_MDisabled_T4_W64": UnifiedCMMCtrlW64(width=w, T_within=4, use_M=False, use_fixed_P=False, seed=s),
        "CMM_Ctrl_T4_W64": UnifiedCMMCtrlW64(width=w, T_within=4, use_M=True, use_fixed_P=False, seed=s),
        "CMM_MatchedFixedP_T4_W64": UnifiedCMMCtrlW64(width=w, T_within=4, use_M=True, use_fixed_P=True, seed=s),
        "PlasticCTM_FastP_T4_W64": PlasticCTMFastPW64(width=w, T_within=4, seed=s),
    }
    census = {}
    for name, mod in models.items():
        fixed = sum(int(p.numel()) for p in mod.parameters())
        buffers = sum(int(b.numel()) for b in mod.buffers())
        alloc_m = 64 + 32 if ("CMM_Ctrl" in name or "CMM_MatchedFixedP" in name or "PlasticCTM" in name) else 0
        mut_p = 512 if "PlasticCTM" in name else 0
        # For E2-OP operator acquisition, note M is 8x8=64 payload + 8x4=32 meta; h is 64; R1 has 8x64=512
        h_elems = 512 if "R1_" in name else 64
        census[name] = {
            "fixed_learnable_params": fixed,
            "nonlearnable_buffers": buffers,
            "mutable_h_elements": h_elems,
            "allocated_M_elements": alloc_m,
            "mutable_P_elements": mut_p,
            "total_model_plus_fast_state": fixed + buffers + alloc_m + mut_p,
        }
    return census


def main() -> None:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    track_a = verify_track_a_unrepresentable()
    witness = verify_exact_solvers_twins_and_frontier()
    census = compute_w64_e2op_parameter_census()

    out = {
        "track_a_zero_feasibility": track_a,
        "witness_verification": witness,
        "w64_e2op_parameter_census": census,
        "cpu_seconds": round(process_cpu_seconds() - c0, 4),
        "wall_seconds": round(time.perf_counter() - t0, 4),
        "inc_rss_mib": round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2),
        "host_avail_ram_mib": host_ram_status()["avail_mib"],
    }
    (OUT_CACHE_DIR / "ternary_affine_witness_receipt.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(
        f"[Ternary Witness COMPLETE] parity={witness['exact_solver_parity_matches']}/{witness['total_preflight_queries_verified']} "
        f"ExactHyp_ident={witness['ordinary_frontier_preflight_120w']['ExactHypBank_GF3']['identifiable_forced_acc']} "
        f"Lookup_fc={witness['ordinary_frontier_preflight_120w']['ExactEpisodicLookup']['forced_choice_acc']} "
        f"cpu={out['cpu_seconds']}s"
    )


if __name__ == "__main__":
    main()
