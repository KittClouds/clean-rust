"""Only frozen extraction; reuse the exact sealed UB12 encoder/pooling kernel."""
import numpy as np
from common import *


def check_freeze():
    freeze = read(OUT / 'PANEL-FREEZE.json')
    assert freeze['status'] == 'PANEL_AND_PLAN_FROZEN_BEFORE_INFERENCE'
    for name, digest in freeze['source_sha256'].items():
        assert sha(HERE / name) == digest, ('post-freeze source drift', name)
    for name, digest in freeze['panel_sha256'].items():
        assert sha(OUT / name) == digest, ('panel drift', name)
    for root, digest in freeze['parent_manifest_hashes'].items():
        assert sha(Path(root) / 'RUN-MANIFEST.json') == digest
    assert bank_sources() == freeze['bank_source_sha256']
    return freeze


def main():
    verify_inputs(full=True)
    check_freeze()
    assert not (OUT / 'FEATURES.npy').exists()
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    features, receipt = frozen('extract', UB12).encode(unique)
    assert features.shape == (len(unique), 1536) and np.isfinite(features).all()
    save_npy(OUT / 'FEATURES.npy', features)
    receipt.update({'features_sha256': sha(OUT / 'FEATURES.npy'),
                    'unique_texts': len(unique), 'kernel_source_sha256': sha(UB12 / 'source/extract.py'),
                    'protected_evaluation_opened': False, 'training_or_fitting': False})
    write(OUT / 'EXTRACTION.json', receipt)
    print('EXTRACTION_COMPLETE', len(unique), receipt['seconds_excluding_model_load'], flush=True)


if __name__ == '__main__':
    main()
