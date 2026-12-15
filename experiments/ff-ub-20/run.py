"""Matched-padding FP32 encoder inference and unchanged UB15 readout."""
import sys
import time
from collections import defaultdict

import numpy as np

from common import *
from locks import assert_lock, components, tokenize


def infer(cases, features):
    return frozen('run', UB17).infer(cases, features)


def bootstrap(values, key):
    return frozen('run', UB17).bootstrap(values, key)


def encode(cases, samples=None):
    import torch
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    tokenizer, encoder, loading = frozen('extract', BASE).load_model()
    assert all(not p.requires_grad for p in encoder.parameters())
    pairs = list(rows(OUT / 'TOKEN-LOCKS.jsonl'))
    order = sorted(range(len(pairs)), key=lambda i: (pairs[i]['length'], i))
    groups = [[j for p in order[k:k + 2] for j in (2*p, 2*p+1)]
              for k in range(0, len(order), 2)]
    result = np.empty((len(cases), 1536), np.float32) if samples is None else {}
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); start = time.perf_counter()
    checked, selected_groups = 0, []
    for g, ids in enumerate(groups):
        if samples is not None and not set(ids).intersection(samples):
            continue
        batch = tokenizer([cases[i]['text'] for i in ids], padding=True, truncation=False,
                          return_offsets_mapping=True, return_special_tokens_mask=True,
                          return_tensors='pt')
        encoded = [{k: v[slot].tolist() for k, v in batch.items()}
                   for slot in range(len(ids))]
        for slot in range(0, len(ids), 2):
            i = ids[slot]
            lock = assert_lock(cases[i], cases[i+1], encoded[slot], encoded[slot+1],
                               pairs[i//2]['changed_sentence_indices'])
            assert lock['component_positions'] == pairs[i//2]['component_positions']
            assert batch['attention_mask'][slot].equal(batch['attention_mask'][slot+1])
            checked += 1
        batch.pop('offset_mapping'); batch.pop('special_tokens_mask')
        assert batch['input_ids'].shape[1] <= 2048
        with torch.inference_mode():
            hidden = encoder(**{k: v.to('cuda') for k, v in batch.items()}).last_hidden_state.float()
        for slot, i in enumerate(ids):
            if samples is not None and i not in samples:
                continue
            masks = components(cases[i], encoded[slot])
            pooled = {name: hidden[slot, torch.as_tensor(mask, device='cuda')].mean(0)
                      for name, mask in masks.items()}
            value = torch.cat((pooled['question'], .5*pooled['fact'] + .5*pooled['closure']))
            result[i] = value.cpu().numpy()
        selected_groups.append({'indices': ids, 'padded_length': int(batch['input_ids'].shape[1])})
        if samples is None and g % 50 == 0:
            print('ENCODE_PAIRED', g, '/', len(groups), flush=True)
    torch.cuda.synchronize()
    return result, {'seconds_excluding_model_load': time.perf_counter() - start,
        'batch_groups': selected_groups, 'batch_size': 4, 'runtime_padded_pair_locks': checked,
        'peak_cuda_allocated_bytes': torch.cuda.max_memory_allocated(),
        'peak_cuda_reserved_bytes': torch.cuda.max_memory_reserved(),
        'encoder_parameters': 151032576, 'encoder_frozen': True, 'FP32': True,
        'TF32': False, 'no_truncation': True, 'model_revision': REVISION}


def metrics(cases, probabilities):
    classify = frozen('score', UB15).classification
    pred = probabilities.argmax(1)
    output = {'by_condition': {}, 'pairs': {}, 'contrasts': {}}
    family = defaultdict(dict)
    for condition in ('D', 'L'):
        ids = [i for i, r in enumerate(cases) if r['condition'] == condition]
        output['by_condition'][condition] = classify([cases[i] for i in ids], probabilities[ids])
        values, pairs = defaultdict(list), defaultdict(dict)
        for i in ids:
            r = cases[i]; correct = int(pred[i] == r['label'])
            values[r['family_id']].append(correct)
            pairs[r['family_id'], r['kind']][r['contract']] = correct
        for fid, v in values.items():
            assert len(v) == 4
            family[fid][condition] = float(np.mean(v))
        for kind in ('unlisted_holder', 'positive_fact_control'):
            v = [int(all(pair.values())) for (fid, k), pair in sorted(pairs.items()) if k == kind]
            output['pairs'][condition+':'+kind] = {'pairs': len(v), 'both_correct': sum(v),
                                                   'CI': bootstrap(v, condition+':'+kind)}
    output['contrasts']['L_minus_D'] = bootstrap([v['L']-v['D'] for _, v in sorted(family.items())], 'L_minus_D')
    transitions = np.zeros((3, 3, 3), dtype=int)
    for i in range(0, len(cases), 2):
        transitions[cases[i]['label'], pred[i], pred[i+1]] += 1
    output['transitions_true_class_then_D_then_L'] = transitions.tolist()
    return output


def geometry(cases, features):
    scale = np.load(UB15 / 'TRAIN-SCALER.npz')
    records = []
    for i in range(0, len(cases), 2):
        r = {'pair_index': i//2, 'family_id': cases[i]['family_id'], 'label': cases[i]['label']}
        for name, sl in (('question', slice(0, 768)), ('evidence', slice(768, 1536))):
            a = features[i, sl].astype(np.float64); b = features[i+1, sl].astype(np.float64)
            d = b-a; sd = d/scale['std'][sl].astype(np.float64)
            r[name] = {'raw_delta_rms': float(np.sqrt(np.mean(d*d))),
                       'standardized_delta_rms': float(np.sqrt(np.mean(sd*sd))),
                       'cosine_similarity': float(np.dot(a,b)/(np.linalg.norm(a)*np.linalg.norm(b)))}
        records.append(r)
    summary = {}
    for name in ('question', 'evidence'):
        summary[name] = {}
        for key in records[0][name]:
            v = np.array([r[name][key] for r in records])
            summary[name][key] = {'mean': float(v.mean()), 'median': float(np.median(v)),
                                  'p95': float(np.quantile(v,.95))}
    return records, summary


def extract():
    check_freeze()
    cases = list(rows(OUT / 'CASES.jsonl'))
    features, receipt = encode(cases)
    assert np.isfinite(features).all()
    old = np.load(UB18 / 'FEATURES.npy', mmap_mode='r')
    delta = max(float(np.max(np.abs(features[i]-old[r['parent_unique_index']])))
                for i, r in enumerate(cases) if r['condition'] == 'D')
    assert delta <= 1e-4, ('parent feature parity', delta)
    receipt['parent_reference_feature_max_abs_delta'] = delta
    save_npy(OUT / 'FEATURES.npy', features)
    receipt['feature_sha256'] = sha(OUT / 'FEATURES.npy')
    write(OUT / 'EXTRACTION.json', receipt)
    print('EXTRACTION_COMPLETE', len(features), receipt['seconds_excluding_model_load'], 'parity', delta, flush=True)


def score():
    check_freeze()
    assert sha(OUT / 'FEATURES.npy') == read(OUT / 'EXTRACTION.json')['feature_sha256']
    cases = list(rows(OUT / 'CASES.jsonl')); f = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    probabilities, cost = infer(cases, f)
    save_npy(OUT / 'PROBABILITIES.npy', probabilities)
    predictions = [{**r, 'prediction': int(probabilities[i].argmax()),
                    'confidence': float(probabilities[i].max()), 'probabilities': probabilities[i].tolist()}
                   for i, r in enumerate(cases)]
    jsonl(OUT / 'PREDICTIONS.jsonl', predictions)
    jsonl(OUT / 'ERRORS.jsonl', [r for r in predictions if r['prediction'] != r['label']])
    g, gs = geometry(cases, f)
    jsonl(OUT / 'FEATURE-CHANGES.jsonl', g); write(OUT / 'GEOMETRY-SUMMARY.json', gs)
    m = metrics(cases, probabilities)
    prior = {r['case_id']: r for r in rows(UB18 / 'PREDICTIONS.jsonl')}
    deltas, argmax_equal = [], []
    for i, r in enumerate(cases):
        if r['condition'] == 'D':
            p = prior[r['parent_case_id']]
            deltas.append(float(np.max(np.abs(probabilities[i]-p['probabilities']))))
            argmax_equal.append(int(probabilities[i].argmax()) == p['prediction'])
    m.update({'identity': 'FF-UB-20', 'cost': cost, 'families': len({r['family_id'] for r in cases}),
              'rows': len(cases), 'reference_parity': {'max_probability_delta': max(deltas),
              'argmax_agreements': sum(argmax_equal), 'comparisons': len(argmax_equal)},
              'protected_evaluation_opened': False})
    write(OUT / 'METRICS.json', m)
    print('SCORED', {k:v['accuracy'] for k,v in m['by_condition'].items()}, m['contrasts'], flush=True)


if __name__ == '__main__':
    {'extract': extract, 'score': score}[sys.argv[1]]()
