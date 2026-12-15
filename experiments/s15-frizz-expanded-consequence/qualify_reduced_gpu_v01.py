"""Fresh-process CUDA smoke/latency control; synthetic inputs only, no bank fits."""
from reduced_rules_v01 import *
from reduced_fit_v01 import make_model
from test_reduced_campaign import VOCAB, inputs
from test_consequence_recorder import fixture
from planned_losses import plan_loss, device_plan, consequence_loss
from fit import device_dict


def main():
    contract = guard_reduced()
    split = read(SPLIT)
    fit, holdout, probe = (set(split[key + '_families']) for key in ('fit', 'TRAIN_val', 'fit_probe'))
    if fit & holdout or not probe <= fit or len(fit | holdout) != 21000:
        raise ValueError('family split is not disjoint/complete')
    guard_cache_headers(split)
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    outcomes = {}
    for family in contract['arms']:
        torch.manual_seed(0)
        teachers, _ = fixture()
        x = device_dict(inputs(), 'cuda')
        t = device_dict(teachers, 'cuda')
        plan = device_plan(plan_loss(teachers), 'cuda')
        model = make_model(VOCAB, family).cuda()
        optimizer = torch.optim.AdamW((p for p in model.parameters() if p.requires_grad), lr=3e-4, weight_decay=.01)
        torch.cuda.reset_peak_memory_stats()
        optimizer.zero_grad(set_to_none=True)
        loss, parts = consequence_loss(model(x), t, ACTIVE, plan)
        loss.backward()
        if model.utility.weight.grad is not None or 'ordering' in parts:
            raise ValueError('undeclared utility supervision')
        if any(p.grad is not None and not torch.isfinite(p.grad).all() for p in model.parameters()):
            raise ValueError('nonfinite CUDA gradient')
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
        optimizer.step()
        if any(not torch.isfinite(p).all() for p in model.parameters()):
            raise ValueError('nonfinite CUDA update')
        model.eval()
        with torch.inference_mode():
            model(x)
            torch.cuda.synchronize()
            start = time.perf_counter()
            for _ in range(10):
                model(x)
            torch.cuda.synchronize()
            elapsed = time.perf_counter() - start
        outcomes[family] = {'synthetic_loss_finite': bool(torch.isfinite(loss)),
            'synthetic_forward_milliseconds': elapsed * 1000 / 10,
            'peak_cuda_bytes': torch.cuda.max_memory_allocated(),
            'synthetic_candidates': 3, 'synthetic_world_items': 5,
            'not_corpus_latency_or_learnability': True}
        del model, optimizer, x, t, plan, loss, parts
        torch.cuda.empty_cache()
    receipt(REDUCED / 'GPU-QUALIFICATION-v01.json', {
        'status': 'PASS_SYNTHETIC_GPU_CONTROLS_AND_SPLIT_RECHECK',
        'contract_sha256': sha(CONTRACT), 'split_sha256': sha(SPLIT),
        'source_sha256': sha(HERE / 'qualify_reduced_gpu_v01.py'),
        'split_disjoint_and_complete': True, 'TRAIN_val_and_probe_families_separate': True,
        'outcomes': outcomes, 'corpus_fit_started': False, 'DEV_contact': False,
        'protected_evaluation_opened': False})
    print('REDUCED CUDA AND SPLIT QUALIFICATION PASS', canonical(outcomes), flush=True)


if __name__ == '__main__':
    main()
