"""Same six fixed fits; qualified execution-only gather implementation."""
import os
import subprocess
from common import *


def main():
    repair_path = OUT / 'FIT-EXECUTION-REPAIR-v03.json'
    repair = read(repair_path)
    for name, expected in repair['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('execution repair source drift ' + name)
    receipt(OUT / 'FIT-V03-COORDINATOR-LAUNCH.json', {'status': 'RUNNING', 'pid': os.getpid(),
            'execution_repair_sha256': sha(repair_path), 'protected_evaluation_opened': False})
    for family, schedule in (('linear', 'mixed'), ('tiny', 'mixed'), ('unary', 'mixed'),
                            ('cross', 'mixed'), ('main', 'curriculum'), ('main', 'mixed')):
        if (OUT / (family + '-' + schedule) / 'TRAIN-FIT-COMPLETE.json').exists():
            continue
        process = subprocess.Popen([sys.executable, '-B', str(HERE / 'fit_v03.py'), family, schedule], cwd=HERE)
        receipt(OUT / ('FIT-V03-LAUNCH-' + family + '-' + schedule + '.json'),
                {'pid': process.pid, 'coordinator_pid': os.getpid(),
                 'execution_repair_sha256': sha(repair_path), 'protected_evaluation_opened': False})
        code = process.wait()
        if code:
            receipt(OUT / ('fit-failure-' + family + '-' + schedule + '-v03.json'),
                    {'status': 'ENGINEERING_FAILURE_NOT_SCIENTIFIC_DISPOSITION', 'exit_code': code,
                     'protected_evaluation_opened': False})
            raise SystemExit(code)
    receipt(OUT / 'ALL-TRAIN-FITS-COMPLETE.json', {'status': 'FITTED_NOT_SCORED_NOT_SEALED',
            'execution_repair_sha256': sha(repair_path),
            'required_next': ['fixed DEV metrics', 'counterfactual recorder', 'oracle substitutions',
                              'conditional reverse ablations', 'fresh-process replay', 'final seal'],
            'protected_evaluation_opened': False})


if __name__ == '__main__':
    main()
