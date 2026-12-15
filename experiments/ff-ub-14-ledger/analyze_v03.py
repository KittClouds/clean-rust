"""Versioned adapter for the frozen completeness-bit panel target field."""
from pathlib import Path

import numpy as np

import analyze as frozen_analyzer
from common import OUT, check_data_freeze, read, sha


def target_values(rows_for_fit, task):
    if task != 'completeness_bit':
        return frozen_analyzer.target_values(rows_for_fit, task)
    values = []
    for row in rows_for_fit:
        value = int(row['contract'] == 'complete')
        if 'completeness_bit' in row:
            assert int(row['completeness_bit']) == value
        values.append(value)
    return np.asarray(values, dtype=np.int64)


def main():
    check_data_freeze()
    correction = read(OUT / 'CORRECTION-FREEZE-v03.json')
    assert correction['wrapper_sha256'] == sha(Path(__file__))
    assert correction['original_plan_freeze_sha256'] == sha(OUT / 'PLAN-FREEZE.json')
    assert correction['failed_attempt_sha256'] == sha(OUT / 'FAILURE-ANALYZE-01.json')
    assert correction['prior_runner_failure_sha256'] == sha(OUT / 'FAILURE-CORRECTION-02.json')
    frozen_analyzer.target_values = target_values
    frozen_analyzer.main()


if __name__ == '__main__':
    main()
