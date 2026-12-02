"""Two fixed-budget matched TRAIN-only contextual readout fits."""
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


EPOCHS = 225


def fit_one(arm, features, labels, init_state):
    torch.manual_seed(SEED)
    model = EvidenceHead().to('cuda')
    model.load_state_dict(copy.deepcopy(init_state), strict=True)
    x_train = torch.as_tensor(features, dtype=torch.float32, device='cuda')
    y_train = torch.as_tensor(labels, dtype=torch.long, device='cuda')
    optimizer = torch.optim.AdamW(model.parameters(), lr=0.001, weight_decay=0.01)
    order_rng = torch.Generator().manual_seed(SEED)
    curve = []
    started = time.perf_counter()
    steps = 0
    for epoch in range(EPOCHS):
        model.train()
        order = torch.randperm(len(labels), generator=order_rng)
        losses = []
        for ids in order.split(128):
            optimizer.zero_grad(set_to_none=True)
            logits = model(x_train[ids])
            loss = nn.functional.cross_entropy(logits, y_train[ids])
            loss.backward()
            optimizer.step()
            losses.append(float(loss.detach()))
            steps += 1
        if epoch % 25 == 0 or epoch == EPOCHS - 1:
            model.eval()
            with torch.inference_mode():
                accuracy = float((model(x_train).argmax(-1) == y_train).float().mean())
            curve.append({'epoch': epoch + 1, 'TRAIN_loss': sum(losses) / len(losses),
                          'TRAIN_accuracy': accuracy})
            print(arm, curve[-1], flush=True)
    model.cpu()
    torch.save({'state': model.state_dict(), 'identity': arm, 'seed': SEED,
                'epochs': EPOCHS, 'architecture': '1536 -> 64 GELU dropout0.1 -> 3'},
               OUT / f'{arm.lower()}-head-v02.pt')
    return {
        'curve': curve, 'seconds': time.perf_counter() - started,
        'optimizer_updates': steps, 'row_presentations': len(labels) * EPOCHS,
        'parameters': sum(p.numel() for p in model.parameters()),
    }


def main():
    verify_inputs(full=True)
    freeze = read(OUT / 'DESIGN-FREEZE-v02.json')
    assert freeze['status'] == 'DESIGN_V02_FROZEN_BEFORE_ENCODER_OR_HEAD_SCORING'
    head_freeze = read(OUT / 'HEAD-FIT-FREEZE-v02.json')
    assert head_freeze['status'] == 'MATCHED_HEAD_FIT_BOUND_BEFORE_TRAINING'
    assert head_freeze['fit_source_sha256'] == sha(HERE / 'fit.py')
    assert not (OUT / 'FIT-SPEC-v02.json').exists(), 'fit identity already exists; preserve and version repairs'
    cases = list(rows(OUT / 'CASES-v02.jsonl'))
    train_cases = [x for x in cases if x['split'] == 'TRAIN']
    assert len(train_cases) == 448 and len({x['family_id'] for x in train_cases}) == 336
    assert all(x['predicate'] == 'HOLDS' for x in train_cases)
    labels = np.asarray([int(x['positive_label']) for x in train_cases], dtype=np.int64)
    assert np.bincount(labels, minlength=3).tolist() == [112, 224, 112]

    feature_files = {arm: np.load(OUT / f'{arm.lower()}-features-v02.npy', mmap_mode='r') for arm in ARMS}
    arm_inputs = {}
    for arm, key in (('CANDIDATE', 'candidate'), ('WIDTH_CONTROL', 'width_control')):
        rows_f = np.asarray(feature_files[arm][:len(train_cases)], dtype=np.float32)
        mu = rows_f.mean(0)
        std = np.maximum(rows_f.std(0), 1e-5)
        normalized = (rows_f - mu) / std
        np.savez(OUT / f'{arm.lower()}-TRAIN-SCALER-v02.npz', mean=mu, std=std)
        arm_inputs[arm] = normalized

    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available(), 'fixed readout fitting requires CUDA'
    torch.manual_seed(SEED)
    initial = EvidenceHead()
    init_state = copy.deepcopy(initial.state_dict())
    parameter_count = sum(p.numel() for p in initial.parameters())
    assert parameter_count == 98563
    # Independently instantiated initial heads must start from exactly the same state.
    replay = EvidenceHead()
    replay.load_state_dict(copy.deepcopy(init_state), strict=True)
    assert all(torch.equal(init_state[k], replay.state_dict()[k]) for k in init_state)
    fit_records = {}
    for arm in ARMS:
        fit_records[arm] = fit_one(arm, arm_inputs[arm], labels, init_state)
    write(OUT / 'FIT-SPEC-v02.json', {
        'identity': 'FF-UB-09', 'status': 'BOTH_MATCHED_HEADS_FIT_FIXED_EPOCHS',
        'fit_source_sha256': sha(HERE / 'fit.py'),
        'head_fit_freeze_sha256': sha(OUT / 'HEAD-FIT-FREEZE-v02.json'),
        'architecture': '1536 -> 64 GELU dropout0.1 -> 3',
        'parameters_each': parameter_count,
        'arms': list(ARMS), 'training_only_split': True, 'training_rows': len(train_cases),
        'positive_label_support': np.bincount(labels, minlength=3).tolist(),
        'label_transform': 'question compiler operator applied to natural target to get positive proposition target; NOT swaps TRUE/FALSE and keeps UNKNOWN',
        'optimizer': 'AdamW lr=0.001 weight_decay=0.01 batch_size=128',
        'epochs': EPOCHS, 'optimizer_updates_per_arm': 900,
        'row_presentations_per_arm': len(train_cases) * EPOCHS,
        'scaler': 'separately fit per arm on TRAIN only; mean and std, std floor 1e-5',
        'seed': SEED, 'initial_head_state_sha256': canonical_sha({
            k: bytes_sha(v.detach().cpu().numpy().tobytes()) for k, v in init_state.items()}),
        'initial_states_identical': True, 'same_batch_order': True,
        'same_dropout_rng_seed': True, 'same_optimizer_and_budget': True,
        'selection': 'fixed final epoch; no DEV metrics, checkpoints, threshold selection, or early stopping',
        'per_arm_fit': fit_records,
        'training_amendment': '112 deterministic public-clause alternate-holder FALSE questions augment the 336 original HOLDS TRAIN cases; all rows reuse the same 336 existing families and observations. The 336-row design was superseded before fit.',
        'historical_UB02_recipe_note': 'UB02 used 300 epochs over 1008 rows (2400 updates); FF-UB-09 uses 225 epochs over 448 rows (900 updates, 100800 row presentations), preserving both the original 900-update budget and 100800 row presentations while adding the fixed holder contrasts.',
        'new_worlds_generated': False, 'backbone_adaptation': False,
        'protected_evaluation_opened': False,
    })
    print('FIT_COMPLETE', {k: v['optimizer_updates'] for k, v in fit_records.items()}, flush=True)


if __name__ == '__main__':
    main()
