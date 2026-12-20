"""Frozen FP32 extraction for new TRAIN name views and exact UB-09 cache reuse."""
import time

import numpy as np
import torch

from common import *


def span_mask(offsets, special, attention, spans):
    mask = np.zeros(len(offsets), dtype=bool)
    for span in spans:
        a = len('Observation: ') + int(span['start'])
        b = len('Observation: ') + int(span['end'])
        mask |= (offsets[:, 1] > a) & (offsets[:, 0] < b)
    return mask & attention & ~special


def main():
    parents = verify_inputs(full=True)
    freeze = read(OUT / 'DESIGN-FREEZE.json')
    assert freeze['status'] == 'NAME_DESIGN_FROZEN_BEFORE_ENCODER_OR_DEV_SCORING'
    unique = list(rows(OUT / 'UNIQUE-TRAIN-TEXTS.jsonl'))
    renderings = list(rows(OUT / 'TRAIN-RENDERINGS.jsonl'))
    parent_unique = list(rows(UB09 / 'UNIQUE-TEXTS-v02.jsonl'))
    parent_cases = list(rows(UB09 / 'CASES-v02.jsonl'))
    parent_train_texts = {x['text'] for x in parent_cases if x['split'] == 'TRAIN'}
    parent_dev_texts = {x['text'] for x in parent_cases if x['split'] == 'DEV'}
    parent_idx = {x['text']: int(x['unique_index']) for x in parent_unique}
    assert len(parent_idx) == len(parent_unique)
    old_features = np.load(UB09 / 'candidate-features-v02.npy', mmap_mode='r')
    assert old_features.shape == (958, 1536)

    for row in unique:
        text = row['text']
        if text in parent_dev_texts:
            raise AssertionError('renamed TRAIN rendering collided with held DEV text')
        if text in parent_idx:
            assert text in parent_train_texts, 'only exact original TRAIN inputs may reuse FF-UB-09 features'

    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available(), 'frozen FP32 extraction requires CUDA'
    extractor = frozen('extract', BASE)
    tokenizer, encoder, loading = extractor.load_model()
    assert all(not p.requires_grad for p in encoder.parameters())
    input_ids = [tokenizer(x['text'], add_special_tokens=True, truncation=False)['input_ids'] for x in unique]
    lengths = [len(x) for x in input_ids]
    assert max(lengths) <= 2048, ('no truncation allowed', max(lengths))
    order = sorted(range(len(unique)), key=lambda i: (lengths[i], i))
    q_features = np.empty((len(unique), 768), dtype=np.float32)
    evidence_features = np.empty((len(unique), 768), dtype=np.float32)
    cache_rows = []
    new_rows = []
    for i, item in enumerate(unique):
        if item['text'] in parent_idx:
            j = parent_idx[item['text']]
            q_features[i] = old_features[j, :768]
            evidence_features[i] = old_features[j, 768:]
            cache_rows.append((i, j))
        else:
            new_rows.append(i)
    new_row_set = set(new_rows)
    cache_row_set = {i for i, _ in cache_rows}

    by_index = {int(x['unique_index']): x for x in renderings}
    assert len(by_index) == len(renderings)
    feature_rows = np.empty((len(unique), 1536), dtype=np.float32)
    if cache_rows:
        for i, j in cache_rows:
            feature_rows[i] = old_features[j]

    started = time.perf_counter()
    torch.cuda.reset_peak_memory_stats()
    encoder_seconds = 0.0
    encoded_texts = 0
    for begin in range(0, len(order), 4):
        ids = order[begin:begin + 4]
        if not any(i in new_row_set for i in ids):
            continue
        packed = tokenizer([unique[i]['text'] for i in ids], padding=True,
                           truncation=False, return_offsets_mapping=True,
                           return_special_tokens_mask=True, return_tensors='pt')
        offsets = packed.pop('offset_mapping').cpu().numpy()
        special = packed.pop('special_tokens_mask').cpu().numpy().astype(bool)
        attention_cpu = packed['attention_mask'].cpu().numpy().astype(bool)
        inputs = {k: v.to('cuda') for k, v in packed.items()}
        before = time.perf_counter()
        with torch.inference_mode():
            hidden = encoder(**inputs).last_hidden_state.float()
        encoder_seconds += time.perf_counter() - before
        for j, i in enumerate(ids):
            if i not in new_row_set:
                continue
            item = unique[i]
            row = by_index[i]
            valid = attention_cpu[j] & ~special[j]
            offsets_j = offsets[j]
            q_start = len('Observation: ' + item['observation_text'] + '\nQuestion: ')
            q_mask = ((offsets_j[:, 1] > q_start) &
                      (offsets_j[:, 0] < len(item['text'])) & valid)
            assert q_mask.any(), (i, 'empty question span')
            qv = hidden[j, torch.as_tensor(q_mask, device='cuda')].mean(0)
            closure_mask = span_mask(offsets_j, special[j], attention_cpu[j],
                                     row['selection_trace']['closure_spans'])
            assert closure_mask.any(), (i, 'empty completeness evidence')
            closure = hidden[j, torch.as_tensor(closure_mask, device='cuda')].mean(0)
            fact_mask = span_mask(offsets_j, special[j], attention_cpu[j],
                                  row['selection_trace']['candidate_fact_spans'])
            if fact_mask.any():
                fact = hidden[j, torch.as_tensor(fact_mask, device='cuda')].mean(0)
                ev = 0.5 * fact + 0.5 * closure
            else:
                ev = closure
            q_features[i] = qv.cpu().numpy()
            evidence_features[i] = ev.cpu().numpy()
            feature_rows[i] = np.concatenate((q_features[i], evidence_features[i]))
            encoded_texts += 1
        if begin % 200 == 0:
            print('ENCODE', begin, '/', len(order), 'new', encoded_texts, flush=True)

    assert encoded_texts == len(new_rows)
    for i, j in cache_rows:
        feature_rows[i] = np.concatenate((q_features[i], evidence_features[i]))
        assert np.array_equal(feature_rows[i], old_features[j]), ('original cache not exact', i, j)

    case_ids = list(dict.fromkeys(x['case_id'] for x in renderings))
    case_position = {case_id: i for i, case_id in enumerate(case_ids)}
    case_render_features = np.empty((len(case_ids), 4, 1536), dtype=np.float32)
    case_render_evidence = np.empty((len(case_ids), 4, 768), dtype=np.float32)
    for row in renderings:
        i = case_position[row['case_id']]
        v = int(row['rendering_id'])
        case_render_features[i, v] = feature_rows[int(row['unique_index'])]
        case_render_evidence[i, v] = evidence_features[int(row['unique_index'])]

    save_npy(OUT / 'UNIQUE-QUESTION-FEATURES.npy', q_features)
    save_npy(OUT / 'UNIQUE-EVIDENCE-FEATURES.npy', evidence_features)
    save_npy(OUT / 'UNIQUE-FEATURES.npy', feature_rows)
    save_npy(OUT / 'CASE-RENDERING-FEATURES.npy', case_render_features)
    save_npy(OUT / 'CASE-RENDERING-EVIDENCE.npy', case_render_evidence)
    case_index = [{'case_index': i, 'case_id': case_id} for i, case_id in enumerate(case_ids)]
    jsonl(OUT / 'CASE-INDEX.jsonl', case_index)
    jsonl(OUT / 'FEATURES-INDEX.jsonl', ({
        'unique_index': int(i), 'text_sha256': item['text_sha256'],
        'token_count': int(lengths[i]),
        'source': 'EXACT_UB09_TRAIN_FULL_FEATURE' if i in cache_row_set else 'FRESH_FROZEN_ENCODER',
        'ub09_unique_index': next((j for x, j in cache_rows if x == i), None),
        'question_dim': 768, 'evidence_dim': 768,
        'rendering_id': item['rendering_id'], 'family_id': item['family_id'],
    } for i, item in enumerate(unique)))
    write(OUT / 'EXTRACTION.json', {
        'identity': 'FF-UB-10', 'status': 'TRAIN_RENDERING_FEATURES_READY',
        'model': 'dmis-lab/UltraBERT-150M', 'model_revision': REVISION,
        'model_files': read(BASE / 'EXTRACTION.json')['model_files'],
        'encoder_parameters': 151032576, 'encoder_frozen': True,
        'dtype': 'FP32', 'TF32_disabled': True, 'SDPA': True,
        'truncation': False, 'batch_size': 4, 'length_sorted': True,
        'training_cases': 448, 'training_families': 336,
        'renderings_per_case': 4, 'unique_training_texts': len(unique),
        'exact_ub09_original_train_feature_reuse': len(cache_rows),
        'new_name_texts_encoded': encoded_texts,
        'encoded_text_seconds_excluding_load': encoder_seconds,
        'total_seconds_including_load': time.perf_counter() - started,
        'cuda_peak_allocated_bytes': torch.cuda.max_memory_allocated(),
        'cuda_peak_reserved_bytes': torch.cuda.max_memory_reserved(),
        'encoder_loading_info': {k: sorted(v) if isinstance(v, set) else v for k, v in loading.items()},
        'parent_manifest_hashes': {str(root): sha(root / 'RUN-MANIFEST.json') for root in parents},
        'feature_shapes': {'unique': list(feature_rows.shape),
                           'case_renderings': list(case_render_features.shape)},
        'feature_hashes': {'UNIQUE-FEATURES.npy': sha(OUT / 'UNIQUE-FEATURES.npy'),
                           'CASE-RENDERING-FEATURES.npy': sha(OUT / 'CASE-RENDERING-FEATURES.npy')},
        'protected_evaluation_opened': False,
    })
    print('EXTRACTION_COMPLETE', {'unique': len(unique), 'exact_ub09_reuse': len(cache_rows),
                                  'encoded_renamed': encoded_texts,
                                  'seconds': round(encoder_seconds, 3)}, flush=True)


if __name__ == '__main__':
    main()
