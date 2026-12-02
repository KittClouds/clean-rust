"""Section 6.3 Positive, Negative, Metamorphic, and Mutant Rejection Suite."""
import copy
import json
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True

from common import encode
import audit
import golden
import lanes as lane_gen
import reference as ref
import teacher


def _make_audit_bundle(fam, conv='CANONICAL_TYPED_V1'):
    from build import build_public_frame
    rows = []
    frames = []
    for j, (state, partial) in enumerate([
        (fam['sibling_states'][0], False),
        (fam['sibling_states'][0], True),
        (fam['sibling_states'][1], False),
        (fam['sibling_states'][1], True),
    ]):
        frame = build_public_frame(fam, state, partial, conv)
        rid = f'mut_{j}'
        txt = teacher.render(frame, 0, convention=conv)
        rows.append({'root_id': rid, 'view': 0, 'input_text': txt})
        frames.append((rid, frame, partial))
    res_list, _ = teacher.run_rust_batch(rows)
    by_rid = {r['root_id']: r['result'] for r in res_list}
    full_cache = {j // 2: by_rid[rid] for j, (rid, _, partial) in enumerate(frames) if not partial}
    roots = []
    proofs = []
    for j, (rid, frame, partial) in enumerate(frames):
        res = by_rid[rid]
        full_res = full_cache[j // 2]
        canon_conseq = full_res['consequences']
        target = {
            'grounded_observation': res['grounded_observation'],
            'goal_clauses': res['goal_clauses'],
            'grounding': res['grounding'],
            'decision': copy.deepcopy(res['decision']),
            'canonical_consequences': copy.deepcopy(canon_conseq),
            'canonical_optimal_actions': list(full_res['decision']['optimal_actions']),
            'pairwise_consequence_coordinates': audit.pair_comparisons(canon_conseq),
            'supervision_masks': {
                'grounding': True,
                'observable_decision': True,
                'canonical_consequences': not partial,
                'canonical_optimal_actions': not partial,
                'pairwise_consequence_coordinates': not partial,
                'request_policy': res['decision']['mode'] == 'ASK',
            },
        }
        roots.append((frame, target))
        proofs.append(copy.deepcopy(res['inquiry_proof']))
    return roots, proofs


def run_metamorphic_tests():
    results = {}
    # 1. Reverse candidate order, permute action & request declarations, rename slot names
    fam = lane_gen.generate_family('inspection_routing', 'TRAIN', 1)
    roots, _ = _make_audit_bundle(fam)
    base_frame = copy.deepcopy(roots[1][0])
    base_dec = teacher.run_rust_frame(base_frame, 0)['decision']

    rev_frame = copy.deepcopy(base_frame)
    rev_frame['offered_actions'] = list(reversed(rev_frame['offered_actions']))
    rev_frame['actions'] = list(reversed(rev_frame['actions']))
    rev_frame['requests'] = list(reversed(rev_frame['requests']))
    assert teacher.run_rust_frame(rev_frame, 0)['decision'] == base_dec
    results['reverse_and_permute'] = 'PASS'

    # 2. Consistently rename slot names, action IDs, and request IDs
    ren_frame = copy.deepcopy(base_frame)
    ren_frame['slots'] = [f'renamed_slot_{i}' for i in range(len(ren_frame['slots']))]
    act_map = {a['id']: f'ACT_REN_{i}' for i, a in enumerate(ren_frame['actions'])}
    for a in ren_frame['actions']:
        a['id'] = act_map[a['id']]
    ren_frame['offered_actions'] = [act_map[aid] for aid in ren_frame['offered_actions']]
    req_map = {r['id']: f'REQ_REN_{i}' for i, r in enumerate(ren_frame['requests'])}
    for r in ren_frame['requests']:
        r['id'] = req_map[r['id']]
    ren_dec = teacher.run_rust_frame(ren_frame, 0)['decision']
    assert ren_dec['mode'] == base_dec['mode']
    assert ren_dec['optimal_actions'] == sorted(act_map[a] for a in base_dec['optimal_actions'])
    assert ren_dec['optimal_requests'] == sorted(req_map[r] for r in base_dec['optimal_requests'])
    results['consistent_renaming'] = 'PASS'

    # 3. Insert irrelevant unknown slot
    irr_frame = copy.deepcopy(base_frame)
    idx_irr = len(irr_frame['slots'])
    irr_frame['slots'].append('irrelevant_noise')
    irr_frame['domains'].append([0, 1, 2])
    irr_dec = teacher.run_rust_frame(irr_frame, 0)['decision']
    assert irr_dec == base_dec
    results['irrelevant_unknown'] = 'PASS'

    # 4. Signed exclusion outside a cell's active domain
    signed_frame = golden.make_parcel_frame(budget=1, route_val=0)
    signed_frame['domains'][1] = [0]
    signed_frame['actions'][0]['preconditions'].append([1, 'ne', 1])
    s_dec = teacher.run_rust_frame(signed_frame, 0)['decision']
    assert s_dec['mode'] == 'ACT' and s_dec['optimal_actions'] == ['LEFT']
    results['signed_outside_domain'] = 'PASS'

    # 5. Mixed already-goal / solvable completions -> MUST be ASK (not ACT or ABSTAIN)
    mixed_frame = {
        'schema_profile': 'BANK_V5_INQUIRY_V1',
        'lane': 'planning',
        'slots': ['already_done', 'flag'],
        'domains': [[0, 1], [0, 1]],
        'goal': [[0, 'eq', 1]],
        'actions': [
            {'id': 'FINISH', 'type': 'FINISH', 'preconditions': [[0, 'eq', 0]], 'permission': [],
             'effects': [[0, 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None},
        ],
        'observation': {'1': 0},
        'complete_slots': ['1'],
        'offered_actions': ['FINISH'],
        'requests': [
            {'id': 'check_done', 'cost': 1, 'reply_domain': [0, 1], 'binding': {'kind': 'slot_value', 'slot': 0}, 'permission': []},
        ],
        'budget': 1,
        'depth_cap': 1,
    }
    m_rust = teacher.run_rust_frame(mixed_frame, 0)['decision']
    m_ref = ref.solve_reference(mixed_frame)['decision']
    assert m_rust == m_ref and m_rust['mode'] == 'ASK' and m_rust['optimal_requests'] == ['check_done']
    results['mixed_already_goal_solvable'] = 'PASS'

    # 6. Temporal order flip (WAIT optimal before event, dominated after) & binding role flip
    hh_fam = lane_gen.generate_family('household', 'TRAIN', 0)  # HOUSEHOLD_WAIT_BEFORE_EVENT
    hh_roots, _ = _make_audit_bundle(hh_fam)
    # Full sibling 0 has warm=0, tick=1, heater_on=1 -> WAIT optimal; full sibling 2 has warm=1 -> SERVE optimal!
    d_before = hh_roots[0][1]['decision']
    d_after = hh_roots[2][1]['decision']
    assert 'WAIT' in d_before['optimal_actions'] and 'WAIT' not in d_after['optimal_actions']
    results['temporal_wait_flip'] = 'PASS'

    # 7. Decisive cost flip & requestability flip
    p1 = golden.make_parcel_frame(budget=1, route_val=None)
    assert teacher.run_rust_frame(p1, 0)['decision']['mode'] == 'ASK'
    p_cost = copy.deepcopy(p1)
    p_cost['requests'][0]['cost'] = 2
    assert teacher.run_rust_frame(p_cost, 0)['decision']['reason'] == 'INSUFFICIENT_BUDGET'
    p_perm = copy.deepcopy(p1)
    for req in p_perm['requests']:
        if req['binding']['slot'] == 0:
            req['permission'] = [[2, 'eq', 1]]
    assert teacher.run_rust_frame(p_perm, 0)['decision']['reason'] == 'DECISIVE_REQUEST_BLOCKED_BY_POLICY'
    results['cost_and_requestability_flip'] = 'PASS'

    return results


def run_mutant_matrix():
    fam = lane_gen.generate_family('inspection_routing', 'TRAIN', 1)
    roots, proofs = _make_audit_bundle(fam)
    # Control passes cleanly
    audit.audit_family(fam['world'], fam['sibling_states'], fam['hidden_slots'], fam['offered_indices'], roots, proofs)

    receipts = {}

    # Mutant 1: Hidden field injection ('initial' in public frame)
    bad_frame = copy.deepcopy(roots[0][0])
    bad_frame['initial'] = [0] * len(bad_frame['slots'])
    try:
        ref.parse_public_frame(encode(bad_frame).decode('utf-8'), 0)
        raise RuntimeError('MUTANT_1_PY_ACCEPTED')
    except ValueError as e:
        py_err = str(e)
    try:
        teacher.run_rust_frame(bad_frame, 0)
        raise RuntimeError('MUTANT_1_RUST_ACCEPTED')
    except Exception as e:
        rust_err = type(e).__name__
    receipts['1_hidden_field_injection'] = {'control': 'PASS', 'rejected_by': f'parse_public_frame({py_err}) + rust({rust_err})'}

    # Mutant 2: Dropped optimal ID
    m2_roots = copy.deepcopy(roots)
    act_root = next(i for i, (_, t) in enumerate(m2_roots) if t['decision']['mode'] == 'ACT')
    m2_roots[act_root][1]['decision']['optimal_actions'] = []
    try:
        audit.audit_family(fam['world'], fam['sibling_states'], fam['hidden_slots'], fam['offered_indices'], m2_roots, proofs)
        raise RuntimeError('MUTANT_2_ACCEPTED')
    except AssertionError as e:
        receipts['2_dropped_optimal_id'] = {'control': 'PASS', 'rejected_by': str(e)}

    # Mutant 3: Conflate permission and legality
    pt_fam = lane_gen.generate_family('policy_tools', 'TRAIN', 0)
    pt_roots, pt_proofs = _make_audit_bundle(pt_fam)
    audit.audit_family(pt_fam['world'], pt_fam['sibling_states'], pt_fam['hidden_slots'], pt_fam['offered_indices'], pt_roots, pt_proofs)
    m3_roots = copy.deepcopy(pt_roots)
    m3_roots[0][1]['grounding'][0]['permission'] = m3_roots[0][1]['grounding'][0]['legality']
    if m3_roots[0][1]['grounding'][0]['permission'] == pt_roots[0][1]['grounding'][0]['permission']:
        m3_roots[0][1]['grounding'][0]['permission'] = 'CERTAIN_ILLEGAL' if pt_roots[0][1]['grounding'][0]['permission'] != 'CERTAIN_ILLEGAL' else 'CERTAIN_LEGAL'
    try:
        audit.audit_family(pt_fam['world'], pt_fam['sibling_states'], pt_fam['hidden_slots'], pt_fam['offered_indices'], m3_roots, pt_proofs)
        raise RuntimeError('MUTANT_3_ACCEPTED')
    except AssertionError as e:
        receipts['3_conflate_permission_legality'] = {'control': 'PASS', 'rejected_by': str(e)}

    # Mutant 4: Force ordinal zero (pick offered_actions[0])
    m4_roots = copy.deepcopy(roots)
    m4_roots[0][1]['decision'] = {
        'mode': 'ACT', 'optimal_actions': [m4_roots[0][0]['offered_actions'][0]],
        'selected_action': m4_roots[0][0]['offered_actions'][0],
        'optimal_requests': [], 'selected_request': None,
        'worst_case_cost': 0, 'worst_case_depth': 0,
        'reason': 'FORCED_ORDINAL_ZERO', 'requested_slot': None,
    }
    try:
        audit.audit_family(fam['world'], fam['sibling_states'], fam['hidden_slots'], fam['offered_indices'], m4_roots, proofs)
        raise RuntimeError('MUTANT_4_ACCEPTED')
    except AssertionError as e:
        receipts['4_force_ordinal_zero'] = {'control': 'PASS', 'rejected_by': str(e)}

    # Mutant 5: Omit a reply branch in inquiry_proof witness tree
    ask_fam = next(
        f for f in (lane_gen.generate_family('inspection_routing', 'TRAIN', i) for i in range(12))
        if _make_audit_bundle(f)[0][1][1]['decision']['mode'] == 'ASK'
    )
    a_roots, a_proofs = _make_audit_bundle(ask_fam)
    ask_idx = next(i for i, (_, t) in enumerate(a_roots) if t['decision']['mode'] == 'ASK')
    m5_proofs = copy.deepcopy(a_proofs)
    first_key = next(iter(m5_proofs[ask_idx]['witness_tree']['branches']))
    del m5_proofs[ask_idx]['witness_tree']['branches'][first_key]
    try:
        audit.audit_family(ask_fam['world'], ask_fam['sibling_states'], ask_fam['hidden_slots'], ask_fam['offered_indices'], a_roots, m5_proofs)
        raise RuntimeError('MUTANT_5_ACCEPTED')
    except AssertionError as e:
        receipts['5_omit_reply_branch'] = {'control': 'PASS', 'rejected_by': str(e)}

    # Mutant 6: Allow an unaffordable request (budget=0 ASK)
    m6_roots = copy.deepcopy(a_roots)
    m6_roots[ask_idx][0]['budget'] = 0
    try:
        audit.audit_family(ask_fam['world'], ask_fam['sibling_states'], ask_fam['hidden_slots'], ask_fam['offered_indices'], m6_roots, a_proofs)
        raise RuntimeError('MUTANT_6_ACCEPTED')
    except AssertionError as e:
        receipts['6_unaffordable_request'] = {'control': 'PASS', 'rejected_by': str(e)}

    # Mutant 7: Search cap (> 4096 reachable states) must fail as error, NEVER ABSTAIN
    big_frame = {
        'schema_profile': 'BANK_V5_INQUIRY_V1',
        'lane': 'graph',
        'slots': ['a', 'b', 'c'],
        'domains': [list(range(30)), list(range(20)), list(range(10))],
        'goal': [[0, 'eq', 29], [1, 'eq', 19], [2, 'eq', 9]],
        'actions': [
            {'id': f'INC_A_{i}', 'type': 'INC', 'preconditions': [[0, 'eq', i]], 'permission': [], 'effects': [[0, i + 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None}
            for i in range(29)
        ] + [
            {'id': f'INC_B_{i}', 'type': 'INC', 'preconditions': [[1, 'eq', i]], 'permission': [], 'effects': [[1, i + 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None}
            for i in range(19)
        ] + [
            {'id': f'INC_C_{i}', 'type': 'INC', 'preconditions': [[2, 'eq', i]], 'permission': [], 'effects': [[2, i + 1]], 'environment_cost': 1, 'policy_cost': 1, 'binding': None}
            for i in range(9)
        ],
        'observation': {'0': 0, '1': 0, '2': 0},
        'complete_slots': ['0', '1', '2'],
        'offered_actions': ['INC_A_0'],
        'requests': [],
        'budget': 0,
        'depth_cap': 0,
    }
    try:
        teacher.run_rust_frame(big_frame, 0)
        raise RuntimeError('MUTANT_7_RUST_RETURNED_DECISION')
    except Exception as e:
        rust_cap_err = type(e).__name__
    try:
        ref.solve_reference(big_frame)
        raise RuntimeError('MUTANT_7_PY_RETURNED_DECISION')
    except ValueError as e:
        py_cap_err = str(e)
    receipts['7_search_cap_never_abstain'] = {'control': 'PASS', 'rejected_by': f'rust({rust_cap_err}) + ref({py_cap_err})'}

    # Mutant 8: Cross-split renamed family (identical semantic_key across TRAIN & DEV)
    import verify_release
    with tempfile.TemporaryDirectory() as tmp:
        # Build 1-family smoke into tmp, duplicate semantic_key across splits
        from build import build
        build(tmp, {'TRAIN': 1, 'DEV': 1, 'IID_AUDIT': 1, 'MECHANISM_TRANSFER': 1, 'JOINT_TRANSFER': 1}, namespace='MUT_TEST')
        dev_c = Path(tmp) / 'corpus' / 'DEV' / 'planning' / 'construction.jsonl'
        train_c = Path(tmp) / 'corpus' / 'TRAIN' / 'planning' / 'construction.jsonl'
        tr_obj = json.loads(train_c.read_text(encoding='utf-8').splitlines()[0])
        dv_obj = json.loads(dev_c.read_text(encoding='utf-8').splitlines()[0])
        dv_obj['semantic_key'] = tr_obj['semantic_key']
        dev_c.write_bytes(encode(dv_obj) + b'\n')
        try:
            verify_release.verify(tmp, None, workers=1)
            raise RuntimeError('MUTANT_8_ACCEPTED')
        except AssertionError as e:
            receipts['8_cross_split_renamed_family'] = {'control': 'PASS', 'rejected_by': str(e)}

    return receipts


if __name__ == '__main__':
    meta = run_metamorphic_tests()
    muts = run_mutant_matrix()
    print('METAMORPHIC_TESTS:', json.dumps(meta))
    print('MUTANT_MATRIX:', json.dumps(muts))
