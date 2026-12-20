"""Exact coupled-factor, viability-quotient, and directed-cost probes."""
from __future__ import annotations

import heapq
from collections import defaultdict
from fractions import Fraction as F
from itertools import product


PHASE_NEXT = (1, 2, 2)
BASE_P = (
    (F(3, 4), F(2, 3), F(1, 2), F(2, 3)),
    (F(3, 5), F(3, 4), F(3, 4), F(3, 4)),
    (F(1, 2), F(3, 4), F(1, 2), F(3, 4)),
)
HAZARDS = tuple(product((0, 1, 2), repeat=4))
VIAB_STATES = tuple((phase, h) for phase in range(3) for h in HAZARDS)
FATAL = "FATAL"
T_LATENT = ((F(3, 4), F(1, 4)), (F(1, 4), F(3, 4)))
GROUPS_VIAB = ((0,), (1, 3), (2,))
U64_MAX = (1 << 64) - 1


def emission_success(z: int) -> F:
    return F(3, 4) if z == 1 else F(1, 4)


def emission_likelihood(observation: int, z: int) -> F:
    p = emission_success(z)
    return p if observation == 1 else 1 - p


def normalize(weights):
    total = sum(weights, F(0))
    if total == 0:
        raise ValueError("observation history has zero probability")
    return tuple(w / total for w in weights)


def latent_step(distribution):
    return tuple(sum(distribution[z] * T_LATENT[z][nxt] for z in (0, 1)) for nxt in (0, 1))


def latent_forward(observations, prior=(F(1, 2), F(1, 2))):
    """Posterior P(Z_t|H_<=t) after each emission; None means no observation."""
    dist = tuple(prior)
    posteriors = []
    for i, obs in enumerate(observations):
        if obs is not None:
            dist = normalize(tuple(dist[z] * emission_likelihood(obs, z) for z in (0, 1)))
        posteriors.append(dist)
        if i + 1 < len(observations):
            dist = latent_step(dist)
    return tuple(posteriors)


def component2_next_success(posterior_now) -> F:
    next_z = latent_step(posterior_now)
    return sum(next_z[z] * emission_success(z) for z in (0, 1))


def selective_retraction_replay(observations, retract_index):
    """Replay only the suffix from the removed observation's cold-H position."""
    changed = list(observations)
    changed[retract_index] = None
    prefix = (F(1, 2), F(1, 2))
    for i in range(retract_index):
        obs = observations[i]
        if obs is not None:
            prefix = normalize(tuple(prefix[z] * emission_likelihood(obs, z) for z in (0, 1)))
        prefix = latent_step(prefix)
    suffix = changed[retract_index:]
    return latent_forward(suffix, prefix)


def coupled_history_probe():
    concordance_order_1 = (1, 0)
    concordance_order_2 = (0, 1)
    p1 = latent_forward(concordance_order_1)[-1]
    p2 = latent_forward(concordance_order_2)[-1]
    marginal_counts_1 = (sum(y == 1 for y in concordance_order_1), sum(y == 0 for y in concordance_order_1))
    marginal_counts_2 = (sum(y == 1 for y in concordance_order_2), sum(y == 0 for y in concordance_order_2))
    q1, q2 = component2_next_success(p1), component2_next_success(p2)
    assert marginal_counts_1 == marginal_counts_2 == (1, 1)
    assert p1 == (F(9, 14), F(5, 14)) or p1 == (F(5, 14), F(9, 14))
    assert p2 == (F(5, 14), F(9, 14)) or p2 == (F(9, 14), F(5, 14))
    # The ordering above is explicit: [success, failure] leaves P(Z=1)=5/14.
    assert p1[1] == F(5, 14) and p2[1] == F(9, 14)
    assert (q1, q2) == (F(13, 28), F(15, 28))

    viability_threshold = F(1, 2)
    retraction_history = concordance_order_2
    before_posterior = latent_forward(retraction_history)[-1]
    before_q = component2_next_success(before_posterior)
    removed_index = 1
    selective_after = selective_retraction_replay(retraction_history, removed_index)[-1]
    cold_after = latent_forward((0, None))[-1]
    selective_q = component2_next_success(selective_after)
    cold_q = component2_next_success(cold_after)
    assert selective_after == cold_after
    assert selective_q == cold_q == F(15, 32)
    assert before_q == F(15, 28)
    return {
        "latent_model": {
            "initial_z": ["1/2", "1/2"],
            "transition": [["3/4", "1/4"], ["1/4", "3/4"]],
            "P_component_success_given_z0_z1": ["1/4", "3/4"],
        },
        "same_marginal_per_root_counts": {
            "history_success_failure": list(concordance_order_1),
            "history_failure_success": list(concordance_order_2),
            "component1_counts_both": {"successes": 1, "failures": 1, "beta_alpha": 2, "beta_beta": 2},
            "component2_counts_both": {"successes": 0, "failures": 0, "beta_alpha": 1, "beta_beta": 1},
        },
        "continuation_collision": {
            "posterior_z1_success_then_failure": str(p1[1]),
            "posterior_z1_failure_then_success": str(p2[1]),
            "next_component2_success_probability_first": str(q1),
            "next_component2_success_probability_second": str(q2),
            "per_root_alpha_beta_collision": True,
            "exact_coupled_continuation_collision": True,
        },
        "retraction": {
            "history_before": list(retraction_history),
            "retracted_index": removed_index,
            "predictive_before": str(before_q),
            "predictive_after_selective_cold_slice": str(selective_q),
            "predictive_after_full_cold_replay": str(cold_q),
            "posterior_residual": "0",
            "viability_threshold": str(viability_threshold),
            "viable_before": before_q >= viability_threshold,
            "viable_after": cold_q >= viability_threshold,
            "membership_flipped": (before_q >= viability_threshold) != (cold_q >= viability_threshold),
        },
    }


def latent_base_success(phase: int, component: int, z: int) -> F:
    base = BASE_P[phase][component]
    return base + F(1, 8) if z == 1 else base - F(1, 8)


def latent_state_kernel(state, action):
    phase, z, hazards = state
    if action is not None and hazards[action] == 0:
        raise ValueError("cannot spend resource on an unflagged component")
    next_phase = PHASE_NEXT[phase]
    settled = tuple(0 if i == action or h == 0 else (2 if h == 1 else 0) for i, h in enumerate(hazards))
    for i, h in enumerate(hazards):
        if i != action and h == 2:
            return {FATAL: F(1)}
    next_zs = tuple((nz, T_LATENT[z][nz]) for nz in (0, 1))
    if action is None:
        return {(next_phase, nz, settled): p for nz, p in next_zs if p}
    success = latent_base_success(phase, action, z)
    out = {FATAL: 1 - success}
    for nz, pz in next_zs:
        key = (next_phase, nz, settled)
        out[key] = out.get(key, F(0)) + success * pz
    return {k: v for k, v in out.items() if v}


def latent_actions(state):
    return (None,) + tuple(i for i, h in enumerate(state[2]) if h)


def grouped_hazard_key(hazards, groups):
    return tuple(tuple(sum(hazards[i] == level for i in group) for level in (0, 1, 2)) for group in groups)


def latent_key(state, groups=GROUPS_VIAB, keep_z=True):
    phase, z, hazards = state
    base = (phase, z) if keep_z else (phase,)
    return base + (grouped_hazard_key(hazards, groups),)


def latent_quotient_states(groups=GROUPS_VIAB, keep_z=True):
    states = tuple((p, z, h) for p in range(3) for z in range(2) for h in HAZARDS)
    return tuple(sorted({latent_key(s, groups, keep_z) for s in states}, key=repr))


def representative_latent(key, groups=GROUPS_VIAB, keep_z=True):
    if keep_z:
        phase, z, hist = key
    else:
        phase, hist = key
        z = 0
    hazards = [0] * 4
    for group, counts in zip(groups, hist):
        expanded = [level for level, count in enumerate(counts) for _ in range(count)]
        for component, level in zip(sorted(group), expanded):
            hazards[component] = level
    return phase, z, tuple(hazards)


def abstract_action_set(key, groups=GROUPS_VIAB, keep_z=True):
    hist = key[-1]
    actions = [None]
    for group_id, counts in enumerate(hist):
        for hazard in (1, 2):
            if counts[hazard]:
                actions.append((group_id, hazard))
    return tuple(actions)


def lift_group_action(state, action, groups=GROUPS_VIAB):
    if action is None:
        return None
    group_id, hazard = action
    return next(i for i in groups[group_id] if state[2][i] == hazard)


def map_latent_dist(dist, groups=GROUPS_VIAB, keep_z=True):
    mapped = defaultdict(F)
    for target, prob in dist.items():
        mapped[FATAL if target == FATAL else latent_key(target, groups, keep_z)] += prob
    return dict(mapped)


def coupled_quotient_probe():
    states = tuple((phase, z, h) for phase in range(3) for z in range(2) for h in HAZARDS)
    qstates = latent_quotient_states(GROUPS_VIAB, True)
    members = defaultdict(list)
    for state in states:
        members[latent_key(state, GROUPS_VIAB, True)].append(state)
    checks = 0
    for qstate, concrete in members.items():
        for action in abstract_action_set(qstate):
            reference = None
            for state in concrete:
                dist = map_latent_dist(latent_state_kernel(state, lift_group_action(state, action)), keep_z=True)
                if reference is None:
                    reference = dist
                elif reference != dist:
                    raise AssertionError(f"z-conditioned quotient failed: {qstate} {action}")
                checks += 1

    coarse_members = defaultdict(list)
    for state in states:
        coarse_members[latent_key(state, GROUPS_VIAB, False)].append(state)
    coarse_witness = None
    for qstate, concrete in coarse_members.items():
        for action in abstract_action_set(qstate, keep_z=False):
            mapped = [map_latent_dist(latent_state_kernel(s, lift_group_action(s, action)), keep_z=False) for s in concrete]
            if any(dist != mapped[0] for dist in mapped[1:]):
                coarse_witness = {"state": str(qstate), "action": str(action), "z_values": sorted({s[1] for s in concrete})}
                break
        if coarse_witness:
            break
    assert coarse_witness is not None
    return {
        "full_states_with_explicit_z": len(states),
        "z_conditioned_quotient_states": len(qstates),
        "per_z_slice_full_to_quotient": [243, 162],
        "same_z_transition_lumpability": True,
        "concrete_transition_checks": checks,
        "quotient_forgetting_z_lumpable": False,
        "first_z_blind_witness": coarse_witness,
    }


def radius_at_tick(committed_tick: int, now_tick: int, undo_cost: int, undo_window: int):
    deadline = U64_MAX if undo_window == U64_MAX or committed_tick > U64_MAX - undo_window else committed_tick + undo_window
    remaining = U64_MAX if deadline == U64_MAX else max(0, deadline - now_tick)
    return undo_cost, remaining


def metric_successor(state, action):
    phase, hazards = state
    if action is not None and hazards[action] == 0:
        return None
    for i, h in enumerate(hazards):
        if i != action and h == 2:
            return None
    settled = tuple(0 if i == action or h == 0 else 2 for i, h in enumerate(hazards))
    return PHASE_NEXT[phase], settled


def metric_actions(state):
    return (None,) + tuple(i for i, h in enumerate(state[1]) if h)


def full_weighted_graph(kappa, tau, now):
    graph = defaultdict(dict)
    for state in VIAB_STATES:
        for action in metric_actions(state):
            target = metric_successor(state, action)
            if target is None:
                continue
            graph[state][target] = min(graph[state].get(target, U64_MAX), 1)
            if action is not None:
                _, remaining = radius_at_tick(0, now, kappa[action], tau[action])
                if remaining > 0:
                    graph[target][state] = min(graph[target].get(state, U64_MAX), max(1, kappa[action]))
    return graph


def state_key(state, groups):
    phase, hazards = state
    return phase, grouped_hazard_key(hazards, groups)


def quotient_state_list(groups):
    return tuple(sorted({state_key(s, groups) for s in VIAB_STATES}, key=repr))


def representative_state(key, groups):
    phase, hist = key
    hazards = [0] * 4
    for group, counts in zip(groups, hist):
        expanded = [level for level, count in enumerate(counts) for _ in range(count)]
        for component, level in zip(sorted(group), expanded):
            hazards[component] = level
    return phase, tuple(hazards)


def quotient_state_actions(key, groups):
    hist = key[1]
    actions = [None]
    for gid, counts in enumerate(hist):
        for h in (1, 2):
            if counts[h]:
                actions.append((gid, h))
    return actions


def lift_metric_action(state, action, groups):
    if action is None:
        return None
    gid, h = action
    return next(i for i in groups[gid] if state[1][i] == h)


def quotient_weighted_graph(groups, kappa, tau, now):
    graph = defaultdict(dict)
    for qstate in quotient_state_list(groups):
        state = representative_state(qstate, groups)
        for action in quotient_state_actions(qstate, groups):
            component = lift_metric_action(state, action, groups)
            target = metric_successor(state, component)
            if target is None:
                continue
            qt = state_key(target, groups)
            graph[qstate][qt] = min(graph[qstate].get(qt, U64_MAX), 1)
            if component is not None:
                _, remaining = radius_at_tick(0, now, kappa[component], tau[component])
                if remaining > 0:
                    graph[qt][qstate] = min(graph[qt].get(qstate, U64_MAX), max(1, kappa[component]))
    return graph


def all_pairs_dijkstra(nodes, graph):
    output = {}
    for source in nodes:
        dist = {source: 0}
        queue = [(0, source)]
        while queue:
            distance, node = heapq.heappop(queue)
            if dist[node] != distance:
                continue
            for target, weight in graph.get(node, {}).items():
                candidate = distance + weight
                if candidate < dist.get(target, U64_MAX):
                    dist[target] = candidate
                    heapq.heappush(queue, (candidate, target))
        output[source] = dist
    return output


def metric_quotient_audit(groups, kappa, tau, now):
    full_graph = full_weighted_graph(kappa, tau, now)
    qnodes = quotient_state_list(groups)
    qgraph = quotient_weighted_graph(groups, kappa, tau, now)
    full_dist = all_pairs_dijkstra(VIAB_STATES, full_graph)
    qdist = all_pairs_dijkstra(qnodes, qgraph)
    members = defaultdict(list)
    for state in VIAB_STATES:
        members[state_key(state, groups)].append(state)
    checked = 0
    witness = None
    for qs in qnodes:
        for qt in qnodes:
            expected = qdist.get(qs, {}).get(qt)
            for source in members[qs]:
                actuals = [full_dist[source].get(target) for target in members[qt]]
                actual = min((d for d in actuals if d is not None), default=None)
                checked += 1
                if actual != expected:
                    witness = {"source_class": str(qs), "target_class": str(qt), "source": str(source), "full_min_to_target_class": actual, "quotient_distance": expected}
                    return {"exact": False, "state_class_pairs_checked": checked, "first_witness": witness, "quotient_states": len(qnodes)}
    return {"exact": True, "state_class_pairs_checked": checked, "first_witness": None, "quotient_states": len(qnodes)}


def profile_signature(component, kappa, tau):
    return tuple(BASE_P[phase][component] for phase in range(3)), kappa[component], tau[component]


def all_set_partitions(items):
    """Enumerate set partitions deterministically (Bell(4)=15 here)."""
    partitions = [()]
    for item in items:
        grown = []
        for partition in partitions:
            for index in range(len(partition)):
                blocks = list(partition)
                blocks[index] = tuple(sorted(blocks[index] + (item,)))
                grown.append(tuple(blocks))
            grown.append(partition + ((item,),))
        partitions = grown
    return tuple(partitions)


def coarsest_signature_partition(kappa, tau):
    signatures = [profile_signature(i, kappa, tau) for i in range(4)]
    valid = []
    for partition in all_set_partitions(range(4)):
        if all(len({signatures[i] for i in block}) == 1 for block in partition):
            valid.append(tuple(sorted((tuple(sorted(b)) for b in partition), key=lambda b: b[0])))
    return min(valid, key=lambda p: (len(p), p)), len(valid)


def groups_from_signatures(kappa, tau):
    buckets = defaultdict(list)
    for component in range(4):
        buckets[profile_signature(component, kappa, tau)].append(component)
    return tuple(tuple(v) for _, v in sorted(buckets.items(), key=lambda item: min(item[1])))


def viability_kernel(state, action):
    phase, hazards = state
    if action is not None and hazards[action] == 0:
        raise ValueError("invalid action")
    for i, h in enumerate(hazards):
        if i != action and h == 2:
            return {FATAL: F(1)}
    settled = tuple(0 if i == action or h == 0 else 2 for i, h in enumerate(hazards))
    if action is None:
        return {(PHASE_NEXT[phase], settled): F(1)}
    p = BASE_P[phase][action]
    return {FATAL: 1-p, (PHASE_NEXT[phase], settled): p}


def viability_fixedpoint(groups=None, horizon=4, threshold=F(9, 10)):
    live = set(VIAB_STATES)
    for _ in range(64):
        values = {s: F(s in live) for s in VIAB_STATES}
        for _step in range(horizon):
            nxt_values = {}
            for s in VIAB_STATES:
                actions = metric_actions(s)
                outcomes = []
                for a in actions:
                    dist = viability_kernel(s, a)
                    outcomes.append(sum((p * values.get(t, F(0)) for t, p in dist.items() if t != FATAL), F(0)))
                nxt_values[s] = max(outcomes, default=F(0))
            values = nxt_values
        reduced = {s for s in live if values[s] >= threshold}
        if reduced == live:
            break
        live = reduced
    if groups is None:
        return live, values
    q_live = set(quotient_state_list(groups))
    for _ in range(64):
        q_values = {q: F(q in q_live) for q in q_live}
        for _step in range(horizon):
            nxt_values = {}
            for q in quotient_state_list(groups):
                state = representative_state(q, groups)
                q_actions = quotient_state_actions(q, groups)
                outcomes = []
                for qa in q_actions:
                    a = lift_metric_action(state, qa, groups)
                    dist = viability_kernel(state, a)
                    mapped = defaultdict(F)
                    for target, p in dist.items():
                        mapped[FATAL if target == FATAL else state_key(target, groups)] += p
                    outcomes.append(sum((p * q_values.get(t, F(0)) for t, p in mapped.items() if t != FATAL), F(0)))
                nxt_values[q] = max(outcomes, default=F(0))
            q_values = nxt_values
        reduced = {q for q in q_live if q_values[q] >= threshold}
        if reduced == q_live:
            break
        q_live = reduced
    parity = all((s in live) == (state_key(s, groups) in q_live) for s in VIAB_STATES)
    return live, q_values, parity


def quasimetric_probe():
    symmetric_kappa = (2, 1, 3, 1)
    symmetric_tau = (2, 5, 4, 5)
    asym_kappa = (2, 1, 3, 10)
    asym_tau = (2, 5, 4, 1)
    sym_groups = groups_from_signatures(symmetric_kappa, symmetric_tau)
    asym_refined_groups = groups_from_signatures(asym_kappa, asym_tau)
    sym_coarsest, sym_valid_partitions = coarsest_signature_partition(symmetric_kappa, symmetric_tau)
    asym_coarsest, asym_valid_partitions = coarsest_signature_partition(asym_kappa, asym_tau)
    assert sym_groups == GROUPS_VIAB
    assert asym_refined_groups == ((0,), (1,), (2,), (3,))
    assert sym_coarsest == sym_groups and asym_coarsest == asym_refined_groups

    sym_now0 = metric_quotient_audit(sym_groups, symmetric_kappa, symmetric_tau, 0)
    sym_now2 = metric_quotient_audit(sym_groups, symmetric_kappa, symmetric_tau, 2)
    asym_coarse_now0 = metric_quotient_audit(GROUPS_VIAB, asym_kappa, asym_tau, 0)
    asym_coarse_now2 = metric_quotient_audit(GROUPS_VIAB, asym_kappa, asym_tau, 2)
    asym_refined_now0 = metric_quotient_audit(asym_refined_groups, asym_kappa, asym_tau, 0)
    asym_refined_now2 = metric_quotient_audit(asym_refined_groups, asym_kappa, asym_tau, 2)
    assert sym_now0["exact"] and sym_now2["exact"]
    assert not asym_coarse_now0["exact"] and not asym_coarse_now2["exact"]
    assert asym_refined_now0["exact"] and asym_refined_now2["exact"]

    full_live, _, sym_viab_parity = viability_fixedpoint(sym_groups)
    full_live_asym, _, asym_viab_parity = viability_fixedpoint(GROUPS_VIAB)
    assert full_live == full_live_asym and sym_viab_parity and asym_viab_parity
    return {
        "graph_semantics": "directed shortest path over the W7 hazard-transition skeleton; forward edge cost 1; reverse undo edge cost kappa while remaining undo window is positive",
        "symmetric_cost_window": {
            "groups": [list(g) for g in sym_groups],
            "exhaustive_component_partitions_checked": 15,
            "signature_compatible_partitions": sym_valid_partitions,
            "coarsest_transition_cost_window_partition": True,
            "quotient_states": 162,
            "viability_exact": sym_viab_parity,
            "distance_parity_now_tick_0": sym_now0,
            "distance_parity_now_tick_2": sym_now2,
        },
        "asymmetric_cost_window": {
            "viability_groups": [list(g) for g in GROUPS_VIAB],
            "coarse_quotient_states": 162,
            "viability_exact_despite_cost_asymmetry": asym_viab_parity,
            "coarse_distance_parity_now_tick_0": asym_coarse_now0,
            "coarse_distance_parity_now_tick_2": asym_coarse_now2,
            "refined_cost_transition_groups": [list(g) for g in asym_refined_groups],
            "exhaustive_component_partitions_checked": 15,
            "signature_compatible_partitions": asym_valid_partitions,
            "coarsest_transition_cost_window_partition": True,
            "refined_quotient_states": 243,
            "refined_distance_parity_now_tick_0": asym_refined_now0,
            "refined_distance_parity_now_tick_2": asym_refined_now2,
            "radius_c1_at_tick_2": list(radius_at_tick(0, 2, asym_kappa[1], asym_tau[1])),
            "radius_c3_at_tick_2": list(radius_at_tick(0, 2, asym_kappa[3], asym_tau[3])),
        },
            "interpretation": "The survival quotient remains exact under cost-only changes. Exhaustive Bell(4) component-signature refinement finds the coarsest partition preserving the declared transition, undo-cost, and remaining-window labels; this is a small-model result, not a proof of a globally coarsest state bisimulation for arbitrary systems.",
    }


def run_model_probes():
    return {
        "coupled_latent_factor": coupled_history_probe(),
        "latent_quotient": coupled_quotient_probe(),
        "viability_vs_quasimetric": quasimetric_probe(),
    }
