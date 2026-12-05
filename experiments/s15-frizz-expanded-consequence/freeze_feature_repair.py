"""Prospective execution-only CPU gather repair with byte/update parity controls."""
import shutil
import subprocess
import unittest
from common import *


def main():
    path = OUT / 'FIT-EXECUTION-REPAIR-v03.json'
    if path.exists():
        raise ValueError('preserve execution repair identity')
    for manifest in ('FIT-SPECIFICATION-v01.json', 'FIT-EXECUTION-REPAIR-v02.json'):
        for name, expected in read(OUT / manifest)['sources'].items():
            if sha(HERE / name) != expected:
                raise ValueError('existing frozen source drift ' + name)
    qualification_path = OUT / 'FEATURE-GATHER-QUALIFICATION-v01.json'
    qualification = read(qualification_path)
    if (qualification['status'] != 'PASS' or qualification['TRAIN_views_byte_checked'] != 384
            or not qualification['recommended_for_boundary_resume']):
        raise ValueError('feature parity or bounded speed gain not qualified')
    for name, expected in qualification['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('qualification source drift ' + name)
    tests = unittest.TextTestRunner(verbosity=2).run(
        unittest.defaultTestLoader.loadTestsFromName('test_observable_features_v02'))
    controls_path = OUT / 'FEATURE-GATHER-EDGE-CONTROLS-v01.json'
    receipt(controls_path, {'status': 'PASS' if tests.wasSuccessful() else 'FAIL',
            'tests': tests.testsRun, 'failures': len(tests.failures), 'errors': len(tests.errors),
            'synthetic_only': True, 'protected_evaluation_opened': False})
    if not tests.wasSuccessful():
        raise SystemExit(1)
    powershell = 'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
    query = "Get-CimInstance Win32_Process | Where-Object { 32732,17828 -contains $_.ProcessId } | ForEach-Object { [pscustomobject]@{pid=$_.ProcessId;parent_pid=$_.ParentProcessId;name=$_.Name;command_line=$_.CommandLine;created_utc=$_.CreationDate.ToUniversalTime().ToString('o')} } | ConvertTo-Json -Compress"
    identities = json.loads(subprocess.check_output([powershell, '-NoProfile', '-Command', query], text=True))
    by_id = {x['pid']: x for x in identities}
    coordinator, trainer = by_id[32732], by_id[17828]
    if (coordinator['name'] != 'python.exe' or trainer['name'] != 'python.exe'
            or trainer['parent_pid'] != coordinator['pid']
            or 'continue_fits_v02.py' not in coordinator['command_line']
            or str(HERE / 'fit_v02.py').lower() not in trainer['command_line'].lower()
            or not trainer['command_line'].endswith('linear mixed')):
        raise ValueError('current runner ownership mismatch')
    names = ('observable_features_v02.py', 'feature_stream_v02.py', 'qualify_feature_gather.py',
             'test_observable_features_v02.py', 'fit_v03.py', 'continue_fits_v03.py',
             'resume_fits_v03.py', 'freeze_feature_repair.py', 'stop_legacy_fits.ps1')
    receipt(path, {'status': 'QUALIFIED_FOR_EPOCH_BOUNDARY_RESUME',
        'fit_spec_sha256': sha(OUT / 'FIT-SPECIFICATION-v01.json'),
        'parent_execution_repair_sha256': sha(OUT / 'FIT-EXECUTION-REPAIR-v02.json'),
        'qualification_sha256': sha(qualification_path), 'edge_controls_sha256': sha(controls_path),
        'sources': {name: sha(HERE / name) for name in names},
        'resume_after_epoch': 5, 'powershell_path': powershell,
        'legacy_coordinator': coordinator, 'legacy_trainer': trainer,
        'change': 'Gather observed entity rows in two vectorized operations instead of per-slot float16 writes',
        'unchanged': ['candidate/fact ABI values and dtypes', 'architecture', 'targets',
                      'root/family/rendering order', 'loss reductions/weights', 'optimizer and accumulation',
                      'dose and fixed endpoints', 'RNG restoration', 'existing planned loss repair'],
        'parity_evidence': '384 spread TRAIN views byte-equal; 16 root order/weight checks; bitwise losses, gradients, AdamW update and optimizer state',
        'bounded_step_speedup': qualification['median_step_speedup'],
        'full_epoch_gain': 'NOT_YET_MEASURED',
        'completed_prefix_policy': 'Validate and preserve completed epoch bytes; resume subsequent epoch only',
        'DEV_contact': False, 'protected_evaluation_opened': False})
    snapshot = OUT / 'fit-execution-repair-source-v03'
    snapshot.mkdir()
    for name in names:
        shutil.copy2(HERE / name, snapshot / name)
    print('FEATURE EXECUTION REPAIR FROZEN; BYTE/UPDATE PARITY; RESUME AFTER EPOCH 5', flush=True)


if __name__ == '__main__':
    main()
