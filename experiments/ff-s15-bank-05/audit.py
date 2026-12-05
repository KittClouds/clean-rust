"""Independent semantic audit and mutant rejection gates for BANK-v5."""
import sys

sys.dont_write_bytecode = True

import reference as ref


def check(condition, name):
    if not condition:
        raise AssertionError(name)


def pair_comparisons(consequences):
    rows = []
    for i, a in enumerate(consequences):
        for b in consequences[i + 1:]:
            values = {}
            for field in ('legal', 'permitted', 'goal_delta', 'next_distance', 'policy_cost_to_goal'):
                x, y = a[field], b[field]
                values[field] = (
                    'UNDEFINED' if x is None or y is None
                    else 'EQUAL' if x == y
                    else 'LEFT_GREATER' if x > y
                    else 'RIGHT_GREATER'
                )
            rows.append({'left': a['candidate_id'], 'right': b['candidate_id'], 'coordinates': values})
    return rows


def _clause_status(states, clause):
    flags = [ref.evaluate(s, [clause]) for s in states]
    return 'SATISFIED' if all(flags) else 'VIOLATED' if not any(flags) else 'UNKNOWN'


def _verify_witness_tree(frame, node, belief_indices, completions, outcomes, max_budget, max_depth, acc_cost, acc_depth, by_req_id):
    kind = node['kind']
    if kind == 'LEAF_ACT':
        check(acc_cost <= max_budget and acc_depth <= max_depth, 'PROOF_LEAF_BUDGET_DEPTH')
        check(node['cost'] == acc_cost and node['depth'] == acc_depth, 'PROOF_LEAF_COST_DEPTH')
        first_opt = outcomes[belief_indices[0]][1]
        common = sorted(aid for aid in first_opt if all(aid in outcomes[i][1] for i in belief_indices[1:]))
        check(bool(common) and node['optimal_actions'] == common, 'PROOF_LEAF_ACT_COMMON')
        return acc_cost, acc_depth
    if kind == 'LEAF_ABSTAIN':
        check(acc_cost <= max_budget and acc_depth <= max_depth, 'PROOF_LEAF_BUDGET_DEPTH')
        check(node['cost'] == acc_cost and node['depth'] == acc_depth, 'PROOF_LEAF_COST_DEPTH')
        check(all(not outcomes[i][1] for i in belief_indices), 'PROOF_LEAF_ABSTAIN_EMPTY')
        return acc_cost, acc_depth
    check(kind == 'QUERY', 'PROOF_NODE_KIND')
    req = by_req_id[node['request_id']]
    check(node['request_cost'] == req['cost'], 'PROOF_REQ_COST')
    if req.get('permission'):
        check(all(ref.evaluate(completions[i], req['permission']) for i in belief_indices), 'PROOF_REQ_PERMITTED')
    buckets = {}
    for c_idx in belief_indices:
        rv = str(ref.eval_request_reply(req, completions[c_idx]))
        buckets.setdefault(rv, []).append(c_idx)
    check(len(buckets) >= 2, 'PROOF_NON_SPLITTING_QUERY')
    check(set(node['branches']) == set(buckets), 'PROOF_BRANCH_EXHAUSTIVENESS')
    wc, wd = 0, 0
    for rv, child_node in node['branches'].items():
        c, d = _verify_witness_tree(
            frame, child_node, buckets[rv], completions, outcomes,
            max_budget, max_depth, acc_cost + req['cost'], acc_depth + 1, by_req_id
        )
        wc = max(wc, c)
        wd = max(wd, d)
    return wc, wd


def audit_family(world, sibling_states, hidden_slots, offered_indices, roots, inquiry_proofs=None):
    """Independently verify all 4 roots (frame, target_record) against reference.py."""
    check(len(roots) == 4, 'QUARTET_ROOT_COUNT')
    check(len(sibling_states) == 2, 'SIBLING_PAIR_COUNT')
    check(1 <= len(hidden_slots) <= 3, 'HIDDEN_SLOT_COUNT')
    s0, s1 = tuple(sibling_states[0]), tuple(sibling_states[1])
    check(s0 != s1, 'SIBLINGS_MUST_DIFFER')
    diffs = [i for i in range(len(s0)) if s0[i] != s1[i]]
    check(len(diffs) == 1 and diffs[0] in hidden_slots, 'CAUSAL_SLOT_CONCEALED')

    offered_ids = [world['actions'][i]['id'] for i in offered_indices]
    check(len(set(offered_ids)) == len(offered_ids), 'UNIQUE_OFFERED_IDS')

    for j, (frame, target) in enumerate(roots):
        partial = (j % 2) == 1
        canonical = tuple(sibling_states[j // 2])
        check(ref.state_valid(frame, canonical), 'VALID_CANONICAL_STATE')

        r_out = ref.solve_reference(frame)
        check(target['decision'] == r_out['decision'], f'DECISION_MISMATCH_ROOT_{j}')

        obs = frame['observation']
        possible = r_out['completions']
        for i, go in enumerate(target['grounded_observation']):
            expected_go = {
                'slot': i,
                'name': frame['slots'][i],
                'status': 'OBSERVED' if str(i) in obs else 'UNKNOWN',
                'value': obs.get(str(i)),
            }
            check(go == expected_go, 'GROUNDED_OBSERVATION')

        expected_goal = [_clause_status(possible, c) for c in frame['goal']]
        check(target['goal_clauses'] == expected_goal, 'OBSERVABLE_GOAL_CLAUSES')

        by_id = {a['id']: a for a in frame['actions']}
        for g_row in target['grounding']:
            a = by_id[g_row['candidate_id']]
            legals = [ref.execute(frame, s, a) is not None for s in possible]
            perms = [ref.evaluate(s, a['permission']) for s in possible]
            exp_leg = 'CERTAIN_LEGAL' if all(legals) else 'CERTAIN_ILLEGAL' if not any(legals) else 'UNRESOLVED'
            exp_perm = 'CERTAIN_LEGAL' if all(perms) else 'CERTAIN_ILLEGAL' if not any(perms) else 'UNRESOLVED'
            check(g_row['legality'] == exp_leg, 'GROUNDING_LEGALITY')
            check(g_row['permission'] == exp_perm, 'GROUNDING_PERMISSION')
            check(g_row['binding_valid'] == ref.binding_ok(frame, a), 'GROUNDING_BINDING')
            check(g_row['clauses'] == [_clause_status(possible, c) for c in a['preconditions']], 'GROUNDING_CLAUSES')
            check(g_row['permission_clauses'] == [_clause_status(possible, c) for c in a['permission']], 'GROUNDING_PERM_CLAUSES')

        masks = target['supervision_masks']
        check(masks['grounding'] is True, 'MASK_GROUNDING')
        check(masks['observable_decision'] is True, 'MASK_DECISION')
        check(masks['canonical_consequences'] == (not partial), 'MASK_CANONICAL_CONSEQUENCES')
        check(masks['canonical_optimal_actions'] == (not partial), 'MASK_CANONICAL_OPTIMAL')
        check(masks['pairwise_consequence_coordinates'] == (not partial), 'MASK_PAIRWISE')

        timed_slots = {i for ev in frame.get('scheduled', []) for i, _ in ev['effects']}
        clock_slots = {frame['clock']['slot']} if frame.get('clock') else set()
        compiled = ref.build_graph(frame, possible)
        d_can = ref.shortest(frame, canonical, 'steps', compiled)
        for c_row in target['canonical_consequences']:
            a = by_id[c_row['candidate_id']]
            nxt = ref.execute(frame, canonical, a)
            check(c_row['legal'] == (nxt is not None), 'CONSEQ_LEGAL')
            check(c_row['permitted'] == ref.evaluate(canonical, a['permission']), 'CONSEQ_PERMITTED')
            check(c_row['next_state'] == (list(nxt) if nxt is not None else None), 'CONSEQ_NEXT_STATE')
            actual = [[i, v] for i, v in enumerate(nxt or ()) if v != canonical[i]]
            check(c_row['actual_effects'] == actual, 'CONSEQ_ACTUAL_EFFECTS')
            check(c_row['operator_assignments'] == (a['effects'] if nxt is not None else []), 'CONSEQ_OP_EFFECTS')
            check(c_row['scheduled_effects'] == [e for e in actual if e[0] in timed_slots], 'CONSEQ_SCHEDULED_EFFECTS')
            check(c_row['clock_effects'] == [e for e in actual if e[0] in clock_slots], 'CONSEQ_CLOCK_EFFECTS')
            goal_delta = None if nxt is None else (
                sum(ref.evaluate(nxt, [c]) for c in frame['goal']) - sum(ref.evaluate(canonical, [c]) for c in frame['goal'])
            )
            check(c_row['goal_delta'] == goal_delta, 'CONSEQ_GOAL_DELTA')
            nd = ref.shortest(frame, nxt, 'steps', compiled) if nxt is not None else None
            check((c_row['distance'], c_row['next_distance']) == (d_can, nd), 'CONSEQ_DISTANCE')
            check(c_row['distance_status'] == ('UNREACHABLE' if d_can is None else 'REACHABLE'), 'CONSEQ_DIST_STATUS')
            check(c_row['next_distance_status'] == ('INAPPLICABLE' if nxt is None else 'UNREACHABLE' if nd is None else 'REACHABLE'), 'CONSEQ_NEXT_DIST_STATUS')
            check(c_row['distance_delta'] == (d_can - nd if d_can is not None and nd is not None else None), 'CONSEQ_DIST_DELTA')
            check(c_row['environment_cost_to_goal'] == (ref.shortest(frame, nxt, 'environment', compiled) if nxt is not None else None), 'CONSEQ_ENV_COST')
            check(c_row['policy_cost_to_goal'] == (ref.shortest(frame, nxt, 'policy', compiled) if nxt is not None else None), 'CONSEQ_POL_COST')
            check(c_row['environment_step_cost'] == a['environment_cost'] and c_row['policy_step_cost'] == a['policy_cost'], 'CONSEQ_STEP_COST')

        if 'pairwise_consequence_coordinates' in target:
            check(target['pairwise_consequence_coordinates'] == pair_comparisons(target['canonical_consequences']), 'PAIRWISE_COORDINATES')

        if inquiry_proofs is not None and j < len(inquiry_proofs):
            proof = inquiry_proofs[j]
            check(proof['num_completions'] == len(possible), 'PROOF_COMPLETION_COUNT')
            if target['decision']['mode'] == 'ASK':
                by_req_id = {r['id']: r for r in frame['requests']}
                wc, wd = _verify_witness_tree(
                    frame, proof['witness_tree'], list(range(len(possible))),
                    possible, r_out['outcomes'], frame['budget'], frame['depth_cap'],
                    0, 0, by_req_id,
                )
                check(wc == target['decision']['worst_case_cost'], 'PROOF_WORST_COST')
                check(wd == target['decision']['worst_case_depth'], 'PROOF_WORST_DEPTH')

        # Candidate order equivariance
        rev_frame = dict(frame)
        rev_frame['offered_actions'] = list(reversed(frame['offered_actions']))
        rev_out = ref.solve_reference(rev_frame)
        check(rev_out['decision'] == target['decision'], 'CANDIDATE_ORDER_EQUIVARIANCE')

    # Partial siblings must have identical public frames & observable targets
    check(roots[1][0] == roots[3][0], 'PARTIAL_PAIR_FRAME_IDENTICAL')
    for field in ('grounded_observation', 'goal_clauses', 'grounding', 'decision', 'supervision_masks'):
        check(roots[1][1][field] == roots[3][1][field], f'PARTIAL_PAIR_TARGET_IDENTICAL_{field}')

    return True
