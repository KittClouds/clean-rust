"""Versioned status receipt for the successful score write and its fixed inputs."""
from common import *


def main():
    score = read(OUT / 'SCORING-v02.json')
    assert score['version'] == 2 and score['dev_rows'] == 612
    assert read(OUT / 'FIT-SPEC-v02.json')['status'] == 'BOTH_MATCHED_HEADS_FIT_FIXED_EPOCHS'
    names = ['reference-probabilities-v02.npy', 'candidate-positive-probabilities-v02.npy',
             'candidate-probabilities-v02.npy', 'width_control-positive-probabilities-v02.npy',
             'width_control-probabilities-v02.npy', 'METRICS-v02.json',
             'PAIRED-DIAGNOSTICS-v02.json', 'PREDICTIONS-v02.jsonl', 'ERRORS-v02.jsonl']
    write(OUT / 'SCORING-RECEIPT-v02.json', {
        'identity': 'FF-UB-09', 'version': 2, 'status': 'SCORED_EXISTING_DEV_ONLY',
        'successful_scoring_source_sha256': sha(HERE / 'score.py'),
        'score_metadata_file': 'SCORING-v02.json',
        'note': 'The first score attempt stopped before outputs because the frozen UB07 CASES schema uses target_label/compiled_question; the corrected source produced this one successful score set. The base score metadata omitted only its status string, supplied by this receipt.',
        'scored_rows': 612, 'unique_dev_texts': 510,
        'outputs': {name: sha(OUT / name) for name in names},
        'fit_spec_sha256': sha(OUT / 'FIT-SPEC-v02.json'),
        'dev_neural_score_selection': False, 'threshold_selection': False,
        'protected_evaluation_opened': False,
    })
    print('SCORING_RECEIPT_BOUND', sha(OUT / 'SCORING-RECEIPT-v02.json'), flush=True)


if __name__ == '__main__':
    main()
