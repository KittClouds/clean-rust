"""One unchanged UB09 head; fixed 225 epochs, no DEV checkpoint selection."""
import copy
import time

import numpy as np
import torch
from torch import nn

from common import *
from extract import check_design


class EvidenceHead(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(1536, 64), nn.GELU(), nn.Dropout(0.1), nn.Linear(64, 3))

    def forward(self, x):
        return self.net(x)


def main():
    verify_inputs(full=True)
    check_design()
    assert not (OUT / 'candidate-head.pt').exists()
    train = [x for x in rows(OUT / 'CASES.jsonl') if x['split'] == 'TRAIN']
    assert len(train) == 448
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    x = np.asarray(features[[r['unique_index'] for r in train]], dtype=np.float32)
    mean, std = x.mean(0), np.maximum(x.std(0), 1e-5)
    np.savez(OUT / 'TRAIN-SCALER.npz', mean=mean, std=std)
    labels = np.array([r['positive_label'] for r in train], dtype=np.int64)
    assert np.bincount(labels, minlength=3).tolist() == [112, 224, 112]
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.manual_seed(SEED)
    initial_model = EvidenceHead()
    initial = copy.deepcopy(initial_model.state_dict())
    digest = canonical_sha({k: bytes_sha(v.numpy().tobytes()) for k, v in initial.items()})
    assert digest == read(UB09 / 'FIT-SPEC-v02.json')['initial_head_state_sha256']
    assert sum(p.numel() for p in initial_model.parameters()) == 98563
    torch.manual_seed(SEED)
    model = EvidenceHead().to('cuda')
    model.load_state_dict(initial)
    optimizer = torch.optim.AdamW(model.parameters(), lr=0.001, weight_decay=0.01)
    order_rng = torch.Generator().manual_seed(SEED)
    x = torch.as_tensor((x - mean) / std, device='cuda')
    y = torch.as_tensor(labels, device='cuda')
    updates, presentations, curve = 0, 0, []
    started = time.perf_counter()
    for epoch in range(225):
        model.train()
        losses = []
        for ids in torch.randperm(448, generator=order_rng).split(128):
            optimizer.zero_grad(set_to_none=True)
            loss = nn.functional.cross_entropy(model(x[ids]), y[ids])
            loss.backward()
            optimizer.step()
            updates += 1
            presentations += len(ids)
            losses.append(float(loss.detach()))
        if epoch % 25 == 0 or epoch == 224:
            model.eval()
            with torch.inference_mode():
                accuracy = float((model(x).argmax(-1) == y).float().mean())
            curve.append({'epoch': epoch + 1, 'loss': sum(losses) / len(losses),
                          'train_accuracy': accuracy})
            print('FIT', curve[-1], flush=True)
    assert updates == 900 and presentations == 100800
    torch.save({'state': model.cpu().state_dict()}, OUT / 'candidate-head.pt')
    write(OUT / 'FIT-RECEIPT.json', {
        'head_sha256': sha(OUT / 'candidate-head.pt'), 'parameters': 98563,
        'initial_state_sha256': digest, 'initial_state_matches_ub09': True,
        'train_cases': 448, 'train_families': 336, 'epochs': 225,
        'optimizer_updates': updates, 'presentations': presentations,
        'optimizer': 'AdamW lr0.001 wd0.01 batch128', 'seed': SEED,
        'same_order_and_dropout_seed_as_ub09': True, 'training_curve': curve,
        'seconds': time.perf_counter() - started,
        'selection': 'fixed final epoch; no DEV checkpoint/threshold selection',
        'scaler_fit': '448 canonicalized TRAIN rows only; std floor1e-5',
        'protected_evaluation_opened': False})


if __name__ == '__main__':
    main()
