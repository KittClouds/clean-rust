import time

import numpy as np
import torch

from analyze import contrast_values
from common import *


def check_composition(dev, pairing, cases):
    by_id = {row['case_id']: row for row in dev}
    assert len(by_id) == len(dev)
    for i, pair in enumerate(pairing):
        base = by_id[pair['source_case_ids']['base']]
        para = by_id[pair['source_case_ids']['paraphrase']]
        assert base['root_id'] == para['root_id'] == pair['root_id']
        for field in SEMANTIC_FIELDS:
            assert base[field] == para[field]
        halves = {'base': base, 'paraphrase': para}
        for cell_i, cell in enumerate(CELLS):
            row = cases[cell_i * 306 + i]
            obs_name, question_name = CELL_HALVES[cell]
            obs_source, question_source = halves[obs_name], halves[question_name]
            assert row['observation_text'] == obs_source['observation_text']
            assert row['question'] == question_source['question']
            assert row['text'] == 'Observation: ' + row['observation_text'] + '\nQuestion: ' + row['question']
            assert row['observation_source_case_id'] == obs_source['case_id']
            assert row['question_source_case_id'] == question_source['case_id']
            assert row['observation_source_row_sha256'] == canonical_sha(obs_source)
            assert row['question_source_row_sha256'] == canonical_sha(question_source)
            assert row['observation_sha256'] == bytes_sha(obs_source['observation_text'].encode('utf-8'))
            assert row['question_sha256'] == bytes_sha(question_source['question'].encode('utf-8'))


def direct_head_score(root, head_class, features, scaler):
    model = head_class().to('cuda')
    payload = torch.load(root / 'tiny-head.pt', map_location='cuda', weights_only=True)
    model.load_state_dict(payload['state'], strict=True)
    model.eval()
    mean, std = scaler['mean'], scaler['std']
    normalized = (features - mean) / std
    outputs = []
    with torch.inference_mode():
        for cell in normalized:
            batches = []
            for i in range(0, len(cell), 256):
                batches.append(model(torch.as_tensor(cell[i:i + 256], device='cuda')).softmax(-1).cpu().numpy())
            outputs.append(np.concatenate(batches))
    return np.stack(outputs)


def main():
    verify_inputs()
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    started = time.perf_counter()
    dev = list(rows(BASE / 'DEV.jsonl'))
    pairing = read(OUT / 'PAIRING.json')
    cases = list(rows(OUT / 'CASES.jsonl'))
    assert len(pairing) == 306 and len(cases) == 1224
    check_composition(dev, pairing, cases)
    features = np.load(OUT / 'features.npy')
    index = read(OUT / 'FEATURES-INDEX.json')
    assert features.shape == (4, 306, 768) and len(index) == 1224
    cached = np.load(UB02 / 'features.npy', mmap_mode='r')
    assert np.array_equal(np.load(UB04 / 'DEV-features.npy', mmap_mode='r'), cached[1008:])
    for unit_i, pair in enumerate(pairing):
        for cell_i, variant in ((0, 'base'), (3, 'paraphrase')):
            idx = 1008 + pair['source_dev_indices'][variant]
            assert np.array_equal(features[cell_i, unit_i], cached[idx])
    for i, item in enumerate(index):
        case = cases[i]
        assert item['cell'] == case['variant'] and item['case_id'] == case['case_id']
        assert item['family_id'] == case['family_id'] and item['text_sha256'] == bytes_sha(case['text'].encode('utf-8'))
        assert item['observation_source_row_sha256'] == case['observation_source_row_sha256']
        assert item['question_source_row_sha256'] == case['question_source_row_sha256']

    source_snapshot = read(OUT / 'SOURCE-SNAPSHOT.json')['files']
    assert source_snapshot
    for name, entry in source_snapshot.items():
        assert sha(HERE / name) == entry['workspace_sha256']
        assert sha(OUT / 'source' / name) == entry['snapshot_sha256'] == entry['workspace_sha256']
    revision_snapshot = read(OUT / 'SOURCE-SNAPSHOT-v02.json')['files']
    for name, entry in revision_snapshot.items():
        assert sha(HERE / name) == entry['workspace_sha256']
        assert sha(OUT / 'source' / 'revision-2' / name) == entry['snapshot_sha256'] == entry['workspace_sha256']

    extractor = frozen('extract', BASE)
    tok, encoder, loading = extractor.load_model()
    pooling = frozen('pooling', UB02)
    sample_checks = []
    positions = np.linspace(0, 305, 8, dtype=np.int64).tolist()
    for cell_i, cell in ((1, 'OP'), (2, 'PO')):
        for offset in range(0, len(positions), 4):
            selected = positions[offset:offset + 4]
            batch = [cases[cell_i * 306 + i] for i in selected]
            vectors, _, _, _ = pooling.encode(tok, encoder, batch)
            for j, pair_idx in enumerate(selected):
                delta = float(np.max(np.abs(vectors[j] - features[cell_i, pair_idx])))
                assert np.allclose(vectors[j], features[cell_i, pair_idx], atol=1e-4, rtol=1e-4), (cell, pair_idx, delta)
                sample_checks.append({'cell': cell, 'case_id': batch[j]['case_id'], 'max_abs_feature_delta': delta})
    del encoder
    torch.cuda.empty_cache()

    fit = frozen('fit', BASE)
    primary = direct_head_score(UB02, fit.Head, features, np.load(UB02 / 'TRAIN-SCALER.npz'))
    secondary = direct_head_score(UB04, fit.Head, features, np.load(UB04 / 'TRAIN-SCALER.npz'))
    saved_primary = np.load(OUT / 'UB02-probabilities.npy')
    saved_secondary = np.load(OUT / 'UB04-probabilities.npy')
    delta_primary = float(np.max(np.abs(primary - saved_primary)))
    delta_secondary = float(np.max(np.abs(secondary - saved_secondary)))
    assert np.allclose(primary, saved_primary, atol=1e-6, rtol=1e-6), delta_primary
    assert np.allclose(secondary, saved_secondary, atol=1e-6, rtol=1e-6), delta_secondary
    assert np.array_equal(primary.argmax(2), saved_primary.argmax(2))
    assert np.array_equal(secondary.argmax(2), saved_secondary.argmax(2))

    labels = np.asarray([pair['label'] for pair in pairing], dtype=np.int64)
    sampled = np.random.default_rng(SEED).integers(0, len(pairing), size=(2000, len(pairing)))
    result = read(OUT / 'RESULT.json')
    metric_replay = {}
    for head_name, probs in (('UB02', primary), ('UB04', secondary)):
        predicted = probs.argmax(2)
        head_metrics = {}
        for cell_i, cell in enumerate(CELLS):
            recomputed = fit.metrics(labels, predicted[cell_i])
            assert recomputed == result['heads'][head_name]['cells'][cell]
            head_metrics[cell] = recomputed
        contrasts = contrast_values(predicted == labels[None, :], probs, sampled)
        assert contrasts == result['heads'][head_name]['accuracy_contrasts']
        metric_replay[head_name] = head_metrics

    prediction_rows = list(rows(OUT / 'PREDICTIONS.jsonl'))
    assert len(prediction_rows) == 1224
    for i, row in enumerate(prediction_rows):
        cell_i, unit_i = divmod(i, 306)
        assert row['case_id'] == cases[i]['case_id']
        for head_name, probs in (('UB02', primary), ('UB04', secondary)):
            assert row[head_name + '_prediction'] == int(probs[cell_i, unit_i].argmax())
    for root in (BASE, UB02, UB04):
        verify_parent(root)
    scoring = read(OUT / 'SCORING.json')
    assert all(v['UB02_argmax_exact'] and v['UB04_argmax_exact'] for v in scoring['ancestor_probability_reproduction'].values())
    assert not loading.get('missing_keys') and not loading.get('mismatched_keys')
    write(OUT / 'REPLAY.json', {
        'status': 'PASS',
        'fresh_process': True,
        'verification_source': 'source/revision-2/verify_v02.py',
        'exact_semantic_pairing_and_composition': True,
        'root_family_units': 306,
        'all_four_cells_metric_and_bootstrap_replay': True,
        'predictions_match': True,
        'UB02_max_probability_delta': delta_primary,
        'UB04_max_probability_delta': delta_secondary,
        'fresh_extraction_sample_checks': sample_checks,
        'sample_reextraction_count': len(sample_checks),
        'cached_OO_PP_features_match_UB02_byte_for_byte': True,
        'both_frozen_scaler_head_pairs_replayed': True,
        'ancestor_probabilities_reproduced_with_exact_argmax': True,
        'model_load_missing_keys': sorted(loading.get('missing_keys', [])),
        'model_load_mismatched_keys': sorted(loading.get('mismatched_keys', [])),
        'parent_packages_unchanged': True,
        'protected_evaluation_opened': False,
        'training_or_calibration': False,
        'seconds': time.perf_counter() - started,
    })
    print('FRESH_PROCESS_REPLAY_PASS', len(sample_checks), 'feature checks', flush=True)


if __name__ == '__main__':
    main()
