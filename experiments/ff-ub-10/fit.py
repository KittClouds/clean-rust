"""Fit one fixed-budget candidate head with TRAIN-only name-view sampling."""
import copy
import time

import numpy as np
import torch
from torch import nn

from common import *


class EvidenceHead(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(1536, 64), nn.GELU(), nn.Dropout(0.1), nn.Linear(64, 3))

    def forward(self, x):
        return self.net(x)


def state_hash(state):
    return canonical_sha({k: bytes_sha(v.detach().cpu().numpy().tobytes()) for k, v in state.items()})


def main():
    verify_inputs(full=True)
    freeze = read(OUT / 'DESIGN-FREEZE.json')
    assert freeze['status'] == 'NAME_DESIGN_FROZEN_BEFORE_ENCODER_OR_DEV_SCORING'
    assert not (OUT / 'FIT-RECEIPT.json').exists(), 'fit identity already exists; preserve and version repairs'
    case_index = list(rows(OUT / 'CASE-INDEX.jsonl'))
    renderings = list(rows(OUT / 'TRAIN-RENDERINGS.jsonl'))
    roots = list(rows(OUT / 'SAMPLING-ROOTS.jsonl'))
    assert len(case_index) == 448 and len(renderings) == 1792 and len(roots) == 336
    schedule = np.load(OUT / 'SAMPLING-SCHEDULE.npy', allow_pickle=False)
    assert schedule.shape == (EPOCHS, len(roots)) and schedule.dtype == np.uint8
    all_features = np.load(OUT / 'CASE-RENDERING-FEATURES.npy', mmap_mode='r')
    assert all_features.shape == (448, 4, 1536)

    by_case = {}
    for row in renderings:
        by_case.setdefault(row['case_id'], {})[int(row['rendering_id'])] = row
    assert set(by_case) == {x['case_id'] for x in case_index}
    train_rows = []
    for item in case_index:
        variants = by_case[item['case_id']]
        assert set(variants) == {0, 1, 2, 3}
        assert len({int(x['source_positive_label']) for x in variants.values()}) == 1
        train_rows.append(variants[0])
    labels = np.asarray([int(x['source_positive_label']) for x in train_rows], dtype=np.int64)
    assert np.bincount(labels, minlength=3).tolist() == [112, 224, 112]
    case_family = [x['family_id'] for x in train_rows]
    family_index = {x['family_id']: int(x['schedule_index']) for x in roots}
    assert len(family_index) == 336 and all(f in family_index for f in case_family)
    case_schedule_index = np.asarray([family_index[f] for f in case_family], dtype=np.int64)

    # The four fixed views are equally weighted in the TRAIN-only standardizer;
    # only one of them is sampled per row and epoch for optimization.
    flatten = np.asarray(all_features, dtype=np.float32).reshape(-1, 1536)
    mean = flatten.mean(0)
    std = np.maximum(flatten.std(0), 1e-5)
    normalized = ((np.asarray(all_features, dtype=np.float32) - mean) / std).astype(np.float32)
    np.savez(OUT / 'TRAIN-SCALER.npz', mean=mean, std=std)
    np.save(OUT / 'NORMALIZED-CASE-RENDERING-FEATURES.npy', normalized)

    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available(), 'fixed readout training requires CUDA'
    torch.manual_seed(SEED)
    initial_model = EvidenceHead()
    initial = copy.deepcopy(initial_model.state_dict())
    initial_hash = state_hash(initial)
    ub09_fit = read(UB09 / 'FIT-SPEC-v02.json')
    assert initial_hash == ub09_fit['initial_head_state_sha256'], ('head init differs from FF-UB-09', initial_hash)
    assert sum(p.numel() for p in initial_model.parameters()) == 98563

    torch.manual_seed(SEED)
    model = EvidenceHead().to('cuda')
    model.load_state_dict(copy.deepcopy(initial), strict=True)
    optimizer = torch.optim.AdamW(model.parameters(), lr=0.001, weight_decay=0.01)
    order_rng = torch.Generator().manual_seed(SEED)
    train_x = torch.as_tensor(normalized, dtype=torch.float32, device='cuda')
    train_y = torch.as_tensor(labels, dtype=torch.long, device='cuda')
    row_positions = torch.arange(len(labels), dtype=torch.long, device='cuda')
    curve = []
    started = time.perf_counter()
    updates = 0
    presentations = 0
    for epoch in range(EPOCHS):
        model.train()
        choices = schedule[epoch, case_schedule_index].astype(np.int64)
        choices_t = torch.as_tensor(choices, dtype=torch.long, device='cuda')
        sampled = train_x[row_positions, choices_t]
        order = torch.randperm(len(labels), generator=order_rng)
        losses = []
        for ids in order.split(128):
            optimizer.zero_grad(set_to_none=True)
            logits = model(sampled[ids])
            loss = nn.functional.cross_entropy(logits, train_y[ids])
            loss.backward()
            optimizer.step()
            losses.append(float(loss.detach()))
            updates += 1
            presentations += len(ids)
        if epoch % 25 == 0 or epoch == EPOCHS - 1:
            model.eval()
            with torch.inference_mode():
                all_view_acc = []
                view_acc = []
                for view in range(4):
                    prediction = model(train_x[:, view]).argmax(-1)
                    view_acc.append(float((prediction == train_y).float().mean()))
                    all_view_acc.append(prediction)
                sample_pred = model(sampled).argmax(-1)
                sampled_acc = float((sample_pred == train_y).float().mean())
                all_pred = torch.cat(all_view_acc)
                all_y = train_y.repeat(4)
                all_render_accuracy = float((all_pred == all_y).float().mean())
            point = {
                'epoch': epoch + 1, 'sampled_view_train_accuracy': sampled_acc,
                'all_four_renderings_train_accuracy': all_render_accuracy,
                'train_accuracy_by_rendering': view_acc,
                'mean_batch_loss': sum(losses) / len(losses),
                'name_view_draw_counts': np.bincount(choices, minlength=4).tolist(),
            }
            curve.append(point)
            print('FIT', point, flush=True)
    assert updates == 900 and presentations == 100800
    model.cpu()
    torch.save({'state': model.state_dict(), 'identity': 'FF-UB-10-CANDIDATE',
                'seed': SEED, 'epochs': EPOCHS,
                'architecture': '1536 -> 64 GELU dropout0.1 -> 3'}, OUT / 'candidate-head.pt')
    write(OUT / 'FIT-RECEIPT.json', {
        'identity': 'FF-UB-10', 'status': 'ONE_FIXED_CANDIDATE_HEAD_TRAINED',
        'fit_source_sha256': sha(HERE / 'fit.py'),
        'parent_ub09_candidate_source_head_sha256': sha(UB09 / 'candidate-head-v02.pt'),
        'architecture': '1536 -> 64 GELU dropout0.1 -> 3',
        'parameters': sum(p.numel() for p in initial_model.parameters()),
        'initial_state_sha256': initial_hash,
        'matches_ub09_initial_state': True,
        'training_rows': len(labels), 'training_families': len(family_index),
        'renderings_per_case': 4, 'name_views': ['original_names', 'rename_1', 'rename_2', 'rename_3'],
        'scaler_fit': 'all four fixed TRAIN renderings equally weighted; TRAIN only; std floor 1e-5',
        'optimizer': 'AdamW lr=0.001 weight_decay=0.01 batch_size=128',
        'epochs': EPOCHS, 'optimizer_updates': updates, 'row_presentations': presentations,
        'sampled_rendering_per_family_per_epoch': True,
        'original_and_public_contrast_rows_share_family_rendering_each_epoch': True,
        'training_rng': 'sampler uses independent NumPy RNG; torch initialization/order/dropout seed matches FF-UB-09',
        'fixed_final_epoch_no_dev_selection': True,
        'seed': SEED, 'sampler_seed': SAMPLER_SEED,
        'name_view_schedule_sha256': sha(OUT / 'SAMPLING-SCHEDULE.npy'),
        'head_sha256': sha(OUT / 'candidate-head.pt'),
        'training_curve': curve,
        'seconds': time.perf_counter() - started,
        'new_worlds_generated': False, 'backbone_adaptation': False,
        'protected_evaluation_opened': False,
    })
    print('FIT_COMPLETE', {'updates': updates, 'presentations': presentations,
                           'seconds': round(time.perf_counter() - started, 3)}, flush=True)


if __name__ == '__main__':
    main()
