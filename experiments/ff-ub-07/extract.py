import time

import numpy as np
import torch

from common import *


def main():
    verify_inputs(full=False)
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available(), 'frozen extraction contract requires CUDA'
    start = time.perf_counter()
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    assert len(unique) == 1530
    new_items = [item for item in unique if item['feature_source'] == 'NEW_INFERENCE']
    cache_items = [item for item in unique if item['feature_source'] == 'UB02_CACHE']
    assert len(new_items) == 765 and len(cache_items) == 765
    cache_features = np.load(UB02 / 'features.npy', mmap_mode='r')
    cache_prob = np.load(UB02 / 'neural-probabilities.npy', mmap_mode='r')
    cache_index = read(UB02 / 'FEATURES-INDEX.json')
    assert cache_features.shape == (2844, 768) and cache_prob.shape == (2844, 3)
    assert len(cache_index) == 2844
    features = np.empty((len(unique), 768), dtype=np.float32)
    feature_index = [None] * len(unique)
    for item in cache_items:
        indices = item['source_cache_indices']
        assert indices and all(0 <= int(i) < len(cache_index) for i in indices)
        vectors = np.asarray(cache_features[indices], dtype=np.float32)
        probs = np.asarray(cache_prob[indices], dtype=np.float32)
        assert np.allclose(vectors, vectors[:1], atol=1e-6, rtol=1e-6), ('duplicate exact text feature mismatch', item['text_sha256'])
        assert np.allclose(probs, probs[:1], atol=1e-6, rtol=1e-6), ('duplicate exact text probability mismatch', item['text_sha256'])
        idx = int(item['unique_index'])
        features[idx] = vectors[0]
        first = int(indices[0])
        old = cache_index[first]
        feature_index[idx] = {
            'unique_index': idx, 'text_sha256': item['text_sha256'],
            'question_sha256': item['question_sha256'], 'observation_sha256': item['observation_sha256'],
            'feature_source': 'exact full-text match in frozen UB02 cache',
            'source_cache_indices': [int(i) for i in indices],
            'source_cache_case_ids': [cache_index[int(i)]['case_id'] for i in indices],
            'source_question_characters': old['question_characters'],
            'tokens': int(old['tokens']), 'question_tokens': int(old['question_tokens']),
            'feature_sha256': bytes_sha(features[idx].tobytes()),
        }

    extractor = frozen('extract', BASE)
    tok, encoder, loader = extractor.load_model()
    loaded = time.perf_counter()
    lengths = [len(tok(item['text'], add_special_tokens=True, truncation=False)['input_ids'])
               for item in new_items]
    assert max(lengths, default=0) <= 2048, 'never truncate; reject explicit overlength'
    order = sorted(range(len(new_items)), key=lengths.__getitem__)
    pooling = frozen('pooling', UB02)
    torch.cuda.reset_peak_memory_stats()
    durations = []
    for offset in range(0, len(order), 4):
        indexes = order[offset:offset + 4]
        examples = []
        for i in indexes:
            item = new_items[i]
            suffix = '\nQuestion: ' + item['question']
            assert item['text'].endswith(suffix)
            observation = item['text'][len('Observation: '):-len(suffix)]
            examples.append({'text': item['text'], 'observation_text': observation,
                             'question': item['question']})
        before = time.perf_counter()
        vectors, _, question_counts, token_lengths = pooling.encode(tok, encoder, examples)
        durations.append(time.perf_counter() - before)
        for j, new_i in enumerate(indexes):
            item = new_items[new_i]
            idx = int(item['unique_index'])
            features[idx] = vectors[j]
            feature_index[idx] = {
                'unique_index': idx, 'text_sha256': item['text_sha256'],
                'question_sha256': item['question_sha256'], 'observation_sha256': item['observation_sha256'],
                'feature_source': 'new frozen UB02 question-span inference',
                'source_cache_indices': [], 'source_cache_case_ids': [],
                'tokens': int(token_lengths[j]), 'question_tokens': int(question_counts[j]),
                'feature_sha256': bytes_sha(features[idx].tobytes()),
            }
        if offset % 128 == 0:
            print('ENCODE', offset, '/', len(order), flush=True)
    assert np.isfinite(features).all() and all(x is not None for x in feature_index)
    save_npy(OUT / 'features.npy', features)
    write(OUT / 'FEATURES-INDEX.json', feature_index)
    write(OUT / 'EXTRACTION.json', {
        'identity': 'FF-UB-07', 'inference_only': True, 'model_revision': REVISION,
        'encoder': 'frozen UltraBERT revision f821af159246ab4ac84669d42533281366bc55ab',
        'feature_surface': 'frozen UB02 question-span mean, scored with frozen UB02 scaler/head',
        'rows': len(unique), 'unique_cache_reuse': len(cache_items), 'new_unique_texts_encoded': len(new_items),
        'source_cache_rows': sum(len(x['source_cache_indices']) for x in cache_items),
        'batch_size': 4, 'length_sorted': True, 'truncation': False,
        'new_text_token_min': min(lengths), 'new_text_token_max': max(lengths),
        'load_seconds': loaded - start, 'encoding_seconds': sum(durations),
        'CUDA_peak_allocated_bytes': int(torch.cuda.max_memory_allocated()),
        'loader_missing_keys': sorted(loader.get('missing_keys', [])),
        'loader_mismatched_keys': sorted(loader.get('mismatched_keys', [])),
        'feature_sha256': sha(OUT / 'features.npy'),
        'protected_evaluation_opened': False, 'training_or_calibration': False,
    })
    del encoder
    torch.cuda.empty_cache()
    print('EXTRACTION_COMPLETE', len(new_items), 'new unique texts', flush=True)


if __name__ == '__main__':
    main()
