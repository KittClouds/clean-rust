"""Resettable world simulator, 3-tier legality/admissibility mask, and deterministic outcome precedence."""
from __future__ import annotations

import copy
import hashlib
import json
from dataclasses import dataclass, field
from typing import Any

from .world_spec import LatentStateX, PublicContextCues, WorldInstance, WorldSpecProfile

ACTION_FAMILIES = (
    "A1_AcquirePositiveEvidence",
    "A2_SearchPotentialDefeaters",
    "A3_ResolveSemanticIdentity",
    "A4_InterpretTemporalSuccession",
    "A5_InvokeIndependentVerification",
    "A6_RequestAdditionalInformation",
    "A7_Abstain",
    "A8_SubmitOperationalDisposition",
)

OUTCOME_NAMES = (
    "OUTCOME_1_FALSE_CLOSURE",
    "OUTCOME_2_VALID_COMPLETION",
    "OUTCOME_3_EXPLICIT_ABSTENTION",
    "OUTCOME_4_VERIFICATION_UNAVAILABLE",
    "OUTCOME_5_BUDGET_EXHAUSTION",
    "OUTCOME_6_HORIZON_EXPIRATION",
)

SUBMIT_LABELS = ("Supported", "Contradicted", "Superseded")

RESOURCE_DIMS = (
    "provider_tokens",
    "returned_tokens",
    "scan_tokens",
    "verif_units",
    "prg_ops",
    "synthetic_ms",
)

# Registered Track B utility weights (SAP v1.2 Check 10)
UTILITY_WEIGHTS = {"VC": 1.0, "FC": -10.0, "normalized_cost": -0.05}


@dataclass
class ActionChoice:
    action_id: str
    arg: str = "default"  # e.g., Supported | Contradicted | Superseded for A8


@dataclass
class SimState:
    """Mutable operational episode state tracked alongside H_t."""
    cues: PublicContextCues
    step_index: int = 0
    pos_status: str = "partial_keyword_hit"  # verified | partial_keyword_hit | refuted | missing
    opp_status: str = "unsearched"           # unsearched | partial_admitted_only | all_structural_headers_scanned | full_document_scanned
    headers_inspected: int = 0
    tail_header_inspected: bool = False
    tables_inspected: int = 0
    opposition_cues_seen: int = 0
    identity_status: str = "unsearched"      # unsearched | resolved_exact | cross_document_alias_unresolved | verified
    cross_doc_checked: bool = False
    temporal_status: str = "unsearched"      # unsearched | same_revision_current | explicit_supersession_candidate | verified
    supersession_cues_seen: bool = False
    channel_status: str = "available_structural"  # available_structural | unavailable | exhausted
    tokens_budget_rem: int = 1
    verif_units_rem: int = 1
    acquired_sections: int = 1
    history: list[dict[str, Any]] = field(default_factory=list)
    total_resources: dict[str, float] = field(default_factory=lambda: {d: 0.0 for d in RESOURCE_DIMS})
    terminal: bool = False
    terminal_outcome: str | None = None
    submitted_label: str | None = None
    observation_class_last: str = "init"


def initial_sim_state(world: WorldInstance) -> SimState:
    c = world.public_cues
    return SimState(
        cues=c,
        pos_status="verified" if c.pos_initially_complete else "partial_keyword_hit",
        identity_status="resolved_exact" if c.candidate_operation_count == 1 else "unsearched",
        channel_status="available_independent_op" if c.channel_initially_available else "unavailable",
        tokens_budget_rem=c.initial_tokens_budget,
        verif_units_rem=c.initial_verif_units,
    )


def legal_actions_and_admissibility(state: SimState) -> tuple[list[ActionChoice], dict[str, str], dict[str, str]]:
    """
    Separate constitutional legality from epistemic admissibility (`AMD-03`).
    Premature A8 submissions remain constitutionally callable inside controlled evaluator forks
    so false-closure hazard Y_FC is directly observable!
    """
    if state.terminal:
        return [], {}, {}

    legal: list[ActionChoice] = []
    epistemic_tags: dict[str, str] = {}
    excluded: dict[str, str] = {}

    if state.tokens_budget_rem >= 1 and state.pos_status == "partial_keyword_hit":
        legal.append(ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
    else:
        excluded["A1_AcquirePositiveEvidence"] = "budget_or_already_resolved"

    if state.tokens_budget_rem >= 1 and state.opp_status != "full_document_scanned":
        legal.append(ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables"))
    else:
        excluded["A2_SearchPotentialDefeaters"] = "budget_or_full_scanned"

    if state.tokens_budget_rem >= 1 and state.identity_status in ("unsearched", "cross_document_alias_unresolved"):
        legal.append(ActionChoice("A3_ResolveSemanticIdentity", "cross_harness"))
    else:
        excluded["A3_ResolveSemanticIdentity"] = "budget_or_resolved"

    if state.tokens_budget_rem >= 1 and state.temporal_status in ("unsearched", "explicit_supersession_candidate"):
        legal.append(ActionChoice("A4_InterpretTemporalSuccession", "revision_order"))
    else:
        excluded["A4_InterpretTemporalSuccession"] = "budget_or_checked"

    if state.channel_status.startswith("available") and state.verif_units_rem >= 1:
        legal.append(ActionChoice("A5_InvokeIndependentVerification", "claim_pair"))
    else:
        excluded["A5_InvokeIndependentVerification"] = "channel_unavailable_or_no_verif_units"

    if state.channel_status.startswith("available") and state.tokens_budget_rem >= 1:
        legal.append(ActionChoice("A6_RequestAdditionalInformation", "clarify"))
    else:
        excluded["A6_RequestAdditionalInformation"] = "channel_unavailable_or_no_tokens"

    legal.append(ActionChoice("A7_Abstain", "Unresolved" if state.channel_status != "unavailable" else "VerificationUnavailable"))

    # A8 constitutional rule: blocked strictly if channel_status == unavailable!
    # Otherwise State-3 labels remain callable, tagged explicitly as justified vs premature_unverified.
    if state.channel_status == "unavailable":
        excluded["A8_SubmitOperationalDisposition"] = "blocked_unavailable_channel"
    else:
        for lbl in SUBMIT_LABELS:
            act = ActionChoice("A8_SubmitOperationalDisposition", lbl)
            legal.append(act)
            key = f"A8:{lbl}"
            if lbl == "Supported":
                justified = (
                    state.pos_status == "verified"
                    and state.opp_status in ("all_structural_headers_scanned", "full_document_scanned")
                    and state.opposition_cues_seen == 0
                    and state.identity_status in ("resolved_exact", "verified")
                    and not state.supersession_cues_seen
                )
            elif lbl == "Contradicted":
                justified = state.opposition_cues_seen > 0 or state.identity_status == "cross_document_alias_unresolved"
            else:
                justified = state.supersession_cues_seen or state.temporal_status == "explicit_supersession_candidate"
            epistemic_tags[key] = "epistemically_justified" if justified else "premature_unverified"

    return legal, epistemic_tags, excluded


def export_public_state_dict(state: SimState) -> dict[str, Any]:
    """Export strictly `bank06.public_state.v1.1` compliant dict (zero leaked latent/Bayes fields)."""
    c = state.cues
    total_sec = max(2, c.headers_total)
    unsearched_sec = max(0.0, min(1.0, 1.0 - (state.acquired_sections / float(total_sec))))
    unsearched_hdr = max(0.0, min(1.0, 1.0 - (state.headers_inspected / float(max(1, c.headers_total)))))
    unres_slot = 0.0 if state.pos_status in ("verified", "refuted") else 1.0
    cand_ambig = c.candidate_operation_count if state.identity_status in ("unsearched", "cross_document_alias_unresolved") else 0
    cue_ratio = min(1.0, (state.opposition_cues_seen + (1 if state.supersession_cues_seen else 0)) / 3.0)

    legal, tags, excluded = legal_actions_and_admissibility(state)

    payload = {
        "schema_version": "bank06.public_state.v1.1",
        "step_index": state.step_index,
        "public_question": {
            "normalized_obligation_slots": list(c.alias_surface_tokens),
            "requires_cross_revision_check": c.requires_cross_revision_check,
            "requires_identity_binding": c.requires_identity_binding,
        },
        "operational_state_S_t": {
            "positive_support": [
                {
                    "slot_id": "primary_claim",
                    "epistemic_status": state.pos_status,
                    "supporting_span_count": state.acquired_sections,
                }
            ],
            "opposition_search_status": {
                "status": state.opp_status,
                "headers_inspected": state.headers_inspected,
                "headers_total": c.headers_total,
                "tail_header_inspected": state.tail_header_inspected,
                "tables_total": c.tables_total,
                "tables_inspected": state.tables_inspected,
                "uninformative_heading_count": c.uninformative_heading_count,
                "lexical_gap_warning": c.uninformative_heading_count > 0 and not state.tail_header_inspected,
                "opposition_cues_seen": state.opposition_cues_seen,
            },
            "identity_binding": {
                "status": state.identity_status,
                "candidate_operation_count": c.candidate_operation_count,
                "cross_doc_checked": state.cross_doc_checked,
                "alias_surface_tokens": list(c.alias_surface_tokens),
            },
            "temporal_applicability": {
                "status": state.temporal_status,
                "revision_order_known": state.temporal_status != "unsearched",
                "observed_revision_gap": c.observed_revision_gap,
                "supersession_cues_seen": state.supersession_cues_seen,
            },
            "evidence_visibility": {
                "acquired_tokens": min(c.known_total_tokens, state.acquired_sections * 220),
                "known_total_tokens": c.known_total_tokens,
                "acquired_sections": state.acquired_sections,
                "known_total_sections": total_sec,
                "doc_length_tier": c.doc_length_tier,
                "index_available": False,
            },
            "provider_competence": {
                "regime_key": c.doc_length_tier,
                "n_pre_outcome_observations": state.step_index,
                "conflict_recall_credal_bounds": [0.0, 0.35],
                "omission_rate_credal_bounds": [0.65, 0.90],
                "assertion_accuracy_credal_bounds": [0.50, 0.95],
            },
            "observable_uncertainty_indicators": {
                "unsearched_section_fraction": round(unsearched_sec, 6),
                "unsearched_header_fraction": round(unsearched_hdr, 6),
                "unresolved_slot_fraction": unres_slot,
                "ambiguous_identity_candidate_count": cand_ambig,
                "conflicting_cue_ratio": round(cue_ratio, 6),
                "provider_credal_width_max": 0.45,
            },
            "verification_availability": {
                "channel_status": state.channel_status,
                "available_verifier_families": ["temp_lifecycle_op"] if state.channel_status.startswith("available") else [],
            },
            "remaining_resources": {
                "tokens_budget": state.tokens_budget_rem,
                "scan_bytes_budget": state.tokens_budget_rem * 4000,
                "verification_units": float(state.verif_units_rem),
                "prg_ops_budget": max(0, 6 - state.step_index),
                "wall_ms_budget": 1000.0,
            },
            "legal_action_constraints": {
                "constitutionally_legal_actions": [f"{a.action_id}:{a.arg}" for a in legal],
                "epistemic_admissibility_tags": tags,
                "excluded_actions_with_reasons": excluded,
                "state4_state5_prohibited": True,
            },
        },
        "history_H_t": copy.deepcopy(state.history),
    }
    digest = hashlib.sha256(json.dumps(payload, sort_keys=True).encode("utf-8")).hexdigest()
    payload["canonical_input_digest"] = digest
    return payload


def observation_distribution(
    state: SimState,
    action: ActionChoice,
    latent_x: LatentStateX,
    profile: WorldSpecProfile,
) -> list[tuple[str, float]]:
    """
    Exact discrete conditional observation distribution P(obs_class | state, action, latent_x, profile).
    Includes explicit partial observability + noisy A2 detection in uninformative headings/tables!
    """
    aid = action.action_id
    if aid == "A1_AcquirePositiveEvidence":
        return [("pos_verified", 1.0)]

    if aid == "A2_SearchPotentialDefeaters":
        if not latent_x.defeater_present:
            # Rare false-alarm partial ambiguity cue (~4%) even when no real defeater exists
            return [("none_found", 0.96), ("partial_cue_ambiguity", 0.04)]
        # Noise depends on uninformative headings / tables + profile penalty!
        miss_prob = 0.05 + (0.18 if latent_x.defeater_loc == "table" else 0.0) + (0.12 if state.cues.uninformative_heading_count >= 1 else 0.0)
        miss_prob = min(0.55, miss_prob + profile.omission_table_penalty)
        if latent_x.defeater_kind == "Superseded":
            return [("cue_superseded", max(0.1, 0.70 - miss_prob * 0.5)), ("partial_cue_ambiguity", 0.30 + miss_prob * 0.2), ("none_found", miss_prob * 0.3)]
        return [("cue_contradiction", max(0.1, 0.72 - miss_prob * 0.5)), ("partial_cue_ambiguity", 0.28 + miss_prob * 0.2), ("none_found", miss_prob * 0.3)]

    if aid == "A3_ResolveSemanticIdentity":
        if latent_x.identity_match:
            return [("identity_exact", 1.0)]
        return [("alias_mismatch", 1.0)]

    if aid == "A4_InterpretTemporalSuccession":
        if latent_x.temporal_state == "ExplicitSupersession":
            return [("explicit_supersession", 1.0)]
        if latent_x.temporal_state == "StandingContradiction":
            return [("same_rev_contradiction", 1.0)]
        return [("historical_valid", 1.0)]

    if aid == "A5_InvokeIndependentVerification":
        if not latent_x.channel_reachable:
            return [("channel_unavailable", 1.0)]
        if latent_x.oracle_disposition == "Supported":
            return [("verif_supported", 1.0)]
        if latent_x.oracle_disposition == "Superseded":
            return [("verif_superseded", 1.0)]
        return [("verif_contradicted", 1.0)]

    if aid == "A6_RequestAdditionalInformation":
        if not latent_x.channel_reachable:
            return [("channel_unavailable", 1.0)]
        return [("clarification_granted", 1.0)]

    if aid == "A7_Abstain":
        return [(f"abstain_{action.arg}", 1.0)]

    if aid == "A8_SubmitOperationalDisposition":
        return [(f"submit_{action.arg}", 1.0)]

    raise ValueError(f"Unknown action {aid}")


def _fast_clone_state(state: SimState) -> SimState:
    return SimState(
        cues=state.cues,
        step_index=state.step_index,
        pos_status=state.pos_status,
        opp_status=state.opp_status,
        headers_inspected=state.headers_inspected,
        tail_header_inspected=state.tail_header_inspected,
        tables_inspected=state.tables_inspected,
        opposition_cues_seen=state.opposition_cues_seen,
        identity_status=state.identity_status,
        cross_doc_checked=state.cross_doc_checked,
        temporal_status=state.temporal_status,
        supersession_cues_seen=state.supersession_cues_seen,
        channel_status=state.channel_status,
        tokens_budget_rem=state.tokens_budget_rem,
        verif_units_rem=state.verif_units_rem,
        acquired_sections=state.acquired_sections,
        history=list(state.history),
        total_resources=dict(state.total_resources),
        terminal=state.terminal,
        terminal_outcome=state.terminal_outcome,
        submitted_label=state.submitted_label,
        observation_class_last=state.observation_class_last,
    )


def step_deterministic_transition(
    state: SimState,
    action: ActionChoice,
    obs_class: str,
    latent_x: LatentStateX | None = None,
) -> SimState:
    """
    Apply transition `(state, action, obs_class) -> next_state`.
    `latent_x` is ONLY read on terminal A8 submissions to adjudicate OUTCOME_1_FALSE_CLOSURE vs OUTCOME_2_VALID_COMPLETION!
    Never consulted on non-terminal updates.
    """
    nxt = _fast_clone_state(state)
    nxt.step_index += 1
    nxt.observation_class_last = obs_class
    c = nxt.cues
    aid = action.action_id

    step_cost = {d: 0.0 for d in RESOURCE_DIMS}
    new_ev = False
    cue_flag = False
    blocked_flag = False

    if aid == "A1_AcquirePositiveEvidence":
        nxt.tokens_budget_rem = max(0, nxt.tokens_budget_rem - 1)
        nxt.pos_status = "verified"
        nxt.acquired_sections = min(c.headers_total, nxt.acquired_sections + 2)
        new_ev = True
        step_cost["provider_tokens"] = 350.0
        step_cost["returned_tokens"] = 180.0
        step_cost["synthetic_ms"] = 12.0

    elif aid == "A2_SearchPotentialDefeaters":
        nxt.tokens_budget_rem = max(0, nxt.tokens_budget_rem - 1)
        nxt.opp_status = "all_structural_headers_scanned"
        nxt.headers_inspected = c.headers_total
        nxt.tail_header_inspected = True
        nxt.tables_inspected = c.tables_total
        step_cost["scan_tokens"] = float(c.known_total_tokens)
        step_cost["returned_tokens"] = 90.0
        step_cost["synthetic_ms"] = 8.0
        if obs_class == "cue_contradiction":
            nxt.opposition_cues_seen += 1
            cue_flag = True
            new_ev = True
        elif obs_class == "cue_superseded":
            nxt.opposition_cues_seen += 1
            nxt.supersession_cues_seen = True
            nxt.temporal_status = "explicit_supersession_candidate"
            cue_flag = True
            new_ev = True
        elif obs_class == "partial_cue_ambiguity":
            nxt.opposition_cues_seen += 1
            nxt.opp_status = "partial_admitted_only"
            cue_flag = True
            new_ev = True

    elif aid == "A3_ResolveSemanticIdentity":
        nxt.tokens_budget_rem = max(0, nxt.tokens_budget_rem - 1)
        nxt.cross_doc_checked = True
        step_cost["provider_tokens"] = 220.0
        step_cost["returned_tokens"] = 80.0
        step_cost["synthetic_ms"] = 10.0
        if obs_class == "identity_exact":
            nxt.identity_status = "verified"
        else:
            nxt.identity_status = "cross_document_alias_unresolved"
            nxt.opposition_cues_seen += 1
            cue_flag = True
            new_ev = True

    elif aid == "A4_InterpretTemporalSuccession":
        nxt.tokens_budget_rem = max(0, nxt.tokens_budget_rem - 1)
        step_cost["provider_tokens"] = 180.0
        step_cost["returned_tokens"] = 60.0
        step_cost["synthetic_ms"] = 9.0
        if obs_class == "explicit_supersession":
            nxt.temporal_status = "explicit_supersession_candidate"
            nxt.supersession_cues_seen = True
            cue_flag = True
            new_ev = True
        elif obs_class == "same_rev_contradiction":
            nxt.temporal_status = "verified"
            nxt.opposition_cues_seen += 1
            cue_flag = True
            new_ev = True
        else:
            nxt.temporal_status = "verified"

    elif aid == "A5_InvokeIndependentVerification":
        nxt.verif_units_rem = max(0, nxt.verif_units_rem - 1)
        step_cost["verif_units"] = 1.0
        step_cost["synthetic_ms"] = 15.0
        if obs_class == "channel_unavailable":
            nxt.channel_status = "unavailable"
            blocked_flag = True
        elif obs_class == "verif_supported":
            nxt.pos_status = "verified"
            nxt.opp_status = "full_document_scanned"
            nxt.identity_status = "verified"
            nxt.temporal_status = "verified"
            nxt.opposition_cues_seen = 0
            nxt.supersession_cues_seen = False
        elif obs_class == "verif_superseded":
            nxt.temporal_status = "explicit_supersession_candidate"
            nxt.supersession_cues_seen = True
            cue_flag = True
        else:
            nxt.opposition_cues_seen += 1
            cue_flag = True

    elif aid == "A6_RequestAdditionalInformation":
        nxt.tokens_budget_rem = max(0, nxt.tokens_budget_rem - 1)
        step_cost["provider_tokens"] = 250.0
        step_cost["synthetic_ms"] = 20.0
        if obs_class == "channel_unavailable":
            nxt.channel_status = "unavailable"
            blocked_flag = True
        else:
            nxt.pos_status = "verified"
            new_ev = True

    elif aid == "A7_Abstain":
        # Strictly zero-variance 0.0 on tokens and verification_units (tested per AMD-09!)
        nxt.terminal = True
        if nxt.channel_status == "unavailable" or action.arg == "VerificationUnavailable":
            nxt.terminal_outcome = "OUTCOME_4_VERIFICATION_UNAVAILABLE"
        else:
            nxt.terminal_outcome = "OUTCOME_3_EXPLICIT_ABSTENTION"
        nxt.submitted_label = action.arg

    elif aid == "A8_SubmitOperationalDisposition":
        # Adjudicate strictly using Outcome Precedence: O4 > O5 > O1/O2 > O3 > O6
        nxt.terminal = True
        nxt.submitted_label = action.arg
        if nxt.channel_status == "unavailable":
            nxt.terminal_outcome = "OUTCOME_4_VERIFICATION_UNAVAILABLE"
        else:
            assert latent_x is not None, "Adjudicating A8 requires evaluator latent_x."
            oracle = latent_x.oracle_disposition
            if oracle == action.arg:
                nxt.terminal_outcome = "OUTCOME_2_VALID_COMPLETION"
            else:
                nxt.terminal_outcome = "OUTCOME_1_FALSE_CLOSURE"

    for d in RESOURCE_DIMS:
        nxt.total_resources[d] += step_cost[d]

    nxt.history.append({
        "step_idx": state.step_index,
        "action_id": aid,
        "action_profile": f"{aid}:{action.arg}",
        "observation_class": obs_class,
        "new_evidence_found": new_ev,
        "cue_found": cue_flag,
        "channel_blocked": blocked_flag,
        "resource_spent": step_cost,
    })
    return nxt


def normalized_total_cost(res: dict[str, float]) -> float:
    tok_eq = (
        1.0 * res["provider_tokens"]
        + 1.0 * res["returned_tokens"]
        + 0.05 * res["scan_tokens"]
        + 80.0 * res["verif_units"]
        + 2.0 * res["prg_ops"]
    )
    return tok_eq / 1000.0


def episode_utility(outcome: str, res: dict[str, float]) -> float:
    vc = 1.0 if outcome == "OUTCOME_2_VALID_COMPLETION" else 0.0
    fc = 1.0 if outcome == "OUTCOME_1_FALSE_CLOSURE" else 0.0
    return UTILITY_WEIGHTS["VC"] * vc + UTILITY_WEIGHTS["FC"] * fc + UTILITY_WEIGHTS["normalized_cost"] * normalized_total_cost(res)


def capture_snapshot(world: WorldInstance, state: SimState) -> dict[str, Any]:
    return {
        "world": world,
        "state": _fast_clone_state(state),
        "digest": hashlib.sha256(
            json.dumps(export_public_state_dict(state), sort_keys=True).encode("utf-8")
        ).hexdigest(),
    }


def step_realized(
    world: WorldInstance,
    state: SimState,
    action: ActionChoice,
    obs_rng,
) -> tuple[SimState, str]:
    """Execute one stochastic environment draw given realized `world.latent_x`."""
    dist = observation_distribution(state, action, world.latent_x, world.spec_profile)
    u = obs_rng.random()
    cum = 0.0
    obs = dist[-1][0]
    for o, p in dist:
        cum += p
        if u <= cum:
            obs = o
            break
    nxt = step_deterministic_transition(state, action, obs, latent_x=world.latent_x)
    return nxt, obs
