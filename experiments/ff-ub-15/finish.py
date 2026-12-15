"""Fresh-process semantic, numerical and metric replay, reporting and sealing."""
import sys
import time
from collections import defaultdict

import numpy as np
import torch

from common import *


def replay():
    import prepare
    from run import infer, state_digest
    check_freeze()
    verify_inputs(full=True)
    assert sha(OUT / 'TRAIN-SCALER.npz') == sha(UB12 / 'TRAIN-SCALER.npz')
    families = list(rows(OUT / 'FAMILIES.jsonl'))
    originals = list(rows(OUT / 'ORIGINAL-TRAIN.jsonl'))
    new = list(rows(OUT / 'TEACHING-TRAIN.jsonl'))
    cases = list(rows(OUT / 'EVAL.jsonl'))
    new_by_id = {r['case_id']: r for r in new}
    eval_by_id = {r['case_id']: r for r in cases}
    regenerated = 0
    for w in families:
        fresh, raw = prepare.family(w['job'])
        fresh['partition'] = w['partition']
        assert fresh == w
        expected = [prepare.normalized(dict(r, variant='base', partition='TRAIN'))
                    for r in raw if r['style'] == 'direct'] if w['partition'] == 'TRAIN' else [
                        prepare.normalized(r) for r in prepare.evaluation_rows(w)]
        lookup = new_by_id if w['partition'] == 'TRAIN' else eval_by_id
        for row in expected:
            actual = lookup[row['case_id']]
            for key, value in row.items():
                assert actual[key] == value, (row['case_id'], key)
            regenerated += 1
    control, teaching = prepare.schedules(new)
    assert np.array_equal(control, np.load(OUT / 'CONTROL-SCHEDULE.npy'))
    assert np.array_equal(teaching, np.load(OUT / 'TEACHING-SCHEDULE.npy'))
    assert originals == [dict(r, partition='ORIGINAL') for r in rows(UB12 / 'CASES.jsonl') if r['split'] == 'TRAIN']
    initial = torch.load(OUT / 'INITIAL-head.pt', weights_only=True, map_location='cpu')['state']
    fits = {a: read(OUT / (a + '-FIT.json')) for a in ('CONTROL', 'TEACHING')}
    assert fits['CONTROL']['initial_state_sha256'] == fits['TEACHING']['initial_state_sha256'] == state_digest(initial)
    assert all(r['updates'] == 900 and r['exposures'] == 100800 for r in fits.values())
    assert fits['CONTROL']['original_exposures'] == 100800 and fits['TEACHING']['original_exposures'] == 50400
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    sampled = sorted(range(len(unique)), key=lambda i: stable(['replay', unique[i]['text_sha256']]))[:32]
    fresh_features, feature_receipt = frozen('extract', UB12).encode(unique, samples=sampled)
    feature_error = max(float(np.max(np.abs(fresh_features[i] - features[i]))) for i in sampled)
    assert feature_error <= 1e-4
    maximum_probability_delta = 0.
    metric_groups = 0
    saved_metrics = read(OUT / 'METRICS.json')
    for arm in ('UB12', 'CONTROL', 'TEACHING'):
        positive, final, _ = infer(arm, cases, features)
        for suffix, values in (('POSITIVE-PROBABILITIES', positive), ('PROBABILITIES', final)):
            delta = float(np.max(np.abs(values - np.load(OUT / (arm + '-' + suffix + '.npy')))))
            maximum_probability_delta = max(maximum_probability_delta, delta)
            assert delta <= 1e-6
        # Independent count implementation, without importing scorer metrics.
        for view in VIEWS:
            selected = [i for i, r in enumerate(cases) if r['variant'] == view]
            cm = [[0] * 3 for _ in range(3)]
            for i in selected:
                cm[cases[i]['label']][int(final[i].argmax())] += 1
            assert cm == saved_metrics['arms'][arm]['by_view'][view]['confusion_TRUE_FALSE_UNKNOWN']
            metric_groups += 1
        paired = defaultdict(dict)
        for r, p in zip(cases, final.argmax(1)):
            if r['variant'] == 'base':
                paired[(r['family_id'], r['kind'])][r['contract']] = (r['label'], int(p))
        for kind in ('unlisted_holder', 'positive_fact_control'):
            correct = sum(all(a == b for a, b in pair.values()) for (fid, k), pair in paired.items() if k == kind)
            assert correct == saved_metrics['arms'][arm]['pairs']['base:' + kind]['both_correct']
    return {'status': 'PASS', 'fresh_process': True, 'regenerated_families': len(families),
        'regenerated_rows': regenerated, 'original_train_identity_checks': len(originals),
        'schedule_replay': True, 'matched_initialization_scaler_budget': True,
        'fresh_feature_rows': len(sampled), 'feature_max_abs_delta': feature_error,
        'probability_max_abs_delta': maximum_probability_delta,
        'independent_view_confusion_checks': metric_groups, 'primary_pair_count_checks': 6,
        'protected_evaluation_opened': False}


def report():
    m = read(OUT / 'METRICS.json'); audit = read(OUT / 'TRAIN-AUDIT.json')
    fits = {a: read(OUT / (a + '-FIT.json')) for a in ('CONTROL', 'TEACHING')}
    lines = ['# FF-UB-15: counterfactual completeness teaching', '',
        'One prospectively frozen teaching comparison, not a new architecture or loss search. Both fresh 98,563-parameter heads use the exact UB12 scaler, frozen encoder/compiler/role coordinates/evidence pooling, historical initialization, ordinary cross-entropy, AdamW lr .001/wd .01, 225 epochs and 900 updates. No evaluation selection, auxiliary objective, threshold fitting or backbone change.', '',
        'CONTROL sees the original 448 TRAIN cases once per epoch. TEACHING retains 224 original case exposures and replaces 224 with 56 four-case fresh TRAIN families each epoch. Each family contains fixed-fact/query wrong-holder FALSE/UNKNOWN and observed-holder TRUE/TRUE contracts. These are different public contracts over identical facts; their shared public location/possession inventory slot is toggled. No identical-hidden-world claim is made.', '',
        'There are 120 new TRAIN families and 120 independently seeded EVAL families, balanced across one/two/three-region worlds. Evaluation contains 2,880 six-view rows, all frozen before features or fitting. Exact canonical TRAIN/EVAL and new/historical input overlaps are zero. Renderer views are dependent. Historical panels and diagnostic FIT families were not training material.', '',
        '## Primary fresh-family endpoints', '',
        '| Endpoint | Frozen UB12 | CONTROL | TEACHING |',
        '|---|---:|---:|---:|']
    for kind, title in (('unlisted_holder', 'Complete FALSE / partial UNKNOWN, both correct'),
                         ('positive_fact_control', 'Positive TRUE controls, both correct')):
        vals = [m['arms'][a]['pairs']['base:' + kind]['both_correct'] for a in ('UB12', 'CONTROL', 'TEACHING')]
        lines.append('| ' + title + ' | ' + ' | '.join(str(v) + '/120' for v in vals) + ' |')
    for label, field in (('Known TRUE/FALSE accuracy, all six views', 'known_truth_accuracy'),
                         ('UNKNOWN recall, all six views', 'unknown_recall'),
                         ('False certainty on UNKNOWN', 'false_certainty')):
        vals = [m['arms'][a]['all'][field] for a in ('UB12', 'CONTROL', 'TEACHING')]
        lines.append('| ' + label + ' | ' + ' | '.join(f'{v:.1%}' for v in vals) + ' |')
    ci = m['paired_comparisons']['TEACHING_minus_CONTROL']['base:unlisted_holder']
    lines += ['', f"Paired TEACHING−CONTROL FALSE/UNKNOWN both-correct difference: {ci['estimate']:+.1%}, 95% family bootstrap [{ci['lo95']:+.1%}, {ci['hi95']:+.1%}], 120 independent families, 5,000 resamples. Positive-control and all secondary intervals remain separate in METRICS.json.", '',
        '## Six-view preservation', '',
        '| View | UB12 accuracy | CONTROL accuracy | TEACHING accuracy | TEACHING UNKNOWN recall |',
        '|---|---:|---:|---:|---:|']
    for view in VIEWS:
        vals = [m['arms'][a]['by_view'][view]['accuracy'] for a in ('UB12', 'CONTROL', 'TEACHING')]
        u = m['arms']['TEACHING']['by_view'][view]['unknown_recall']
        lines.append('| ' + view + ' | ' + ' | '.join(f'{v:.1%}' for v in vals) + f' | {u:.1%} |')
    lines += ['', '## Participant binding', '',
        'Base/substituted pairs below count only truth-changing queries. The two query kinds within each family remain clustered for bootstrap. Complete and partial contracts are reported separately; these are not the historical UB13 denominators.', '',
        '| Contract | UB12 both correct / eligible | CONTROL | TEACHING |', '|---|---:|---:|---:|']
    for contract in ('complete', 'partial'):
        values = [m['arms'][a]['binding'][contract] for a in ('UB12', 'CONTROL', 'TEACHING')]
        lines.append('| ' + contract + ' | ' + ' | '.join(f"{v.get('both_correct', 0)}/{v['eligible_pairs']}" for v in values) + ' |')
    raw = [r for r in audit['original_semantic_cells'] if r['item_evidence_present'] and
           not r['queried_relation_observed'] and not r['inventory_complete']]
    lines += ['', '## TRAIN support and implementation', '',
        f'Original TRAIN has {sum(r["cases"] for r in raw)} cases with evidence about another holder, an unobserved queried relation and an incomplete item inventory. Full semantic cross-tabulation is retained in TRAIN-AUDIT.json; this is narrower than asserting all partial-record support was absent.', '',
        f"Both arms share the exact historical initial state. CONTROL's maximum parameter difference from the sealed UB12 head is {fits['CONTROL']['max_parameter_abs_delta_from_UB12']:.3g}. Final checkpoints are frozen before EVAL inference. Exposure labels, TRAIN curves, parameters, runtime and peak memory are in each arm's FIT receipt. Ordinary masked/padding/split tests passed before freezing.", '',
        '## Bounded disposition', '']
    c = m['arms']['CONTROL']; t = m['arms']['TEACHING']
    if t['pairs']['base:unlisted_holder']['both_correct'] > c['pairs']['base:unlisted_holder']['both_correct']:
        lines.append('COUNTERFACTUAL_TEACHING_IMPROVES_COMPLETENESS_USE on this population. The unchanged readout architecture can acquire more correct completeness-dependent judgments when trained with these explicit contrasts. Preservation costs are reported above; no claim of a free or universal repair follows.')
    else:
        lines.append('COUNTERFACTUAL_TEACHING_NOT_ESTABLISHED by this one fixed construction. Preserve the result; no additional head, loss, schedule or architecture rescue was run.')
    lines += ['', 'This intervention changes the teaching mixture, coverage and family diversity jointly. It does not isolate a contrastive loss (none exists), prove arbitrary English grounding, establish optimal capacity, or turn probes into evidence of the original head’s use. The fixed old scaler was not refitted, so scaler refitting is not an arm difference. All protected evaluation remained unopened.', '',
        'Fresh-process replay regenerates all new families/rows and the schedules, checks original TRAIN identities and matched budgets, re-extracts fixed sampled encoder batches, replays every saved arm probability, independently recounts all six-view confusion matrices and primary pairs, then verifies the seal. Failed ordinary engineering attempts, if any, are retained rather than overwritten.', '']
    with (OUT / 'REPORT.md').open('x', encoding='utf-8') as stream:
        stream.write('\n'.join(lines))


def verify_seal():
    manifest = read(OUT / 'RUN-MANIFEST.json')
    assert manifest['status'] == 'COMPLETE_AND_REPLAYED'
    for name, digest in manifest['files'].items():
        assert sha(OUT / name) == digest, name
    assert read(OUT / 'REPLAY.json')['status'] == 'PASS'
    print('SEALED_VERIFIED', len(manifest['files']), sha(OUT / 'RUN-MANIFEST.json'), flush=True)


def main():
    if '--verify-seal' in sys.argv:
        verify_seal(); return
    assert not (OUT / 'RUN-MANIFEST.json').exists()
    started = time.perf_counter()
    receipt = replay()
    receipt['seconds'] = time.perf_counter() - started
    write(OUT / 'REPLAY.json', receipt)
    report()
    files = {p.relative_to(OUT).as_posix(): sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT / 'RUN-MANIFEST.json', {'identity': 'FF-UB-15', 'status': 'COMPLETE_AND_REPLAYED',
        'model_revision': REVISION, 'files': files,
        'parent_manifest_sha256': read(OUT / 'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        'protected_evaluation_opened': False})
    verify_seal()


if __name__ == '__main__':
    main()
