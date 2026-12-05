"""Synthetic guards: no model fits or data contact."""
import unittest
from campaign_shift_v01 import runner_matches, validate_endpoint


class ShiftGuards(unittest.TestCase):
    def setUp(self):
        self.runner = {'ProcessId': 12, 'Name': 'python.exe',
                       'CommandLine': 'python fit_v03.py linear mixed', 'created_utc': 't0'}
        self.done = {'status': 'FINAL_EPOCH_COMPLETE_NOT_SEALED', 'family': 'linear',
                     'schedule': 'mixed', 'final_epoch': 24, 'checkpoint_sha256': 'h'}

    def test_original_trainer_matches(self):
        self.assertTrue(runner_matches(dict(self.runner), self.runner))

    def test_absent_trainer(self):
        self.assertFalse(runner_matches(None, self.runner))

    def test_pid_reuse(self):
        self.assertFalse(runner_matches(dict(self.runner, created_utc='t1'), self.runner))

    def test_other_fit_not_owned(self):
        self.assertFalse(runner_matches(dict(self.runner, CommandLine='python fit_v03.py tiny mixed'), self.runner))

    def test_original_final_endpoint(self):
        validate_endpoint(self.done, {'completed_epochs': 24}, 'h')

    def test_incomplete_endpoint_rejected(self):
        with self.assertRaises(ValueError):
            validate_endpoint(self.done, {'completed_epochs': 23}, 'h')

    def test_wrong_checkpoint_rejected(self):
        with self.assertRaises(ValueError):
            validate_endpoint(self.done, {'completed_epochs': 24}, 'other')

    def test_wrong_arm_rejected(self):
        with self.assertRaises(ValueError):
            validate_endpoint(dict(self.done, family='tiny'), {'completed_epochs': 24}, 'h')


if __name__ == '__main__':
    unittest.main()
