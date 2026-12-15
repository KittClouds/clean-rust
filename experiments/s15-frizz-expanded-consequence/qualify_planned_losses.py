"""Disposable TRAIN gradient/update parity and bounded throughput qualification."""
from common import *
from fit import root_stream, device_dict, phase
from acquisition import Acquisition
from losses import consequence_loss as reference_loss
from planned_losses import plan_loss, device_plan, consequence_loss as planned_loss


def main():
    spec = read(OUT / 'FIT-SPECIFICATION-v01.json')
    for name, expected in spec['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('fit source drift ' + name)
    torch.manual_seed(0)
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    vocab = read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json')
    iterator = root_stream('TRAIN', vocab, 3)
    roots = [next(iterator) for _ in range(16)]
    roots = [(views, t, plan_loss(t['teachers'])) for views, t in roots]
    controls = []
    result_path = OUT / 'LOSS-PLAN-QUALIFICATION-v01.json'

    def step(model, roots, planned, active):
        root_losses, component_values = [], []
        for views, target, cpu_plan in roots:
            if not target['teachers']['legal_successor_mask'].any():
                continue
            teachers = device_dict(target['teachers'], 'cuda')
            plan = device_plan(cpu_plan, 'cuda') if planned else None
            loss = 0
            parts = {}
            for x in views:
                out = model(device_dict(x, 'cuda'))
                value, p = (planned_loss(out, teachers, active, plan) if planned
                            else reference_loss(out, teachers, active))
                loss = loss + value / 2
                for k, v in p.items():
                    parts[k] = parts.get(k, 0.) + float(v.detach()) / 2
            (loss / (8 * target['family_available_roots'])).backward()
            root_losses.append(float(loss.detach()))
            component_values.append(parts)
        return root_losses, component_values

    try:
        for family in spec['families']:
            for active in (('effects',), ('effects', 'goal'), ('effects', 'goal', 'numeric'),
                           ('effects', 'goal', 'numeric', 'ordering')):
                torch.manual_seed(0)
                old = Acquisition(vocab, family).cuda()
                new = copy.deepcopy(old)
                opt_old = torch.optim.AdamW(old.parameters(), lr=3e-4, weight_decay=.01)
                opt_new = torch.optim.AdamW(new.parameters(), lr=3e-4, weight_decay=.01)
                a = step(old, roots, False, active)
                b = step(new, roots, True, active)
                if a != b:
                    raise ValueError('loss/component bitwise parity ' + family + str(active))
                for (name, x), (_, y) in zip(old.named_parameters(), new.named_parameters(), strict=True):
                    if (x.grad is None) != (y.grad is None):
                        raise ValueError('gradient presence parity ' + name)
                    if x.grad is not None and not torch.equal(x.grad, y.grad):
                        raise ValueError('gradient bitwise parity ' + family + '/' + name)
                torch.nn.utils.clip_grad_norm_(old.parameters(), 1.)
                torch.nn.utils.clip_grad_norm_(new.parameters(), 1.)
                opt_old.step()
                opt_new.step()
                for (name, x), (_, y) in zip(old.named_parameters(), new.named_parameters(), strict=True):
                    if not torch.equal(x, y):
                        raise ValueError('optimizer update bitwise parity ' + family + '/' + name)
                controls.append({'family': family, 'heads': list(active), 'loss': 'BITWISE_EQUAL',
                                 'gradient': 'BITWISE_EQUAL', 'optimizer_update': 'BITWISE_EQUAL'})
                print('LOSS PLAN PARITY', family, active, flush=True)
                del old, new, opt_old, opt_new
        model = Acquisition(vocab, 'linear').cuda()
        # Fixed inputs and kernel warm-up; comparisons use disposable weights.
        step(model, roots[:1], False, phase(3, 'mixed'))
        model.zero_grad(set_to_none=True)
        timings = {'reference': [], 'planned': []}
        for _ in range(3):
            for name, planned in (('reference', False), ('planned', True)):
                torch.cuda.synchronize()
                before = time.perf_counter()
                step(model, roots, planned, phase(3, 'mixed'))
                torch.cuda.synchronize()
                timings[name].append(time.perf_counter() - before)
                model.zero_grad(set_to_none=True)
        receipt(result_path, {'status': 'PASS', 'controls': controls, 'control_count': len(controls),
            'TRAIN_roots': len(roots), 'timings_seconds': timings,
            'sources': {name: sha(HERE / name) for name in ('planned_losses.py', 'qualify_planned_losses.py')},
            'fit_spec_sha256': sha(OUT / 'FIT-SPECIFICATION-v01.json'),
            'retained_training_weights': False, 'DEV_contact': False, 'protected_evaluation_opened': False})
        print('LOSS PLAN PASS', json.dumps(timings), flush=True)
    except Exception as exc:
        receipt(result_path, {'status': 'FAIL', 'error': str(exc), 'passed_controls': controls,
            'sources': {name: sha(HERE / name) for name in ('planned_losses.py', 'qualify_planned_losses.py')},
            'retained_training_weights': False, 'DEV_contact': False, 'protected_evaluation_opened': False})
        raise


if __name__ == '__main__':
    main()
