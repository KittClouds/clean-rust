"""Independent fresh-process replay of FF-UB-09 v02 data, features, scores and pairs."""
from collections import defaultdict
import json
import sys
import time

import numpy as np
import torch

from common import *
from public_clause import hols_truth, public_observation
from selector import select_evidence
from fit import EvidenceHead


def close(a, b, tolerance, label):
    delta = float(np.max(np.abs(np.asarray(a, dtype=np.float64) - np.asarray(b, dtype=np.float64))))
    assert delta <= tolerance, (label, delta, tolerance)
    return delta


def metric(rows_, probs):
    y = np.asarray([int(x['label']) for x in rows_], dtype=np.int64)
    p = np.asarray(probs, dtype=np.float64)
    pred = p.argmax(1)
    cm = np.zeros((3, 3), dtype=np.int64)
    np.add.at(cm, (y, pred), 1)
    support, predicted = cm.sum(1), cm.sum(0)
    recall = np.divide(cm.diagonal(), support, out=np.zeros(3), where=support > 0)
    precision = np.divide(cm.diagonal(), predicted, out=np.zeros(3), where=predicted > 0)
    f1 = np.divide(2 * recall * precision, recall + precision,
                   out=np.zeros(3), where=recall + precision > 0)
    correct = pred == y
    confidence = p.max(1)
    return {
        'cases': len(rows_), 'accuracy': float(correct.mean()),
        'balanced_accuracy': float(recall[support > 0].mean()),
        'confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN': cm.tolist(),
        'support': support.tolist(), 'predicted_support': predicted.tolist(),
        'recall': {LABELS[i]: float(recall[i]) for i in range(3)},
        'precision': {LABELS[i]: float(precision[i]) for i in range(3)},
        'macro_f1': float(f1[support > 0].mean()),
        'mean_max_confidence_correct': float(confidence[correct].mean()) if correct.any() else None,
        'mean_max_confidence_incorrect': float(confidence[~correct].mean()) if (~correct).any() else None,
        'unknown_false_certainty_rate': float(np.mean(pred[y == 2] != 2)) if np.any(y == 2) else None,
    }


def paired(rows_, probs, roots):
    groups = defaultdict(dict)
    for row, p in zip(rows_, probs):
        if row['root_id'] in roots and row['variant'] in ('base', 'entity_swap'):
            groups[row['root_id']][row['variant']] = (int(row['label']), int(np.argmax(p)))
    out = {}
    for root in roots:
        base, swap = groups[root]['base'], groups[root]['entity_swap']
        out[root] = {
            'mean_two_view_accuracy': ((base[0] == base[1]) + (swap[0] == swap[1])) / 2,
            'both_views_correct': float(base[0] == base[1] and swap[0] == swap[1]),
            'base_only_correct': int(base[0] == base[1] and swap[0] != swap[1]),
            'swap_only_correct': int(base[0] != base[1] and swap[0] == swap[1]),
            'both_wrong': int(base[0] != base[1] and swap[0] != swap[1]),
            'prediction_changed': int(base[1] != swap[1]),
            'truth_changed': int(base[0] != swap[0]),
        }
    return out


def boot(left, right, seed):
    d = np.asarray(right, dtype=np.float64) - np.asarray(left, dtype=np.float64)
    rng = np.random.default_rng(seed)
    sample = rng.integers(0, len(d), size=(2000, len(d)))
    return {'delta': float(d.mean()), 'paired_root_bootstrap_95CI':
            np.quantile(d[sample].mean(1), [0.025, 0.975]).tolist(),
            'roots': len(d), 'seed': seed, 'draws': 2000}


def same(actual, expected, label):
    if isinstance(expected, dict):
        assert set(actual) == set(expected), (label, set(actual) ^ set(expected))
        for k in expected:
            same(actual[k], expected[k], f'{label}.{k}')
    elif isinstance(expected, list):
        assert len(actual) == len(expected), label
        for i, (a, b) in enumerate(zip(actual, expected)):
            same(a, b, f'{label}[{i}]')
    elif isinstance(expected, float):
        assert actual is None if expected is None else abs(float(actual) - expected) <= 1e-12, (label, actual, expected)
    else:
        assert actual == expected, (label, actual, expected)


def sample_reextract(indices, unique, by_unique, q_saved, feature_files):
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    extractor = frozen('extract', BASE)
    tokenizer, encoder, _ = extractor.load_model()
    # Replay each selected row in the exact length-sorted size-4 batch used by
    # extraction. UltraBERT CUDA kernels vary slightly with padded batch shape.
    lengths = [len(tokenizer(x['text'], add_special_tokens=True,
                             truncation=False)['input_ids']) for x in unique]
    order = sorted(range(len(unique)), key=lambda j: (lengths[j], j))
    requested = set(indices)
    selected_batches = []
    for start in range(0, len(order), 4):
        batch_ids = order[start:start + 4]
        if requested.intersection(batch_ids):
            selected_batches.append(batch_ids)
    records = {}
    for batch_ids in selected_batches:
        packed = tokenizer([unique[j]['text'] for j in batch_ids], padding=True,
                           truncation=False, return_offsets_mapping=True,
                           return_special_tokens_mask=True, return_tensors='pt')
        offsets = packed.pop('offset_mapping').cpu().numpy()
        special = packed.pop('special_tokens_mask').cpu().numpy().astype(bool)
        attention = packed['attention_mask'].cpu().numpy().astype(bool)
        inputs = {k: v.to('cuda') for k, v in packed.items()}
        with torch.inference_mode():
            hidden_batch = encoder(**inputs).last_hidden_state.float()
        for row_idx, i in enumerate(batch_ids):
            if i not in requested:
                continue
            item, case = unique[i], by_unique[i]
            valid = attention[row_idx] & ~special[row_idx]
            row_offsets = offsets[row_idx]
            hidden = hidden_batch[row_idx]
            qstart = len('Observation: ' + item['observation_text'] + '\nQuestion: ')
            qmask = ((row_offsets[:, 1] > qstart) &
                     (row_offsets[:, 0] < len(item['text'])) & valid)
            q = hidden[torch.as_tensor(qmask, device='cuda')].mean(0).cpu().numpy()
            q_delta = float(np.max(np.abs(q - q_saved[i])))
            assert q_delta <= 1e-4, (i, 'question feature', q_delta)
            trace = case['selection_trace']

            def span_mask(spans):
                mask = np.zeros(len(row_offsets), dtype=bool)
                for span in spans:
                    a = len('Observation: ') + int(span['start'])
                    b = len('Observation: ') + int(span['end'])
                    mask |= ((row_offsets[:, 1] > a) & (row_offsets[:, 0] < b))
                return mask & valid

            closure_mask = span_mask(trace['closure_spans'])
            closure = hidden[torch.as_tensor(closure_mask, device='cuda')].mean(0)
            deltas = {}
            for arm, span_key in (('CANDIDATE', 'candidate_fact_spans'),
                                  ('WIDTH_CONTROL', 'control_fact_spans')):
                fact_mask = span_mask(trace[span_key])
                evidence = (0.5 * hidden[torch.as_tensor(fact_mask, device='cuda')].mean(0)
                            + 0.5 * closure) if fact_mask.any() else closure
                actual = np.concatenate((q, evidence.cpu().numpy()))
                delta = float(np.max(np.abs(actual - feature_files[arm][i])))
                assert delta <= 1e-4, (i, arm, 'feature re-extraction', delta)
                deltas[arm] = delta
            records[i] = {
                'unique_index': i, 'text_sha256': item['text_sha256'],
                'question_feature_max_abs_delta': q_delta,
                'arm_feature_deltas': deltas,
                'token_count': int(attention[row_idx].sum()),
                'replay_batch_unique_indices': batch_ids,
            }
    assert set(records) == requested
    return [records[i] for i in indices]


def main():
    parent_before = {str(root): sha(root / 'RUN-MANIFEST.json') for root in (BASE, UB02, UB07, UB08)}
    parents = verify_inputs(full=True)
    assert read(OUT / 'DESIGN-FREEZE-v02.json')['status'] == 'DESIGN_V02_FROZEN_BEFORE_ENCODER_OR_HEAD_SCORING'
    assert read(OUT / 'HEAD-FIT-FREEZE-v02.json')['status'] == 'MATCHED_HEAD_FIT_BOUND_BEFORE_TRAINING'
    assert read(OUT / 'FIT-SPEC-v02.json')['status'] == 'BOTH_MATCHED_HEADS_FIT_FIXED_EPOCHS'
    score_receipt = read(OUT / 'SCORING-RECEIPT-v02.json')
    assert score_receipt['status'] == 'SCORED_EXISTING_DEV_ONLY'
    assert score_receipt['successful_scoring_source_sha256'] == sha(HERE / 'score.py')
    for name, digest in score_receipt['outputs'].items():
        assert sha(OUT / name) == digest, ('score receipt output', name)
    assert sha(HERE / 'fit.py') == read(OUT / 'FIT-SPEC-v02.json')['fit_source_sha256']
    prep = read(OUT / 'PREPARATION-v02.json')
    assert prep['train_rows'] == 448 and prep['derived_alternate_holder_rows'] == 112
    assert prep['train_dev_family_overlap'] == 0
    base_train = {x['case_id']: x for x in rows(BASE / 'TRAIN.jsonl') if x['predicate'] == 'HOLDS'}
    cases = list(rows(OUT / 'CASES-v02.jsonl'))
    unique = list(rows(OUT / 'UNIQUE-TEXTS-v02.jsonl'))
    dev = [x for x in cases if x['split'] == 'DEV']
    train = [x for x in cases if x['split'] == 'TRAIN']
    assert len(train) == 448 and len(dev) == 612 and len(unique) == 958
    assert len({x['family_id'] for x in train}) == 336
    assert not ({x['family_id'] for x in train} & {x['family_id'] for x in dev})
    compiler = frozen('compiler', UB07)

    # Recompute every public TRAIN target and verify each synthetic contrast uses only public clauses.
    contrast_rows = list(rows(OUT / 'TRAIN-HOLDER-CONTRASTS.jsonl'))
    original_train = [x for x in train if not x.get('derived_query_from_public_observation')]
    alternate_train = [x for x in train if x.get('derived_query_from_public_observation')]
    assert len(original_train) == 336 and len(alternate_train) == len(contrast_rows) == 112
    public_checks = 0
    for row in original_train:
        source = base_train[row['case_id']]
        assert canonical_sha(source) == row['source_row_sha256']
        parsed = compiler.compile_question(source['question'])
        public = public_observation(source['observation_text'])
        assert hols_truth(public, parsed['subject'], parsed['object_or_state']) == row['positive_label']
        assert source['label'] == row['label']
        public_checks += 1
    source_by_id = {x['case_id']: x for x in original_train}
    for row in alternate_train:
        source = source_by_id[row['source_case_id']]
        parsed = compiler.compile_question(row['question'])
        public = public_observation(row['observation_text'])
        assert parsed['operator_id'] == 'IDENTITY'
        assert parsed['subject'] == row['selected_alternative_holder']
        assert parsed['object_or_state'] == source['selection_trace']['displayed_item_name']
        assert hols_truth(public, parsed['subject'], parsed['object_or_state']) == row['positive_label'] == 1
        holders = {pair[0] for span in row['selection_trace']['candidate_fact_spans']
                   if (pair := __import__('selector')._holds_object(span['text'])) is not None}
        assert parsed['subject'] not in holders and parsed['subject'] != parsed['object_or_state']
        assert row['observation_text'] == source['observation_text']
        assert row['selection_trace'] == source['selection_trace']
        public_checks += 1

    # Reconstruct input-only selection and verify exact full-context cache identities.
    selection_checks = 0
    for row in cases:
        parsed = compiler.compile_question(row['question'])
        trace = select_evidence(row['observation_text'], parsed['object_or_state'])
        assert trace == row['selection_trace'], row['case_id']
        assert trace['selection_inputs'] == ['observation_text', 'displayed_item_name']
        selection_checks += 1
    old_unique = list(rows(UB07 / 'UNIQUE-TEXTS.jsonl'))
    old_index = {x['text']: int(x['unique_index']) for x in old_unique}
    q_cache = np.load(UB07 / 'features.npy', mmap_mode='r')
    q_saved = np.load(OUT / 'question-features-v02.npy', mmap_mode='r')
    index_rows = list(rows(OUT / 'FEATURES-INDEX.jsonl'))
    assert len(index_rows) == len(unique) == 958 and q_saved.shape == (958, 768)
    cached = fresh = 0
    cache_delta = 0.0
    for i, item in enumerate(unique):
        exact = old_index.get(item['text'])
        record = index_rows[i]
        if exact is None:
            assert record['question_feature_source'] == 'SAME_FRESH_ENCODER_PASS'
            assert record['ub07_cache_unique_index'] is None
            fresh += 1
        else:
            assert record['question_feature_source'] == 'UB07_EXACT_TEXT_CACHE'
            assert record['ub07_cache_unique_index'] == exact
            assert old_unique[exact]['text_sha256'] == item['text_sha256']
            cache_delta = max(cache_delta, float(np.max(np.abs(q_saved[i] - q_cache[exact]))))
            cached += 1
    assert cached == 510 and fresh == 448 and cache_delta == 0.0

    features = {
        'CANDIDATE': np.load(OUT / 'candidate-features-v02.npy', mmap_mode='r'),
        'WIDTH_CONTROL': np.load(OUT / 'width_control-features-v02.npy', mmap_mode='r'),
    }
    for arm in ARMS:
        assert features[arm].shape == (958, 1536)
        assert np.array_equal(features[arm][:, :768], q_saved)
    dev_indices = sorted({int(x['unique_index']) for x in dev})
    index_position = {idx: pos for pos, idx in enumerate(dev_indices)}
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    score_deltas, positive_replay = {}, {}
    for arm in ARMS:
        head = EvidenceHead().to('cuda')
        payload = torch.load(OUT / f'{arm.lower()}-head-v02.pt', map_location='cuda', weights_only=True)
        head.load_state_dict(payload['state'], strict=True)
        head.eval()
        scaler = np.load(OUT / f'{arm.lower()}-TRAIN-SCALER-v02.npz')
        x = (np.asarray(features[arm][dev_indices], dtype=np.float32) - scaler['mean']) / scaler['std']
        chunks = []
        with torch.inference_mode():
            for start in range(0, len(x), 64):
                chunks.append(head(torch.as_tensor(x[start:start + 64], device='cuda')).softmax(-1).cpu().numpy())
        actual = np.concatenate(chunks).astype(np.float32)
        stored = np.load(OUT / f'{arm.lower()}-positive-probabilities-v02.npy', mmap_mode='r')
        score_deltas[arm + '_positive'] = close(stored, actual, 1e-6, arm + ' positive probabilities')
        assert np.array_equal(stored.argmax(1), actual.argmax(1))
        positive_replay[arm] = actual

    ref_rows = list(rows(UB07 / 'CASES.jsonl'))
    ref_probs = np.load(UB07 / 'COMPILED-probabilities.npy', mmap_mode='r')
    ref_map = {x['case_id']: i for i, x in enumerate(ref_rows)}
    ref_saved = np.load(OUT / 'reference-probabilities-v02.npy', mmap_mode='r')
    final = {'REFERENCE': np.stack([ref_probs[ref_map[x['case_id']]] for x in dev]).astype(np.float32)}
    score_deltas['reference_case_alignment'] = close(ref_saved, final['REFERENCE'], 0.0, 'reference alignment')
    compiler_module = compiler
    for arm in ARMS:
        actual = np.empty((len(dev), 3), dtype=np.float32)
        for i, row in enumerate(dev):
            positive_prob = positive_replay[arm][index_position[int(row['unique_index'])]]
            if row['operator_id'] == 'NOT':
                actual[i] = positive_prob[[1, 0, 2]]
            else:
                assert row['operator_id'] == 'IDENTITY'
                actual[i] = positive_prob
        saved = np.load(OUT / f'{arm.lower()}-probabilities-v02.npy', mmap_mode='r')
        score_deltas[arm + '_compiled'] = close(saved, actual, 1e-6, arm + ' final probabilities')
        assert np.array_equal(saved.argmax(1), actual.argmax(1))
        final[arm] = actual

    # Independently replay all published metric rows and root-paired bootstrap contrasts.
    stored_metrics = read(OUT / 'METRICS-v02.json')['condition_metrics']
    metric_checks = 0
    for name, probs in final.items():
        computed_all = metric(dev, probs)
        same(computed_all, stored_metrics[name]['all_612'], name + '.all')
        metric_checks += 1
        for view in VIEWS:
            ids = [i for i, row in enumerate(dev) if row['variant'] == view]
            same(metric([dev[i] for i in ids], probs[ids]), stored_metrics[name]['by_view'][view], name + '.' + view)
            metric_checks += 1

    roots = sorted({x['root_id'] for x in dev if x['variant'] == 'base'})
    roots_by_view = defaultdict(dict)
    for row in dev:
        if row['variant'] in ('base', 'entity_swap'):
            roots_by_view[row['root_id']][row['variant']] = row
    truth_roots = sorted(r for r, v in roots_by_view.items() if v['base']['label'] != v['entity_swap']['label'])
    assert len(roots) == 102 and len(truth_roots) == 34
    stored_pair = read(OUT / 'PAIRED-DIAGNOSTICS-v02.json')
    paired_checks = 0
    comparisons = {}
    root_vals = {}
    for condition, probs in final.items():
        for label, selected_roots in (('all_102_roots', roots), ('truth_changing_34_roots', truth_roots)):
            values = paired(dev, probs, selected_roots)
            got = stored_pair['by_condition'][condition]
            same(got[label], values, condition + '.' + label + '.root_values')
            summary_key = 'summary_all_102' if label == 'all_102_roots' else 'summary_truth_changing_34'
            expected_summary = {k: sum(v[k] for v in values.values()) for k in
                                ('both_views_correct','base_only_correct','swap_only_correct','both_wrong','prediction_changed')}
            same(got[summary_key], expected_summary, condition + '.' + label + '.summary')
            root_vals[(condition, label)] = values
            paired_checks += 1
    for label, selected_roots in (('all_102_roots', roots), ('truth_changing_34_roots', truth_roots)):
        for score in ('mean_two_view_accuracy', 'both_views_correct'):
            for left, right, seed in (('WIDTH_CONTROL', 'CANDIDATE', SEED),
                                      ('REFERENCE', 'CANDIDATE', SEED + 1),
                                      ('REFERENCE', 'WIDTH_CONTROL', SEED + 2)):
                expected = boot([root_vals[(left, label)][r][score] for r in selected_roots],
                                [root_vals[(right, label)][r][score] for r in selected_roots], seed)
                stored = stored_pair['paired_bootstrap']['comparisons'][label][score][right + '_minus_' + left]
                same(stored, expected, label + '.' + score + '.' + right + '-' + left)
                paired_checks += 1

    # One fresh interpreter re-extracts a deterministic spread spanning TRAIN and DEV text sources.
    sample_ids = sorted(set([0, 32, 111, 335, 336, 390, 447, 448, 500, 700, 957]))
    by_unique = {}
    for row in cases:
        by_unique.setdefault(int(row['unique_index']), row)
    sample_records = sample_reextract(sample_ids, unique, by_unique, q_saved, features)
    verify_inputs(full=True)
    parent_after = {str(root): sha(root / 'RUN-MANIFEST.json') for root in (BASE, UB02, UB07, UB08)}
    assert parent_before == parent_after
    record = {
        'identity': 'FF-UB-09', 'version': 2, 'status': 'PASS',
        'fresh_process': True, 'public_train_clause_replays': public_checks,
        'input_only_selector_replays': selection_checks,
        'exact_ub07_question_feature_cache_reuse': cached,
        'same_encoder_pass_question_features': fresh,
        'question_cache_exact_feature_delta': cache_delta,
        'head_score_max_abs_deltas': score_deltas,
        'independent_metric_replays': metric_checks,
        'independent_paired_root_and_bootstrap_replays': paired_checks,
        'truth_changing_family_units': len(truth_roots), 'all_root_family_units': len(roots),
        'sampled_full_feature_reextractions': sample_records,
        'sampled_max_abs_feature_delta': max(max(x['arm_feature_deltas'].values()) for x in sample_records),
        'parent_run_manifest_hashes_before': parent_before,
        'parent_run_manifest_hashes_after': parent_after,
        'parent_artifacts_unchanged': True,
        'protected_evaluation_opened': False,
        'new_worlds_generated': False,
    }
    write(OUT / 'REPLAY-v02.json', record)
    print('REPLAY_PASS', {
        'score_deltas': score_deltas, 'metrics': metric_checks,
        'paired': paired_checks, 'sample_feature_delta': record['sampled_max_abs_feature_delta'],
        'selector_replays': selection_checks, 'public_clause_replays': public_checks,
    }, flush=True)


if __name__ == '__main__':
    main()
