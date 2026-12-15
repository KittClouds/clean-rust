import time

import numpy as np
import torch

from common import *
from compiler import apply_operator, compile_question


def score(head, features, scaler):
    mean, std = scaler['mean'], scaler['std']
    assert mean.shape == std.shape == (768,)
    normalized = (features.astype(np.float32, copy=False) - mean) / std
    assert np.isfinite(normalized).all()
    result = []
    with torch.inference_mode():
        for start in range(0, len(normalized), 256):
            batch = torch.as_tensor(normalized[start:start + 256], device='cuda')
            result.append(head(batch).softmax(-1).cpu().numpy())
    return np.concatenate(result)


def load_head(head_class):
    head = head_class().to('cuda')
    payload = torch.load(UB02 / 'tiny-head.pt', map_location='cuda', weights_only=True)
    head.load_state_dict(payload['state'], strict=True)
    head.eval()
    assert sum(p.numel() for p in head.parameters()) == 49411
    return head, payload


def main():
    verify_inputs(full=False)
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    start = time.perf_counter()
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    cases = list(rows(OUT / 'CASES.jsonl'))
    features = np.load(OUT / 'features.npy', mmap_mode='r')
    feature_index = read(OUT / 'FEATURES-INDEX.json')
    assert len(unique) == 1530 and len(cases) == 1836
    assert features.shape == (1530, 768) and len(feature_index) == 1530
    for i, item in enumerate(unique):
        assert int(item['unique_index']) == i == int(feature_index[i]['unique_index'])
        assert item['text_sha256'] == feature_index[i]['text_sha256']
        assert bytes_sha(np.asarray(features[i], dtype=np.float32).tobytes()) == feature_index[i]['feature_sha256']
    fit = frozen('fit', BASE)
    head, payload = load_head(fit.Head)
    scaler = np.load(UB02 / 'TRAIN-SCALER.npz')
    positive = score(head, features, scaler).astype(np.float32, copy=False)
    assert positive.shape == (len(unique), 3) and np.isfinite(positive).all()
    native_parent = np.load(UB02 / 'neural-probabilities.npy', mmap_mode='r')
    parent_index = read(UB02 / 'FEATURES-INDEX.json')
    assert native_parent.shape == (2844, 3) and len(parent_index) == 2844
    native_by_case = {item['case_id']: int(i) for i, item in enumerate(parent_index)}
    assert len(native_by_case) == 2844
    compiled_prob = np.empty((len(cases), 3), dtype=np.float32)
    native_prob = np.empty_like(compiled_prob)
    for i, case in enumerate(cases):
        parsed = compile_question(case['native_question'])
        assert parsed == case['operator_trace']
        compiled_prob[i] = apply_operator(positive[int(case['unique_index'])], case['operator_id'])
        parent_i = native_by_case[case['case_id']]
        assert parent_i == 1008 + int(case['dev_index'])
        native_prob[i] = native_parent[parent_i]
    save_npy(OUT / 'positive-probabilities.npy', positive)
    save_npy(OUT / 'COMPILED-probabilities.npy', compiled_prob)
    save_npy(OUT / 'NATIVE-probabilities.npy', native_prob)

    # Independent mechanical audit against existing FF-UB-06 rows; use D_P's
    # saved feature/probability and transform probabilities by the compiled operator.
    ff06_cases = list(rows(UB06 / 'CASES.jsonl'))
    ff06_pairing = read(UB06 / 'PAIRING.json')
    ff06_prob = np.load(UB06 / 'UB02-probabilities.npy', mmap_mode='r')
    ff06_features = np.load(UB06 / 'features.npy', mmap_mode='r')
    conditions = ('D_P', 'D_NOTP', 'E_P_TRUE', 'E_P_FALSE', 'E_NOTP_TRUE', 'E_NOTP_FALSE')
    ci = {condition: i for i, condition in enumerate(conditions)}
    pi = {item['family_id']: i for i, item in enumerate(ff06_pairing)}
    by_key = {(r['condition'], r['family_id']): r for r in ff06_cases}
    assert len(by_key) == 1836 and len(pi) == 306
    audit_cases, audit_metrics = [], {}
    fit_metrics = fit.metrics
    audit_probabilities = np.empty((6, 306, 3), dtype=np.float32)
    for condition in conditions:
        y, pred = [], []
        for family, pos in pi.items():
            row = by_key[(condition, family)]
            trace = compile_question(row['question'])
            d_p = by_key[('D_P', family)]
            assert trace['canonical_question'] == d_p['question']
            assert row['observation_text'] == d_p['observation_text']
            source_probability = np.asarray(ff06_prob[0, pos], dtype=np.float32)
            result_probability = np.asarray(apply_operator(source_probability, trace['operator_id']), dtype=np.float32)
            audit_probabilities[ci[condition], pos] = result_probability
            target = int(row['target_label'])
            prediction = int(result_probability.argmax())
            y.append(target); pred.append(prediction)
            audit_cases.append({'condition': condition, 'family_id': family, 'root_id': row['root_id'],
                                'operator_id': trace['operator_id'], 'target_label': target,
                                'prediction': prediction, 'probabilities': [float(x) for x in result_probability],
                                'positive_source_probability': [float(x) for x in source_probability],
                                'positive_source_feature_sha256': bytes_sha(np.asarray(ff06_features[0, pos], dtype=np.float32).tobytes())})
        audit_metrics[condition] = fit_metrics(np.asarray(y), np.asarray(pred))
    save_npy(OUT / 'FF06-COMPILED-probabilities.npy', audit_probabilities)
    jsonl(OUT / 'FF06-COMPILED-AUDIT.jsonl', audit_cases)
    write(OUT / 'FF06-COMPILED-METRICS.json', {
        'identity': 'FF-UB-07', 'audit_source': 'FF-UB-06 existing six condition DEV rows',
        'rows': len(audit_cases), 'families': 306,
        'mechanical_compiler_replay_only': True,
        'native_D_NOTP_equivalence_claimed': False,
        'metrics': audit_metrics,
    })

    # Verify exact-cache rescoring recreates the parent UB02 probabilities.
    cache_checks = {}
    for item in unique:
        if item['feature_source'] != 'UB02_CACHE':
            continue
        idx = int(item['unique_index'])
        for parent_i in item['source_cache_indices']:
            delta = float(np.max(np.abs(positive[idx] - native_parent[int(parent_i)])))
            assert np.allclose(positive[idx], native_parent[int(parent_i)], atol=1e-6, rtol=1e-6), (item['text_sha256'], delta)
            cache_checks[str(parent_i)] = delta
    write(OUT / 'SCORING.json', {
        'identity': 'FF-UB-07', 'inference_only': True, 'model_revision': REVISION,
        'scorer': 'frozen UB02 TRAIN scaler and tiny head',
        'head_sha256': sha(UB02 / 'tiny-head.pt'), 'scaler_sha256': sha(UB02 / 'TRAIN-SCALER.npz'),
        'head_payload_identity': payload.get('identity'), 'same_positive_feature_scores_all_views': True,
        'exact_cache_probability_reproduction_rows': len(cache_checks),
        'exact_cache_probability_max_abs_delta': max(cache_checks.values(), default=0.0),
        'positive_probability_sha256': sha(OUT / 'positive-probabilities.npy'),
        'compiled_probability_sha256': sha(OUT / 'COMPILED-probabilities.npy'),
        'native_probability_sha256': sha(OUT / 'NATIVE-probabilities.npy'),
        'FF06_automated_logic_replay_rows': len(audit_cases),
        'FF06_replay_metrics_sha256': sha(OUT / 'FF06-COMPILED-METRICS.json'),
        'seconds': time.perf_counter() - start,
        'training_or_calibration': False, 'threshold_selection': False,
        'protected_evaluation_opened': False,
    })
    del head
    torch.cuda.empty_cache()
    print('SCORING_COMPLETE', len(cases), 'DEV rows; exact cache rows', len(cache_checks), flush=True)


if __name__ == '__main__':
    main()
