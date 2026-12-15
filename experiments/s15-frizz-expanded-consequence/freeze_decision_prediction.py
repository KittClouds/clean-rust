"""Freeze builder/controls prospectively; decoder fit ABI/dose comes after TRAIN census."""
import shutil
import unittest
from common import *
from decision_features import layout
from record_consequences import RUNS


def main():
    spec_path = OUT / 'DECISION-PREDICTION-SPECIFICATION-v01.json'
    if spec_path.exists():
        raise ValueError('preserve prediction specification')
    manifests = ('FIT-SPECIFICATION-v01.json', 'FIT-EXECUTION-REPAIR-v02.json',
                 'FIT-EXECUTION-REPAIR-v03.json', 'CONSEQUENCE-RECORDER-SPECIFICATION-v01.json',
                 'PREPARED-DECISION-TOOLS-v01.json')
    source_names = set()
    for manifest in manifests:
        for name, expected in read(OUT / manifest)['sources'].items():
            if sha(HERE / name) != expected:
                raise ValueError('existing frozen/prepared source drift ' + name)
            source_names.add(name)
    suite = unittest.TestSuite()
    for module in ('test_decision_builder', 'test_decision_features', 'test_decision_model', 'test_decision_metrics'):
        suite.addTests(unittest.defaultTestLoader.loadTestsFromName(module))
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    controls_path = OUT / 'DECISION-PREDICTION-CONTROLS-v01.json'
    receipt(controls_path, {'status': 'PASS' if result.wasSuccessful() else 'FAIL',
        'tests': result.testsRun, 'failures': len(result.failures), 'errors': len(result.errors),
        'synthetic_only': True, 'corpus_scored': False, 'protected_evaluation_opened': False})
    if not result.wasSuccessful():
        raise SystemExit(1)
    source_names.update(('build_decision_features.py', 'test_decision_builder.py',
        'continue_decision_features.py', 'freeze_decision_prediction.py',
        'decision_features.py', 'decision_model.py', 'decision_metrics.py',
        'test_decision_features.py', 'test_decision_model.py', 'test_decision_metrics.py'))
    input_names = (*manifests, 'PUBLIC-TRAIN-VOCABULARY.json', 'extraction-complete.json',
                   'MASKED-DATASET-READY.json', 'TARGET-MAP.json', controls_path.name)
    names, groups = layout(read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json'))
    receipt(spec_path, {'status': 'PREPARED_SYNTHETIC_CONTROLS_PASS',
        'sources': {name: sha(HERE / name) for name in sorted(source_names)},
        'inputs': {name: sha(OUT / name) for name in input_names},
        'split': 'TRAIN', 'roots': 42000, 'run_sequence': list(RUNS),
        'prerequisite': 'All six fixed final fits and all consequence recorder fresh-process replays complete',
        'checkpoint_policy': 'All final checkpoint identities must match completed consequence recorder/replay',
        'feature_names': names, 'feature_groups': groups,
        'feature_source': 'Frozen named consequence heads, observable goal/fact/candidate bindings and public edge cost',
        'excluded_inputs': ['latent state', 'existing utility', 'teacher certificates',
                            'canonical legality', 'selected IDs', 'optimal-set IDs'],
        'teacher_masks_in_feature_cache': False,
        'panels': ['view-0', 'view-1', 'paired mean raw outputs before sigmoid/pooling'],
        'paired_contract': 'Both original renderings retained together in each canonical root; no independent samples',
        'normalization': 'Not fitted here; future TRAIN-only root-balanced coordinate fit',
        'decoder_fit': 'Not started; ABI and fixed dose must be frozen after TRAIN feature census',
        'float_custody': 'Float32 CPU named output packing; byte parity controls; one create-only tensor per 32 roots',
        'restart_policy': 'Hash-checked completed prefixes only; preserve interrupted and failed attempts',
        'DEV_decision_scored': False, 'protected_evaluation_opened': False})
    snapshot = OUT / 'decision-prediction-source-v01'
    snapshot.mkdir()
    for name in source_names:
        shutil.copy2(HERE / name, snapshot / name)
    print('TRAIN DECISION FEATURE BUILDER FROZEN; 43 SYNTHETIC CONTROLS; NO CORPUS EXECUTION', flush=True)


if __name__ == '__main__':
    main()
