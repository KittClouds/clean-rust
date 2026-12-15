"""Prospective queue supersession; preserve the current trainer and all bytes."""
import os
import subprocess
from datetime import datetime, timezone
from common import *
from recover_pipeline_v01 import frozen_sources, validated_prefix
from record_consequences import RUNS

SHIFT = OUT / 'CAMPAIGN-SUPERSESSION-v01.json'
ATTEMPT = OUT / 'execution-recovery-20261004-v01'
SOURCE_NAMES = ('CAMPAIGN-SUPERSESSION-v01.md', 'campaign_shift_v01.py',
                'finish_current_fit_v01.py', 'stop_campaign_queue_v01.ps1',
                'test_campaign_shift.py')


def utc_now():
    return datetime.now(timezone.utc).isoformat()


def process_snapshot(pid):
    pid = int(pid)
    command = (f"Get-CimInstance Win32_Process -Filter 'ProcessId={pid}' | "
               "Select-Object ProcessId,ParentProcessId,Name,CommandLine,"
               "@{Name='created_utc';Expression={$_.CreationDate.ToUniversalTime().ToString('o')}} "
               "| ConvertTo-Json -Compress")
    result = subprocess.run(['powershell.exe', '-NoProfile', '-Command', command],
                            check=True, capture_output=True, text=True,
                            creationflags=subprocess.CREATE_NO_WINDOW)
    return json.loads(result.stdout) if result.stdout.strip() else None


def runner_matches(actual, expected):
    return (actual is not None and actual['Name'] == 'python.exe'
            and all(actual[key] == expected[key]
                    for key in ('ProcessId', 'CommandLine', 'created_utc')))


def validate_endpoint(completion, prefix, checkpoint_hash):
    if (completion['status'] != 'FINAL_EPOCH_COMPLETE_NOT_SEALED'
            or completion['family'] != 'linear' or completion['schedule'] != 'mixed'
            or completion['final_epoch'] != 24 or prefix['completed_epochs'] != 24
            or completion['checkpoint_sha256'] != checkpoint_hash):
        raise ValueError('current fit did not reach its preserved epoch-24 endpoint')


def guard_shift():
    shift = read(SHIFT)
    for name, expected in shift['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('supersession source drift ' + name)
    if frozen_sources() != shift['original_frozen_manifests']:
        raise ValueError('original scientific contract drift')
    return shift


def bind():
    torch.set_num_threads(4)
    before = read(ATTEMPT / 'PRE-RESUME-VALIDATION.json')
    if sha(HERE / 'recover_pipeline_v01.py') != before['source_sha256']:
        raise ValueError('recovery source drift')
    bindings = frozen_sources()
    if bindings != before['frozen_manifests']:
        raise ValueError('recovery contract drift')
    coordinator, trainer = process_snapshot(37656), process_snapshot(34152)
    if (not coordinator or not trainer or coordinator['Name'] != 'python.exe'
            or trainer['Name'] != 'python.exe'
            or trainer['ParentProcessId'] != coordinator['ProcessId']
            or 'recover_pipeline_v01.py' not in coordinator['CommandLine']
            or 'execution-recovery-20261004-v01' not in coordinator['CommandLine']
            or 'fit_v03.py' not in trainer['CommandLine']
            or not trainer['CommandLine'].endswith('linear mixed')):
        raise ValueError('expected current queue and trainer identities changed')
    prefixes = {run: validated_prefix(run) for run in RUNS}
    for run, value in before['runs'].items():
        for name, expected in value['preserved_epoch_files'].items():
            if sha(OUT / run / name) != expected:
                raise ValueError('pre-recovery artifact changed')
    if any(prefixes[run]['completed_epochs'] for run in RUNS if run != 'linear-mixed'):
        raise ValueError('an unstarted legacy arm already has completed epochs')
    receipt(SHIFT, {
        'status': 'CURRENT_LINEAR_FINISH_24_QUEUED_CAMPAIGN_SUPERSEDED',
        'observed_utc': utc_now(), 'authority': 'Direct user supersession: finish epoch 24, then shift',
        'current_run': 'linear-mixed', 'current_fixed_endpoint': 24,
        'current_scientific_contract_changed': False,
        'original_frozen_manifests': bindings, 'preserved_prefixes': prefixes,
        'sources': {name: sha(HERE / name) for name in SOURCE_NAMES},
        'legacy_coordinator': coordinator, 'preserved_trainer': trainer,
        'cancel_automatic_legacy_jobs': list(RUNS[1:]),
        'cancel_automatic_postfit_stages': ['all-six recorder queue',
            'all-six TRAIN decision feature build', 'all-six TRAIN decision census'],
        'replacement': {'arms': ['tiny baseline', 'structured main'],
            'schedule': 'one default mixed consequence schedule',
            'blocks': 4, 'maximum_epochs_per_arm': 16,
            'endpoint_selection': 'prospectively frozen TRAIN-fit and family-held-out TRAIN-val only',
            'new_output_identity': 'reduced-campaign-v01',
            'launch_ready': False, 'start_after_current_fit_verified': True},
        'original_and_failed_attempts_preserved': True,
        'DEV_scored': False, 'protected_evaluation_opened': False,
        'not_all_legacy_fits_complete': True})
    print('SUPERSESSION BOUND; STOP QUEUE ONLY, DO NOT STOP TRAINER', flush=True)


def stopped():
    shift = guard_shift()
    if process_snapshot(shift['legacy_coordinator']['ProcessId']) is not None:
        raise ValueError('legacy queue coordinator still present')
    trainer = process_snapshot(shift['preserved_trainer']['ProcessId'])
    if not runner_matches(trainer, shift['preserved_trainer']):
        raise ValueError('preserved trainer is not alive with its original identity')
    receipt(OUT / 'CAMPAIGN-QUEUE-DETACHED-v01.json', {
        'status': 'QUEUE_STOPPED_CURRENT_TRAINER_PRESERVED', 'observed_utc': utc_now(),
        'supersession_sha256': sha(SHIFT), 'terminated_coordinator': shift['legacy_coordinator'],
        'preserved_trainer': trainer, 'trainer_terminated': False,
        'old_fit_exit_receipt': 'Coordinator cannot write EXIT after intentional supersession; this is not a fit failure',
        'checkpoint_bytes_preserved': True, 'protected_evaluation_opened': False})
    print('QUEUE DETACHED; CURRENT TRAINER ALIVE', flush=True)


def verify_finish():
    torch.set_num_threads(4)
    shift = guard_shift()
    prefix = validated_prefix('linear-mixed')
    checkpoint_hash = sha(OUT / 'linear-mixed' / 'epoch-24.pt')
    completed = read(OUT / 'linear-mixed' / 'TRAIN-FIT-COMPLETE.json')
    validate_endpoint(completed, prefix, checkpoint_hash)
    for run, before in shift['preserved_prefixes'].items():
        current = prefix if run == 'linear-mixed' else validated_prefix(run)
        if run != 'linear-mixed' and current['completed_epochs'] != before['completed_epochs']:
            raise ValueError('canceled legacy arm advanced ' + run)
        for name, expected in before['preserved_epoch_files'].items():
            if sha(OUT / run / name) != expected:
                raise ValueError('superseded checkpoint changed ' + run)
    receipt(OUT / 'CURRENT-FIT-24-VERIFIED-v01.json', {
        'status': 'PASS_CURRENT_FIXED_ENDPOINT_NOT_REDUCED_CAMPAIGN_SEALED',
        'observed_utc': utc_now(), 'supersession_sha256': sha(SHIFT),
        'run': 'linear-mixed', 'final_epoch': 24, 'checkpoint_sha256': checkpoint_hash,
        'completion_receipt_sha256': sha(OUT / 'linear-mixed' / 'TRAIN-FIT-COMPLETE.json'),
        'finite_checkpoint_and_optimizer': True,
        'original_completed_prefixes_preserved': True, 'canceled_legacy_arms_not_advanced': True,
        'next': 'Freeze and qualify reduced baseline/main adaptive TRAIN-only contracts before fits',
        'DEV_scored': False, 'protected_evaluation_opened': False})
    print('CURRENT LINEAR EPOCH 24 VERIFIED; LEGACY QUEUE NOT RESTARTED', flush=True)


if __name__ == '__main__':
    {'bind': bind, 'stopped': stopped, 'verify': verify_finish}[sys.argv[1]]()
