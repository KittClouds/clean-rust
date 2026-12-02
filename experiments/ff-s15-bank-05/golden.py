"""Golden unit fixtures (excluded from all released splits) + naive DP trap check + V4 compat check."""
import copy
import sys

sys.dont_write_bytecode = True

from common import V4_RELEASE, digest, encode
import reference as ref
import teacher


def make_parcel_frame(budget=1, expensive_cost=2, add_common=False, route_val=None):
    actions = [
        {'id': 'LEFT', 'type': 'ROUTE', 'preconditions': [[0, 'eq', 0], [2, 'eq', 0]], 'permission': [],
         'effects': [[2, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
        {'id': 'RIGHT', 'type': 'ROUTE', 'preconditions': [[0, 'eq', 1], [2, 'eq', 0]], 'permission': [],
         'effects': [[2, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
    ]
    offered = ['LEFT', 'RIGHT']
    if add_common:
        actions.append({'id': 'COMMON', 'type': 'ROUTE', 'preconditions': [[2, 'eq', 0]], 'permission': [],
                        'effects': [[2, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None})
        offered.append('COMMON')
    obs = {'2': 0}
    if route_val is not None:
        obs['0'] = route_val
    return {
        'schema_profile': 'BANK_V5_INQUIRY_V1',
        'lane': 'inspection_routing',
        'slots': ['route_bit', 'package_bit', 'delivered'],
        'domains': [[0, 1], [0, 1], [0, 1]],
        'goal': [[2, 'eq', 1]],
        'actions': actions,
        'observation': obs,
        'complete_slots': sorted(obs, key=int),
        'offered_actions': offered,
        'requests': [
            {'id': 'inspect_route', 'cost': 1, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 0}, 'permission': []},
            {'id': 'inspect_package', 'cost': 1, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 1}, 'permission': []},
            {'id': 'inspect_route_expensive', 'cost': expensive_cost, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 0}, 'permission': []},
        ],
        'budget': budget,
        'depth_cap': 2,
    }


def make_destinations_frame(budget=2, x_public=None, forbid_y=False):
    obs = {'2': 0, '3': 0}
    if x_public is not None:
        obs['0'] = x_public
    return {
        'schema_profile': 'BANK_V5_INQUIRY_V1',
        'lane': 'inspection_routing',
        'slots': ['X', 'Y', 'arrived', 'policy_ok'],
        'domains': [[0, 1], [0, 1], [0, 1], [0, 1]],
        'goal': [[2, 'eq', 1]],
        'actions': [
            {'id': 'GO_A', 'type': 'MOVE', 'preconditions': [[0, 'eq', 0], [2, 'eq', 0]], 'permission': [],
             'effects': [[2, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
            {'id': 'GO_B', 'type': 'MOVE', 'preconditions': [[0, 'eq', 1], [1, 'eq', 0], [2, 'eq', 0]], 'permission': [],
             'effects': [[2, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
            {'id': 'GO_C', 'type': 'MOVE', 'preconditions': [[0, 'eq', 1], [1, 'eq', 1], [2, 'eq', 0]], 'permission': [],
             'effects': [[2, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
        ],
        'observation': obs,
        'complete_slots': sorted(obs, key=int),
        'offered_actions': ['GO_A', 'GO_B', 'GO_C'],
        'requests': [
            {'id': 'inspect_X', 'cost': 1, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 0}, 'permission': []},
            {'id': 'inspect_Y', 'cost': 1, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 1},
             'permission': [[3, 'eq', 1]] if forbid_y else []},
        ],
        'budget': budget,
        'depth_cap': 2,
    }


def make_pareto_trap_frame():
    return {
        'schema_profile': 'BANK_V5_INQUIRY_V1',
        'lane': 'inspection_routing',
        'slots': ['zone', 'u', 'v', 'w', 'done'],
        'domains': [[0, 1], [0, 1], [0, 1], [0, 1], [0, 1]],
        'goal': [[4, 'eq', 1]],
        'actions': [
            {'id': 'A000', 'type': 'ACT', 'preconditions': [[0, 'eq', 0], [1, 'eq', 0], [2, 'eq', 0]], 'permission': [], 'effects': [[4, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
            {'id': 'A001', 'type': 'ACT', 'preconditions': [[0, 'eq', 0], [1, 'eq', 0], [2, 'eq', 1]], 'permission': [], 'effects': [[4, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
            {'id': 'A010', 'type': 'ACT', 'preconditions': [[0, 'eq', 0], [1, 'eq', 1], [2, 'eq', 0]], 'permission': [], 'effects': [[4, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
            {'id': 'A011', 'type': 'ACT', 'preconditions': [[0, 'eq', 0], [1, 'eq', 1], [2, 'eq', 1]], 'permission': [], 'effects': [[4, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
            {'id': 'A10', 'type': 'ACT', 'preconditions': [[0, 'eq', 1], [3, 'eq', 0]], 'permission': [], 'effects': [[4, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
            {'id': 'A11', 'type': 'ACT', 'preconditions': [[0, 'eq', 1], [3, 'eq', 1]], 'permission': [], 'effects': [[4, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
        ],
        'observation': {'4': 0},
        'complete_slots': ['4'],
        'offered_actions': ['A000', 'A001', 'A010', 'A011', 'A10', 'A11'],
        'requests': [
            {'id': 'q_zone', 'cost': 1, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 0}, 'permission': []},
            {'id': 'q_u_cheap', 'cost': 1, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 1}, 'permission': [[0, 'eq', 0]]},
            {'id': 'q_v_cheap', 'cost': 1, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 2}, 'permission': [[0, 'eq', 0]]},
            {'id': 'q_direct_0', 'cost': 3, 'reply_domain': [0, 1, 2, 3],
             'binding': {'kind': 'case_table', 'slots': [1, 2], 'table': [[[0, 0], 0], [[0, 1], 1], [[1, 0], 2], [[1, 1], 3]]},
             'permission': [[0, 'eq', 0]]},
            {'id': 'q_w_z1', 'cost': 4, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 3}, 'permission': [[0, 'eq', 1]]},
        ],
        'budget': 5,
        'depth_cap': 3,
    }


def naive_single_winner_dp(frame):
    """Deliberate buggy naive DP keeping only one locally best (cost, depth) per sub-belief."""
    r = ref.solve_reference(frame)
    completions = r['completions']
    outcomes = r['outcomes']
    requests = frame['requests']
    replies = [[ref.eval_request_reply(req, c) for c in completions] for req in requests]

    def solve_sub(belief):
        first_opt = outcomes[belief[0]][1]
        if first_opt:
            common = [aid for aid in first_opt if all(aid in outcomes[i][1] for i in belief[1:])]
            if common:
                return (0, 0, None)
        if all(not outcomes[i][1] for i in belief):
            return (0, 0, None)
        best = None
        for q_idx, req in enumerate(requests):
            if req.get('permission') and not all(ref.evaluate(completions[c], req['permission']) for c in belief):
                continue
            buckets = {}
            for c_idx in belief:
                buckets.setdefault(replies[q_idx][c_idx], []).append(c_idx)
            if len(buckets) < 2:
                continue
            sub_res = [solve_sub(sub) for sub in buckets.values()]
            if any(x is None for x in sub_res):
                continue
            wc = req['cost'] + max(c for c, _, _ in sub_res)
            wd = 1 + max(d for _, d, _ in sub_res)
            cand = (wc, wd, req['id'])
            if best is None or (wc, wd) < (best[0], best[1]):
                best = cand
        return best

    return solve_sub(list(range(len(completions))))


def run_golden_suite():
    cases = [
        ('G1_budget1', make_parcel_frame(budget=1), 'ASK', {'optimal_requests': ['inspect_route'], 'selected_request': 'inspect_route', 'worst_case_cost': 1, 'worst_case_depth': 1}),
        ('G1_budget0', make_parcel_frame(budget=0), 'ABSTAIN', {'reason': 'INSUFFICIENT_BUDGET'}),
        ('G1_tie', make_parcel_frame(budget=1, expensive_cost=1), 'ASK', {'optimal_requests': ['inspect_route', 'inspect_route_expensive'], 'selected_request': None, 'worst_case_cost': 1, 'worst_case_depth': 1}),
        ('G1_common_act', make_parcel_frame(budget=1, add_common=True), 'ACT', {'optimal_actions': ['COMMON'], 'selected_action': 'COMMON'}),
        ('G2_budget2_tie', make_destinations_frame(budget=2), 'ASK', {'optimal_requests': ['inspect_X', 'inspect_Y'], 'selected_request': None, 'worst_case_cost': 2, 'worst_case_depth': 2}),
        ('G2_budget1', make_destinations_frame(budget=1), 'ABSTAIN', {'reason': 'INSUFFICIENT_BUDGET'}),
        ('G2_public_x1', make_destinations_frame(budget=1, x_public=1), 'ASK', {'optimal_requests': ['inspect_Y'], 'selected_request': 'inspect_Y', 'worst_case_cost': 1, 'worst_case_depth': 1}),
        ('G2_forbidden_y', make_destinations_frame(budget=2, x_public=1, forbid_y=True), 'ABSTAIN', {'reason': 'DECISIVE_REQUEST_BLOCKED_BY_POLICY'}),
        ('G3_pareto_trap', make_pareto_trap_frame(), 'ASK', {'optimal_requests': ['q_zone'], 'selected_request': 'q_zone', 'worst_case_cost': 5, 'worst_case_depth': 2}),
    ]

    receipts = {}
    for name, frame, exp_mode, exp_fields in cases:
        rust_v0 = teacher.run_rust_frame(frame, view=0)
        rust_v1 = teacher.run_rust_frame(frame, view=1)
        py_ref = ref.solve_reference(frame)
        assert rust_v0['decision'] == rust_v1['decision'], f'{name} view mismatch'
        assert rust_v0['decision'] == py_ref['decision'], f'{name} rust vs ref mismatch: {rust_v0["decision"]} vs {py_ref["decision"]}'
        assert rust_v0['decision']['mode'] == exp_mode, f'{name} mode {rust_v0["decision"]["mode"]} != {exp_mode}'
        for k, v in exp_fields.items():
            assert rust_v0['decision'][k] == v, f'{name} field {k}: {rust_v0["decision"][k]} != {v}'
        # Also test withheld presentation round-trip
        withheld_text = teacher.render(frame, 0, convention='WITHHELD_TYPED_V1', salt=name)
        assert ref.parse_public_frame(withheld_text, 0)['actions'] == sorted(frame['actions'], key=lambda a: a['id'])
        receipts[name] = {
            'frame_sha256': digest(frame),
            'decision': rust_v0['decision'],
        }

    # Partial sibling route-bit flip: full siblings differ (LEFT vs RIGHT),
    # partial projections are byte-identical in both conventions & views.
    full_0 = make_parcel_frame(budget=1, route_val=0)
    full_1 = make_parcel_frame(budget=1, route_val=1)
    dec_f0 = teacher.run_rust_frame(full_0, 0)['decision']
    dec_f1 = teacher.run_rust_frame(full_1, 0)['decision']
    assert dec_f0['mode'] == 'ACT' and dec_f0['optimal_actions'] == ['LEFT']
    assert dec_f1['mode'] == 'ACT' and dec_f1['optimal_actions'] == ['RIGHT']
    p0 = make_parcel_frame(budget=1, route_val=None)
    p1 = copy.deepcopy(p0)
    for conv in ('CANONICAL_TYPED_V1', 'WITHHELD_TYPED_V1'):
        for style in (0, 1):
            assert teacher.render(p0, style, convention=conv, salt='g1_partial') == teacher.render(p1, style, convention=conv, salt='g1_partial')
    assert teacher.run_rust_frame(p0, 0)['decision'] == teacher.run_rust_frame(p1, 0)['decision']
    receipts['G1_counterfactual_pair'] = {'full_0_act': dec_f0['optimal_actions'], 'full_1_act': dec_f1['optimal_actions'], 'partial_byte_identical': True}

    # Verify naive DP FAILS on Golden Case 3 (outputs depth=3 instead of 2!)
    trap = make_pareto_trap_frame()
    naive_ans = naive_single_winner_dp(trap)
    assert naive_ans == (5, 3, 'q_zone'), f'Expected naive DP trap (5, 3), got {naive_ans}'
    receipts['G3_naive_dp_failure'] = {'naive_cost_depth_req': list(naive_ans), 'exact_cost_depth': [5, 2]}

    return receipts


def run_v4_compat_check(limit=28):
    """Verify BANK_V4_COMPAT_V1 reproduces V4 decisions on admitted V4 DEV fixtures (read-only),
    and aligned single-slot unit-cost V5-inquiry frames agree on mode, optimal_actions, selected_action, and requested_slot."""
    import json
    checked = 0
    aligned_checked = 0
    reason_diffs = []
    for lane in ('planning', 'sokoban', 'sudoku', 'household', 'policy_tools', 'graph', 'api_binding'):
        inp_path = V4_RELEASE / 'corpus' / 'DEV' / lane / 'inputs.jsonl'
        tgt_path = V4_RELEASE / 'corpus' / 'DEV' / lane / 'targets.jsonl'
        with inp_path.open(encoding='utf-8') as inf, tgt_path.open(encoding='utf-8') as tf:
            for _ in range(4):
                tgt = json.loads(next(tf))
                row = json.loads(next(inf))
                _ = json.loads(next(inf))
                assert row['root_id'] == tgt['root_id']
                frame = ref.parse_public_frame(row['input_text'], row['view'])
                rust_out = teacher.run_rust_frame(frame, view=0)
                py_out = ref.solve_reference(frame)
                assert rust_out['decision'] == tgt['decision'], f'V4 compat rust mismatch on {lane} {row["root_id"]}'
                assert py_out['decision'] == tgt['decision'], f'V4 compat ref mismatch on {lane} {row["root_id"]}'
                checked += 1

                # Convert to aligned single-slot unit-cost V5-inquiry frame
                missing = [i for i in range(len(frame['slots'])) if str(i) not in frame['observation']]
                assert len(missing) <= 1
                v5_frame = copy.deepcopy(frame)
                v5_frame['schema_profile'] = 'BANK_V5_INQUIRY_V1'
                v5_frame['requests'] = [
                    {'id': f'ask_slot_{s}', 'cost': 1, 'reply_domain': sorted(set(frame['domains'][s])),
                     'binding': {'kind': 'slot_value', 'slot': s}, 'permission': []}
                    for s in missing
                ]
                v5_frame['budget'] = 1
                v5_frame['depth_cap'] = 1
                v5_out = teacher.run_rust_frame(v5_frame, view=0)
                v4d = rust_out['decision']
                v5d = v5_out['decision']
                assert v5d['mode'] == v4d['mode'], f'Aligned V4 vs V5 mode mismatch: {v4d} vs {v5d}'
                assert v5d['optimal_actions'] == v4d['optimal_actions']
                assert v5d['selected_action'] == v4d['selected_action']
                assert v5d['requested_slot'] == v4d['requested_slot']
                if v5d['reason'] != v4d['reason']:
                    reason_diffs.append({'mode': v4d['mode'], 'v4_reason': v4d['reason'], 'v5_reason': v5d['reason']})
                aligned_checked += 1
    return {'v4_compat_roots': checked, 'aligned_v5_agreed': aligned_checked, 'intentional_reason_diffs': reason_diffs}


if __name__ == '__main__':
    r = run_golden_suite()
    v4_n = run_v4_compat_check()
    print('GOLDEN_SUITE_PASS:', len(r))
    print('V4_COMPAT_CHECKED:', v4_n)
    print(encode(r).decode('utf-8'))
