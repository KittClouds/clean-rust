"""Replay the frozen UB12 head and run predeclared component interventions."""
from collections import defaultdict

import numpy as np
import torch
from torch import nn
import time

from common import *


class EvidenceHead(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(1536, 64), nn.GELU(),
                                 nn.Dropout(0.1), nn.Linear(64, 3))

    def forward(self, value):
        return self.net(value)


def predict_head(head, features, mean, std):
    values = torch.as_tensor(features, dtype=torch.float32, device='cuda')
    mean_t = torch.as_tensor(mean, dtype=torch.float32, device='cuda')
    std_t = torch.as_tensor(std, dtype=torch.float32, device='cuda')
    with torch.inference_mode():
        logits = head((values - mean_t) / std_t)
        probs = torch.softmax(logits, dim=-1)
    return logits.cpu().numpy(), probs.cpu().numpy()


def bootstrap_ci(values, seed):
    values = np.asarray(values, dtype=np.float64)
    rng = np.random.default_rng(seed)
    picks = rng.integers(0, len(values), size=(5000, len(values)))
    draws = values[picks].mean(axis=1)
    return {'estimate': float(values.mean()), 'lo95': float(np.quantile(draws, .025)),
            'hi95': float(np.quantile(draws, .975)), 'families': len(values)}


def verify_parent_cache(panel_rows, our_pooled):
    manifest = read(PANEL / 'RUN-MANIFEST.json')
    assert sha(PANEL / 'RUN-MANIFEST.json') == PANEL_RUN_SHA256
    required = ('FEATURES.npy', 'UNIQUE-TEXTS.jsonl')
    for name in required:
        digest = manifest['files'].get(name)
        assert digest and sha(PANEL / name) == digest, ('parent cache seal', name)
    parent_unique = list(rows(PANEL / 'UNIQUE-TEXTS.jsonl'))
    parent_features = np.load(PANEL / 'FEATURES.npy', mmap_mode='r')
    parent_by_index = {row['unique_index']: row['text'] for row in parent_unique}
    deltas = []
    for row in panel_rows:
        parent_index = int(row['parent_cache_unique_index'])
        assert parent_by_index[parent_index] == row['text'], row['case_id']
        our_index = int(row['unique_index'])
        delta = float(np.max(np.abs(our_pooled[our_index] - parent_features[parent_index])))
        deltas.append({'case_id': row['case_id'], 'style': row['style'],
                       'kind': row['kind'], 'contract': row['contract'],
                       'parent_cache_unique_index': parent_index,
                       'ledger_unique_index': our_index, 'max_abs_delta': delta})
    maximum = max(item['max_abs_delta'] for item in deltas)
    assert maximum <= 1e-4, ('parent feature replay tolerance exceeded', maximum)
    return {'parent_feature_sha256': manifest['files']['FEATURES.npy'],
            'parent_unique_sha256': manifest['files']['UNIQUE-TEXTS.jsonl'],
            'text_rows_exact': True, 'rows_compared': len(deltas),
            'maximum_feature_abs_delta': maximum, 'tolerance': 1e-4,
            'per_row': deltas}


def load_parent_argmax(panel_rows):
    """Join one sealed parent UB12 probability row per panel case."""
    manifest = read(PANEL / 'RUN-MANIFEST.json')
    assert sha(PANEL / 'RUN-MANIFEST.json') == PANEL_RUN_SHA256
    candidates = [PANEL / 'PREDICTIONS.jsonl', PANEL / 'UB12-PREDICTIONS.jsonl']
    prediction_file = next((path for path in candidates if path.exists()), None)
    if prediction_file is None:
        raise FileNotFoundError('sealed parent UB12 panel predictions file not found')
    digest = manifest['files'].get(prediction_file.name)
    assert digest and sha(prediction_file) == digest, 'parent prediction file seal mismatch'
    parent_rows = list(rows(prediction_file))
    filtered = {}
    for value in parent_rows:
        estimates = value.get('estimates', {})
        estimate = estimates.get('UB12', {}) if isinstance(estimates, dict) else {}
        arm = value.get('arm', value.get('model', value.get('readout')))
        if not estimate and arm is not None and str(arm).upper() not in ('UB12', 'FF-UB-12'):
            continue
        probabilities = (estimate.get('probabilities') or
                         value.get('probabilities', value.get('probability')))
        if probabilities is None:
            continue
        case_id = value.get('case_id')
        if case_id is None:
            continue
        if isinstance(probabilities, dict):
            probabilities = [probabilities[k] for k in ('TRUE', 'FALSE', 'UNKNOWN')]
        argmax = int(np.argmax(np.asarray(probabilities, dtype=np.float64)))
        stored_prediction = estimate.get('prediction', value.get('prediction'))
        if stored_prediction is not None:
            if isinstance(stored_prediction, str):
                stored_prediction = {'TRUE': 0, 'FALSE': 1, 'UNKNOWN': 2}[stored_prediction.upper()]
            assert int(stored_prediction) == argmax, ('parent probability/prediction mismatch', case_id)
        filtered[case_id] = argmax
    expected_ids = {row['case_id'] for row in panel_rows}
    if set(filtered) != expected_ids:
        raise AssertionError(('parent prediction join mismatch', prediction_file,
                              len(filtered), len(expected_ids),
                              len(expected_ids - set(filtered)), len(set(filtered) - expected_ids)))
    result = {row['case_id']: filtered[row['case_id']] for row in panel_rows}
    return {'prediction_file': prediction_file.name,
            'prediction_sha256': digest, 'manifest_bound': True, 'rows': len(result),
            'argmax_by_case_id': result}


def main():
    check_data_freeze()
    verify_inputs()
    plan = check_plan()
    assert sha(UB12 / 'candidate-head.pt') == read(UB12 / 'RUN-MANIFEST.json')['files']['candidate-head.pt']
    assert sha(UB12 / 'TRAIN-SCALER.npz') == read(UB12 / 'RUN-MANIFEST.json')['files']['TRAIN-SCALER.npz']
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    bundle = torch.load(UB12 / 'candidate-head.pt', map_location='cpu', weights_only=True)
    head = EvidenceHead()
    head.load_state_dict(bundle['state'])
    assert sum(parameter.numel() for parameter in head.parameters()) == 98563
    head.eval().to('cuda')
    scaler = np.load(UB12 / 'TRAIN-SCALER.npz')
    mean, std = scaler['mean'], scaler['std']
    assert np.isfinite(mean).all() and np.isfinite(std).all() and np.all(std > 0)
    q = np.load(OUT / 'POOL-Q.npy', mmap_mode='r')
    fact = np.load(OUT / 'POOL-FACT.npy', mmap_mode='r')
    closure = np.load(OUT / 'POOL-CLOSURE.npy', mmap_mode='r')
    control = np.load(OUT / 'POOL-CONTROL-FACT.npy', mmap_mode='r')
    pooled = np.load(OUT / 'PRODUCTION-Q-E.npy', mmap_mode='r')
    panel_rows = list(rows(OUT / 'PANEL-EVAL-INPUTS.jsonl'))
    assert len(panel_rows) == 480
    parent_cache = verify_parent_cache(panel_rows, pooled)
    parent_predictions = load_parent_argmax(panel_rows)
    index_by_key = {(row['family_id'], row['style'], row['kind'], row['contract']): row
                    for row in panel_rows}
    panel_index_by_case = {row['case_id']: i for i, row in enumerate(panel_rows)}
    assert len(index_by_key) == len(panel_rows)
    feature_errors = []
    base_features = []
    variants = []
    metadata = []
    for row in panel_rows:
        idx = int(row['unique_index'])
        reconstructed = np.concatenate((q[idx], 0.5 * fact[idx] + 0.5 * closure[idx]))
        delta = float(np.max(np.abs(reconstructed - pooled[idx])))
        feature_errors.append(delta)
        assert delta <= 1e-6, ('production pooling reconstruction', row['case_id'], delta)
        base_features.append(np.asarray(pooled[idx], dtype=np.float32))
        opposite = 'partial' if row['contract'] == 'complete' else 'complete'
        donor = index_by_key[(row['family_id'], row['style'], row['kind'], opposite)]
        donor_idx = int(donor['unique_index'])
        base = np.asarray(pooled[idx], dtype=np.float32)
        q_part = np.asarray(q[idx], dtype=np.float32)
        fact_part = np.asarray(fact[idx], dtype=np.float32)
        closure_part = np.asarray(closure[idx], dtype=np.float32)
        control_part = np.asarray(control[idx], dtype=np.float32)
        donor_closure = np.asarray(closure[donor_idx], dtype=np.float32)
        donor_control = np.asarray(control[donor_idx], dtype=np.float32)
        counterpart_closure = np.concatenate((q_part, 0.5 * fact_part + 0.5 * donor_closure))
        full_counterpart = np.asarray(pooled[donor_idx], dtype=np.float32)
        unrelated_delta = base.copy()
        unrelated_delta[768:] += 0.5 * (donor_control - control_part)
        candidates = [other for other in panel_rows
                      if other['family_id'] != row['family_id']
                      and other['style'] == row['style'] and other['kind'] == row['kind']
                      and other['contract'] == row['contract']
                      and other['regions'] == row['regions']]
        assert candidates
        sham_donor = min(candidates, key=lambda other: stable([row['case_id'], other['case_id']]))
        sham_closure = np.asarray(closure[int(sham_donor['unique_index'])], dtype=np.float32)
        unrelated_family = np.concatenate((q_part, 0.5 * fact_part + 0.5 * sham_closure))
        for name, value, donor_row in (
            ('counterpart_closure', counterpart_closure, donor),
            ('full_counterpart', full_counterpart, donor),
            ('unrelated_token_delta', unrelated_delta, donor),
            ('unrelated_family_closure', unrelated_family, sham_donor)):
            variants.append(value)
            metadata.append({'source': row, 'variant': name, 'donor': donor_row,
                             'base_feature': base, 'recipient_index': idx,
                             'donor_index': int(donor_row['unique_index'])})
    torch.cuda.reset_peak_memory_stats()
    started = time.perf_counter()
    variant_logits, variant_probs = predict_head(head, np.asarray(variants), mean, std)
    base_logits, base_probs = predict_head(head, np.asarray(base_features), mean, std)
    base_lookup = {}
    for i, row in enumerate(panel_rows):
        pred = int(base_probs[i].argmax())
        base_lookup[row['case_id']] = pred
    baseline_rows = []
    for i, row in enumerate(panel_rows):
        baseline_rows.append({
            'case_id': row['case_id'], 'pair_id': row['pair_id'],
            'family_id': row['family_id'], 'root_id': row['root_id'],
            'style': row['style'], 'kind': row['kind'], 'contract': row['contract'],
            'target': int(row['label']), 'prediction': int(base_probs[i].argmax()),
            'logits': [float(x) for x in base_logits[i]],
            'probabilities': [float(x) for x in base_probs[i]],
            'max_probability': float(base_probs[i].max()),
            'text_sha256': bytes_sha(row['text'].encode('utf-8')),
            'parent_argmax': int(parent_predictions['argmax_by_case_id'][row['case_id']]),
            'parent_argmax_matches': int(base_probs[i].argmax()) == int(
                parent_predictions['argmax_by_case_id'][row['case_id']])})
    assert all(r['parent_argmax_matches'] for r in baseline_rows), 'UB12 parent argmax mismatch'
    result_rows = []
    for i, item in enumerate(metadata):
        row = item['source']
        base_i = panel_index_by_case[row['case_id']]
        base_probability = base_probs[base_i]
        probs = variant_probs[i]
        logits = variant_logits[i]
        delta = variants[i] - base_features[base_i]
        recipient_label = int(row['label'])
        donor_label = int(item['donor']['label'])
        matched_opposite = item['variant'] in ('counterpart_closure', 'full_counterpart')
        expected_label = donor_label if matched_opposite else recipient_label
        result_rows.append({
            'case_id': row['case_id'], 'pair_id': row['pair_id'],
            'family_id': row['family_id'], 'root_id': row['root_id'],
            'style': row['style'], 'kind': row['kind'], 'contract': row['contract'],
            'target': recipient_label, 'recipient_label': recipient_label,
            'donor_label': donor_label, 'expected_prediction_label': expected_label,
            'evaluation_target_basis': ('matched_opposite_contract_donor'
                                        if matched_opposite else 'recipient_truth_for_control'),
            'variant': item['variant'],
            'donor_case_id': item['donor']['case_id'],
            'base_prediction': int(base_probability.argmax()),
            'variant_prediction': int(probs.argmax()),
            'baseline_matches_recipient_label': int(base_probability.argmax()) == recipient_label,
            'matches_expected_prediction_label': int(probs.argmax()) == expected_label,
            'base_logits': [float(x) for x in base_logits[base_i]],
            'variant_logits': [float(x) for x in logits],
            'logit_delta': [float(x) for x in (logits - base_logits[base_i])],
            'target_logit_delta': float(logits[recipient_label] - base_logits[base_i][recipient_label]),
            'expected_logit_delta': float(logits[expected_label] - base_logits[base_i][expected_label]),
            'base_probabilities': [float(x) for x in base_probability],
            'variant_probabilities': [float(x) for x in probs],
            'probability_delta': [float(x) for x in (probs - base_probability)],
            'target_probability_delta': float(probs[recipient_label] - base_probability[recipient_label]),
            'expected_probability_delta': float(probs[expected_label] - base_probability[expected_label]),
            'max_probability_delta': float(probs.max() - base_probability.max()),
            'argmax_changed': int(probs.argmax()) != int(base_probability.argmax()),
            'feature_update_rms': float(np.sqrt(np.mean(delta.astype(np.float64) ** 2))),
            'feature_update_l2': float(np.linalg.norm(delta.astype(np.float64))),
            'evidence_update_l2': float(np.linalg.norm(delta[768:].astype(np.float64))),
            'q_update_l2': float(np.linalg.norm(delta[:768].astype(np.float64))),
            'text_sha256': bytes_sha(row['text'].encode('utf-8'))})
    assert len(result_rows) == 1920
    jsonl(OUT / 'PANEL-HEAD-PREDICTIONS.jsonl', baseline_rows)
    jsonl(OUT / 'INTERVENTIONS.jsonl', result_rows)
    jsonl(OUT / 'INTERVENTION-ERRORS.jsonl', [r for r in result_rows
                                              if not r['matches_expected_prediction_label']])
    summary = summarize_interventions(result_rows)
    scaler_report = {'dimensions': int(len(std)), 'finite': bool(np.isfinite(std).all()),
                     'zero_std_dimensions': int(np.count_nonzero(std == 0)),
                     'std_min': float(std.min()), 'std_max': float(std.max()),
                     'std_ratio_max_min': float(std.max() / std.min()),
                     'invertible_diagonal_transform': bool(np.all(std > 0)),
                     'note': 'Invertible affine standardization alone does not erase mathematical information.'}
    write(OUT / 'INTERVENTION-METRICS.json', {
        'identity': 'FF-UB-14-INFORMATION-LEDGER',
        'status': 'FROZEN_UB12_READOUT_COMPONENT_INTERVENTIONS_SCORED',
        'panel_rows': len(panel_rows), 'intervention_rows': len(result_rows),
        'base_accuracy': float(np.mean([r['prediction'] == r['target'] for r in baseline_rows])),
        'base_confusion_true_rows_pred_columns': confusion(baseline_rows),
        'summary': summary,
        'paired_family_cis': paired_cis(result_rows),
        'pooled_reconstruction_max_abs_delta': max(feature_errors),
        'parent_cache_instrumentation': parent_cache,
        'parent_argmax_rows': len(baseline_rows), 'parent_argmax_mismatches': 0,
        'train_scaler_condition': scaler_report,
        'head_sha256': sha(UB12 / 'candidate-head.pt'),
        'scaler_sha256': sha(UB12 / 'TRAIN-SCALER.npz'),
        'source_head_and_scaler_unchanged': True,
        'elapsed_seconds': time.perf_counter() - started,
        'cuda_peak_allocated_bytes': torch.cuda.max_memory_allocated(),
        'off_manifold_note': plan['readout_interventions']['off_manifold_caveat'],
        'protected_evaluation_opened': False})
    print('INTERVENTIONS_COMPLETE', len(result_rows), 'component updates', flush=True)


def confusion(rows_for_summary):
    cm = [[0, 0, 0] for _ in range(3)]
    for row in rows_for_summary:
        cm[int(row['target'])][int(row['prediction'])] += 1
    return cm


def summarize_interventions(rows_for_summary):
    grouped = defaultdict(list)
    for row in rows_for_summary:
        grouped[(row['variant'], row['style'], row['kind'])].append(row)
    output = {}
    for key, values in grouped.items():
        name = ':'.join(key)
        output[name] = {
            'rows': len(values),
            'argmax_changed_rate': float(np.mean([r['argmax_changed'] for r in values])),
            'mean_absolute_probability_change': float(np.mean([
                np.mean(np.abs(r['probability_delta'])) for r in values])),
            'mean_target_probability_change': float(np.mean([
                r['target_probability_delta'] for r in values])),
            'mean_target_logit_change': float(np.mean([r['target_logit_delta'] for r in values])),
            'mean_expected_probability_change': float(np.mean([
                r['expected_probability_delta'] for r in values])),
            'mean_expected_logit_change': float(np.mean([
                r['expected_logit_delta'] for r in values])),
            'expected_label_accuracy': float(np.mean([
                r['matches_expected_prediction_label'] for r in values])),
            'baseline_recipient_label_accuracy': float(np.mean([
                r['baseline_matches_recipient_label'] for r in values])),
            'mean_absolute_logit_change': float(np.mean([
                np.mean(np.abs(r['logit_delta'])) for r in values])),
            'mean_max_probability_change': float(np.mean([
                r['max_probability_delta'] for r in values])),
            'mean_feature_update_rms': float(np.mean([r['feature_update_rms'] for r in values])),
            'mean_feature_update_l2': float(np.mean([r['feature_update_l2'] for r in values])),
            'mean_evidence_update_l2': float(np.mean([r['evidence_update_l2'] for r in values])),
            'mean_q_update_l2': float(np.mean([r['q_update_l2'] for r in values]))}
    return output


def paired_cis(rows_for_summary):
    result = {}
    for variant in ('counterpart_closure', 'full_counterpart',
                    'unrelated_token_delta', 'unrelated_family_closure'):
        for style in ('direct', 'paraphrase'):
            for kind in ('unlisted_holder', 'positive_fact_control'):
                selected = [r for r in rows_for_summary
                            if r['variant'] == variant and r['style'] == style and r['kind'] == kind]
                by_family = defaultdict(dict)
                for row in selected:
                    by_family[row['family_id']][row['contract']] = row
                complete = [pair.get('complete', {}) for _, pair in sorted(by_family.items())]
                partial = [pair.get('partial', {}) for _, pair in sorted(by_family.items())]
                if variant in ('counterpart_closure', 'full_counterpart') and kind == 'unlisted_holder':
                    complete_to_partial = [float(row.get('variant_prediction') ==
                                                 row.get('donor_label')) for row in complete]
                    partial_to_complete = [float(row.get('variant_prediction') ==
                                                 row.get('donor_label')) for row in partial]
                    both = [float(a == 1.0 and b == 1.0)
                            for a, b in zip(complete_to_partial, partial_to_complete)]
                    sorted_pairs = [pair for _, pair in sorted(by_family.items())]
                    baseline_qualified_complete = [float(
                        pair.get('complete', {}).get('base_prediction') == 1 and a == 1.0)
                        for pair, a in zip(sorted_pairs, complete_to_partial)]
                    baseline_qualified_partial = [float(
                        pair.get('partial', {}).get('base_prediction') == 2 and b == 1.0)
                        for pair, b in zip(sorted_pairs, partial_to_complete)]
                    baseline_qualified = [float(
                        pair.get('complete', {}).get('base_prediction') == 1 and
                        pair.get('partial', {}).get('base_prediction') == 2 and
                        a == 1.0 and b == 1.0)
                        for pair, a, b in zip(sorted_pairs,
                                              complete_to_partial, partial_to_complete)]
                    for metric, values in (
                        ('complete_to_partial_expected_label', complete_to_partial),
                        ('partial_to_complete_expected_label', partial_to_complete),
                        ('baseline_qualified_complete_to_partial', baseline_qualified_complete),
                        ('baseline_qualified_partial_to_complete', baseline_qualified_partial),
                        ('counterfactual_both_directions_correct', both),
                        ('baseline_qualified_both_directions_correct', baseline_qualified)):
                        key = f'{variant}:{style}:{kind}:{metric}'
                        result[key] = bootstrap_ci(values, SEED + stable(key) % 100000)
                elif variant in ('counterpart_closure', 'full_counterpart'):
                    both = [float(pair.get('complete', {}).get('matches_expected_prediction_label')
                                  and pair.get('partial', {}).get('matches_expected_prediction_label'))
                            for _, pair in sorted(by_family.items())]
                    baseline_qualified = [float(
                        pair.get('complete', {}).get('base_prediction') == 0 and
                        pair.get('partial', {}).get('base_prediction') == 0 and
                        both_value == 1.0)
                        for (_, pair), both_value in zip(sorted(by_family.items()), both)]
                    for metric, values in (
                        ('counterfactual_true_control_both_correct', both),
                        ('baseline_qualified_true_control_both_correct', baseline_qualified)):
                        key = f'{variant}:{style}:{kind}:{metric}'
                        result[key] = bootstrap_ci(values, SEED + stable(key) % 100000)
                elif variant == 'unrelated_family_closure' and kind == 'unlisted_holder':
                    values = [float(np.mean([
                        pair.get('complete', {}).get('matches_expected_prediction_label'),
                        pair.get('partial', {}).get('matches_expected_prediction_label')]))
                              for _, pair in sorted(by_family.items())]
                    key = f'{variant}:{style}:{kind}:same_contract_truth_preserved'
                    result[key] = bootstrap_ci(values, SEED + stable(key) % 100000)
                else:
                    per_family = [float(np.mean([
                        pair.get('complete', {}).get('base_prediction') ==
                        pair.get('complete', {}).get('variant_prediction'),
                        pair.get('partial', {}).get('base_prediction') ==
                        pair.get('partial', {}).get('variant_prediction')]))
                        for _, pair in sorted(by_family.items())]
                    metric = 'true_control_argmax_stability' if kind == 'positive_fact_control' else 'argmax_stability'
                    key = f'{variant}:{style}:{kind}:{metric}'
                    result[key] = bootstrap_ci(per_family, SEED + stable(key) % 100000)
    return result


if __name__ == '__main__':
    main()
