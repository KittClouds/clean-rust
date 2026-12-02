"""Prospective census/controls freeze, without corpus census or decoder contact."""
import shutil
import unittest
from common import *
from decision_train_census import SPEC_NAME, PANELS


def main():
    spec_path = OUT / SPEC_NAME
    if spec_path.exists():
        raise ValueError('preserve census specification')
    parent = 'DECISION-PREDICTION-SPECIFICATION-v01.json'
    source_names = set()
    for name, expected in read(OUT / parent)['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('frozen prediction source drift ' + name)
        source_names.add(name)
    suite = unittest.TestSuite()
    for module in ('test_decision_census', 'test_decision_builder', 'test_decision_features',
                   'test_decision_model', 'test_decision_metrics'):
        suite.addTests(unittest.defaultTestLoader.loadTestsFromName(module))
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    controls_path = OUT / 'DECISION-CENSUS-CONTROLS-v01.json'
    receipt(controls_path, {'status': 'PASS' if result.wasSuccessful() else 'FAIL',
        'tests': result.testsRun, 'failures': len(result.failures), 'errors': len(result.errors),
        'synthetic_only': True, 'corpus_scored': False, 'protected_evaluation_opened': False})
    if not result.wasSuccessful():
        raise SystemExit(1)
    source_names.update(('decision_train_census.py', 'test_decision_census.py',
                         'continue_decision_census.py', 'freeze_decision_census.py'))
    receipt(spec_path, {'status': 'PREPARED_SYNTHETIC_CONTROLS_PASS',
        'sources': {name: sha(HERE / name) for name in sorted(source_names)},
        'inputs': {name: sha(OUT / name) for name in (parent, controls_path.name)},
        'split': 'TRAIN', 'roots': 42000, 'canonical_roots_per_family': 2,
        'feature_stage_guard': 'Complete all-six TRAIN feature receipt required before any census contact',
        'panels': list(PANELS), 'dtype': 'Float32 features; Float64 accumulated moments',
        'normalization': 'Root-uniform moments per run/panel and both renderings; no DEV moments',
        'support_targets': 'Certified total policy-cost order only; unknown/null not numeric zero',
        'decoder_training': 'Not started; common decoder ABI/dose still follows actual TRAIN census',
        'DEV_decision_scored': False, 'protected_evaluation_opened': False})
    snapshot = OUT / 'decision-census-source-v01'
    snapshot.mkdir()
    for name in source_names:
        shutil.copy2(HERE / name, snapshot / name)
    print('TRAIN CENSUS FROZEN; SYNTHETIC CONTROLS PASS; NO CORPUS EXECUTION', flush=True)


if __name__ == '__main__':
    main()
