"""Quietly await complete TRAIN features, then run the hash-bound CPU census."""
import os
import subprocess
from common import *
from decision_train_census import SPEC_NAME, READY_NAME, DONE_NAME


def main():
    spec_path = OUT / SPEC_NAME
    spec = read(spec_path)
    for name, expected in spec['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('census source drift ' + name)
    receipt(OUT / 'DECISION-CENSUS-QUEUED-v01.json', {
        'status': 'WAITING_FOR_COMPLETE_TRAIN_CONSEQUENCE_FEATURES', 'pid': os.getpid(),
        'census_spec_sha256': sha(spec_path), 'decoder_training_started': False,
        'DEV_decision_scored': False, 'protected_evaluation_opened': False})
    print('WAITING FOR COMPLETE TRAIN FEATURES BEFORE CPU CENSUS', flush=True)
    while not (OUT / READY_NAME).exists():
        time.sleep(30)
    if (OUT / DONE_NAME).exists():
        done = read(OUT / DONE_NAME)
        if done['status'] != 'PASS_TRAIN_CENSUS_NOT_DECODER_FITTED' or done['spec_sha256'] != sha(spec_path):
            raise ValueError('completed census identity')
        return
    process = subprocess.Popen([sys.executable, '-B', str(HERE / 'decision_train_census.py')], cwd=HERE)
    receipt(OUT / 'DECISION-CENSUS-LAUNCH-v01.json', {
        'pid': process.pid, 'coordinator_pid': os.getpid(), 'census_spec_sha256': sha(spec_path),
        'protected_evaluation_opened': False})
    code = process.wait()
    if code:
        receipt(OUT / 'decision-census-failure-v01.json', {
            'status': 'ENGINEERING_FAILURE_NOT_SCIENTIFIC_DISPOSITION', 'exit_code': code,
            'protected_evaluation_opened': False})
        raise SystemExit(code)


if __name__ == '__main__':
    main()
