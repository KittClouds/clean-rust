"""Freeze the diagnostic budget and source identities before feature extraction."""
import shutil

from common import *


def main():
    assert not OUT.exists(), f'output already exists: {OUT}'
    input_identity = verify_inputs()
    hashes = source_hashes()
    OUT.mkdir(parents=True)
    archived = OUT / 'source'
    archived.mkdir()
    for name, digest in hashes.items():
        shutil.copy2(HERE / name, archived / name)
        assert sha(archived / name) == digest
    expected_parents = {path: value['run_manifest_sha256']
                        for path, value in input_identity['parents'].items()}
    write(OUT / 'PLAN-FREEZE.json', {
        'identity': 'FF-UB-14-INFORMATION-LEDGER',
        'status': 'PROSPECTIVE_PLAN_FROZEN_BEFORE_FEATURES_OR_PROBE_FIT',
        'objective': 'locate public completeness-bit accessibility, pooling survival, and frozen UB12 readout use',
        'scope': 'synthetic diagnostic FIT probes and matched inference-only parent-panel interventions',
        'namespace': NAMESPACE,
        'fit_population': {
            'families': 120, 'rows_per_family': 8,
            'accepted_regions': {'1': 40, '2': 40, '3': 40},
            'candidate_jobs': 'positive_status=1, negative=false, stratum=regular, even cell_index 10000..10158 by region; at most 80 candidates per region',
            'acceptance_rule': 'input-only: accept the first 40 per region whose exact normalized text is unique within the family, across accepted FIT families, all prior public input rows, and frozen parent-panel UB12 inputs; reject whole candidate family on collision and record hashes/reasons',
            'collision_policy': 'no output, label, error, feature, or performance criterion; audit accepted text globally and across TRAIN/DEV/HOLDOUT before DATA-FREEZE',
            'split': 'per region, sort by SHA256(seed,family_id); 24 TRAIN, 8 DEV, 8 HOLDOUT',
            'row_factors': ['direct or paraphrase', 'unlisted holder or observed-holder TRUE control', 'complete or partial'],
            'expected_labels': {'unlisted_holder': {'complete': 'FALSE', 'partial': 'UNKNOWN'},
                                'positive_fact_control': {'complete': 'TRUE', 'partial': 'TRUE'}},
            'dev_use': 'descriptive only; no model, regularizer, threshold, or checkpoint selection'},
        'external_evaluation': {
            'identity': 'parent FF-UB-14A-COMPLETENESS-SWITCH run with FF-UB-14 panel freeze, 60 families, UB12 arm only',
            'run_manifest_sha256': PANEL_RUN_SHA256,
            'rows': 480, 'use': 'held-out scoring only after probe and patch definitions are fixed',
            'styles': 'direct primary; paraphrase secondary and clustered with the same family',
            'labels': 'used only for evaluation summaries; never for fitting, normalization, tuning, or patch choice'},
        'model': {'revision': REVISION, 'parameters': 151032576,
                  'dtype': 'FP32', 'attention': 'SDPA', 'TF32': False,
                  'padding_mask': 'pass original tokenizer attention_mask',
                  'depths': list(DEPTHS),
                  'depth_definition': 'post-transformer-block output; depth 24 passes through frozen final RMSNorm'},
        'representation_surfaces': {
            'per_depth': ['marker_complete', 'inventory_mean', 'closure_mean',
                          'candidate_fact_mean', 'control_fact_mean', 'question_mean', 'sequence_mean'],
            'depth_24_additional': ['production_q_e'],
            'marker_rule': 'the single word complete in the first location/holder inventory heading, identical lexical span within each contract pair',
            'inventory_rule': 'mean over the complete first location/holder inventory sentence; explicit engineered public selector',
            'closure_rule': 'frozen UB09 selector closure_spans, same selector in both contracts',
            'fact_rules': 'frozen UB09 candidate_fact_spans select HOLDS facts for the queried item',
            'paired_control_rule': 'for matched unrelated-token interventions, choose one noncandidate factual sentence per selected candidate fact by SHA256(canonical_question NUL exact fact sentence NUL sentence_index); the selector excludes the completeness inventory and labels, and is pair-invariant when public facts and canonical question match',
            'question_rule': 'all non-special question tokens; sequence_rule: all attended non-special tokens'},
        'diagnostic_readouts': {
            'tasks': {'completeness_bit': 'complete versus partial, balanced logistic regression',
                      'observable_label': 'TRUE/FALSE/UNKNOWN, class-balanced logistic regression'},
            'features': 'raw frozen hidden-state means; standardize with TRAIN-family mean and std floor 1e-5',
            'estimator': 'full-batch Torch CPU FP64 multinomial logistic regression; standardization is TRAIN mean/std with std floor 1e-5; objective is sum(class_weight[y]*per_row_CE)/sum(class_weight[y]) + 0.5*||W||^2 (C=1), intercept unpenalized, class weights N/(K*n_class); LBFGS lr=1, max_iter=250, max_eval=320, tolerance_grad=1e-8, tolerance_change=1e-10, history_size=30, strong_wolfe line search',
            'fit_rows': 'FIT TRAIN split only; family-grouped split; no regularizer sweep or threshold tuning',
            'total_fixed_models_max': 60,
            'cue_control': ['token_count', 'question_start', 'inventory_start', 'inventory_length',
                            'closure_start', 'closure_length', 'marker_start', 'candidate_fact_start'],
            'cue_control_fit': 'same fixed estimator on listed scalar cues; train split only'},
        'readout_interventions': {
            'weights': 'frozen UB12 candidate-head.pt and TRAIN-SCALER.npz; no changes',
            'rows': 'all 480 frozen parent-panel UB12 inputs; fixed direct/paraphrase and both contract directions',
            'variants': [
                'counterpart_closure: hold recipient q and selected fact fixed, replace closure mean with same-family, same-style, same-kind opposite-contract donor, then recompute e=.5*fact+.5*closure',
                'full_counterpart: use exact opposite-contract same-family q/e pooled feature as positive reference',
                'unrelated_token_delta: keep recipient production q/e fixed, then add .5*(opposite-contract same-family paired_control_fact_donor-paired_control_fact_recipient) to e using the predeclared pair-invariant public-fact selector; it may still carry contextual information',
            'unrelated_family_closure: replace closure mean with deterministic different-family donor matched by style, kind, contract, and region'],
            'primary_expected': 'unlisted-holder FALSE<->UNKNOWN movement with TRUE-control preservation',
            'off_manifold_caveat': 'contextual components share upstream information; report intervention as bounded component sensitivity, not pure causal disentanglement',
            'reported': ['probabilities and logits', 'argmax transitions', 'target-class shifts', 'confidence shifts', 'pooled-feature update RMS', 'family-paired bootstrap CIs'],
            'bootstrap': {'unit': 'family, keeping styles and paired contracts together', 'replicates': 5000, 'seed': 20261015, 'interval': 'percentile 2.5%,97.5%' }},
        'selection_and_claim_limits': {
            'no_conditional_MI': True, 'failed_probe_does_not_establish_absence': True,
            'probe_success_is_not_open_world_policy': True,
            'scaler_is_invertible': 'do not claim information loss from standardization alone; report conditioning and readout behavior',
            'no_champion_training_or_protected_evaluation': True,
            'no_next_mechanism_or_search': True},
        'budget': {'candidate_families_max': 240, 'feature_inputs_max': 1440,
                   'batch_size': 4, 'max_tokens': 2048,
                   'truncation': False, 'probe_models_max': 60,
                   'intervention_rows_max': 1920, 'GPU_passes': 1,
                   'no_retries_after_source_or_input_drift': True},
        'replay_tolerances': {'feature_max_abs': 1e-4, 'probability_max_abs': 1e-6},
        'post_freeze_parent_instrumentation_gate': {
            'join': 'exact normalized UB12 text plus preserved parent cache unique_index',
            'feature_check': 'reconstructed ledger q/e versus sealed parent FEATURES.npy, max_abs <= 1e-4',
            'head_check': 'unchanged UB12 head argmax versus sealed parent UB12 panel prediction rows',
            'batch_note': 'parent and ledger padded groups may differ; record small FP32 delta separately and keep frozen tolerance',
            'use': 'instrumentation replay only; cannot select probes, patches, thresholds, or conclusions'},
        'parent_manifest_sha256': expected_parents,
        'parent_panel_manifest_sha256': PANEL_RUN_SHA256,
        'source_sha256': hashes,
        'verified_model_files_sha256': input_identity['model_files'],
        'bank_source_sha256': input_identity['bank_source_sha256'],
        'protected_evaluation_opened': False})
    print('PLAN_FROZEN', OUT, flush=True)


if __name__ == '__main__':
    main()
