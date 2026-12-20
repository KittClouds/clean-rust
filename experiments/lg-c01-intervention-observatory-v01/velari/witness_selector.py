"""Shared Witness-Selection Abstraction across Evidence, Semantic Spectrometer, and Open Lexicon (Sec 7).

Maintains domain isolation (separate cost models & access constraints) while unifying:
- candidate_ids
- probes with explicit acquisition cost
- possible_outcomes(candidate, probe)
- relevant_task_consequence(candidate)
- provenance & applicability tags
- explicit UNRESOLVED disposition when task consequences remain > 1 (or 0 -> INADEQUATE).
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, Dict, Hashable, List, Optional, Sequence, Tuple

import numpy as np


@dataclass(frozen=True)
class WitnessProbe:
    probe_id: Any
    cost: float
    domain: str
    admissible: bool = True


@dataclass
class WitnessSelectionDecision:
    selected_probe: Optional[WitnessProbe]
    remaining_candidates: int
    distinct_consequences: int
    status: str  # RESOLVED_UNIQUE_CONSEQUENCE, AMBIGUOUS_UNRESOLVED, MODEL_INADEQUATE_EMPTY
    selector_mode: str


def select_witness_probe(
    candidates: Sequence[Any],
    available_probes: Sequence[WitnessProbe],
    outcome_fn: Callable[[Any, Any], Hashable],
    consequence_fn: Callable[[Any], Hashable],
    mode: str = "CONSEQUENCE_COST_NORMALIZED",
    rng: Optional[np.random.Generator] = None,
) -> WitnessSelectionDecision:
    """Compare candidate-count balanced vs consequence-aware vs cost-normalized witness selection."""
    n_c = len(candidates)
    if n_c == 0:
        return WitnessSelectionDecision(None, 0, 0, "MODEL_INADEQUATE_EMPTY", mode)

    consequences = {consequence_fn(c) for c in candidates}
    if len(consequences) == 1:
        return WitnessSelectionDecision(None, n_c, 1, "RESOLVED_UNIQUE_CONSEQUENCE", mode)

    admissible = [p for p in available_probes if p.admissible]
    if not admissible:
        return WitnessSelectionDecision(None, n_c, len(consequences), "AMBIGUOUS_UNRESOLVED", mode)

    if mode == "RANDOM_PROBE":
        pick = admissible[int(rng.integers(0, len(admissible)))] if rng is not None else admissible[0]
        return WitnessSelectionDecision(pick, n_c, len(consequences), "AMBIGUOUS_UNRESOLVED", mode)

    best_probe: Optional[WitnessProbe] = None
    best_score: Tuple[float, ...] = (-1e18, -1e18, -1e18)

    for pr in admissible:
        buckets: Dict[Hashable, List[Any]] = {}
        for c in candidates:
            buckets.setdefault(outcome_fn(c, pr.probe_id), []).append(c)

        if len(buckets) <= 1:
            continue  # Non-informative probe (provides 0 discrimination)

        sizes = [len(b) for b in buckets.values()]
        worst_cand = max(sizes)
        balance_cand = min(sizes) if len(sizes) > 1 else 0

        cons_per_bucket = [len({consequence_fn(c) for c in b}) for b in buckets.values()]
        worst_cons = max(cons_per_bucket)
        # Information gain proxy in distinct task consequences / candidate reduction normalized by probe cost
        cost_eff = max(1e-6, float(pr.cost))

        if mode == "CANDIDATE_COUNT_BALANCED":
            # Ignores probe cost and task-consequence equivalence; purely splits candidate counts
            sc = (float(-worst_cand), float(balance_cand), -cost_eff)
        elif mode == "CONSEQUENCE_AWARE_UNWEIGHTED":
            # Minimizes worst-case distinct consequences (ignoring probe cost differences!)
            sc = (float(-worst_cons), float(len(consequences) - worst_cons), float(balance_cand), -cost_eff)
        elif mode == "CONSEQUENCE_COST_NORMALIZED":
            # Utility per unit intervention/conversational/physical cost!
            cons_red = max(0.0, float(len(consequences) - worst_cons))
            cand_red = max(0.0, float(n_c - worst_cand))
            sc = (cons_red / cost_eff, cand_red / cost_eff, float(balance_cand) / cost_eff)
        else:
            raise ValueError(f"Unknown witness selector mode: {mode}")

        if sc > best_score:
            best_score = sc
            best_probe = pr

    return WitnessSelectionDecision(best_probe, n_c, len(consequences), "AMBIGUOUS_UNRESOLVED", mode)
