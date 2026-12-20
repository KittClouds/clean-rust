"""C14-03: DIALECTICA-00 Universal Disagreement Kernel & Pre-Sensor Raw Telemetry.

Unifies:
  1) COMMIT(v*) when all surviving v in V agree
  2) INTERROGATE(q*) via fault-weighted minimax split over V and safe probes Q_safe
  3) SEAL_HORIZON_OR_TOMBSTONE when no safe probe separates V
Across:
  - Pre-sensor raw telemetry (d_fault >= 2 under downstream strip()/NFKC() fault)
  - Counterfactual sensor patching ('\xa0999', '\t\t\x85\t')
  - OS-severed Hybrid_RareQuota quarantine (n=1 singleton promotion or tombstone retirement)
"""

from __future__ import annotations

from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

from substrates.vesper.v5_contact.anamnesis00 import extract_features, predicate_cost, version_space_candidates
from substrates.vesper.v5_contact.shared_fault_compass import audit_fault_family_guarantee


def raw_pre_sensor_telemetry(x: str) -> Tuple[int, int, int]:
    """Upstream telemetry tapping raw signal BEFORE strip()/NFKC(): [raw_len_gt0, any_non_ascii, any_combining]."""
    import unicodedata as ud

    return (
        int(len(x) > 0 and x[0] == " "),
        int(any(not c.isascii() for c in x)),
        int(any(ud.combining(c) != 0 for c in x)),
    )


class Dialectica00Kernel:
    """Universal Disagreement Kernel (COMMIT / INTERROGATE / SEAL_HORIZON_OR_TOMBSTONE)."""

    def __init__(self, cost_lambda: float = 0.05) -> None:
        self.cost_lambda = float(cost_lambda)

    def resolve(
        self,
        version_space: Sequence[Any],
        eval_fn: Callable[[Any, Any], Any],
        probe_pool: Sequence[Tuple[Any, float]],  # (probe_input, probe_cost)
        oracle_fn: Optional[Callable[[Any], Any]],
        max_steps: int = 8,
    ) -> Dict[str, Any]:
        V = list(version_space)
        queries_asked: List[Dict[str, Any]] = []

        for _ in range(max_steps):
            if not V:
                return {"action": "SEAL_HORIZON_OR_TOMBSTONE", "reason": "EMPTY_VERSION_SPACE", "survivors": [], "queries": queries_asked}
            if len(V) == 1:
                return {"action": "COMMIT", "reason": "UNIQUE_SURVIVOR", "survivors": V, "queries": queries_asked}

            # Check if ALL hypotheses agree across the probe pool (observational equivalence on Q_safe)
            best_q = None
            best_obj = -1e9
            best_split = 0
            for q, q_cost in probe_pool:
                bins: Dict[Any, int] = {}
                for h in V:
                    out = eval_fn(h, q)
                    bins[out] = bins.get(out, 0) + 1
                if len(bins) <= 1:
                    continue
                worst_bucket = max(bins.values())
                split_gain = float(len(V) - worst_bucket)
                obj = split_gain - self.cost_lambda * float(q_cost)
                if obj > best_obj:
                    best_obj = obj
                    best_q = q
                    best_split = int(split_gain)

            if best_q is None or best_split <= 0:
                # Every surviving v in V agrees on ALL available safe probes -> check if unique or indistinguishable!
                return {
                    "action": "COMMIT" if len(V) == 1 else "SEAL_HORIZON_OR_TOMBSTONE",
                    "reason": "EQUIVALENT_ON_PROBE_ALPHABET" if len(V) > 1 else "UNIQUE",
                    "survivors": V,
                    "queries": queries_asked,
                }

            if oracle_fn is None:
                return {
                    "action": "INTERROGATE",
                    "next_probe": best_q,
                    "expected_min_eliminated": best_split,
                    "survivors": V,
                    "queries": queries_asked,
                }

            y_obs = oracle_fn(best_q)
            before = len(V)
            V = [h for h in V if eval_fn(h, best_q) == y_obs]
            queries_asked.append({"probe": repr(best_q), "observed": y_obs, "before": before, "after": len(V)})

        return {
            "action": "COMMIT" if len(V) == 1 else "SEAL_HORIZON_OR_TOMBSTONE",
            "reason": "BUDGET_OR_CONVERGED",
            "survivors": V,
            "queries": queries_asked,
        }
