"""Fresh-process crossover/feature-binding/head replay and immutable sealing."""
import sys
import time
from collections import defaultdict

import numpy as np

from common import *


def replay():
    import prepare
    from run import infer
    check_freeze()
    assert sha(UB15 / 'RUN-MANIFEST.json') == UB15_MANIFEST
    for name, digest in read(UB15 / 'RUN-MANIFEST.json')['files'].items():
        assert sha(UB15 / name) == digest, name
    saved = list(rows(OUT / 'CASES.jsonl'))
    regenerated = prepare.build()
    assert len(regenerated) == len(saved) == 1920
    for a, b in zip(regenerated, saved):
        for key, value in a.items():
            assert value == b[key], (a['case_id'], key)
    assert prepare.audit(regenerated)['question_only_encoder_input_identity_pairs'] == 960
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    parents = list(rows(UB15 / 'UNIQUE-TEXTS.jsonl'))
    features = np.load(UB15 / 'FEATURES.npy', mmap_mode='r')
    for item in unique:
        parent = parents[item['parent_unique_index']]
        assert parent['text'] == item['text']
        assert bytes_sha(item['text'].encode()) == item['text_sha256']
        assert np.isfinite(features[item['parent_unique_index']]).all()
    probability_error = 0.; metric_checks = 0; paired_checks = 0; contrasts_checked = 0
    summary = read(OUT / 'METRICS.json')
    for arm in ('CONTROL', 'TEACHING'):
        up, _ = infer(arm, unique)
        fresh = up[[r['unique_index'] for r in saved]]
        expected = np.load(OUT / (arm + '-PROBABILITIES.npy'))
        delta = float(np.max(np.abs(fresh - expected))); assert delta <= 1e-6
        probability_error = max(probability_error, delta)
        by_family = defaultdict(dict)
        pairs = defaultdict(dict)
        for combo in ('OO', 'OP', 'PO', 'PP'):
            ids = [i for i, r in enumerate(saved) if r['combo'] == combo]
            cm = [[0] * 3 for _ in range(3)]
            correctness = defaultdict(list)
            for i in ids:
                r = saved[i]; p = int(fresh[i].argmax()); actual = r['label']
                cm[actual][p] += 1
                correctness[r['family_id']].append(int(actual == p))
                pairs[(r['family_id'], combo, r['kind'])][r['contract']] = int(actual == p)
            assert cm == summary['arms'][arm]['by_combo'][combo]['confusion_TRUE_FALSE_UNKNOWN']
            metric_checks += 1
            for fid, values in correctness.items():
                by_family[fid][combo] = sum(values) / len(values)
        for combo in ('OO', 'OP', 'PO', 'PP'):
            for kind in ('unlisted_holder', 'positive_fact_control'):
                joint = sum(int(all(v.values())) for (fid, c, k), v in pairs.items() if c == combo and k == kind)
                assert joint == summary['arms'][arm]['pairs'][combo + ':' + kind]['both_correct']
                paired_checks += 1
        for name, fn in {
            'question_on_original_observation': lambda x: x['OP'] - x['OO'],
            'question_on_paraphrase_observation': lambda x: x['PP'] - x['PO'],
            'observation_on_original_question': lambda x: x['PO'] - x['OO'],
            'observation_on_paraphrase_question': lambda x: x['PP'] - x['OP'],
            'interaction': lambda x: x['PP'] - x['PO'] - x['OP'] + x['OO']}.items():
            v = np.asarray([fn(x) for fid, x in sorted(by_family.items())])
            generator = np.random.default_rng(stable([SEED, name]))
            draws = np.mean(v[generator.integers(0, 120, size=(5000, 120))], axis=1)
            actual = summary['arms'][arm]['contrasts'][name]
            assert abs(float(v.mean()) - actual['estimate']) < 1e-12
            assert abs(float(np.quantile(draws, .025)) - actual['lo95']) < 1e-12
            assert abs(float(np.quantile(draws, .975)) - actual['hi95']) < 1e-12
            contrasts_checked += 1
    return {'status': 'PASS', 'fresh_process': True, 'regenerated_rows': len(saved),
        'sealed_parent_cache_exact_text_bindings': len(unique),
        'probability_max_abs_delta': probability_error,
        'independent_confusion_checks': metric_checks, 'independent_joint_pair_checks': paired_checks,
        'independent_paired_bootstrap_checks': contrasts_checked,
        'question_input_identity_pairs': 960,
        'training_or_encoder_execution': False, 'protected_evaluation_opened': False}


def report():
    metrics = read(OUT / 'METRICS.json'); audit = read(OUT / 'INPUT-AUDIT.json')
    lines = ['# FF-UB-16: observation × question crossover', '',
        'Exploratory inference-only diagnosis on the 120 already-inspected UB15 EVAL families. The two sealed UB15 heads, scaler, compiler, query-role coordinates, evidence selector and feature surface are unchanged. No training, thresholds, new worlds or protected evaluation were used.', '',
        'There are 480 fixed fact/query/contract quadruples, yielding 1,920 rows. OO/PP replay existing raw renderings; only OP/PO are newly recombined raw texts (960 rows). Each pair has unchanged observable semantics and labels. Original/paraphrase here use exactly the two existing renderer constructions, not a broad English paraphrase distribution.', '',
        '## Effective interventions', '',
        f"All {audit['question_only_encoder_input_identity_pairs']} question-only pairs become byte-identical encoder inputs after the existing compiler. Their entity coordinates, selected fact and closure spans also match exactly. OO=OP and PO=PP are therefore mechanical invariance checks, not evidence of learned question-wrapper robustness.", '',
        f"Every model input already occurs in the hash-bound UB15 cache: {audit['unique_model_inputs']} unique normalized texts, zero new encoder texts or backbone passes. The frozen heads are run afresh on those exact feature rows, and their results are checked against the sealed UB15 reference probabilities.", '',
        '## Four-way results', '',
        '| Arm | Observation / question | Accuracy | TRUE recall | FALSE recall | UNKNOWN recall | FALSE/UNKNOWN pairs | TRUE controls |',
        '|---|---|---:|---:|---:|---:|---:|---:|']
    for arm in ('CONTROL', 'TEACHING'):
        for combo in ('OO', 'OP', 'PO', 'PP'):
            v = metrics['arms'][arm]['by_combo'][combo]
            f = metrics['arms'][arm]['pairs'][combo + ':unlisted_holder']['both_correct']
            t = metrics['arms'][arm]['pairs'][combo + ':positive_fact_control']['both_correct']
            lines.append(f"| {arm} | {combo} | {v['accuracy']:.1%} | {v['recall'][0]:.1%} | {v['recall'][1]:.1%} | {v['recall'][2]:.1%} | {f}/120 | {t}/120 |")
    lines += ['', 'Each combination has 480 rows: TRUE240 / FALSE120 / UNKNOWN120; the 120 families remain the statistical units. Full class confusion matrices, confidence errors, family traces and selected evidence are retained.', '',
        '## Paired effects', '', '| Arm | Contrast | Accuracy change | 95% family-bootstrap interval |',
        '|---|---|---:|---|']
    for arm in ('CONTROL', 'TEACHING'):
        for key in ('question_on_original_observation', 'observation_on_original_question', 'interaction'):
            r = metrics['arms'][arm]['contrasts'][key]
            lines.append(f"| {arm} | {key} | {r['estimate']:+.1%} | [{r['lo95']:+.1%}, {r['hi95']:+.1%}] |")
    lines += ['', '## Selector and observation audit', '',
        f"The selector covers the complete expected public HOLDS relation set for the queried item on {audit['selector_relation_coverage_correct_rows']}/{audit['all_rows']} rows; every row retains one relevant observed possession fact. Public HOLDS facts and item-completeness membership agree across original/paraphrase renderings for all {audit['quadruples']} quadruples. Raw and normalized label algebra both replay. Expected/selected relation tuples and exact closure/fact strings are recorded per case, outside model inputs.", '',
        'This rules out simple loss of the relevant possession sentence by this selector on this panel. It does not isolate fact wording, completeness-rule wording, sentence order, relative entity coordinates, pooled contextual representations or the trained decision policy. The observation intervention changes those presentation factors together. It also does not establish the full finite parser as a general English extractor.', '',
        '## Disposition', '',
        'OBSERVATION_PRESENTATION_TRANSFER_BOTTLENECK_UNDER_COMPILED_INTERFACE. The remaining measured language damage follows the observation transformation. The existing compiler already removes this particular question-wrapper difference before the encoder, so the question contrast cannot expose a neural question-syntax bottleneck here. The data do not identify which observation-side component causes the failure.', '',
        'UB15 remains the successful bounded completeness-teaching component; this diagnostic changes no champion or production checkpoint. No architecture or language-training rescue was run.', '',
        '## Cost and verification', '']
    for arm, v in metrics['costs'].items():
        lines.append(f"{arm}: {v['seconds']:.4f}s frozen-head inference, {v['cuda_peak_allocated_bytes']/1048576:.1f}MiB peak allocation, parent probability maximum difference {v['parent_probability_max_abs_delta']:.3g}.")
    lines += ['', 'Fresh-process replay rebuilds every crossover, rechecks the exact cache/text binding, reruns both frozen heads, independently recounts class confusions and primary pairs, and recomputes family-bootstrap contrasts. The final manifest binds the source, input freeze, predictions, errors, metrics, report and replay. Protected evaluation remains unopened.', '']
    with (OUT / 'REPORT.md').open('x', encoding='utf-8') as stream:
        stream.write('\n'.join(lines))


def verify_seal():
    m = read(OUT / 'RUN-MANIFEST.json')
    assert m['status'] == 'COMPLETE_AND_REPLAYED'
    for name, digest in m['files'].items():
        assert sha(OUT / name) == digest, name
    assert read(OUT / 'REPLAY.json')['status'] == 'PASS'
    print('SEALED_VERIFIED', len(m['files']), sha(OUT / 'RUN-MANIFEST.json'), flush=True)


def main():
    if '--verify-seal' in sys.argv:
        verify_seal(); return
    assert not (OUT / 'RUN-MANIFEST.json').exists()
    started = time.perf_counter()
    receipt = replay(); receipt['seconds'] = time.perf_counter() - started
    write(OUT / 'REPLAY.json', receipt)
    report()
    files = {p.relative_to(OUT).as_posix(): sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT / 'RUN-MANIFEST.json', {'identity': 'FF-UB-16', 'status': 'COMPLETE_AND_REPLAYED',
        'model_revision': REVISION, 'files': files,
        'parent_manifest_sha256': read(OUT / 'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        'protected_evaluation_opened': False})
    verify_seal()


if __name__ == '__main__':
    main()
