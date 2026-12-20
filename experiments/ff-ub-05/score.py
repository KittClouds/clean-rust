import time

import numpy as np
import torch

from common import *


def load_frozen_head(root, head_class, device):
    model = head_class().to(device)
    payload = torch.load(root / 'tiny-head.pt', map_location=device, weights_only=True)
    assert payload['identity'] in ('tiny-head', 'FF-UB-02', 'FF-UB-04')
    model.load_state_dict(payload['state'], strict=True)
    model.eval()
    assert sum(parameter.numel() for parameter in model.parameters()) == 49411
    return model, payload


def score(model, features, scaler):
    mean = scaler['mean']
    std = scaler['std']
    assert mean.shape == std.shape == (768,)
    normalized = (features - mean) / std
    assert np.isfinite(normalized).all()
    result = []
    with torch.inference_mode():
        for i in range(0, len(normalized), 256):
            batch = torch.as_tensor(normalized[i:i + 256], device='cuda')
            result.append(model(batch).softmax(-1).cpu().numpy())
    return np.concatenate(result)


def main():
    verify_inputs()
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    start = time.perf_counter()
    all_features = np.load(OUT / 'features.npy')
    assert all_features.shape == (4, 306, 768) and np.isfinite(all_features).all()
    feature_hash = sha(OUT / 'features.npy')
    fit = frozen('fit', BASE)
    primary, primary_payload = load_frozen_head(UB02, fit.Head, 'cuda')
    secondary, secondary_payload = load_frozen_head(UB04, fit.Head, 'cuda')
    primary_scaler = np.load(UB02 / 'TRAIN-SCALER.npz')
    secondary_scaler = np.load(UB04 / 'TRAIN-SCALER.npz')
    cached = np.load(UB02 / 'features.npy', mmap_mode='r')
    secondary_cached = np.load(UB04 / 'DEV-features.npy', mmap_mode='r')
    assert np.array_equal(secondary_cached, cached[1008:]), 'UB04 must score the same question-span features'
    pairing = read(OUT / 'PAIRING.json')
    dev_rows = list(rows(BASE / 'DEV.jsonl'))
    train_count = sum(1 for _ in rows(BASE / 'TRAIN.jsonl'))
    assert train_count == 1008
    parent_primary = np.load(UB02 / 'neural-probabilities.npy', mmap_mode='r')
    parent_secondary = np.load(UB04 / 'neural-probabilities.npy', mmap_mode='r')

    primary_prob = np.empty((4, 306, 3), dtype=np.float32)
    secondary_prob = np.empty((4, 306, 3), dtype=np.float32)
    for cell_i in range(4):
        primary_prob[cell_i] = score(primary, all_features[cell_i], primary_scaler)
        secondary_prob[cell_i] = score(secondary, all_features[cell_i], secondary_scaler)

    ancestor_checks = {}
    for cell_i, half in ((0, 'base'), (3, 'paraphrase')):
        expected_primary = []
        expected_secondary = []
        for source in pairing:
            dev_i = source['source_dev_indices'][half]
            expected_primary.append(parent_primary[train_count + dev_i])
            expected_secondary.append(parent_secondary[train_count + dev_i])
            assert dev_rows[dev_i]['case_id'] == source['source_case_ids'][half]
        expected_primary = np.asarray(expected_primary, dtype=np.float32)
        expected_secondary = np.asarray(expected_secondary, dtype=np.float32)
        primary_error = float(np.max(np.abs(primary_prob[cell_i] - expected_primary)))
        secondary_error = float(np.max(np.abs(secondary_prob[cell_i] - expected_secondary)))
        assert np.allclose(primary_prob[cell_i], expected_primary, atol=1e-6, rtol=1e-6), ('UB02 ancestor parity', half, primary_error)
        assert np.allclose(secondary_prob[cell_i], expected_secondary, atol=1e-6, rtol=1e-6), ('UB04 ancestor parity', half, secondary_error)
        ancestor_checks[half] = {
            'pairs': 306,
            'UB02_max_abs_probability_delta': primary_error,
            'UB04_max_abs_probability_delta': secondary_error,
            'UB02_argmax_exact': bool(np.array_equal(primary_prob[cell_i].argmax(1), expected_primary.argmax(1))),
            'UB04_argmax_exact': bool(np.array_equal(secondary_prob[cell_i].argmax(1), expected_secondary.argmax(1))),
        }

    save_npy(OUT / 'UB02-probabilities.npy', primary_prob)
    save_npy(OUT / 'UB04-probabilities.npy', secondary_prob)
    write(OUT / 'SCORING.json', {
        'identity': 'FF-UB-05',
        'inference_only': True,
        'backbone_revision': REVISION,
        'features_sha256': feature_hash,
        'frozen_heads': {
            'UB02': {'head_sha256': sha(UB02 / 'tiny-head.pt'), 'scaler_sha256': sha(UB02 / 'TRAIN-SCALER.npz'),
                     'scaler_fit_scope': 'original UB02 TRAIN only'},
            'UB04': {'head_sha256': sha(UB04 / 'tiny-head.pt'), 'scaler_sha256': sha(UB04 / 'TRAIN-SCALER.npz'),
                     'scaler_fit_scope': 'original UB04 augmented TRAIN only'},
        },
        'feature_contract': 'same frozen UB02 question-span representation for all cells and both heads',
        'cells': CELLS,
        'pairs_per_cell': 306,
        'ancestor_probability_reproduction': ancestor_checks,
        'seconds': time.perf_counter() - start,
        'protected_evaluation_opened': False,
        'training_or_calibration': False,
        'threshold_selection': False,
    })
    del primary, secondary
    torch.cuda.empty_cache()
    print('SCORING_COMPLETE', ancestor_checks, flush=True)


if __name__ == '__main__':
    main()
