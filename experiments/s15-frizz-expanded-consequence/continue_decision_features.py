"""Queued TRAIN-only post-recorder feature build; no downstream fit or scoring."""
import os
import subprocess
from common import *
from build_decision_features import SPEC_NAME, guard_completed


def main():
    spec_path = OUT / SPEC_NAME
    spec = read(spec_path)
    for name, expected in spec['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('decision feature source drift ' + name)
    receipt(OUT / 'DECISION-FEATURE-BUILDER-QUEUED-v01.json', {
        'status': 'WAITING_FOR_ALL_CONSEQUENCE_RECORDERS_AND_REPLAYS',
        'pid': os.getpid(), 'prediction_spec_sha256': sha(spec_path),
        'downstream_corpus_training_started': False, 'DEV_decision_scored': False,
        'protected_evaluation_opened': False})
    print('WAITING FOR ALL CONSEQUENCE RECORDERS/REPLAYS BEFORE TRAIN FEATURE BUILD', flush=True)
    while not (OUT / 'ALL-CONSEQUENCE-RECORDERS-COMPLETE-v01.json').exists():
        time.sleep(30)
    guard_completed()
    done_path = OUT / 'TRAIN-CONSEQUENCE-FEATURES-READY-v01.json'
    if done_path.exists():
        done = read(done_path)
        if done['prediction_spec_sha256'] != sha(spec_path) or done['roots'] != 42000:
            raise ValueError('completed decision feature identity')
        return
    process = subprocess.Popen([sys.executable, '-B', str(HERE / 'build_decision_features.py')], cwd=HERE)
    receipt(OUT / 'DECISION-FEATURE-BUILDER-LAUNCH-v01.json', {
        'pid': process.pid, 'coordinator_pid': os.getpid(), 'prediction_spec_sha256': sha(spec_path),
        'protected_evaluation_opened': False})
    code = process.wait()
    if code:
        receipt(OUT / 'build-decision-features-failure-v01.json', {
            'status': 'ENGINEERING_FAILURE_NOT_SCIENTIFIC_DISPOSITION',
            'exit_code': code, 'protected_evaluation_opened': False})
        raise SystemExit(code)


if __name__ == '__main__':
    main()
