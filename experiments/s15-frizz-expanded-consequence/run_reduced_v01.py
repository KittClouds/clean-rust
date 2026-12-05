"""Two-arm detached coordinator, durable logs, no legacy queue or DEV contact."""
import os
import subprocess
from datetime import datetime, timezone
from reduced_rules_v01 import *
from reduced_fit_v01 import load_prefix


def main(attempt):
    if attempt.parent.resolve() != REDUCED.resolve() or not attempt.name.startswith('execution-'):
        raise ValueError('explicit reduced attempt directory required')
    contract = guard_reduced()
    attempt.mkdir()
    receipt(attempt / 'LAUNCH.json', {'status': 'REDUCED_TWO_ARM_TRAIN_RUNNING',
        'pid': os.getpid(), 'observed_utc': datetime.now(timezone.utc).isoformat(),
        'contract_sha256': sha(CONTRACT), 'arms': contract['arms'],
        'protected_evaluation_opened': False})
    torch.set_num_threads(4)
    for family in contract['arms']:
        guard_reduced()
        folder = REDUCED / family
        done = folder / 'FIT-COMPLETE.json'
        if not done.exists():
            with (attempt / (family + '.stdout.log')).open('x', encoding='utf-8') as stdout, \
                 (attempt / (family + '.stderr.log')).open('x', encoding='utf-8') as stderr:
                process = subprocess.Popen([sys.executable, '-B', str(HERE / 'reduced_fit_v01.py'), family],
                    cwd=HERE, stdout=stdout, stderr=stderr, creationflags=subprocess.CREATE_NO_WINDOW)
                receipt(attempt / (family + '-LAUNCH.json'), {'status': 'RUNNING', 'pid': process.pid,
                    'family': family, 'contract_sha256': sha(CONTRACT), 'source_sha256': sha(HERE / 'reduced_fit_v01.py'),
                    'observed_utc': datetime.now(timezone.utc).isoformat(), 'protected_evaluation_opened': False})
                print('REDUCED ARM', family, 'PID', process.pid, flush=True)
                code = process.wait()
            receipt(attempt / (family + '-EXIT.json'), {'exit_code': code,
                'status': 'PASS' if code == 0 else 'ENGINEERING_FAILURE'})
            if code:
                raise RuntimeError('reduced fit stopped; preserve logs and validate prefix: ' + family)
        prefix = load_prefix(folder, sha(CONTRACT))
        completion = read(done)
        endpoint = completion['final_epoch']
        if (endpoint not in (4, 8, 12, 16) or prefix['epoch'] != endpoint
                or completion['checkpoint_sha256'] != sha(folder / f'epoch-{endpoint:02d}.pt')
                or completion['contract_sha256'] != sha(CONTRACT)):
            raise ValueError('reduced adaptive endpoint binding')
    receipt(REDUCED / 'BOTH-TRAIN-FITS-COMPLETE.json', {
        'status': 'TWO_ADAPTIVE_TRAIN_ENDPOINTS_FIXED_NOT_SCORED_NOT_SEALED',
        'observed_utc': datetime.now(timezone.utc).isoformat(), 'contract_sha256': sha(CONTRACT),
        'required_next': ['fixed DEV consequence/counterfactual recorder',
                          'fresh-process replay', 'intermediate acquisition package'],
        'deferred': contract['deferred'], 'protected_evaluation_opened': False})


if __name__ == '__main__':
    attempt = Path(sys.argv[1])
    try:
        main(attempt)
    except Exception as error:
        if attempt.exists() and not (attempt / 'FAILURE.json').exists():
            receipt(attempt / 'FAILURE.json', {'status': 'REDUCED_ENGINEERING_FAILURE_NOT_CAPABILITY_RESULT',
                'error': str(error), 'observed_utc': datetime.now(timezone.utc).isoformat(),
                'protected_evaluation_opened': False})
        raise
