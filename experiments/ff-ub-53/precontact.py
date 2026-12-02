"""Tokenizer-only construction, offline tests, and complete pre-contact freeze."""
import ast
import shutil
import subprocess
import sys
from collections import Counter
from common import *
from population import generate, audit
from surfaces import pairs, key
from catalog import build


def regression_data():
    public, oracle = {}, []
    for row in rows(UB51 / 'HISTORICAL-PUBLIC.jsonl'):
        public.setdefault('HISTORY', []).append(dict(row, domain='HISTORY'))
    for row in rows(UB51 / 'HISTORICAL-ORACLE.jsonl'):
        oracle.append(dict(row, domain='HISTORY'))
    for count in COUNTS:
        domain = 'UB42-' + str(count)
        public[domain] = [dict(row, domain=domain) for row in rows(UB51 / (f'UB42-PUBLIC-{count}.jsonl'))]
        oracle.extend(dict(row, domain=domain) for row in rows(UB51 / (f'UB42-ORACLE-{count}.jsonl')))
    return public, oracle


def neutral_ledger(menus, catalog):
    features = {record['feature_id']: record for record in catalog}
    selected = {}
    for menu in menus:
        if menu['domain'] != 'FRESH':
            continue
        key_ = (menu['family_id'], menu['surface'])
        item = selected.setdefault(key_, dict(family_id=menu['family_id'], surface=menu['surface'],
            neutral_goal=menu['neutral_goal'], neutral_identifier='Entity' + str(menu['neutral_goal']),
            choice_rule='sha256 namespace+family_id+surface start, then cyclic first-unoccupied scan in Entity2..Entity127 excluding sealed Current/neighbor anchors and Entity0/1',
            shared_across_siblings_states_and_grammars=True, tokenization_signatures=[]))
        assert item['neutral_goal'] == menu['neutral_goal']
        for candidate in menu['candidates']:
            fid = candidate['n_current_feature_id']
            if fid is not None:
                sig = features[fid]['tokenization']
                piece = next(entry for entry in sig['identifiers']
                             if entry['identifier'] == item['neutral_identifier'])
                item['tokenization_signatures'].append(dict(sequence_length=sig['length'],
                    identifier_piece_count=len(piece['positions']), token_ids=sig['token_ids']))
                break
    result = []
    for item in selected.values():
        signatures = item.pop('tokenization_signatures')
        distinct = sorted({(s['sequence_length'], s['identifier_piece_count']) for s in signatures})
        result.append(dict(item, observed_packet_signatures=[list(v) for v in distinct],
                           tokenization_examples=signatures[:4]))
    return result


def main():
    from transformers import AutoTokenizer
    assert not OUT.exists(), 'REFUSING_TO_OVERWRITE_FF53_OUTPUT'
    verify_parent()
    for source in HERE.glob('*.py'):
        ast.parse(source.read_text(encoding='utf-8'))
    test = subprocess.run([sys.executable, '-B', str(HERE / 'tests.py')],
                          capture_output=True, text=True, check=True)
    tokenizer = AutoTokenizer.from_pretrained(str(MODEL), local_files_only=True)
    selection = read(UB51 / 'ALIAS-SELECTION.json')
    assert sha(UB51 / 'ALIAS-SELECTION.json') == read(UB51 / 'RUN-MANIFEST.json')['files']['ALIAS-SELECTION.json']
    fresh, oracle, families = generate()
    input_audit = audit(fresh, oracle, families, selection)
    regression, regression_oracle = regression_data()
    catalog, groups, menus, sample = build(tokenizer, fresh, regression, selection)
    neutral = neutral_ledger(menus, catalog)
    assert len(pairs(selection)) == 35 and len(neutral) == 60 * 35
    OUT.mkdir()
    (OUT / 'source').mkdir()
    (OUT / 'exposure-ledger').mkdir()
    for source in HERE.glob('*.py'):
        shutil.copyfile(source, OUT / 'source' / source.name)
    for name, value in (
        ('PUBLIC.jsonl', fresh), ('EVAL-ORACLE.jsonl', oracle), ('FAMILIES.jsonl', families),
        ('REGRESSION-PUBLIC.jsonl', [row for rows_ in regression.values() for row in rows_]),
        ('REGRESSION-ORACLE.jsonl', regression_oracle), ('EVAL-CATALOG.jsonl', catalog),
        ('EVAL-SOURCE-BATCHES.jsonl', groups), ('REQUEST-MENUS.jsonl', menus),
        ('NEUTRAL-SELECTION.jsonl', neutral),
    ):
        jsonl(OUT / name, value)
    prior_receipt = HERE / 'receipts' / 'FF53-PRECONTACT-v01-FAILURE.json'
    assert prior_receipt.exists()
    shutil.copyfile(prior_receipt, OUT / 'PRIOR-FAILED-PRECONTACT-RECEIPT.json')
    shutil.copyfile(UB51 / 'ALIAS-SELECTION.json', OUT / 'ALIAS-SELECTION.json')
    shutil.copyfile(UB51 / 'MOVING-head.pt', OUT / 'MOVING-head.pt')
    shutil.copyfile(UB51 / 'SELECTOR-SCALER.npz', OUT / 'SELECTOR-SCALER.npz')
    shutil.copyfile(UB51 / 'METRICS.json', OUT / 'PARENT-METRICS.json')
    write(OUT / 'INPUT-AUDIT.json', dict(**input_audit,
        regression_rows={domain: len(rows_) for domain, rows_ in regression.items()},
        request_menus_by_domain=dict(Counter(menu['domain'] for menu in menus)),
        fresh_initial_menus=60 * 2 * 35 * 4,
        fresh_expected_states=len([m for m in menus if m['domain'] == 'FRESH']),
        fresh_families_independent_units=60, policy_decisions=('R', 'Q', 'N'),
        local_graph_keys_new=True, labels_unopened=True))
    write(OUT / 'TOKENIZATION-AUDIT.json', dict(
        neutral_identifiers=len(neutral), distinct_neutral_tokenization_pairs=sorted({
            tuple(pair) for row in neutral for pair in row['observed_packet_signatures']}),
        exact_packet_token_ids_and_offsets_in='EVAL-CATALOG.jsonl',
        tokenization_used_for_selection=False, truncation=False))
    write(OUT / 'TEST-RECEIPT.json', dict(status='PASS', stdout=test.stdout, stderr=test.stderr))
    write(OUT / 'MODEL-FREEZE.json', dict(status='EXACT_FROZEN_FF48_MOVING_HEAD',
        parent_manifest=UB51_MANIFEST,
        artifacts={name: sha(OUT / name) for name in ('MOVING-head.pt', 'SELECTOR-SCALER.npz')},
        head_parameters=98434, encoder_revision=REVISION, training_updates=0, backbone_updates=0,
        threshold_search=False, calibration=False, no_policy_fitting=True))
    write(OUT / 'REPLAY-SAMPLE.json', dict(group_ids=sample,
        rule='all new R source groups and 32 parent R groups selected by input-only hash rank; every selected group encoded twice'))
    write(OUT / 'PARENT-REFERENCE.json', dict(identity='FF-UB-51', manifest_sha256=UB51_MANIFEST,
        metrics_sha256=sha(UB51 / 'METRICS.json'), request_sha256=sha(UB51 / 'REQUESTS.jsonl'),
        proof_sha256=sha(UB51 / 'PROOFS.jsonl'), protected_evaluation_opened=False))
    input_files = [path for path in OUT.iterdir() if path.is_file()]
    plan = dict(identity='FF-UB-53', status='FROZEN_BEFORE_NEURAL_CONTACT', parent=UB51_MANIFEST,
        question='Can a uniformly applied neutral-Goal relative contrast preserve Q continuation recovery while preventing Q false-positive terminal actions on complete fresh menus?',
        policies={
            'R': 'Original actual-Goal raw premise logits versus the frozen learned STOP logit; NumPy argmax in premise order followed by STOP, preserving the frozen raw interface.',
            'Q': 'Exact FF51 contrast: generic two-Entity span extraction; skip a candidate if Current is absent; compare same premise with question Current and Other, preserving the actual Goal; strictly positive maximum wins, else STOP; lower premise ID wins positive ties.',
            'N': 'Use the same generic incidence gate, sign, positive-only arbitration and tie rules as Q. In both comparison questions replace the Goal with one neutral identifier selected once per family/surface, shared across sibling states and grammar views.'},
        neutral_selection='For each public family_id and alias surface, hash NAMESPACE+family_id+surface to a cyclic start in Entity2..Entity127, then choose the first identifier absent from all 40 aliases assigned by that surface and outside the sealed Current/neighbor anchors and Entity0/1. Exclude no cases by label. Tokenization is recorded but never used to pick the identifier. Same selection is used for both sibling graphs, all Current states, and all four grammar views.',
        inference_filter='Q and N use the exact public identifier-incidence test from the frozen FF51 contrast code. It excludes premises not mentioning Current and does not parse relation direction or choose a valid edge. R scores all premises. All three use the unchanged rejecting executor, with no fallback or correction.',
        population=dict(fresh_families=60, graph_siblings=120, premises_per_fresh_menu=12,
            surfaces=35, surface_pairs='sealed FF51 seven Current aliases crossed with five neighbor aliases',
            grammar_views=list(CONDITIONS), fresh_initial_menus=16800,
            fresh_rollout_states=sum(menu['domain'] == 'FRESH' for menu in menus),
            independent_unit='60 fresh family blocks; siblings, surfaces, grammars, and policies remain clustered',
            graph_contract='Fresh functional acyclic directed graphs; incoming Goal->Current trap fixed; one non-goal edge reverses between STOP and CONTINUE siblings; complete public records; outcome remains FALSE.',
            controls='FF51 historical panel and UB42 12/24/36 panels are regression-only and excluded from fresh statistics.'),
        primary='For each policy, families with both STOP and CONTINUE initial actions correct on every one of 35 surfaces under mixed grammar, out of 60. Report R, Q, N together. Also report per-surface family pairs, all four grammar views, role-separated action accuracy, and uncorrected execution certificates.',
        comparative_gate='Report whether N has at least Q continuation accuracy, strictly higher STOP accuracy, higher all35 mixed-family joint success, and no invalid accepted certificates. A full bounded pass additionally requires N 60/60 all35 mixed-family joint success. No post-result threshold or rule adjustment.',
        analysis='Exact binomial intervals per family-level success; 5000 whole-family bootstrap resamples for paired differences in per-family mean mixed surface-pair success. Retain all family vectors, signed margins, error identity, and proof traces. No treating repeated menus as independent.',
        preservation='Recompute R/Q/N over the old FF51 historical and UB42 regression public panels. Compare R/Q scores, contrasts, and choices to sealed FF51 parent outputs where exact input provenance is shared; report coverage and any discrepancy. These panels are not fresh evidence. FF52 inspected witness remains historical only.',
        arithmetic='Canonical R source arithmetic: FF51 exact features and source batches reused bitwise when exact text matches; otherwise fixed stable hash-sorted 4-row batches, FP32, TF32 off, 1536D pooled features, UB28 TRAIN scaler, unchanged 64-row FF48 head. No compact runtime or alternative source-batch search.',
        freeze='All family seeds, public graphs, alias surfaces, neutral-ID rule, grammar schedule, menus, pointwise packet catalog, source-batch groups, model/head/scaler hashes, statistical rules, and tests are bound before any encoder or head evaluation.',
        custody='Inference reads public rows and frozen artifacts only. Commit all pointwise scores, choices, and uncorrected proofs before the separate scorer opens EVAL-ORACLE and REGRESSION-ORACLE. Fresh-process replay regenerates populations, feature catalogs, deterministic neutral identifiers, score vectors, proofs, and metrics. Protected evaluation remains closed.',
        forbidden='No fitting, calibration, threshold search, post-EVAL policy change, selective neutral-Goal use, inspected-witness qualification, oracle-assisted action, executor fallback, checkpoint change, or protected evaluation contact.',
        training_updates=0, backbone_updates=0, protected_evaluation_opened=False,
        source_sha256={path.name: sha(path) for path in HERE.glob('*.py')},
        input_sha256={path.name: sha(path) for path in input_files})
    write(OUT / 'DESIGN-FREEZE.json', plan)
    ledger = HERE.parent / 'frozen-fabrique-exposure-ledger'
    write(ledger / (NAMESPACE + '-PRECONTACT.json'), dict(experiment='FF-UB-53',
        artifact=str(OUT), freeze_sha256=sha(OUT / 'DESIGN-FREEZE.json'),
        generation='60 fresh matched families;35 surfaces;4 grammar views',
        neutral_goal='input-only deterministic unused-alias mapping; tokenizer audit only',
        fitting=False, calibration=False, thresholding=False, protected_evaluation='CLOSED'))
    print('FF53_FROZEN', input_audit, 'catalog_features', len(catalog),
          'parent_exact', sum(record['historical'] for record in catalog),
          'new_features', sum(not record['historical'] for record in catalog),
          'groups', len(groups), 'menus', len(menus), flush=True)


if __name__ == '__main__':
    main()
