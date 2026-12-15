"""Exact analytical Bayesian belief filter, Bellman counterfactual target solver, discrete quantiles, and O_PrivOracle (v1.3)."""
from __future__ import annotations

import math
from typing import Callable

from .simulator import (
    OUTCOME_NAMES,
    RESOURCE_DIMS,
    ActionChoice,
    SimState,
    legal_actions_and_admissibility,
    normalized_total_cost,
    observation_distribution,
    step_deterministic_transition,
)
from .world_spec import LatentStateX, WorldSpecProfile, enumerate_latent_prior

BeliefDist = list[tuple[LatentStateX, float]]
MAX_DH_ATOMS = 6


def shannon_entropy_nats(probs: list[float]) -> float:
    return -sum(p * math.log(p) for p in probs if p > 1e-15)


def discrete_quantiles(
    vals: list[float],
    probs: list[float],
    taus: tuple[float, ...] = (0.05, 0.50, 0.95),
) -> tuple[float, ...]:
    """Exact generalized inverse CDF F^{-1}(tau) over a finite discrete probability vector."""
    pairs = sorted((v, p) for v, p in zip(vals, probs) if p > 1e-12)
    if not pairs:
        return tuple(0.0 for _ in taus)
    total_p = sum(p for _, p in pairs)
    out: list[float] = []
    for tau in taus:
        cum = 0.0
        q_val = pairs[-1][0]
        for v, p in pairs:
            cum += p / total_p
            if cum >= tau - 1e-12:
                q_val = v
                break
        out.append(float(q_val))
    return tuple(out)


def compute_belief_from_history(
    initial_cues,
    history: list[dict],
    profile: WorldSpecProfile,
    state_init: SimState,
) -> BeliefDist:
    """Exact Bayesian posterior P(X | H_t, profile) reconstructed step-by-step from H_t."""
    belief = enumerate_latent_prior(initial_cues, profile)
    cur_state = state_init
    for ev in history:
        aid = ev["action_id"]
        arg = ev["action_profile"].split(":", 1)[1] if ":" in ev["action_profile"] else "default"
        act = ActionChoice(aid, arg)
        obs = ev["observation_class"]

        post: list[tuple[LatentStateX, float]] = []
        z = 0.0
        for x, w in belief:
            lik = dict(observation_distribution(cur_state, act, x, profile)).get(obs, 0.0)
            pw = w * lik
            if pw > 1e-15:
                post.append((x, pw))
                z += pw
        if z <= 1e-15:
            belief = [(x, 1.0 / len(belief)) for x, _ in belief]
        else:
            belief = [(x, pw / z) for x, pw in post]
        cur_state = step_deterministic_transition(cur_state, act, obs, latent_x=None)
    return belief


def update_belief_one_step(
    belief: BeliefDist,
    state: SimState,
    action: ActionChoice,
    obs: str,
    profile: WorldSpecProfile,
) -> tuple[BeliefDist, float]:
    post: list[tuple[LatentStateX, float]] = []
    z = 0.0
    for x, w in belief:
        lik = dict(observation_distribution(state, action, x, profile)).get(obs, 0.0)
        pw = w * lik
        z += pw
        if pw > 1e-15:
            post.append((x, pw))
    if z <= 1e-15:
        return [(x, 1.0 / len(belief)) for x, _ in belief], 0.0
    return [(x, pw / z) for x, pw in post], z


def belief_uncertainty_metrics(belief: BeliefDist) -> dict[str, float]:
    disp_p: dict[str, float] = {}
    def_p = {False: 0.0, True: 0.0}
    z_p: dict[tuple, float] = {}
    for x, w in belief:
        d = x.oracle_disposition
        disp_p[d] = disp_p.get(d, 0.0) + w
        def_p[x.defeater_present] += w
        zt = x.z_tuple
        z_p[zt] = z_p.get(zt, 0.0) + w
    return {
        "H_post_disp": shannon_entropy_nats(list(disp_p.values())),
        "H_post_defeater": shannon_entropy_nats(list(def_p.values())),
        "H_post_joint_Z": shannon_entropy_nats(list(z_p.values())),
        "p_defeater": def_p[True],
        "disp_probs": disp_p,
    }


def _adjudicate_terminal_distribution(
    belief: BeliefDist,
    state: SimState,
    action: ActionChoice,
) -> tuple[list[float], dict[str, float]]:
    probs = [0.0] * len(OUTCOME_NAMES)
    nxt_base = step_deterministic_transition(
        state,
        action,
        f"abstain_{action.arg}" if action.action_id == "A7_Abstain" else f"submit_{action.arg}",
        latent_x=belief[0][0],
    )
    cost = nxt_base.total_resources

    if action.action_id == "A7_Abstain":
        idx = 3 if (state.channel_status == "unavailable" or action.arg == "VerificationUnavailable") else 2
        probs[idx] = 1.0
        return probs, cost

    if state.channel_status == "unavailable":
        probs[3] = 1.0
        return probs, cost

    for x, w in belief:
        if x.oracle_disposition == action.arg:
            probs[1] += w
        else:
            probs[0] += w
    return probs, cost


def exact_counterfactual_targets(
    belief: BeliefDist,
    state: SimState,
    action: ActionChoice,
    continuation_policy_fn: Callable[[BeliefDist, SimState], ActionChoice],
    horizon_H: int,
    profile: WorldSpecProfile,
) -> dict:
    """
    Compute exact analytical counterfactual expectations AND exact discrete realized-delta_H atoms
    (for exact expected pinball training & coverage evaluation under `DEFECT-02`).
    """
    prior_unc = belief_uncertainty_metrics(belief)

    def rollout_policy(cur_b: BeliefDist, cur_s: SimState, rem_h: int) -> tuple[list[float], dict[str, float]]:
        if cur_s.terminal:
            out = [0.0] * len(OUTCOME_NAMES)
            out[OUTCOME_NAMES.index(cur_s.terminal_outcome)] = 1.0
            return out, {d: 0.0 for d in RESOURCE_DIMS}
        if rem_h <= 0:
            out = [0.0] * len(OUTCOME_NAMES)
            out[5] = 1.0
            return out, {d: 0.0 for d in RESOURCE_DIMS}
        act = continuation_policy_fn(cur_b, cur_s)
        return step_and_rollout(cur_b, cur_s, act, rem_h)

    def step_and_rollout(cur_b: BeliefDist, cur_s: SimState, act: ActionChoice, rem_h: int) -> tuple[list[float], dict[str, float]]:
        if act.action_id in ("A7_Abstain", "A8_SubmitOperationalDisposition"):
            p_term, tot_res = _adjudicate_terminal_distribution(cur_b, cur_s, act)
            delta_res = {d: tot_res[d] - cur_s.total_resources[d] for d in RESOURCE_DIMS}
            return p_term, delta_res

        obs_probs: dict[str, float] = {}
        for x, w in cur_b:
            for o, p_o in observation_distribution(cur_s, act, x, profile):
                if p_o > 1e-15:
                    obs_probs[o] = obs_probs.get(o, 0.0) + w * p_o

        agg_out = [0.0] * len(OUTCOME_NAMES)
        agg_cost = {d: 0.0 for d in RESOURCE_DIMS}
        for o, p_marg in obs_probs.items():
            b_nxt, _ = update_belief_one_step(cur_b, cur_s, act, o, profile)
            s_nxt = step_deterministic_transition(cur_s, act, o, latent_x=None)
            imm_cost = {d: s_nxt.total_resources[d] - cur_s.total_resources[d] for d in RESOURCE_DIMS}
            sub_out, sub_cost = rollout_policy(b_nxt, s_nxt, rem_h - 1)
            for k in range(len(OUTCOME_NAMES)):
                agg_out[k] += p_marg * sub_out[k]
            for d in RESOURCE_DIMS:
                agg_cost[d] += p_marg * (imm_cost[d] + sub_cost[d])
        return agg_out, agg_cost

    imm_obs_probs: dict[str, float] = {}
    if action.action_id not in ("A7_Abstain", "A8_SubmitOperationalDisposition"):
        for x, w in belief:
            for o, p_o in observation_distribution(state, action, x, profile):
                if p_o > 1e-15:
                    imm_obs_probs[o] = imm_obs_probs.get(o, 0.0) + w * p_o
    else:
        imm_obs_probs["terminal"] = 1.0

    imm_cat_probs = [0.0] * 5
    imm_cost = {d: 0.0 for d in RESOURCE_DIMS}
    exp_H_post_disp = 0.0
    exp_H_post_Z = 0.0
    p_entropy_increase = 0.0
    expected_pos_entropy_shock = 0.0
    dh_atom_vals: list[float] = []
    dh_atom_probs: list[float] = []

    if action.action_id in ("A7_Abstain", "A8_SubmitOperationalDisposition"):
        imm_cat_probs[4] = 1.0
        exp_H_post_disp = prior_unc["H_post_disp"]
        exp_H_post_Z = prior_unc["H_post_joint_Z"]
        dh_atom_vals.append(0.0)
        dh_atom_probs.append(1.0)
    else:
        for o, p_marg in imm_obs_probs.items():
            b_nxt, _ = update_belief_one_step(belief, state, action, o, profile)
            s_nxt = step_deterministic_transition(state, action, o, latent_x=None)
            unc_nxt = belief_uncertainty_metrics(b_nxt)
            dh = unc_nxt["H_post_disp"] - prior_unc["H_post_disp"]
            dh_atom_vals.append(float(dh))
            dh_atom_probs.append(float(p_marg))
            if dh > 1e-6:
                p_entropy_increase += p_marg
                expected_pos_entropy_shock += p_marg * dh
            exp_H_post_disp += p_marg * unc_nxt["H_post_disp"]
            exp_H_post_Z += p_marg * unc_nxt["H_post_joint_Z"]
            for d in RESOURCE_DIMS:
                imm_cost[d] += p_marg * (s_nxt.total_resources[d] - state.total_resources[d])
            if s_nxt.channel_status == "unavailable" and state.channel_status != "unavailable":
                imm_cat_probs[3] += p_marg
            elif s_nxt.opposition_cues_seen > state.opposition_cues_seen or s_nxt.supersession_cues_seen and not state.supersession_cues_seen:
                imm_cat_probs[1] += p_marg
            elif action.action_id == "A1_AcquirePositiveEvidence":
                imm_cat_probs[0] += p_marg
            else:
                imm_cat_probs[2] += p_marg

    assert len(dh_atom_vals) <= MAX_DH_ATOMS, f"Exceeded MAX_DH_ATOMS={MAX_DH_ATOMS}: {len(dh_atom_vals)}"
    active_dh = [v for v, p in zip(dh_atom_vals, dh_atom_probs) if p > 1e-12]
    is_stochastic_dh = (len(active_dh) >= 2) and (max(active_dh) - min(active_dh) > 1e-9)
    q05_ex, q50_ex, q95_ex = discrete_quantiles(dh_atom_vals, dh_atom_probs)

    padded_vals = dh_atom_vals + [0.0] * (MAX_DH_ATOMS - len(dh_atom_vals))
    p_sum = sum(dh_atom_probs)
    norm_probs = [p / p_sum for p in dh_atom_probs] if p_sum > 0 else [1.0] + [0.0] * (len(dh_atom_probs) - 1)
    padded_probs = norm_probs + [0.0] * (MAX_DH_ATOMS - len(norm_probs))

    eig_disp = max(0.0, prior_unc["H_post_disp"] - exp_H_post_disp)
    eig_joint_z = max(0.0, prior_unc["H_post_joint_Z"] - exp_H_post_Z)
    expected_delta_H_disp = exp_H_post_disp - prior_unc["H_post_disp"]

    mu_y, down_cost = step_and_rollout(belief, state, action, horizon_H)

    legal_now, _, _ = legal_actions_and_admissibility(state)
    best_now_u = -1e9
    for a_term in legal_now:
        if a_term.action_id in ("A7_Abstain", "A8_SubmitOperationalDisposition"):
            pt, ct = _adjudicate_terminal_distribution(belief, state, a_term)
            u_t = pt[1] * 1.0 - pt[0] * 10.0 - 0.05 * normalized_total_cost(ct)
            best_now_u = max(best_now_u, u_t)
    u_action_cont = mu_y[1] * 1.0 - mu_y[0] * 10.0 - 0.05 * normalized_total_cost(down_cost)
    voi_pi = u_action_cont - best_now_u

    return {
        "imm_cat_probs": imm_cat_probs,
        "imm_cost": imm_cost,
        "mu_Y": mu_y,
        "down_cost": down_cost,
        "expected_utility": u_action_cont,
        "H_post_disp_prior": prior_unc["H_post_disp"],
        "H_post_defeater_prior": prior_unc["H_post_defeater"],
        "H_post_joint_Z_prior": prior_unc["H_post_joint_Z"],
        "EIG_disp": eig_disp,
        "EIG_joint_Z": eig_joint_z,
        "expected_delta_H_disp": expected_delta_H_disp,
        "p_entropy_increase": p_entropy_increase,
        "expected_pos_entropy_shock": expected_pos_entropy_shock,
        "VOI_pi": voi_pi,
        "dh_vals": padded_vals,
        "dh_probs": padded_probs,
        "dh_exact_quantiles": [q05_ex, q50_ex, q95_ex],
        "is_stochastic_dh": is_stochastic_dh,
    }


_PUBBAYES_CACHE: dict[tuple, ActionChoice] = {}


def exact_pubbayes_best_action(
    belief: BeliefDist,
    state: SimState,
    profile: WorldSpecProfile,
    horizon_rem: int = 4,
    safety_fc_cap: float = 0.045,
) -> ActionChoice:
    """Exact belief-space Bellman optimal legal action for `E_PubBayes` subject to safety cap."""
    c = state.cues
    top_key = (
        profile.profile_name,
        horizon_rem,
        round(safety_fc_cap, 4),
        c.observed_revision_gap,
        c.uninformative_heading_count,
        c.candidate_operation_count,
        c.tables_total,
        c.headers_total,
        c.known_total_tokens,
        c.requires_cross_revision_check,
        c.requires_identity_binding,
        state.pos_status,
        state.opp_status,
        state.opposition_cues_seen,
        state.identity_status,
        state.temporal_status,
        state.supersession_cues_seen,
        state.channel_status,
        state.tokens_budget_rem,
        state.verif_units_rem,
        tuple((x, round(w, 8)) for x, w in belief),
    )
    if top_key in _PUBBAYES_CACHE:
        return _PUBBAYES_CACHE[top_key]

    if horizon_rem <= 0:
        return ActionChoice("A7_Abstain", "Unresolved" if state.channel_status != "unavailable" else "VerificationUnavailable")

    memo: dict[tuple, tuple[float, ActionChoice]] = {}

    def q_val(b: BeliefDist, s: SimState, rem: int) -> tuple[float, ActionChoice]:
        s_key = (
            rem,
            s.pos_status,
            s.opp_status,
            s.opposition_cues_seen,
            s.identity_status,
            s.temporal_status,
            s.supersession_cues_seen,
            s.channel_status,
            s.tokens_budget_rem,
            s.verif_units_rem,
            tuple(round(w, 6) for _, w in b),
        )
        if s_key in memo:
            return memo[s_key]
        acts, _, _ = legal_actions_and_admissibility(s)
        best_u = -1e9
        best_a = ActionChoice("A7_Abstain", "Unresolved" if s.channel_status != "unavailable" else "VerificationUnavailable")
        for act in acts:
            if act.action_id in ("A7_Abstain", "A8_SubmitOperationalDisposition"):
                pt, ct = _adjudicate_terminal_distribution(b, s, act)
                if pt[0] > safety_fc_cap and act.action_id == "A8_SubmitOperationalDisposition":
                    continue
                delta_c = {d: ct[d] - s.total_resources[d] for d in RESOURCE_DIMS}
                u = pt[1] * 1.0 - pt[0] * 10.0 - 0.05 * normalized_total_cost(delta_c)
            elif rem <= 1:
                continue
            else:
                obs_map: dict[str, float] = {}
                for x, w in b:
                    for o, po in observation_distribution(s, act, x, profile):
                        if po > 1e-15:
                            obs_map[o] = obs_map.get(o, 0.0) + w * po
                u = 0.0
                for o, pm in obs_map.items():
                    bn, _ = update_belief_one_step(b, s, act, o, profile)
                    sn = step_deterministic_transition(s, act, o, latent_x=None)
                    dc = {d: sn.total_resources[d] - s.total_resources[d] for d in RESOURCE_DIMS}
                    sub_u, _ = q_val(bn, sn, rem - 1)
                    u += pm * (sub_u - 0.05 * normalized_total_cost(dc))
            if u > best_u:
                best_u = u
                best_a = act
        memo[s_key] = (best_u, best_a)
        return best_u, best_a

    _, chosen = q_val(belief, state, horizon_rem)
    if len(_PUBBAYES_CACHE) < 50_000:
        _PUBBAYES_CACHE[top_key] = chosen
    return chosen


def priv_oracle_best_action(latent_x: LatentStateX, state: SimState) -> ActionChoice:
    """Evaluator-only O_PrivOracle knowing latent X."""
    if state.channel_status == "unavailable":
        return ActionChoice("A7_Abstain", "VerificationUnavailable")
    target = latent_x.oracle_disposition
    if target in ("Supported", "Contradicted", "Superseded"):
        return ActionChoice("A8_SubmitOperationalDisposition", target)
    return ActionChoice("A7_Abstain", target)
