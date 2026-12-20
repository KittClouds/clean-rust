"""Prospective subset adapter freeze; no DEV rows or model forwards."""
import shutil
import unittest
from datetime import datetime, timezone
from common import *
from reduced_rules_v01 import REDUCED, CONTRACT, SPLIT, guard_reduced
from record_reduced_v01 import SPEC


def main():
    guard_reduced()
    if SPEC.exists():
        raise ValueError('preserve reduced recorder specification')
    if (REDUCED / 'recorder-v01').exists():
        raise ValueError('recorder must be frozen before DEV contact')
    torch.set_num_threads(2)
    suite = unittest.defaultTestLoader.loadTestsFromName('test_reduced_recorder_v01')
    tests = unittest.TextTestRunner(verbosity=2).run(suite)
    controls = REDUCED / 'RECORDER-CONTROLS-v01.json'
    receipt(controls, {'status': 'PASS' if tests.wasSuccessful() else 'FAIL',
                      'tests': tests.testsRun, 'failures': len(tests.failures), 'errors': len(tests.errors),
                      'synthetic_only': True, 'corpus_scored': False,
                      'test_source_sha256': sha(HERE / 'test_reduced_recorder_v01.py'),
                      'protected_evaluation_opened': False})
    if not tests.wasSuccessful():
        raise SystemExit(1)
    old = read(OUT / 'CONSEQUENCE-RECORDER-SPECIFICATION-v01.json')
    for name, expected in old['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('historical recorder source drift ' + name)
    names = set(old['sources']) | {'reduced_recorder_metrics_v01.py', 'record_reduced_v01.py',
            'test_reduced_recorder_v01.py', 'freeze_reduced_recorder_v01.py', 'REDUCED-RECORDER-v01.md'}
    sources = {name: sha(HERE / name) for name in sorted(names)}
    inputs = {str(path): sha(path) for path in (CONTRACT, SPLIT, controls,
              OUT / 'CONSEQUENCE-RECORDER-SPECIFICATION-v01.json')}
    receipt(SPEC, {'status': 'PREPARED_SYNTHETIC_CONTROLS_PASS_NO_DEV_CONTACT',
        'observed_utc': datetime.now(timezone.utc).isoformat(), 'sources': sources, 'inputs': inputs,
        'arms': ['tiny', 'main'],
        'prerequisite': 'Both adaptive TRAIN endpoints fixed, finite/hash-checked, stopping rule replayed before DEV',
        'panels': ['paired mean', 'view-0', 'view-1', 'stage', 'renderer', 'candidate-count range'],
        'panel_selection': 'All declared panels reported; no best-panel selection',
        'candidate_count_ranges': ['1-8', '9-16', '17-32', '33-64', '65+'],
        'masks': 'Exact qualified legal-successor and finite-numeric masks; unknown/null never zero',
        'binary_threshold': 'strict logit > 0',
        'numeric': 'Direct regression and argmax classification/ordinal error, each distance and both costs',
        'ordering': 'Strict certified legal-vs-legal distance and both-cost pairs; same/cross-type and WAIT separately',
        'ordering_views': ['direct regression', 'expected classification'],
        'utility': 'Random legacy head omitted; no learned unary utility claim',
        'ties': 'True ties excluded from strict accuracy with support; predicted ties fail',
        'counterfactuals': 'Canonical family pair; candidate ID plus unchanged observable binding; fact tuple join',
        'renderer': 'Paired nuisance views, not independent roots; duplicates averaged within renderer/root',
        'uncertainty_cluster': 'Seed family; report per-panel family count, no independence claim for paired rows',
        'zero_denominator': 'null, not a fabricated success',
        'decision_ranking': 'Not run; no selected-candidate endpoint, oracle substitutions, reverse ablations or decoder',
        'prediction_custody': 'Create-only float32 CPU tensor chunks in isolated reduced namespace',
        'replay_tolerance': {'absolute': 2e-5, 'relative': 2e-5},
        'replay': 'Fresh process reforward all 6900 DEV roots; strict threshold/class/ordering parity and all metrics/supports',
        'costs': 'Cached-state recorder costs separate from historical frozen Qwen extraction cost',
        'old_all_six_guard_unchanged': True, 'DEV_scored': False, 'protected_evaluation_opened': False})
    snapshot = REDUCED / 'recorder-source-v01'
    snapshot.mkdir()
    for name in sources:
        shutil.copy2(HERE / name, snapshot / name)
    print('REDUCED RECORDER FROZEN; SYNTHETIC CONTROLS PASS; DEV UNOPENED', flush=True)


if __name__ == '__main__':
    main()
