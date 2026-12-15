"""Read-only wait for the preserved trainer; verify completion, never launch fits."""
import os
from campaign_shift_v01 import *


def main(attempt):
    if attempt.parent.resolve() != OUT.resolve() or not attempt.name.startswith('finish-current-fit-'):
        raise ValueError('explicit finish-watcher artifact directory required')
    shift = guard_shift()
    if process_snapshot(shift['legacy_coordinator']['ProcessId']) is not None:
        raise ValueError('detach legacy queue before starting finish watcher')
    detached = read(OUT / 'CAMPAIGN-QUEUE-DETACHED-v01.json')
    if detached['supersession_sha256'] != sha(SHIFT):
        raise ValueError('queue-detach receipt drift')
    attempt.mkdir()
    receipt(attempt / 'LAUNCH.json', {'status': 'WATCHING_CURRENT_FIT_ONLY',
        'pid': os.getpid(), 'observed_utc': utc_now(), 'supersession_sha256': sha(SHIFT),
        'trainer_identity': shift['preserved_trainer'], 'can_launch_training': False,
        'protected_evaluation_opened': False})
    done = OUT / 'linear-mixed' / 'TRAIN-FIT-COMPLETE.json'
    while not done.exists():
        trainer = process_snapshot(shift['preserved_trainer']['ProcessId'])
        if not runner_matches(trainer, shift['preserved_trainer']):
            raise RuntimeError('current trainer stopped before epoch-24 completion; resume only validated linear prefix')
        time.sleep(30)
    verify_finish()
    receipt(attempt / 'COMPLETE.json', {'status': 'CURRENT_FIT_VERIFIED_NO_NEXT_ARM_LAUNCHED',
        'observed_utc': utc_now(), 'verification_sha256': sha(OUT / 'CURRENT-FIT-24-VERIFIED-v01.json'),
        'protected_evaluation_opened': False})


if __name__ == '__main__':
    destination = Path(sys.argv[1])
    try:
        main(destination)
    except Exception as error:
        if destination.exists() and not (destination / 'FAILURE.json').exists():
            receipt(destination / 'FAILURE.json', {'status': 'FINISH_WATCHER_FAILURE_NOT_SCIENTIFIC_RESULT',
                'observed_utc': utc_now(), 'error': str(error), 'protected_evaluation_opened': False})
        raise
