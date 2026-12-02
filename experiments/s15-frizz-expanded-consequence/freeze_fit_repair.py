"""Prospective execution-only repair, guarded by bitwise gradient/update parity."""
import shutil
import subprocess
import statistics
import unittest
from common import *


def main():
    path = OUT / 'FIT-EXECUTION-REPAIR-v02.json'
    if path.exists():
        raise ValueError('preserve execution repair identity')
    fit = read(OUT / 'FIT-SPECIFICATION-v01.json')
    for name, expected in fit['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('original fit source drift ' + name)
    qualification_path = OUT / 'LOSS-PLAN-QUALIFICATION-v01.json'
    qualification = read(qualification_path)
    if qualification['status'] != 'PASS' or qualification['control_count'] != 20:
        raise ValueError('model/gradient/update parity not established')
    for name, expected in qualification['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('qualified execution source drift ' + name)
    tests = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromName('test_planned_losses'))
    receipt(OUT / 'LOSS-PLAN-EDGE-CONTROLS-v01.json', {'status': 'PASS' if tests.wasSuccessful() else 'FAIL',
            'tests': tests.testsRun, 'failures': len(tests.failures), 'errors': len(tests.errors),
            'synthetic_only': True, 'protected_evaluation_opened': False})
    if not tests.wasSuccessful():
        raise SystemExit(1)
    powershell = str(Path('C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'))
    query = "Get-CimInstance Win32_Process | Where-Object { 32764,35328 -contains $_.ProcessId } | ForEach-Object { [pscustomobject]@{pid=$_.ProcessId;parent_pid=$_.ParentProcessId;name=$_.Name;command_line=$_.CommandLine;created_utc=$_.CreationDate.ToUniversalTime().ToString('o')} } | ConvertTo-Json -Compress"
    identities = json.loads(subprocess.check_output([powershell, '-NoProfile', '-Command', query], text=True))
    by_id = {x['pid']: x for x in identities}
    coordinator, trainer = by_id[32764], by_id[35328]
    if (coordinator['name'] != 'python.exe' or trainer['name'] != 'python.exe'
            or trainer['parent_pid'] != coordinator['pid']
            or 'continue_fits.py' not in coordinator['command_line']
            or str(HERE / 'fit.py').lower() not in trainer['command_line'].lower()
            or not trainer['command_line'].endswith('linear mixed')):
        raise ValueError('legacy process ownership mismatch')
    names = ('planned_losses.py', 'qualify_planned_losses.py', 'test_planned_losses.py', 'fit_v02.py',
             'continue_fits_v02.py', 'resume_fits_v02.py', 'stop_legacy_fits.ps1', 'freeze_fit_repair.py')
    reference = statistics.median(qualification['timings_seconds']['reference'])
    planned = statistics.median(qualification['timings_seconds']['planned'])
    receipt(path, {'status': 'QUALIFIED_FOR_EPOCH_BOUNDARY_RESUME',
        'fit_spec_sha256': sha(OUT / 'FIT-SPECIFICATION-v01.json'),
        'qualification_sha256': sha(qualification_path),
        'edge_controls_sha256': sha(OUT / 'LOSS-PLAN-EDGE-CONTROLS-v01.json'),
        'sources': {name: sha(HERE / name) for name in names},
        'resume_after_epoch': 3, 'powershell_path': powershell,
        'legacy_coordinator': coordinator, 'legacy_trainer': trainer,
        'change': 'CPU computes existing mask indices; one packed CUDA index transfer replaces repeated dynamic GPU mask discovery',
        'unchanged': ['architecture', 'targets', 'root/family and rendering order', 'loss reductions and weights',
                      'gradient accumulation', 'optimizer', 'dose', 'fixed final endpoints', 'RNG restoration'],
        'parity_evidence': '20 model/head-phase controls, 16 TRAIN roots each: bitwise loss, gradient and one AdamW update',
        'benchmark_reference_16_roots_seconds': reference,
        'benchmark_planned_16_roots_seconds': planned,
        'bounded_benchmark_speedup': reference / planned,
        'benchmark_limitation': 'Bounded disposable TRAIN benchmark; full-epoch speedup still unmeasured',
        'completed_prefix_policy': 'Validate and preserve completed epoch bytes; resume subsequent epochs only',
        'DEV_contact': False, 'protected_evaluation_opened': False})
    snapshot = OUT / 'fit-execution-repair-source-v02'
    snapshot.mkdir()
    for name in names:
        shutil.copy2(HERE / name, snapshot / name)
    print('FIT EXECUTION REPAIR FROZEN; BITWISE PARITY; BENCHMARK SPEEDUP', reference / planned, flush=True)


if __name__ == '__main__':
    main()
