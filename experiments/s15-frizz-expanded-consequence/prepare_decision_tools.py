"""Snapshot tested diagnostic helpers; not a downstream corpus-fit freeze."""
import shutil
import unittest
from common import HERE, OUT, receipt, read, sha


def main():
    for manifest in ('FIT-SPECIFICATION-v01.json', 'FIT-EXECUTION-REPAIR-v02.json',
                     'PREPARED-DECISION-METRICS-v01.json'):
        for name, expected in read(OUT / manifest)['sources'].items():
            if sha(HERE / name) != expected:
                raise ValueError('prepared/frozen source changed ' + name)
    suite = unittest.TestSuite()
    for module in ('test_decision_features', 'test_decision_model', 'test_decision_metrics'):
        suite.addTests(unittest.defaultTestLoader.loadTestsFromName(module))
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    names = ('decision_features.py', 'test_decision_features.py', 'decision_model.py',
             'test_decision_model.py', 'decision_metrics.py', 'test_decision_metrics.py',
             'prepare_decision_tools.py')
    receipt(OUT / 'PREPARED-DECISION-TOOLS-v01.json', {
        'status': 'SYNTHETIC_CONTROLS_PASS' if result.wasSuccessful() else 'FAIL',
        'tests': result.testsRun, 'failures': len(result.failures), 'errors': len(result.errors),
        'sources': {name: sha(HERE / name) for name in names},
        'original_fit_and_execution_repair_sources_unchanged': True,
        'source_stage': 'Prepared helpers; final downstream ABI/dose freeze still pending',
        'known_solvable_control': 'Synthetic CPU unary decoder acquires all strict certified cost orders',
        'learned_inputs': 'Named decoded consequences and observable goal/argument fact-pooling only',
        'excluded_inputs': ['latent state', 'existing utility', 'selected ID', 'optimal IDs', 'canonical legality'],
        'oracle_substitutions': ['effects', 'goal progress', 'distance/cost/reachability',
                                'effects+goal progress', 'effects+distance/cost', 'all consequence fields'],
        'oracle_unavailable_or_illegal': 'Keep learned fields; never use teacher masks to prune menus',
        'oracle_null_numeric': 'Retain learned scalar; substitute explicit reachability category, never numeric zero',
        'oracle_custody': 'Simulator-assisted diagnostics only, not an inference ABI',
        'normalization': 'TRAIN-only root-balanced coordinate statistics',
        'training_order_target': 'Public first-edge cost + certified remaining policy cost; strict finite orders only',
        'reverse_ablation': 'TRAIN-mean replacement of one named learned group; preserve public first-edge cost',
        'scope_limitations': ['No dataset/model outputs inspected by these helper controls',
                              'No downstream corpus training or DEV ranking',
                              'Scheduling, corpus joins, ordering recorder, replay and seal still required'],
        'downstream_corpus_training_started': False, 'DEV_scored': False,
        'protected_evaluation_opened': False})
    if not result.wasSuccessful():
        raise SystemExit(1)
    snapshot = OUT / 'prepared-decision-tools-source-v01'
    snapshot.mkdir()
    for name in names:
        shutil.copy2(HERE / name, snapshot / name)


if __name__ == '__main__':
    main()
