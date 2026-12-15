"""Inference ABI only. No optimizer, fitting or parameter updates exist here."""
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


ARTIFACTS = {
    'UB09': (UB09, 'candidate-head-v02.pt', 'candidate-TRAIN-SCALER-v02.npz'),
    'UB11': (UB11, 'candidate-head.pt', 'TRAIN-SCALER.npz'),
    'UB12': (UB12, 'candidate-head.pt', 'TRAIN-SCALER.npz'),
}


def infer(arm, cases, features):
    root, head_name, scaler_name = ARTIFACTS[arm]
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    model = EvidenceHead().to('cuda')
    model.load_state_dict(torch.load(root / head_name, map_location='cpu', weights_only=True)['state'], strict=True)
    model.eval()
    for p in model.parameters():
        p.requires_grad_(False)
    assert sum(p.numel() for p in model.parameters()) == 98563
    scaler = np.load(root / scaler_name)
    unique_ids = list(dict.fromkeys(r['unique_index'] for r in cases))
    positions = {uid: i for i, uid in enumerate(unique_ids)}
    x = (features[unique_ids] - scaler['mean']) / scaler['std']
    result = []
    with torch.inference_mode():
        for start in range(0, len(x), 64):
            result.append(model(torch.as_tensor(x[start:start+64], device='cuda')).softmax(-1).cpu().numpy())
    unique_probs = np.concatenate(result).astype(np.float32)
    positive = unique_probs[[positions[r['unique_index']] for r in cases]]
    compiler = frozen('compiler', UB07)
    final = np.array([compiler.apply_operator(positive[i], r['operator_id']) for i, r in enumerate(cases)])
    return positive, final.astype(np.float32)
