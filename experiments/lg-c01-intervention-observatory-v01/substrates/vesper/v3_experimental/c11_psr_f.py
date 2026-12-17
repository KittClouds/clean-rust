"""C11-06: Factored Local PSR-f & Cross-Entity Residual Coupling (attempt a054).

Maintains bounded local factored Markov/PSR-f predictors attached to entity scopes:
  - Factored cost O(sum |states(scope)|) vs Monolithic 2^N explosion
  - Cross-entity continuation residual |P_{ab}(y'|h_a,h_b,u) - P_a(y'|h_a,u) P_b(y'|h_b,u)|
    CONDITIONED ON shared common input u_t (never merging common-cause children!)
  - Reversible scope merge, split (un-merge after decoupling), and suspension.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from typing import Any, Dict, FrozenSet, List, Optional, Sequence, Set, Tuple

import numpy as np


def _tv_dist_conditional(
    X_a: np.ndarray,
    X_b: np.ndarray,
    Y_a: np.ndarray,
    Y_b: np.ndarray,
    U_common: Optional[np.ndarray] = None,
) -> float:
    """Estimate mean cross-entity coupling residual conditioned on (X_a, X_b, [U]):
    max over contexts of |P(Y_a, Y_b | X_a, X_b, U) - P(Y_a | X_a, U) * P(Y_b | X_b, U)| weighted by frequency.
    Crucially, conditioning on shared input U eliminates spurious common-cause merging!
    """
    n = len(Y_a)
    u_vals = np.zeros(n, dtype=np.int64) if U_common is None else np.asarray(U_common, dtype=np.int64)
    # Count contexts: (xa, xb, u) in {0,1}^3 (at most 8 contexts)
    res_sum = 0.0
    for xa in (0, 1):
        for xb in (0, 1):
            for u in np.unique(u_vals):
                m_joint = (X_a == xa) & (X_b == xb) & (u_vals == u)
                c_j = int(np.sum(m_joint))
                if c_j < 12:
                    continue
                m_a = (X_a == xa) & (u_vals == u)
                m_b = (X_b == xb) & (u_vals == u)
                pa1 = float(np.mean(Y_a[m_a]))
                pb1 = float(np.mean(Y_b[m_b]))
                # Compare 4 joint next outcomes (ya, yb) in {0,1}^2
                for ya in (0, 1):
                    for yb in (0, 1):
                        p_j = float(np.mean((Y_a[m_joint] == ya) & (Y_b[m_joint] == yb)))
                        p_indep = (pa1 if ya == 1 else 1.0 - pa1) * (pb1 if yb == 1 else 1.0 - pb1)
                        res_sum += (c_j / float(n)) * abs(p_j - p_indep)
    return float(res_sum)


class FactoredPSRfManager:
    """Adaptive entity scope manager with reversible merge & split on continuation residuals."""

    def __init__(self, n_entities: int = 6, merge_thresh: float = 0.12, split_thresh: float = 0.06) -> None:
        self.n_entities = int(n_entities)
        self.merge_thresh = float(merge_thresh)
        self.split_thresh = float(split_thresh)
        # Initial singleton scopes {0}, {1}, ..., {N-1}
        self.scopes: List[Tuple[int, ...]] = [(i,) for i in range(n_entities)]
        self.history_actions: List[str] = []

    def representation_params(self) -> int:
        # Local binary next-step state tables: sum_{S in scopes} 2^|S| parameters (vs 2^N monolithic!)
        return sum(1 << len(s) for s in self.scopes)

    def update_scopes(
        self,
        states_t: np.ndarray,       # shape (T, N)
        states_next: np.ndarray,    # shape (T, N)
        U_common: Optional[np.ndarray] = None,
    ) -> Dict[str, Any]:
        """Adaptively merge coupled singletons OR reversibly split decoupled pairs without monotonicity lock-in."""
        actions_step: List[str] = []

        # 1. Check existing size-2 scopes for decoupling (reversible split!)
        new_scopes: List[Tuple[int, ...]] = []
        singletons: List[int] = []
        for sc in self.scopes:
            if len(sc) == 2:
                i, j = sc
                res_ij = _tv_dist_conditional(states_t[:, i], states_t[:, j], states_next[:, i], states_next[:, j], U_common=U_common)
                if res_ij < self.split_thresh:
                    new_scopes.extend([(i,), (j,)])
                    actions_step.append(f"SPLIT({i},{j}):res={res_ij:.4f}")
                else:
                    new_scopes.append(sc)
            elif len(sc) == 1:
                singletons.append(sc[0])
            else:
                new_scopes.append(sc)

        # 2. Check singleton pairs for genuine cross-entity coupling (exceeds merge_thresh AFTER conditioning on U!)
        merged: Set[int] = set()
        for idx1 in range(len(singletons)):
            i = singletons[idx1]
            if i in merged:
                continue
            best_j = None
            best_res = self.merge_thresh
            for idx2 in range(idx1 + 1, len(singletons)):
                j = singletons[idx2]
                if j in merged:
                    continue
                res_ij = _tv_dist_conditional(states_t[:, i], states_t[:, j], states_next[:, i], states_next[:, j], U_common=U_common)
                if res_ij > best_res:
                    best_res = res_ij
                    best_j = j
            if best_j is not None:
                merged.add(i)
                merged.add(best_j)
                new_scopes.append(tuple(sorted((i, best_j))))
                actions_step.append(f"MERGE({i},{best_j}):res={best_res:.4f}")
            else:
                new_scopes.append((i,))

        self.scopes = sorted(new_scopes)
        self.history_actions.extend(actions_step)
        return {
            "scopes": [list(s) for s in self.scopes],
            "local_params": self.representation_params(),
            "monolithic_params": 1 << self.n_entities,
            "actions": actions_step,
        }

    def eval_factored_nll(self, train_X: np.ndarray, train_Y: np.ndarray, test_X: np.ndarray, test_Y: np.ndarray) -> Dict[str, Any]:
        """Train local Laplace conditional models per scope & score joint test NLL."""
        total_nll = 0.0
        for sc in self.scopes:
            k = len(sc)
            # Fit joint next state vector (2^k states conditioned on current 2^k state tuple!)
            idx_tr = np.zeros(len(train_X), dtype=np.int64)
            y_idx_tr = np.zeros(len(train_Y), dtype=np.int64)
            idx_te = np.zeros(len(test_X), dtype=np.int64)
            y_idx_te = np.zeros(len(test_Y), dtype=np.int64)
            for b_i, ent in enumerate(sc):
                idx_tr |= (train_X[:, ent] << b_i)
                y_idx_tr |= (train_Y[:, ent] << b_i)
                idx_te |= (test_X[:, ent] << b_i)
                y_idx_te |= (test_Y[:, ent] << b_i)
            m = 1 << k
            counts = np.ones((m, m), dtype=np.float64)  # Laplace smooth 1
            for s_in, s_out in zip(idx_tr, y_idx_tr):
                counts[s_in, s_out] += 1.0
            probs = counts / counts.sum(axis=1, keepdims=True)
            total_nll += float(-np.mean(np.log(probs[idx_te, y_idx_te])))
        return {"mean_joint_nll": round(total_nll, 6), "local_params": self.representation_params()}
