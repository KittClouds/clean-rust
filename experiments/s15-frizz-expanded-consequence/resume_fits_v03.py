"""Wait for verified epoch 5; stop only frozen runner identities and preserve bytes."""
import subprocess
from common import *


def main():
    repair_path = OUT / 'FIT-EXECUTION-REPAIR-v03.json'
    repair = read(repair_path)
    for name, expected in repair['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('execution repair source drift ' + name)
    folder = OUT / 'linear-mixed'
    boundary = repair['resume_after_epoch']
    checkpoint_path = folder / f'epoch-{boundary:02d}.pt'
    print('WAITING FOR VERIFIED EPOCH', boundary, 'BEFORE FIT v03 RESUME', flush=True)
    while not checkpoint_path.with_suffix('.json').exists():
        time.sleep(1)
    checkpoint = load(checkpoint_path)
    if checkpoint['epoch'] != boundary or checkpoint['fit_spec_sha256'] != repair['fit_spec_sha256']:
        raise ValueError('resume boundary identity')
    if checkpoint.get('execution_repair_sha256') != repair['parent_execution_repair_sha256']:
        raise ValueError('resume boundary execution lineage')
    before = {p.name: sha(p) for p in folder.glob('epoch-*')}
    stopped = subprocess.run([repair['powershell_path'], '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
        str(HERE / 'stop_legacy_fits.ps1'), '-RepairPath', str(repair_path)], check=False)
    if stopped.returncode:
        receipt(OUT / 'FIT-V03-RESUME-FAILURE.json', {'status': 'OWNERSHIP_CHECK_FAILED',
                'exit_code': stopped.returncode, 'protected_evaluation_opened': False})
        raise SystemExit(stopped.returncode)
    if any(sha(folder / name) != expected for name, expected in before.items()):
        raise ValueError('completed epoch changed across restart')
    receipt(OUT / 'FIT-V03-EPOCH-BOUNDARY-RESUME.json', {'status': 'RESUMED_FROM_VALIDATED_COMPLETE_EPOCH',
            'resume_after_epoch': boundary, 'preserved_epoch_files': before,
            'execution_repair_sha256': sha(repair_path), 'original_spec_sha256': repair['fit_spec_sha256'],
            'interrupted_attempt': 'Previous coordinator and trainer stopped by verified PID, creation time and command',
            'incomplete_work': 'Only uncheckpointed next-epoch work discarded; no completed epoch repeated',
            'previous_session_output_preserved': True, 'protected_evaluation_opened': False})
    raise SystemExit(subprocess.run([sys.executable, '-B', str(HERE / 'continue_fits_v03.py')], cwd=HERE).returncode)


if __name__ == '__main__':
    main()
