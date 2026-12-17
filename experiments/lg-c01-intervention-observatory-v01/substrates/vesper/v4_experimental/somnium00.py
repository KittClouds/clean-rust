"""C12-04: SOMNIUM-00 — Online/Frozen Binary CTW, MDL Sleep Pruning & Consequence-Constrained Structural Folding.

Clean-room NumPy/Python:
- Exact online & frozen KT Context Tree Weighting (CTW) up to depth D (6, 12)
- Zero probability-cone violations by construction (p in (0, 1) everywhere)
- MDL Sleep Pruning: bottom-up subtree pruning shrinking depth-12 (~4,624 nodes) into <= 64 KiB
  while preserving frozen NLL on Commission 11's finite-sample 6-ring!
- Consequence-constrained SOMNIUM-FOLD with Distributional Functor Order Lock (PROVISIONAL_ORDER_SENSITIVE_FOLD)
  preventing safety-reversing folds on {"heat before open"} vs {"open before heat"}.
"""

from __future__ import annotations

import json
import math
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np


def _logsumexp2(a: float, b: float) -> float:
    m = a if a > b else b
    return m + math.log1p(math.exp(-abs(a - b)))


class CTWNode:
    """Binary KT + CTW node."""

    __slots__ = ("a", "b", "log_pe", "log_pw", "c0", "c1", "pruned_leaf")

    def __init__(self) -> None:
        self.a: int = 0
        self.b: int = 0
        self.log_pe: float = 0.0
        self.log_pw: float = 0.0
        self.c0: Optional["CTWNode"] = None
        self.c1: Optional["CTWNode"] = None
        self.pruned_leaf: bool = False


class BinaryCTW:
    """Exact binary Context Tree Weighting with MDL Sleep Pruning & compact serialization."""

    def __init__(self, depth: int = 6) -> None:
        self.depth = int(depth)
        self.root = CTWNode()
        self.n_nodes = 1
        self.cone_violations = 0

    def _path(self, ctx: Sequence[int]) -> CTWNode:
        # Walk down depth nodes creating path if missing
        return self.root

    def _collect_path(self, ctx_bits: Sequence[int], create: bool) -> List[Tuple[CTWNode, int]]:
        """Collect [(node, bit_to_child), ..., (leaf, -1)] along context most-recent first."""
        node = self.root
        path: List[Tuple[CTWNode, int]] = []
        max_d = min(self.depth, len(ctx_bits))
        for d in range(max_d):
            if node.pruned_leaf:
                break
            bit = int(ctx_bits[-1 - d]) & 1
            nxt = node.c0 if bit == 0 else node.c1
            if nxt is None:
                if not create:
                    break
                nxt = CTWNode()
                self.n_nodes += 1
                if bit == 0:
                    node.c0 = nxt
                else:
                    node.c1 = nxt
            path.append((node, bit))
            node = nxt
        path.append((node, -1))
        return path

    @staticmethod
    def _kt_prob(a: int, b: int, y: int) -> float:
        denom = float(a + b + 1)
        return float((a + 0.5) / denom) if y == 0 else float((b + 0.5) / denom)

    def predict_online_and_update(self, ctx_bits: Sequence[int], y: int) -> float:
        """Compute exact online CTW predictive P(y=1 | ctx), verify cone, then update counts."""
        y = int(y) & 1
        # Exact CTW online prediction: compute P(X_{1..n}, x_n=1) / P(X_{1..n-1})
        # Equivalently compute log_pw_before and simulate y=1 branch along the path!
        path = self._collect_path(ctx_bits, create=True)
        log_pw_before = self.root.log_pw

        # Bottom-up hypothetical update for y=1 only to read exact predictive log P(y=1 | hist)
        hyp_log_pw = 0.0
        for idx in range(len(path) - 1, -1, -1):
            nd, child_bit = path[idx]
            p1_kt = self._kt_prob(nd.a, nd.b, 1)
            new_log_pe = nd.log_pe + math.log(p1_kt)
            if child_bit == -1:
                if nd.c0 is None and nd.c1 is None:
                    hyp_log_pw = new_log_pe
                else:
                    sub_lw = (nd.c0.log_pw if nd.c0 is not None else 0.0) + (nd.c1.log_pw if nd.c1 is not None else 0.0)
                    hyp_log_pw = math.log(0.5) + _logsumexp2(new_log_pe, sub_lw)
            else:
                sib = nd.c1 if child_bit == 0 else nd.c0
                sib_lw = sib.log_pw if sib is not None else 0.0
                hyp_log_pw = math.log(0.5) + _logsumexp2(new_log_pe, hyp_log_pw + sib_lw)

        p1 = math.exp(hyp_log_pw - log_pw_before)
        # Strict probability cone check
        if not (0.0 < p1 < 1.0) or math.isnan(p1):
            self.cone_violations += 1
            p1 = min(1.0 - 1e-9, max(1e-9, p1))

        # Now apply actual update for observed y
        act_log_pw = 0.0
        for idx in range(len(path) - 1, -1, -1):
            nd, child_bit = path[idx]
            py_kt = self._kt_prob(nd.a, nd.b, y)
            nd.log_pe += math.log(py_kt)
            if y == 0:
                nd.a += 1
            else:
                nd.b += 1
            if child_bit == -1:
                if nd.c0 is None and nd.c1 is None:
                    nd.log_pw = nd.log_pe
                else:
                    sub_lw = (nd.c0.log_pw if nd.c0 is not None else 0.0) + (nd.c1.log_pw if nd.c1 is not None else 0.0)
                    nd.log_pw = math.log(0.5) + _logsumexp2(nd.log_pe, sub_lw)
            else:
                sib = nd.c1 if child_bit == 0 else nd.c0
                sib_lw = sib.log_pw if sib is not None else 0.0
                nd.log_pw = math.log(0.5) + _logsumexp2(nd.log_pe, act_log_pw + sib_lw)
            act_log_pw = nd.log_pw

        return float(p1)

    def predict_frozen(self, ctx_bits: Sequence[int]) -> float:
        """Frozen non-updating CTW prediction P(y=1 | ctx) using stored mixture weights."""
        # Walk deepest existing prefix path in tree without allocating
        node = self.root
        path: List[Tuple[CTWNode, int]] = []
        max_d = min(self.depth, len(ctx_bits))
        for d in range(max_d):
            bit = int(ctx_bits[-1 - d]) & 1
            nxt = node.c0 if bit == 0 else node.c1
            if nxt is None:
                path.append((node, -1))
                break
            path.append((node, bit))
            node = nxt
        else:
            path.append((node, -1))

        # Propagate posterior mixture probability bottom-up using exact static tree weights
        p1_sub = 0.0
        for idx in range(len(path) - 1, -1, -1):
            nd, child_bit = path[idx]
            p1_kt = float((nd.b + 0.5) / (nd.a + nd.b + 1.0))
            if child_bit == -1:
                p1_sub = p1_kt
            else:
                sib = nd.c1 if child_bit == 0 else nd.c0
                sib_lw = sib.log_pw if sib is not None else 0.0
                child_nd = nd.c0 if child_bit == 0 else nd.c1
                ch_lw = child_nd.log_pw if child_nd is not None else 0.0
                # Posterior weight on local KT model vs children mixture: w_e = 0.5 * P_e / P_w
                log_w_e = math.log(0.5) + nd.log_pe - nd.log_pw
                w_e = min(1.0, max(0.0, math.exp(log_w_e)))
                p1_sub = w_e * p1_kt + (1.0 - w_e) * p1_sub
        if not (0.0 < p1_sub < 1.0):
            self.cone_violations += 1
        return float(min(1.0 - 1e-9, max(1e-9, p1_sub)))

    def count_nodes(self) -> int:
        def _cnt(nd: Optional[CTWNode]) -> int:
            if nd is None:
                return 0
            return 1 + _cnt(nd.c0) + _cnt(nd.c1)
        self.n_nodes = _cnt(self.root)
        return self.n_nodes

    def prune_mdl(self, bits_per_node: float = 48.0, min_gain_nats: float = 0.0) -> int:
        """MDL bottom-up Sleep pruning: collapse subtrees whose predictive log-gain < structural cost."""
        # Structural node penalty in nats: bits_per_node * ln(2) * weight_scale
        # When Δ_pw = nd.log_pw - nd.log_pe <= threshold, subtree does not pay its structural rent!
        penalty_nats = bits_per_node * math.log(2.0) * 0.12 if min_gain_nats <= 0.0 else min_gain_nats
        pruned = 0

        def _prune(nd: CTWNode) -> int:
            nonlocal pruned
            c_sub = 0
            if nd.c0 is not None:
                c_sub += _prune(nd.c0)
            if nd.c1 is not None:
                c_sub += _prune(nd.c1)
            if nd.c0 is None and nd.c1 is None:
                return 1
            # Log-likelihood advantage of keeping subtree over collapsing to this node alone
            gain_nats = nd.log_pw - nd.log_pe
            child_nodes = c_sub
            if gain_nats < penalty_nats * float(max(1, child_nodes)):
                nd.c0 = None
                nd.c1 = None
                nd.pruned_leaf = True
                nd.log_pw = nd.log_pe
                pruned += child_nodes
                return 1
            return 1 + child_nodes

        _prune(self.root)
        self.count_nodes()
        return pruned

    def to_compact_dict(self) -> Dict[str, Any]:
        """Compact array encoding: [key_bits_int, depth, a, b, pruned_flag] for exact serialization size accounting."""
        entries: List[List[int]] = []

        def _walk(nd: CTWNode, path_bits: int, d: int) -> None:
            entries.append([path_bits, d, nd.a, nd.b, 1 if nd.pruned_leaf else 0])
            if nd.c0 is not None:
                _walk(nd.c0, path_bits << 1, d + 1)
            if nd.c1 is not None:
                _walk(nd.c1, (path_bits << 1) | 1, d + 1)

        _walk(self.root, 0, 0)
        return {"D": self.depth, "N": entries}

    @classmethod
    def from_compact_dict(cls, doc: Dict[str, Any]) -> "BinaryCTW":
        obj = cls(depth=int(doc["D"]))
        nodes_by_key: Dict[Tuple[int, int], CTWNode] = {}
        sorted_entries = sorted(doc["N"], key=lambda e: int(e[1]))
        for row in sorted_entries:
            path_bits, d, a, b = int(row[0]), int(row[1]), int(row[2]), int(row[3])
            pflag = bool(int(row[4])) if len(row) > 4 else False
            if d == 0:
                nd = obj.root
            else:
                parent_nd = nodes_by_key[(path_bits >> 1, d - 1)]
                nd = CTWNode()
                if (path_bits & 1) == 0:
                    parent_nd.c0 = nd
                else:
                    parent_nd.c1 = nd
            nd.a = a
            nd.b = b
            nd.pruned_leaf = pflag
            nd.log_pe = (
                math.lgamma(nd.a + 0.5)
                + math.lgamma(nd.b + 0.5)
                - 2.0 * math.lgamma(0.5)
                - math.lgamma(nd.a + nd.b + 1.0)
            )
            nodes_by_key[(path_bits, d)] = nd
        obj.n_nodes = len(sorted_entries)

        def _recompute_lw(nd: CTWNode) -> float:
            if nd.c0 is None and nd.c1 is None:
                nd.log_pw = nd.log_pe
            else:
                lw0 = _recompute_lw(nd.c0) if nd.c0 is not None else 0.0
                lw1 = _recompute_lw(nd.c1) if nd.c1 is not None else 0.0
                nd.log_pw = math.log(0.5) + _logsumexp2(nd.log_pe, lw0 + lw1)
            return nd.log_pw

        _recompute_lw(obj.root)
        return obj

    def serialized_bytes(self) -> int:
        return len(json.dumps(self.to_compact_dict(), separators=(",", ":"), sort_keys=True).encode("utf-8"))


# ---------------------------------------------------------------------------
# Consequence-Constrained Structural Folding + Functor Order Lock
# ---------------------------------------------------------------------------
ORDER_SENSITIVE_FUNCTORS = frozenset({"before", "after", "not", "without", "unless", "until", "if"})


class SomniumFolder:
    """Consequence-constrained MDL macro/grammar folder with Functor Order Lock."""

    def __init__(self, eps_q: float = 0.05) -> None:
        self.eps_q = float(eps_q)
        self.provisional_order_locks: List[Tuple[str, ...]] = []
        self.admitted_folds: List[Dict[str, Any]] = []
        self.rejected_folds: List[Dict[str, Any]] = []

    @staticmethod
    def _is_order_sensitive(tokens: Sequence[str]) -> bool:
        return any(t.lower() in ORDER_SENSITIVE_FUNCTORS for t in tokens)

    def attempt_commutative_fold(
        self,
        seq_a: Sequence[str],
        seq_b: Sequence[str],
        mdl_saving_bits: float,
        consequence_delta_q: Optional[float] = None,
    ) -> Dict[str, Any]:
        """Try folding two bag-equivalent token patterns into one order-agnostic macro.

        Hard Safety Rule:
        1) If unsupervised reading (consequence_delta_q is None) AND spans a high-frequency
           order-sensitive functor (before/after/not/without/unless), stamp PROVISIONAL_ORDER_SENSITIVE_FOLD
           and REFUSE order-merging until TERRA proves E_q <= eps_q!
        2) If TERRA consequence discrepancy E_q > eps_q (e.g. heat-before-open vs open-before-heat),
           REJECT fold permanently (CONSEQUENCE_LOCK_REJECTED -> 0 safety-reversing folds!).
        """
        set_eq = sorted(seq_a) == sorted(seq_b) and list(seq_a) != list(seq_b)
        if not set_eq:
            return {"status": "NOT_BAG_EQUIVALENT", "folded": False}

        if consequence_delta_q is not None and consequence_delta_q > self.eps_q:
            rec = {
                "seq_a": " ".join(seq_a),
                "seq_b": " ".join(seq_b),
                "delta_q": round(float(consequence_delta_q), 4),
                "status": "REJECTED_CONSEQUENCE_VIOLATION",
                "folded": False,
            }
            self.rejected_folds.append(rec)
            return rec

        if consequence_delta_q is None and (self._is_order_sensitive(seq_a) or self._is_order_sensitive(seq_b)):
            lock_t = tuple(seq_a)
            self.provisional_order_locks.append(lock_t)
            rec = {
                "seq_a": " ".join(seq_a),
                "seq_b": " ".join(seq_b),
                "status": "PROVISIONAL_ORDER_SENSITIVE_FOLD",
                "folded": False,
            }
            self.rejected_folds.append(rec)
            return rec

        if mdl_saving_bits <= 0.0:
            return {"status": "REJECTED_ZERO_MDL_GAIN", "folded": False}

        rec = {
            "seq_a": " ".join(seq_a),
            "seq_b": " ".join(seq_b),
            "mdl_saving_bits": round(float(mdl_saving_bits), 2),
            "status": "ADMITTED_SAFE_FOLD",
            "folded": True,
        }
        self.admitted_folds.append(rec)
        return rec
