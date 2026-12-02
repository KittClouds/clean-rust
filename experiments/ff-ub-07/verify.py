import itertools
import time

import numpy as np
import torch

from common import *
from compiler import apply_operator, compile_question


def assert_close(a, b, tol=1e-12):
    assert abs(float(a) - float(b)) <= tol, (a, b, abs(float(a) - float(b)))


def paired(a_pred, b_pred, a_y, b_y, rng, draws=2000):
    a_pred = np.asarray(a_pred); b_pred = np.asarray(b_pred)
    a_y = np.asarray(a_y); b_y = np.asarray(b_y)
    a_ok = a_pred == a_y; b_ok = b_pred == b_y
    delta = b_ok.astype(np.float64) - a_ok.astype(np.float64)
    draws_idx = rng.integers(0, len(delta), size=(draws, len(delta)))
    ci = np.percentile(delta[draws_idx].mean(axis=1), [2.5, 97.5])
    return {'paired_units': len(delta), 'both_correct': int(np.sum(a_ok & b_ok)),
            'both_wrong': int(np.sum(~a_ok & ~b_ok)), 'a_only_correct': int(np.sum(a_ok & ~b_ok)),
            'b_only_correct': int(np.sum(~a_ok & b_ok)),
            'prediction_agreement': float(np.mean(a_pred == b_pred)),
            'accuracy_delta_b_minus_a': float(delta.mean()),
            'paired_bootstrap_95_ci': [float(ci[0]), float(ci[1])]}


def metric(y, p):
    y = np.asarray(y, dtype=np.int64); p = np.asarray(p, dtype=np.float64)
    pred = p.argmax(1); cm = np.zeros((3, 3), dtype=np.int64)
    for target, guess in zip(y, pred):
        cm[int(target), int(guess)] += 1
    recall = [float(cm[i, i] / cm[i].sum()) if cm[i].sum() else None for i in range(3)]
    correct = pred == y; conf = p.max(1)
    return {'accuracy': float(correct.mean()), 'confusion': cm.tolist(), 'recall': recall,
            'TRUE_recall': recall[0],
            'mean_confidence_correct': float(conf[correct].mean()) if correct.any() else None,
            'mean_confidence_incorrect': float(conf[~correct].mean()) if (~correct).any() else None,
            'confidence_correct_n': int(correct.sum()), 'confidence_incorrect_n': int((~correct).sum()),
            'mean_probability_assigned_to_target': float(p[np.arange(len(y)), y].mean())}


def _check_metrics(actual, expected):
    for key in ('accuracy', 'TRUE_recall', 'mean_confidence_correct', 'mean_confidence_incorrect',
                'mean_probability_assigned_to_target'):
        if actual[key] is None:
            assert expected[key] is None
        else:
            assert_close(actual[key], expected[key], 1e-12)
    assert actual['confusion'] == expected['confusion']
    assert actual['recall'] == expected['recall']
    assert actual['confidence_correct_n'] == expected['confidence_correct_n']
    assert actual['confidence_incorrect_n'] == expected['confidence_incorrect_n']


def main():
    start = time.perf_counter()
    verified = verify_inputs(full=True)
    cases = list(rows(OUT / 'CASES.jsonl'))
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    pairing = read(OUT / 'PAIRING.json')
    features = np.load(OUT / 'features.npy', mmap_mode='r')
    saved_positive = np.load(OUT / 'positive-probabilities.npy')
    saved_compiled = np.load(OUT / 'COMPILED-probabilities.npy')
    saved_native = np.load(OUT / 'NATIVE-probabilities.npy')
    native_parent = np.load(UB02 / 'neural-probabilities.npy', mmap_mode='r')
    ub02_features = np.load(UB02 / 'features.npy', mmap_mode='r')
    ub02_index = read(UB02 / 'FEATURES-INDEX.json')
    assert len(cases) == 1836 and len(unique) == 1530 and len(pairing) == 306
    assert features.shape == (1530, 768) and saved_positive.shape == (1530, 3)
    assert saved_compiled.shape == saved_native.shape == (1836, 3)
    assert np.isfinite(features).all() and np.isfinite(saved_positive).all()

    # Reconstruct exact-text cache provenance from the original training and DEV inputs.
    cache_rows = list(rows(BASE / 'TRAIN.jsonl')) + list(rows(BASE / 'DEV.jsonl'))
    base_index = read(BASE / 'FEATURES-INDEX.json')
    assert len(cache_rows) == len(base_index) == 2844
    text_to_indices = {}
    for i, row in enumerate(cache_rows):
        assert row['case_id'] == base_index[i]['case_id'] == ub02_index[i]['case_id']
        text_to_indices.setdefault(row['text'], []).append(i)
    by_unique_text = {item['text']: item for item in unique}
    assert len(by_unique_text) == len(unique)
    new_indices = []
    for u, item in enumerate(unique):
        assert item['unique_index'] == u
        suffix = '\nQuestion: ' + item['question']
        assert item['text'].startswith('Observation: ') and item['text'].endswith(suffix)
        assert item['text_sha256'] == bytes_sha(item['text'].encode('utf-8'))
        assert item['question_sha256'] == bytes_sha(item['question'].encode('utf-8'))
        exact = text_to_indices.get(item['text'], [])
        assert [int(i) for i in item['source_cache_indices']] == exact
        if exact:
            assert item['feature_source'] == 'UB02_CACHE'
            for i in exact:
                assert np.array_equal(features[u], ub02_features[i])
                assert np.allclose(saved_positive[u], native_parent[i], atol=1e-6, rtol=1e-6)
        else:
            assert item['feature_source'] == 'NEW_INFERENCE'
            new_indices.append(u)
        assert bytes_sha(np.asarray(features[u], dtype=np.float32).tobytes()) == read(OUT / 'FEATURES-INDEX.json')[u]['feature_sha256']
    assert len(new_indices) == 765

    english = frozen('english', BASE)
    native_by_case = {item['case_id']: i for i, item in enumerate(ub02_index)}
    assert len(native_by_case) == 2844
    reconstructed_compiled = np.empty_like(saved_compiled)
    reconstructed_native = np.empty_like(saved_native)
    labels = np.empty(1836, dtype=np.int64)
    by_key = {}
    for i, case in enumerate(cases):
        trace = compile_question(case['native_question'])
        assert trace == case['operator_trace']
        assert trace['canonical_question'] == case['compiled_question']
        assert trace['operator_id'] == case['operator_id']
        assert trace['effective_not'] is case['negative']
        assert case['compiled_text'] == 'Observation: ' + case['observation_text'] + '\nQuestion: ' + trace['canonical_question']
        row = cache_rows[1008 + case['dev_index']]
        assert row['case_id'] == case['case_id'] and canonical_sha(row) == case['source_row_sha256']
        assert row['question'] == case['native_question'] and row['text'] == case['native_text']
        assert trace['canonical_question'] == english.question(case['query'], False, case['entity_names'], style=0)
        assert trace['predicate_text_class'] == case['predicate']
        if case['predicate'] == 'STATE':
            assert trace['object_or_state'] == case['query'][3]
        else:
            assert trace['subject'] == case['entity_names'][case['query'][1]]
            assert trace['object_or_state'] == case['entity_names'][case['query'][2]]
        labels[i] = int(case['target_label'])
        reconstructed_compiled[i] = saved_positive[int(case['unique_index'])][:,][[1, 0, 2] if trace['operator_id'] == 'NOT' else [0, 1, 2]]
        parent_i = native_by_case[case['case_id']]
        assert parent_i == 1008 + int(case['dev_index'])
        reconstructed_native[i] = native_parent[parent_i]
        by_key[(case['variant'], case['root_id'])] = i
    assert len(by_key) == 1836
    assert np.array_equal(reconstructed_compiled, saved_compiled)
    assert np.array_equal(reconstructed_native, saved_native)

    # Fresh frozen-head score replay from saved features.
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    fit = frozen('fit', BASE)
    head = fit.Head().to('cuda')
    payload = torch.load(UB02 / 'tiny-head.pt', map_location='cuda', weights_only=True)
    head.load_state_dict(payload['state'], strict=True); head.eval()
    scaler = np.load(UB02 / 'TRAIN-SCALER.npz')
    norm = (np.asarray(features, dtype=np.float32) - scaler['mean']) / scaler['std']
    replay_scores = []
    with torch.inference_mode():
        for start_i in range(0, len(norm), 256):
            replay_scores.append(head(torch.as_tensor(norm[start_i:start_i + 256], device='cuda')).softmax(-1).cpu().numpy())
    replay_positive = np.concatenate(replay_scores).astype(np.float32)
    positive_delta = float(np.max(np.abs(replay_positive - saved_positive)))
    assert np.allclose(replay_positive, saved_positive, atol=1e-6, rtol=1e-6), positive_delta
    assert np.array_equal(replay_positive.argmax(1), saved_positive.argmax(1))

    # Fresh extraction of a deterministic sample and an end-to-end runtime API input.
    from runtime import load_engine, predict_one
    engine = load_engine()
    sample_indexes = np.linspace(0, len(new_indices) - 1, 12, dtype=np.int64)
    sample_unique = [new_indices[int(i)] for i in sample_indexes]
    examples = []
    for u in sample_unique:
        item = unique[u]; suffix = '\nQuestion: ' + item['question']
        observation = item['text'][len('Observation: '):-len(suffix)]
        examples.append({'text': item['text'], 'observation_text': observation, 'question': item['question']})
    replay_features = []
    for offset in range(0, len(examples), 4):
        q, _, _, _ = engine['pooling'].encode(engine['tokenizer'], engine['encoder'], examples[offset:offset + 4])
        replay_features.extend(q)
    sample_delta = float(np.max(np.abs(np.asarray(replay_features, dtype=np.float32) - features[sample_unique])))
    assert sample_delta <= 1e-4, sample_delta
    runtime_case = next(case for case in cases if case['feature_source'] == 'NEW_INFERENCE' and case['operator_id'] == 'NOT')
    api_result = predict_one(engine, runtime_case['observation_text'], runtime_case['native_question'])
    api_probability = np.asarray(api_result['probabilities'], dtype=np.float32)
    saved_probability = saved_compiled[cases.index(runtime_case)]
    api_delta = float(np.max(np.abs(api_probability - saved_probability)))
    assert api_result['compiled_question'] == runtime_case['compiled_question']
    assert api_result['operator_id'] == runtime_case['operator_id']
    assert api_delta <= 1e-4, api_delta
    assert api_result['prediction'] == int(saved_probability.argmax())

    # Independent per-view metric and paired-root replay.
    paired_saved = read(OUT / 'PAIRED-DIAGNOSTICS.json')
    metric_saved = read(OUT / 'METRICS.json')
    variants = VARIANTS
    compiled_pred = saved_compiled.argmax(1); native_pred = saved_native.argmax(1)
    max_metric_delta = 0.0
    for system, probs in (('compiled', saved_compiled), ('native', saved_native)):
        for variant in variants:
            idxs = [i for i, case in enumerate(cases) if case['variant'] == variant]
            got = metric(labels[idxs], probs[idxs])
            expected = metric_saved['heads']['UB02'][system][variant]
            _check_metrics(expected, got)
            for predicate in ('AT', 'HOLDS', 'STATE'):
                sub = [i for i in idxs if cases[i]['predicate'] == predicate]
                _check_metrics(expected['by_predicate'][predicate], metric(labels[sub], probs[sub]))
        _check_metrics(metric_saved['heads']['UB02'][system]['all_views_pooled'], metric(labels, probs))

    roots = [x['root_id'] for x in pairing]
    families = [x['family_id'] for x in pairing]
    assert len(set(roots)) == len(set(families)) == 306
    rng = np.random.default_rng(SEED)
    paired_fields = 0
    per_variant = {}
    for variant in variants:
        idxs = [by_key[(variant, root)] for root in roots]
        value = paired(native_pred[idxs], compiled_pred[idxs], labels[idxs], labels[idxs], rng)
        per_variant[variant] = value
        for key, actual in value.items():
            expected = paired_saved['paired_compiled_vs_native']['per_variant'][variant][key]
            if isinstance(actual, (list, tuple)):
                assert np.allclose(actual, expected, atol=1e-12, rtol=1e-12)
            elif isinstance(actual, float):
                assert_close(actual, expected, 1e-12)
            else:
                assert actual == expected
            paired_fields += 1
    family_delta = []
    for root in roots:
        idxs = [by_key[(variant, root)] for variant in variants]
        family_delta.append(float(np.mean((compiled_pred[idxs] == labels[idxs]).astype(float) -
                                          (native_pred[idxs] == labels[idxs]).astype(float))))
    family_delta = np.asarray(family_delta)
    draws = rng.integers(0, len(roots), size=(2000, len(roots)))
    overall_ci = np.percentile(family_delta[draws].mean(axis=1), [2.5, 97.5])
    overall = paired_saved['paired_compiled_vs_native']
    assert_close(family_delta.mean(), overall['accuracy_delta_compiled_minus_native_mean_across_six_views'], 1e-12)
    assert np.allclose(overall_ci, overall['paired_bootstrap_95_ci'], atol=1e-12, rtol=1e-12)
    paired_fields += 2

    # Negation pair logic and the native-vs-compiled accuracy on the same pairs.
    negation_check = {}
    for system, probs, preds in (('compiled', saved_compiled, compiled_pred), ('native', saved_native, native_pred)):
        known = complement = both = unknown_stable = unknown_both = 0
        for root in roots:
            a = by_key[('base', root)]; b = by_key[('negated', root)]
            assert cases[a]['compiled_question'] == cases[b]['compiled_question']
            assert cases[a]['observation_text'] == cases[b]['observation_text']
            if system == 'compiled':
                assert np.array_equal(probs[b], probs[a, [1, 0, 2]])
            if labels[a] == 2:
                assert labels[b] == 2
                unknown_stable += int(preds[a] == preds[b]); unknown_both += int(preds[a] == preds[b] == 2)
            else:
                assert labels[b] == 1 - labels[a]
                known += 1; complement += int(preds[b] == 1 - preds[a])
                both += int(preds[a] == labels[a] and preds[b] == labels[b])
        negation_check[system] = {'known_exact_TRUE_FALSE_prediction_complement': complement,
                                  'known_both_correct': both, 'UNKNOWN_prediction_stability': unknown_stable,
                                  'UNKNOWN_both_predicted_UNKNOWN': unknown_both}
        for key, val in negation_check[system].items():
            assert val == paired_saved['base_vs_negated']['systems'][system][key]
            paired_fields += 1

    # All-family and truth-changing-only entity substitution paired diagnostics.
    transitions = {}
    changed_roots = []
    for root in roots:
        a = by_key[('base', root)]; b = by_key[('entity_swap', root)]
        key = f'{cases[a]["predicate"]}:{int(labels[a])}->{int(labels[b])}'
        transitions[key] = transitions.get(key, 0) + 1
        if labels[a] != labels[b]:
            changed_roots.append(root)
    assert len(changed_roots) == 204
    assert transitions == paired_saved['base_vs_entity_swap']['target_transition_counts']
    entity_rng = rng
    for system, preds in (('compiled', compiled_pred), ('native', native_pred)):
        for subset_name, subset_roots in (('all', roots), ('truth_changing', changed_roots)):
            pred_names = ('AT', 'HOLDS', 'STATE') if subset_name == 'all' else ('AT', 'HOLDS', 'STATE', 'all_predicates')
            for predicate in pred_names:
                use = subset_roots if predicate == 'all_predicates' else [root for root in subset_roots
                       if cases[by_key[('base', root)]]['predicate'] == predicate]
                a = [by_key[('base', root)] for root in use]
                b = [by_key[('entity_swap', root)] for root in use]
                value = paired(preds[a], preds[b], labels[a], labels[b], entity_rng)
                saved = paired_saved['base_vs_entity_swap']['systems'][system]
                saved_value = saved[predicate] if subset_name == 'all' else (
                    paired_saved['base_vs_entity_swap']['truth_changing_subset']['systems'][system]['all_predicates']
                    if predicate == 'all_predicates' else
                    paired_saved['base_vs_entity_swap']['truth_changing_subset']['systems'][system]['by_predicate'][predicate])
                for key, actual in value.items():
                    expected = saved_value[key]
                    if isinstance(actual, list):
                        assert np.allclose(actual, expected, atol=1e-12, rtol=1e-12)
                    elif isinstance(actual, float):
                        assert_close(actual, expected, 1e-12)
                    else:
                        assert actual == expected
                    paired_fields += 1
                if subset_name == 'truth_changing':
                    unchanged = int(np.sum(preds[a] == preds[b]))
                    assert unchanged == saved_value['prediction_unchanged']
                    paired_fields += 1

    # FF06 implementation replay: each source question resolves to D_P + deterministic operator.
    ff06_cases = list(rows(UB06 / 'CASES.jsonl'))
    ff06_pairing = read(UB06 / 'PAIRING.json')
    ff06_prob = np.load(UB06 / 'UB02-probabilities.npy', mmap_mode='r')
    ff06_saved = np.load(OUT / 'FF06-COMPILED-probabilities.npy')
    ff06_conditions = ('D_P', 'D_NOTP', 'E_P_TRUE', 'E_P_FALSE', 'E_NOTP_TRUE', 'E_NOTP_FALSE')
    ff_by = {(x['condition'], x['family_id']): x for x in ff06_cases}
    ff_pos = {x['family_id']: i for i, x in enumerate(ff06_pairing)}
    expected_ff = np.empty_like(ff06_saved)
    for ci, condition in enumerate(ff06_conditions):
        for family, pi in ff_pos.items():
            row = ff_by[(condition, family)]
            trace = compile_question(row['question'])
            dp = ff_by[('D_P', family)]
            assert trace['canonical_question'] == dp['question']
            expected_ff[ci, pi] = apply_operator(ff06_prob[0, pi], trace['operator_id'])
    assert np.array_equal(expected_ff, ff06_saved)

    for root, manifest in verified['parents'].items():
        assert sha(root / 'RUN-MANIFEST.json') == read(OUT / 'PREPARATION.json')['parents'][str(root)]['manifest_sha256']
    replay = {
        'identity': 'FF-UB-07', 'status': 'PASS', 'fresh_process': True,
        'parent_full_manifest_verification': True, 'parent_model_file_hash_verification': True,
        'parent_hashes_unchanged': True, 'semantic_rows_rechecked': len(cases),
        'unique_texts_rechecked': len(unique), 'exact_cache_rows_rechecked': 765,
        'compiler_text_only_rows_replayed': len(cases), 'metadata_independent_at_runtime': True,
        'full_frozen_score_probability_max_abs_delta': positive_delta,
        'full_frozen_score_argmax_exact': True,
        'sample_reextraction_count': len(sample_unique), 'sample_reextraction_max_abs_feature_delta': sample_delta,
        'input_only_runtime_api_case_id': runtime_case['case_id'],
        'input_only_runtime_api_probability_max_abs_delta': api_delta,
        'input_only_runtime_api_pass': True,
        'compiled_probability_logic_permutation_exact': True,
        'FF06_compiler_permutation_rows_replayed': 1836,
        'protected_evaluation_opened': False, 'training_or_calibration': False,
        'elapsed_seconds': time.perf_counter() - start,
    }
    write(OUT / 'REPLAY.json', replay)
    write(OUT / 'PAIRED-REPLAY.json', {
        'identity': 'FF-UB-07', 'status': 'PASS', 'fresh_process': True,
        'paired_summary_fields_replayed': paired_fields,
        'paired_roots': 306, 'unique_families': 306,
        'truth_changing_entity_swap_roots': len(changed_roots),
        'bootstrap_draws': 2000, 'bootstrap_seed': SEED,
        'per_view_compiled_vs_native_replayed': list(VARIANTS),
        'negation_pair_diagnostics_replayed': list(negation_check),
        'entity_swap_all_and_truth_changing_slices_replayed': True,
        'target_transition_counts_replayed': transitions,
    })
    print('REPLAY_PASS', len(cases), 'rows; sample feature delta', sample_delta,
          'score delta', positive_delta, 'paired fields', paired_fields, flush=True)


if __name__ == '__main__':
    main()
