"""Disposable TRAIN-only feature-byte/update parity and bounded timing panel."""
import statistics
from common import *
from data import observable_features as reference_features
from observable_features_v02 import observable_features as gathered_features
from feature_stream_v02 import raw_roots
from fit import device_dict, root_stream as reference_stream
from planned_losses import plan_loss, device_plan, consequence_loss
from acquisition import Acquisition


def compare_features(old, new):
    if old.keys() != new.keys():
        raise ValueError('feature schema mismatch')
    for name in old:
        x, y = old[name], new[name]
        if isinstance(x, torch.Tensor):
            if x.dtype != y.dtype or not torch.equal(x, y):
                raise ValueError('feature byte mismatch ' + name)
        elif x != y:
            raise ValueError('feature metadata mismatch ' + name)


def main():
    result_path = OUT / 'FEATURE-GATHER-QUALIFICATION-v01.json'
    if result_path.exists():
        raise ValueError('preserve qualification receipt')
    torch.set_num_threads(4)
    torch.manual_seed(0)
    torch.backends.cuda.matmul.allow_tf32 = False
    for manifest in ('FIT-SPECIFICATION-v01.json', 'FIT-EXECUTION-REPAIR-v02.json'):
        for name, expected in read(OUT / manifest)['sources'].items():
            if sha(HERE / name) != expected:
                raise ValueError('existing frozen source drift ' + name)
    vocab = read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json')
    views_checked, bindings, timings = 0, {}, {'feature_reference': [], 'feature_gathered': []}
    try:
        paths = sorted((CACHE / 'TRAIN').glob('*.pt'))[::256]
        for path in paths:
            cache = load(path)
            targets = load(CACHE / 'TRAIN-targets' / path.name)
            bindings[str(path)] = sha(path)
            bindings[str(CACHE / 'TRAIN-targets' / path.name)] = sha(CACHE / 'TRAIN-targets' / path.name)
            for cached, target in zip(cache, targets, strict=True):
                if cached['root_id'] != target['root_id']:
                    raise ValueError('qualification TRAIN join')
                for view, saved in zip(target['public_views'], cached['views'], strict=True):
                    start = time.perf_counter()
                    old = reference_features(view, saved, vocab)
                    timings['feature_reference'].append(time.perf_counter() - start)
                    start = time.perf_counter()
                    new = gathered_features(view, saved, vocab)
                    timings['feature_gathered'].append(time.perf_counter() - start)
                    compare_features(old, new)
                    views_checked += 1
        raw = []
        generator = raw_roots('TRAIN', 5)
        old_generator = reference_stream('TRAIN', vocab, 5)
        for _ in range(16):
            cached, target = next(generator)
            expected_views, expected_target = next(old_generator)
            if (target['root_id'] != expected_target['root_id'] or
                    target['family_available_roots'] != expected_target['family_available_roots']):
                raise ValueError('root/family order or weighting mismatch')
            for view, saved, expected in zip(target['public_views'], cached['views'], expected_views, strict=True):
                compare_features(expected, gathered_features(view, saved, vocab))
            raw.append((cached, target, plan_loss(target['teachers'])))
        checkpoint_path = OUT / 'linear-mixed' / 'epoch-04.pt'
        checkpoint = load(checkpoint_path)

        def step(model, prepare):
            losses, components = [], []
            for cached, target, cpu_plan in raw:
                if not target['teachers']['legal_successor_mask'].any():
                    continue
                teachers = device_dict(target['teachers'], 'cuda')
                plan = device_plan(cpu_plan, 'cuda')
                loss, parts = 0, {}
                for view, saved in zip(target['public_views'], cached['views'], strict=True):
                    x = prepare(view, saved, vocab)
                    value, decoded = consequence_loss(model(device_dict(x, 'cuda')), teachers,
                        ('effects', 'goal', 'numeric', 'ordering'), plan)
                    loss = loss + value / 2
                    for name, term in decoded.items():
                        parts[name] = parts.get(name, 0.) + float(term.detach()) / 2
                (loss / (8 * target['family_available_roots'])).backward()
                losses.append(float(loss.detach()))
                components.append(parts)
            return losses, components

        old = Acquisition(vocab, 'linear').cuda()
        old.load_state_dict(checkpoint['model'])
        new = copy.deepcopy(old)
        old_optimizer = torch.optim.AdamW(old.parameters(), lr=3e-4, weight_decay=.01)
        new_optimizer = torch.optim.AdamW(new.parameters(), lr=3e-4, weight_decay=.01)
        old_optimizer.load_state_dict(copy.deepcopy(checkpoint['optimizer']))
        new_optimizer.load_state_dict(copy.deepcopy(checkpoint['optimizer']))
        if step(old, reference_features) != step(new, gathered_features):
            raise ValueError('loss/component bitwise mismatch')
        for (name, a), (_, b) in zip(old.named_parameters(), new.named_parameters(), strict=True):
            if (a.grad is None) != (b.grad is None) or (a.grad is not None and not torch.equal(a.grad, b.grad)):
                raise ValueError('gradient bitwise mismatch ' + name)
        torch.nn.utils.clip_grad_norm_(old.parameters(), 1.)
        torch.nn.utils.clip_grad_norm_(new.parameters(), 1.)
        old_optimizer.step()
        new_optimizer.step()
        for (name, a), (_, b) in zip(old.named_parameters(), new.named_parameters(), strict=True):
            if not torch.equal(a, b):
                raise ValueError('optimizer update bitwise mismatch ' + name)
            a_state, b_state = old_optimizer.state[a], new_optimizer.state[b]
            if a_state.keys() != b_state.keys():
                raise ValueError('optimizer state schema mismatch')
            for key in a_state:
                if not torch.equal(a_state[key], b_state[key]):
                    raise ValueError('optimizer state byte mismatch ' + name + '/' + key)
        old.zero_grad(set_to_none=True)
        step(old, gathered_features)
        old.zero_grad(set_to_none=True)
        step_timings = {'reference': [], 'gathered': []}
        for _ in range(5):
            for name, prepare in (('reference', reference_features), ('gathered', gathered_features)):
                torch.cuda.synchronize()
                start = time.perf_counter()
                step(old, prepare)
                torch.cuda.synchronize()
                step_timings[name].append(time.perf_counter() - start)
                old.zero_grad(set_to_none=True)
        speedup = statistics.median(step_timings['reference']) / statistics.median(step_timings['gathered'])
        receipt(result_path, {'status': 'PASS', 'TRAIN_views_byte_checked': views_checked,
            'root_family_order_checks': 16, 'loss_components': 'BITWISE_EQUAL', 'gradients': 'BITWISE_EQUAL',
            'optimizer_update_and_state': 'BITWISE_EQUAL', 'input_bindings': bindings,
            'sources': {name: sha(HERE / name) for name in ('observable_features_v02.py',
                'feature_stream_v02.py', 'qualify_feature_gather.py')},
            'fit_spec_sha256': sha(OUT / 'FIT-SPECIFICATION-v01.json'),
            'execution_repair_sha256': sha(OUT / 'FIT-EXECUTION-REPAIR-v02.json'),
            'checkpoint_sha256': sha(checkpoint_path), 'feature_timings_seconds': timings,
            'step_timings_seconds': step_timings, 'median_step_speedup': speedup,
            'recommended_for_boundary_resume': speedup >= 1.1 and sum(
                a > b for a, b in zip(step_timings['reference'], step_timings['gathered'])) >= 4,
            'timing_limitations': 'Bounded 16-root linear TRAIN step with existing live fit; full-epoch gain unmeasured',
            'retained_training_weights': False, 'DEV_contact': False, 'protected_evaluation_opened': False})
        print('FEATURE GATHER PASS', views_checked, 'TRAIN VIEWS; MEDIAN STEP SPEEDUP', speedup, flush=True)
    except Exception as error:
        receipt(result_path, {'status': 'FAIL', 'error': str(error),
            'TRAIN_views_byte_checked': views_checked, 'retained_training_weights': False,
            'DEV_contact': False, 'protected_evaluation_opened': False})
        raise


if __name__ == '__main__':
    main()
