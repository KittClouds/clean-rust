"""Save synthetic ranking controls only; downstream ABI/dose remain unbound."""
import shutil
import unittest
from common import HERE, OUT, receipt, sha


def main():
    suite = unittest.defaultTestLoader.loadTestsFromName('test_decision_metrics')
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    files = ('decision_metrics.py', 'test_decision_metrics.py', 'prepare_decision_metrics.py')
    receipt(OUT / 'PREPARED-DECISION-METRICS-v01.json', {
        'status': 'SYNTHETIC_CONTROLS_PASS' if result.wasSuccessful() else 'FAIL',
        'tests': result.testsRun, 'failures': len(result.failures), 'errors': len(result.errors),
        'sources': {name: sha(HERE / name) for name in files},
        'scope': 'Prepared ranking metrics; no model, target bank, or checkpoint scored',
        'endpoint_contract': 'Logged action and optimal set separately masked/denominated',
        'absent_target': 'Unscored; never coerced to a public candidate',
        'filtered_target': 'Eligible miss with zero reciprocal rank, not removed from denominator',
        'empty_optimal_set': 'Unscored; never a hit',
        'tie_rule': 'Stable public candidate order',
        'menu_filter': 'Public permission and CERTAIN_ILLEGAL only; UNRESOLVED retained',
        'gold_type': 'Separate diagnostic, never unrestricted input',
        'required_before_downstream_contact': [
            'All fixed consequence fits and recorder replays complete',
            'Freeze downstream feature ABI and TRAIN dose on TRAIN predictions',
            'Add downstream ordering, substitutions and conditional ablation controls'],
        'downstream_training_started': False, 'DEV_scored': False,
        'protected_evaluation_opened': False})
    if not result.wasSuccessful():
        raise SystemExit(1)
    snapshot = OUT / 'prepared-decision-metrics-source-v01'
    snapshot.mkdir()
    for name in files:
        shutil.copy2(HERE / name, snapshot / name)


if __name__ == '__main__':
    main()
