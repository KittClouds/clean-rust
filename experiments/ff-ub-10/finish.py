"""Write the report, source snapshot and immutable completion seal."""
from datetime import datetime, timezone
import shutil

from common import *


def pct(value):
    return f"{100.0 * value:.1f}%"


def main():
    parents = verify_inputs(full=True)
    design = read(OUT / 'DESIGN-FREEZE.json')
    replay = read(OUT / 'REPLAY.json')
    fit = read(OUT / 'FIT-RECEIPT.json')
    extraction = read(OUT / 'EXTRACTION.json')
    metrics = read(OUT / 'METRICS.json')['condition_metrics']
    paired = read(OUT / 'PAIRED-DIAGNOSTICS.json')
    assert design['status'] == 'NAME_DESIGN_FROZEN_BEFORE_ENCODER_OR_DEV_SCORING'
    assert replay['status'] == 'PASS' and replay['parent_artifacts_unchanged']
    assert fit['optimizer_updates'] == 900 and fit['row_presentations'] == 100800
    assert extraction['new_name_texts_encoded'] + extraction['exact_ub09_original_train_feature_reuse'] == extraction['unique_training_texts']
    assert not (OUT / 'REPORT.md').exists() and not (OUT / 'RUN-MANIFEST.json').exists()

    files = sorted(p for p in HERE.glob('*.py') if p.is_file())
    source_hashes = {p.name: sha(p) for p in files}
    assert source_hashes == design['implementation_sha256'], 'source changed after design freeze'
    source_dir = OUT / 'source'
    source_dir.mkdir()
    for path in files:
        shutil.copyfile(path, source_dir / path.name)
    source_snapshot = {
        'identity': 'FF-UB-10 source snapshot',
        'design_freeze_sha256': sha(OUT / 'DESIGN-FREEZE.json'),
        'files': {f'source/{name}': digest for name, digest in source_hashes.items()},
    }
    write(OUT / 'SOURCE-SNAPSHOT.json', source_snapshot)

    lines = [
        '# FF-UB-10: name-rendering robustness for item-conditioned HOLDS evidence',
        '',
        '## Scope',
        '',
        'This exploratory DEV experiment trained one readout head on the existing 448 TRAIN rows from 336 HOLDS families, including 112 public wrong-holder contrasts. It keeps the frozen UltraBERT backbone and FF-UB-09 item-conditioned evidence interface. The only intervention is consistent whole-name rendering: each TRAIN case has its original names and three fixed bijective renamings, drawn by family and epoch so each public contrast shares its family rendering.',
        '',
        'The name pool contains 3,072 names and excludes original TRAIN names and display names from the existing renamed DEV view. The name mappings and four-view bank were fixed before encoder extraction or DEV scoring. The head used the same 1536→64 GELU/dropout→3 architecture and initialization as FF-UB-09; it trained for 225 fixed epochs (900 updates, 100,800 row presentations). Its scaler was refit on TRAIN features across all four fixed name views, so the measured change includes both name augmentation and the resulting TRAIN-only scaler change. No backbone adaptation, new worlds, threshold selection, or protected evaluation occurred.',
        '',
        '## Results on the unchanged 612-case HOLDS DEV set',
        '',
        '| View | FF-UB-09 candidate | FF-UB-10 name-trained head | Δ accuracy | FF-UB-10 TRUE / FALSE / UNKNOWN recall |',
        '|---|---:|---:|---:|---|',
    ]
    for view in VIEWS:
        old = metrics['UB09_CANDIDATE']['by_view'][view]
        new = metrics['NAME_AUGMENTED']['by_view'][view]
        recalls = new['recall']
        lines.append(f"| {view} | {pct(old['accuracy'])} | {pct(new['accuracy'])} | {100*(new['accuracy']-old['accuracy']):+.1f} pp | {pct(recalls['TRUE'])} / {pct(recalls['FALSE'])} / {pct(recalls['UNKNOWN'])} |")
    old_all, new_all = metrics['UB09_CANDIDATE']['all_612'], metrics['NAME_AUGMENTED']['all_612']
    truth_old = paired['by_condition']['UB09_CANDIDATE']['summary_truth_changing_34']
    truth_new = paired['by_condition']['NAME_AUGMENTED']['summary_truth_changing_34']
    truth_ci = paired['paired_bootstrap']['comparisons']['truth_changing_34_roots']['both_views_correct']
    all_ci = paired['paired_bootstrap']['comparisons']['all_102_roots']['both_views_correct']
    lines += [
        '',
        f"Across all 612 cases, accuracy was {pct(old_all['accuracy'])} for FF-UB-09 and {pct(new_all['accuracy'])} for FF-UB-10. FF-UB-10 confusion matrix (true rows, predicted columns; TRUE, FALSE, UNKNOWN) was `{new_all['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN']}`.",
        '',
        f"For the 34 truth-changing base/entity-swap family pairs, both views were correct for {int(truth_old['both_views_correct'])}/34 under FF-UB-09 and {int(truth_new['both_views_correct'])}/34 under FF-UB-10. The paired family-bootstrap difference in both-correct rate was {100*truth_ci['delta']:+.1f} pp (95% CI {100*truth_ci['paired_root_bootstrap_95CI'][0]:+.1f} to {100*truth_ci['paired_root_bootstrap_95CI'][1]:+.1f} pp). Across all 102 roots, the analogous difference was {100*all_ci['delta']:+.1f} pp (95% CI {100*all_ci['paired_root_bootstrap_95CI'][0]:+.1f} to {100*all_ci['paired_root_bootstrap_95CI'][1]:+.1f} pp). These are paired descriptive DEV contrasts, not a generalization estimate.",
        '',
        f"On the renamed view, UNKNOWN recall was {pct(metrics['UB09_CANDIDATE']['by_view']['renamed']['recall']['UNKNOWN'])} for FF-UB-09 and {pct(metrics['NAME_AUGMENTED']['by_view']['renamed']['recall']['UNKNOWN'])} for FF-UB-10; UNKNOWN precision was {pct(metrics['NAME_AUGMENTED']['by_view']['renamed']['precision']['UNKNOWN'])} for FF-UB-10, and its predicted-UNKNOWN rate was {pct(metrics['NAME_AUGMENTED']['by_view']['renamed']['predicted_unknown_rate'])}. The full per-view confusion, recall, confidence, false-certainty, and false-abstention values are in `METRICS.json`.",
        '',
        '## Interpretation and limits',
        '',
        'Name-view training tests whether this frozen readout interface can better tolerate a small fixed family of consistent entity renamings. It does not establish robustness to arbitrary names, unseen grammar, or new worlds. Because the scaler was refit over the four TRAIN views and both augmented-name exposure and scaler distribution changed together, this run does not isolate a pure name-augmentation mechanism. The unchanged FF-UB-09 DEV features were reused exactly; no new DEV text was encoded.',
        '',
        '## Cost and verification',
        '',
        f"The frozen encoder freshly encoded {extraction['new_name_texts_encoded']} unique renamed TRAIN texts and reused {extraction['exact_ub09_original_train_feature_reuse']} exact FF-UB-09 original TRAIN text features ({extraction['encoded_text_seconds_excluding_load']:.2f} encoder seconds; {extraction['cuda_peak_allocated_bytes']} peak allocated GPU bytes). The single-head fit took {fit['seconds']:.2f} seconds. Fresh-process replay passed {replay['input_name_rendering_semantic_replays']} public semantic/name-rendering checks, {replay['independent_metric_replays']} metric checks, and {replay['paired_root_and_bootstrap_replays']} paired/bootstrap checks. Maximum sampled feature re-extraction delta was {replay['sample_feature_max_abs_delta']:.3g}; the saved-head probability replay deltas were positive={replay['head_score_max_abs_deltas']['positive']:.3g}, compiled={replay['head_score_max_abs_deltas']['compiled']:.3g}, with exact argmax agreement. All parent package hashes were unchanged.",
        '',
        f"Design freeze SHA-256: `{sha(OUT / 'DESIGN-FREEZE.json')}`.",
        '',
    ]
    (OUT / 'REPORT.md').write_text('\n'.join(lines), encoding='utf-8', newline='\n')

    parent_hashes = {str(root): sha(root / 'RUN-MANIFEST.json') for root in parents}
    assert parent_hashes == replay['parent_run_manifest_hashes_after']
    output_files = sorted(p for p in OUT.rglob('*') if p.is_file()
                          and p.name not in ('RUN-MANIFEST.json', 'COMPLETION-RECEIPT-v02.json'))
    manifest = {
        'identity': 'FF-UB-10', 'status': 'COMPLETE_AND_REPLAYED',
        'created_at_utc': datetime.now(timezone.utc).isoformat(),
        'model_revision': REVISION, 'parent_run_manifest_hashes': parent_hashes,
        'design_freeze_sha256': sha(OUT / 'DESIGN-FREEZE.json'),
        'report_sha256': sha(OUT / 'REPORT.md'),
        'replay_sha256': sha(OUT / 'REPLAY.json'),
        'source_snapshot_sha256': sha(OUT / 'SOURCE-SNAPSHOT.json'),
        'files': {p.relative_to(OUT).as_posix(): sha(p) for p in output_files},
        'protected_evaluation_opened': False, 'new_worlds_generated': False,
        'backbone_adaptation': False, 'threshold_selection': False,
    }
    write(OUT / 'RUN-MANIFEST.json', manifest)
    receipt = {
        'identity': 'FF-UB-10', 'status': 'COMPLETE_AND_REPLAYED',
        'run_manifest_sha256': sha(OUT / 'RUN-MANIFEST.json'),
        'report_sha256': sha(OUT / 'REPORT.md'),
        'replay_sha256': sha(OUT / 'REPLAY.json'),
        'parent_run_manifest_hashes': parent_hashes,
    }
    write(OUT / 'COMPLETION-RECEIPT-v02.json', receipt)
    print('SEALED', sha(OUT / 'RUN-MANIFEST.json'), 'files', len(output_files), flush=True)


if __name__ == '__main__':
    main()
