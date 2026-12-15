"""Fit fixed TRAIN-only linear probes and score unseen grouped families."""
from collections import Counter, defaultdict
import time

import numpy as np
import torch
import torch.nn.functional as F

from common import *

TOKEN_SURFACES = SURFACES[:-1]
SURFACE_INDEX = {name: index for index, name in enumerate(TOKEN_SURFACES)}
TASK_CLASS_NAMES = {'completeness_bit': ['partial', 'complete'],
                    'observable_label': ['TRUE', 'FALSE', 'UNKNOWN']}


def cue_rows():
    return {row['unique_index']: row for row in rows(OUT / 'TOKEN-DIAGNOSTICS.jsonl')}


def cue_vector(diag):
    return np.asarray([diag['tokens'], diag['question_start'], diag['inventory_start'],
                       diag['inventory_tokens'], diag['closure_start'], diag['closure_tokens'],
                       diag['marker_start'], diag['candidate_fact_start']], dtype=np.float64)


def index_rows():
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    by_text = {item['text']: item['unique_index'] for item in unique}
    fit = list(rows(OUT / 'CASE-INPUTS.jsonl'))
    panel = list(rows(OUT / 'PANEL-EVAL-INPUTS.jsonl'))
    for row in fit:
        row['dataset_split'] = row['split']
    for row in panel:
        row['unique_index'] = by_text[row['text']]
        row['dataset_split'] = 'PANEL'
    return fit + panel


def feature_matrix(rows_for_fit, depth, surface, features, pooled, diagnostics):
    ids = np.asarray([row['unique_index'] for row in rows_for_fit], dtype=np.int64)
    if surface == 'production_q_e':
        assert depth == 24
        return np.asarray(pooled[ids], dtype=np.float64)
    return np.asarray(features[DEPTHS.index(depth), SURFACE_INDEX[surface], ids],
                      dtype=np.float64)


def target_values(rows_for_fit, task):
    key = 'completeness_bit' if task == 'completeness_bit' else 'label'
    return np.asarray([row[key] for row in rows_for_fit], dtype=np.int64)


def fit_probe(x_raw, y, task):
    classes = np.asarray([0, 1] if task == 'completeness_bit' else [0, 1, 2], dtype=np.int64)
    counts = np.bincount(y, minlength=len(classes))
    assert np.all(counts > 0), counts
    mean = x_raw.mean(axis=0)
    std = np.maximum(x_raw.std(axis=0), 1e-5)
    x = np.asarray((x_raw - mean) / std, dtype=np.float64)
    torch.set_num_threads(4)
    xx = torch.as_tensor(x, dtype=torch.float64, device='cpu')
    yy = torch.as_tensor(y, dtype=torch.long, device='cpu')
    weights = len(y) / (len(classes) * counts.astype(np.float64))
    class_weight = torch.as_tensor(weights, dtype=torch.float64, device='cpu')
    weight = torch.nn.Parameter(torch.zeros((len(classes), x.shape[1]), dtype=torch.float64))
    bias = torch.nn.Parameter(torch.zeros(len(classes), dtype=torch.float64))
    optimizer = torch.optim.LBFGS([weight, bias], lr=1.0, max_iter=250,
                                  max_eval=320, tolerance_grad=1e-8,
                                  tolerance_change=1e-10, history_size=30,
                                  line_search_fn='strong_wolfe')
    calls = [0]

    def closure():
        optimizer.zero_grad(set_to_none=True)
        logits = xx @ weight.t() + bias
        per_row = F.cross_entropy(logits, yy, reduction='none')
        objective = (class_weight[yy] * per_row).sum() / class_weight[yy].sum()
        objective = objective + 0.5 * torch.sum(weight * weight)
        objective.backward()
        calls[0] += 1
        return objective

    initial_loss = float(closure().detach())
    started = time.perf_counter()
    optimizer.step(closure)
    optimizer.zero_grad(set_to_none=True)
    final_logits = xx @ weight.t() + bias
    final_objective = ((class_weight[yy] * F.cross_entropy(
        final_logits, yy, reduction='none')).sum() / class_weight[yy].sum() +
        0.5 * torch.sum(weight * weight))
    final_loss = float(final_objective.detach())
    final_objective.backward()
    gradient_l2 = float(torch.sqrt(sum(
        torch.sum(parameter.grad * parameter.grad)
        for parameter in (weight, bias))).detach())
    train_prediction = classes[final_logits.detach().numpy().argmax(axis=1)]
    train_cm = np.zeros((len(classes), len(classes)), dtype=np.int64)
    for actual, predicted in zip(y, train_prediction):
        train_cm[int(actual), int(predicted)] += 1
    train_recall = [float(train_cm[i, i] / train_cm[i].sum())
                    for i in range(len(classes))]
    state = optimizer.state[weight]
    return {'mean': mean, 'std': std, 'weight': weight.detach().numpy().copy(),
            'bias': bias.detach().numpy().copy(), 'classes': classes,
            'train_counts': counts.tolist(), 'class_weights': weights.tolist(),
            'initial_objective': initial_loss, 'final_objective': final_loss,
            'lbfgs_iterations': int(state.get('n_iter', 0)),
            'iteration_budget_exhausted': int(state.get('n_iter', 0)) >= 250,
            'final_gradient_l2': gradient_l2,
            'gradient_tolerance': 1e-8,
            'gradient_tolerance_met': gradient_l2 <= 1e-8,
            'train_accuracy': float(np.mean(y == train_prediction)),
            'train_balanced_accuracy': float(np.mean(train_recall)),
            'train_confusion_true_rows_pred_columns': train_cm.tolist(),
            'objective_calls': calls[0], 'seconds': time.perf_counter() - started,
            'optimizer': ('Torch CPU FP64 full-batch LBFGS; weighted mean CE + '
                          '0.5*||W||^2; intercept unpenalized; max_iter=250')}


def predict(model, x_raw):
    x = np.asarray((x_raw - model['mean']) / model['std'], dtype=np.float64)
    logits = x @ model['weight'].T + model['bias']
    shifted = logits - logits.max(axis=1, keepdims=True)
    exps = np.exp(shifted)
    probabilities = exps / exps.sum(axis=1, keepdims=True)
    predicted = model['classes'][probabilities.argmax(axis=1)]
    return logits, probabilities, predicted


def classification_metrics(y, predicted, probabilities, classes):
    cm = np.zeros((len(classes), len(classes)), dtype=np.int64)
    for actual, guess in zip(y, predicted):
        cm[int(actual), int(guess)] += 1
    recalls = [float(cm[i, i] / cm[i].sum()) if cm[i].sum() else None
               for i in range(len(classes))]
    precision = [float(cm[i, i] / cm[:, i].sum()) if cm[:, i].sum() else 0.0
                 for i in range(len(classes))]
    f1 = []
    for i in range(len(classes)):
        den = precision[i] + (recalls[i] or 0.0)
        f1.append(2 * precision[i] * (recalls[i] or 0.0) / den if den else 0.0)
    chosen = probabilities[np.arange(len(y)), [list(classes).index(int(v)) for v in y]]
    return {'rows': len(y), 'accuracy': float(np.mean(y == predicted)),
            'balanced_accuracy': float(np.mean(recalls)), 'macro_f1': float(np.mean(f1)),
            'confusion_true_rows_pred_columns': cm.tolist(),
            'recall_by_class': recalls, 'precision_by_class': precision,
            'mean_true_class_probability': float(chosen.mean()),
            'support': np.bincount(y, minlength=len(classes)).tolist()}


def bootstrap_ci(values, seed):
    values = np.asarray(values, dtype=np.float64)
    if len(values) == 0:
        return {'estimate': None, 'lo95': None, 'hi95': None, 'families': 0}
    rng = np.random.default_rng(seed)
    picks = rng.integers(0, len(values), size=(5000, len(values)))
    samples = values[picks].mean(axis=1)
    return {'estimate': float(values.mean()),
            'lo95': float(np.quantile(samples, 0.025)),
            'hi95': float(np.quantile(samples, 0.975)), 'families': len(values)}


def pair_metrics(rows_for_split, predictions, task, split_name, model_key):
    lookup = {row['case_id']: int(pred) for row, pred in zip(rows_for_split, predictions)}
    by_pair = defaultdict(dict)
    for row in rows_for_split:
        by_pair[(row['family_id'], row['style'], row['kind'])][row['contract']] = row
    grouped = defaultdict(list)
    for (family_id, style, kind), pair in by_pair.items():
        if set(pair) != {'complete', 'partial'}:
            continue
        complete, partial = pair['complete'], pair['partial']
        p_complete, p_partial = lookup[complete['case_id']], lookup[partial['case_id']]
        if task == 'completeness_bit':
            value = float(p_complete == 1 and p_partial == 0)
            metric = 'both_contract_bits_correct'
        elif kind == 'unlisted_holder':
            value = float(p_complete == 1 and p_partial == 2)
            metric = 'false_to_unknown_pair_exact'
        else:
            value = float(p_complete == 0 and p_partial == 0)
            metric = 'true_control_pair_preserved'
        grouped[(style, metric)].append((family_id, value))
    result = {}
    for (style, metric), entries in grouped.items():
        by_family = defaultdict(list)
        for family_id, value in entries:
            by_family[family_id].append(value)
        values = [float(np.mean(v)) for _, v in sorted(by_family.items())]
        key = f'{style}:{metric}'
        result[key] = bootstrap_ci(values, SEED + stable([model_key, split_name, key]) % 100000)
    return result


def encode_row_prediction(row, task, model_key, depth, surface, logits, probs, pred):
    target = row['completeness_bit'] if task == 'completeness_bit' else row['label']
    return {'model_key': model_key, 'task': task, 'depth': depth,
            'surface': surface, 'split': row['dataset_split'],
            'case_id': row['case_id'], 'pair_id': row['pair_id'],
            'family_id': row['family_id'], 'root_id': row['root_id'],
            'style': row['style'], 'kind': row['kind'], 'contract': row['contract'],
            'target': int(target), 'prediction': int(pred),
            'logits': [float(v) for v in logits],
            'probabilities': [float(v) for v in probs],
            'text_sha256': bytes_sha(row['text'].encode('utf-8'))}


def main():
    check_data_freeze()
    extraction = read(OUT / 'EXTRACTION.json')
    for name, digest in extraction['files_sha256'].items():
        assert sha(OUT / name) == digest
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    pooled = np.load(OUT / 'PRODUCTION-Q-E.npy', mmap_mode='r')
    rows_all = index_rows()
    diagnostics_by_id = cue_rows()
    train = [row for row in rows_all if row['dataset_split'] == 'TRAIN']
    assert len(train) == 576 and len({r['family_id'] for r in train}) == 72
    eval_rows = [row for row in rows_all if row['dataset_split'] in ('DEV', 'HOLDOUT', 'PANEL')]
    surfaces = [(depth, surface) for depth in DEPTHS for surface in TOKEN_SURFACES]
    surfaces.append((24, 'production_q_e'))
    descriptors = [(depth, surface, task) for depth, surface in surfaces
                   for task in PROBE_TASKS]
    descriptors.extend([(None, 'length_position_cues', task) for task in PROBE_TASKS])
    assert len(descriptors) == 60
    weights_to_save = {}
    model_receipts, prediction_rows, error_rows = [], [], []
    metrics = {}
    for depth, surface, task in descriptors:
        model_key = f"d{depth if depth is not None else 0:02d}_{surface}_{task}"
        if surface == 'length_position_cues':
            x_train = np.stack([cue_vector(diagnostics_by_id[r['unique_index']]) for r in train])
        else:
            x_train = feature_matrix(train, depth, surface, features, pooled, diagnostics_by_id)
        y_train = target_values(train, task)
        model = fit_probe(x_train, y_train, task)
        weights_to_save[model_key + '_mean'] = model['mean']
        weights_to_save[model_key + '_std'] = model['std']
        weights_to_save[model_key + '_weight'] = model['weight']
        weights_to_save[model_key + '_bias'] = model['bias']
        weights_to_save[model_key + '_classes'] = model['classes']
        receipt = {k: v for k, v in model.items() if k not in ('mean', 'std', 'weight', 'bias', 'classes')}
        receipt.update({'model_key': model_key, 'depth': depth, 'surface': surface,
                        'task': task, 'feature_width': int(x_train.shape[1]),
                        'class_names': TASK_CLASS_NAMES[task],
                        'train_families': 72, 'train_rows': len(train)})
        model_receipts.append(receipt)
        model_metrics = {}
        for split_name in ('DEV', 'HOLDOUT', 'PANEL'):
            selected = [row for row in eval_rows if row['dataset_split'] == split_name]
            if not selected:
                continue
            if surface == 'length_position_cues':
                x_eval = np.stack([cue_vector(diagnostics_by_id[r['unique_index']]) for r in selected])
            else:
                x_eval = feature_matrix(selected, depth, surface, features, pooled, diagnostics_by_id)
            logits, probs, pred = predict(model, x_eval)
            y = target_values(selected, task)
            model_metrics[split_name] = classification_metrics(y, pred, probs, model['classes'])
            model_metrics[split_name]['paired_family_metrics'] = pair_metrics(
                selected, pred, task, split_name, model_key)
            for i, row in enumerate(selected):
                out = encode_row_prediction(row, task, model_key, depth, surface,
                                            logits[i], probs[i], pred[i])
                prediction_rows.append(out)
                if split_name in ('HOLDOUT', 'PANEL') and int(pred[i]) != int(y[i]):
                    error_rows.append(out)
        metrics[model_key] = model_metrics
        print('PROBE', model_key, 'iter', model['lbfgs_iterations'],
              'fit_s', round(model['seconds'], 2), flush=True)
    np.savez_compressed(OUT / 'PROBE-WEIGHTS.npz', **weights_to_save)
    jsonl(OUT / 'PROBE-RECEIPTS.jsonl', model_receipts)
    jsonl(OUT / 'PROBE-PREDICTIONS.jsonl', prediction_rows)
    jsonl(OUT / 'PROBE-ERRORS.jsonl', error_rows)
    write(OUT / 'PROBE-METRICS.json', {
        'identity': 'FF-UB-14-INFORMATION-LEDGER',
        'status': 'FIXED_TRAIN_ONLY_LINEAR_PROBES_SCORED',
        'models': metrics,
        'train_rows': len(train), 'train_families': 72,
        'evaluation_rows': {'DEV': 192, 'HOLDOUT': 192, 'PANEL': 480},
        'bootstrap': {'unit': 'family', 'replicates': 5000, 'seed': SEED,
                      'interval': 'percentile 2.5%,97.5%; pair outcomes only'},
        'no_panel_fit_or_tuning': True, 'protected_evaluation_opened': False,
        'weight_file_sha256': sha(OUT / 'PROBE-WEIGHTS.npz'),
        'prediction_rows': len(prediction_rows), 'error_rows': len(error_rows)})
    print('PROBES_COMPLETE', len(model_receipts), 'fixed linear models', flush=True)


if __name__ == '__main__':
    main()
