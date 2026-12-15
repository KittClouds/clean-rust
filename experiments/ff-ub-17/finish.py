"""Fresh semantic/adapter, sampled encoder, head and independent metric replay."""
import sys
import time
from collections import defaultdict

import numpy as np

from common import *


def replay():
    import prepare
    from run import infer
    check_freeze(); verify_inputs(full=True)
    for root, digest in ((UB15, UB15_MANIFEST), (UB16, UB16_MANIFEST)):
        assert sha(root / 'RUN-MANIFEST.json') == digest
        for name, h in read(root / 'RUN-MANIFEST.json')['files'].items():
            assert sha(root / name) == h, (root, name)
    legacy = prepare.legacy_parity(); assert legacy == 960
    generated = prepare.build(); cases = list(rows(OUT / 'CASES.jsonl'))
    assert len(generated) == len(cases) == 1920
    for a, b in zip(generated, cases):
        for key, value in a.items():
            assert value == b[key], (a['case_id'], key)
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    parent = np.load(UB15 / 'FEATURES.npy', mmap_mode='r')
    copied = 0
    for i, r in enumerate(unique):
        if r['parent_unique_index'] is not None:
            assert np.array_equal(features[i], parent[r['parent_unique_index']]); copied += 1
    extraction = read(OUT / 'EXTRACTION.json')
    new_ids = extraction['new_unique_ids']; new_items = [unique[i] for i in new_ids]
    sample = sorted(range(len(new_ids)), key=lambda i: stable(['replay', new_items[i]['text_sha256']]))[:48]
    regenerated_features, _ = frozen('extract', UB12).encode(new_items, samples=sample)
    feature_delta = max(float(np.max(np.abs(regenerated_features[i] - features[new_ids[i]]))) for i in sample)
    assert feature_delta <= 1e-4
    probabilities, _ = infer(cases, features)
    saved = np.load(OUT / 'PROBABILITIES.npy')
    probability_delta = float(np.max(np.abs(probabilities - saved))); assert probability_delta <= 1e-6
    m = read(OUT / 'METRICS.json'); guesses = probabilities.argmax(1)
    family_scores = defaultdict(dict)
    joint_checks = 0
    for condition in ('A', 'B', 'C', 'D'):
        ids = [i for i, r in enumerate(cases) if r['condition'] == condition]
        cm = np.zeros((3, 3), dtype=int); correct_by_family = defaultdict(list); pairs = defaultdict(dict)
        for i in ids:
            r = cases[i]; y, p = r['label'], int(guesses[i])
            cm[y, p] += 1; correct_by_family[r['family_id']].append(int(y == p))
            pairs[(r['family_id'], r['kind'])][r['contract']] = int(y == p)
        assert cm.tolist() == m['by_condition'][condition]['confusion_TRUE_FALSE_UNKNOWN']
        for fid, values in correct_by_family.items():
            family_scores[fid][condition] = sum(values) / len(values)
        for kind in ('unlisted_holder', 'positive_fact_control'):
            n = sum(int(all(v.values())) for (fid, k), v in pairs.items() if k == kind)
            assert n == m['pairs'][condition + ':' + kind]['both_correct']; joint_checks += 1
    functions = {
        'fact_at_original_closure': lambda x: x['B'] - x['A'],
        'fact_at_paraphrase_closure': lambda x: x['D'] - x['C'],
        'closure_at_original_fact': lambda x: x['C'] - x['A'],
        'closure_at_paraphrase_fact': lambda x: x['D'] - x['B'],
        'interaction': lambda x: x['D'] - x['C'] - x['B'] + x['A']}
    for key, fn in functions.items():
        values = np.array([fn(x) for fid, x in sorted(family_scores.items())])
        rng = np.random.default_rng(stable([SEED, key]))
        draws = values[rng.integers(0, 120, size=(5000, 120))].mean(1)
        actual = m['contrasts'][key]
        assert abs(float(values.mean()) - actual['estimate']) < 1e-12
        assert abs(float(np.quantile(draws, .025)) - actual['lo95']) < 1e-12
        assert abs(float(np.quantile(draws, .975)) - actual['hi95']) < 1e-12
    return {'status': 'PASS', 'fresh_process': True, 'regenerated_hybrid_rows': len(cases),
        'legacy_adapter_exact_parity_rows': legacy, 'copied_features_exact_checks': copied,
        'sampled_fresh_encoder_rows': len(sample), 'feature_max_abs_delta': feature_delta,
        'probability_max_abs_delta': probability_delta,
        'independent_confusion_checks': 4, 'independent_primary_pair_checks': joint_checks,
        'independent_paired_bootstrap_checks': len(functions),
        'parent_A_probability_max_abs_delta': m['parent_A_probability_max_delta'],
        'training_or_tuning': False, 'protected_evaluation_opened': False}


def report():
    m = read(OUT / 'METRICS.json'); audit = read(OUT / 'INPUT-AUDIT.json')
    extraction = read(OUT / 'EXTRACTION.json')
    lines = ['# FF-UB-17: selected possession fact × completeness wording', '',
        'Exploratory inference-only localization on the same 120 inspected UB15 EVAL families. The exact UB15 teaching head, scaler, frozen UltraBERT encoder and final question/evidence pooling remain unchanged. No optimizer, training, threshold, checkpoint selection, new worlds or protected evaluation.', '',
        '## Effective intervention', '',
        'A uses original selected possession wording and original completeness text. B changes only the item-selected possession sentence to the existing passive form. C changes only the complete public completeness block to its existing paraphrased form. D changes both. All unrelated possession statements, AT/state/container facts, intro, question, fact-sentence order, queried roles and entity-coordinate assignments remain identical. Each source observation contributes four rows; there are 480 source query/contract situations and 1,920 total rows.', '',
        'The possession intervention is deliberately narrower than changing every factual sentence: only HOLDS(_, queried item) is rewritten (one selected sentence in every case). The complete-block intervention includes its inventory headings and closure/UNKNOWN rules, with the exact same listed items and state inventories. Original five-sentence closure becomes the existing four-sentence alternative; its token count and downstream context may change.', '',
        'The old parser coupled closure grammar to introduction wording and rejected mixed blocks. A prospective text-only layout-v01 adapter recognizes either existing closure format independently of the intro. It changes no truth algebra, relation regex, item selection or pooling. Original/full-paraphrase normalization, coordinate mapping and selection trace match the old parser exactly on 960 legacy rows; the original-A input is byte-identical to UB15.', '',
        '## Main results', '',
        '| Condition | Selected fact / closure | Accuracy | TRUE recall | FALSE recall | UNKNOWN recall | FALSE→UNKNOWN both correct | TRUE controls both correct |',
        '|---|---|---:|---:|---:|---:|---:|---:|']
    labels = {'A': 'original / original', 'B': 'passive / original',
              'C': 'original / paraphrased', 'D': 'passive / paraphrased'}
    for c in ('A', 'B', 'C', 'D'):
        v = m['by_condition'][c]
        f = m['pairs'][c + ':unlisted_holder']['both_correct']
        t = m['pairs'][c + ':positive_fact_control']['both_correct']
        lines.append(f"| {c} | {labels[c]} | {v['accuracy']:.1%} | {v['recall'][0]:.1%} | {v['recall'][1]:.1%} | {v['recall'][2]:.1%} | {f}/120 | {t}/120 |")
    historical = read(UB15 / 'METRICS.json')['arms']['TEACHING']['by_view']['paraphrase']
    lines += ['', 'Each condition has TRUE240/FALSE120/UNKNOWN120 support. Positive controls and wrong-holder completeness pairs remain separate endpoints. The 120 independent families are the bootstrap unit; dependent candidate/contract/condition rows are never counted as independent trials.', '',
        f"The historical full UB16/UB15 paraphrase accuracy was {historical['accuracy']:.1%} on these same query/contract families. D is not that full rendering: the other facts, introduction and ordering stay original here. A gap between D and the historical full paraphrase therefore leaves additional presentation factors unresolved.", '',
        '## Family-paired factorial effects', '',
        '| Contrast | Accuracy change | 95% family-bootstrap interval |', '|---|---:|---|']
    for key, value in m['contrasts'].items():
        lines.append(f"| {key} | {value['estimate']:+.1%} | [{value['lo95']:+.1%}, {value['hi95']:+.1%}] |")
    lines += ['', 'No numerical promotion gate is imposed. These effects locate the triggering text intervention on the tested panel. They do not identify a local neural cause: changing one sentence or closure block can alter contextual token states throughout the sequence.', '',
        '## Integrity and limits', '',
        f"All {audit['selected_relation_semantic_checks']} hybrids retain the complete expected item-selected HOLDS evidence, public inventory membership and original target. All {audit['original_fact_order_and_nonselected_fact_byte_checks']} preserve original fact ordering and unrelated fact bytes; all {audit['identical_role_coordinate_checks']} retain the original role-coordinate mapping. Raw inputs, exact selected fact/closure spans, probabilities, confidence, errors and TRUE/FALSE/UNKNOWN transition matrices are saved.", '',
        'This is not fresh generalization evidence and does not establish arbitrary English grounding. The adapter is an explicit engineered grammar extension. Inference never receives semantic labels or canonical hidden truth; reference metadata is scorer/audit-side only.', '',
        '## Cost and replay', '',
        f"Frozen extraction encoded {extraction['new_encoder_inputs']} new texts in {extraction['seconds_excluding_model_load']:.2f}s excluding load, and copied {extraction['copied_parent_inputs']} exact parent-cache inputs. Peak extraction allocation was {extraction['peak_cuda_allocated_bytes']/1048576:.1f}MiB. Head inference took {m['cost']['seconds']:.4f}s. A-to-parent maximum probability difference was {m['parent_A_probability_max_delta']:.3g}.", '',
        'Fresh-process replay regenerates every hybrid, repeats legacy adapter parity, compares every copied feature, re-extracts 48 fixed new feature rows in original padded groups, reruns all head probabilities, independently recounts confusion matrices/primary pairs, and recomputes paired bootstrap effects. The final seal binds all source, inputs, features, predictions, reports and replay. Protected evaluation remained unopened.', '']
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
    write(OUT / 'RUN-MANIFEST.json', {'identity': 'FF-UB-17', 'status': 'COMPLETE_AND_REPLAYED',
        'model_revision': REVISION, 'files': files,
        'parent_manifest_sha256': read(OUT / 'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        'protected_evaluation_opened': False})
    verify_seal()


if __name__ == '__main__':
    main()
