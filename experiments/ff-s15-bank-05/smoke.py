"""One-command clean-checkout public smoke test for BANK-v5."""
import json
import sys

sys.dont_write_bytecode = True

import golden
import lanes
import reference as ref
import teacher


def main():
    print('1. Verifying parent V4 bindings and running Golden Cases 1-3...')
    g = golden.run_golden_suite()
    v4 = golden.run_v4_compat_check(limit=14)
    print(f'   Golden suite: {len(g)} checks PASS; V4 compat: {v4["v4_compat_roots"]} roots PASS, aligned V5: {v4["aligned_v5_agreed"]} PASS')

    print('2. Running public-only inspection_routing smoke case through Rust fast engine & Python reference...')
    fam = lanes.generate_family('inspection_routing', 'DEV', 1)
    w = fam['world']
    hidden = set(fam['hidden_slots'])
    state = fam['sibling_states'][0]
    obs = {str(i): v for i, v in enumerate(state) if i not in hidden}
    frame = {
        'schema_profile': 'BANK_V5_INQUIRY_V1',
        'convention': 'CANONICAL_TYPED_V1',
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
    rust_res = teacher.run_rust_frame(frame, view=0)
    ref_res = ref.solve_reference(frame)
    assert rust_res['decision'] == ref_res['decision']
    print('   Smoke frame decision:', json.dumps(rust_res['decision']))
    print('SMOKE_TEST_PASS')


if __name__ == '__main__':
    main()
