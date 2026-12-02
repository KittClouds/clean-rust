"""Frozen-backbone contextual evidence extraction and exact question-cache reuse."""
import time

import numpy as np
import torch

from common import *

PREFIX = 'Observation: '


def _mean_hidden(hidden, mask):
    if not bool(mask.any()):
        raise AssertionError('selected evidence has no offset-overlapping non-special tokens')
    return hidden[mask].float().mean(0)


def _span_mask(offsets, special, attention, spans, obs_shift):
    mask = np.zeros(len(offsets), dtype=bool)
    for span in spans:
        start, end = obs_shift + int(span['start']), obs_shift + int(span['end'])
        mask |= (offsets[:, 1] > start) & (offsets[:, 0] < end)
    mask &= np.asarray(attention, dtype=bool) & ~np.asarray(special, dtype=bool)
    return mask


def main():
    parents = verify_inputs(full=True)
    assert read(OUT / 'DESIGN-FREEZE-v02.json')['status'] == 'DESIGN_V02_FROZEN_BEFORE_ENCODER_OR_HEAD_SCORING'
    cases = list(rows(OUT / 'CASES-v02.jsonl'))
    unique = list(rows(OUT / 'UNIQUE-TEXTS-v02.jsonl'))
    by_unique = {}
    for row in cases:
        by_unique.setdefault(int(row['unique_index']), row)
    assert len(by_unique) == len(unique)

    ub07_unique = list(rows(UB07 / 'UNIQUE-TEXTS.jsonl'))
    ub07_index = {x['text']: int(x['unique_index']) for x in ub07_unique}
    old_features = np.load(UB07 / 'features.npy', mmap_mode='r')
    q_features = np.empty((len(unique), 768), dtype=np.float32)
    cache_indexes = []
    for i, item in enumerate(unique):
        if item['text'] in ub07_index:
            j = ub07_index[item['text']]
            assert ub07_unique[j]['text_sha256'] == item['text_sha256']
            q_features[i] = old_features[j]
            cache_indexes.append(j)
        else:
            cache_indexes.append(None)

    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available(), 'frozen FP32 extraction requires CUDA'
    extractor = frozen('extract', BASE)
    tokenizer, encoder, loading = extractor.load_model()
    inputs = [tokenizer(x['text'], add_special_tokens=True, truncation=False)['input_ids'] for x in unique]
    lengths = [len(x) for x in inputs]
    assert max(lengths) <= 2048, ('no truncation allowed', max(lengths))
    order = sorted(range(len(unique)), key=lambda i: (lengths[i], i))
    evidence = {arm: np.empty((len(unique), 768), dtype=np.float32) for arm in ARMS}
    reextracted_q = np.empty_like(q_features)
    start = time.perf_counter()
    torch.cuda.reset_peak_memory_stats()
    extract_seconds = 0.0
    for begin in range(0, len(order), 4):
        ids = order[begin:begin + 4]
        batch = tokenizer([unique[i]['text'] for i in ids], padding=True, truncation=False,
                          return_offsets_mapping=True, return_special_tokens_mask=True,
                          return_tensors='pt')
        offsets = batch.pop('offset_mapping').cpu().numpy()
        special = batch.pop('special_tokens_mask').cpu().numpy().astype(bool)
        attention_cpu = batch['attention_mask'].cpu().numpy().astype(bool)
        attention = batch['attention_mask'].to('cuda')
        model_inputs = {k: v.to('cuda') for k, v in batch.items()}
        before = time.perf_counter()
        with torch.inference_mode():
            hidden = encoder(**model_inputs).last_hidden_state.float()
        extract_seconds += time.perf_counter() - before
        for j, i in enumerate(ids):
            valid = attention_cpu[j] & ~special[j]
            q_start = len(PREFIX + unique[i]['observation_text'] + '\nQuestion: ')
            q_mask = (offsets[j, :, 1] > q_start) & (offsets[j, :, 0] < len(unique[i]['text'])) & valid
            q_vector = _mean_hidden(hidden[j], torch.as_tensor(q_mask, device='cuda'))
            reextracted_q[i] = q_vector.cpu().numpy()
            trace = by_unique[i]['selection_trace']
            shift = len(PREFIX)
            closure_mask = _span_mask(offsets[j], special[j], attention_cpu[j], trace['closure_spans'], shift)
            closure_vector = _mean_hidden(hidden[j], torch.as_tensor(closure_mask, device='cuda'))
            for arm, key in (('CANDIDATE', 'candidate_fact_spans'),
                             ('WIDTH_CONTROL', 'control_fact_spans')):
                fact_mask = _span_mask(offsets[j], special[j], attention_cpu[j], trace[key], shift)
                if fact_mask.any():
                    fact_vector = _mean_hidden(hidden[j], torch.as_tensor(fact_mask, device='cuda'))
                    pooled = (0.5 * fact_vector + 0.5 * closure_vector)
                else:
                    pooled = closure_vector
                evidence[arm][i] = pooled.cpu().numpy()
        if begin % 200 == 0:
            print('EXTRACT', begin, '/', len(order), flush=True)

    cache_rows = [i for i, j in enumerate(cache_indexes) if j is not None]
    fresh_rows = [i for i, j in enumerate(cache_indexes) if j is None]
    if fresh_rows:
        q_features[fresh_rows] = reextracted_q[fresh_rows]
    q_delta = float(np.max(np.abs(q_features[cache_rows] - reextracted_q[cache_rows]))) if cache_rows else 0.0
    assert q_delta <= 1e-4, ('exact UB07 question feature cache parity', q_delta)
    np.save(OUT / 'question-features-v02.npy', q_features)
    for arm in ARMS:
        np.save(OUT / f'{arm.lower()}-evidence-features-v02.npy', evidence[arm])
        np.save(OUT / f'{arm.lower()}-features-v02.npy', np.concatenate((q_features, evidence[arm]), axis=1))
    jsonl(OUT / 'FEATURES-INDEX.jsonl', ({
        'unique_index': i, 'text_sha256': unique[i]['text_sha256'], 'token_count': lengths[i],
        'ub07_cache_unique_index': (None if cache_indexes[i] is None else int(cache_indexes[i])),
        'question_feature_source': ('UB07_EXACT_TEXT_CACHE' if cache_indexes[i] is not None else 'SAME_FRESH_ENCODER_PASS'),
        'candidate_fact_count': by_unique[i]['selection_trace']['candidate_fact_count'],
        'control_fact_count': by_unique[i]['selection_trace']['control_fact_count'],
    } for i in range(len(unique))))
    write(OUT / 'EXTRACTION.json', {
        'identity': 'FF-UB-09', 'status': 'FEATURES_READY', 'model': 'dmis-lab/UltraBERT-150M',
        'model_revision': REVISION, 'encoder_parameters': 151032576, 'encoder_frozen': True,
        'dtype': 'FP32', 'TF32_disabled': True, 'SDPA': True, 'truncation': False,
        'unique_texts': len(unique), 'batch_size': 4, 'length_sorted': True,
        'q_feature_cache_reuse': len(cache_rows), 'fresh_q_feature_extractions': len(fresh_rows),
        'fresh_contextual_hidden_extractions': len(unique),
        'question_cache_max_abs_reextraction_delta': q_delta,
        'question_cache_tolerance': 1e-4, 'feature_shapes': {
            'question': list(q_features.shape), 'candidate': list((len(unique), 1536)),
            'width_control': list((len(unique), 1536)),
        },
        'extraction_seconds_excluding_load': extract_seconds,
        'total_seconds_including_load': time.perf_counter() - start,
        'cuda_peak_allocated_bytes': torch.cuda.max_memory_allocated(),
        'cuda_peak_reserved_bytes': torch.cuda.max_memory_reserved(),
        'encoder_loading_info': {k: sorted(v) if isinstance(v, set) else v for k, v in loading.items()},
        'model_files': read(BASE / 'EXTRACTION.json')['model_files'],
        'ub07_manifest_sha256': sha(UB07 / 'RUN-MANIFEST.json'),
        'selector_frozen_sha256': sha(HERE / 'selector.py'),
        'feature_hashes': {f'{arm.lower()}-features-v02.npy': sha(OUT / f'{arm.lower()}-features-v02.npy') for arm in ARMS},
        'parent_manifest_hashes_before_extraction': {str(root): sha(root / 'RUN-MANIFEST.json') for root in parents},
        'protected_evaluation_opened': False,
    })
    print('EXTRACTION_COMPLETE', {'unique': len(unique), 'q_cache': len(unique),
                                  'q_max_delta': q_delta, 'seconds': extract_seconds}, flush=True)


if __name__ == '__main__':
    main()
