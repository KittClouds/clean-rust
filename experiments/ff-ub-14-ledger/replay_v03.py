"""Versioned replay adapter supplying the frozen token-surface list."""
from pathlib import Path

import replay_v02
from common import DEPTHS, OUT, SURFACES, check_data_freeze, read, sha


frozen_replay = replay_v02.frozen_replay
TOKEN_SURFACES = SURFACES[:-1]


def main():
    check_data_freeze()
    correction = read(OUT / 'CORRECTION-FREEZE-replay-v03.json')
    assert correction['wrapper_sha256'] == sha(Path(__file__))
    assert correction['original_replay_sha256'] == sha(Path(__file__).with_name('replay.py'))
    assert correction['task_adapter_sha256'] == sha(Path(__file__).with_name('replay_v02.py'))
    assert correction['original_plan_freeze_sha256'] == sha(OUT / 'PLAN-FREEZE.json')
    assert correction['failed_attempt_sha256'] == sha(OUT / 'FAILURE-REPLAY-02.json')
    preflight = read(OUT / 'REPLAY-REPORT-PREFLIGHT-v03.json')
    assert preflight['status'] == 'PASS'
    assert preflight['wrapper_sha256'] == sha(Path(__file__))
    assert preflight['correction_freeze_sha256'] == sha(OUT / 'CORRECTION-FREEZE-replay-v03.json')
    frozen_replay.TOKEN_SURFACES = TOKEN_SURFACES
    replay_v02.install_metric_task_adapter()
    frozen_replay.main()


if __name__ == '__main__':
    main()
