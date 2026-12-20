"""
FPI-00 Stage 0B.2B-I-G · Public Affine Coordinate Adapter, Exact GF(3) Matrix Algebra,
Resource Hard-Stop Supervisor, and Factorized 243-Rule Joint Pushforward Transport.

STRICT GUARANTEES:
- Coordinate frame selection uses ONLY public support operand vectors x in GF(3)^4.
- Zero use of y labels, latent coefficients, rule IDs, or model predictions in frame construction.
- Adapter performs geometric basis elimination over x only; contains ZERO operation solver.
- Hard-stop resource guard checks avail_ram_mib >= 2048.0, inc_rss <= 2048.0, cpu <= 600.0
  with NO automatic retry upon floor breach.
"""
from __future__ import annotations

import os
import sys
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_BG_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_BG_DIR.parent.parent

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))

from fpi_0a3t_env import host_ram_status, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from ternary_affine_witness import ALL_INPUTS, ALL_RULES, _INPUT_TO_IDX, _RULE_TABLE, _RULE_TO_IDX, eval_affine  # noqa: E402


# Fixed public invertible scramble matrix M_scr and shift c_scr (not basis-normalized) for G2 control
SCRAMBLE_M = np.array(
    [
        [1, 1, 0, 0],
        [0, 1, 1, 0],
        [0, 0, 1, 1],
        [1, 0, 0, 2],
    ],
    dtype=np.int64,
)  # Let's verify invertibility over GF(3) in gf3_inv_4x4!
SCRAMBLE_C = np.array([1, 2, 0, 1], dtype=np.int64)


class ResourceFloorAbort(RuntimeError):
    """Raised when hard resource floor (avail RAM < 2048 MiB, CPU > cap, or inc RSS > 2048 MiB) trips."""


def check_resource_guard(
    *,
    phase_label: str,
    base_rss_mib: float,
    avail_floor_mib: float = 2048.0,
    inc_rss_cap_mib: float = 2048.0,
    cpu_cap_s: float = 600.0,
    cpu_offset_s: float = 0.0,
) -> Dict[str, float]:
    """Prospective hard-stop resource supervision checked before & during diagnostic execution."""
    ram = host_ram_status()
    rss = sample_process_tree_rss_mib()["total_rss_mib"] - float(base_rss_mib)
    cpu = float(cpu_offset_s) + process_cpu_seconds()
    avail = float(ram["avail_mib"])
    telemetry = {
        "phase": phase_label,
        "avail_ram_mib": round(avail, 2),
        "inc_rss_mib": round(rss, 2),
        "cum_cpu_s": round(cpu, 4),
    }
    if avail < avail_floor_mib:
        raise ResourceFloorAbort(f"HOST_RAM_FLOOR_BREACH at {phase_label}: {avail:.2f} MiB < {avail_floor_mib} MiB")
    if rss > inc_rss_cap_mib:
        raise ResourceFloorAbort(f"INC_RSS_CAP_BREACH at {phase_label}: {rss:.2f} MiB > {inc_rss_cap_mib} MiB")
    if cpu > cpu_cap_s:
        raise ResourceFloorAbort(f"CPU_CAP_BREACH at {phase_label}: {cpu:.2f}s > {cpu_cap_s}s")
    return telemetry


# ===========================================================================
# Exact GF(3) 4x4 Matrix Algebra
# ===========================================================================
def gf3_rank(mat: np.ndarray) -> int:
    """Exact rank over GF(3) of [m, n] integer matrix."""
    A = (np.asarray(mat, dtype=np.int64) % 3).copy()
    m, n = A.shape
    rank = 0
    for col in range(n):
        if rank >= m:
            break
        piv = None
        for r_i in range(rank, m):
            if A[r_i, col] != 0:
                piv = r_i
                break
        if piv is None:
            continue
        if piv != rank:
            A[[rank, piv]] = A[[piv, rank]]
        inv = 1 if A[rank, col] == 1 else 2
        A[rank] = (A[rank] * inv) % 3
        for r_i in range(m):
            if r_i != rank and A[r_i, col] != 0:
                A[r_i] = (A[r_i] - int(A[r_i, col]) * A[rank]) % 3
        rank += 1
    return rank


def gf3_inv_nxn(mat: np.ndarray) -> np.ndarray:
    """Exact Gauss-Jordan inverse of square matrix over GF(3)."""
    M = (np.asarray(mat, dtype=np.int64) % 3).copy()
    n, n2 = M.shape
    assert n == n2
    aug = np.concatenate([M, np.eye(n, dtype=np.int64)], axis=1)
    for col in range(n):
        piv = None
        for r_i in range(col, n):
            if aug[r_i, col] != 0:
                piv = r_i
                break
        if piv is None:
            raise ValueError("Matrix is singular over GF(3)")
        if piv != col:
            aug[[col, piv]] = aug[[piv, col]]
        inv = 1 if aug[col, col] == 1 else 2
        aug[col] = (aug[col] * inv) % 3
        for r_i in range(n):
            if r_i != col and aug[r_i, col] != 0:
                aug[r_i] = (aug[r_i] - int(aug[r_i, col]) * aug[col]) % 3
    inv_mat = aug[:, n:] % 3
    assert np.array_equal((M @ inv_mat) % 3, np.eye(n, dtype=np.int64))
    return inv_mat


# ===========================================================================
# Public-Only Frame Selection Policies (G1 Lexicographic, G3 Pres-Order, G2 Scramble)
# ===========================================================================
def select_frame_lex_canonical(support_xs: Sequence[Tuple[int, int, int, int]]) -> Dict[str, Any]:
    """
    G1 Primary Policy (label-free, public support x ONLY):
      1. Sort distinct support operands lexicographically.
      2. Anchor t = sorted_x[0].
      3. Greedily add x in sorted_x[1:] whenever (x - t) mod 3 strictly increases GF(3) rank.
      4. Build B = [s1-t, s2-t, s3-t, s4-t] (4x4 columns) and B_inv = B^-1 mod 3.
    """
    uniq_sorted = sorted({tuple(int(c) for c in x) for x in support_xs})
    t_vec = np.array(uniq_sorted[0], dtype=np.int64)
    cols: List[np.ndarray] = []
    basis_pts = [uniq_sorted[0]]
    for pt in uniq_sorted[1:]:
        diff = (np.array(pt, dtype=np.int64) - t_vec) % 3
        cand = np.stack(cols + [diff], axis=1) if cols else diff[:, None]
        if gf3_rank(cand.T) > len(cols):
            cols.append(diff)
            basis_pts.append(pt)
            if len(cols) == 4:
                break
    assert len(cols) == 4, "Support geometry does not have augmented rank 5 over GF(3)"
    B = np.stack(cols, axis=1) % 3
    B_inv = gf3_inv_nxn(B)
    return {
        "policy": "G1_lex_first_basis",
        "anchor_t": tuple(int(v) for v in t_vec),
        "basis_support_pts": basis_pts,
        "B": B,
        "B_inv": B_inv,
    }


def select_frame_pres_order(support_xs: Sequence[Tuple[int, int, int, int]]) -> Dict[str, Any]:
    """
    G3 Alternative Lawful Policy (label-free, presentation order):
      1. Anchor t = support_xs[0] (first presented operand).
      2. Scan support_xs[1:] in presentation order; select first 4 independent diffs.
    """
    pts = [tuple(int(c) for c in x) for x in support_xs]
    t_vec = np.array(pts[0], dtype=np.int64)
    cols: List[np.ndarray] = []
    basis_pts = [pts[0]]
    for pt in pts[1:]:
        diff = (np.array(pt, dtype=np.int64) - t_vec) % 3
        cand = np.stack(cols + [diff], axis=1) if cols else diff[:, None]
        if gf3_rank(cand.T) > len(cols):
            cols.append(diff)
            basis_pts.append(pt)
            if len(cols) == 4:
                break
    assert len(cols) == 4, "Support geometry does not have augmented rank 5 over GF(3)"
    B = np.stack(cols, axis=1) % 3
    B_inv = gf3_inv_nxn(B)
    return {
        "policy": "G3_pres_order_basis",
        "anchor_t": tuple(int(v) for v in t_vec),
        "basis_support_pts": basis_pts,
        "B": B,
        "B_inv": B_inv,
    }


def build_scramble_frame() -> Dict[str, Any]:
    """
    G2 Invertible Coordinate Scramble Control:
      Uses u = M_scr^-1 (x - c_scr) mod 3 <=> x = M_scr u + c_scr mod 3,
      where M_scr, c_scr are fixed constants independent of any support points!
    """
    M_inv = gf3_inv_nxn(SCRAMBLE_M)
    return {
        "policy": "G2_fixed_invertible_scramble",
        "anchor_t": tuple(int(v) for v in SCRAMBLE_C),
        "basis_support_pts": None,
        "B": SCRAMBLE_M.copy(),
        "B_inv": M_inv,
    }


def transform_x_to_u(x: Tuple[int, int, int, int], frame: Dict[str, Any]) -> Tuple[int, int, int, int]:
    t_arr = np.array(frame["anchor_t"], dtype=np.int64)
    u = (frame["B_inv"] @ (np.array(x, dtype=np.int64) - t_arr)) % 3
    return (int(u[0]), int(u[1]), int(u[2]), int(u[3]))


def transform_u_to_x(u: Tuple[int, int, int, int], frame: Dict[str, Any]) -> Tuple[int, int, int, int]:
    t_arr = np.array(frame["anchor_t"], dtype=np.int64)
    x = (frame["B"] @ np.array(u, dtype=np.int64) + t_arr) % 3
    return (int(x[0]), int(x[1]), int(x[2]), int(x[3]))


def forward_coeffs_x_to_u(
    rule_x: Tuple[Tuple[int, int, int, int], int],
    frame: Dict[str, Any],
) -> Tuple[Tuple[int, int, int, int], int]:
    """w' = B^T w mod 3, b' = (b + w^T t) mod 3."""
    w = np.array(rule_x[0], dtype=np.int64)
    b = int(rule_x[1]) % 3
    t_arr = np.array(frame["anchor_t"], dtype=np.int64)
    w_p = (frame["B"].T @ w) % 3
    b_p = int((b + int(w @ t_arr)) % 3)
    return (int(w_p[0]), int(w_p[1]), int(w_p[2]), int(w_p[3])), b_p


def inverse_coeffs_u_to_x(
    rule_u: Tuple[Tuple[int, int, int, int], int],
    frame: Dict[str, Any],
) -> Tuple[Tuple[int, int, int, int], int]:
    """w = (B^-1)^T w' mod 3, b = (b' - w^T t) mod 3."""
    w_p = np.array(rule_u[0], dtype=np.int64)
    b_p = int(rule_u[1]) % 3
    t_arr = np.array(frame["anchor_t"], dtype=np.int64)
    w = (frame["B_inv"].T @ w_p) % 3
    b = int((b_p - int(w @ t_arr)) % 3)
    return (int(w[0]), int(w[1]), int(w[2]), int(w[3])), b


def transform_episode_public(ep: Dict[str, Any], frame: Dict[str, Any], *, rule_splits: Optional[Dict[str, set]] = None) -> Dict[str, Any]:
    """
    Produce transformed episode strictly keeping original presentation order & original y labels!
    Note: evaluator rule_idx_u is recorded ONLY for evaluator-side firewall auditing / scoring,
    never passed into model runtime tensors!
    """
    supp_u = [(transform_x_to_u(sx, frame), sy) for sx, sy in ep["supp_xy"]]
    qry_u = [transform_x_to_u(qx, frame) for qx in ep["qry_pts"]]
    orig_rule_idx = int(ep["rule_idx"])
    rule_u = forward_coeffs_x_to_u(ALL_RULES[orig_rule_idx], frame)
    rule_u_idx = int(_RULE_TO_IDX[rule_u])

    # Verify exact point-by-point functional invariance on all support & query pairs (evaluator check)
    for (sx, sy), (ux, uy) in zip(ep["supp_xy"], supp_u):
        assert sy == uy == eval_affine(rule_u, ux)
    for qx, qt, uq in zip(ep["qry_pts"], ep["qry_tgts"], qry_u):
        assert qt == eval_affine(rule_u, uq)

    out = {
        "ep_id": f"{ep['ep_id']}_{frame['policy']}",
        "pair_id": ep.get("pair_id"),
        "policy": frame["policy"],
        "orig_rule_idx": orig_rule_idx,
        "rule_idx": rule_u_idx,  # evaluator target in u-space
        "req_rank": 5,
        "k_supp": len(supp_u),
        "k_qry": len(qry_u),
        "supp_xy": supp_u,
        "qry_pts": qry_u,
        "qry_tgts": list(ep["qry_tgts"]),
        "orig_supp_xy": ep["supp_xy"],
        "orig_qry_pts": ep["qry_pts"],
    }
    if "supp_alt" in ep and "alt_rule_idx" in ep:
        alt_orig = int(ep["alt_rule_idx"])
        alt_u = forward_coeffs_x_to_u(ALL_RULES[alt_orig], frame)
        out["alt_orig_rule_idx"] = alt_orig
        out["alt_rule_idx"] = int(_RULE_TO_IDX[alt_u])
        out["supp_alt"] = [(transform_x_to_u(sx, frame), sy) for sx, sy in ep["supp_alt"]]
        out["q_alt"] = list(ep["q_alt"])

    if rule_splits is not None:
        partition = "UNKNOWN"
        for pname, rset in rule_splits.items():
            if rule_u_idx in rset:
                partition = pname
                break
        out["transformed_partition"] = partition
        if "alt_rule_idx" in out:
            alt_part = "UNKNOWN"
            for pname, rset in rule_splits.items():
                if out["alt_rule_idx"] in rset:
                    alt_part = pname
                    break
            out["transformed_alt_partition"] = alt_part
    return out


# ===========================================================================
# Evaluator-Only Joint 243-Rule Factorized Distribution Pushforward (Gate 07)
# ===========================================================================
def pushforward_factorized_243_probs(
    omega_probs_u: np.ndarray,      # [5, 3] in transformed u-space
    frame: Dict[str, Any],
    orig_qry_pts: Sequence[Tuple[int, int, int, int]],
) -> Dict[str, Any]:
    """
    Enumerate the 243 factorized rule weights p(omega') in u-space, push EVERY rule
    omega' -> omega = inv(omega') into original x-space, and compute exact induced
    query output distributions p_pushforward(y | x_qry).

    Also computes the naive independent marginal pushforward (transforming marginal w'_i
    or sampling wrong product) ONLY when measuring why naive marginal factorization fails
    non-diagonal B^-T!
    """
    p5 = np.asarray(omega_probs_u, dtype=np.float64)
    # 1. Precompute exact mapping map_u_to_x[u_rule_idx] = x_rule_idx for all 243 rules
    rule_weights_x = np.zeros(243, dtype=np.float64)
    for u_ri, rule_u in enumerate(ALL_RULES):
        prob_u = p5[0, rule_u[0][0]] * p5[1, rule_u[0][1]] * p5[2, rule_u[0][2]] * p5[3, rule_u[0][3]] * p5[4, rule_u[1]]
        rule_x = inverse_coeffs_u_to_x(rule_u, frame)
        x_ri = _RULE_TO_IDX[rule_x]
        rule_weights_x[x_ri] = prob_u

    # 2. Exact induced query output probabilities in original x-coordinates
    p_orig_q = np.zeros((len(orig_qry_pts), 3), dtype=np.float64)
    for qi, qx in enumerate(orig_qry_pts):
        x81 = _INPUT_TO_IDX[tuple(qx)]
        for y in range(3):
            p_orig_q[qi, y] = float(rule_weights_x[_RULE_TABLE[:, x81] == y].sum())

    # 3. Also compute naive marginal-factorized projection in x-space for Gate 07 boundary contrast
    # Compute marginal distribution of each (w_0, w_1, w_2, w_3, b) induced under rule_weights_x
    marg_x = np.zeros((5, 3), dtype=np.float64)
    for x_ri, (w_x, b_x) in enumerate(ALL_RULES):
        wt = rule_weights_x[x_ri]
        marg_x[0, w_x[0]] += wt
        marg_x[1, w_x[1]] += wt
        marg_x[2, w_x[2]] += wt
        marg_x[3, w_x[3]] += wt
        marg_x[4, b_x] += wt

    return {
        "p_pushforward_orig_q": p_orig_q,  # [K, 3]
        "joint_rule_weights_x": rule_weights_x,
        "marginal_coeff_probs_x": marg_x,
    }
