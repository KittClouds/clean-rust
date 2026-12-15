"""Detached, durable-log recovery; qualified scientific executables unchanged."""
import os
import subprocess
from datetime import datetime, timezone
from common import *
from record_consequences import RUNS

MANIFESTS = ('FIT-SPECIFICATION-v01.json', 'FIT-EXECUTION-REPAIR-v02.json',
    'FIT-EXECUTION-REPAIR-v03.json', 'CONSEQUENCE-RECORDER-SPECIFICATION-v01.json',
    'DECISION-PREDICTION-SPECIFICATION-v01.json', 'DECISION-CENSUS-SPECIFICATION-v01.json')


def frozen_sources():
    bindings = {}
    for manifest in MANIFESTS:
        bindings[manifest] = sha(OUT / manifest)
        for name, expected in read(OUT / manifest)['sources'].items():
            if sha(HERE / name) != expected:
                raise ValueError('frozen source drift ' + name)
    return bindings


def validated_prefix(run):
    if run not in RUNS:
        raise ValueError('undeclared fit')
    folder = OUT / run
    files = sorted(folder.glob('epoch-*.pt'))
    hashes = {}
    fit_hash = sha(OUT / 'FIT-SPECIFICATION-v01.json')
    v02 = sha(OUT / 'FIT-EXECUTION-REPAIR-v02.json')
    v03 = sha(OUT / 'FIT-EXECUTION-REPAIR-v03.json')
    for epoch, path in enumerate(files, 1):
        if path.name != f'epoch-{epoch:02d}.pt':
            raise ValueError('noncontiguous completed epoch prefix ' + run)
        checkpoint = load(path)
        record_path = folder / f'epoch-{epoch:02d}.json.record'
        record = read(record_path)
        if (checkpoint['epoch'] != epoch or record['epoch'] != epoch
                or record['roots'] != 42000 or record['eligible_roots'] != 38000
                or checkpoint['fit_spec_sha256'] != fit_hash):
            raise ValueError('completed epoch identity ' + run)
        lineage = None if run == 'linear-mixed' and epoch <= 3 else (
            v02 if run == 'linear-mixed' and epoch <= 5 else v03)
        if (checkpoint.get('execution_repair_sha256') != lineage
                or record.get('execution_repair_sha256') != lineage):
            raise ValueError('completed execution lineage ' + run)
        if any(not torch.isfinite(value).all() for value in checkpoint['model'].values()):
            raise ValueError('nonfinite checkpoint ' + run)
        for state in checkpoint['optimizer']['state'].values():
            if any(isinstance(value, torch.Tensor) and not torch.isfinite(value).all()
                   for value in state.values()):
                raise ValueError('nonfinite optimizer ' + run)
        for item in (path, path.with_suffix('.json'), record_path):
            hashes[item.name] = sha(item)
    if set(p.name for p in folder.glob('epoch-*')) != set(hashes):
        raise ValueError('incomplete epoch artifact; preserve and repair before resume ' + run)
    if len(files) > 24:
        raise ValueError('dose exceeded')
    return {'completed_epochs': len(files), 'preserved_epoch_files': hashes}


def run_step(attempt, name, arguments, metadata=None):
    frozen_sources()
    stdout_path, stderr_path = attempt / (name + '.stdout.log'), attempt / (name + '.stderr.log')
    with stdout_path.open('x', encoding='utf-8') as stdout, stderr_path.open('x', encoding='utf-8') as stderr:
        process = subprocess.Popen([sys.executable, '-B', *map(str, arguments)], cwd=HERE,
            stdout=stdout, stderr=stderr, creationflags=subprocess.CREATE_NO_WINDOW)
        receipt(attempt / (name + '-LAUNCH.json'), {'status': 'RUNNING', 'pid': process.pid,
            'coordinator_pid': os.getpid(), 'arguments': list(map(str, arguments)),
            'launched_utc': datetime.now(timezone.utc).isoformat(), 'metadata': metadata,
            'stdout': str(stdout_path), 'stderr': str(stderr_path), 'protected_evaluation_opened': False})
        print('RECOVERY STEP', name, 'PID', process.pid, flush=True)
        code = process.wait()
    receipt(attempt / (name + '-EXIT.json'), {'status': 'PASS' if code == 0 else 'ENGINEERING_FAILURE',
        'exit_code': code, 'observed_utc': datetime.now(timezone.utc).isoformat(),
        'protected_evaluation_opened': False})
    if code:
        raise RuntimeError('step failed; preserve durable logs: ' + name)


def main(attempt):
    if attempt.parent.resolve() != OUT.resolve() or not attempt.name.startswith('execution-recovery-'):
        raise ValueError('explicit recovery artifact directory required')
    attempt.mkdir()
    torch.set_num_threads(4)
    bindings = frozen_sources()
    before = {run: validated_prefix(run) for run in RUNS}
    receipt(attempt / 'PRE-RESUME-VALIDATION.json', {'status': 'PASS', 'runs': before,
        'frozen_manifests': bindings, 'source_sha256': sha(HERE / 'recover_pipeline_v01.py'),
        'observed_utc': datetime.now(timezone.utc).isoformat(), 'coordinator_pid': os.getpid(),
        'stopped_attempt': 'Previous runner processes absent, tool sessions unavailable, no new durable failure receipt',
        'cause': 'Unestablished; do not label as OOM',
        'resume_policy': 'Restore saved model/optimizer/RNG at latest complete epoch; repeat only uncheckpointed work',
        'scientific_contract_changed': False, 'protected_evaluation_opened': False})
    for run in RUNS:
        family, schedule = run.rsplit('-', 1)
        done = OUT / run / 'TRAIN-FIT-COMPLETE.json'
        if not done.exists():
            run_step(attempt, 'fit-' + run, (HERE / 'fit_v03.py', family, schedule), before[run])
        prefix = validated_prefix(run)
        for name, expected in before[run]['preserved_epoch_files'].items():
            if sha(OUT / run / name) != expected:
                raise ValueError('preexisting completed epoch changed ' + run)
        completed = read(done)
        if (prefix['completed_epochs'] != 24 or completed['final_epoch'] != 24
                or completed['checkpoint_sha256'] != sha(OUT / run / 'epoch-24.pt')):
            raise ValueError('final fit completion identity ' + run)
    all_fits = OUT / 'ALL-TRAIN-FITS-COMPLETE.json'
    if not all_fits.exists():
        receipt(all_fits, {'status': 'FITTED_NOT_SCORED_NOT_SEALED',
            'execution_repair_sha256': sha(OUT / 'FIT-EXECUTION-REPAIR-v03.json'),
            'recovery_attempt': str(attempt), 'protected_evaluation_opened': False,
            'required_next': ['fixed DEV metrics', 'counterfactual recorder', 'oracle substitutions',
                              'conditional reverse ablations', 'fresh-process replay', 'final seal']})
    elif read(all_fits)['status'] != 'FITTED_NOT_SCORED_NOT_SEALED':
        raise ValueError('all-fit receipt identity')
    if not (OUT / 'ALL-CONSEQUENCE-RECORDERS-COMPLETE-v01.json').exists():
        run_step(attempt, 'consequence-recorders-and-replays', (HERE / 'continue_consequence_recorder.py',))
    from build_decision_features import guard_completed
    guard_completed()
    ready_path = OUT / 'TRAIN-CONSEQUENCE-FEATURES-READY-v01.json'
    if not ready_path.exists():
        run_step(attempt, 'TRAIN-consequence-feature-build', (HERE / 'build_decision_features.py',))
    ready = read(ready_path)
    if (ready['status'] != 'TRAIN_FEATURES_COMPLETE_NOT_DECODER_FITTED' or ready['roots'] != 42000
            or ready['prediction_spec_sha256'] != sha(OUT / 'DECISION-PREDICTION-SPECIFICATION-v01.json')):
        raise ValueError('completed TRAIN features identity')
    census_path = OUT / 'TRAIN-DECISION-CENSUS-v01.json'
    if not census_path.exists():
        run_step(attempt, 'TRAIN-decoder-support-census', (HERE / 'decision_train_census.py',))
    census = read(census_path)
    if (census['status'] != 'PASS_TRAIN_CENSUS_NOT_DECODER_FITTED'
            or census['spec_sha256'] != sha(OUT / 'DECISION-CENSUS-SPECIFICATION-v01.json')
            or census['TRAIN_features_ready_sha256'] != sha(ready_path)):
        raise ValueError('completed TRAIN census identity')
    receipt(attempt / 'RECOVERY-STAGES-COMPLETE.json', {'status': 'READY_FOR_DECODER_CONTRACT_NOT_LANE_SEALED',
        'required_next': ['Freeze decoder dose using TRAIN census', 'TRAIN unary decoder fit',
            'DEV oracle/ranking/conditional ablations', 'fresh-process replay', 'capability matrix and final seal'],
        'protected_evaluation_opened': False})


if __name__ == '__main__':
    attempt = Path(sys.argv[1])
    try:
        main(attempt)
    except Exception as error:
        if attempt.exists() and not (attempt / 'RECOVERY-FAILURE.json').exists():
            receipt(attempt / 'RECOVERY-FAILURE.json', {'status': 'ENGINEERING_FAILURE_NOT_SCIENTIFIC_DISPOSITION',
                'error': str(error), 'observed_utc': datetime.now(timezone.utc).isoformat(),
                'protected_evaluation_opened': False})
        raise
