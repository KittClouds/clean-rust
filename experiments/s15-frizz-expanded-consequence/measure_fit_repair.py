"""Verify completed prefix and measure first repaired epoch from receipt times."""
from datetime import datetime, timezone
from common import HERE, OUT, read, sha, load, receipt, torch


def stamp(path):
    return path.stat().st_mtime_ns / 1e9


def main():
    fit_path = OUT / 'FIT-SPECIFICATION-v01.json'
    repair_path = OUT / 'FIT-EXECUTION-REPAIR-v02.json'
    for manifest in (fit_path, repair_path):
        for name, expected in read(manifest)['sources'].items():
            if sha(HERE / name) != expected:
                raise ValueError('frozen source drift ' + name)
    resume = read(OUT / 'FIT-V02-EPOCH-BOUNDARY-RESUME.json')
    folder = OUT / 'linear-mixed'
    for name, expected in resume['preserved_epoch_files'].items():
        if sha(folder / name) != expected:
            raise ValueError('preserved original epoch drift ' + name)
    checkpoints = {}
    records = {}
    for epoch in range(1, 5):
        path = folder / f'epoch-{epoch:02d}.pt'
        checkpoint = load(path)
        record = read(folder / f'epoch-{epoch:02d}.json.record')
        if (checkpoint['epoch'] != epoch or record['epoch'] != epoch
                or record['roots'] != 42000 or record['eligible_roots'] != 38000
                or checkpoint['fit_spec_sha256'] != sha(fit_path)):
            raise ValueError('completed epoch contract mismatch')
        if any(not torch.isfinite(value).all() for value in checkpoint['model'].values()):
            raise ValueError('nonfinite saved model state')
        if epoch == 4 and checkpoint.get('execution_repair_sha256') != sha(repair_path):
            raise ValueError('repaired epoch lineage mismatch')
        checkpoints[path.name] = sha(path)
        records[str(epoch)] = record
    baseline_seconds = stamp(folder / 'epoch-03.json') - stamp(folder / 'epoch-02.json')
    repaired_seconds = stamp(folder / 'epoch-04.json') - stamp(OUT / 'FIT-V02-LAUNCH-linear-mixed.json')
    if baseline_seconds <= 0 or repaired_seconds <= 0:
        raise ValueError('invalid receipt time order')
    result = {
        'status': 'PASS', 'observed_utc': datetime.now(timezone.utc).isoformat(),
        'checkpoint_prefix_epochs': [1, 2, 3, 4], 'checkpoint_sha256': checkpoints,
        'preserved_original_files': len(resume['preserved_epoch_files']),
        'model_parameters_finite': True, 'epoch_records': records,
        'fit_spec_sha256': sha(fit_path), 'execution_repair_sha256': sha(repair_path),
        'original_epoch3_wall_seconds': baseline_seconds,
        'repaired_epoch4_wall_seconds': repaired_seconds,
        'observed_full_epoch_speedup': baseline_seconds / repaired_seconds,
        'observed_wall_time_reduction_fraction': 1 - repaired_seconds / baseline_seconds,
        'measurement': 'Approximate wall time from immutable launch/checkpoint receipt file UTC modification times',
        'limitations': 'One full linear-mixed epoch; includes startup/I/O, different TRAIN permutation; not all-family throughput',
        'scientific_contract_changed': False, 'DEV_scored': False,
        'protected_evaluation_opened': False, 'source_sha256': sha(HERE / 'measure_fit_repair.py')}
    receipt(OUT / 'TRAIN-EXECUTION-THROUGHPUT-v02.json', result)
    print('CHECKPOINT PREFIX PASS 1-4; SPEEDUP', result['observed_full_epoch_speedup'],
          'REPAIRED MINUTES', repaired_seconds / 60, flush=True)


if __name__ == '__main__':
    main()
