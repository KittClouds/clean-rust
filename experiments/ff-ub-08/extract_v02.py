from collections import Counter
import time

import numpy as np
import torch

from common import *


def build_unique(cases):
    unique, lookup, case_to_unique = [], {}, []
    for case in cases:
        text = case['text']
        if text not in lookup:
            lookup[text] = len(unique)
            unique.append({
                'unique_index': len(unique), 'text': text, 'text_sha256': case['text_sha256'],
                'observation_text': case['observation_text'],
                'compiled_positive_question': case['compiled_positive_question'],
                'question_sha256': bytes_sha(case['compiled_positive_question'].encode('utf-8')),
                'observation_sha256': case['observation_sha256'],
            })
        else:
            assert unique[lookup[text]]['text_sha256'] == case['text_sha256']
        case_to_unique.append(lookup[text])
    return unique, case_to_unique


def main():
    verify_inputs(full=True)
    assert read(OUT / 'INTERVENTION-FREEZE.json')['status'] == 'INTERVENTION_FROZEN_BEFORE_SCORING'
    assert read(OUT / 'INTERVENTION-FREEZE.json')['scoring_started'] is False
    cases = list(rows(OUT / 'CASES.jsonl'))
    assert len(cases) == 612
    unique, case_to_unique = build_unique(cases)

    ub07_rows = list(rows(UB07 / 'UNIQUE-TEXTS.jsonl'))
    ub07_by_text = {item['text']: int(item['unique_index']) for item in ub07_rows}
    assert len(ub07_by_text) == len(ub07_rows)
    cached = [ub07_by_text.get(item['text']) for item in unique]
    missing = [i for i, old in enumerate(cached) if old is None]
    old_features = np.load(UB07 / 'features.npy', mmap_mode='r')
    old_positive = np.load(UB07 / 'positive-probabilities.npy', mmap_mode='r')
    assert old_features.shape == (len(ub07_rows), 768)
    assert old_positive.shape == (len(ub07_rows), 3)
    features = np.empty((len(unique), 768), dtype=np.float32)
    feature_source = ['UB07_EXACT_TEXT_CACHE'] * len(unique)
    for i, old_i in enumerate(cached):
        if old_i is not None:
            item = ub07_rows[old_i]
            assert item['text'] == unique[i]['text']
            assert item['text_sha256'] == unique[i]['text_sha256']
            features[i] = old_features[old_i]
            unique[i]['feature_source'] = 'UB07_EXACT_TEXT_CACHE'
            unique[i]['source_cache_index'] = old_i
            unique[i]['cache_positive_probabilities'] = [float(x) for x in old_positive[old_i]]
        else:
            feature_source[i] = 'FROZEN_ENCODER_REEXTRACTION'
            unique[i]['feature_source'] = feature_source[i]
            unique[i]['source_cache_index'] = None

    extract_seconds = 0.0
    token_lengths, question_counts = {}, {}
    if missing:
        torch.set_num_threads(4)
        torch.backends.cuda.matmul.allow_tf32 = False
        torch.backends.cudnn.allow_tf32 = False
        base_extract = frozen('extract', BASE)
        tok, encoder, load_info = base_extract.load_model()
        pool = frozen('pooling', UB02)
        ordered = sorted(missing, key=lambda i: (len(unique[i]['text']), i))
        batch_size = 4
        start = time.perf_counter()
        with torch.inference_mode():
            for begin in range(0, len(ordered), batch_size):
                indices = ordered[begin:begin + batch_size]
                examples = [{'text': unique[i]['text'], 'observation_text': unique[i]['observation_text'],
                             'question': unique[i]['compiled_positive_question']} for i in indices]
                q, _, counts, lengths = pool.encode(tok, encoder, examples)
                assert q.dtype == np.float32 and np.isfinite(q).all()
                for local, i in enumerate(indices):
                    features[i] = q[local]
                    token_lengths[str(i)] = int(lengths[local])
                    question_counts[str(i)] = int(counts[local])
        extract_seconds = time.perf_counter() - start
    else:
        load_info = {'not_loaded': 'all texts matched the exact FF-UB-07 cache'}

    for i, old_i in enumerate(cached):
        if old_i is None:
            unique[i]['token_count'] = token_lengths[str(i)]
            unique[i]['question_token_count'] = question_counts[str(i)]
        else:
            unique[i]['token_count'] = None
            unique[i]['question_token_count'] = None
    save_npy(OUT / 'features.npy', features)
    jsonl(OUT / 'UNIQUE-TEXTS.jsonl', unique)
    jsonl(OUT / 'CASE-INDEX.jsonl', [
        {'case_id': c['case_id'], 'unique_index': int(i), 'text_sha256': c['text_sha256']}
        for c, i in zip(cases, case_to_unique)
    ])
    write(OUT / 'EXTRACTION.json', {
        'identity': 'FF-UB-08', 'status': 'FEATURES_READY', 'feature_shape': list(features.shape),
        'cases': len(cases), 'unique_texts': len(unique), 'exact_ub07_cache_reuse': len(unique) - len(missing),
        'new_frozen_encoder_extractions': len(missing), 'unique_features_dtype': str(features.dtype),
        'batch_size': 4, 'length_sorting': True, 'truncation': False,
        'max_missing_text_token_count': max(token_lengths.values(), default=None),
        'encoder_seconds_excluding_load': extract_seconds, 'encoder_load_info': str(load_info),
        'model_revision': REVISION, 'ub07_manifest_sha256': sha(UB07 / 'RUN-MANIFEST.json'),
        'frozen_pooling_sha256': read(UB02 / 'RUN-MANIFEST.json')['files']['source/pooling.py'],
        'source_cache_identity': 'exact full text SHA/text match only',
        'feature_source_counts': dict(Counter(feature_source)),
        'case_index_sha256': sha(OUT / 'CASE-INDEX.jsonl'),
        'unique_texts_sha256': sha(OUT / 'UNIQUE-TEXTS.jsonl'),
        'features_sha256': sha(OUT / 'features.npy'),
        'parent_immutability_checked_before_extraction': True,
    })
    print('EXTRACTION_COMPLETE', {'unique': len(unique), 'reused': len(unique) - len(missing),
                                   'encoded': len(missing), 'seconds': extract_seconds}, flush=True)


if __name__ == '__main__':
    main()
