"""Fresh-process independent release verifier & replay auditor for BANK-v5."""
import argparse
import collections
from concurrent.futures import ProcessPoolExecutor
import json
import pathlib
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True

from common import (
    CONV_CANONICAL, CONV_WITHHELD, LANES, SPLITS,
    digest, encode, read, sha, write,
)
import audit
import loader
import reference as ref


def _iter_canonical(path):
    with pathlib.Path(path).open('rb') as f:
        for raw in f:
            obj = json.loads(raw)
            audit.check(encode(obj) + b'\n' == raw, f'CANONICAL_RECORD:{path.name}')
            yield obj


def _verify_cell(args):
    root_str, split, lane, expected_count, namespace = args
    root = pathlib.Path(root_str)
    folder = root / 'corpus' / split / lane
    inputs = iter(_iter_canonical(folder / 'inputs.jsonl'))
    targets = iter(_iter_canonical(folder / 'targets.jsonl'))
    diags = iter(_iter_canonical(folder / 'diagnostics.jsonl'))
    metas = iter(_iter_canonical(folder / 'metadata.jsonl'))

    sem_keys = set()
    mech_keys = set()
    input_counts = collections.Counter()
    fam_count = 0
    root_count = 0

    for c_rec in _iter_canonical(folder / 'construction.jsonl'):
        fid = c_rec['family_id']
        audit.check(fid == digest([namespace, split, lane, fam_count]), 'FAMILY_ID_PROSPECTIVE')
        sem_keys.add(c_rec['semantic_key'])
        mech_keys.add(c_rec['mechanism_key'])

        roots_for_audit = []
        proofs_for_audit = []
        for j in range(4):
            tgt = next(targets)
            diag = next(diags)
            meta = next(metas)
            rid = digest([fid, j])
            audit.check(tgt['root_id'] == rid, 'ROOT_ID_TARGET')
            audit.check(diag['root_id'] == rid, 'ROOT_ID_DIAG')
            audit.check(meta['root_id'] == rid, 'ROOT_ID_META')
            audit.check(meta['family_id'] == fid and meta['split'] == split and meta['lane'] == lane, 'META_JOIN')

            frames = []
            for style in (0, 1):
                row = next(inputs)
                audit.check(row['root_id'] == rid and row['view'] == style, 'INPUT_JOIN')
                frames.append(ref.parse_public_frame(row['input_text'], style))
                input_counts[digest([style, row['input_text']])] += 1
            audit.check(frames[0] == frames[1], 'VIEW_EQUIVALENCE')

            roots_for_audit.append((frames[0], tgt))
            proofs_for_audit.append(diag['inquiry_proof'])
            root_count += 1

        audit.audit_family(
            c_rec['world'], c_rec['sibling_states'], c_rec['hidden_slots'],
            c_rec['offered_indices'], roots_for_audit, proofs_for_audit,
        )
        fam_count += 1

    audit.check(fam_count == expected_count, f'CELL_COUNT:{split}:{lane}')
    for name, it in (('inputs', inputs), ('targets', targets), ('diagnostics', diags), ('metadata', metas)):
        audit.check(next(it, None) is None, f'EXTRA_ROWS:{name}')

    # Verify diagnostic_views if applicable
    diag_views_checked = 0
    if split == 'JOINT_TRANSFER':
        j_path = root / 'diagnostic_views' / 'JOINT_TRANSFER_FAMILIAR' / lane / 'inputs.jsonl'
        audit.check(j_path.exists(), 'MISSING_JOINT_FAMILIAR_VIEW')
        for row in _iter_canonical(j_path):
            f = ref.parse_public_frame(row['input_text'], row['view'])
            audit.check(f.get('convention', CONV_CANONICAL) == CONV_CANONICAL, 'JOINT_FAMILIAR_CONV')
            diag_views_checked += 1
    if split == 'IID_AUDIT':
        c_path = root / 'diagnostic_views' / 'IID_AUDIT_PAIRED' / lane / 'canonical_inputs.jsonl'
        w_path = root / 'diagnostic_views' / 'IID_AUDIT_PAIRED' / lane / 'withheld_inputs.jsonl'
        audit.check(c_path.exists() and w_path.exists(), 'MISSING_IID_PAIRED_VIEW')
        for cr, wr in zip(_iter_canonical(c_path), _iter_canonical(w_path)):
            audit.check(cr['root_id'] == wr['root_id'] and cr['view'] == wr['view'], 'IID_PAIRED_ALIGN')
            cf = ref.parse_public_frame(cr['input_text'], cr['view'])
            wf = ref.parse_public_frame(wr['input_text'], wr['view'])
            cf.pop('convention', None)
            wf.pop('convention', None)
            cf_actions = sorted(cf['actions'], key=lambda a: a['id'])
            wf_actions = sorted(wf['actions'], key=lambda a: a['id'])
            cf['actions'] = cf_actions
            wf['actions'] = wf_actions
            audit.check(cf == wf, 'IID_PAIRED_LOSSLESS_EQUIV')
            diag_views_checked += 2

    return {
        'split': split,
        'lane': lane,
        'families': fam_count,
        'roots': root_count,
        'diag_views_checked': diag_views_checked,
        'sem_keys': list(sem_keys),
        'mech_keys': list(mech_keys),
        'input_counts': dict(input_counts),
    }


def verify_loader_all_stages(root, split, lane):
    root = pathlib.Path(root)
    # 1. Check all 5 entry points on corpus
    g_rows = list(loader.load(root, split, lane, 'observation_to_grounding'))
    c_rows = list(loader.load(root, split, lane, 'gold_grounding_to_consequence'))
    d_rows = list(loader.load(root, split, lane, 'gold_consequence_to_decision'))
    i_rows = list(loader.load(root, split, lane, 'integrated'))
    audit.check(len(g_rows) == len(i_rows), 'LOADER_OBS_INTEGRATED_LEN')
    audit.check(len(c_rows) * 2 == len(i_rows), 'LOADER_CONSEQ_FULL_ONLY_LEN')
    audit.check(len(d_rows) * 2 == len(i_rows), 'LOADER_DEC_FULL_ONLY_LEN')
    # Check partial rows mask canonical_consequences
    for idx, (_, lbl) in enumerate(i_rows):
        is_partial = (idx // 2) % 2 == 1
        audit.check(('canonical_consequences' in lbl) == (not is_partial), 'LOADER_MASK_CHECK')
    # Check diagnostic opt-in gating
    try:
        list(loader.load(root, split, lane, 'belief_state_to_request_policy', allow_diagnostic=False))
        raise AssertionError('BELIEF_POLICY_MUST_REQUIRE_DIAGNOSTIC_OPT_IN')
    except PermissionError:
        pass
    b_rows = list(loader.load(root, split, lane, 'belief_state_to_request_policy', allow_diagnostic=True))
    audit.check(len(b_rows) == len(i_rows), 'LOADER_BELIEF_LEN')

    # 2. Exercise integrated with targets.jsonl & diagnostics.jsonl deleted in temp copy
    with tempfile.TemporaryDirectory() as tmp:
        tmp_cell = pathlib.Path(tmp) / 'corpus' / split / lane
        tmp_cell.mkdir(parents=True)
        shutil.copy2(root / 'corpus' / split / lane / 'inputs.jsonl', tmp_cell / 'inputs.jsonl')
        pub_rows = list(loader.load(tmp, split, lane, 'integrated'))
        audit.check(len(pub_rows) == len(i_rows), 'LOADER_PUBLIC_ONLY_LEN')
        audit.check(all(not lbl['targets_available'] for _, lbl in pub_rows), 'LOADER_PUBLIC_ONLY_FLAG')


def verify(root, output_path, workers=8):
    root = pathlib.Path(root)
    build_meta = read(root / 'BUILD.json')
    budgets = build_meta['requested_families_per_lane']
    namespace = build_meta['namespace']

    tasks = [
        (str(root), split, lane, budgets[split], namespace)
        for split in SPLITS
        if budgets.get(split, 0) > 0
        for lane in LANES
    ]
    # Schedule largest cells first for balanced parallel replay
    tasks_exec = sorted(tasks, key=lambda t: (t[3], t[2] == 'sokoban'), reverse=True)
    if workers > 1:
        with ProcessPoolExecutor(max_workers=workers) as pool:
            res_map = {(r['split'], r['lane']): r for r in pool.map(_verify_cell, tasks_exec)}
        results = [res_map[(t[1], t[2])] for t in tasks]
    else:
        results = [_verify_cell(t) for t in tasks]

    sem_splits = collections.defaultdict(set)
    mech_splits = collections.defaultdict(set)
    input_splits = collections.defaultdict(collections.Counter)
    total_fams = 0
    total_roots = 0
    for res in results:
        sp = res['split']
        total_fams += res['families']
        total_roots += res['roots']
        for k in res['sem_keys']:
            sem_splits[k].add(sp)
        for k in res['mech_keys']:
            mech_splits[k].add(sp)
        for h, c in res['input_counts'].items():
            input_splits[h][sp] += c
        print(f'REPLAY PASS {sp} {res["lane"]} families={res["families"]} roots={res["roots"]}', flush=True)

    cross_sem = sum(1 for s in sem_splits.values() if len(s) > 1)
    audit.check(cross_sem == 0, f'CROSS_SPLIT_SEMANTIC_COLLISION:{cross_sem}')
    train_reg = {'TRAIN', 'DEV', 'IID_AUDIT'}
    trans_reg = {'MECHANISM_TRANSFER', 'JOINT_TRANSFER'}
    holdout_ov = sum(1 for s in mech_splits.values() if (s & train_reg) and (s & trans_reg))
    audit.check(holdout_ov == 0, f'HOLDOUT_MECHANISM_OVERLAP:{holdout_ov}')
    cross_inp = sum(1 for r in input_splits.values() if len(r) > 1)
    audit.check(cross_inp == 0, f'CROSS_SPLIT_INPUT_OVERLAP:{cross_inp}')

    # Verify loader on representative splits/lanes
    verify_loader_all_stages(root, 'DEV', 'inspection_routing')
    verify_loader_all_stages(root, 'JOINT_TRANSFER', 'resource_scheduling')

    manifest = {
        str(p.relative_to(root)).replace('\\', '/'): {'sha256': sha(p), 'bytes': p.stat().st_size}
        for p in sorted((root / 'corpus').rglob('*.jsonl')) + sorted((root / 'diagnostic_views').rglob('*.jsonl'))
    }
    expected = build_meta['counts']
    audit.check(total_fams == expected['families'], 'TOTAL_FAMILIES')
    audit.check(total_roots == expected['roots'], 'TOTAL_ROOTS')

    receipt = {
        'status': 'PASS',
        'verified_root': str(root),
        'families': total_fams,
        'roots': total_roots,
        'cross_split_semantic_collisions': cross_sem,
        'holdout_mechanism_overlap': holdout_ov,
        'cross_split_input_collisions': cross_inp,
        'corpus_manifest_root': digest(manifest),
        'file_count': len(manifest),
    }
    if output_path:
        write(output_path, receipt, overwrite=True)
    return receipt


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('root')
    parser.add_argument('--output', default=None)
    parser.add_argument('--workers', type=int, default=8)
    args = parser.parse_args()
    rec = verify(args.root, args.output, workers=args.workers)
    print('VERIFY_RELEASE_PASS:', json.dumps(rec))
