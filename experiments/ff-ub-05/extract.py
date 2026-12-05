import time

import numpy as np
import torch

from common import *


def main():
    verify_inputs()
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available(), 'the frozen extraction contract requires CUDA'
    cases = list(rows(OUT / 'CASES.jsonl'))
    pairing = read(OUT / 'PAIRING.json')
    assert len(cases) == 1224 and len(pairing) == 306
    train_count = sum(1 for _ in rows(BASE / 'TRAIN.jsonl'))
    assert train_count == 1008
    cached = np.load(UB02 / 'features.npy', mmap_mode='r')
    cached_index = read(UB02 / 'FEATURES-INDEX.json')
    assert cached.shape == (2844, 768) and len(cached_index) == 2844
    assert all(cached_index[i]['case_id'] == row['case_id']
               for i, row in enumerate(list(rows(BASE / 'TRAIN.jsonl')) + list(rows(BASE / 'DEV.jsonl'))))

    features = np.empty((4, 306, 768), dtype=np.float32)
    index = [[None] * 306 for _ in CELLS]
    old_index_by_id = {item['case_id']: item for item in cached_index}
    for pair_idx, source in enumerate(pairing):
        base_i = train_count + source['source_dev_indices']['base']
        para_i = train_count + source['source_dev_indices']['paraphrase']
        features[0, pair_idx] = cached[base_i]
        features[3, pair_idx] = cached[para_i]
        for cell_i, source_id in ((0, source['source_case_ids']['base']),
                                  (3, source['source_case_ids']['paraphrase'])):
            old = old_index_by_id[source_id]
            case = cases[cell_i * 306 + pair_idx]
            index[cell_i][pair_idx] = {
                'cell': CELLS[cell_i], 'case_id': case['case_id'], 'root_id': case['root_id'],
                'family_id': case['family_id'], 'label': case['label'],
                'tokens': old['tokens'], 'question_tokens': old['question_tokens'],
                'feature_source': 'UB02 frozen cache', 'source_case_id': source_id,
                'source_feature_index': int(base_i if cell_i == 0 else para_i),
                'text_sha256': bytes_sha(case['text'].encode('utf-8')),
                'observation_source_case_id': case['observation_source_case_id'],
                'question_source_case_id': case['question_source_case_id'],
                'observation_source_row_sha256': case['observation_source_row_sha256'],
                'question_source_row_sha256': case['question_source_row_sha256'],
                'observation_sha256': case['observation_sha256'],
                'question_sha256': case['question_sha256'],
            }

    new_refs = []
    for cell_i, cell in enumerate(CELLS):
        if cell not in ('OP', 'PO'):
            continue
        for pair_idx, case in enumerate(cases[cell_i * 306:(cell_i + 1) * 306]):
            new_refs.append((cell_i, pair_idx, case))
    start = time.perf_counter()
    extractor = frozen('extract', BASE)
    tok, encoder, loading = extractor.load_model()
    loaded = time.perf_counter()
    lengths = [len(tok(case['text'], add_special_tokens=True, truncation=False)['input_ids'])
               for _, _, case in new_refs]
    assert lengths and max(lengths) <= 2048, ('explicit overlength; never truncate', max(lengths))
    order = sorted(range(len(new_refs)), key=lengths.__getitem__)
    pooling = frozen('pooling', UB02)
    torch.cuda.reset_peak_memory_stats()
    batch_seconds = []
    for offset in range(0, len(order), 4):
        ids = order[offset:offset + 4]
        batch = [new_refs[i][2] for i in ids]
        before = time.perf_counter()
        vectors, _, question_tokens, token_lengths = pooling.encode(tok, encoder, batch)
        batch_seconds.append(time.perf_counter() - before)
        for j, ref_id in enumerate(ids):
            cell_i, pair_idx, case = new_refs[ref_id]
            features[cell_i, pair_idx] = vectors[j]
            index[cell_i][pair_idx] = {
                'cell': CELLS[cell_i], 'case_id': case['case_id'], 'root_id': case['root_id'],
                'family_id': case['family_id'], 'label': case['label'],
                'tokens': int(token_lengths[j]), 'question_tokens': int(question_tokens[j]),
                'feature_source': 'new frozen UB02 question-span inference',
                'source_case_id': None,
                'text_sha256': bytes_sha(case['text'].encode('utf-8')),
                'observation_source_case_id': case['observation_source_case_id'],
                'question_source_case_id': case['question_source_case_id'],
                'observation_source_row_sha256': case['observation_source_row_sha256'],
                'question_source_row_sha256': case['question_source_row_sha256'],
                'observation_sha256': case['observation_sha256'],
                'question_sha256': case['question_sha256'],
            }
        if offset % 200 == 0:
            print('EXTRACT', offset, '/', len(order), flush=True)
    assert np.isfinite(features).all() and all(row is not None for cell in index for row in cell)
    save_npy(OUT / 'features.npy', features)
    write(OUT / 'FEATURES-INDEX.json', [row for cell in index for row in cell])
    write(OUT / 'EXTRACTION.json', {
        'identity': 'FF-UB-05',
        'model': 'dmis-lab/UltraBERT-150M',
        'model_revision': REVISION,
        'frozen_parameters': 151032576,
        'feature_surface': 'frozen UB02 question-character-span mean; exact original pooling code',
        'new_texts_encoded': len(new_refs),
        'new_text_cell_counts': {'OP': 306, 'PO': 306},
        'cached_texts_reused': 612,
        'cached_cells': {'OO': 'base/base', 'PP': 'paraphrase/paraphrase'},
        'batch_size': 4,
        'length_sorted': True,
        'truncation': False,
        'new_text_token_min': min(lengths),
        'new_text_token_max': max(lengths),
        'load_seconds': loaded - start,
        'extraction_seconds': sum(batch_seconds),
        'CUDA_peak_allocated_bytes': torch.cuda.max_memory_allocated(),
        'features_sha256': sha(OUT / 'features.npy'),
        'frozen_loader_missing_keys': sorted(loading.get('missing_keys', [])),
        'frozen_loader_mismatched_keys': sorted(loading.get('mismatched_keys', [])),
    })
    del encoder
    torch.cuda.empty_cache()
    print('EXTRACTION_COMPLETE', len(new_refs), flush=True)


if __name__ == '__main__':
    main()
