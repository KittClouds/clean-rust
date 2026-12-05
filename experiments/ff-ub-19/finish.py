"""Fresh arithmetic/head replay, component-use report and immutable seal."""
import sys
import time
from collections import defaultdict

import numpy as np

from common import *


def replay():
    import prepare
    from run import infer
    check_freeze(); verify_inputs(full=True)
    for root, expected in ((UB15, UB15_MANIFEST), (UB17, UB17_MANIFEST), (UB18, UB18_MANIFEST)):
        assert sha(root / 'RUN-MANIFEST.json') == expected
        for n, digest in read(root / 'RUN-MANIFEST.json')['files'].items():
            assert sha(root / n) == digest, (root, n)
    generated_cases, donors, geometry, generated_features = prepare.build()
    cases = list(rows(OUT / 'CASES.jsonl'))
    assert generated_cases == cases
    assert donors == list(rows(OUT / 'DONOR-PAIRS.jsonl'))
    assert geometry == list(rows(OUT / 'FEATURE-CHANGES.jsonl'))
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    assert np.array_equal(features, generated_features)
    # Independently bind each half to its actual parent, not just a reproduced constructor.
    parents = np.load(UB18 / 'FEATURES.npy', mmap_mode='r')
    for i, r in enumerate(cases):
        assert np.array_equal(features[i, :768], parents[r['Q_parent_unique_index'], :768])
        assert np.array_equal(features[i, 768:], parents[r['E_parent_unique_index'], 768:])
    fresh, _ = infer(cases, features)
    saved = np.load(OUT / 'PROBABILITIES.npy')
    probability_delta = float(np.max(np.abs(fresh - saved))); assert probability_delta <= 1e-6
    summary = read(OUT / 'METRICS.json'); predictions = fresh.argmax(1)
    family_accuracy = defaultdict(dict)
    for condition in ('DD', 'DE', 'ED', 'EE'):
        cm = np.zeros((3, 3), dtype=int); family_values = defaultdict(list); pairs = defaultdict(dict)
        for i, r in enumerate(cases):
            if r['condition'] != condition:
                continue
            target, guess = r['label'], int(predictions[i]); correct = int(target == guess)
            cm[target, guess] += 1; family_values[r['family_id']].append(correct)
            pairs[(r['family_id'], r['kind'])][r['contract']] = correct
        assert cm.tolist() == summary['by_condition'][condition]['confusion_TRUE_FALSE_UNKNOWN']
        for fid, values in family_values.items():
            family_accuracy[fid][condition] = sum(values) / len(values)
        for kind in ('unlisted_holder', 'positive_fact_control'):
            joint = sum(int(all(v.values())) for (fid, k), v in pairs.items() if k == kind)
            assert joint == summary['pairs'][condition + ':' + kind]['both_correct']
    functions = {
        'Q_change_at_D_evidence': lambda x: x['ED'] - x['DD'],
        'E_change_at_D_question': lambda x: x['DE'] - x['DD'],
        'Q_change_at_E_evidence': lambda x: x['EE'] - x['DE'],
        'E_change_at_E_question': lambda x: x['EE'] - x['ED'],
        'ED_minus_DE': lambda x: x['ED'] - x['DE'],
        'interaction': lambda x: x['EE'] - x['ED'] - x['DE'] + x['DD']}
    for key, fn in functions.items():
        values = np.array([fn(v) for fid, v in sorted(family_accuracy.items())])
        rng = np.random.default_rng(stable([SEED, key]))
        samples = values[rng.integers(0, 120, size=(5000, 120))].mean(1)
        metric = summary['contrasts'][key]
        assert abs(float(values.mean()) - metric['estimate']) < 1e-12
        assert abs(float(np.quantile(samples, .025)) - metric['lo95']) < 1e-12
        assert abs(float(np.quantile(samples, .975)) - metric['hi95']) < 1e-12
    return {'status': 'PASS', 'fresh_process': True, 'reconstructed_cases': len(cases),
        'raw_crossed_features_exact': True, 'parent_half_identity_checks': len(cases) * 2,
        'geometry_rows_replayed': len(geometry), 'probability_max_abs_delta': probability_delta,
        'independent_confusion_checks': 4, 'independent_joint_pair_checks': 8,
        'independent_paired_bootstrap_checks': len(functions),
        'natural_reference_parity': summary['reference_parity'],
        'encoder_execution': False, 'training': False, 'protected_evaluation_opened': False}


def report():
    m = read(OUT / 'METRICS.json'); g = read(OUT / 'GEOMETRY-SUMMARY.json')
    lines = ['# FF-UB-19: question/evidence half crossover', '',
        'One bounded inference-only sensitivity test on the same 120 inspected families (480 matched query/contract cases). D and E are the sealed UB18 reference/context-wording conditions. Every D/E pair has the same question, participant coordinates, selected fact text, completeness text, public semantics and label.', '',
        'The saved raw 1,536D feature is split into question768D and pooled-evidence768D. Evidence is the existing half fact-token mean plus half closure-token mean. We cross raw halves before the exact frozen UB15 scaler, then use the exact frozen 98,563-parameter teaching head. No encoder pass, fitting, threshold or checkpoint selection is performed.', '',
        '## Four combinations', '',
        '| Condition | Question donor | Evidence donor | Accuracy | TRUE recall | FALSE recall | UNKNOWN recall | F/U pair exact | TRUE controls |',
        '|---|---|---|---:|---:|---:|---:|---:|---:|']
    for condition in ('DD', 'DE', 'ED', 'EE'):
        r = m['by_condition'][condition]
        f = m['pairs'][condition + ':unlisted_holder']['both_correct']
        t = m['pairs'][condition + ':positive_fact_control']['both_correct']
        lines.append(f"| {condition} | {condition[0]} | {condition[1]} | {r['accuracy']:.1%} | {r['recall'][0]:.1%} | {r['recall'][1]:.1%} | {r['recall'][2]:.1%} | {f}/120 | {t}/120 |")
    lines += ['', 'Each condition has 480 rows (TRUE240/FALSE120/UNKNOWN120). Family pairing is retained across all four combinations and contracts; dependent rows are not independent observations. DD/EE are natural encoded references, while DE/ED are arithmetic component interventions.', '',
        '## Family-paired effects', '', '| Contrast | Accuracy change | 95% family-bootstrap interval |',
        '|---|---:|---|']
    for key, r in m['contrasts'].items():
        lines.append(f"| {key} | {r['estimate']:+.1%} | [{r['lo95']:+.1%}, {r['hi95']:+.1%}] |")
    lines += ['', 'Q_change_at_D_evidence is ED−DD; E_change_at_D_question is DE−DD. Effects at the E counterpart context are also reported. ED−DE compares the two mixed vectors directly. The interaction is EE−ED−DE+DD. Intervals use 5,000 family resamples and are descriptive exploratory diagnostics, without a numerical promotion gate.', '',
        '## Representation movement', '',
        '| Half | Mean raw D→E RMS | Mean frozen-standardized D→E RMS | Mean raw cosine |',
        '|---|---:|---:|---:|']
    for name in ('question', 'evidence'):
        r = g['all'][name]
        lines.append(f"| {name} | {r['raw_delta_rms']['mean']:.5f} | {r['standardized_delta_rms']['mean']:.5f} | {r['cosine_similarity']['mean']:.5f} |")
    lines += ['', 'FEATURE-CHANGES.jsonl preserves RMS/L2/cosine per matched case for both raw and frozen-scaled coordinates. GEOMETRY-SUMMARY.json includes mean/median/p95 and true-class strata. These are descriptive movements across 480 paired cases from 120 families, not mutual information, semantic loss, or causal influence estimates. A larger norm alone cannot establish which half determines the output.', '',
        '## Scope and interpretation', '',
        'This test measures dependence of the trained readout on the supplied feature components. Both halves are globally contextual: a question vector can carry evidence, and an evidence vector can carry query/context information. The mixed vectors may be off the naturally encoded distribution, so the crossed results do not establish a unique internal causal pathway, modular independence, absence of information, or a repaired language interface.', '',
        'The two natural references reproduce the sealed UB18 probabilities within the fixed1e-6 tolerance and have identical argmaxes. The upstream data, UB15 head/scaler and all parent artifacts remain unchanged. No fresh generalization claim follows from reusing these inspected families.', '',
        '## Replay and cost', '',
        f"Frozen-head inference took {m['cost']['seconds']:.4f}s over1,920 supplied vectors; peak allocation was {m['cost']['cuda_peak_allocated_bytes']/1048576:.1f}MiB. Encoder executions:0. The feature/source pairing was frozen before head inference.", '',
        'Fresh-process replay reconstructs every vector from the sealed parent cache, independently checks each half against its declared donor, replays all geometry rows and head probabilities, independently recounts class confusion/primary pairs and recomputes six bootstrap effects. The final seal binds the source, input freeze, donor identities, features, predictions, raw errors, metrics, report and replay. Protected evaluation stayed unopened.', '']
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
    write(OUT / 'RUN-MANIFEST.json', {'identity': 'FF-UB-19', 'status': 'COMPLETE_AND_REPLAYED',
        'model_revision': REVISION, 'files': files,
        'parent_manifest_sha256': read(OUT / 'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        'protected_evaluation_opened': False})
    verify_seal()


if __name__ == '__main__':
    main()
