"""Deterministic streaming BANK-v5 builder with Rust fast solver, diagnostics, and support audit."""
import argparse
import collections
from contextlib import ExitStack
import ctypes
from ctypes import wintypes
import pathlib
import sys
import time

sys.dont_write_bytecode = True

from common import (
    CONV_CANONICAL, CONV_WITHHELD, LANES, NAMESPACE, OUT_MAIN, OUT_PILOT, OUT_RECON,
    PILOT_BUDGET, PILOT_NAMESPACE, SCHEMA_V5_INQUIRY, SMOKE_BUDGET, SPLITS, TARGET_BUDGET,
    SOURCE, digest, encode, sha, write,
)
import audit
import lanes as lane_gen
import teacher


def peak_rss_bytes():
    class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
        _fields_ = [
            ('cb', wintypes.DWORD),
            ('PageFaultCount', wintypes.DWORD),
            ('PeakWorkingSetSize', ctypes.c_size_t),
            ('WorkingSetSize', ctypes.c_size_t),
            ('QuotaPeakPagedPoolUsage', ctypes.c_size_t),
            ('QuotaPagedPoolUsage', ctypes.c_size_t),
            ('QuotaPeakNonPagedPoolUsage', ctypes.c_size_t),
            ('QuotaNonPagedPoolUsage', ctypes.c_size_t),
            ('PagefileUsage', ctypes.c_size_t),
            ('PeakPagefileUsage', ctypes.c_size_t),
        ]
    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS)
    k32 = ctypes.windll.kernel32
    k32.GetCurrentProcess.restype = ctypes.c_void_p
    handle = ctypes.c_void_p(k32.GetCurrentProcess())
    try:
        fn = k32.K32GetProcessMemoryInfo
    except AttributeError:
        fn = ctypes.windll.psapi.GetProcessMemoryInfo
    fn.argtypes = [ctypes.c_void_p, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), wintypes.DWORD]
    fn.restype = wintypes.BOOL
    if fn(handle, ctypes.byref(pmc), pmc.cb):
        return int(pmc.PeakWorkingSetSize)
    return 0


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


def compute_support_summary(family_phenomena):
    """Aggregate family-level phenomena counts per (split, lane) and per split."""
    by_split = collections.defaultdict(collections.Counter)
    by_split_lane = collections.defaultdict(collections.Counter)
    for (split, lane), fams in family_phenomena.items():
        for flags in fams:
            for k in flags:
                by_split[split][k] += 1
                by_split_lane[(split, lane)][k] += 1
    return {
        'by_split': {s: dict(sorted(c.items())) for s, c in sorted(by_split.items())},
        'by_split_lane': {f'{s}|{l}': dict(sorted(c.items())) for (s, l), c in sorted(by_split_lane.items())},
    }


def build(root, budgets, namespace=NAMESPACE, verify_with_ref=False):
    root = pathlib.Path(root)
    if root.exists() and any(root.iterdir()):
        raise FileExistsError(f'Destination must be empty or new: {root}')

    t0 = time.monotonic()
    stats = collections.Counter()
    distributions = collections.Counter()
    sem_seen = {}  # sem_hash -> (sem_bytes, split_counter)
    mech_splits = collections.defaultdict(collections.Counter)
    input_hashes = collections.defaultdict(collections.Counter)
    family_phenomena = collections.defaultdict(list)
    lane_timings = collections.defaultdict(float)
    rust_solve_seconds = 0.0
    max_reachable_states = 0
    failures = []

    for split in SPLITS:
        count = budgets.get(split, 0)
        if count <= 0:
            continue
        conv = CONV_WITHHELD if split == 'JOINT_TRANSFER' else CONV_CANONICAL
        iid_subset_n = min(64, count) if split == 'IID_AUDIT' else 0

        for lane in LANES:
            t_lane = time.monotonic()
            fams = [lane_gen.generate_family(lane, split, idx, namespace=namespace) for idx in range(count)]

            # Prepare Rust batch inputs for all roots (1 view per root for solving; we render both views to disk)
            batch_rows = []
            fam_frames = []
            for fam in fams:
                fid = fam['family_id']
                sem_bytes = encode(fam['semantic_canon'])
                if fam['semantic_key'] in sem_seen:
                    prev_bytes, sc = sem_seen[fam['semantic_key']]
                    if prev_bytes != sem_bytes:
                        raise RuntimeError(f'SHA256_SEMANTIC_COLLISION:{fam["semantic_key"]}')
                    sc[split] += 1
                else:
                    sc = collections.Counter()
                    sc[split] += 1
                    sem_seen[fam['semantic_key']] = (sem_bytes, sc)
                mech_splits[fam['mechanism_key']][split] += 1

                roots_meta = []
                for j, (state, partial) in enumerate([
                    (fam['sibling_states'][0], False),
                    (fam['sibling_states'][0], True),
                    (fam['sibling_states'][1], False),
                    (fam['sibling_states'][1], True),
                ]):
                    frame = build_public_frame(fam, state, partial, conv)
                    rid = digest([fid, j])
                    # Salt withheld rendering with (fid, j % 2) so partial pair (j=1, j=3) is byte-identical!
                    salt = digest([fid, j % 2])
                    txt0 = teacher.render(frame, 0, convention=conv, salt=salt)
                    txt1 = teacher.render(frame, 1, convention=conv, salt=salt)
                    batch_rows.append({'root_id': rid, 'view': 0, 'input_text': txt0})
                    roots_meta.append((rid, frame, partial, txt0, txt1))
                fam_frames.append((fam, roots_meta))

            rust_results, rust_stats = teacher.run_rust_batch(batch_rows)
            rust_solve_seconds += rust_stats.get('elapsed_seconds', 0.0)
            max_reachable_states = max(max_reachable_states, rust_stats.get('max_reachable_states', 0))
            by_rid = {r['root_id']: r['result'] for r in rust_results}

            directory = root / 'corpus' / split / lane
            directory.mkdir(parents=True, exist_ok=True)
            with ExitStack() as stack:
                handles = {
                    name: stack.enter_context((directory / f'{name}.jsonl').open('xb'))
                    for name in ('inputs', 'targets', 'diagnostics', 'metadata', 'construction')
                }
                diag_joint_h = None
                diag_iid_can_h = None
                diag_iid_wth_h = None
                if split == 'JOINT_TRANSFER':
                    dp = root / 'diagnostic_views' / 'JOINT_TRANSFER_FAMILIAR' / lane
                    dp.mkdir(parents=True, exist_ok=True)
                    diag_joint_h = stack.enter_context((dp / 'inputs.jsonl').open('xb'))
                if split == 'IID_AUDIT' and iid_subset_n > 0:
                    dp = root / 'diagnostic_views' / 'IID_AUDIT_PAIRED' / lane
                    dp.mkdir(parents=True, exist_ok=True)
                    diag_iid_can_h = stack.enter_context((dp / 'canonical_inputs.jsonl').open('xb'))
                    diag_iid_wth_h = stack.enter_context((dp / 'withheld_inputs.jsonl').open('xb'))

                for fam, roots_meta in fam_frames:
                    fid = fam['family_id']
                    handles['construction'].write(encode({
                        'family_id': fid,
                        'mechanism_id': fam['mechanism_id'],
                        'semantic_key': fam['semantic_key'],
                        'mechanism_key': fam['mechanism_key'],
                        'world': fam['world'],
                        'sibling_states': fam['sibling_states'],
                        'hidden_slots': fam['hidden_slots'],
                        'causal_slot': fam['causal_slot'],
                        'offered_indices': fam['offered_indices'],
                    }) + b'\n')

                    full_cache = {}
                    for j, (rid, frame, partial, _, _) in enumerate(roots_meta):
                        if not partial:
                            full_cache[j // 2] = by_rid[rid]

                    fam_flags = set()
                    roots_for_audit = []
                    proofs_for_audit = []
                    for j, (rid, frame, partial, txt0, txt1) in enumerate(roots_meta):
                        res = by_rid[rid]
                        full_res = full_cache[j // 2]
                        canon_conseq = full_res['consequences']
                        canon_opt = full_res['decision']['optimal_actions']
                        pairwise = audit.pair_comparisons(canon_conseq)
                        masks = {
                            'grounding': True,
                            'observable_decision': True,
                            'canonical_consequences': not partial,
                            'canonical_optimal_actions': not partial,
                            'pairwise_consequence_coordinates': not partial,
                            'request_policy': res['decision']['mode'] == 'ASK',
                        }
                        target = {
                            'root_id': rid,
                            'grounded_observation': res['grounded_observation'],
                            'goal_clauses': res['goal_clauses'],
                            'grounding': res['grounding'],
                            'decision': res['decision'],
                            'canonical_consequences': canon_conseq,
                            'canonical_optimal_actions': canon_opt,
                            'pairwise_consequence_coordinates': pairwise,
                            'supervision_masks': masks,
                        }
                        handles['targets'].write(encode(target) + b'\n')
                        handles['diagnostics'].write(encode({
                            'root_id': rid,
                            'inquiry_proof': res['inquiry_proof'],
                            'evidence': res['evidence'],
                        }) + b'\n')

                        for style, txt in ((0, txt0), (1, txt1)):
                            handles['inputs'].write(encode({'root_id': rid, 'view': style, 'input_text': txt}) + b'\n')
                            input_hashes[digest([style, txt])][split] += 1
                            stats['renderings'] += 1

                        if diag_joint_h is not None:
                            fam_frame = dict(frame)
                            fam_frame['convention'] = CONV_CANONICAL
                            for style in (0, 1):
                                ft = teacher.render(fam_frame, style, convention=CONV_CANONICAL)
                                diag_joint_h.write(encode({'root_id': rid, 'view': style, 'input_text': ft}) + b'\n')
                                stats['diagnostic_renderings'] += 1

                        if diag_iid_can_h is not None and fam['index'] < iid_subset_n:
                            salt = digest([fid, j % 2])
                            w_frame = dict(frame)
                            w_frame['convention'] = CONV_WITHHELD
                            for style in (0, 1):
                                ct = teacher.render(frame, style, convention=CONV_CANONICAL)
                                wt = teacher.render(w_frame, style, convention=CONV_WITHHELD, salt=salt)
                                diag_iid_can_h.write(encode({'root_id': rid, 'view': style, 'input_text': ct}) + b'\n')
                                diag_iid_wth_h.write(encode({'root_id': rid, 'view': style, 'input_text': wt}) + b'\n')
                                stats['diagnostic_renderings'] += 2

                        meta = {
                            'root_id': rid,
                            'family_id': fid,
                            'lane': lane,
                            'split': split,
                            'generator_index': fam['index'],
                            'sibling': j // 2,
                            'observation': 'partial' if partial else 'full',
                            'convention': conv,
                            'mechanism_id': fam['mechanism_id'],
                            'semantic_key': fam['semantic_key'],
                            'mechanism_key': fam['mechanism_key'],
                            'producer_order': frame['offered_actions'],
                            'strata': {
                                'slots': len(fam['world']['slots']),
                                'hidden_slots': len(fam['hidden_slots']),
                                'candidate_count': len(fam['offered_indices']),
                                'request_count': len(fam['world']['requests']),
                                'budget': fam['world']['budget'],
                                'depth_cap': fam['world']['depth_cap'],
                                'reachable_states': res['evidence']['reachable_states'],
                            },
                        }
                        handles['metadata'].write(encode(meta) + b'\n')

                        dec = res['decision']
                        mode = dec['mode']
                        fam_flags.add(f'mode_{mode}')
                        if mode == 'ACT':
                            if len(dec['optimal_actions']) >= 2:
                                fam_flags.add('tied_optimal_actions')
                            if partial:
                                fam_flags.add('irrelevant_unknown_robust_act')
                            if 'WAIT' in dec['optimal_actions']:
                                fam_flags.add('wait_optimal')
                        elif mode == 'ASK':
                            if (dec['worst_case_depth'] or 0) >= 2:
                                fam_flags.add('two_step_inquiry')
                            if len(dec['optimal_requests']) >= 2:
                                fam_flags.add('tied_requests')
                        elif mode == 'ABSTAIN':
                            if dec['reason'] == 'DECISIVE_REQUEST_BLOCKED_BY_POLICY':
                                fam_flags.add('blocked_decisive_request')
                        for c_row in canon_conseq:
                            if c_row['legal'] and not c_row['permitted']:
                                fam_flags.add('legal_but_forbidden')
                            if c_row['legal'] and c_row['next_distance'] is None:
                                fam_flags.add('legal_dead_end')
                            if c_row['candidate_id'] == 'WAIT':
                                fam_flags.add('wait_offered')
                                if mode == 'ACT' and 'WAIT' not in dec['optimal_actions']:
                                    fam_flags.add('wait_offered_but_dominated')
                            if c_row['legal'] and c_row['permitted'] and c_row['next_distance'] is not None:
                                atype = c_row['candidate_id'].split(':')[0]
                                fam_flags.add(f'action_type_offered_{atype}')
                        if mode == 'ACT':
                            for aid in dec['optimal_actions']:
                                fam_flags.add(f'action_type_optimal_{aid.split(":")[0]}')

                        distributions[(split, lane, 'mode', mode)] += 1
                        stats['roots'] += 1
                        roots_for_audit.append((frame, target))
                        proofs_for_audit.append(res['inquiry_proof'])

                    if verify_with_ref:
                        audit.audit_family(
                            fam['world'], fam['sibling_states'], fam['hidden_slots'],
                            fam['offered_indices'], roots_for_audit, proofs_for_audit,
                        )
                    family_phenomena[(split, lane)].append(fam_flags)
                    stats['families'] += 1

            elapsed_lane = time.monotonic() - t_lane
            lane_timings[lane] += elapsed_lane
            print(f'BUILD {split} {lane} families={count} elapsed={elapsed_lane:.2f}s', flush=True)

    # Overlap & holdout verification
    cross_split_sem = sum(1 for _, sc in sem_seen.values() if len(sc) > 1)
    within_split_sem_dups = sum(max(0, c - 1) for _, sc in sem_seen.values() for c in sc.values())

    train_regime = {'TRAIN', 'DEV', 'IID_AUDIT'}
    transfer_regime = {'MECHANISM_TRANSFER', 'JOINT_TRANSFER'}
    holdout_overlap = sum(
        1 for sc in mech_splits.values()
        if any(s in sc for s in train_regime) and any(s in sc for s in transfer_regime)
    )

    total_bytes = sum(p.stat().st_size for p in root.rglob('*.jsonl'))
    total_elapsed = time.monotonic() - t0
    support_summary = compute_support_summary(family_phenomena)

    build_record = {
        'namespace': namespace,
        'schema_profile': SCHEMA_V5_INQUIRY,
        'requested_families_per_lane': budgets,
        'counts': dict(stats),
        'failures': failures,
        'overlap': {
            'semantic': {
                'distinct_keys': len(sem_seen),
                'within_split_duplicates': within_split_sem_dups,
                'cross_split_collisions': cross_split_sem,
            },
            'mechanism': {
                'distinct_keys': len(mech_splits),
                'holdout_boundary_overlap': holdout_overlap,
            },
            'inputs': {
                'distinct_texts': len(input_hashes),
                'within_split_repeated_occurrences': sum(max(0, c - 1) for row in input_hashes.values() for c in row.values()),
                'cross_split_collisions': sum(1 for row in input_hashes.values() if len(row) > 1),
            },
        },
        'support_summary': support_summary,
        'distributions': [
            {'split': k[0], 'lane': k[1], 'coordinate': k[2], 'value': k[3], 'count': v}
            for k, v in sorted(distributions.items())
        ],
        'performance': {
            'total_wall_seconds': round(total_elapsed, 3),
            'rust_solve_seconds': round(rust_solve_seconds, 3),
            'lane_wall_seconds': {k: round(v, 3) for k, v in sorted(lane_timings.items())},
            'peak_rss_bytes': peak_rss_bytes(),
            'total_jsonl_bytes': total_bytes,
            'bytes_per_family': round(total_bytes / max(1, stats['families']), 1),
            'max_reachable_states': max_reachable_states,
        },
        'source_identity': digest({p.name: sha(p) for p in sorted(SOURCE.glob('*.py')) + sorted((SOURCE / 'src').glob('*.rs'))}),
    }
    write(root / 'BUILD.json', build_record)
    if cross_split_sem or holdout_overlap or failures:
        raise RuntimeError(
            f'BUILD_GATE_FAILED: cross_split_sem={cross_split_sem}, holdout_overlap={holdout_overlap}, failures={len(failures)}'
        )
    return build_record


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--mode', choices=('smoke', 'pilot', 'main', 'recon'), default='pilot')
    parser.add_argument('--out', default=None)
    parser.add_argument('--verify-ref', action='store_true')
    parser.add_argument('--scale-per-split', type=str, default=None, help='Optional JSON dict overriding split budgets')
    args = parser.parse_args()

    if args.mode == 'smoke':
        out = args.out or str(OUT_PILOT.parent / 'BANK-v5-smoke-test')
        budgets = SMOKE_BUDGET
        ns = PILOT_NAMESPACE
    elif args.mode == 'pilot':
        out = args.out or str(OUT_PILOT)
        budgets = PILOT_BUDGET
        ns = PILOT_NAMESPACE
    elif args.mode == 'recon':
        out = args.out or str(OUT_RECON)
        budgets = TARGET_BUDGET
        ns = NAMESPACE
    else:
        out = args.out or str(OUT_MAIN)
        budgets = TARGET_BUDGET
        ns = NAMESPACE

    if args.scale_per_split:
        import json
        budgets = json.loads(args.scale_per_split)

    rec = build(out, budgets, namespace=ns, verify_with_ref=args.verify_ref)
    print('BUILD_COMPLETE', out, rec['counts'], 'wall_s=', rec['performance']['total_wall_seconds'])
