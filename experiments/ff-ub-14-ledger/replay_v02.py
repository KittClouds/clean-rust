"""Versioned exact-task adapter for metric replay of completeness_bit models."""
from pathlib import Path

import replay as frozen_replay
from common import OUT, check_data_freeze, read, sha


ORIGINAL_PAIRED_METRICS = frozen_replay.paired_metrics


def paired_metrics(records, model_key, split_name, parsed_task):
    if model_key.endswith('_completeness_bit'):
        task = 'completeness_bit'
    elif model_key.endswith('_observable_label'):
        task = 'observable_label'
    else:
        raise ValueError(f'unrecognized frozen model key: {model_key}')
    return ORIGINAL_PAIRED_METRICS(records, model_key, split_name, task)


def install_metric_task_adapter():
    frozen_replay.paired_metrics = paired_metrics


def main():
    check_data_freeze()
    correction = read(OUT / 'CORRECTION-FREEZE-replay-v02.json')
    assert correction['wrapper_sha256'] == sha(Path(__file__))
    assert correction['original_replay_sha256'] == sha(Path(__file__).with_name('replay.py'))
    assert correction['original_plan_freeze_sha256'] == sha(OUT / 'PLAN-FREEZE.json')
    assert correction['failed_attempt_sha256'] == sha(OUT / 'FAILURE-REPLAY-01.json')
    preflight = read(OUT / 'REPLAY-METRIC-PREFLIGHT-v02.json')
    assert preflight['status'] == 'PASS'
    assert preflight['wrapper_sha256'] == sha(Path(__file__))
    assert preflight['correction_freeze_sha256'] == sha(OUT / 'CORRECTION-FREEZE-replay-v02.json')
    install_metric_task_adapter()
    frozen_replay.main()


if __name__ == '__main__':
    main()
