"""Frozen feature extraction and two matched fixed-budget production-head fits."""
import copy
import sys
import time

import numpy as np
import torch
from torch import nn

from common import *


class EvidenceHead(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(1536, 64), nn.GELU(), nn.Dropout(.1), nn.Linear(64, 3))

    def forward(self, x):
        return self.net(x)


def configure():
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False


def extract():
    check_freeze()
    assert not (OUT / 'FEATURES.npy').exists()
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    features, receipt = frozen('extract', UB12).encode(unique)
    assert features.shape == (len(unique), 1536) and np.isfinite(features).all()
    save_npy(OUT / 'FEATURES.npy', features)
    receipt.update({'features_sha256': sha(OUT / 'FEATURES.npy'),
                    'kernel_sha256': sha(UB12 / 'source/extract.py'),
                    'protected_evaluation_opened': False})
    write(OUT / 'EXTRACTION.json', receipt)
    print('EXTRACTED', features.shape, receipt['seconds_excluding_model_load'], flush=True)


def train_features():
    old = list(rows(OUT / 'ORIGINAL-TRAIN.jsonl'))
    new = list(rows(OUT / 'TEACHING-TRAIN.jsonl'))
    prior = np.load(UB12 / 'FEATURES.npy', mmap_mode='r')
    current = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    x = np.concatenate((prior[[r['unique_index'] for r in old]],
                        current[[r['unique_index'] for r in new]]))
    y = np.asarray([r['positive_label'] for r in old + new], dtype=np.int64)
    return x, y


def fit_one(arm, x_raw, labels, initial):
    assert not (OUT / (arm + '-head.pt')).exists()
    scaler = np.load(OUT / 'TRAIN-SCALER.npz')
    assert sha(OUT / 'TRAIN-SCALER.npz') == sha(UB12 / 'TRAIN-SCALER.npz')
    x = torch.as_tensor((x_raw - scaler['mean']) / scaler['std'], device='cuda')
    y = torch.as_tensor(labels, device='cuda')
    schedule = np.load(OUT / (arm + '-SCHEDULE.npy'))
    torch.manual_seed(SEED)
    model = EvidenceHead().to('cuda')
    model.load_state_dict(initial)
    optimizer = torch.optim.AdamW(model.parameters(), lr=.001, weight_decay=.01)
    curve, updates, exposures = [], 0, 0
    torch.cuda.reset_peak_memory_stats()
    torch.cuda.synchronize()
    started = time.perf_counter()
    for epoch, order in enumerate(schedule):
        model.train()
        loss_sum = 0.
        for start in range(0, 448, 128):
            ids = torch.as_tensor(order[start:start + 128].astype(np.int64), device='cuda')
            optimizer.zero_grad(set_to_none=True)
            loss = nn.functional.cross_entropy(model(x[ids]), y[ids])
            assert torch.isfinite(loss), (arm, epoch)
            loss.backward(); optimizer.step()
            loss_sum += float(loss.detach()) * len(ids)
            updates += 1; exposures += len(ids)
        if epoch % 25 == 0 or epoch == 224:
            model.eval()
            with torch.inference_mode():
                prediction = model(x).argmax(-1)
            entry = {'epoch': epoch + 1, 'exposure_loss': loss_sum / 448,
                'original_accuracy': float((prediction[:448] == y[:448]).float().mean()),
                'teaching_accuracy': float((prediction[448:] == y[448:]).float().mean())}
            curve.append(entry)
            print(arm, entry, flush=True)
    torch.cuda.synchronize()
    assert updates == 900 and exposures == 100800
    checkpoint = {'state': model.cpu().state_dict()}
    torch.save(checkpoint, OUT / (arm + '-head.pt'))
    parent = torch.load(UB12 / 'candidate-head.pt', weights_only=True, map_location='cpu')['state']
    parameter_delta = max(float((checkpoint['state'][k] - parent[k]).abs().max()) for k in parent)
    histogram = np.bincount(labels[schedule.ravel()], minlength=3).tolist()
    write(OUT / (arm + '-FIT.json'), {'arm': arm, 'parameters': 98563,
        'head_sha256': sha(OUT / (arm + '-head.pt')),
        'scaler_sha256': sha(OUT / 'TRAIN-SCALER.npz'),
        'initial_state_sha256': state_digest(initial), 'seed': SEED,
        'updates': updates, 'exposures': exposures, 'epochs': 225,
        'exposure_labels_TRUE_FALSE_UNKNOWN': histogram,
        'original_exposures': int((schedule < 448).sum()),
        'new_exposures': int((schedule >= 448).sum()),
        'training_curve': curve, 'seconds': time.perf_counter() - started,
        'cuda_peak_allocated_bytes': torch.cuda.max_memory_allocated(),
        'max_parameter_abs_delta_from_UB12': parameter_delta,
        'no_eval_checkpoint_selection': True, 'protected_evaluation_opened': False})


def state_digest(state):
    return canonical_sha({k: bytes_sha(v.numpy().tobytes()) for k, v in state.items()})


def fit():
    check_freeze(); configure()
    extraction = read(OUT / 'EXTRACTION.json')
    assert sha(OUT / 'FEATURES.npy') == extraction['features_sha256']
    x, y = train_features()
    assert x.shape == (928, 1536) and np.isfinite(x).all()
    torch.manual_seed(SEED)
    initial = copy.deepcopy(EvidenceHead().state_dict())
    assert state_digest(initial) == read(UB09 / 'FIT-SPEC-v02.json')['initial_head_state_sha256']
    torch.save({'state': initial}, OUT / 'INITIAL-head.pt')
    for arm in ('CONTROL', 'TEACHING'):
        fit_one(arm, x, y, initial)
    write(OUT / 'MODEL-FREEZE.json', {
        'identity': 'FF-UB-15', 'status': 'BOTH_FINAL_HEADS_FROZEN_BEFORE_EVAL_INFERENCE',
        'artifacts': {name: sha(OUT / name) for name in ('INITIAL-head.pt', 'CONTROL-head.pt',
            'TEACHING-head.pt', 'CONTROL-FIT.json', 'TEACHING-FIT.json', 'TRAIN-SCALER.npz')},
        'initial_states_identical': True, 'same_scaler': True, 'same_updates_and_exposures': True,
        'selection': 'fixed final epoch', 'protected_evaluation_opened': False})


def infer(arm, cases, features):
    configure()
    model = EvidenceHead().to('cuda')
    path = UB12 / 'candidate-head.pt' if arm == 'UB12' else OUT / (arm + '-head.pt')
    model.load_state_dict(torch.load(path, weights_only=True, map_location='cpu')['state'])
    model.eval()
    model.requires_grad_(False)
    scale = np.load(OUT / 'TRAIN-SCALER.npz')
    ids = list(dict.fromkeys(r['unique_index'] for r in cases))
    positions = {value: i for i, value in enumerate(ids)}
    x = (np.asarray(features[ids]) - scale['mean']) / scale['std']
    output = []
    torch.cuda.synchronize(); start = time.perf_counter()
    with torch.inference_mode():
        for first in range(0, len(ids), 64):
            output.append(model(torch.as_tensor(x[first:first + 64], device='cuda')).softmax(-1).cpu().numpy())
    torch.cuda.synchronize()
    pooled = np.concatenate(output)
    positive = pooled[[positions[r['unique_index']] for r in cases]]
    compiler = frozen('compiler', UB07)
    final = np.asarray([compiler.apply_operator(positive[i], r['operator_id'])
                        for i, r in enumerate(cases)], dtype=np.float32)
    return positive, final, {'seconds': time.perf_counter() - start, 'rows': len(cases),
                            'unique_inputs': len(ids), 'batch_size': 64}


if __name__ == '__main__':
    {'extract': extract, 'fit': fit}[sys.argv[1]]()
