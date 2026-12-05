from collections import defaultdict
import sys

import numpy as np
import torch

from common import *
from spotlight import build_interventions


def check_close(a, b, tolerance, name):
    delta = float(np.max(np.abs(np.asarray(a, dtype=np.float64) - np.asarray(b, dtype=np.float64))))
    assert delta <= tolerance, (name, delta, tolerance)
    return delta


def independent_metric(cases, probs):
    y = np.asarray([int(x['target_label']) for x in cases], dtype=np.int64)
    pred = np.asarray(probs).argmax(1)
    cm = np.zeros((3, 3), dtype=np.int64)
    np.add.at(cm, (y, pred), 1)
    support = cm.sum(1)
    recall = np.divide(cm.diagonal(), support, out=np.zeros(3, dtype=float), where=support > 0)
    return {'cases': len(cases), 'accuracy': float((y == pred).mean()), 'confusion': cm.tolist(),
            'recall': {LABELS[i]: float(recall[i]) for i in range(3)}}


def paired_values(cases, probs, roots, condition, truth_only=False):
    by_root = defaultdict(dict)
    for case, p in zip(cases, probs):
        if case['condition'] == condition:
            pred = int(np.asarray(p).argmax())
            by_root[case['root_id']][case['query_view']] = (int(case['target_label']), pred)
    accuracy, both = [], []
    for root in roots:
        b, s = by_root[root]['base'], by_root[root]['entity_swap']
        if truth_only and b[0] == s[0]:
            continue
        cb, cs = b[0] == b[1], s[0] == s[1]
        accuracy.append((int(cb) + int(cs)) / 2.0)
        both.append(float(cb and cs))
    return np.asarray(accuracy), np.asarray(both)


def bootstrap_delta(a, b, seed, draws=2000):
    delta = np.asarray(b, dtype=np.float64) - np.asarray(a, dtype=np.float64)
    rng = np.random.default_rng(seed)
    sampled = rng.integers(0, len(delta), size=(draws, len(delta)))
    return {'delta': float(delta.mean()), 'ci': np.quantile(delta[sampled].mean(1), [.025, .975]).tolist()}


def main():
    parent_before = {str(root): sha(root / 'RUN-MANIFEST.json')
                     for root in (BASE, UB02, UB07)}
    verify_inputs(full=True)
    queries = list(rows(OUT / 'QUERY-CASES.jsonl'))
    cases = list(rows(OUT / 'CASES.jsonl'))
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    case_index = list(rows(OUT / 'CASE-INDEX.jsonl'))
    assert len(queries) == 204 and len(cases) == 612 and len(unique) == 543
    compiler = frozen('compiler', UB07)

    # Replay text-only construction and then join the existing public DEV metadata for semantic checks.
    base_rows = {x['case_id']: x for x in rows(BASE / 'DEV.jsonl')}
    query_checks = 0
    movement_replay_max = 0
    for query in queries:
        trace = build_interventions(query['observation_text'], query['question_text'])
        assert trace == query['transform_trace'], query['query_id']
        assert trace['observation_reference'] == query['observation_text']
        assert trace['observation_spotlight'] == query['transform_trace']['observation_spotlight']
        assert trace['fact_sentence_multiset_preserved']
        assert trace['intro_and_completeness_preserved_exactly']
        assert trace['selection_inputs'] == ['observation_text', 'question_text']
        assert trace['uses_label_or_identity_metadata'] is False
        parsed = compiler.compile_question(query['question_text'])
        assert parsed['canonical_question'] == query['compiled_positive_question']
        assert parsed['operator_id'] == query['operator_id']
        assert parsed['predicate_text_class'] == 'HOLDS'
        source = base_rows[query['source_case_id']]
        assert canonical_sha(source) == query['source_row_sha256']
        assert source['label'] == query['label'] and source['negative'] == query['negative']
        assert source['query'] == query['query'] and source['entity_names'] == query['entity_names']
        assert source['observation_text'] == query['observation_text']
        assert parsed['subject'] == query['entity_names'][query['query'][1]]
        assert parsed['object_or_state'] == query['entity_names'][query['query'][2]]
        facts = trace['fact_sentences']; n = len(facts)
        spot = trace['spotlight_movement']
        relevant = trace['relevant_fact_indexes']
        assert all(spot['original_to_new_sentence_indexes'][i] >= n - len(relevant) for i in relevant)
        assert trace['observation_spotlight'].endswith(' '.join(trace['completeness_sentences']))
        query_checks += 1

    # Exact-text feature cache binding and saved positive head scores.
    features = np.load(OUT / 'features.npy', mmap_mode='r')
    saved_positive = np.load(OUT / 'positive-probabilities.npy', mmap_mode='r')
    saved_compiled = np.load(OUT / 'COMPILED-probabilities.npy', mmap_mode='r')
    row_unique = np.load(OUT / 'CASE-UNIQUE-INDEX.npy', mmap_mode='r')
    old_rows = list(rows(UB07 / 'UNIQUE-TEXTS.jsonl'))
    old_idx = {x['text']: int(x['unique_index']) for x in old_rows}
    old_features = np.load(UB07 / 'features.npy', mmap_mode='r')
    old_positive = np.load(UB07 / 'positive-probabilities.npy', mmap_mode='r')
    cache_feature_delta = 0.0; cache_prob_delta = 0.0; cached_count = 0
    new_feature_indices = []
    for i, item in enumerate(unique):
        assert item['text_sha256'] == bytes_sha(item['text'].encode('utf-8'))
        if item['feature_source'] == 'UB07_EXACT_TEXT_CACHE':
            j = old_idx[item['text']]
            assert old_rows[j]['text_sha256'] == item['text_sha256']
            cache_feature_delta = max(cache_feature_delta, float(np.max(np.abs(features[i] - old_features[j]))))
            cache_prob_delta = max(cache_prob_delta, float(np.max(np.abs(saved_positive[i] - old_positive[j]))))
            cached_count += 1
        else:
            new_feature_indices.append(i)
    assert cached_count == 204 and len(new_feature_indices) == 339
    assert cache_feature_delta == 0.0 and cache_prob_delta <= 1e-6

    # Re-score all rows in a fresh interpreter process with the frozen UB02 head and scaler.
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    sys.modules['compiler'] = compiler
    runtime = frozen('runtime', UB07)
    engine = runtime.load_engine()
    recalculated_positive = []
    with torch.inference_mode():
        for start in range(0, len(unique), 64):
            x = np.asarray(features[start:start + 64], dtype=np.float32)
            normalized = (x - engine['mean']) / engine['std']
            recalculated_positive.append(engine['head'](torch.as_tensor(normalized, device='cuda')).softmax(-1).cpu().numpy())
    recalculated_positive = np.concatenate(recalculated_positive).astype(np.float32)
    full_positive_delta = check_close(saved_positive, recalculated_positive, 1e-6, 'positive scores')
    recalc_compiled = np.empty_like(saved_compiled)
    for i, (case, idx) in enumerate(zip(cases, row_unique)):
        parsed = compiler.compile_question(case['question_text'])
        recalc_compiled[i] = compiler.apply_operator(recalculated_positive[int(idx)], parsed['operator_id'])
    full_compiled_delta = check_close(saved_compiled, recalc_compiled, 1e-6, 'compiled scores')
    assert np.array_equal(saved_compiled.argmax(1), recalc_compiled.argmax(1))

    # Re-extract a deterministic spread of new input features from the frozen encoder.
    sample = sorted(new_feature_indices)[::max(1, len(new_feature_indices) // 12)][:12]
    extractor = frozen('extract', BASE)
    tokenizer, encoder, _ = extractor.load_model()
    pool = frozen('pooling', UB02)
    sample_records = []
    with torch.inference_mode():
        for i in sample:
            item = unique[i]
            example = {'text': item['text'], 'observation_text': item['observation_text'],
                       'question': item['compiled_positive_question']}
            actual, _, _, lengths = pool.encode(tokenizer, encoder, [example])
            delta = float(np.max(np.abs(actual[0] - features[i])))
            assert np.allclose(actual[0], features[i], atol=1e-4, rtol=1e-4), (i, delta)
            sample_records.append({'unique_index': i, 'text_sha256': item['text_sha256'],
                                   'max_abs_feature_delta': delta, 'token_count': int(lengths[0])})

    # Independent confusion/recall and root-paired bootstrap replay.
    stored_metrics = read(OUT / 'METRICS.json')
    metric_deltas = {}
    for condition in CONDITIONS:
        group = [(case, p) for case, p in zip(cases, saved_compiled) if case['condition'] == condition]
        for view in [None, *VIEWS]:
            selected = [(case, p) for case, p in group if view is None or case['query_view'] == view]
            independent = independent_metric([case for case, _ in selected], np.stack([p for _, p in selected]))
            stored = (stored_metrics['condition_metrics'][condition]['all_204_query_rows'] if view is None
                      else stored_metrics['condition_metrics'][condition]['by_query_view'][view])
            assert independent['cases'] == stored['cases']
            assert independent['confusion'] == stored['confusion']
            assert independent['recall'] == stored['recall']
            assert abs(independent['accuracy'] - stored['accuracy']) <= 1e-12
            metric_deltas[f'{condition}:{view or "all"}'] = True

    paired = read(OUT / 'PAIRED-DIAGNOSTICS.json')
    qroot = defaultdict(dict)
    for q in queries:
        qroot[q['root_id']][q['query_view']] = q
    all_roots = sorted(qroot)
    matched_roots = sorted(root for root, views in qroot.items()
                           if all(views[v]['eligibility'] for v in VIEWS))
    truth_roots = sorted(root for root in all_roots
                         if qroot[root]['base']['label'] != qroot[root]['entity_swap']['label'])
    matched_truth = sorted(set(matched_roots) & set(truth_roots))
    paired_checks = {}
    for label, roots in [('all_102_roots', all_roots), ('truth_changing_34', truth_roots),
                         ('strict_matched_80', matched_roots),
                         ('strict_matched_truth_changing_31', matched_truth)]:
        check_conditions = CONDITIONS if label.startswith('strict_matched') else ('REFERENCE', 'SPOTLIGHT')
        for score, selector in [('mean_two_view_accuracy_per_root', 0), ('both_views_correct', 1)]:
            values = {c: paired_values(cases, saved_compiled, roots, c)[selector] for c in check_conditions}
            for left, right, key, seed in [('REFERENCE', 'SPOTLIGHT', 'SPOTLIGHT_minus_REFERENCE', SEED),
                                           ('CONTROL', 'SPOTLIGHT', 'SPOTLIGHT_minus_CONTROL', SEED + 1)]:
                if left not in values or right not in values:
                    continue
                expected = bootstrap_delta(values[left], values[right], seed)
                got = paired['paired_bootstrap']['comparisons'][label][score][key]
                assert abs(expected['delta'] - got['delta']) <= 1e-12
                assert np.allclose(expected['ci'], got['paired_root_bootstrap_95CI'], atol=1e-12, rtol=0)
                paired_checks[f'{label}:{score}:{key}'] = True

    verify_inputs(full=True)
    parent_after = {str(root): sha(root / 'RUN-MANIFEST.json') for root in (BASE, UB02, UB07)}
    assert parent_before == parent_after
    write(OUT / 'REPLAY.json', {
        'identity': 'FF-UB-08', 'status': 'PASS', 'fresh_process': True,
        'query_intervention_replays': query_checks, 'semantic_roundtrip_checks': query_checks,
        'relevant_facts_at_fact_block_tail': True,
        'all_exact_fact_multisets_and_closure_positions_replayed': True,
        'exact_cached_feature_rows': cached_count, 'cached_feature_max_abs_delta': cache_feature_delta,
        'cached_positive_probability_max_abs_delta': cache_prob_delta,
        'full_positive_score_max_abs_delta': full_positive_delta,
        'full_compiled_score_max_abs_delta': full_compiled_delta,
        'full_argmax_predictions_identical': True,
        'sampled_feature_reextractions': sample_records,
        'sampled_feature_max_abs_delta': max(r['max_abs_feature_delta'] for r in sample_records),
        'metric_replays': metric_deltas, 'paired_bootstrap_replays': paired_checks,
        'parent_run_manifest_hashes_before': parent_before,
        'parent_run_manifest_hashes_after': parent_after,
        'protected_evaluation_opened': False,
    })
    print('REPLAY_PASS', {'queries': query_checks, 'sample_features': len(sample_records),
                           'positive_delta': full_positive_delta, 'compiled_delta': full_compiled_delta,
                           'paired_checks': len(paired_checks)}, flush=True)


if __name__ == '__main__':
    main()
