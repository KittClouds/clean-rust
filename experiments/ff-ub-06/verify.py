import time

import numpy as np
import torch

from common import *
from prepare import question_parse_roundtrip
from semantics import observable_clause, parse_status, target_for


def replay_score(model, features, scaler):
    mean, std = scaler['mean'], scaler['std']
    normalized = (features - mean) / std
    output = []
    with torch.inference_mode():
        for start in range(0, len(normalized), 256):
            batch = torch.as_tensor(normalized[start:start + 256], device='cuda')
            output.append(model(batch).softmax(-1).cpu().numpy())
    return np.concatenate(output)


def main():
    start = time.perf_counter()
    verified = verify_inputs()
    print('PARENTS_AND_MODEL_HASHES_PASS', flush=True)
    cases = list(rows(OUT / 'CASES.jsonl'))
    pairing = read(OUT / 'PAIRING.json')
    case_index = {(row['condition'], row['family_id']): row for row in cases}
    assert len(cases) == 1836 and len(pairing) == 306 and len(case_index) == 1836
    public, observation_audit = public_observations(verified['receipt'], verified['dev_manifest'])
    english = frozen('english', BASE)
    source_dev = list(rows(BASE / 'DEV.jsonl'))
    source_by_id = {row['case_id']: row for row in source_dev}
    semantic_checks = 0
    for pair in pairing:
        base = source_by_id[pair['source_case_ids']['base']]
        negated = source_by_id[pair['source_case_ids']['negated']]
        obs = public[base['root_id']]['observation']
        p_label = parse_status(observable_clause(base['query'], False, obs))
        assert p_label == pair['p_label']
        assert parse_status(observable_clause(base['query'], base['negative'], obs)) == base['label']
        assert parse_status(observable_clause(negated['query'], negated['negative'], obs)) == negated['label']
        assert base['observation_text'] == negated['observation_text']
        for condition in CONDITIONS:
            case = case_index[(condition, base['family_id'])]
            assert case['root_id'] == base['root_id'] and case['query'] == base['query']
            assert case['observation_text'] == base['observation_text']
            assert case['text'] == 'Observation: ' + base['observation_text'] + '\nQuestion: ' + case['question']
            assert question_parse_roundtrip(case['question'], base, english) == condition
            expected_label = target_for(p_label, condition)
            assert case['target_label'] == expected_label
            assert parse_status(observable_clause(base['query'], False, obs)) == p_label
            semantic_checks += 1
        assert [case_index[(name, base['family_id'])]['target_label'] for name in ('E_P_TRUE', 'E_P_FALSE')] == [p_label, target_for(p_label, 'E_P_FALSE')]
        if p_label == 2:
            assert all(case_index[(name, base['family_id'])]['target_label'] == 2 for name in CONDITIONS)
    print('PUBLIC_LABELS_AND_QUESTION_ROUNDTRIPS_PASS', semantic_checks, flush=True)

    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    features = np.load(OUT / 'features.npy')
    feature_index = read(OUT / 'FEATURES-INDEX.json')
    assert features.shape == (6, 306, 768) and len(feature_index) == 1836
    by_cell_family = {(item['condition'], item['family_id']): i for i, item in enumerate(feature_index)}
    new_samples = []
    sample_details = {}
    for condition in CONDITIONS:
        indices = [i for i in range(306)
                   if feature_index[CONDITIONS.index(condition) * 306 + i]['feature_source'] == 'new frozen UB02 question-span inference']
        if indices:
            selected = sorted(set((indices[0], indices[len(indices) // 2], indices[-1])))
            sample_details[condition] = len(selected)
            for i in selected:
                case = case_index[(condition, pairing[i]['family_id'])]
                new_samples.append((CONDITIONS.index(condition), i, case))
    assert len(new_samples) == sum(sample_details.values()) and new_samples
    extractor = frozen('extract', BASE)
    tok, encoder, loading = extractor.load_model()
    lengths = [len(tok(case['text'], add_special_tokens=True, truncation=False)['input_ids'])
               for _, _, case in new_samples]
    assert max(lengths) <= 2048
    order = sorted(range(len(new_samples)), key=lengths.__getitem__)
    pooling = frozen('pooling', UB02)
    sample_max_delta = 0.0
    for start_i in range(0, len(order), 4):
        ids = order[start_i:start_i + 4]
        batch = [new_samples[j][2] for j in ids]
        vectors, _, _, _ = pooling.encode(tok, encoder, batch)
        for j, sample_i in enumerate(ids):
            ci, pi, _ = new_samples[sample_i]
            vector = np.asarray(vectors[j], dtype=np.float32)
            delta = float(np.max(np.abs(vector - features[ci, pi])))
            assert np.allclose(vector, features[ci, pi], atol=1e-4, rtol=1e-4), (ci, pi, delta)
            sample_max_delta = max(sample_max_delta, delta)
    assert sample_max_delta <= 1e-4, sample_max_delta
    del encoder
    torch.cuda.empty_cache()
    print('SAMPLE_REEXTRACTION_PASS', sample_details, 'max_delta', sample_max_delta, flush=True)

    fit = frozen('fit', BASE)
    primary = fit.Head().to('cuda')
    secondary = fit.Head().to('cuda')
    primary_payload = torch.load(UB02 / 'tiny-head.pt', map_location='cuda', weights_only=True)
    secondary_payload = torch.load(UB04 / 'tiny-head.pt', map_location='cuda', weights_only=True)
    primary.load_state_dict(primary_payload['state'], strict=True)
    secondary.load_state_dict(secondary_payload['state'], strict=True)
    primary.eval(); secondary.eval()
    primary_scaler = np.load(UB02 / 'TRAIN-SCALER.npz')
    secondary_scaler = np.load(UB04 / 'TRAIN-SCALER.npz')
    stored = {'UB02': np.load(OUT / 'UB02-probabilities.npy'), 'UB04': np.load(OUT / 'UB04-probabilities.npy')}
    assert all(x.shape == (6, 306, 3) for x in stored.values())
    replayed = {'UB02': np.empty_like(stored['UB02']), 'UB04': np.empty_like(stored['UB04'])}
    max_deltas = {}
    for condition_i in range(6):
        replayed['UB02'][condition_i] = replay_score(primary, features[condition_i], primary_scaler)
        replayed['UB04'][condition_i] = replay_score(secondary, features[condition_i], secondary_scaler)
    for head in stored:
        delta = float(np.max(np.abs(stored[head] - replayed[head])))
        assert delta <= 1e-6, (head, delta)
        assert np.array_equal(stored[head].argmax(2), replayed[head].argmax(2)), head
        max_deltas[head] = delta

    saved_metrics = read(OUT / 'METRICS.json')
    metric_checks = 0
    probabilities = stored
    pred_manifest = list(rows(OUT / 'PREDICTIONS.jsonl'))
    pred_by_key = {(x['head'], x['condition'], x['family_id']): x for x in pred_manifest}
    assert len(pred_manifest) == 3672 and len(pred_by_key) == 3672
    pair_position = {item['family_id']: i for i, item in enumerate(pairing)}
    for head in stored:
        for ci, condition in enumerate(CONDITIONS):
            y = np.asarray([case_index[(condition, item['family_id'])]['target_label'] for item in pairing], dtype=np.int64)
            p = replayed[head][ci]
            pred = p.argmax(1)
            conf = p.max(1)
            report = fit.metrics(y, pred)
            saved = saved_metrics['heads'][head][condition]
            assert report['confusion'] == saved['confusion']
            assert abs(report['accuracy'] - saved['accuracy']) < 1e-12
            assert abs(report['recall'][0] - saved['TRUE_recall']) < 1e-12
            correct = pred == y
            checks = (
                ('mean_confidence_correct', float(conf[correct].mean()) if correct.any() else None),
                ('mean_confidence_incorrect', float(conf[~correct].mean()) if (~correct).any() else None),
                ('mean_probability_assigned_to_target', float(p[np.arange(len(y)), y].mean())),
            )
            for name, value in checks:
                target = saved[name]
                assert value is None and target is None or (value is not None and abs(value - target) < 1e-7), (head, condition, name, value, target)
                metric_checks += 1
            for i, item in enumerate(pairing):
                entry = pred_by_key[(head, condition, item['family_id'])]
                assert entry['target_label'] == int(y[i]) and entry['prediction'] == int(pred[i])
                assert abs(entry['confidence'] - float(conf[i])) < 1e-7
    print('FRESH_SCORE_AND_METRICS_REPLAY_PASS', max_deltas, 'metric_checks', metric_checks, flush=True)

    parent_manifest_hashes = {str(root): sha(root / 'RUN-MANIFEST.json')
                              for root in (BASE, UB02, UB04, UB05)}
    write(OUT / 'REPLAY.json', {
        'identity': 'FF-UB-06', 'status': 'PASS', 'fresh_process': True,
        'parent_packages_and_model_hashes_verified': True,
        'parent_run_manifest_sha256': parent_manifest_hashes,
        'public_observation_replay': observation_audit,
        'semantic_rows_rechecked': semantic_checks,
        'all_six_three_valued_compositions_verified': True,
        'sample_reextraction_count': len(new_samples),
        'sample_reextraction_by_condition': sample_details,
        'sample_reextraction_max_abs_feature_delta': sample_max_delta,
        'sample_reextraction_tolerance': {'atol': 1e-4, 'rtol': 1e-4,
                                          'precedent': 'FF-UB-05 verified question-span pooling replay'},
        'full_score_probability_max_abs_deltas': max_deltas,
        'full_score_argmax_exact': True,
        'metric_values_rechecked': metric_checks,
        'prediction_rows_rechecked': len(pred_manifest),
        'protected_evaluation_opened': False, 'training_or_calibration': False,
        'seconds': time.perf_counter() - start,
        'frozen_loader_missing_keys': sorted(loading.get('missing_keys', [])),
        'frozen_loader_mismatched_keys': sorted(loading.get('mismatched_keys', [])),
    })
    del primary, secondary
    torch.cuda.empty_cache()
    print('REPLAY_PASS', flush=True)


if __name__ == '__main__':
    main()
