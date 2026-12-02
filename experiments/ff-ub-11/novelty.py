"""Predeclared canonical-overlap sensitivity slices; no fitting or selection."""
import sys
from common import *


def calculate():
    addendum = read(OUT / 'NOVELTY-ADDENDUM.json')
    assert sha(HERE / 'novelty.py') == addendum['implementation_sha256']
    assert sha(OUT / 'CANONICAL-COLLISION-PREFLIGHT.json') == addendum['input_audit_sha256']
    import numpy as np
    import fit  # supplies the same ABI to the sealed generic metric helper
    h = frozen('score', UB10)
    all_cases = list(rows(OUT / 'CASES.jsonl'))
    train_texts = {r['text'] for r in all_cases if r['split'] == 'TRAIN'}
    dev = [r for r in all_cases if r['split'] == 'DEV']
    overlap_roots = {r['root_id'] for r in dev if r['text'] in train_texts}
    assert len(overlap_roots) == 5
    pred = np.load(OUT / 'COMPILED-PROBABILITIES.npy')
    old = np.load(UB09 / 'candidate-probabilities-v02.npy')
    result = {'identity': 'FF-UB-11 canonical-overlap sensitivity',
              'no_new_fitting': True, 'excluded_overlapping_roots': sorted(overlap_roots),
              'slices': {}}
    for name, predicate in [
        ('canonical_text_unseen_in_TRAIN', lambda r: r['text'] not in train_texts),
        ('whole_family_exclusion', lambda r: r['root_id'] not in overlap_roots)]:
        ids = [i for i, r in enumerate(dev) if predicate(r)]
        item = {'rows': len(ids), 'families': len({dev[i]['root_id'] for i in ids}), 'metrics': {}}
        for condition, probs in [('UB11', pred), ('UB09', old)]:
            item['metrics'][condition] = {'all': h.metric([dev[i] for i in ids], probs[ids]), 'by_view': {}}
            for view in VIEWS:
                jj = [i for i in ids if dev[i]['variant'] == view]
                item['metrics'][condition]['by_view'][view] = h.metric([dev[i] for i in jj], probs[jj])
        result['slices'][name] = item
    return result


def main():
    result = calculate()
    if '--verify' in sys.argv:
        assert result == read(OUT / 'NOVELTY-DIAGNOSTIC.json')
        write(OUT / 'NOVELTY-REPLAY.json', {'status': 'PASS', 'fresh_process': True,
            'prediction_only_replay': True, 'slice_metrics_exact': True,
            'protected_evaluation_opened': False})
        print('NOVELTY_REPLAY_PASS')
        return
    write(OUT / 'NOVELTY-DIAGNOSTIC.json', result)
    lines = ['# Canonical-overlap sensitivity', '',
        'This diagnostic was declared from input-only overlap before the head fit. Normalization exposes five exact TRAIN/DEV canonical-input overlaps (15 DEV rows across five families). No row was moved across splits; the complete fixed panel remains primary. The stronger sensitivity slice removes all six views of those five families, leaving 582 rows across 97 families.', '',
        '| Slice / view | UB-09 accuracy | UB-11 accuracy |', '|---|---:|---:|']
    for name, item in result['slices'].items():
        a, b = item['metrics']['UB09'], item['metrics']['UB11']
        lines.append(f"| {name}: all ({item['rows']} rows) | {100*a['all']['accuracy']:.1f}% | {100*b['all']['accuracy']:.1f}% |")
        for view in VIEWS:
            lines.append(f"| {name}: {view} | {100*a['by_view'][view]['accuracy']:.1f}% | {100*b['by_view'][view]['accuracy']:.1f}% |")
    (OUT / 'NOVELTY-DIAGNOSTIC.md').write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print('NOVELTY_SLICES_COMPLETE')


if __name__ == '__main__':
    main()
