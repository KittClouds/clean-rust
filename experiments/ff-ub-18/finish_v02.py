"""Fresh-process verification, bounded context-effect report, immutable seal."""
import sys
import time
from collections import defaultdict

import numpy as np

from common import *


def replay():
    import prepare
    from run import infer
    check_freeze(); verify_inputs(full=True)
    for root, digest in ((UB15, UB15_MANIFEST), (UB17, UB17_MANIFEST)):
        assert sha(root / 'RUN-MANIFEST.json') == digest
        for name, value in read(root / 'RUN-MANIFEST.json')['files'].items():
            assert sha(root / name) == value, (root, name)
    cases = list(rows(OUT / 'CASES.jsonl')); regenerated = prepare.build()
    for a, b in zip(regenerated, cases):
        for key, value in a.items():
            assert value == b[key], (a['case_id'], key)
    assert len(cases) == len(regenerated) == 960
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    parent = np.load(UB17 / 'FEATURES.npy', mmap_mode='r')
    copied = 0
    for i, r in enumerate(unique):
        if r['parent_unique_index'] is not None:
            assert np.array_equal(features[i], parent[r['parent_unique_index']]); copied += 1
    new_ids = read(OUT / 'EXTRACTION.json')['new_unique_ids']
    new_items = [unique[i] for i in new_ids]
    sample = sorted(range(len(new_ids)), key=lambda i: stable(['replay', new_items[i]['text_sha256']]))[:32]
    new, _ = frozen('extract', UB12).encode(new_items, samples=sample)
    feature_delta = max(float(np.max(np.abs(new[i] - features[new_ids[i]]))) for i in sample)
    assert feature_delta <= 1e-4
    fresh, _ = infer(cases, features); saved = np.load(OUT / 'PROBABILITIES.npy')
    probability_delta = float(np.max(np.abs(fresh - saved))); assert probability_delta <= 1e-6
    m = read(OUT / 'METRICS.json'); predictions = fresh.argmax(1)
    family_accuracy = defaultdict(dict); family_classes = defaultdict(lambda: defaultdict(dict))
    pair_values = defaultdict(dict)
    for condition in ('D', 'E'):
        cm = np.zeros((3, 3), int); families = defaultdict(list); classes = defaultdict(lambda: defaultdict(list))
        pairs = defaultdict(dict)
        for i, r in enumerate(cases):
            if r['condition'] != condition:
                continue
            label, guess = r['label'], int(predictions[i]); correct = int(label == guess)
            cm[label, guess] += 1; families[r['family_id']].append(correct)
            classes[r['family_id']][label].append(correct)
            pairs[(r['family_id'], r['kind'])][r['contract']] = correct
        assert cm.tolist() == m['by_condition'][condition]['confusion_TRUE_FALSE_UNKNOWN']
        for fid, values in families.items():
            family_accuracy[fid][condition] = sum(values) / len(values)
            for label in (0, 1, 2):
                family_classes[fid][label][condition] = sum(classes[fid][label]) / len(classes[fid][label])
        for kind in ('unlisted_holder', 'positive_fact_control'):
            joint = {fid: int(all(v.values())) for (fid, k), v in pairs.items() if k == kind}
            assert sum(joint.values()) == m['pairs'][condition + ':' + kind]['both_correct']
            pair_values[kind][condition] = joint
    checks = []
    checks.append(('accuracy_E_minus_D',
        [v['E'] - v['D'] for fid, v in sorted(family_accuracy.items())],
        m['contrasts']['accuracy_E_minus_D']))
    for label, name in enumerate(LABELS):
        checks.append((name + '_recall_E_minus_D',
            [v[label]['E'] - v[label]['D'] for fid, v in sorted(family_classes.items())],
            m['class_recall_contrasts'][name]))
    for kind, v in pair_values.items():
        checks.append((kind + '_pair_E_minus_D',
            [v['E'][fid] - v['D'][fid] for fid in sorted(v['D'])],
            m['contrasts'][kind + '_pair_E_minus_D']))
    for key, v, actual in checks:
        values = np.asarray(v, dtype=np.float64)
        rng = np.random.default_rng(stable([SEED, key]))
        draws = values[rng.integers(0, 120, size=(5000, 120))].mean(1)
        assert abs(float(values.mean()) - actual['estimate']) < 1e-12
        assert abs(float(np.quantile(draws, .025)) - actual['lo95']) < 1e-12
        assert abs(float(np.quantile(draws, .975)) - actual['hi95']) < 1e-12
    return {'status': 'PASS', 'fresh_process': True, 'regenerated_rows': len(cases),
        'fixed_selected_fact_closure_mapping_checks': len(cases),
        'all_fact_semantics_and_order_checks': len(cases), 'copied_features_exact_checks': copied,
        'new_feature_replay_rows': len(sample), 'feature_max_abs_delta': feature_delta,
        'probability_max_abs_delta': probability_delta, 'independent_confusion_checks': 2,
        'independent_joint_pair_checks': 4, 'independent_bootstrap_checks': len(checks),
        'training_or_tuning': False, 'protected_evaluation_opened': False}


def report():
    m = read(OUT / 'METRICS.json'); audit = read(OUT / 'INPUT-AUDIT.json')
    e = read(OUT / 'EXTRACTION.json')
    lines = ['# FF-UB-18: nonselected factual context wording', '',
        'One inference-only intervention on the same 120 inspected evaluation families. D is the sealed FF-UB-17 D reference: selected possession fact passive, completeness block paraphrased, other facts original. E rewrites only those other facts into the existing paraphrased forms. The head is the exact frozen UB15 teaching component.', '',
        '## Boundary and invariants', '',
        'The intervention is made after the sealed reference identity mapping. Running first-occurrence normalization again would mix wording changes with possible entity renumbering; instead, every EntityN coordinate is held fixed. This is an engineered diagnostic boundary, not a production normalization repair. The selected fact, full completeness text, intro, positive direct question, fact-sentence order, entity-token counts, public semantic facts and labels are unchanged.', '',
        'Only nonselected AT/HOLDS/CONTAINS/STATE factual sentences are rewritten using the already-qualified English forms. Every sentence is parsed before/after and checked for identical typed semantic arguments and polarity/state value. The frozen UB17 layout adapter accepts both conditions. The item selector still receives observation text and the queried item only; target labels never enter the feature transformation.', '',
        'Wording changes may change token lengths and absolute positions even though sentence order is fixed. Contextual representations may consequently change throughout the observation. The experiment tests the influence of this text intervention, not a unique neural circuit or word-only effect independent of position.', '',
        '## Matched results', '',
        '| Endpoint | D: original other facts | E: paraphrased other facts |', '|---|---:|---:|']
    d, x = m['by_condition']['D'], m['by_condition']['E']
    for title, values in (
        ('Accuracy', (d['accuracy'], x['accuracy'])),
        ('TRUE recall', (d['recall'][0], x['recall'][0])),
        ('FALSE recall', (d['recall'][1], x['recall'][1])),
        ('UNKNOWN recall', (d['recall'][2], x['recall'][2])),
        ('False certainty on UNKNOWN', (d['false_certainty'], x['false_certainty']))):
        lines.append(f'| {title} | {values[0]:.1%} | {values[1]:.1%} |')
    for kind, title in (('unlisted_holder', 'FALSE/UNKNOWN both-correct pairs'),
                         ('positive_fact_control', 'TRUE controls both correct')):
        a = m['pairs']['D:' + kind]['both_correct']; b = m['pairs']['E:' + kind]['both_correct']
        lines.append(f'| {title} | {a}/120 | {b}/120 |')
    effect = m['contrasts']['accuracy_E_minus_D']
    lines += ['', f"The family-paired E−D accuracy change is {effect['estimate']:+.1%}, 95% percentile bootstrap [{effect['lo95']:+.1%}, {effect['hi95']:+.1%}], 5,000 resamples over 120 independent families. Each condition has 480 rows (TRUE240/FALSE120/UNKNOWN120). Candidate/contract renderings within a family are not independent trials.", '',
        'Per-class recall differences and both pair-endpoint differences have separate family bootstrap intervals in METRICS.json. The prediction-transition tensor, probabilities/confidence, errors, exact changed sentences and selected evidence are retained.', '',
        '## Bounded interpretation', '']
    if effect['hi95'] < 0:
        lines.append('SURROUNDING_CONTEXT_WORDING_DEGRADES_THIS_FROZEN_READOUT on the inspected panel. The damage occurs despite byte-identical selected possession evidence, closure and question at fixed identity coordinates. This supports context-sensitive accessibility/use; it does not distinguish loss of decodable information from a policy/readout mismatch.')
    elif effect['lo95'] > 0:
        lines.append('SURROUNDING_CONTEXT_WORDING_IMPROVES_THIS_FROZEN_READOUT on the inspected panel. The direction is preserved rather than forcing the anticipated degradation. It does not identify a unique internal mechanism.')
    else:
        lines.append('NO_DIRECTIONALLY_RESOLVED_ACCURACY_EFFECT for this fixed context-wording intervention. This does not establish equivalence, absence of contextual influence, or a universal invariant.')
    historical = read(UB15 / 'METRICS.json')['arms']['TEACHING']['by_view']['paraphrase']
    lines += ['', f"The historical full-observation paraphrase scored {historical['accuracy']:.1%} on these same families. That number is context, not an extra condition here. Introduction and ordering remain original in E; any remaining gap is unresolved and cannot be assigned to either factor separately.", '',
        'This is exploratory diagnosis on previously inspected families, not fresh generalization evidence. No training, checkpoint/threshold selection, new worlds, backbone adaptation or protected evaluation occurred. UB15 and UB17 remain unchanged.', '',
        '## Integrity and costs', '',
        f"Semantic/fixed-span replay covered {audit['rows']} rows. New encoding: {e['new_encoder_inputs']} texts, {e['seconds_excluding_model_load']:.2f}s excluding load, peak {e['peak_cuda_allocated_bytes']/1048576:.1f}MiB; {e['copied_parent_inputs']} exact D-reference vectors were copied. Head inference took {m['cost']['seconds']:.4f}s. D reference probability maximum difference: {m['reference_D_probability_max_delta']:.3g}.", '',
        'Fresh-process replay regenerated every row, rechecked all semantic and fixed-context invariants, compared every copied feature, re-extracted 32 declared new feature samples in original padded groups, reran every head probability, independently recounted class confusion/pair endpoints and recomputed six bootstrap intervals. The seal binds all source, input freeze, features, probabilities, raw errors, report and replay.', '']
    with (OUT / 'REPORT.md').open('x', encoding='utf-8') as stream:
        stream.write('\n'.join(lines))


def verify_seal():
    m = read(OUT / 'RUN-MANIFEST.json')
    assert m['status'] == 'COMPLETE_AND_REPLAYED'
    for n, digest in m['files'].items():
        assert sha(OUT / n) == digest, n
    assert read(OUT / 'REPLAY.json')['status'] == 'PASS'
    print('SEALED_VERIFIED', len(m['files']), sha(OUT / 'RUN-MANIFEST.json'), flush=True)


def main():
    if '--verify-seal' in sys.argv:
        verify_seal(); return
    assert not (OUT / 'RUN-MANIFEST.json').exists()
    start = time.perf_counter()
    receipt = replay(); receipt['seconds'] = time.perf_counter() - start
    write(OUT / 'REPLAY.json', receipt); report()
    files = {p.relative_to(OUT).as_posix(): sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT / 'RUN-MANIFEST.json', {'identity': 'FF-UB-18', 'status': 'COMPLETE_AND_REPLAYED',
        'model_revision': REVISION, 'files': files,
        'parent_manifest_sha256': read(OUT / 'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        'protected_evaluation_opened': False})
    verify_seal()


if __name__ == '__main__':
    adapter = read(OUT / 'REPLAY-CORRECTION-FREEZE-v02.json')
    assert sha(Path(__file__)) == adapter['corrected_helper_sha256']
    assert sha(OUT / 'DESIGN-FREEZE.json') == adapter['original_design_sha256']
    main()
