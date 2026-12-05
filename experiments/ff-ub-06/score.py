import time

import numpy as np
import torch

from common import *


def load_head(root, head_class, device):
    model = head_class().to(device)
    payload = torch.load(root / 'tiny-head.pt', map_location=device, weights_only=True)
    assert payload['identity'] in ('tiny-head', 'FF-UB-02', 'FF-UB-04')
    model.load_state_dict(payload['state'], strict=True)
    model.eval()
    assert sum(parameter.numel() for parameter in model.parameters()) == 49411
    return model, payload


def score(model, features, scaler):
    mean, std = scaler['mean'], scaler['std']
    assert mean.shape == std.shape == (768,)
    normalized = (features - mean) / std
    assert np.isfinite(normalized).all()
    output = []
    with torch.inference_mode():
        for start in range(0, len(normalized), 256):
            batch = torch.as_tensor(normalized[start:start + 256], device='cuda')
            output.append(model(batch).softmax(-1).cpu().numpy())
    return np.concatenate(output)


def compare(actual, expected, label):
    delta = float(np.max(np.abs(actual - expected)))
    assert np.allclose(actual, expected, atol=1e-6, rtol=1e-6), (label, delta)
    return {'rows': int(len(actual)), 'max_abs_probability_delta': delta,
            'argmax_exact': bool(np.array_equal(actual.argmax(1), expected.argmax(1)))}


def main():
    verify_quick_inputs()
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    start = time.perf_counter()
    features = np.load(OUT / 'features.npy')
    assert features.shape == (6, 306, 768) and np.isfinite(features).all()
    feature_hash = sha(OUT / 'features.npy')
    fit = frozen('fit', BASE)
    primary, primary_payload = load_head(UB02, fit.Head, 'cuda')
    secondary, secondary_payload = load_head(UB04, fit.Head, 'cuda')
    primary_scaler = np.load(UB02 / 'TRAIN-SCALER.npz')
    secondary_scaler = np.load(UB04 / 'TRAIN-SCALER.npz')
    cached_ub02 = np.load(UB02 / 'features.npy', mmap_mode='r')
    cached_ub04 = np.load(UB04 / 'DEV-features.npy', mmap_mode='r')
    assert np.array_equal(cached_ub04, cached_ub02[1008:])
    refs = {(x['family_id'], x['condition']): x for x in read(OUT / 'FEATURE-REFERENCES.json')}
    pairing = read(OUT / 'PAIRING.json')
    cases = list(rows(OUT / 'CASES.jsonl'))
    primary_parent = np.load(UB02 / 'neural-probabilities.npy', mmap_mode='r')
    secondary_parent = np.load(UB04 / 'neural-probabilities.npy', mmap_mode='r')
    ff05_features = np.load(UB05 / 'features.npy', mmap_mode='r')
    ff05_primary = np.load(UB05 / 'UB02-probabilities.npy', mmap_mode='r')
    ff05_secondary = np.load(UB05 / 'UB04-probabilities.npy', mmap_mode='r')
    primary_prob = np.empty((6, 306, 3), dtype=np.float32)
    secondary_prob = np.empty((6, 306, 3), dtype=np.float32)
    for ci in range(6):
        primary_prob[ci] = score(primary, features[ci], primary_scaler)
        secondary_prob[ci] = score(secondary, features[ci], secondary_scaler)

    parity = {'UB02_direct_D_P': [], 'UB02_direct_D_NOTP': [],
              'UB04_direct_D_P': [], 'UB04_direct_D_NOTP': [],
              'UB02_FFUB05_OP': [], 'UB04_FFUB05_OP': []}
    cell_index = {name: i for i, name in enumerate(CONDITIONS)}
    pair_index = {item['family_id']: i for i, item in enumerate(pairing)}
    for case in cases:
        ref = refs[(case['family_id'], case['condition'])]
        ci = cell_index[case['condition']]
        pi = pair_index[case['family_id']]
        if ref['kind'] == 'UB02_CACHE':
            idx = int(ref['index'])
            assert np.array_equal(features[ci, pi], cached_ub02[idx])
            parity[f'UB02_direct_{case["condition"]}'].append((primary_prob[ci, pi], primary_parent[idx]))
            parity[f'UB04_direct_{case["condition"]}'].append((secondary_prob[ci, pi], secondary_parent[idx]))
        elif ref['kind'] == 'FFUB05_OP_CACHE':
            idx = int(ref['index'])
            assert np.array_equal(features[ci, pi], ff05_features[1, idx])
            parity['UB02_FFUB05_OP'].append((primary_prob[ci, pi], ff05_primary[1, idx]))
            parity['UB04_FFUB05_OP'].append((secondary_prob[ci, pi], ff05_secondary[1, idx]))
    ancestor_checks = {}
    for key, pairs in parity.items():
        if not pairs:
            continue
        actual = np.asarray([row[0] for row in pairs], dtype=np.float32)
        expected = np.asarray([row[1] for row in pairs], dtype=np.float32)
        ancestor_checks[key] = compare(actual, expected, key)

    save_npy(OUT / 'UB02-probabilities.npy', primary_prob)
    save_npy(OUT / 'UB04-probabilities.npy', secondary_prob)
    write(OUT / 'SCORING.json', {
        'identity': 'FF-UB-06', 'inference_only': True, 'model_revision': REVISION,
        'feature_sha256': feature_hash, 'frozen_heads': {
            'UB02': {'head_sha256': sha(UB02 / 'tiny-head.pt'), 'scaler_sha256': sha(UB02 / 'TRAIN-SCALER.npz'),
                     'scaler_fit_scope': 'original UB02 TRAIN only', 'payload_identity': primary_payload['identity']},
            'UB04': {'head_sha256': sha(UB04 / 'tiny-head.pt'), 'scaler_sha256': sha(UB04 / 'TRAIN-SCALER.npz'),
                     'scaler_fit_scope': 'original UB04 augmented TRAIN only', 'payload_identity': secondary_payload['identity']},
        },
        'same_features_for_both_heads': True, 'conditions': CONDITIONS, 'rows_per_condition': 306,
        'ancestor_probability_reproduction': ancestor_checks,
        'seconds': time.perf_counter() - start,
        'protected_evaluation_opened': False, 'training_or_calibration': False,
        'threshold_selection': False,
    })
    del primary, secondary
    torch.cuda.empty_cache()
    print('SCORING_COMPLETE', ancestor_checks, flush=True)


if __name__ == '__main__':
    main()
