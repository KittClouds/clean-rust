"""Prepared recorder queue after all TRAIN fits, with separate replay processes."""
import subprocess
from common import *
from record_consequences import RUNS


def main():
    while not (OUT / 'ALL-TRAIN-FITS-COMPLETE.json').exists():
        time.sleep(30)
    for run in RUNS:
        folder = OUT / 'consequence-recorder-v01' / run
        for replay, name in ((False, 'DEV-CONSEQUENCE-RESULT.json'), (True, 'FRESH-PROCESS-REPLAY-v01.json')):
            if (folder / name).exists():
                if read(folder / name)['status'] != 'PASS':
                    raise ValueError('recorder completion is not PASS')
                continue
            cmd = [sys.executable, '-B', str(HERE / 'record_consequences.py'), run]
            if replay:
                cmd.append('--replay')
            completed = subprocess.run(cmd, cwd=HERE)
            if completed.returncode:
                receipt(OUT / ('recorder-failure-' + run + ('-replay' if replay else '') + '-v01.json'),
                        {'status': 'ENGINEERING_FAILURE_NOT_SCIENTIFIC_DISPOSITION',
                         'exit_code': completed.returncode, 'protected_evaluation_opened': False})
                raise SystemExit(completed.returncode)
    receipt(OUT / 'ALL-CONSEQUENCE-RECORDERS-COMPLETE-v01.json',
            {'status': 'CONSEQUENCE_RECORDER_AND_REPLAY_COMPLETE_NOT_LANE_SEALED',
             'required_next': ['TRAIN-fit unary consequence decoder', 'oracle substitutions',
                               'conditional reverse ablations', 'readiness disposition', 'final seal'],
             'protected_evaluation_opened': False})


if __name__ == '__main__':
    main()
