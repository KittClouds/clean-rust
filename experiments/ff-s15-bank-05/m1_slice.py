"""Milestone 0-1 vertical slice verification: planning + inspection_routing + mutants."""
import copy
import sys

sys.dont_write_bytecode = True

from common import CONV_CANONICAL, CONV_WITHHELD, SCHEMA_V5_INQUIRY, digest
import audit
import golden
import lanes
import reference as ref
import teacher


def build_public_frame(fam, state, partial, convention):
    w = fam['world']
    hidden = set(fam['hidden_slots']) if partial else set()
    obs = {str(i): v for i, v in enumerate(state) if i not in hidden}
    frame = {
        'schema_profile': SCHEMA_V5_INQUIRY,
        'convention': convention,
        'lane': w['lane'],
        'slots': w['slots'],
        'domains': w['domains'],
        'goal': w['goal'],
        'actions': w['actions'],
        'observation': obs,
        'complete_slots': sorted(obs, key=int),
        'offered_actions': [w['actions'][i]['id'] for i in fam['offered_indices']],
        'requests': w['requests'],
        'budget': w['budget'],
        'depth_cap': w['depth_cap'],
    }
    for opt in ('validity', 'clock', 'scheduled', 'api_schema', 'geometry', 'graph_edges'):
        if w.get(opt) is not None:
            frame[opt] = w[opt]
    return frame


def run_slice():
    families = []
    for lane in ('planning', 'inspection_routing'):
        for split in ('TRAIN', 'MECHANISM_TRANSFER', 'JOINT_TRANSFER'):
            for idx in range(4):
                families.append(lanes.generate_family(lane, split, idx))

    rows = []
    fam_frames = []
    for fam in families:
        conv = CONV_WITHHELD if fam['split'] == 'JOINT_TRANSFER' else CONV_CANONICAL
        f_roots = []
        for j, (state, partial) in enumerate([
            (fam['sibling_states'][0], False),
            (fam['sibling_states'][0], True),
            (fam['sibling_states'][1], False),
            (fam['sibling_states'][1], True),
        ]):
            frame = build_public_frame(fam, state, partial, conv)
            rid = digest([fam['family_id'], j])
            f_roots.append((rid, frame, partial))
            for view in (0, 1):
                txt = teacher.render(frame, view, convention=conv, salt=rid)
                # Lossless round-trip check
                parsed = ref.parse_public_frame(txt, view)
                assert parsed['observation'] == frame['observation']
                assert parsed['offered_actions'] == frame['offered_actions']
                rows.append({'root_id': rid, 'view': view, 'input_text': txt})
        fam_frames.append((fam, f_roots))

    rust_results, stats = teacher.run_rust_batch(rows)
    by_rv = {(r['root_id'], r['view']): r['result'] for r in rust_results}
    assert len(by_rv) == len(rows)

    modes = {'ACT': 0, 'ASK': 0, 'ABSTAIN': 0}
    for fam, f_roots in fam_frames:
        # Check view 0 == view 1 and build target records for audit
        roots_for_audit = []
        full_cache = {}
        for j, (rid, frame, partial) in enumerate(f_roots):
            res0 = by_rv[(rid, 0)]
            res1 = by_rv[(rid, 1)]
            assert res0 == res1, f'VIEW_MISMATCH:{rid}'
            if not partial:
                full_cache[j // 2] = res0
        for j, (rid, frame, partial) in enumerate(f_roots):
            res = by_rv[(rid, 0)]
            full_res = full_cache[j // 2]
            canon_opt = full_res['decision']['optimal_actions']
            target = {
                'grounded_observation': res['grounded_observation'],
                'goal_clauses': res['goal_clauses'],
                'grounding': res['grounding'],
                'decision': res['decision'],
                'canonical_consequences': full_res['consequences'],
                'canonical_optimal_actions': canon_opt,
                'supervision_masks': {
                    'grounding': True,
                    'observable_decision': True,
                    'canonical_consequences': not partial,
                    'canonical_optimal_actions': not partial,
                    'pairwise_consequence_coordinates': not partial,
                },
            }
            roots_for_audit.append((frame, target))
            modes[res['decision']['mode']] += 1
        audit.audit_family(fam['world'], fam['sibling_states'], fam['hidden_slots'], fam['offered_indices'], roots_for_audit)

    # First deliberate mutant failure check
    fam0, f_roots0 = fam_frames[0]
    res0_full = by_rv[(f_roots0[0][0], 0)]
    res0_part = by_rv[(f_roots0[1][0], 0)]
    res2_full = by_rv[(f_roots0[2][0], 0)]
    res2_part = by_rv[(f_roots0[3][0], 0)]
    fulls = [res0_full, res0_full, res2_full, res2_full]
    mut_roots = []
    for j, (rid, frame, partial) in enumerate(f_roots0):
        res = by_rv[(rid, 0)]
        mut_roots.append((frame, {
            'grounded_observation': res['grounded_observation'],
            'goal_clauses': res['goal_clauses'],
            'grounding': res['grounding'],
            'decision': copy.deepcopy(res['decision']),
            'canonical_consequences': fulls[j]['consequences'],
            'canonical_optimal_actions': fulls[j]['decision']['optimal_actions'],
            'supervision_masks': {
                'grounding': True,
                'observable_decision': True,
                'canonical_consequences': not partial,
                'canonical_optimal_actions': not partial,
                'pairwise_consequence_coordinates': not partial,
            },
        }))
    # Mutant 1: corrupt mode on root 0
    mut1 = copy.deepcopy(mut_roots)
    mut1[0][1]['decision']['mode'] = 'CORRUPT'
    try:
        audit.audit_family(fam0['world'], fam0['sibling_states'], fam0['hidden_slots'], fam0['offered_indices'], mut1)
        raise RuntimeError('MUTANT_1_NOT_REJECTED')
    except AssertionError as exc:
        mutant1_err = str(exc)

    # Mutant 2: leak canonical_consequences mask on partial root 1
    mut2 = copy.deepcopy(mut_roots)
    mut2[1][1]['supervision_masks']['canonical_consequences'] = True
    try:
        audit.audit_family(fam0['world'], fam0['sibling_states'], fam0['hidden_slots'], fam0['offered_indices'], mut2)
        raise RuntimeError('MUTANT_2_NOT_REJECTED')
    except AssertionError as exc:
        mutant2_err = str(exc)

    return {
        'families_checked': len(fam_frames),
        'roots_checked': len(fam_frames) * 4,
        'views_checked': len(rows),
        'mode_counts': modes,
        'rust_batch_stats': stats,
        'mutant_rejections': [mutant1_err, mutant2_err],
    }


if __name__ == '__main__':
    golden_res = golden.run_golden_suite()
    v4_n = golden.run_v4_compat_check()
    slice_res = run_slice()
    print('M0-M1 VERTICAL SLICE PASS')
    print('GOLDEN:', len(golden_res), 'V4_COMPAT:', v4_n)
    print('SLICE:', slice_res)
