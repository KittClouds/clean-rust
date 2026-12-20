"""Bind the one fixed name-augmentation design before encoder or DEV head contact."""
from datetime import datetime, timezone

from common import *


def main():
    parents = verify_inputs(full=True)
    prep = read(OUT / 'PREPARATION.json')
    tests = read(OUT / 'TESTS.json')
    assert tests['status'] == 'PASS' and tests['encoder_loaded'] is False
    assert prep['encoder_loaded'] is False and prep['head_loaded_or_trained'] is False
    assert prep['dev_performance_used_for_design'] is False
    assert prep['train_rows'] == 448 and prep['train_families'] == 336
    assert prep['renderings_per_family'] == 4 and prep['rendering_count'] == 1792
    assert prep['sampling_schedule_shape'] == [225, 336]
    assert not (OUT / 'DESIGN-FREEZE.json').exists()
    files = {}
    for name in ('common.py', 'nameview.py', 'prepare.py', 'tests.py', 'freeze_design.py',
                 'extract.py', 'fit.py', 'score.py', 'verify.py', 'finish.py'):
        path = HERE / name
        assert path.is_file()
        files[name] = sha(path)
    parent_heads = {
        'UB09_candidate_head': sha(UB09 / 'candidate-head-v02.pt'),
        'UB09_candidate_scaler': sha(UB09 / 'candidate-TRAIN-SCALER-v02.npz'),
        'UB09_DEV_features': sha(UB09 / 'candidate-features-v02.npy'),
        'UB09_DEV_compiled_probabilities': sha(UB09 / 'candidate-probabilities-v02.npy'),
    }
    manifest = {
        'identity': 'FF-UB-10', 'status': 'NAME_DESIGN_FROZEN_BEFORE_ENCODER_OR_DEV_SCORING',
        'frozen_at_utc': datetime.now(timezone.utc).isoformat(),
        'parent_identity': str(UB09), 'parent_run_manifest_sha256': sha(UB09 / 'RUN-MANIFEST.json'),
        'parent_artifact_sha256': parent_heads,
        'head': 'one FF-UB-09 candidate interface head, 1536 -> 64 GELU dropout0.1 -> 3, 98,563 parameters',
        'encoder': 'same frozen UltraBERT FP32; no adaptation',
        'training_rows': 448, 'training_families': 336, 'derived_public_contrasts': 112,
        'rendering_bank': ['original_names', 'rename_1', 'rename_2', 'rename_3'],
        'name_seed': NAME_SEED, 'name_pool_size': 3072, 'name_pool_lanes': 3,
        'held_renamed_dev_names_excluded': True,
        'bijective_per_family_per_renaming': True,
        'simultaneous_whole_token_replacement': True,
        'views_share_public_observation_semantics_and_positive_label': True,
        'root_draw_per_epoch_shared_by_original_and_derived_contrast_rows': True,
        'sampler_seed': SAMPLER_SEED, 'epochs': 225, 'optimizer_updates': 900,
        'row_presentations': 100800, 'batch_size': 128,
        'scaler': 'TRAIN-only mean/std over all four fixed renderings equally weighted; std floor 1e-5',
        'head_init_and_torch_order_dropout_seed': SEED,
        'optimizer': 'AdamW lr=0.001 weight_decay=0.01',
        'fixed_final_epoch': True, 'dev_checkpoint_or_threshold_selection': False,
        'candidate_pool': 'same item-conditioned HOLDS sentence selector and 50/50 closure pooling from FF-UB-09',
        'control_head_or_other_arm': False,
        'dev_inputs': 'unchanged FF-UB-09 six-view HOLDS rows; exact sealed candidate features and outputs as comparator',
        'feature_reuse': 'exact original TRAIN full-text features only; exact unchanged DEV full-text features only at score time',
        'new_worlds_generated': False, 'protected_evaluation_opened': False,
        'train_dev_family_overlap': prep['train_dev_family_overlap'],
        'schedule_rendering_counts': prep['schedule_rendering_counts'],
        'rendered_unique_text_count': prep['unique_train_texts'],
        'new_renamed_train_text_count': prep['new_unique_renamed_train_texts'],
        'test_result_sha256': sha(OUT / 'TESTS.json'),
        'preparation_sha256': sha(OUT / 'PREPARATION.json'),
        'name_pool_sha256': sha(OUT / 'NAME-POOL.json'),
        'mapping_sha256': sha(OUT / 'NAME-MAPPINGS.jsonl'),
        'rendering_sha256': sha(OUT / 'TRAIN-RENDERINGS.jsonl'),
        'schedule_sha256': sha(OUT / 'SAMPLING-SCHEDULE.npy'),
        'implementation_sha256': files,
        'parents': {str(root): {'status': m['status'], 'run_manifest_sha256': sha(root / 'RUN-MANIFEST.json')}
                    for root, m in parents.items()},
    }
    write(OUT / 'DESIGN-FREEZE.json', manifest)
    print('DESIGN_FROZEN', sha(OUT / 'DESIGN-FREEZE.json'), flush=True)


if __name__ == '__main__':
    main()
