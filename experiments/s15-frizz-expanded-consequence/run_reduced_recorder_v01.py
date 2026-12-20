"""Sequential fixed DEV recording/replay; never launches or repairs a fit."""
import math
import os
import re
import subprocess
from datetime import datetime, timezone
from common import CACHE, HERE, Path, read, receipt, sha, sys
from record_reduced_v01 import SPEC, frozen_contract
from reduced_rules_v01 import CONTRACT, REDUCED

JOBS = (('tiny', False), ('tiny', True), ('main', False), ('main', True))
RUNNER_SPEC = REDUCED / 'RECORDER-RUNNER-SPECIFICATION-v01.json'


def guard_runner():
    spec = read(RUNNER_SPEC)
    for name, expected in spec['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('recorder runner source drift: ' + name)
    for name, expected in spec['inputs'].items():
        if sha(name) != expected:
            raise ValueError('recorder runner input drift: ' + name)
    if spec['jobs'] != [{'arm': arm, 'replay': replay} for arm, replay in JOBS]:
        raise ValueError('recorder runner queue drift')


def validate_header(value, arm, replay, spec_hash, checkpoint_hash):
    expected = {'status': 'PASS_EXECUTION_NOT_SCIENTIFIC_SEAL', 'arm': arm,
                'roots': 6900, 'families': 3450, 'final_epoch': 16,
                'spec_sha256': spec_hash, 'checkpoint_sha256': checkpoint_hash,
                'contract_sha256': sha(CONTRACT), 'fresh_process_replay': replay,
                'protected_evaluation_opened': False}
    for key, wanted in expected.items():
        if value.get(key) != wanted:
            raise ValueError('completed recorder identity mismatch: ' + key)
    if replay and (value.get('metric_replay_status') != 'PASS'
                   or not math.isfinite(value.get('maximum_replay_absolute_error', math.nan))):
        raise ValueError('completed replay did not pass')


def validate_saved_result(path, arm, replay, spec_hash, checkpoint_hash):
    value = read(path)
    validate_header(value, arm, replay, spec_hash, checkpoint_hash)
    root = (CACHE / 'reduced-consequence-predictions-v01' / arm / 'DEV').resolve()
    bindings = value['prediction_cache_bindings']
    if len(bindings) != 216:
        raise ValueError('incomplete prediction chunk inventory')
    expected_stems = set(range(0, 6900, 32))
    actual_stems = set()
    for name, expected in bindings.items():
        chunk = Path(name)
        if chunk.resolve().parent != root or not re.fullmatch(r'\d+\.pt', chunk.name):
            raise ValueError('prediction binding outside qualified namespace')
        actual_stems.add(int(chunk.stem))
        if sha(chunk) != expected:
            raise ValueError('completed prediction chunk changed')
    if actual_stems != expected_stems:
        raise ValueError('noncontiguous completed prediction chunk inventory')


def run_attempt(attempt):
    if attempt.parent.resolve() != REDUCED.resolve() or not attempt.name.startswith('recorder-execution-'):
        raise ValueError('explicit isolated recorder attempt required')
    guard_runner()
    frozen_contract('tiny')  # Both endpoint/source guards, no DEV reads.
    spec_hash = sha(SPEC)
    endpoints = {arm: read(REDUCED / arm / 'FIT-COMPLETE.json')['checkpoint_sha256']
                 for arm in ('tiny', 'main')}
    attempt.mkdir()
    receipt(attempt / 'LAUNCH.json', {'status': 'FIXED_REDUCED_RECORDER_REPLAY_RUNNING',
        'pid': os.getpid(), 'observed_utc': datetime.now(timezone.utc).isoformat(),
        'source_sha256': sha(HERE / Path(__file__).name), 'spec_sha256': spec_hash,
        'runner_spec_sha256': sha(RUNNER_SPEC),
        'contract_sha256': sha(CONTRACT), 'checkpoint_bindings': endpoints,
        'jobs': [{'arm': arm, 'replay': replay} for arm, replay in JOBS],
        'model_fits_launched': False, 'protected_evaluation_opened': False})
    results = {}
    for arm, replay in JOBS:
        guard_runner()
        label = arm + ('-replay' if replay else '-score')
        folder = REDUCED / 'recorder-v01' / arm
        result = folder / ('FRESH-PROCESS-REPLAY-v01.json' if replay else 'DEV-CONSEQUENCE-RESULT.json')
        if sha(SPEC) != spec_hash or sha(REDUCED / arm / 'epoch-16.pt') != endpoints[arm]:
            raise ValueError('prepared recorder/checkpoint drift')
        if not result.exists():
            command = [sys.executable, '-B', str(HERE / 'record_reduced_v01.py'), arm]
            if replay:
                command.append('--replay')
            with (attempt / (label + '.stdout.log')).open('x', encoding='utf-8') as stdout, \
                    (attempt / (label + '.stderr.log')).open('x', encoding='utf-8') as stderr:
                process = subprocess.Popen(command, cwd=HERE, stdout=stdout, stderr=stderr,
                                           creationflags=subprocess.CREATE_NO_WINDOW)
                receipt(attempt / (label + '-LAUNCH.json'), {'pid': process.pid,
                    'command': command, 'observed_utc': datetime.now(timezone.utc).isoformat(),
                    'spec_sha256': spec_hash, 'checkpoint_sha256': endpoints[arm],
                    'protected_evaluation_opened': False})
                print('REDUCED RECORDER JOB', label, 'PID', process.pid, flush=True)
                code = process.wait()
            receipt(attempt / (label + '-EXIT.json'), {'exit_code': code,
                'status': 'PASS' if code == 0 else 'ENGINEERING_FAILURE'})
            if code:
                raise RuntimeError('fixed recorder stopped; preserve attempt: ' + label)
        validate_saved_result(result, arm, replay, spec_hash, endpoints[arm])
        results[label] = {'path': str(result), 'sha256': sha(result)}
    receipt(attempt / 'JOBS-COMPLETE.json', {'status': 'BOTH_DEV_RECORDERS_AND_REPLAYS_PASS_NOT_SEALED',
        'observed_utc': datetime.now(timezone.utc).isoformat(), 'results': results,
        'spec_sha256': spec_hash, 'checkpoint_bindings': endpoints,
        'model_fits_launched': False, 'protected_evaluation_opened': False})


if __name__ == '__main__':
    attempt = Path(sys.argv[1])
    try:
        run_attempt(attempt)
    except Exception as error:
        if attempt.exists() and not (attempt / 'FAILURE.json').exists():
            receipt(attempt / 'FAILURE.json', {'status': 'RECORDER_ENGINEERING_FAILURE_NOT_CAPABILITY_VERDICT',
                'error': str(error), 'observed_utc': datetime.now(timezone.utc).isoformat(),
                'protected_evaluation_opened': False})
        raise
