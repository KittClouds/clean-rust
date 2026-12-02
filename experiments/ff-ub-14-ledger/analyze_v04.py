"""Versioned row adapter for the frozen completeness-bit panel target."""
from pathlib import Path

import analyze as frozen_analyzer
from common import OUT, check_data_freeze, read, sha


ORIGINAL_INDEX_ROWS = frozen_analyzer.index_rows


def index_rows():
    rows = ORIGINAL_INDEX_ROWS()
    for row in rows:
        value = int(row['contract'] == 'complete')
        if 'completeness_bit' in row:
            assert int(row['completeness_bit']) == value
        else:
            row['completeness_bit'] = value
    return rows


def main():
    check_data_freeze()
    correction = read(OUT / 'CORRECTION-FREEZE-v04.json')
    assert correction['wrapper_sha256'] == sha(Path(__file__))
    assert correction['original_plan_freeze_sha256'] == sha(OUT / 'PLAN-FREEZE.json')
    assert correction['original_analyzer_sha256'] == sha(Path(__file__).with_name('analyze.py'))
    assert correction['failed_attempt_sha256'] == sha(OUT / 'FAILURE-ANALYZE-01.json')
    assert correction['prior_wrapper_attempt_sha256'] == sha(Path(__file__).with_name('analyze_v03.py'))
    assert correction['prior_runner_failure_sha256'] == sha(OUT / 'FAILURE-CORRECTION-03.json')
    frozen_analyzer.index_rows = index_rows
    frozen_analyzer.main()


if __name__ == '__main__':
    main()
