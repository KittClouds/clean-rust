"""Synthetic runner identity controls; no corpus or model contact."""
import unittest
from unittest.mock import patch
import run_reduced_recorder_v01 as runner


class RunnerControls(unittest.TestCase):
    def header(self, replay=False):
        return {'status': 'PASS_EXECUTION_NOT_SCIENTIFIC_SEAL', 'arm': 'tiny',
                'roots': 6900, 'families': 3450, 'final_epoch': 16,
                'spec_sha256': 'spec', 'checkpoint_sha256': 'checkpoint',
                'contract_sha256': 'contract', 'fresh_process_replay': replay,
                'protected_evaluation_opened': False,
                'metric_replay_status': 'PASS', 'maximum_replay_absolute_error': 0.}

    def check(self, value, replay=False):
        with patch.object(runner, 'sha', return_value='contract'):
            runner.validate_header(value, 'tiny', replay, 'spec', 'checkpoint')

    def test_job_order_is_only_two_recorders_two_replays(self):
        self.assertEqual(runner.JOBS, (('tiny', False), ('tiny', True), ('main', False), ('main', True)))

    def test_known_solvable_score_header(self):
        self.check(self.header())

    def test_known_solvable_replay_header(self):
        self.check(self.header(True), True)

    def test_wrong_population_rejected(self):
        value = self.header()
        value['roots'] = 6899
        with self.assertRaises(ValueError): self.check(value)

    def test_protected_contact_rejected(self):
        value = self.header()
        value['protected_evaluation_opened'] = True
        with self.assertRaises(ValueError): self.check(value)

    def test_checkpoint_drift_rejected(self):
        value = self.header()
        value['checkpoint_sha256'] = 'other'
        with self.assertRaises(ValueError): self.check(value)

    def test_score_cannot_impersonate_replay(self):
        with self.assertRaises(ValueError): self.check(self.header(), True)

    def test_failed_metric_replay_rejected(self):
        value = self.header(True)
        value['metric_replay_status'] = 'FAIL'
        with self.assertRaises(ValueError): self.check(value, True)

    def test_nonfinite_replay_error_rejected(self):
        value = self.header(True)
        value['maximum_replay_absolute_error'] = float('nan')
        with self.assertRaises(ValueError): self.check(value, True)

    def test_legacy_endpoint_rejected(self):
        value = self.header()
        value['final_epoch'] = 24
        with self.assertRaises(ValueError): self.check(value)


if __name__ == '__main__':
    unittest.main()
