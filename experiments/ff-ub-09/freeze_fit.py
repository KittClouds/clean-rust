"""Bind actual extracted tensors and training implementation before the fit starts."""
import numpy as np

from common import *


def main():
    parents = verify_inputs(full=True)
    assert read(OUT / 'DESIGN-FREEZE-v02.json')['status'] == 'DESIGN_V02_FROZEN_BEFORE_ENCODER_OR_HEAD_SCORING'
    assert read(OUT / 'PRE-FIT-AUDIT.json')['status'] == 'PRE_FIT_PUBLIC_CLAUSE_AUDIT_PASS'
    extraction = read(OUT / 'EXTRACTION.json')
    assert extraction['status'] == 'FEATURES_READY'
    assert not (OUT / 'FIT-SPEC-v02.json').exists()
    assert not (OUT / 'SCORING-v02.json').exists()
    cases = list(rows(OUT / 'CASES-v02.jsonl'))
    train = [x for x in cases if x['split'] == 'TRAIN']
    dev = [x for x in cases if x['split'] == 'DEV']
    assert len(train) == 448 and len(dev) == 612
    assert len({x['family_id'] for x in train}) == 336
    assert not {x['family_id'] for x in train} & {x['family_id'] for x in dev}
    q = np.load(OUT / 'question-features-v02.npy', mmap_mode='r')
    candidate = np.load(OUT / 'candidate-features-v02.npy', mmap_mode='r')
    control = np.load(OUT / 'width_control-features-v02.npy', mmap_mode='r')
    assert q.shape == (958, 768) and candidate.shape == control.shape == (958, 1536)
    assert np.array_equal(candidate[:, :768], q) and np.array_equal(control[:, :768], q)
    assert np.isfinite(candidate).all() and np.isfinite(control).all()
    assert extraction['q_feature_cache_reuse'] == 510
    assert extraction['fresh_q_feature_extractions'] == 448
    assert extraction['question_cache_max_abs_reextraction_delta'] <= 1e-4
    freeze = {
        'identity': 'FF-UB-09', 'version': 2,
        'status': 'MATCHED_HEAD_FIT_BOUND_BEFORE_TRAINING',
        'fit_source_sha256': sha(HERE / 'fit.py'),
        'extract_source_sha256': sha(HERE / 'extract.py'),
        'score_source_sha256': sha(HERE / 'score.py'),
        'public_clause_source_sha256': sha(HERE / 'public_clause.py'),
        'selector_source_sha256': sha(HERE / 'selector.py'),
        'prepare_source_sha256': sha(HERE / 'prepare_v02.py'),
        'design_freeze_sha256': sha(OUT / 'DESIGN-FREEZE-v02.json'),
        'cases_sha256': sha(OUT / 'CASES-v02.jsonl'),
        'train_rows': len(train), 'train_families': 336, 'dev_rows': len(dev),
        'dev_families': 102, 'family_overlap': 0,
        'features': {
            'unique_texts': len(q), 'question_features_sha256': sha(OUT / 'question-features-v02.npy'),
            'candidate_features_sha256': sha(OUT / 'candidate-features-v02.npy'),
            'width_control_features_sha256': sha(OUT / 'width_control-features-v02.npy'),
            'q_cache_reused_exact_full_text': 510, 'q_fresh_same_encoder_pass': 448,
            'q_cache_reextraction_max_abs_delta': extraction['question_cache_max_abs_reextraction_delta'],
        },
        'head_fit': read(OUT / 'DESIGN-FREEZE-v02.json')['fit'],
        'reference_only_scoring': 'frozen FF-UB-07 case-aligned compiled probabilities; no head fitting',
        'frozen_parent_manifest_hashes': {str(root): sha(root / 'RUN-MANIFEST.json') for root in parents},
        'dev_head_scores_or_metrics_exist': False,
        'protected_evaluation_opened': False,
    }
    write(OUT / 'HEAD-FIT-FREEZE-v02.json', freeze)
    print('HEAD_FIT_BOUND_BEFORE_TRAINING', {
        'train_rows': len(train), 'train_families': 336, 'dev_rows': len(dev),
        'q_cache_reuse': 510, 'q_fresh': 448, 'fit_source': freeze['fit_source_sha256'],
    }, flush=True)


if __name__ == '__main__':
    main()
