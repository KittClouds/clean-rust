import time
import sys

import numpy as np
import torch

from common import *


def main():
    verify_inputs(full=True)
    extraction = read(OUT / 'EXTRACTION.json')
    assert extraction['status'] == 'FEATURES_READY'
    assert sha(OUT / 'features.npy') == extraction['features_sha256']
    cases = list(rows(OUT / 'CASES.jsonl'))
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    case_index = list(rows(OUT / 'CASE-INDEX.jsonl'))
    features = np.load(OUT / 'features.npy', mmap_mode='r')
    assert features.shape == (len(unique), 768)
    assert len(cases) == len(case_index) == 612

    compiler = frozen('compiler', UB07)
    sys.modules['compiler'] = compiler
    runtime = frozen('runtime', UB07)
    engine = runtime.load_engine()
    assert engine['model_revision'] == REVISION
    assert engine['head_sha256'] == sha(UB02 / 'tiny-head.pt')
    assert engine['scaler_sha256'] == sha(UB02 / 'TRAIN-SCALER.npz')
    head = engine['head']
    mean, std = engine['mean'], engine['std']
    start = time.perf_counter()
    probabilities = []
    with torch.inference_mode():
        for begin in range(0, len(unique), 64):
            x = np.asarray(features[begin:begin + 64], dtype=np.float32)
            normalized = (x - mean) / std
            logits = head(torch.as_tensor(normalized, device='cuda'))
            probabilities.append(logits.softmax(-1).cpu().numpy())
    positive = np.concatenate(probabilities, axis=0).astype(np.float32)
    assert positive.shape == (len(unique), 3) and np.isfinite(positive).all()

    ub07_rows = list(rows(UB07 / 'UNIQUE-TEXTS.jsonl'))
    ub07_positive = np.load(UB07 / 'positive-probabilities.npy', mmap_mode='r')
    cached = [(i, int(item['source_cache_index'])) for i, item in enumerate(unique)
              if item['feature_source'] == 'UB07_EXACT_TEXT_CACHE']
    max_cached_delta = 0.0
    for i, old_i in cached:
        assert ub07_rows[old_i]['text'] == unique[i]['text']
        delta = float(np.max(np.abs(positive[i] - ub07_positive[old_i])))
        max_cached_delta = max(max_cached_delta, delta)
    assert max_cached_delta <= 1e-6, max_cached_delta

    compiled = np.empty((len(cases), 3), dtype=np.float32)
    row_unique = np.empty(len(cases), dtype=np.int32)
    for row_i, (case, ci) in enumerate(zip(cases, case_index)):
        assert case['case_id'] == ci['case_id'] and case['text_sha256'] == ci['text_sha256']
        idx = int(ci['unique_index'])
        assert unique[idx]['text'] == case['text']
        parsed = compiler.compile_question(case['question_text'])
        assert parsed['canonical_question'] == case['compiled_positive_question']
        assert parsed['operator_id'] == case['operator_id']
        compiled[row_i] = np.asarray(compiler.apply_operator(positive[idx], parsed['operator_id']), dtype=np.float32)
        row_unique[row_i] = idx

    save_npy(OUT / 'positive-probabilities.npy', positive)
    save_npy(OUT / 'COMPILED-probabilities.npy', compiled)
    save_npy(OUT / 'CASE-UNIQUE-INDEX.npy', row_unique)
    elapsed = time.perf_counter() - start
    write(OUT / 'SCORING.json', {
        'identity': 'FF-UB-08', 'status': 'SCORED', 'cases': len(cases),
        'unique_texts': len(unique), 'model_revision': REVISION,
        'encoder_source': 'frozen UltraBERT via FF-UB-07 exact cache or FF-UB-02 question-span pooling',
        'head_source': 'FF-UB-02 frozen tiny-head.pt', 'scaler_source': 'FF-UB-02 TRAIN-SCALER.npz',
        'operator_source': 'FF-UB-07 deterministic three-valued apply_operator',
        'positive_cache_rows': len(cached), 'positive_cache_max_abs_delta': max_cached_delta,
        'scoring_elapsed_seconds': elapsed,
        'positive_probability_shape': list(positive.shape),
        'compiled_probability_shape': list(compiled.shape),
        'argmax_rule': 'numpy argmax; class order TRUE, FALSE, UNKNOWN',
        'threshold_selection': False, 'training_or_calibration': False,
        'unique_texts_sha256': sha(OUT / 'UNIQUE-TEXTS.jsonl'),
        'feature_sha256': sha(OUT / 'features.npy'),
        'positive_probabilities_sha256': sha(OUT / 'positive-probabilities.npy'),
        'compiled_probabilities_sha256': sha(OUT / 'COMPILED-probabilities.npy'),
    })
    print('SCORING_COMPLETE', {'cases': len(cases), 'unique_texts': len(unique),
                               'cache_delta_max': max_cached_delta}, flush=True)


if __name__ == '__main__':
    main()
