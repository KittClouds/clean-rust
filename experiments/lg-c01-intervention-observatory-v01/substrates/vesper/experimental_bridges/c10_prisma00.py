"""Camp I C10-06: PRISMA-00 Deterministic & Stochastic Algebra (Commission 10, a045).

Non-Attention, Compact Factored Representation (NO Bell-number B_n partition lattice!):
  Part A: Deterministic kernel composition ker(q, r) = ker q & ker r; factoring theorem ker q <= ker c
  Part B: Stochastic Markov kernels Q: Omega -> Delta(Y), Bayes accuracy ceiling A*(Q, C),
          and Blackwell garbling certificate Q_1 G = Q_0 via row-simplex exponentiated gradient
  Part C: Developmental value V(R | Q) = E_C[A*(Q, R, C) - A*(Q, C)] - cost
"""

from __future__ import annotations

from typing import Any, Dict, Optional, Sequence, Tuple

import numpy as np


def deterministic_kernel_pairs(q_vec: Sequence[int]) -> frozenset[Tuple[int, int]]:
    """Pairs (i, j) with i < j collapsed by channel q_vec (evaluator verification scale)."""
    n = len(q_vec)
    return frozenset((i, j) for i in range(n) for j in range(i + 1, n) if q_vec[i] == q_vec[j])


def compose_channels(q_vec: Sequence[int], r_vec: Sequence[int]) -> Tuple[Tuple[int, int], ...]:
    """Factored joint channel (q, r)(w) = (q(w), r(w)); O(n) without enumerating partition lattices."""
    return tuple((q_vec[i], r_vec[i]) for i in range(len(q_vec)))


def factor_consequence_through_channel(
    q_vec: Sequence[Any], c_vec: Sequence[int]
) -> Dict[str, Any]:
    """Check ker q <= ker c constructively in O(n): returns map c_bar or separating witness pair."""
    buckets: Dict[Any, int] = {}
    witness_owner: Dict[Any, int] = {}
    for w_i, q_val in enumerate(q_vec):
        if q_val not in buckets:
            buckets[q_val] = int(c_vec[w_i])
            witness_owner[q_val] = w_i
        elif buckets[q_val] != int(c_vec[w_i]):
            return {
                "factors_cleanly": False,
                "c_bar": None,
                "counterexample_pair": (witness_owner[q_val], w_i),
            }
    return {"factors_cleanly": True, "c_bar": buckets, "counterexample_pair": None}


def bayes_optimal_accuracy(
    Q: np.ndarray,
    C_labels: np.ndarray,
    prior: Optional[np.ndarray] = None,
) -> float:
    """Exact optimal Bayes decision accuracy A*(Q, C) = sum_y max_c sum_{w: C(w)=c} P(w) Q(w, y)."""
    n_w, n_y = Q.shape
    p = np.full(n_w, 1.0 / n_w, dtype=np.float64) if prior is None else np.asarray(prior, dtype=np.float64)
    p = p / np.sum(p)
    classes = np.unique(C_labels)
    total_acc = 0.0
    for y in range(n_y):
        best_c = 0.0
        for cls in classes:
            mask = (C_labels == cls)
            val = float(np.sum(p[mask] * Q[mask, y]))
            if val > best_c:
                best_c = val
        total_acc += best_c
    return float(total_acc)


def bayes_optimal_product_accuracy(
    Q1: np.ndarray,
    Q2: np.ndarray,
    C_labels: np.ndarray,
    prior: Optional[np.ndarray] = None,
) -> float:
    """Exact optimal Bayes accuracy for conditionally independent channels (Q1, Q2) on Y1 x Y2."""
    n_w, n1 = Q1.shape
    n2 = Q2.shape[1]
    p = np.full(n_w, 1.0 / n_w, dtype=np.float64) if prior is None else np.asarray(prior, dtype=np.float64)
    p = p / np.sum(p)
    classes = np.unique(C_labels)
    total_acc = 0.0
    for y1 in range(n1):
        for y2 in range(n2):
            best_c = 0.0
            for cls in classes:
                mask = (C_labels == cls)
                val = float(np.sum(p[mask] * Q1[mask, y1] * Q2[mask, y2]))
                if val > best_c:
                    best_c = val
            total_acc += best_c
    return float(total_acc)


def check_blackwell_garbling(
    Q_dom: np.ndarray,
    Q_sub: np.ndarray,
    max_iters: int = 800,
    tol: float = 1e-4,
) -> Dict[str, Any]:
    """Solve min_{G row-stochastic} ||Q_dom @ G - Q_sub||_F^2 using exact simplex multiplicative-updates + projection."""
    m1 = Q_dom.shape[1]
    m2 = Q_sub.shape[1]
    G = np.full((m1, m2), 1.0 / m2, dtype=np.float64)
    # Adaptive step size bounded by Lipschitz constant 2*||Q_dom||_2^2
    s_max = float(np.linalg.norm(Q_dom, ord=2))
    lr = 0.8 / max(1e-8, 2.0 * (s_max**2))

    # Helper: exact Euclidean projection of vector v onto probability simplex {g >= 0, sum g = 1}
    def _proj_simplex_rows(M: np.ndarray) -> np.ndarray:
        out = np.empty_like(M)
        for idx in range(M.shape[0]):
            v = M[idx]
            u = np.sort(v)[::-1]
            cssv = np.cumsum(u) - 1.0
            ind = np.arange(1, len(v) + 1)
            cond = u - cssv / ind > 0
            rho = ind[cond][-1]
            theta = cssv[cond][-1] / float(rho)
            out[idx] = np.maximum(v - theta, 0.0)
        return out

    # Nesterov accelerated projected gradient on row-simplexes
    Y_k = G.copy()
    t_k = 1.0
    best_res = float("inf")
    for _ in range(max_iters):
        grad = 2.0 * Q_dom.T @ (Q_dom @ Y_k - Q_sub)
        G_next = _proj_simplex_rows(Y_k - lr * grad)
        t_next = 0.5 * (1.0 + np.sqrt(1.0 + 4.0 * t_k * t_k))
        Y_k = G_next + ((t_k - 1.0) / t_next) * (G_next - G)
        G = G_next
        t_k = t_next
        res = float(np.max(np.abs(Q_dom @ G - Q_sub)))
        if res < best_res:
            best_res = res
        if res < 1e-7:
            break

    return {
        "dominated": best_res <= tol,
        "max_abs_residual": round(float(best_res), 6),
        "frobenius_residual": round(float(np.linalg.norm(Q_dom @ G - Q_sub)), 6),
    }
