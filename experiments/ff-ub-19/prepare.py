"""Match D/E cases and cross raw 768D halves before the unchanged scaler."""
import copy
import shutil
import unittest
from collections import defaultdict

import numpy as np

from common import *

CONDITIONS = ('DD', 'DE', 'ED', 'EE')
WIDTH = 768


def grouped(parent_cases):
    pairs = defaultdict(dict)
    for r in parent_cases:
        key = (r['family_id'], r['kind'], r['contract'])
        assert r['condition'] not in pairs[key], key
        pairs[key][r['condition']] = r
    result = []
    for key, pair in sorted(pairs.items()):
        assert set(pair) == {'D', 'E'}, key
        a, b = pair['D'], pair['E']
        for field in ('label', 'mapping', 'canonical_question', 'selected_fact_texts',
                      'selected_closure_texts', 'ordered_public_facts'):
            assert a[field] == b[field], (key, field)
        result.append((a, b))
    return result


def cross(d, e):
    assert d.shape == e.shape == (1536,) and np.isfinite(d).all() and np.isfinite(e).all()
    out = np.empty((4, 1536), dtype=np.float32)
    for i, condition in enumerate(CONDITIONS):
        out[i, :WIDTH] = (d if condition[0] == 'D' else e)[:WIDTH]
        out[i, WIDTH:] = (d if condition[1] == 'D' else e)[WIDTH:]
    return out


def geometry(d, e, mean, std):
    output = {}
    for name, sl in (('question', slice(0, WIDTH)), ('evidence', slice(WIDTH, None))):
        a, b = d[sl].astype(np.float64), e[sl].astype(np.float64)
        delta = b - a
        za = (a - mean[sl]) / std[sl]; zb = (b - mean[sl]) / std[sl]
        norm = np.linalg.norm(a) * np.linalg.norm(b)
        output[name] = {'raw_delta_rms': float(np.sqrt(np.mean(delta * delta))),
            'raw_delta_l2': float(np.linalg.norm(delta)),
            'raw_reference_rms': float(np.sqrt(np.mean(a * a))),
            'standardized_delta_rms': float(np.sqrt(np.mean((zb - za) ** 2))),
            'standardized_delta_l2': float(np.linalg.norm(zb - za)),
            'cosine_similarity': float(np.dot(a, b) / norm) if norm > 0 else None}
    return output


def build():
    parent = list(rows(UB18 / 'CASES.jsonl'))
    paired = grouped(parent)
    saved = np.load(UB18 / 'FEATURES.npy', mmap_mode='r')
    assert saved.shape[1] == 1536 and saved.dtype == np.float32
    scaler = np.load(UB15 / 'TRAIN-SCALER.npz')
    mean, std = scaler['mean'].astype(np.float64), scaler['std'].astype(np.float64)
    assert mean.shape == std.shape == (1536,) and np.all(std > 0)
    features = np.empty((len(paired) * 4, 1536), np.float32)
    cases, donors, changes = [], [], []
    for pi, (d, e) in enumerate(paired):
        dv, ev = saved[d['unique_index']], saved[e['unique_index']]
        features[4*pi:4*pi+4] = cross(dv, ev)
        fields = {k: d[k] for k in ('family_id', 'root_id', 'kind', 'contract', 'regions', 'label')}
        pair_key = d['family_id'] + ':' + d['kind'] + ':' + d['contract']
        donors.append({**fields, 'paired_case_key': pair_key,
            'D_case_id': d['case_id'], 'E_case_id': e['case_id'],
            'D_parent_unique_index': d['unique_index'], 'E_parent_unique_index': e['unique_index'],
            'D_feature_sha256': bytes_sha(dv.tobytes()), 'E_feature_sha256': bytes_sha(ev.tobytes())})
        changes.append({**fields, 'paired_case_key': pair_key, **geometry(dv, ev, mean, std)})
        for ci, condition in enumerate(CONDITIONS):
            q = d if condition[0] == 'D' else e
            evidence = d if condition[1] == 'D' else e
            cases.append({**fields, 'case_id': 'UB19:' + pair_key + ':' + condition,
                'condition': condition, 'unique_index': 4*pi+ci, 'paired_case_key': pair_key,
                'Q_parent_unique_index': q['unique_index'],
                'E_parent_unique_index': evidence['unique_index'],
                'Q_parent_case_id': q['case_id'], 'E_parent_case_id': evidence['case_id'],
                'parent_reference_case_id': d['case_id'] if condition == 'DD' else e['case_id'] if condition == 'EE' else None,
                'representation_kind': 'NATURAL_REFERENCE' if condition in ('DD', 'EE') else 'CROSSED_CONTEXTUAL_HALVES',
                'operator_id': 'IDENTITY'})
    assert np.isfinite(features).all()
    return cases, donors, changes, features


class Tests(unittest.TestCase):
    def test_raw_cross_identity_and_no_parent_mutation(self):
        d = np.arange(1536, dtype=np.float32); e = -d - 1
        d0, e0 = d.copy(), e.copy(); out = cross(d, e)
        self.assertTrue(np.array_equal(out[0], d))
        self.assertTrue(np.array_equal(out[3], e))
        self.assertTrue(np.array_equal(out[1, :768], d[:768]))
        self.assertTrue(np.array_equal(out[1, 768:], e[768:]))
        self.assertTrue(np.array_equal(out[2, :768], e[:768]))
        self.assertTrue(np.array_equal(out[2, 768:], d[768:]))
        self.assertTrue(np.array_equal(d, d0) and np.array_equal(e, e0))

    def test_misaligned_target_refused(self):
        records = list(rows(UB18 / 'CASES.jsonl'))
        d, e = grouped(records)[0]
        wrong = copy.deepcopy(e); wrong['label'] = (d['label'] + 1) % 3
        with self.assertRaises(AssertionError):
            grouped([d, wrong])
        with self.assertRaises(AssertionError):
            grouped([d, d])


def main():
    for root, expected in ((UB15, UB15_MANIFEST), (UB17, UB17_MANIFEST), (UB18, UB18_MANIFEST)):
        assert sha(root / 'RUN-MANIFEST.json') == expected
        for name, digest in read(root / 'RUN-MANIFEST.json')['files'].items():
            assert sha(root / name) == digest, (root, name)
    ancestors = verify_inputs(full=True)
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(Tests))
    assert result.wasSuccessful() and not OUT.exists()
    cases, donors, changes, features = build()
    assert len(cases) == 1920 and len(donors) == len(changes) == 480
    assert len({r['family_id'] for r in cases}) == 120
    OUT.mkdir(); (OUT / 'source').mkdir()
    for p in HERE.glob('*.py'):
        shutil.copy2(p, OUT / 'source' / p.name)
    jsonl(OUT / 'CASES.jsonl', cases); jsonl(OUT / 'DONOR-PAIRS.jsonl', donors)
    jsonl(OUT / 'FEATURE-CHANGES.jsonl', changes); save_npy(OUT / 'FEATURES.npy', features)
    write(OUT / 'INPUT-AUDIT.json', {'cases': len(cases), 'paired_query_contract_cases': len(donors),
        'families': 120, 'Q_dimensions': WIDTH, 'E_dimensions': WIDTH,
        'features_dtype': 'float32', 'cross_before_standardization': True,
        'natural_reference_vectors_exact': True, 'case_alignment_checks': len(donors),
        'encoder_executions': 0, 'tests_passed': result.testsRun,
        'protected_evaluation_opened': False})
    inputs = {p.name: sha(p) for p in OUT.iterdir() if p.is_file()}
    for root in (UB15, UB17, UB18):
        ancestors[root] = read(root / 'RUN-MANIFEST.json')
    write(OUT / 'DESIGN-FREEZE.json', {
        'identity': 'FF-UB-19', 'status': 'FROZEN_BEFORE_HEAD_INFERENCE',
        'source_sha256': {p.name: sha(p) for p in HERE.glob('*.py')}, 'input_sha256': inputs,
        'parent_manifest_sha256': {str(p): sha(p / 'RUN-MANIFEST.json') for p in ancestors},
        'model_revision': REVISION, 'conditions': {'DD': 'Q_D + E_D', 'DE': 'Q_D + E_E',
                                                'ED': 'Q_E + E_D', 'EE': 'Q_E + E_E'},
        'features': 'Parent18 raw fp32 q/e vectors, slices [0:768]/[768:1536]; exact same-case family/kind/contract pairing; cross before unchanged UB15 scaler',
        'head': 'Exact sealed UB15 TEACHING, 98563 parameters, eval/frozen; no training/threshold/checkpoint selection',
        'primary': 'Per-condition accuracy and family-paired Q/E effects at both counterpart contexts, ED-DE comparison, and interaction; no promotion threshold',
        'secondary': 'TRUE/FALSE/UNKNOWN recall/confusion, FALSE/UNKNOWN pair joint correctness and TRUE controls, conditioned prediction transitions, confidence, raw/standardized half-vector changes',
        'geometry': 'Per matched case raw RMS/L2, cosine and frozen-scaled RMS/L2 for each768D half; aggregate mean/median/p95 and by class. Distance is not information or a causal influence estimate.',
        'bootstrap': {'unit': 'family', 'replicates': 5000, 'seed': 20261015},
        'population': '120 inspected families;480 matched cases;1920 vectors. Exploratory diagnosis only, no fresh generalization claim.',
        'limits': 'Crossed vectors may be off distribution; component sensitivity is not a unique causal pathway. Q and pooled E each contain globally contextual information, not isolated semantic modules.',
        'replay_tolerance_probabilities': 1e-6,
        'no_encoder_or_training': True, 'protected_evaluation_opened': False})
    print('HALF_CROSSOVER_FROZEN', len(cases), 'raw vectors; no encoder execution', flush=True)


if __name__ == '__main__':
    main()
