"""Bounded effect-decoder diagnostic: saved logits, no backbone/model fitting."""
import hashlib
import json
from pathlib import Path
import numpy as np

SRC = Path(__file__).resolve().parent
LEGACY = SRC.parent
OLD = Path('C:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
REDUCED = OLD / 'reduced-campaign-v01'
PACKAGE = REDUCED / 'acquisition-package-v01'
CACHE = Path('D:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
OUT = Path('C:/phoenix-target-overgraph/frizz-effect-decoder-autopsy-20261008-v01')
FIELDS = ('actual_add', 'actual_remove', 'operator_add', 'operator_remove')
GRID = [-2., -1., 0., .5, 1., 1.5, 2., 2.5, 3., 4., 5., 6., 8., 10., 12.]
METHODS = ('untouched', 'exclusive_zero', 'calibrated_binary', 'calibrated_exclusive',
           'predicate_exclusive', 'consistent', 'role_projected', 'role_consistent', 'all_unchanged')


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(',', ':'),
                                      allow_nan=False).encode()).hexdigest()


def receipt(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8') as stream:
        json.dump(value, stream, sort_keys=True, indent=2, allow_nan=False)


def partition(split):
    ordered = sorted(split['TRAIN_val_families'], key=lambda f: digest(['AUTOPSY_VAL_V01', f]))
    return {**{f: 'TRAIN_fit_probe' for f in split['fit_probe_families']},
            **{f: 'TRAIN_val_select' for f in ordered[::2]},
            **{f: 'TRAIN_val_audit' for f in ordered[1::2]}}


def renderer(text):
    line = text.splitlines()[0]
    if line.startswith('['):
        return 'cards'
    if '\t' in line:
        return 'ledger'
    # Exact renderer metadata checked separately by public TRAIN manifest.
    return 'unidentified'


def signature(action, key, entity_ids):
    tokens = []
    for value in key[1:]:
        roles = sorted(name for name, bound in action['args'].items() if bound == value)
        tokens.append('ROLE:' + '|'.join(roles) if roles else
                      ('OTHER_ENTITY' if value in entity_ids else 'LITERAL:' + str(value)))
    return json.dumps([key[0], tokens], separators=(',', ':'))


def structures(view, keys):
    ids = {entity['id'] for entity in view['bindings']}
    descriptors = [(key[0], tuple(arg if arg in ids else None for arg in key[1:]),
                    len(key) - 1) for key in keys]
    groups = {}
    for i, descriptor in enumerate(descriptors):
        groups.setdefault(descriptor, []).append(i)
    collisions = [indices for indices in groups.values() if len(indices) > 1]
    # Only explicit, uncontradicted public observations. Absence is not false.
    signs = {}
    for item in view['observed_relations']:
        key = tuple([item['predicate'], *item['args']])
        signs.setdefault(key, set()).add(bool(item['polarity']))
    observed = [next(iter(signs[k])) if k in signs and len(signs[k]) == 1 else None for k in keys]
    scheduled = {tuple(item['key']) for item in view['scheduled_observations']}
    signatures = [[signature(action, key, ids) for key in keys] for action in view['actions']]
    return {'collisions': collisions, 'observed': observed,
            'scheduled': [key in scheduled for key in keys], 'any_schedule': bool(scheduled),
            'signatures': signatures,
            'nonentity_fact_arguments': sum(arg not in ids for key in keys for arg in key[1:])}


def exclusive(margins):
    result = np.zeros(margins.shape, dtype=bool)
    for first in (0, 2):
        a, b = margins[..., first], margins[..., first + 1]
        result[..., first] = (a > 0) & (a > b)
        result[..., first + 1] = (b > 0) & (b > a)
    return result


def decode(row, logits, method, calibration):
    if method == 'all_unchanged':
        return np.zeros(logits.shape, dtype=bool)
    if method == 'untouched':
        return logits > 0
    if method == 'exclusive_zero':
        return exclusive(logits)
    threshold = np.broadcast_to(np.array(calibration['global_thresholds']), logits.shape)
    if method == 'predicate_exclusive':
        threshold = np.array([calibration['predicate_thresholds'].get(key[0],
                              calibration['global_thresholds']) for key in row['keys']])[None]
    margins = logits - threshold
    prediction = margins > 0 if method == 'calibrated_binary' else exclusive(margins)
    if method in ('role_projected', 'role_consistent'):
        for i, action in enumerate(row['actions']):
            for j, sig in enumerate(row['structure']['signatures'][i]):
                for field in range(4):
                    name = action['type'] + '/' + str(field)
                    templates = calibration['role_templates'].get(name)
                    # A wholly unsupported action/head is explicitly left unchanged.
                    if templates is not None and sig not in templates and not (
                            field < 2 and row['structure']['scheduled'][j]):
                        prediction[i, j, field] = False
    if method in ('consistent', 'role_consistent'):
        for j, present in enumerate(row['structure']['observed']):
            if present is True:
                prediction[:, j, 0] = False
            elif present is False:
                prediction[:, j, 1] = False
        for i, action in enumerate(row['actions']):
            if action['type'] == 'WAIT':
                prediction[i, :, 2:] = False
                if not row['structure']['any_schedule']:
                    prediction[i, :, :2] = False
    return prediction


def rows():
    import torch
    index = read(OUT / 'TRAIN-PREDICTIONS.json')
    for name, expected in index['chunks'].items():
        path = OUT / 'predictions' / name
        if sha(path) != expected:
            raise ValueError('diagnostic prediction drift')
        yield from torch.load(path, mmap=True, weights_only=False)


def arrays(row):
    logits = row['logits'].numpy()
    return logits.mean(0), row['truth'].numpy().astype(bool), row['legal'].numpy().astype(bool)


def fixed_calibration(samples):
    selected = [r for r in samples if r['partition'] == 'TRAIN_fit_probe']
    # Equal root weighting in candidate-exact threshold objective; no menu multiplication.
    maxima, minima, weights = [], [], []
    for row in selected:
        logits, truth, legal = arrays(row)
        if not legal.any():
            continue
        a, y = logits[legal], truth[legal]
        maxima.append(np.where(~y, a, -np.inf).max(1))
        minima.append(np.where(y, a, np.inf).min(1))
        weights.extend([1 / int(legal.sum())] * int(legal.sum()))
    lo, hi, w = np.concatenate(maxima), np.concatenate(minima), np.array(weights)
    chosen, grid_results = [], {}
    for first in (0, 2):
        scores = []
        for a in GRID:
            for b in GRID:
                t = np.array([a, b])
                exact = ((lo[:, first:first+2] <= t) & (hi[:, first:first+2] > t)).all(1)
                scores.append({'thresholds': [a, b], 'root_balanced_candidate_joint_exact': float(w @ exact / w.sum())})
        best = max(scores, key=lambda s: (s['root_balanced_candidate_joint_exact'],
                                         -sum(s['thresholds']), -s['thresholds'][0]))
        chosen.extend(best['thresholds'])
        grid_results['actual' if first == 0 else 'operator'] = scores
    # Per-predicate thresholds optimize pooled per-field F1, only sufficient TRAIN-fit support.
    aggregate, support, templates = {}, {}, {}
    for row in selected:
        logits, truth, legal = arrays(row)
        for j, key in enumerate(row['keys']):
            if not legal.any(): continue
            pred = key[0]
            counts = aggregate.setdefault(pred, np.zeros((4, len(GRID), 3), dtype=np.int64))
            a, y = logits[legal, j], truth[legal, j]
            for field in range(4):
                support.setdefault((pred, field), set())
                if y[:, field].any(): support[pred, field].add(row['family_id'])
                positive = a[:, field, None] > np.array(GRID)
                counts[field, :, 0] += (positive & y[:, field, None]).sum(0)
                counts[field, :, 1] += (positive & ~y[:, field, None]).sum(0)
                counts[field, :, 2] += (~positive & y[:, field, None]).sum(0)
        for i, action in enumerate(row['actions']):
            if not legal[i]: continue
            for field in range(4):
                name = action['type'] + '/' + str(field)
                templates.setdefault(name, set())
                for j in np.flatnonzero(truth[i, :, field]):
                    # Actual scheduled effects are not learned as candidate-role templates.
                    if field < 2 and row['structure']['scheduled'][j]: continue
                    templates[name].add(row['structure']['signatures'][i][j])
    per_predicate, predicate_support = {}, {}
    for pred, counts in aggregate.items():
        thresholds = chosen.copy()
        predicate_support[pred] = [len(support[pred, k]) for k in range(4)]
        for field in range(4):
            if len(support[pred, field]) < 50: continue
            tp, fp, fn = counts[field].T
            f1 = np.divide(2*tp, 2*tp+fp+fn, out=np.zeros(len(GRID)), where=(2*tp+fp+fn)>0)
            thresholds[field] = GRID[int(f1.argmax())]
        per_predicate[pred] = thresholds
    return {'global_thresholds': chosen, 'global_grid': grid_results,
            'predicate_thresholds': per_predicate, 'predicate_positive_family_support': predicate_support,
            'role_templates': {name: sorted(value) for name, value in templates.items()},
            'fit_population': 'TRAIN_fit_probe only', 'no_gradient_updates': True}
