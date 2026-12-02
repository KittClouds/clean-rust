"""Freeze and test the consequence recorder before any DEV endpoint scoring."""
import shutil
import unittest
from common import *


def main():
    spec_path = OUT / 'CONSEQUENCE-RECORDER-SPECIFICATION-v01.json'
    if spec_path.exists():
        raise ValueError('preserve frozen recorder specification')
    fit = read(OUT / 'FIT-SPECIFICATION-v01.json')
    for name, expected in fit['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('original fit source changed ' + name)
    suite = unittest.defaultTestLoader.loadTestsFromName('test_consequence_recorder')
    tests = unittest.TextTestRunner(verbosity=2).run(suite)
    controls_path = OUT / 'CONSEQUENCE-RECORDER-CONTROLS-v01.json'
    receipt(controls_path, {'status': 'PASS' if tests.wasSuccessful() else 'FAIL',
                          'tests': tests.testsRun, 'failures': len(tests.failures), 'errors': len(tests.errors),
                          'test_source_sha256': sha(HERE / 'test_consequence_recorder.py'),
                          'synthetic_only': True, 'corpus_scored': False, 'protected_evaluation_opened': False})
    if not tests.wasSuccessful():
        raise SystemExit(1)
    names = sorted(set(fit['sources']) | {'consequence_metrics.py', 'counterfactual_metrics.py',
                   'record_consequences.py', 'freeze_consequence_recorder.py', 'test_consequence_recorder.py',
                   'continue_consequence_recorder.py'})
    sources = {name: sha(HERE / name) for name in names}
    inputs = {name: sha(OUT / name) for name in ('FIT-SPECIFICATION-v01.json', 'PUBLIC-TRAIN-VOCABULARY.json',
              'extraction-complete.json', 'MASKED-DATASET-READY.json', 'TARGET-MAP.json',
              'CONSEQUENCE-RECORDER-CONTROLS-v01.json')}
    receipt(spec_path, {'status': 'PREPARED_SYNTHETIC_CONTROLS_PASS', 'sources': sources, 'inputs': inputs,
        'run_sequence': ['linear-mixed', 'tiny-mixed', 'unary-mixed', 'cross-mixed', 'main-curriculum', 'main-mixed'],
        'prerequisite': 'All six TRAIN-FIT-COMPLETE receipts and fixed final checkpoints before DEV scoring',
        'panels': ['view-0', 'view-1', 'paired mean raw outputs', 'each renderer', 'each curriculum stage paired mean'],
        'panel_selection': 'Report all declared panels; no best-panel selection',
        'binary_threshold': 'strict logit > 0',
        'zero_denominator': 'null; no fabricated precision, recall or F1',
        'single_class_BA': 'present-class recall, with classes_present and root supports exposed',
        'numeric': 'certified finite legal successors only; regression, argmax classification and ordinal error separately',
        'support_floor': '200 canonical roots per class; candidate multiplicity is not independent support',
        'ordering': 'strict certified legal distance pairs; ties excluded; predicted ties count as incorrect',
        'ordering_views': ['unary utility', 'direct distance regression', 'expected distance classification'],
        'counterfactuals': 'Paired mean outputs; candidate ID plus unchanged observable action binding; fact tuple join',
        'counterfactual_weighting': 'Position-weighted and seed-family means both reported; one pair per family',
        'renderer_duplicates': 'Mean outputs within renderer/root before one root contribution',
        'stage_metadata': 'Verified public join metadata only, never inference input',
        'effect_masks': 'Unavailable and illegal successor targets excluded; known zero sets retained',
        'WAIT': 'Operator no-op and actual timed effects scored separately',
        'prediction_custody': 'Float32 CPU outputs, one hash-bound create-only chunk per 32 canonical roots',
        'replay_tolerance': {'absolute': 2e-5, 'relative': 2e-5},
        'replay': 'Fresh model process for all 6900 DEV roots; fixed-threshold/classification parity and metric/denominator replay',
        'later_work': ['TRAIN-fit downstream unary consequence decoder', 'oracle substitutions',
                       'conditional reverse ablations', 'readiness interpretation', 'final lane seal'],
        'DEV_scored': False, 'protected_evaluation_opened': False})
    snapshot = OUT / 'consequence-recorder-source-v01'
    snapshot.mkdir()
    for name in sources:
        shutil.copy2(HERE / name, snapshot / name)
    print('RECORDER FROZEN; SYNTHETIC CONTROLS PASS; NO DEV SCORING', flush=True)


if __name__ == '__main__':
    main()
