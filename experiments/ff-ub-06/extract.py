import time

import numpy as np
import torch

from common import *


def main():
    verify_quick_inputs()
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available(), 'the frozen extraction contract requires CUDA'
    start = time.perf_counter()
    cases = list(rows(OUT / 'CASES.jsonl'))
    pairing = read(OUT / 'PAIRING.json')
    refs = {(x['family_id'], x['condition']): x for x in read(OUT / 'FEATURE-REFERENCES.json')}
    assert len(cases) == 1836 and len(pairing) == 306 and len(refs) == 1836
    family_index = {item['family_id']: i for i, item in enumerate(pairing)}
    assert len(family_index) == 306
    condition_index = {name: i for i, name in enumerate(CONDITIONS)}
    features = np.empty((6, 306, 768), dtype=np.float32)
    feature_index = [[None] * 306 for _ in CONDITIONS]
    ub02_features = np.load(UB02 / 'features.npy', mmap_mode='r')
    ub02_index = read(UB02 / 'FEATURES-INDEX.json')
    ff05_features = np.load(UB05 / 'features.npy', mmap_mode='r')
    ff05_index = read(UB05 / 'FEATURES-INDEX.json')
    assert ub02_features.shape == (2844, 768) and len(ub02_index) == 2844
    assert ff05_features.shape == (4, 306, 768) and len(ff05_index) == 1224

    new_refs = []
    for case in cases:
        ci = condition_index[case['condition']]
        pi = family_index[case['family_id']]
        ref = refs[(case['family_id'], case['condition'])]
        if ref['kind'] == 'UB02_CACHE':
            idx = int(ref['index'])
            old = ub02_index[idx]
            assert old['case_id'] == ref['source_case_id'] == case['source_case_ids']['base'] or old['case_id'] == ref['source_case_id'] == case['source_case_ids']['negated']
            question_start = len('Observation: ' + case['observation_text'] + '\nQuestion: ')
            assert old['question_characters'] == [question_start, question_start + len(case['question'])]
            features[ci, pi] = ub02_features[idx]
            source = 'frozen UB02 question-span cache'
            tok_count, q_count = int(old['tokens']), int(old['question_tokens'])
            source_feature_index = idx
        elif ref['kind'] == 'FFUB05_OP_CACHE':
            idx = int(ref['index'])
            old = ff05_index[306 + idx]
            assert old['case_id'] == ref['source_case_id']
            assert old['family_id'] == case['family_id'] and old['cell'] == 'OP'
            assert old['question_sha256'] == bytes_sha(case['question'].encode('utf-8'))
            assert old['text_sha256'] == bytes_sha(case['text'].encode('utf-8'))
            features[ci, pi] = ff05_features[1, idx]
            source = 'FF-UB-05 exact OP frozen UB02 feature cache'
            tok_count, q_count = int(old['tokens']), int(old['question_tokens'])
            source_feature_index = 306 + idx
        elif ref['kind'] == 'NEW_INFERENCE':
            new_refs.append((ci, pi, case))
            continue
        else:
            raise AssertionError(('unknown feature reference', ref))
        feature_index[ci][pi] = {
            'condition': case['condition'], 'case_id': case['case_id'], 'root_id': case['root_id'],
            'family_id': case['family_id'], 'label': case['target_label'],
            'tokens': tok_count, 'question_tokens': q_count, 'feature_source': source,
            'source_feature_index': source_feature_index,
            'text_sha256': bytes_sha(case['text'].encode('utf-8')),
            'observation_sha256': case['observation_sha256'],
            'question_sha256': bytes_sha(case['question'].encode('utf-8')),
        }
    assert len(new_refs) == 918
    extractor = frozen('extract', BASE)
    tok, encoder, loading = extractor.load_model()
    loaded = time.perf_counter()
    lengths = [len(tok(case['text'], add_special_tokens=True, truncation=False)['input_ids'])
               for _, _, case in new_refs]
    assert max(lengths) <= 2048, ('explicit overlength; never truncate', max(lengths))
    order = sorted(range(len(new_refs)), key=lengths.__getitem__)
    pooling = frozen('pooling', UB02)
    torch.cuda.reset_peak_memory_stats()
    durations = []
    for offset in range(0, len(order), 4):
        ids = order[offset:offset + 4]
        batch = [new_refs[i][2] for i in ids]
        before = time.perf_counter()
        vectors, _, question_tokens, token_lengths = pooling.encode(tok, encoder, batch)
        durations.append(time.perf_counter() - before)
        for j, ref_i in enumerate(ids):
            ci, pi, case = new_refs[ref_i]
            features[ci, pi] = vectors[j]
            feature_index[ci][pi] = {
                'condition': case['condition'], 'case_id': case['case_id'], 'root_id': case['root_id'],
                'family_id': case['family_id'], 'label': case['target_label'],
                'tokens': int(token_lengths[j]), 'question_tokens': int(question_tokens[j]),
                'feature_source': 'new frozen UB02 question-span inference',
                'source_feature_index': None,
                'text_sha256': bytes_sha(case['text'].encode('utf-8')),
                'observation_sha256': case['observation_sha256'],
                'question_sha256': bytes_sha(case['question'].encode('utf-8')),
            }
        if offset % 200 == 0:
            print('ENCODE', offset, '/', len(order), flush=True)
    assert np.isfinite(features).all() and all(item is not None for cell in feature_index for item in cell)
    save_npy(OUT / 'features.npy', features)
    write(OUT / 'FEATURES-INDEX.json', [item for cell in feature_index for item in cell])
    write(OUT / 'EXTRACTION.json', {
        'identity': 'FF-UB-06', 'inference_only': True,
        'model': 'dmis-lab/UltraBERT-150M', 'model_revision': REVISION,
        'frozen_parameters': 151032576,
        'feature_surface': 'exact frozen UB02 character-span question mean; same feature scored by UB02 and UB04',
        'conditions': CONDITIONS, 'rows_per_condition': 306,
        'new_texts_encoded': len(new_refs), 'cached_UB02_direct_rows': 612,
        'reused_FF_UB_05_OP_rows': 306, 'batch_size': 4, 'length_sorted': True,
        'truncation': False, 'new_text_token_min': min(lengths), 'new_text_token_max': max(lengths),
        'load_seconds': loaded - start, 'encoding_seconds': sum(durations),
        'CUDA_peak_allocated_bytes': torch.cuda.max_memory_allocated(),
        'features_sha256': sha(OUT / 'features.npy'),
        'frozen_loader_missing_keys': sorted(loading.get('missing_keys', [])),
        'frozen_loader_mismatched_keys': sorted(loading.get('mismatched_keys', [])),
        'protected_evaluation_opened': False, 'training_or_calibration': False,
    })
    del encoder
    torch.cuda.empty_cache()
    print('EXTRACTION_COMPLETE', len(new_refs), flush=True)


if __name__ == '__main__':
    main()
