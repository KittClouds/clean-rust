"""Versioned execution repair: unchanged dose, reductions and optimizer order."""
import random
from data import *
from fit import root_stream, device_dict, phase
from acquisition import Acquisition
from planned_losses import plan_loss, device_plan, consequence_loss


def run(family, schedule):
    original = read(OUT / 'FIT-SPECIFICATION-v01.json')
    repair_path = OUT / 'FIT-EXECUTION-REPAIR-v02.json'
    repair = read(repair_path)
    if repair['status'] != 'QUALIFIED_FOR_EPOCH_BOUNDARY_RESUME':
        raise ValueError('execution repair not qualified')
    for name, expected in original['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('original source drift ' + name)
    for name, expected in repair['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('execution repair source drift ' + name)
    if repair['fit_spec_sha256'] != sha(OUT / 'FIT-SPECIFICATION-v01.json'):
        raise ValueError('scientific contract changed')
    if read(OUT / 'MASKED-DATASET-READY.json')['status'] != 'PASS':
        raise ValueError('dataset incomplete')
    vocab = read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json')
    torch.manual_seed(0)
    random.seed(0)
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    model = Acquisition(vocab, family).cuda()
    optimizer = torch.optim.AdamW(model.parameters(), lr=3e-4, weight_decay=.01)
    dose = original['epochs'][family]
    run_id = family + '-' + schedule
    folder = OUT / run_id
    folder.mkdir(exist_ok=True)
    checkpoints = sorted(folder.glob('epoch-*.pt'))
    first = 1
    if checkpoints:
        checkpoint = load(checkpoints[-1])
        if checkpoint['fit_spec_sha256'] != sha(OUT / 'FIT-SPECIFICATION-v01.json'):
            raise ValueError('checkpoint scientific specification mismatch')
        model.load_state_dict(checkpoint['model'])
        optimizer.load_state_dict(checkpoint['optimizer'])
        torch.set_rng_state(checkpoint['torch_rng'])
        torch.cuda.set_rng_state_all(checkpoint['cuda_rng'])
        first = checkpoint['epoch'] + 1
    start = time.perf_counter()
    for epoch in range(first, dose + 1):
        model.train()
        optimizer.zero_grad(set_to_none=True)
        total, roots, trained, parts_total = 0., 0, 0, {}
        for views, target in root_stream('TRAIN', vocab, epoch):
            roots += 1
            if target['teachers']['legal_successor_mask'].any():
                plan = device_plan(plan_loss(target['teachers']), 'cuda')
                teachers = device_dict(target['teachers'], 'cuda')
                loss, parts = 0, {}
                for x in views:
                    out = model(device_dict(x, 'cuda'))
                    value, p = consequence_loss(out, teachers, phase(epoch, schedule), plan)
                    loss = loss + value / 2
                    for k, v in p.items():
                        parts[k] = parts.get(k, 0.) + float(v.detach()) / 2
                (loss / (8 * target['family_available_roots'])).backward()
                total += float(loss.detach())
                trained += 1
                for k, value in parts.items():
                    parts_total[k] = parts_total.get(k, 0.) + value
            if roots % 16 == 0:
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
                optimizer.step()
                optimizer.zero_grad(set_to_none=True)
            if roots % 2000 == 0:
                print('FIT v02', run_id, 'epoch', epoch, 'roots', roots,
                      'TRAIN loss', total / max(1, trained), flush=True)
        if roots % 16:
            for parameter in model.parameters():
                if parameter.grad is not None:
                    parameter.grad.mul_(16 / (roots % 16))
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
            optimizer.step()
            optimizer.zero_grad(set_to_none=True)
        record = {'epoch': epoch, 'roots': roots, 'eligible_roots': trained,
                  'TRAIN_loss': total / max(1, trained),
                  'parts': {k: v / max(1, trained) for k, v in parts_total.items()},
                  'active_heads': phase(epoch, schedule), 'execution_repair_sha256': sha(repair_path)}
        receipt(folder / f'epoch-{epoch:02d}.json.record', record)
        save(folder / f'epoch-{epoch:02d}.pt', {'model': model.state_dict(),
            'optimizer': optimizer.state_dict(), 'epoch': epoch,
            'torch_rng': torch.get_rng_state(), 'cuda_rng': torch.cuda.get_rng_state_all(),
            'fit_spec_sha256': sha(OUT / 'FIT-SPECIFICATION-v01.json'),
            'execution_repair_sha256': sha(repair_path)})
    if not (folder / 'TRAIN-FIT-COMPLETE.json').exists():
        receipt(folder / 'TRAIN-FIT-COMPLETE.json', {'status': 'FINAL_EPOCH_COMPLETE_NOT_SEALED',
            'family': family, 'schedule': schedule, 'final_epoch': dose,
            'checkpoint_sha256': sha(folder / f'epoch-{dose:02d}.pt'),
            'parameters': sum(p.numel() for p in model.parameters()),
            'invocation_seconds': time.perf_counter() - start,
            'peak_cuda_bytes': torch.cuda.max_memory_allocated(),
            'resumed_after_epoch': first - 1, 'execution_repair_sha256': sha(repair_path),
            'DEV_scored': False, 'protected_evaluation_opened': False})


if __name__ == '__main__':
    run(sys.argv[1], sys.argv[2])
