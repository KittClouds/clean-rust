"""One reduced arm, four-epoch TRAIN-only adequacy blocks, isolated outputs."""
import random
from collections import defaultdict
from acquisition import Acquisition
from fit import device_dict
from feature_stream_v02 import raw_roots
from observable_features_v02 import observable_features
from planned_losses import plan_loss, device_plan, consequence_loss
from consequence_metrics import Panel
from reduced_rules_v01 import *


def selected_families(split, population):
    return frozenset(split[population + '_families'])


def prepared_views(cached, target, vocab):
    if cached['candidate_ids'] != target['candidate_ids']:
        raise ValueError('qualified candidate join drift')
    views = []
    for view, saved in zip(target['public_views'], cached['views'], strict=True):
        if saved['text_sha256'] != hashlib.sha256(view['input_text'].encode()).hexdigest():
            raise ValueError('qualified full-text binding drift')
        views.append(observable_features(view, saved, vocab))
    if len(views) != 2:
        raise ValueError('paired renderings required')
    return views


def fit_stream(vocab, split, epoch):
    families = selected_families(split, 'fit')
    for cached, target in raw_roots('TRAIN', epoch):
        if target['family_id'] in families:
            yield prepared_views(cached, target, vocab), target


def make_model(vocab, family):
    if family not in ('tiny', 'main'):
        raise ValueError('undeclared reduced arm')
    model = Acquisition(vocab, family)
    # The legacy random utility head is neither a supervision target nor a
    # candidate-ranking endpoint. Diagnostic utility is derived from distance.
    model.utility.requires_grad_(False)
    return model


def assess(model, vocab, split, epoch):
    """One streaming TRAIN pass; frozen probe/holdout, no gradients or DEV."""
    guard_cache_headers(split)
    families = {key: selected_families(split, key) for key in ('fit_probe', 'TRAIN_val')}
    totals, weights, supports = {}, {}, {}
    panels, roots = {}, defaultdict(int)
    for key in families:
        totals[key], weights[key], supports[key] = defaultdict(float), defaultdict(float), defaultdict(int)
        panels[key] = {view: Panel() for view in ('paired_mean', 'view0', 'view1')}
    model.eval()
    start = time.perf_counter()
    with torch.inference_mode():
        for cached, target in raw_roots('TRAIN', 0):
            population = next((key for key, ids in families.items() if target['family_id'] in ids), None)
            if population is None:
                continue
            views = prepared_views(cached, target, vocab)
            predictions = []
            losses = defaultdict(float)
            for x in views:
                prediction = {k: value.float().cpu() for k, value in model(device_dict(x, 'cuda')).items()}
                prediction['utility'] = -prediction['numeric'][:, 0] * 8
                predictions.append(prediction)
                for name, value in field_losses(prediction, target['teachers']).items():
                    losses[name] += value / 2
            if losses:
                factor = 1 / target['family_available_roots']
                for name, value in losses.items():
                    totals[population][name] += value * factor
                    weights[population][name] += factor
                    supports[population][name] += 1
            average = {k: (predictions[0][k] + predictions[1][k]) / 2 for k in predictions[0]}
            types = [action['type'] for action in target['public_views'][0]['actions']]
            for key, prediction in zip(('paired_mean', 'view0', 'view1'), (average, *predictions), strict=True):
                panels[population][key].add(prediction, target['teachers'], types)
            roots[population] += 1
            if sum(roots.values()) % 320 == 0:
                print('REDUCED ASSESS', epoch, dict(roots), flush=True)
    for key in families:
        if roots[key] != split['counts'][key]['roots']:
            raise ValueError('fixed TRAIN assessment population incomplete')
    result = {key: {name: {'mean': value / weights[key][name],
                          'root_support': supports[key][name], 'family_weight': weights[key][name]}
                    for name, value in totals[key].items()} for key in families}
    result.update(epoch=epoch, roots=dict(roots), invocation_seconds=time.perf_counter() - start,
                  panels={key: {name: panel.report() for name, panel in group.items()}
                          for key, group in panels.items()}, DEV_scored=False,
                  protected_evaluation_opened=False)
    return result


def load_prefix(folder, contract_hash):
    checkpoints = sorted(folder.glob('epoch-*.pt'))
    last = None
    for epoch, path in enumerate(checkpoints):
        if path.name != f'epoch-{epoch:02d}.pt':
            raise ValueError('noncontiguous reduced checkpoint prefix')
        last = load(path)
        if last['epoch'] != epoch or last['contract_sha256'] != contract_hash:
            raise ValueError('reduced checkpoint contract drift')
        if any(not torch.isfinite(value).all() for value in last['model'].values()):
            raise ValueError('nonfinite reduced checkpoint')
        for state in last['optimizer']['state'].values():
            if any(isinstance(value, torch.Tensor) and not torch.isfinite(value).all() for value in state.values()):
                raise ValueError('nonfinite reduced optimizer')
        if epoch and not (folder / f'epoch-{epoch:02d}.record.json').exists():
            raise ValueError('preserve incomplete reduced epoch attempt')
    if last and last['epoch'] > RULES['maximum_epochs']:
        raise ValueError('reduced dose exceeded')
    return last


def run(family):
    contract = guard_reduced()
    split, vocab = read(SPLIT), read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json')
    guard_cache_headers(split)
    contract_hash = sha(CONTRACT)
    folder = REDUCED / family
    folder.mkdir(exist_ok=True)
    if (folder / 'FIT-COMPLETE.json').exists():
        raise ValueError('preserve completed reduced fit')
    torch.manual_seed(0)
    random.seed(0)
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    model = make_model(vocab, family).cuda()
    optimizer = torch.optim.AdamW((p for p in model.parameters() if p.requires_grad), lr=3e-4, weight_decay=.01)
    checkpoint = load_prefix(folder, contract_hash)
    if checkpoint is not None:
        model.load_state_dict(checkpoint['model'])
        optimizer.load_state_dict(checkpoint['optimizer'])
        torch.set_rng_state(checkpoint['torch_rng'])
        torch.cuda.set_rng_state_all(checkpoint['cuda_rng'])
        last_epoch = checkpoint['epoch']
    else:
        last_epoch = 0

    def snapshot(epoch):
        save(folder / f'epoch-{epoch:02d}.pt', {'model': model.state_dict(), 'optimizer': optimizer.state_dict(),
             'epoch': epoch, 'contract_sha256': contract_hash, 'torch_rng': torch.get_rng_state(),
             'cuda_rng': torch.cuda.get_rng_state_all()})

    def assessment(epoch):
        path = folder / f'assessment-{epoch:02d}.json'
        if path.exists():
            value = read(path)
            if value['checkpoint_sha256'] != sha(folder / f'epoch-{epoch:02d}.pt') or value['contract_sha256'] != contract_hash:
                raise ValueError('preserve mismatched completed assessment')
            return value
        value = assess(model, vocab, split, epoch)
        value.update(checkpoint_sha256=sha(folder / f'epoch-{epoch:02d}.pt'), contract_sha256=contract_hash)
        receipt(path, value)
        return value

    def finish(epoch, decision):
        receipt(folder / 'FIT-COMPLETE.json', {'status': 'ADAPTIVE_TRAIN_ENDPOINT_FIXED_NOT_SCORED_NOT_SEALED',
            'family': family, 'final_epoch': epoch, 'decision': decision,
            'checkpoint_sha256': sha(folder / f'epoch-{epoch:02d}.pt'), 'contract_sha256': contract_hash,
            'parameters': sum(p.numel() for p in model.parameters()),
            'trainable_parameters': sum(p.numel() for p in model.parameters() if p.requires_grad),
            'peak_cuda_bytes': torch.cuda.max_memory_allocated(),
            'DEV_scored': False, 'protected_evaluation_opened': False})
        print('REDUCED FIT ENDPOINT', family, epoch, decision['reason'], flush=True)

    if checkpoint is None:
        snapshot(0)
    if last_epoch == 0:
        assessment(0)
    elif last_epoch % 4 == 0:
        current = assessment(last_epoch)
        decision = scheduler_decision(last_epoch, current, read(folder / f'assessment-{last_epoch-4:02d}.json'))
        if not decision['continue']:
            finish(last_epoch, decision)
            return
    for epoch in range(last_epoch + 1, RULES['maximum_epochs'] + 1):
        guard_reduced()
        guard_cache_headers(split)
        model.train()
        optimizer.zero_grad(set_to_none=True)
        roots = trained = 0
        total = 0.
        parts_total = defaultdict(float)
        start = time.perf_counter()
        for views, target in fit_stream(vocab, split, epoch):
            roots += 1
            if target['teachers']['legal_successor_mask'].any():
                plan = device_plan(plan_loss(target['teachers']), 'cuda')
                teachers = device_dict(target['teachers'], 'cuda')
                loss = 0
                for x in views:
                    out = model(device_dict(x, 'cuda'))
                    value, parts = consequence_loss(out, teachers, ACTIVE, plan)
                    loss = loss + value / 2
                    for name, term in parts.items():
                        parts_total[name] += float(term.detach()) / 2
                (loss / (8 * target['family_available_roots'])).backward()
                total += float(loss.detach())
                trained += 1
            if roots % 16 == 0:
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
                optimizer.step()
                optimizer.zero_grad(set_to_none=True)
            if roots % 2000 == 0:
                print('REDUCED FIT', family, 'epoch', epoch, 'roots', roots,
                      'TRAIN loss', total / max(1, trained), flush=True)
        if roots != split['counts']['fit']['roots'] or trained != split['counts']['fit']['eligible_roots']:
            raise ValueError('optimization population mismatch')
        if roots % 16:
            for parameter in model.parameters():
                if parameter.grad is not None:
                    parameter.grad.mul_(16 / (roots % 16))
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
            optimizer.step()
            optimizer.zero_grad(set_to_none=True)
        record = {'epoch': epoch, 'roots': roots, 'eligible_roots': trained,
                  'TRAIN_loss': total / max(1, trained),
                  'parts': {key: value / max(1, trained) for key, value in parts_total.items()},
                  'epoch_seconds': time.perf_counter() - start, 'contract_sha256': contract_hash}
        receipt(folder / f'epoch-{epoch:02d}.record.json', record)
        snapshot(epoch)
        if epoch % 4 == 0:
            current = assessment(epoch)
            decision = scheduler_decision(epoch, current, read(folder / f'assessment-{epoch-4:02d}.json'))
            receipt(folder / f'decision-{epoch:02d}.json', decision)
            print('REDUCED ADEQUACY', family, epoch, canonical(decision), flush=True)
            if not decision['continue']:
                finish(epoch, decision)
                return


if __name__ == '__main__':
    run(sys.argv[1])
