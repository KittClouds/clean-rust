"""Independent CPU prefix check and realized first-gather-epoch wall timing."""
from datetime import datetime, timezone
from common import HERE, OUT, read, sha, load, receipt, torch


def stamp(path):
    return path.stat().st_mtime_ns / 1e9


def main():
    fit_path = OUT / 'FIT-SPECIFICATION-v01.json'
    repair_v02 = OUT / 'FIT-EXECUTION-REPAIR-v02.json'
    repair_v03 = OUT / 'FIT-EXECUTION-REPAIR-v03.json'
    for manifest in (fit_path, repair_v02, repair_v03):
        for name, expected in read(manifest)['sources'].items():
            if sha(HERE / name) != expected:
                raise ValueError('frozen source drift ' + name)
    torch.set_num_threads(4)
    folder = OUT / 'linear-mixed'
    preserved = read(OUT / 'FIT-V03-EPOCH-BOUNDARY-RESUME.json')['preserved_epoch_files']
    for name, expected in preserved.items():
        if sha(folder / name) != expected:
            raise ValueError('preserved original/v02 epoch drift ' + name)
    checkpoints, records = {}, {}
    for epoch in range(1, 7):
        path = folder / f'epoch-{epoch:02d}.pt'
        checkpoint = load(path)
        record = read(folder / f'epoch-{epoch:02d}.json.record')
        if (checkpoint['epoch'] != epoch or record['epoch'] != epoch
                or record['roots'] != 42000 or record['eligible_roots'] != 38000
                or checkpoint['fit_spec_sha256'] != sha(fit_path)):
            raise ValueError('completed epoch contract mismatch')
        if any(not torch.isfinite(value).all() for value in checkpoint['model'].values()):
            raise ValueError('nonfinite saved model state')
        for state in checkpoint['optimizer']['state'].values():
            if any(isinstance(value, torch.Tensor) and not torch.isfinite(value).all()
                   for value in state.values()):
                raise ValueError('nonfinite saved optimizer state')
        if epoch == 6 and (checkpoint.get('execution_repair_sha256') != sha(repair_v03)
                          or record.get('execution_repair_sha256') != sha(repair_v03)):
            raise ValueError('gather epoch lineage mismatch')
        checkpoints[path.name] = sha(path)
        records[str(epoch)] = record
    original = stamp(folder / 'epoch-03.json') - stamp(folder / 'epoch-02.json')
    planned = stamp(folder / 'epoch-05.json') - stamp(folder / 'epoch-04.json')
    gathered = stamp(folder / 'epoch-06.json') - stamp(OUT / 'FIT-V03-LAUNCH-linear-mixed.json')
    if min(original, planned, gathered) <= 0:
        raise ValueError('invalid receipt time order')
    result = {'status': 'PASS', 'observed_utc': datetime.now(timezone.utc).isoformat(),
        'checkpoint_prefix_epochs': list(range(1, 7)), 'checkpoint_sha256': checkpoints,
        'preserved_original_v02_files': len(preserved), 'model_and_optimizer_parameters_finite': True,
        'epoch_records': records, 'fit_spec_sha256': sha(fit_path),
        'execution_repair_sha256': sha(repair_v03), 'parent_execution_repair_sha256': sha(repair_v02),
        'original_epoch3_wall_seconds': original, 'v02_epoch5_wall_seconds': planned,
        'v03_epoch6_wall_seconds': gathered,
        'gather_vs_v02_full_epoch_speedup': planned / gathered,
        'gather_vs_v02_wall_time_reduction_fraction': 1 - gathered / planned,
        'all_repairs_vs_original_full_epoch_speedup': original / gathered,
        'measurement': 'Approximate wall time from immutable launch/checkpoint receipt UTC modification times',
        'limitations': 'One full linear-mixed epoch; includes startup/I/O and concurrent CPU work; different TRAIN permutations; not all-family throughput',
        'scientific_contract_changed': False, 'DEV_scored': False, 'protected_evaluation_opened': False,
        'source_sha256': sha(HERE / 'measure_feature_repair.py')}
    receipt(OUT / 'TRAIN-EXECUTION-THROUGHPUT-v03.json', result)
    print('CHECKPOINT PREFIX PASS 1-6; GATHER/V02 SPEEDUP', planned / gathered,
          'V03 FULL EPOCH MINUTES', gathered / 60, flush=True)


if __name__ == '__main__':
    main()
