"""Fresh-process replay of name rendering, TRAIN scaler, scores and paired metrics."""
from collections import defaultdict
import copy

import numpy as np
import torch
from torch import nn

from common import *
from nameview import (LANE_SIZE, make_entity_mapping, make_name_pool,
                      replace_names, text_mapping, inverse_mapping)


class ReplayHead(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(1536, 64), nn.GELU(), nn.Dropout(0.1), nn.Linear(64, 3))

    def forward(self, x):
        return self.net(x)


def same(actual, expected, label, tol=1e-12):
    if isinstance(expected, dict):
        assert set(actual) == set(expected), (label, set(actual) ^ set(expected))
        for key in expected:
            same(actual[key], expected[key], f'{label}.{key}', tol)
    elif isinstance(expected, list):
        assert len(actual) == len(expected), label
        for i, (a, b) in enumerate(zip(actual, expected)):
            same(a, b, f'{label}[{i}]', tol)
    elif isinstance(expected, float):
        assert actual is None if expected is None else abs(float(actual) - expected) <= tol, (label, actual, expected)
    else:
        assert actual == expected, (label, actual, expected)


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
    known, unknown = y != 2, y == 2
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
        'unknown_false_certainty_count': int(np.sum(unknown & (pred != 2)),),
        'unknown_false_certainty_rate': float(np.mean(pred[unknown] != 2)) if unknown.any() else None,
        'false_abstention_on_known_count': int(np.sum(known & (pred == 2))),
        'false_abstention_on_known_rate': float(np.mean(pred[known] == 2)) if known.any() else None,
        'predicted_unknown_rate': float(np.mean(pred == 2)),
    }


def pair_values(rows_, probs, roots):
    groups = defaultdict(dict)
    for row, prob in zip(rows_, probs):
        if row['root_id'] in roots and row['variant'] in ('base', 'entity_swap'):
            groups[row['root_id']][row['variant']] = (int(row['label']), int(np.argmax(prob)))
    output = {}
    for root in roots:
        a, b = groups[root]['base'], groups[root]['entity_swap']
        output[root] = {
            'mean_two_view_accuracy': ((a[0] == a[1]) + (b[0] == b[1])) / 2.0,
            'both_views_correct': float(a[0] == a[1] and b[0] == b[1]),
            'base_only_correct': int(a[0] == a[1] and b[0] != b[1]),
            'swap_only_correct': int(a[0] != a[1] and b[0] == b[1]),
            'both_wrong': int(a[0] != a[1] and b[0] != b[1]),
            'prediction_changed': int(a[1] != b[1]),
            'truth_changed': int(a[0] != b[0]),
        }
    return output


def bootstrap(left, right, seed, draws=2000):
    delta = np.asarray(right, dtype=np.float64) - np.asarray(left, dtype=np.float64)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, len(delta), size=(draws, len(delta)))
    return {'delta': float(delta.mean()),
            'paired_root_bootstrap_95CI': np.quantile(delta[idx].mean(1), [0.025, 0.975]).tolist(),
            'roots': len(delta), 'seed': seed, 'draws': draws}


def span_mask(offsets, special, attention, spans):
    mask = np.zeros(len(offsets), dtype=bool)
    for span in spans:
        a, b = len('Observation: ') + int(span['start']), len('Observation: ') + int(span['end'])
        mask |= (offsets[:, 1] > a) & (offsets[:, 0] < b)
    return mask & attention & ~special


def sample_reextract(indices, unique, renderings, saved):
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    extractor = frozen('extract', BASE)
    tokenizer, encoder, _ = extractor.load_model()
    lengths = [len(tokenizer(x['text'], add_special_tokens=True, truncation=False)['input_ids']) for x in unique]
    order = sorted(range(len(unique)), key=lambda i: (lengths[i], i))
    by_unique = {}
    for row in renderings:
        by_unique.setdefault(int(row['unique_index']), row)
    requested = set(indices)
    out = {}
    for begin in range(0, len(order), 4):
        ids = order[begin:begin + 4]
        if not requested.intersection(ids):
            continue
        packed = tokenizer([unique[i]['text'] for i in ids], padding=True,
                           truncation=False, return_offsets_mapping=True,
                           return_special_tokens_mask=True, return_tensors='pt')
        offsets = packed.pop('offset_mapping').cpu().numpy()
        special = packed.pop('special_tokens_mask').cpu().numpy().astype(bool)
        attention = packed['attention_mask'].cpu().numpy().astype(bool)
        inputs = {k: v.to('cuda') for k, v in packed.items()}
        with torch.inference_mode():
            hidden = encoder(**inputs).last_hidden_state.float()
        for slot, index in enumerate(ids):
            if index not in requested:
                continue
            item, row = unique[index], by_unique[index]
            valid = attention[slot] & ~special[slot]
            off = offsets[slot]
            qstart = len('Observation: ' + item['observation_text'] + '\nQuestion: ')
            qmask = (off[:, 1] > qstart) & (off[:, 0] < len(item['text'])) & valid
            q = hidden[slot, torch.as_tensor(qmask, device='cuda')].mean(0).cpu().numpy()
            cmask = span_mask(off, special[slot], attention[slot], row['selection_trace']['closure_spans'])
            closure = hidden[slot, torch.as_tensor(cmask, device='cuda')].mean(0)
            fmask = span_mask(off, special[slot], attention[slot], row['selection_trace']['candidate_fact_spans'])
            if fmask.any():
                fact = hidden[slot, torch.as_tensor(fmask, device='cuda')].mean(0)
                evidence = (0.5 * fact + 0.5 * closure).cpu().numpy()
            else:
                evidence = closure.cpu().numpy()
            actual = np.concatenate((q, evidence))
            delta = float(np.max(np.abs(actual.astype(np.float64) - saved[index].astype(np.float64))))
            assert delta <= 1e-4, (index, delta)
            out[index] = {'unique_index': index, 'text_sha256': item['text_sha256'],
                          'max_feature_delta': delta, 'batch_indices': ids,
                          'token_count': int(attention[slot].sum())}
    assert set(out) == requested
    return [out[i] for i in indices]


def main():
    parent_before = {str(root): sha(root / 'RUN-MANIFEST.json') for root in (BASE, UB02, UB07, UB08, UB09)}
    parents = verify_inputs(full=True)
    design = read(OUT / 'DESIGN-FREEZE.json')
    assert design['status'] == 'NAME_DESIGN_FROZEN_BEFORE_ENCODER_OR_DEV_SCORING'
    for name, digest in design['implementation_sha256'].items():
        assert sha(HERE / name) == digest, ('design source changed', name)
    assert read(OUT / 'FIT-RECEIPT.json')['status'] == 'ONE_FIXED_CANDIDATE_HEAD_TRAINED'
    assert read(OUT / 'SCORING.json')['status'] == 'SCORED_EXISTING_DEV_ONLY'
    assert not read(OUT / 'SCORING.json')['protected_evaluation_opened']

    parent_cases = list(rows(UB09 / 'CASES-v02.jsonl'))
    train = [x for x in parent_cases if x['split'] == 'TRAIN']
    dev = [x for x in parent_cases if x['split'] == 'DEV']
    mappings = list(rows(OUT / 'NAME-MAPPINGS.jsonl'))
    renderings = list(rows(OUT / 'TRAIN-RENDERINGS.jsonl'))
    unique = list(rows(OUT / 'UNIQUE-TRAIN-TEXTS.jsonl'))
    assert len(train) == 448 and len(dev) == 612 and len(renderings) == 1792
    held = [x for x in dev if x['variant'] == 'renamed']
    held_names = {str(v).casefold() for row in held for v in row['entity_names'].values()}
    train_names = {str(v).casefold() for row in train for v in row['entity_names'].values()}
    pool = read(OUT / 'NAME-POOL.json')['names']
    assert {x.casefold() for x in pool}.isdisjoint(held_names | train_names)
    pool_replay = make_name_pool(held_names | train_names, seed=NAME_SEED)
    assert pool_replay == pool
    assert len(mappings) == 1344
    by_mapping = {(x['family_id'], int(x['rendering_id'])): x for x in mappings}
    by_train = {x['case_id']: x for x in train}
    by_unique_render = {int(x['unique_index']): x for x in renderings}
    compiler = frozen('compiler', UB07)
    selector = frozen('selector', UB09)
    public = public_clause()
    semantic_checks = 0
    for row in renderings:
        src = by_train[row['case_id']]
        mapping_record = by_mapping[(row['family_id'], int(row['rendering_id']))]
        mapping = mapping_record['original_display_to_rendered_name']
        inverse = inverse_mapping(mapping)
        obs = replace_names(src['observation_text'], mapping)
        question = replace_names(src['canonical_question'], mapping)
        parsed = compiler.compile_question(question)
        assert obs == row['observation_text'] and question == row['question']
        assert parsed['canonical_question'] == row['question']
        assert replace_names(obs, inverse) == src['observation_text']
        assert replace_names(question, inverse) == src['canonical_question']
        assert row['source_positive_label'] == src['positive_label'] == row['public_label_replay']
        trace = selector.select_evidence(obs, parsed['object_or_state'])
        assert trace == row['selection_trace']
        clause = public.public_observation(obs)
        assert public.hols_truth(clause, parsed['subject'], parsed['object_or_state']) == int(src['positive_label'])
        unique_row = unique[int(row['unique_index'])]
        assert unique_row['text'] == row['text'] and unique_row['text_sha256'] == row['text_sha256']
        semantic_checks += 1

    schedule = np.load(OUT / 'SAMPLING-SCHEDULE.npy', allow_pickle=False)
    schedule_replay = np.random.default_rng(SAMPLER_SEED).integers(0, 4, size=(EPOCHS, 336), dtype=np.uint8)
    assert np.array_equal(schedule, schedule_replay)
    roots = list(rows(OUT / 'SAMPLING-ROOTS.jsonl'))
    family_index = {x['family_id']: int(x['schedule_index']) for x in roots}
    by_case_render = defaultdict(dict)
    for row in renderings:
        by_case_render[row['case_id']][int(row['rendering_id'])] = row
    for family in family_index:
        cases_in_family = [r for r in train if r['family_id'] == family]
        for epoch in range(EPOCHS):
            choice = int(schedule[epoch, family_index[family]])
            assert all(choice in by_case_render[r['case_id']] for r in cases_in_family)

    train_features = np.load(OUT / 'CASE-RENDERING-FEATURES.npy', mmap_mode='r')
    assert train_features.shape == (448, 4, 1536)
    scaler_file = np.load(OUT / 'TRAIN-SCALER.npz')
    flatten = np.asarray(train_features, dtype=np.float32).reshape(-1, 1536)
    mean, std = flatten.mean(0), np.maximum(flatten.std(0), 1e-5)
    assert np.array_equal(mean, scaler_file['mean']) and np.array_equal(std, scaler_file['std'])
    normalized = np.load(OUT / 'NORMALIZED-CASE-RENDERING-FEATURES.npy', mmap_mode='r')
    normalized_replay = ((np.asarray(train_features, dtype=np.float32) - mean) / std).astype(np.float32)
    assert np.array_equal(normalized, normalized_replay)
    fit = read(OUT / 'FIT-RECEIPT.json')
    ub09_fit = read(UB09 / 'FIT-SPEC-v02.json')
    assert fit['matches_ub09_initial_state'] and fit['initial_state_sha256'] == ub09_fit['initial_head_state_sha256']
    assert fit['optimizer_updates'] == 900 and fit['row_presentations'] == 100800
    assert fit['head_sha256'] == sha(OUT / 'candidate-head.pt')

    # Re-score all six unchanged DEV views from cached FF-UB-09 features in this process.
    old = np.load(UB09 / 'candidate-probabilities-v02.npy', mmap_mode='r')
    features = np.load(UB09 / 'candidate-features-v02.npy', mmap_mode='r')
    dev_x = np.asarray(features[[int(x['unique_index']) for x in dev]], dtype=np.float32)
    scaled = (dev_x - scaler_file['mean']) / scaler_file['std']
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    device = 'cuda' if torch.cuda.is_available() else 'cpu'
    head = ReplayHead().to(device)
    payload = torch.load(OUT / 'candidate-head.pt', map_location=device, weights_only=True)
    head.load_state_dict(payload['state'], strict=True)
    head.eval()
    positive_chunks = []
    with torch.inference_mode():
        for start in range(0, len(dev), 64):
            x = torch.as_tensor(scaled[start:start + 64], dtype=torch.float32, device=device)
            positive_chunks.append(head(x).softmax(-1).cpu().numpy())
    positive = np.concatenate(positive_chunks).astype(np.float32)
    compiler = frozen('compiler', UB07)
    compiled = np.asarray([compiler.apply_operator(positive[i], row['operator_id'])
                           for i, row in enumerate(dev)], dtype=np.float32)
    saved_positive = np.load(OUT / 'positive-probabilities.npy')
    saved_compiled = np.load(OUT / 'compiled-probabilities.npy')
    positive_delta = float(np.max(np.abs(positive - saved_positive)))
    compiled_delta = float(np.max(np.abs(compiled - saved_compiled)))
    assert positive_delta <= 1e-6 and compiled_delta <= 1e-6
    assert np.array_equal(positive.argmax(1), saved_positive.argmax(1))
    assert np.array_equal(compiled.argmax(1), saved_compiled.argmax(1))

    saved_metrics = read(OUT / 'METRICS.json')['condition_metrics']
    metric_checks = 0
    for condition, probs in (('NAME_AUGMENTED', compiled), ('UB09_CANDIDATE', np.asarray(old))):
        same(metric(dev, probs), saved_metrics[condition]['all_612'], condition + '.all')
        metric_checks += 1
        for view in VIEWS:
            ids = [i for i, row in enumerate(dev) if row['variant'] == view]
            same(metric([dev[i] for i in ids], probs[ids]), saved_metrics[condition]['by_view'][view], condition + '.' + view)
            metric_checks += 1

    paired_saved = read(OUT / 'PAIRED-DIAGNOSTICS.json')
    root_ids = sorted({x['root_id'] for x in dev if x['variant'] == 'base'})
    rows_by_root = defaultdict(dict)
    for row in dev:
        if row['variant'] in ('base', 'entity_swap'):
            rows_by_root[row['root_id']][row['variant']] = row
    truth_roots = sorted(r for r in root_ids if rows_by_root[r]['base']['label'] != rows_by_root[r]['entity_swap']['label'])
    paired_checks = 0
    paired_values = {}
    for condition, probs in (('NAME_AUGMENTED', compiled), ('UB09_CANDIDATE', np.asarray(old))):
        for group_name, selected in (('all_102_roots', root_ids), ('truth_changing_34_roots', truth_roots)):
            vals = pair_values(dev, probs, selected)
            paired_values[(condition, group_name)] = vals
            stored = paired_saved['by_condition'][condition][group_name]
            same(stored, vals, condition + '.' + group_name)
            summary_name = 'summary_all_102' if group_name == 'all_102_roots' else 'summary_truth_changing_34'
            summary = {k: sum(v[k] for v in vals.values()) for k in
                       ('both_views_correct', 'base_only_correct', 'swap_only_correct', 'both_wrong', 'prediction_changed')}
            same(paired_saved['by_condition'][condition][summary_name], summary, condition + '.' + summary_name)
            paired_checks += 1
    for group_name, selected in (('all_102_roots', root_ids), ('truth_changing_34_roots', truth_roots)):
        left = paired_values[('UB09_CANDIDATE', group_name)]
        right = paired_values[('NAME_AUGMENTED', group_name)]
        for si, score_name in enumerate(('mean_two_view_accuracy', 'both_views_correct')):
            expect = bootstrap([left[r][score_name] for r in selected], [right[r][score_name] for r in selected],
                               SEED + (1 if group_name == 'all_102_roots' else 2) + (0 if si == 0 else 10))
            got = paired_saved['paired_bootstrap']['comparisons'][group_name][score_name]
            same(got, expect, group_name + '.' + score_name + '.bootstrap')
            paired_checks += 1
    for vi, view in enumerate(VIEWS):
        ids_by_root = {r: next(i for i, x in enumerate(dev) if x['root_id'] == r and x['variant'] == view)
                       for r in sorted({x['root_id'] for x in dev if x['variant'] == view})}
        rr = sorted(ids_by_root)
        left = [float(np.argmax(old[ids_by_root[r]]) == int(dev[ids_by_root[r]]['label'])) for r in rr]
        right = [float(np.argmax(compiled[ids_by_root[r]]) == int(dev[ids_by_root[r]]['label'])) for r in rr]
        expect = bootstrap(left, right, SEED + 100 + vi)
        same(paired_saved['paired_bootstrap']['per_view_accuracy'][view], expect, view + '.per_view_bootstrap')
        paired_checks += 1

    # Replay selected encoder features inside the exact length-sorted batches from extraction.
    all_features = np.load(OUT / 'UNIQUE-FEATURES.npy', mmap_mode='r')
    new_indexes = [int(x['unique_index']) for x in rows(OUT / 'FEATURES-INDEX.jsonl')
                   if x['source'] == 'FRESH_FROZEN_ENCODER']
    assert len(new_indexes) == read(OUT / 'EXTRACTION.json')['new_name_texts_encoded']
    sample_positions = np.linspace(0, len(new_indexes) - 1, num=min(11, len(new_indexes)), dtype=int)
    sample_ids = sorted({new_indexes[int(i)] for i in sample_positions})
    samples = sample_reextract(sample_ids, unique, renderings, all_features)
    sample_max = max(x['max_feature_delta'] for x in samples)

    parent_after = {str(root): sha(root / 'RUN-MANIFEST.json') for root in (BASE, UB02, UB07, UB08, UB09)}
    assert parent_before == parent_after
    record = {
        'identity': 'FF-UB-10', 'status': 'PASS', 'fresh_process': True,
        'parent_run_manifest_hashes_before': parent_before,
        'parent_run_manifest_hashes_after': parent_after,
        'parent_artifacts_unchanged': True, 'protected_evaluation_opened': False,
        'held_name_disjointness_replays': len(pool),
        'input_name_rendering_semantic_replays': semantic_checks,
        'public_label_replays': semantic_checks,
        'schedule_replayed': True, 'sample_draws': int(schedule.size),
        'train_scaler_exact_replay': True,
        'fixed_head_init_matches_ub09': True,
        'fit_updates_and_presentations': [fit['optimizer_updates'], fit['row_presentations']],
        'independent_metric_replays': metric_checks,
        'paired_root_and_bootstrap_replays': paired_checks,
        'head_score_max_abs_deltas': {'positive': positive_delta, 'compiled': compiled_delta},
        'sample_feature_reextracts': samples,
        'sample_feature_max_abs_delta': sample_max,
        'argmax_predictions_exact': True,
        'new_dev_features_encoded': 0,
        'new_worlds_generated': False,
    }
    write(OUT / 'REPLAY.json', record)
    print('REPLAY_PASS', {'semantic': semantic_checks, 'metrics': metric_checks,
                          'paired': paired_checks, 'score_delta': compiled_delta,
                          'sample_feature_delta': sample_max}, flush=True)


if __name__ == '__main__':
    main()
