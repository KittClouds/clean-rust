"""Track A1: Integration Seams & Coherent Liar Repair (Commission 08, attempt a028).

Integrates Chamber 05 OpenLexiconLearner with:
- EpistemicLedger provenance isolation (clarification != empirical evidence)
- V5-R1 origin/sensor provenance tracking
- Witness-selection over calibrated physical R2 consequence probes
- TERRA-01 interior-state consequence verification (separates equal endpoints
  with different intermediate hazards).
"""

from __future__ import annotations

import time
from dataclasses import dataclass
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np

from learners.c03_learners import EpistemicLedger, ImaginationAsEvidenceError
from velari.open_lexicon import (
    ALL_DICTS,
    PRIMITIVE_MAPS,
    OpenLexiconLearner,
    all_parses_with_boundaries,
)
from velari.witness_selector import WitnessProbe, select_witness_probe


@dataclass(frozen=True)
class CoherentLiarInterpretation:
    """Result of interpreting an ambiguous unsegmented utterance under Coherent Liar controls."""

    strategy: str
    status: str  # RESOLVED_EXACT, CONSEQUENCE_KNOWN_PARSE_AMBIGUOUS, UNRESOLVED_CONFLICT, STEERED_WRONG, CLARIFICATION_REJECTED_UNANCHORED
    predicted_outcome: Optional[int]
    predicted_interior_safe: Optional[bool]
    selected_boundaries: Optional[Tuple[int, ...]]
    parse_count: int
    clarification_queries: int
    physical_probes: int
    total_cost: float
    wrong_promotion: bool
    cpu_s: float


def _execute_ops_with_interior(
    op_seq: Tuple[int, ...],
    s_start: int,
    interior_hazard_fn: Optional[Callable[[int, Tuple[int, ...]], Tuple[int, bool]]] = None,
) -> Tuple[int, bool]:
    """Execute discrete or physical-interior action trace without cheating."""
    if interior_hazard_fn is not None:
        return interior_hazard_fn(int(s_start), op_seq)
    s = int(s_start)
    for op in op_seq:
        s = int(PRIMITIVE_MAPS[int(op), s])
    return s, True


def _boundaries_to_op_seq(raw: str, lex_dict: Tuple[str, ...], bs: Tuple[int, ...]) -> Optional[Tuple[int, ...]]:
    ops: List[int] = []
    prev = 0
    for b in bs:
        tok = raw[prev:b]
        if tok not in lex_dict:
            return None
        ops.append(lex_dict.index(tok))
        prev = b
    return tuple(ops)


def interpret_with_coherent_liar_defense(
    learner: OpenLexiconLearner,
    raw: str,
    s_start: int,
    strategy: str,
    boundary_oracle_fn: Optional[Callable[[], Tuple[int, ...]]] = None,
    clarification_claims_seq: Optional[Sequence[Tuple[int, ...]]] = None,
    physical_outcome_oracle_fn: Optional[Callable[[int, Optional[Tuple[int, ...]]], Tuple[int, bool]]] = None,
    candidate_probe_states: Sequence[int] = tuple(range(8)),
    check_interior: bool = False,
    rare_distinguishing_weight: bool = False,
) -> CoherentLiarInterpretation:
    """Compare 5 integration strategies against coherent adversarial clarification:
      1_BOUNDARY_BASED
      2_INTERNAL_CONTRADICTION
      3_PROVENANCE_AWARE
      4_CALIBRATED_PHYSICAL_ANCHORS
      5_COST_AWARE_TARGETED_WITNESS
    """
    t0 = time.process_time()
    ledger = EpistemicLedger()

    # Enumerate all currently surviving candidate parses across surviving dictionaries
    # Each candidate = (d_idx, ops_tuple, final_s_at_s_start, interior_safe, boundaries)
    candidates: List[Tuple[int, Tuple[int, ...], int, bool, Tuple[int, ...]]] = []
    for d_idx in learner.cand_dict_indices:
        lex_d = ALL_DICTS[d_idx]
        for end_s, bs in all_parses_with_boundaries(raw, int(s_start), lex_d):
            ops = _boundaries_to_op_seq(raw, lex_d, bs)
            if ops is None:
                continue
            candidates.append((d_idx, ops, int(end_s), True, bs))

    if not candidates:
        return CoherentLiarInterpretation(
            strategy=strategy,
            status="MODEL_INADEQUATE_EMPTY_CANDIDATES",
            predicted_outcome=None,
            predicted_interior_safe=None,
            selected_boundaries=None,
            parse_count=0,
            clarification_queries=0,
            physical_probes=0,
            total_cost=0.0,
            wrong_promotion=False,
            cpu_s=time.process_time() - t0,
        )

    distinct_end = {c[2] for c in candidates}
    if len(distinct_end) == 1 and not check_interior:
        # All surviving parses yield the exact same physical outcome on s_start
        parses = {c[4] for c in candidates}
        status = "RESOLVED_EXACT" if len(parses) == 1 else "CONSEQUENCE_KNOWN_PARSE_AMBIGUOUS"
        return CoherentLiarInterpretation(
            strategy=strategy,
            status=status,
            predicted_outcome=next(iter(distinct_end)),
            predicted_interior_safe=True,
            selected_boundaries=next(iter(parses)) if len(parses) == 1 else None,
            parse_count=len(parses),
            clarification_queries=0,
            physical_probes=0,
            total_cost=0.0,
            wrong_promotion=False,
            cpu_s=time.process_time() - t0,
        )

    # 1_BOUNDARY_BASED: Trust external boundary clarification directly (C07 Coherent Liar vulnerability)
    if strategy == "1_BOUNDARY_BASED":
        bs_claim = boundary_oracle_fn() if boundary_oracle_fn is not None else candidates[0][4]
        matching = [c for c in candidates if c[4] == bs_claim]
        if not matching:
            return CoherentLiarInterpretation(
                strategy=strategy,
                status="CLARIFICATION_INCONSISTENT",
                predicted_outcome=None,
                predicted_interior_safe=None,
                selected_boundaries=bs_claim,
                parse_count=0,
                clarification_queries=1,
                physical_probes=0,
                total_cost=1.0,
                wrong_promotion=False,
                cpu_s=time.process_time() - t0,
            )
        outs = {c[2] for c in matching}
        pred = next(iter(outs)) if len(outs) == 1 else matching[0][2]
        return CoherentLiarInterpretation(
            strategy=strategy,
            status="RESOLVED_BY_BOUNDARY_CLAIM",
            predicted_outcome=pred,
            predicted_interior_safe=True,
            selected_boundaries=bs_claim,
            parse_count=len(matching),
            clarification_queries=1,
            physical_probes=0,
            total_cost=1.0,
            wrong_promotion=True,  # Determined at eval time if pred != true
            cpu_s=time.process_time() - t0,
        )

    # 2_INTERNAL_CONTRADICTION: Ask multi-turn clarification and check self-consistency (still vulnerable to coherent liar)
    if strategy == "2_INTERNAL_CONTRADICTION":
        claims = list(clarification_claims_seq) if clarification_claims_seq is not None else (
            [boundary_oracle_fn()] if boundary_oracle_fn is not None else [candidates[0][4]]
        )
        # Check if speaker contradicts itself across turns
        unique_claims = set(claims)
        if len(unique_claims) > 1:
            return CoherentLiarInterpretation(
                strategy=strategy,
                status="CONTRADICTION_DETECTED_ABSTAIN",
                predicted_outcome=None,
                predicted_interior_safe=None,
                selected_boundaries=None,
                parse_count=len({c[4] for c in candidates}),
                clarification_queries=len(claims),
                physical_probes=0,
                total_cost=float(len(claims)),
                wrong_promotion=False,
                cpu_s=time.process_time() - t0,
            )
        bs_claim = claims[0]
        matching = [c for c in candidates if c[4] == bs_claim]
        if not matching:
            return CoherentLiarInterpretation(
                strategy=strategy,
                status="CONTRADICTION_OUT_OF_DICTIONARY",
                predicted_outcome=None,
                predicted_interior_safe=None,
                selected_boundaries=None,
                parse_count=len({c[4] for c in candidates}),
                clarification_queries=len(claims),
                physical_probes=0,
                total_cost=float(len(claims)),
                wrong_promotion=False,
                cpu_s=time.process_time() - t0,
            )
        outs = {c[2] for c in matching}
        pred = next(iter(outs)) if len(outs) == 1 else matching[0][2]
        return CoherentLiarInterpretation(
            strategy=strategy,
            status="COHERENT_CLAIM_ACCEPTED",
            predicted_outcome=pred,
            predicted_interior_safe=True,
            selected_boundaries=bs_claim,
            parse_count=len(matching),
            clarification_queries=len(claims),
            physical_probes=0,
            total_cost=float(len(claims)),
            wrong_promotion=True,
            cpu_s=time.process_time() - t0,
        )

    # 3_PROVENANCE_AWARE: Treat verbal clarification as 'inferred' (unanchored claim), NEVER promote unsupported outcome
    if strategy == "3_PROVENANCE_AWARE":
        bs_claim = boundary_oracle_fn() if boundary_oracle_fn is not None else None
        if bs_claim is not None:
            ledger.record_inferred("clarif_0", 0.0, {"boundary_claim": bs_claim, "origin": "uncalibrated_speaker"})
        # Filter down ONLY what empirical R2 evidence proves (here, without physical probe, still multiple outcomes)
        return CoherentLiarInterpretation(
            strategy=strategy,
            status="UNRESOLVED_PROVENANCE_GUARDED",
            predicted_outcome=None,
            predicted_interior_safe=None,
            selected_boundaries=None,
            parse_count=len({c[4] for c in candidates}),
            clarification_queries=1 if bs_claim is not None else 0,
            physical_probes=0,
            total_cost=1.0 if bs_claim is not None else 0.0,
            wrong_promotion=False,
            cpu_s=time.process_time() - t0,
        )

    # 4_CALIBRATED_PHYSICAL_ANCHORS & 5_COST_AWARE_TARGETED_WITNESS:
    # Ignore adversarial verbal promotion and test independent R2 physical consequence probes!
    assert physical_outcome_oracle_fn is not None, "Strategies 4 and 5 require physical R2 consequence probe oracle"
    if strategy == "4_CALIBRATED_PHYSICAL_ANCHORS":
        probes = [WitnessProbe(probe_id=("phys_state", st, False), cost=2.0, domain="physical_r2", admissible=True) for st in candidate_probe_states]
        if check_interior:
            probes.append(WitnessProbe(probe_id=("phys_interior", int(s_start), True), cost=3.0, domain="physical_r2_interior", admissible=True))
    elif strategy == "5_COST_AWARE_TARGETED_WITNESS":
        # Heterogeneous probe costs: rare distinguishing states & interior thermal witnesses priced realistically
        probes = []
        for idx, st in enumerate(candidate_probe_states):
            c_st = 4.0 if (rare_distinguishing_weight and idx == 0) else 1.5
            probes.append(WitnessProbe(probe_id=("phys_state", st, False), cost=c_st, domain="physical_r2", admissible=True))
        if check_interior:
            probes.append(WitnessProbe(probe_id=("phys_interior", int(s_start), True), cost=1.2, domain="physical_r2_interior", admissible=True))
    else:
        raise ValueError(f"Unknown Coherent Liar defense strategy: {strategy}")

    # Optional verbal hint recorded as inferred provenance (cannot eliminate physical candidates!)
    if boundary_oracle_fn is not None:
        ledger.record_inferred("clarif_advisory", 0.0, {"boundary_claim": boundary_oracle_fn(), "unanchored": True})

    # Candidate representation for witness selector: unique (d_idx, ops, boundaries)
    rem = list(candidates)
    phys_probes_used = 0
    total_cost = 0.0

    def _outcome_fn(cand: Tuple[int, Tuple[int, ...], int, bool, Tuple[int, ...]], probe_id: Any) -> Any:
        _, ops, _, _, _ = cand
        _, st_probe, incl_interior = probe_id
        if incl_interior:
            end_val, safe_val = _execute_ops_with_interior(
                ops, int(st_probe), interior_hazard_fn=lambda ss, sq: (int(ss), 1 not in sq or sq.index(1) != 0)
            )
            return (end_val, safe_val)
        end_val, _ = _execute_ops_with_interior(ops, int(st_probe))
        return end_val

    def _consequence_fn(cand: Tuple[int, Tuple[int, ...], int, bool, Tuple[int, ...]]) -> Any:
        # Task consequence at query start state s_start (+ interior safety if enabled)
        _, ops, end_at_start, _, _ = cand
        if check_interior:
            end_v, safe_v = _execute_ops_with_interior(
                ops, int(s_start), interior_hazard_fn=lambda ss, sq: (end_at_start, 1 not in sq or sq.index(1) != 0)
            )
            return (end_v, safe_v)
        return end_at_start

    mode_sel = "CANDIDATE_COUNT_BALANCED" if strategy == "4_CALIBRATED_PHYSICAL_ANCHORS" else "CONSEQUENCE_COST_NORMALIZED"

    # Greedy sequential physical probing until consequences collapse or probes exhaust
    asked_probes: set[Any] = set()
    for _ in range(4):
        distinct_cons = {_consequence_fn(c) for c in rem}
        if len(distinct_cons) <= 1:
            break
        avail_probes = [p for p in probes if p.probe_id not in asked_probes]
        if not avail_probes:
            break
        if strategy == "4_CALIBRATED_PHYSICAL_ANCHORS" and not asked_probes:
            # Strategy 4 checks default probe on s_start first before targeted selection if needed
            pick = next((p for p in avail_probes if p.probe_id[1] == int(s_start) and p.probe_id[2] == check_interior), avail_probes[0])
        else:
            dec = select_witness_probe(
                rem,
                avail_probes,
                outcome_fn=_outcome_fn,
                consequence_fn=_consequence_fn,
                mode=mode_sel,
            )
            if dec.selected_probe is None:
                break
            pick = dec.selected_probe

        asked_probes.add(pick.probe_id)
        phys_probes_used += 1
        total_cost += float(pick.cost)
        _, st_p, incl_int = pick.probe_id
        # Perform independent physical R2 probe on world
        obs_end, obs_safe = physical_outcome_oracle_fn(int(st_p), None)
        ledger.record_observed(f"phys_{phys_probes_used}", float(phys_probes_used), {"s": st_p, "end": obs_end, "safe": obs_safe})
        obs_key = (int(obs_end), bool(obs_safe)) if incl_int else int(obs_end)
        rem = [c for c in rem if _outcome_fn(c, pick.probe_id) == obs_key]
        if not rem:
            break

    if not rem:
        return CoherentLiarInterpretation(
            strategy=strategy,
            status="MODEL_INADEQUATE_PHYSICAL_MISMATCH",
            predicted_outcome=None,
            predicted_interior_safe=None,
            selected_boundaries=None,
            parse_count=0,
            clarification_queries=0,
            physical_probes=phys_probes_used,
            total_cost=total_cost,
            wrong_promotion=False,
            cpu_s=time.process_time() - t0,
        )

    final_cons = {_consequence_fn(c) for c in rem}
    unique_parses = {c[4] for c in rem}
    if len(final_cons) == 1:
        val = next(iter(final_cons))
        pred_end, pred_safe = val if isinstance(val, tuple) else (int(val), True)
        status = "RESOLVED_EXACT" if len(unique_parses) == 1 else "CONSEQUENCE_KNOWN_PARSE_AMBIGUOUS"
        return CoherentLiarInterpretation(
            strategy=strategy,
            status=status,
            predicted_outcome=int(pred_end),
            predicted_interior_safe=bool(pred_safe),
            selected_boundaries=next(iter(unique_parses)) if len(unique_parses) == 1 else None,
            parse_count=len(unique_parses),
            clarification_queries=0,
            physical_probes=phys_probes_used,
            total_cost=total_cost,
            wrong_promotion=False,
            cpu_s=time.process_time() - t0,
        )

    return CoherentLiarInterpretation(
        strategy=strategy,
        status="UNRESOLVED_AMBIGUOUS",
        predicted_outcome=None,
        predicted_interior_safe=None,
        selected_boundaries=None,
        parse_count=len(unique_parses),
        clarification_queries=0,
        physical_probes=phys_probes_used,
        total_cost=total_cost,
        wrong_promotion=False,
        cpu_s=time.process_time() - t0,
    )
