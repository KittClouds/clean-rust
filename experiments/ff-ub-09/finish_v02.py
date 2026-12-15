"""Write the sealed FF-UB-09 v02 report and provenance bundle."""
import json
import shutil

from common import *


def pct(value):
    return f'{100 * value:.1f}%'


def pp(value):
    return f'{100 * value:+.1f} pp'


def main():
    parents = verify_inputs(full=True)
    replay = read(OUT / 'REPLAY-v02.json')
    assert replay['status'] == 'PASS' and replay['fresh_process']
    assert replay['parent_artifacts_unchanged'] and not replay['protected_evaluation_opened']
    assert replay['head_score_max_abs_deltas']['CANDIDATE_positive'] == 0
    assert replay['head_score_max_abs_deltas']['WIDTH_CONTROL_positive'] == 0
    assert replay['head_score_max_abs_deltas']['CANDIDATE_compiled'] == 0
    assert replay['head_score_max_abs_deltas']['WIDTH_CONTROL_compiled'] == 0
    identities = {}
    for root, manifest in parents.items():
        identities[str(root)] = {
            'identity': manifest.get('identity', root.name),
            'status': manifest['status'], 'model_revision': manifest['model_revision'],
            'run_manifest_sha256': sha(root / 'RUN-MANIFEST.json'),
        }
    write(OUT / 'PARENT-IDENTITIES-v02.json', identities)

    source_dir = OUT / 'source'
    source_dir.mkdir(exist_ok=True)
    source_hashes = {}
    for path in sorted(HERE.glob('*.py')):
        target = source_dir / path.name
        shutil.copyfile(path, target)
        source_hashes['source/' + path.name] = sha(target)
    model_files = read(BASE / 'EXTRACTION.json')['model_files']
    snapshot = {
        'identity': 'FF-UB-09', 'version': 2, 'source_files': source_hashes,
        'design': 'HOLDS-only candidate contextual-fact pool versus equal-width unrelated-fact pool',
        'training_amendment': '336 original HOLDS TRAIN cases plus 112 public-clause alternate-holder FALSE queries; same 336 families and observations',
        'fit_source_sha256': sha(HERE / 'fit.py'),
        'selector_source_sha256': sha(HERE / 'selector.py'),
        'scorer_source_sha256': sha(HERE / 'score.py'),
        'verifier_source_sha256': sha(HERE / 'verify_v02.py'),
        'completion_source_sha256': sha(HERE / 'finish_v02.py'),
        'model_revision': REVISION, 'frozen_model_files': model_files,
        'frozen_parent_sources': {
            'BASE/source/extract.py': parents[BASE]['files']['source/extract.py'],
            'BASE/source/fit.py': parents[BASE]['files']['source/fit.py'],
            'BASE/source/english.py': parents[BASE]['files']['source/english.py'],
            'UB02/source/pooling.py': parents[UB02]['files']['source/pooling.py'],
            'UB07/source/compiler.py': parents[UB07]['files']['source/compiler.py'],
            'UB07/source/runtime.py': parents[UB07]['files']['source/runtime.py'],
        },
        'parents': identities,
        'superseded_before_fit': ['PREPARATION.json', 'DESIGN-FREEZE.json'],
        'preserved_failed_attempts': [
            'attempts/score-01', 'attempts/verify-01', 'attempts/verify-02',
            'attempts/verify-03',
        ],
        'public_truth_only': True, 'new_worlds_generated': False,
        'protected_evaluation_opened': False,
    }
    write(OUT / 'SOURCE-SNAPSHOT-v02.json', snapshot)

    metrics = read(OUT / 'METRICS-v02.json')['condition_metrics']
    paired = read(OUT / 'PAIRED-DIAGNOSTICS-v02.json')
    fit = read(OUT / 'FIT-SPEC-v02.json')
    extraction = read(OUT / 'EXTRACTION.json')
    scoring = read(OUT / 'SCORING-v02.json')
    all102 = paired['paired_bootstrap']['comparisons']['all_102_roots']
    tc34 = paired['paired_bootstrap']['comparisons']['truth_changing_34_roots']
    cm_order = 'true rows / predicted columns in TRUE, FALSE, UNKNOWN order'

    rows_md = [
        '| Condition | Accuracy | TRUE recall | FALSE recall | UNKNOWN recall | Confusion matrix | Correct / incorrect mean confidence |',
        '|---|---:|---:|---:|---:|---|---:|',
    ]
    for name in ('CANDIDATE', 'WIDTH_CONTROL', 'REFERENCE'):
        item = metrics[name]['all_612']
        rows_md.append(
            f"| {name} | {pct(item['accuracy'])} | {pct(item['recall']['TRUE'])} | "
            f"{pct(item['recall']['FALSE'])} | {pct(item['recall']['UNKNOWN'])} | "
            f"`{item['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN']}` | "
            f"{item['mean_max_confidence_correct']:.3f} / {item['mean_max_confidence_incorrect']:.3f} |"
        )

    view_rows = ['| DEV view | Candidate | Width control | Historical reference |', '|---|---:|---:|---:|']
    view_names = ('base', 'paraphrase', 'renamed', 'negated', 'distractors', 'entity_swap')
    for view in view_names:
        accs = [metrics[c]['by_view'][view]['accuracy'] for c in ('CANDIDATE', 'WIDTH_CONTROL', 'REFERENCE')]
        view_rows.append(f'| {view} | ' + ' | '.join(pct(x) for x in accs) + ' |')

    truth_ci = tc34['both_views_correct']['CANDIDATE_minus_WIDTH_CONTROL']
    all_ci = all102['mean_two_view_accuracy']['CANDIDATE_minus_WIDTH_CONTROL']
    all_both_ci = all102['both_views_correct']['CANDIDATE_minus_WIDTH_CONTROL']
    truth_acc_ci = tc34['mean_two_view_accuracy']['CANDIDATE_minus_WIDTH_CONTROL']
    unknown_lines = []
    for condition in ('CANDIDATE', 'WIDTH_CONTROL', 'REFERENCE'):
        renamed = metrics[condition]['by_view']['renamed']
        correct_unknown = renamed['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN'][2][2]
        unknown_lines.append(f"{condition} {correct_unknown}/34 ({pct(correct_unknown / 34)})")

    report = [
        '# FF-UB-09: trained contextual evidence readout', '',
        'This small existing-DEV experiment compared two newly trained evidence readouts over frozen UltraBERT representations: a question vector plus an item-conditioned HOLDS fact pool (CANDIDATE), and the same-width question vector plus unrelated factual sentences (WIDTH_CONTROL). The frozen UB-07 compiled question-only system is shown as historical context. This is an exploratory result on existing HOLDS examples; it is not a new-world or general English claim.', '',
        '## Design and training amendment', '',
        'Both trained heads consume 1,536 values and use the same `1536 → 64 GELU → 3` architecture (98,563 parameters), seed, initialization, optimizer, batch order, dropout RNG, per-arm TRAIN-only scaler, and fixed-final-epoch rule. The encoder stayed frozen. The question compiler produced a positive proposition vector; its deterministic three-valued NOT operator was applied after the head, preserving UNKNOWN. No DEV threshold or checkpoint was selected.', '',
        'Before fitting, a public-text audit found that the original 336 HOLDS TRAIN examples perfectly tied selected item-HOLDS evidence presence to the TRUE target. The original 336-row plan was superseded before fitting. The fixed v02 training set retains those rows and adds 112 alternate-holder FALSE questions derived from the same public observations and visible names, reusing the same 336 families; no world or observation was generated. This breaks the shortcut while keeping family exposure fixed. Both new heads use 448 rows for 225 epochs: 900 optimizer updates and 100,800 row presentations per head, preserving the specified update and presentation budget. The historical UB-07 head instead used its earlier 1,008-row all-predicate training set, so the reference is not a matched retraining comparison.', '',
        'The selector receives only observation text and the displayed item name. CANDIDATE pools every parsed public HOLDS sentence whose object is that item, without using the proposed holder. WIDTH_CONTROL deterministically selects the same number of unrelated factual sentences from those same input strings. Both use the same public completeness sentences and the fixed group-balanced evidence mean (half selected-fact mean, half closure mean; closure alone if there is no selected fact). The finite English clause parser supports the existing renderer forms and paraphrase; this is not an unrestricted-language selector.', '',
        '## Existing DEV results', '',
        'The 612 rows are 102 existing HOLDS root/family units across base, paraphrase, renamed, negated, distractors, and entity-swap views. Confusion matrices use ' + cm_order + '. The primary comparison is CANDIDATE versus WIDTH_CONTROL; REFERENCE is historical context.', '',
        *rows_md, '',
        'Per-view accuracy:', '',
        *view_rows, '',
        'Across 102 paired root units, candidate mean two-view accuracy exceeded width control by ' + pp(all_ci['delta']) + f" (paired root bootstrap 95% CI {pp(all_ci['paired_root_bootstrap_95CI'][0])} to {pp(all_ci['paired_root_bootstrap_95CI'][1])}); both views were correct for 83/102 candidate roots and 73/102 control roots, a difference of {pp(all_both_ci['delta'])} (95% CI {pp(all_both_ci['paired_root_bootstrap_95CI'][0])} to {pp(all_both_ci['paired_root_bootstrap_95CI'][1])}).", '',
        f"For the 34 roots whose base/entity-swap labels change, both views were correct for 33/34 CANDIDATE versus 23/34 WIDTH_CONTROL. The paired both-correct difference was {pp(truth_ci['delta'])} (95% CI {pp(truth_ci['paired_root_bootstrap_95CI'][0])} to {pp(truth_ci['paired_root_bootstrap_95CI'][1])}). Mean two-view accuracy differed by {pp(truth_acc_ci['delta'])} (95% CI {pp(truth_acc_ci['paired_root_bootstrap_95CI'][0])} to {pp(truth_acc_ci['paired_root_bootstrap_95CI'][1])}). The historical reference got both views right on 10/34 roots.", '',
        f"UNKNOWN performance was not uniform. On all 612 rows, UNKNOWN recall was {metrics['CANDIDATE']['all_612']['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN'][2][2]}/204 ({pct(metrics['CANDIDATE']['all_612']['recall']['UNKNOWN'])}) for candidate, {metrics['WIDTH_CONTROL']['all_612']['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN'][2][2]}/204 ({pct(metrics['WIDTH_CONTROL']['all_612']['recall']['UNKNOWN'])}) for width control, and {metrics['REFERENCE']['all_612']['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN'][2][2]}/204 ({pct(metrics['REFERENCE']['all_612']['recall']['UNKNOWN'])}) for reference. On renamed UNKNOWN cases the counts were " + ', '.join(unknown_lines) + ". All three conditions correctly returned UNKNOWN on the 34 base UNKNOWN cases and on the 34 entity-swap UNKNOWN cases, but candidate/reference/control recall differed on the other views. Incorrect predictions remained confident on average (candidate 0.901, control 0.900, reference 0.924 mean maximum probability).", '',
        '## Interpretation and replay', '',
        'The item-conditioned pool outperformed an equal-width unrelated-fact pool under this fixed training amendment, including on the small truth-changing slice. That supports a bounded claim that selected public item-HOLDS evidence helped this trained readout on these existing DEV rows. The candidate also exceeded the historical reference, but the two heads used different training populations and budgets per epoch; the reference gap cannot be assigned solely to evidence pooling. The remaining renamed-view and UNKNOWN errors show that this does not establish general holder binding or reliable three-valued reasoning.', '',
        f"Fresh-process replay passed: {replay['public_train_clause_replays']} public TRAIN label replays, {replay['input_only_selector_replays']} selector replays, {replay['independent_metric_replays']} metric replays, {replay['independent_paired_root_and_bootstrap_replays']} paired/root-bootstrap checks, and sampled full-feature re-extractions with maximum delta {replay['sampled_max_abs_feature_delta']:.3g}. Re-scoring saved features reproduced both heads and the compiled probabilities with maximum difference 0. Parent manifest hashes remained unchanged. The first isolated single-row replay for one feature was batch-shape-sensitive; its 1.316e-4 delta is retained in `attempts/verify-03`; replaying that row in its original length-sorted batch restored the inherited 1e-4 gate with a maximum delta of {replay['sampled_max_abs_feature_delta']:.3g}.", '',
        f"Extraction encoded {extraction['fresh_contextual_hidden_extractions']} unique full texts (10.09 seconds excluding model load; {extraction['total_seconds_including_load']:.2f} seconds including load), reused {extraction['q_feature_cache_reuse']} exact UB-07 question features, and freshly produced the 448 TRAIN question vectors in the same pass. The scoring pass took {scoring['score_seconds_excluding_model_load']:.2f} seconds; each head fit for {fit['optimizer_updates_per_arm']} updates. Protected evaluation was not opened. The source, data, predictions, errors, timing, fit artifacts, failures, and parent identities are preserved in this package.",
    ]
    report_text = '\n'.join(report) + '\n'
    with (OUT / 'REPORT.md').open('x', encoding='utf-8') as stream:
        stream.write(report_text)

    result = {
        'identity': 'FF-UB-09', 'version': 2, 'status': 'COMPLETE_AND_REPLAYED',
        'inference_and_training_scope': 'two small trained readout heads; frozen encoder; existing TRAIN/DEV only',
        'protected_evaluation_opened': False, 'new_worlds_generated': False,
        'training_rows': fit['training_rows'], 'training_families': 336,
        'derived_public_alternate_holder_false_rows': 112,
        'dev_rows': 612, 'root_family_units': 102, 'truth_changing_pairs': 34,
        'accuracy_all_612': {c: metrics[c]['all_612']['accuracy'] for c in ('CANDIDATE', 'WIDTH_CONTROL', 'REFERENCE')},
        'truth_changing_both_correct': {'CANDIDATE': 33, 'WIDTH_CONTROL': 23, 'REFERENCE': 10},
        'candidate_minus_control_truth_changing_both_correct': truth_ci,
        'candidate_minus_control_all_root_mean_two_view_accuracy': all_ci,
        'candidate_minus_control_all_root_both_views_correct': all_both_ci,
        'replay_status': replay['status'],
        'report_sha256': bytes_sha(report_text.encode('utf-8')),
        'interpretation': 'Candidate evidence pooling beat equal-width unrelated facts on this amended training setup and existing HOLDS DEV; exploratory and bounded.',
    }
    write(OUT / 'RESULT-v02.json', result)

    files = {}
    for path in sorted(p for p in OUT.rglob('*') if p.is_file()
                       and p.name not in {'RUN-MANIFEST.json', 'COMPLETION-RECEIPT.json'}):
        files[path.relative_to(OUT).as_posix()] = sha(path)
    manifest = {
        'identity': 'FF-UB-09', 'version': 2, 'status': 'COMPLETE_AND_REPLAYED',
        'experiment': 'trained HOLDS contextual evidence readout versus equal-width unrelated-fact control',
        'model_revision': REVISION, 'encoder': 'frozen UltraBERT FP32',
        'heads': fit['architecture'], 'parameters_per_head': fit['parameters_each'],
        'training_rows': fit['training_rows'], 'training_families': 336,
        'derived_public_alternate_holder_false_rows': 112,
        'optimizer_updates_per_head': fit['optimizer_updates_per_arm'],
        'dev_rows': 612, 'root_family_units': 102, 'truth_changing_root_units': 34,
        'new_worlds_generated': False, 'protected_evaluation_opened': False,
        'threshold_selection': False, 'parents': identities,
        'source_snapshot_sha256': sha(OUT / 'SOURCE-SNAPSHOT-v02.json'),
        'replay_sha256': sha(OUT / 'REPLAY-v02.json'), 'files': files,
    }
    write(OUT / 'RUN-MANIFEST.json', manifest)
    receipt = {
        'identity': 'FF-UB-09', 'version': 2, 'status': 'COMPLETE_AND_REPLAYED',
        'run_manifest_sha256': sha(OUT / 'RUN-MANIFEST.json'),
        'report_sha256': sha(OUT / 'REPORT.md'), 'file_count': len(files),
        'fresh_replay': 'PASS', 'protected_evaluation_opened': False,
        'training_performed': True, 'new_worlds_generated': False,
    }
    write(OUT / 'COMPLETION-RECEIPT-v02.json', receipt)
    for name, digest in files.items():
        assert sha(OUT / Path(name)) == digest, ('sealed artifact changed', name)
    assert sha(OUT / 'RUN-MANIFEST.json') == receipt['run_manifest_sha256']
    print('SEALED', receipt['run_manifest_sha256'], 'files', len(files), flush=True)


if __name__ == '__main__':
    main()
