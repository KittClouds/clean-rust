"""Bounded disposable TRAIN benchmark; never writes a scientific checkpoint."""
from common import *
from fit import root_stream, device_dict, phase
from acquisition import Acquisition
from losses import consequence_loss


def main():
    spec = read(OUT / 'FIT-SPECIFICATION-v01.json')
    for name, expected in spec['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('fit source drift ' + name)
    torch.manual_seed(0)
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    checkpoint = load(OUT / 'linear-mixed' / 'epoch-02.pt')
    model = Acquisition(read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json'), 'linear').cuda()
    model.load_state_dict(checkpoint['model'])
    model.train()
    optimizer = torch.optim.AdamW(model.parameters(), lr=3e-4, weight_decay=.01)
    prepared = []
    begin = time.perf_counter()
    iterator = root_stream('TRAIN', read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json'), 3)
    for _ in range(16):
        prepared.append(next(iterator))
    preparation_seconds = time.perf_counter() - begin
    torch.cuda.synchronize()
    measurements = {}

    def step(root):
        views, target = root
        teachers = device_dict(target['teachers'], 'cuda')
        if not teachers['legal_successor_mask'].any():
            return
        loss = 0
        for x in views:
            out = model(device_dict(x, 'cuda'))
            value, parts = consequence_loss(out, teachers, phase(3, 'mixed'))
            loss = loss + value / 2
            for value in parts.values():
                float(value.detach())
        (loss / (8 * target['family_available_roots'])).backward()
        float(loss.detach())

    # Warm the same kernel shapes without retaining a trained result.
    step(prepared[0])
    optimizer.zero_grad(set_to_none=True)
    torch.cuda.synchronize()
    begin = time.perf_counter()
    for root in prepared:
        step(root)
    torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
    optimizer.step()
    torch.cuda.synchronize()
    measurements['reference_16_root_step_seconds'] = time.perf_counter() - begin
    optimizer.zero_grad(set_to_none=True)
    with torch.profiler.profile(activities=[torch.profiler.ProfilerActivity.CPU]) as profile:
        step(prepared[0])
        torch.cuda.synchronize()
    table = profile.key_averages().table(sort_by='self_cpu_time_total', row_limit=18)
    events = [{'name': event.key, 'calls': event.count,
               'self_CPU_microseconds': event.self_cpu_time_total,
               'total_CPU_microseconds': event.cpu_time_total}
              for event in sorted(profile.key_averages(), key=lambda x: x.self_cpu_time_total, reverse=True)[:30]]
    result = {'status': 'MEASURED_DISPOSABLE_TRAIN_BENCHMARK',
              'source_sha256': sha(Path(__file__)), 'reference_fit_spec_sha256': sha(OUT / 'FIT-SPECIFICATION-v01.json'),
              'reference_checkpoint_sha256': sha(OUT / 'linear-mixed' / 'epoch-02.pt'),
              'TRAIN_roots': 16, 'feature_preparation_seconds': preparation_seconds,
              'measurements': measurements, 'CPU_profile': events, 'CPU_profile_table': table,
              'retained_model_or_optimizer': False, 'DEV_contact': False,
              'protected_evaluation_opened': False}
    receipt(OUT / 'TRAIN-THROUGHPUT-PROFILE-v01.json', result)
    print(json.dumps({k: result[k] for k in ('feature_preparation_seconds', 'measurements')}), flush=True)
    print(table, flush=True)


if __name__ == '__main__':
    main()
