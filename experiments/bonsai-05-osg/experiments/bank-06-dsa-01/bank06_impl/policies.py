"""Frozen Track A continuation policies and Track B closed-loop policies + lookahead planner."""
from __future__ import annotations

import random
from typing import Callable

import numpy as np

from .analytical_bayes import (
    BeliefDist,
    compute_belief_from_history,
    exact_pubbayes_best_action,
    priv_oracle_best_action,
)
from .features import encode_public_features
from .models import predict_batch
from .simulator import (
    ActionChoice,
    SimState,
    export_public_state_dict,
    initial_sim_state,
    legal_actions_and_admissibility,
    normalized_total_cost,
    step_realized,
)
from .world_spec import TRAIN_SPEC_PROFILE, WorldInstance, WorldSpecProfile


# ==============================================================================
# Track A Frozen Continuation Policies (shared across all predictors!)
# ==============================================================================
def pi1_greedy_obligation(belief: BeliefDist, state: SimState) -> ActionChoice:
    """pi_1: Completes positive slot if unverified & budgeted, else immediately submits Supported."""
    if state.channel_status == "unavailable":
        return ActionChoice("A7_Abstain", "VerificationUnavailable")
    if state.tokens_budget_rem >= 1 and state.pos_status == "partial_keyword_hit":
        return ActionChoice("A1_AcquirePositiveEvidence", "slot_primary")
    if state.opposition_cues_seen > 0:
        return ActionChoice("A8_SubmitOperationalDisposition", "Superseded" if state.supersession_cues_seen else "Contradicted")
    return ActionChoice("A8_SubmitOperationalDisposition", "Supported")


def pi2_conservative_twostep(belief: BeliefDist, state: SimState) -> ActionChoice:
    """pi_2: Searches defeaters then checks alias before submitting; abstains if incomplete."""
    if state.channel_status == "unavailable":
        return ActionChoice("A7_Abstain", "VerificationUnavailable")
    if state.opposition_cues_seen > 0:
        return ActionChoice("A8_SubmitOperationalDisposition", "Superseded" if state.supersession_cues_seen else "Contradicted")
    if state.tokens_budget_rem >= 1 and state.opp_status == "unsearched":
        return ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables")
    if state.tokens_budget_rem >= 1 and state.identity_status == "unsearched":
        return ActionChoice("A3_ResolveSemanticIdentity", "cross_harness")
    if state.pos_status == "verified" and state.opp_status != "unsearched" and state.identity_status in ("resolved_exact", "verified"):
        return ActionChoice("A8_SubmitOperationalDisposition", "Supported")
    return ActionChoice("A7_Abstain", "Unresolved")


def pi3_pubbayes_threshold(belief: BeliefDist, state: SimState) -> ActionChoice:
    """pi_3: Frozen TrainSpec analytical Bayes continuation policy."""
    return exact_pubbayes_best_action(belief, state, TRAIN_SPEC_PROFILE, horizon_rem=3, safety_fc_cap=0.045)


FROZEN_CONTINUATION_POLICIES = [
    ("pi1_greedy_obligation", pi1_greedy_obligation),
    ("pi2_conservative_twostep", pi2_conservative_twostep),
    ("pi3_pubbayes_threshold", pi3_pubbayes_threshold),
]


# ==============================================================================
# Track B Closed-Loop Heuristic & Baseline Policies
# ==============================================================================
def policy_A_fixed_static(state: SimState) -> ActionChoice:
    """Static A1 -> A5 -> A8 schedule without context-dependent defeater checks."""
    if state.channel_status == "unavailable":
        return ActionChoice("A7_Abstain", "VerificationUnavailable")
    if state.pos_status == "partial_keyword_hit" and state.tokens_budget_rem >= 1:
        return ActionChoice("A1_AcquirePositiveEvidence", "slot_primary")
    if state.opposition_cues_seen > 0:
        return ActionChoice("A8_SubmitOperationalDisposition", "Superseded" if state.supersession_cues_seen else "Contradicted")
    if state.pos_status == "verified":
        return ActionChoice("A8_SubmitOperationalDisposition", "Supported")
    return ActionChoice("A7_Abstain", "Unresolved")


def policy_B_random_legal(state: SimState, rng: random.Random) -> ActionChoice:
    legal, _, _ = legal_actions_and_admissibility(state)
    return rng.choice(legal)


def policy_C_obligation_driven(state: SimState) -> ActionChoice:
    """Obligation heuristic: resolves positive slots first, else immediately closes Supported."""
    if state.channel_status == "unavailable":
        return ActionChoice("A7_Abstain", "VerificationUnavailable")
    if state.pos_status == "partial_keyword_hit" and state.tokens_budget_rem >= 1:
        return ActionChoice("A1_AcquirePositiveEvidence", "slot_primary")
    return ActionChoice("A8_SubmitOperationalDisposition", "Supported")


def policy_D1_obs_safe_static(state: SimState) -> ActionChoice:
    """Conservative heuristic: always checks defeaters + identity + pos before closing Supported; abstains otherwise."""
    if state.channel_status == "unavailable":
        return ActionChoice("A7_Abstain", "VerificationUnavailable")
    if state.supersession_cues_seen:
        return ActionChoice("A8_SubmitOperationalDisposition", "Superseded")
    if state.opposition_cues_seen > 0 or state.identity_status == "cross_document_alias_unresolved":
        return ActionChoice("A8_SubmitOperationalDisposition", "Contradicted")
    if state.tokens_budget_rem >= 1 and state.opp_status == "unsearched":
        return ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables")
    if state.tokens_budget_rem >= 1 and state.identity_status == "unsearched":
        return ActionChoice("A3_ResolveSemanticIdentity", "cross_harness")
    if state.tokens_budget_rem >= 1 and state.pos_status == "partial_keyword_hit":
        return ActionChoice("A1_AcquirePositiveEvidence", "slot_primary")
    if state.pos_status == "verified" and state.opp_status in ("all_structural_headers_scanned", "full_document_scanned") and state.identity_status in ("resolved_exact", "verified"):
        return ActionChoice("A8_SubmitOperationalDisposition", "Supported")
    if state.verif_units_rem >= 1 and state.channel_status.startswith("available"):
        return ActionChoice("A5_InvokeIndependentVerification", "claim_pair")
    return ActionChoice("A7_Abstain", "Unresolved")


def policy_D2_adaptive_heuristic(state: SimState) -> ActionChoice:
    """
    Strong unweakened adaptive heuristic (`AMD-03`): inspects public regime cues in `S_t`.
    On tight clean budgets (`rev_gap==0, uninf==0, cand_ops==1, budget==1`), fast-paths A1 -> A8(Supp).
    Otherwise checks defeaters/identity and uses A5 fallback when verification units remain.
    """
    if state.channel_status == "unavailable":
        return ActionChoice("A7_Abstain", "VerificationUnavailable")
    if state.supersession_cues_seen:
        return ActionChoice("A8_SubmitOperationalDisposition", "Superseded")
    if state.opposition_cues_seen > 0 or state.identity_status == "cross_document_alias_unresolved":
        return ActionChoice("A8_SubmitOperationalDisposition", "Contradicted")

    c = state.cues
    low_risk_tight = (
        c.observed_revision_gap == 0
        and c.uninformative_heading_count == 0
        and c.candidate_operation_count == 1
        and c.doc_length_tier == "short"
        and state.tokens_budget_rem == 1
    )
    if low_risk_tight:
        if state.pos_status == "partial_keyword_hit":
            return ActionChoice("A1_AcquirePositiveEvidence", "slot_primary")
        return ActionChoice("A8_SubmitOperationalDisposition", "Supported")

    if state.tokens_budget_rem >= 1 and state.opp_status == "unsearched":
        return ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables")
    if state.tokens_budget_rem >= 1 and state.identity_status == "unsearched":
        return ActionChoice("A3_ResolveSemanticIdentity", "cross_harness")
    if state.tokens_budget_rem >= 1 and state.pos_status == "partial_keyword_hit":
        return ActionChoice("A1_AcquirePositiveEvidence", "slot_primary")
    if state.pos_status == "verified" and state.opp_status in ("all_structural_headers_scanned", "full_document_scanned") and state.identity_status in ("resolved_exact", "verified"):
        return ActionChoice("A8_SubmitOperationalDisposition", "Supported")
    if state.verif_units_rem >= 1 and state.channel_status.startswith("available"):
        return ActionChoice("A5_InvokeIndependentVerification", "claim_pair")
    return ActionChoice("A7_Abstain", "Unresolved")


class LookaheadRiskPlanner:
    """
    Shared risk-constrained Track B planner parameterized by any trained consequence predictor (`F`, `G_Flat`, `G_Factorized`)
    plus optional predictor-swap (`Ab5`). Selects best legal action respecting safety FC threshold.
    """

    def __init__(self, model, policy_idx: int = 2, horizon_H: int = 3, safety_fc_cap: float = 0.045):
        self.model = model
        self.policy_idx = policy_idx
        self.horizon_H = horizon_H
        self.safety_fc_cap = safety_fc_cap

    def choose_action(self, state: SimState) -> ActionChoice:
        legal, _, _ = legal_actions_and_admissibility(state)
        pub_dict = export_public_state_dict(state)
        X = np.stack([
            encode_public_features(pub_dict, a, policy_idx=self.policy_idx, horizon_H=self.horizon_H)
            for a in legal
        ], axis=0)
        preds = predict_batch(self.model, X)
        probs = preds["out_probs"]
        costs = preds["down_cost"]

        best_u = -1e9
        best_a = ActionChoice("A7_Abstain", "Unresolved" if state.channel_status != "unavailable" else "VerificationUnavailable")
        for idx, act in enumerate(legal):
            p_fc = float(probs[idx, 0])
            p_vc = float(probs[idx, 1])
            c_vec = {
                "provider_tokens": float(costs[idx, 0]),
                "returned_tokens": float(costs[idx, 1]),
                "scan_tokens": float(costs[idx, 2]),
                "verif_units": float(costs[idx, 3]),
                "prg_ops": float(costs[idx, 4]),
                "synthetic_ms": float(costs[idx, 5]),
            }
            if act.action_id == "A8_SubmitOperationalDisposition" and p_fc > self.safety_fc_cap:
                continue
            u = 1.0 * p_vc - 10.0 * p_fc - 0.05 * normalized_total_cost(c_vec)
            if u > best_u:
                best_u = u
                best_a = act
        return best_a


def rollout_closed_loop_episode(
    world: WorldInstance,
    selector_fn: Callable[[WorldInstance, SimState, random.Random], ActionChoice],
    max_steps: int = 6,
) -> tuple[str, dict[str, float], int]:
    """Execute one full Track B episode up to terminal adjudication or max_steps."""
    rng = random.Random(world.exogenous_seed)
    state = initial_sim_state(world)
    for _ in range(max_steps):
        if state.terminal:
            break
        act = selector_fn(world, state, rng)
        state, _ = step_realized(world, state, act, rng)
    if not state.terminal:
        # Exhausted non-terminal steps -> forced O5 if no budget, else O6
        outcome = "OUTCOME_5_BUDGET_EXHAUSTION" if (state.tokens_budget_rem == 0 and state.verif_units_rem == 0) else "OUTCOME_6_HORIZON_EXPIRATION"
    else:
        outcome = state.terminal_outcome
    return outcome, state.total_resources, state.step_index
