import shutil

from common import *


def pp(x):
    return f'{100.0 * x:.1f}%'


def fpp(x):
    return f'{100.0 * x:+.2f} pp'


def main():
    assert read(OUT / 'REPLAY.json')['status'] == 'PASS'
    assert read(OUT / 'INTERVENTION-FREEZE.json')['status'] == 'INTERVENTION_FROZEN_BEFORE_SCORING'
    assert read(OUT / 'REPLAY.json')['fresh_process'] is True
    parent_manifests = verify_inputs(full=True)
    prep = read(OUT / 'PREPARATION.json')
    census = read(OUT / 'ELIGIBILITY-CENSUS.json')
    extraction = read(OUT / 'EXTRACTION.json')
    scoring = read(OUT / 'SCORING.json')
    metrics = read(OUT / 'METRICS.json')
    paired = read(OUT / 'PAIRED-DIAGNOSTICS.json')
    replay = read(OUT / 'REPLAY.json')
    assert census['matched_control_eligible_query_count'] == 182
    assert census['roots_both_queries_eligible'] == 80
    assert census['truth_changing_roots_both_queries_eligible'] == 31
    assert read(OUT / 'RUN-MANIFEST.json') if (OUT / 'RUN-MANIFEST.json').exists() else True

    parent_identities = {}
    for root, manifest in parent_manifests.items():
        parent_identities[str(root)] = {
            'identity': manifest.get('identity', root.name),
            'status': manifest['status'], 'run_manifest_sha256': sha(root / 'RUN-MANIFEST.json'),
            'model_revision': manifest['model_revision'],
        }
    write(OUT / 'PARENT-IDENTITIES.json', parent_identities)

    # Freeze exact source bytes used, including corrected versioned scripts and preserved first attempts.
    source_dir = OUT / 'source'
    source_dir.mkdir(exist_ok=True)
    source_hashes = {}
    for path in sorted(HERE.glob('*.py')):
        target = source_dir / path.name
        shutil.copyfile(path, target)
        source_hashes[f'source/{path.name}'] = sha(target)
    snapshot = {
        'identity': 'FF-UB-08', 'source_files': source_hashes,
        'implementation': 'text-only entity-name fact selection and stable partition within the factual block',
        'intervention_code_used': 'spotlight.py', 'intervention_code_sha256': sha(HERE / 'spotlight.py'),
        'preparation_code_used': 'prepare.py', 'extraction_code_used': 'extract_v02.py',
        'scoring_code_used': 'score_v02.py', 'analysis_code_used': 'analyze_v03.py',
        'verification_code_used': 'verify.py', 'completion_code_used': 'finish.py',
        'model_revision': REVISION,
        'frozen_sources': {
            'BASE/source/english.py': parent_manifests[BASE]['files']['source/english.py'],
            'BASE/source/extract.py': parent_manifests[BASE]['files']['source/extract.py'],
            'BASE/source/fit.py': parent_manifests[BASE]['files']['source/fit.py'],
            'UB02/source/pooling.py': parent_manifests[UB02]['files']['source/pooling.py'],
            'UB07/source/compiler.py': parent_manifests[UB07]['files']['source/compiler.py'],
            'UB07/source/runtime.py': parent_manifests[UB07]['files']['source/runtime.py'],
        },
        'frozen_model_files': read(BASE / 'EXTRACTION.json')['model_files'],
        'parents': parent_identities,
        'preserved_failed_attempts': [
            'attempts/extract-01', 'attempts/extract-02', 'attempts/score-01',
            'attempts/analyze-01', 'attempts/analyze-02'],
        'selection_inputs': ['observation_text', 'question_text'],
        'no_truth_reader_or_world_generator': True,
    }
    write(OUT / 'SOURCE-SNAPSHOT.json', snapshot)

    scope = {
        'identity': 'FF-UB-08', 'score_interpretation': {
            'REFERENCE': 'all 204 query rows, original observation',
            'SPOTLIGHT': 'all 204 query rows, original observation with entity-linked facts moved to fact-block tail',
            'CONTROL_all_204': 'descriptive only; NOT_VALID_MATCHED_CONTROL because 22 rows are explicit no-op placeholders',
            'CONTROL_strict_matched': 'valid equal-count comparison on 182 eligible query rows; paired root comparison requires both views eligible',
        },
        'query_rows': 204, 'roots': 102, 'truth_changing_roots': 34,
        'eligible_query_rows': 182, 'unmatched_query_rows': 22,
        'eligible_root_pairs': 80, 'eligible_truth_changing_root_pairs': 31,
        'unmatched_reasons': {'no_relevant_facts': 18, 'insufficient_unrelated_facts': 4},
        'control_noop_rows': {'all_rows': 38, 'eligible_rows': 16},
        'spotlight_noop_rows': {'all_rows': 31, 'eligible_rows': 13},
        'control_not_rerouted': True,
        'label_joins_after_input_only_intervention': True,
        'protected_evaluation_opened': False,
    }
    write(OUT / 'ANALYSIS-SCOPE.json', scope)

    # The matched query-level metrics use the same 182 rows for all three conditions.
    matched = metrics['strict_matched_control_metrics']
    labels = 'rows/columns TRUE, FALSE, UNKNOWN'
    table = [
        '| Condition | Accuracy | TRUE recall | FALSE recall | UNKNOWN recall | Confusion matrix | Mean confidence correct / incorrect |',
        '|---|---:|---:|---:|---:|---|---:|',
    ]
    for name in ('REFERENCE', 'SPOTLIGHT', 'CONTROL'):
        m = matched[name]
        conf = m['confidence_correct']['mean']; inc = m['confidence_incorrect']['mean']
        table.append(f"| {name} | {pp(m['accuracy'])} | {pp(m['true_recall'])} | {pp(m['false_recall'])} | "
                     f"{pp(m['unknown_recall'])} | `{m['confusion']}` | {conf:.3f} / {inc:.3f} |")

    comparisons = paired['paired_bootstrap']['comparisons']
    all80 = comparisons['strict_matched_80']
    tc31 = comparisons['strict_matched_truth_changing_31']
    tc34 = comparisons['truth_changing_34']
    truth_all = paired['truth_changing_pairs_by_condition']['all_34_reference_and_spotlight']
    truth_matched = paired['truth_changing_pairs_by_condition']['strict_matched_31_all_conditions']
    movement = paired['movement']
    summary = [
        '# FF-UB-08: evidence spotlight for HOLDS', '',
        'This inference-only diagnostic tested whether moving query-entity evidence to the end of the fact block helps the frozen model bind HOLDS questions. '
        'It covered 102 existing DEV root/family units, each with a base and entity-swap question over the same original observation (204 queries; 612 condition rows). '
        'The model used the frozen UltraBERT encoder, FF-UB-02 question-span pooling, scaler and head. No training, calibration, new worlds, threshold selection, or protected evaluation occurred.', '',
        '## Input-only intervention and eligibility', '',
        'The intervention received only the observation string and actual question text. The FF-UB-07 finite compiler supplied the visible holder/item names; every whole-token fact sentence mentioning either name was stable-partitioned to the end of the factual block. The two-sentence intro and all five completeness sentences stayed byte-identical in their original positions, so relevant facts finish at the fact-block tail immediately before the completeness rules. No facts were rewritten, added, or removed.', '',
        f"The equal-count control selected unrelated fact sentences deterministically from the same text inputs. Strict eligibility required at least one relevant sentence and enough unrelated sentences to match its count. This left {census['matched_control_eligible_query_count']}/204 query rows ({census['roots_both_queries_eligible']}/102 root pairs with both views eligible). Among the 34 truth-changing base/entity-swap pairs, 31 had both views eligible. The {census['no_relevant_facts']} rows with no relevant facts and {census['insufficient_unrelated_facts']} rows with too few unrelated facts were kept as explicit control no-op placeholders and excluded from control contrasts; there was no rerouting.", '',
        f"Within eligible rows, the spotlight was already a no-op for {census['eligible_query_noops']['spotlight']} queries and the control was a no-op for {census['eligible_query_noops']['control']}. Across all 204 rows the respective totals were {census['all_query_noops']['spotlight']} and {census['all_query_noops']['control']}, including the 22 ineligible control placeholders. Candidate count, positions actually changed, and full original/new sentence indices are retained in `SENTENCE-MOVEMENT-TRACE.jsonl`.", '',
        '## Results on the strict matched set', '',
        'The table below uses the same 182 eligible query rows for each condition. Confusion matrices have true labels as rows and predictions as columns, both ordered TRUE, FALSE, UNKNOWN. Confidence is mean maximum probability on correct / incorrect cases.', '',
        *table, '',
        'REFERENCE and SPOTLIGHT retain all 204 rows in `METRICS.json`. CONTROL’s all-204 result is descriptive only and is explicitly marked `NOT_VALID_MATCHED_CONTROL` in `ANALYSIS-SCOPE.json`; comparisons below use only strict eligible rows.', '',
        '| Matched query view | Roots/queries | REFERENCE accuracy | SPOTLIGHT accuracy | CONTROL accuracy |',
        '|---|---:|---:|---:|---:|',
        f"| base | 102 | {pp(matched['REFERENCE']['by_query_view']['base']['accuracy'])} | {pp(matched['SPOTLIGHT']['by_query_view']['base']['accuracy'])} | {pp(matched['CONTROL']['by_query_view']['base']['accuracy'])} |",
        f"| entity_swap | 80 | {pp(matched['REFERENCE']['by_query_view']['entity_swap']['accuracy'])} | {pp(matched['SPOTLIGHT']['by_query_view']['entity_swap']['accuracy'])} | {pp(matched['CONTROL']['by_query_view']['entity_swap']['accuracy'])} |", '',
        'Across the 80 root pairs with both queries eligible, mean two-view accuracy was 69.4% for REFERENCE, 69.4% for SPOTLIGHT, and 70.6% for CONTROL. The paired root bootstrap gave SPOTLIGHT−REFERENCE 0.0 pp (95% CI −2.5 to +2.5) and SPOTLIGHT−CONTROL −1.25 pp (−3.75 to +1.25). Both views were correct on 34/80, 33/80, and 36/80 roots, respectively; SPOTLIGHT−CONTROL was −3.75 pp (95% CI −8.75 to 0.0).', '',
        '## Truth-changing entity swaps', '',
        f"Across all 34 truth-changing roots, both views were correct on {truth_all['REFERENCE']['both_correct']}/34 REFERENCE pairs and {truth_all['SPOTLIGHT']['both_correct']}/34 SPOTLIGHT pairs. The paired SPOTLIGHT−REFERENCE both-correct difference was {fpp(tc34['both_views_correct']['SPOTLIGHT_minus_REFERENCE']['delta'])} (95% CI {fpp(tc34['both_views_correct']['SPOTLIGHT_minus_REFERENCE']['paired_root_bootstrap_95CI'][0])} to {fpp(tc34['both_views_correct']['SPOTLIGHT_minus_REFERENCE']['paired_root_bootstrap_95CI'][1])}). The control is not included for those 3 unmatched roots.", '',
        f"On the same 31 truth-changing roots eligible for all conditions, both views were correct for {truth_matched['REFERENCE']['both_correct']}/31 REFERENCE, {truth_matched['SPOTLIGHT']['both_correct']}/31 SPOTLIGHT, and {truth_matched['CONTROL']['both_correct']}/31 CONTROL. SPOTLIGHT−REFERENCE was {fpp(tc31['both_views_correct']['SPOTLIGHT_minus_REFERENCE']['delta'])} (95% CI {fpp(tc31['both_views_correct']['SPOTLIGHT_minus_REFERENCE']['paired_root_bootstrap_95CI'][0])} to {fpp(tc31['both_views_correct']['SPOTLIGHT_minus_REFERENCE']['paired_root_bootstrap_95CI'][1])}); SPOTLIGHT−CONTROL was {fpp(tc31['both_views_correct']['SPOTLIGHT_minus_CONTROL']['delta'])} ({fpp(tc31['both_views_correct']['SPOTLIGHT_minus_CONTROL']['paired_root_bootstrap_95CI'][0])} to {fpp(tc31['both_views_correct']['SPOTLIGHT_minus_CONTROL']['paired_root_bootstrap_95CI'][1])}). Predictions changed in 20/31, 21/31, and 22/31 pairs, respectively. These are small descriptive root-level contrasts, not a generalization claim.", '',
        f"On the matched 182 rows, TRUE recall was {pp(matched['REFERENCE']['true_recall'])}, {pp(matched['SPOTLIGHT']['true_recall'])}, and {pp(matched['CONTROL']['true_recall'])}. UNKNOWN recall was 49/49 for REFERENCE, 48/49 for SPOTLIGHT, and 49/49 for CONTROL; the single spotlight error predicted FALSE for a true UNKNOWN. Mean maximum probability on incorrect rows remained high ({matched['REFERENCE']['confidence_incorrect']['mean']:.3f}, {matched['SPOTLIGHT']['confidence_incorrect']['mean']:.3f}, {matched['CONTROL']['confidence_incorrect']['mean']:.3f}), including near-certain errors. Moving matching evidence did not reliably resolve the existing entity-binding weakness.", '',
        '## Interpretation and replay', '',
        'This set does not show a spotlight advantage over equal-count unrelated reordering. The all-root view-pair accuracy is unchanged against reference, and the matched truth-changing slice has one more both-correct root than reference but one fewer than control. With 31 truth-changing eligible roots and bootstrap intervals touching zero, the result is inconclusive about a small effect. It does not establish that the encoder lacks or has a general evidence-grounding capability.', '',
        f"Fresh-process replay passed all {replay['query_intervention_replays']} question/observation constructions and semantic roundtrips, exact cache reuse, all saved predictions/metrics and {len(replay['paired_bootstrap_replays'])} paired-bootstrap fields. It re-extracted {len(replay['sampled_feature_reextractions'])} new-input feature samples; maximum feature delta was {replay['sampled_feature_max_abs_delta']:.3g}. Full positive and compiled probability replay deltas were {replay['full_positive_score_max_abs_delta']:.3g} and {replay['full_compiled_score_max_abs_delta']:.3g}; argmax predictions matched exactly. Frozen parent hashes were unchanged.", '',
        f"The run reused {extraction['exact_ub07_cache_reuse']} exact-text features and encoded {extraction['new_frozen_encoder_extractions']} unique reordered texts ({extraction['encoder_seconds_excluding_load']:.2f}s encoder time excluding load). See `RESULT.json`, `METRICS.json`, `PAIRED-DIAGNOSTICS.json`, and `SENTENCE-MOVEMENT-TRACE.jsonl` for complete records. Preserved pre-score write and analysis failures remain under `attempts/`.",
    ]
    report = '\n'.join(summary) + '\n'
    with (OUT / 'REPORT.md').open('x', encoding='utf-8') as stream:
        stream.write(report)

    result = {
        'identity': 'FF-UB-08', 'status': 'COMPLETE_AND_REPLAYED', 'inference_only': True,
        'protected_evaluation_opened': False, 'training_or_calibration': False,
        'queries': 204, 'conditions': 3, 'scored_rows': 612, 'unique_texts': extraction['unique_texts'],
        'root_family_units': 102, 'truth_changing_roots': 34,
        'strict_matched_query_rows': 182, 'strict_matched_root_pairs': 80,
        'strict_matched_truth_changing_roots': 31,
        'truth_changing_both_correct': {
            'all_34_reference': truth_all['REFERENCE']['both_correct'],
            'all_34_spotlight': truth_all['SPOTLIGHT']['both_correct'],
            'matched_31_reference': truth_matched['REFERENCE']['both_correct'],
            'matched_31_spotlight': truth_matched['SPOTLIGHT']['both_correct'],
            'matched_31_control': truth_matched['CONTROL']['both_correct'],
        },
        'matched_query_accuracy': {c: matched[c]['accuracy'] for c in CONDITIONS},
        'paired_spotlight_minus_control_two_view_accuracy_delta_80_roots': all80['mean_two_view_accuracy_per_root']['SPOTLIGHT_minus_CONTROL']['delta'],
        'paired_spotlight_minus_control_two_view_accuracy_95CI_80_roots': all80['mean_two_view_accuracy_per_root']['SPOTLIGHT_minus_CONTROL']['paired_root_bootstrap_95CI'],
        'paired_spotlight_minus_control_both_correct_delta_31_truth_roots': tc31['both_views_correct']['SPOTLIGHT_minus_CONTROL']['delta'],
        'paired_spotlight_minus_control_both_correct_95CI_31_truth_roots': tc31['both_views_correct']['SPOTLIGHT_minus_CONTROL']['paired_root_bootstrap_95CI'],
        'exact_ub07_cache_reuse': extraction['exact_ub07_cache_reuse'],
        'new_unique_texts_encoded': extraction['new_frozen_encoder_extractions'],
        'replay_status': replay['status'], 'report_sha256': bytes_sha(report.encode('utf-8')),
        'interpretation': 'No spotlight advantage over equal-count unrelated reordering observed; exploratory existing DEV only.',
    }
    write(OUT / 'RESULT.json', result)

    files = {}
    for path in sorted(p for p in OUT.rglob('*') if p.is_file()
                       and p.name not in {'RUN-MANIFEST.json', 'COMPLETION-RECEIPT.json'}):
        files[path.relative_to(OUT).as_posix()] = sha(path)
    manifest = {
        'identity': 'FF-UB-08', 'status': 'COMPLETE_AND_REPLAYED',
        'experiment': 'input-only HOLDS evidence spotlight; original observation; three fixed conditions; existing DEV',
        'model_revision': REVISION, 'primary_head': 'frozen FF-UB-02 scaler/head',
        'encoder': 'frozen UltraBERT; FF-UB-02 question-span pooling',
        'heads_frozen': True, 'scalers_frozen': True, 'head_training_performed': False,
        'new_worlds_generated': False, 'protected_evaluation_opened': False,
        'threshold_selection': False, 'queries': 204, 'conditions': 3, 'scored_rows': 612,
        'root_units': 102, 'truth_changing_root_units': 34,
        'strict_matched_query_rows': 182, 'strict_matched_root_pairs': 80,
        'strict_matched_truth_changing_root_pairs': 31,
        'control_all204_status': 'DESCRIPTIVE_ONLY_NOT_VALID_MATCHED_CONTROL',
        'parents': parent_identities, 'source_snapshot_sha256': sha(OUT / 'SOURCE-SNAPSHOT.json'),
        'intervention_freeze_sha256': sha(OUT / 'INTERVENTION-FREEZE.json'),
        'replay_sha256': sha(OUT / 'REPLAY.json'), 'files': files,
    }
    write(OUT / 'RUN-MANIFEST.json', manifest)
    receipt = {
        'identity': 'FF-UB-08', 'status': 'COMPLETE_AND_REPLAYED',
        'run_manifest_sha256': sha(OUT / 'RUN-MANIFEST.json'), 'report_sha256': sha(OUT / 'REPORT.md'),
        'file_count': len(files), 'fresh_replay': 'PASS', 'protected_evaluation_opened': False,
        'training_or_calibration': False,
    }
    write(OUT / 'COMPLETION-RECEIPT.json', receipt)
    for name, digest in manifest['files'].items():
        assert sha(OUT / Path(name)) == digest, ('sealed artifact changed', name)
    assert sha(OUT / 'RUN-MANIFEST.json') == receipt['run_manifest_sha256']
    print('SEALED', receipt['run_manifest_sha256'], 'files', len(files), flush=True)


if __name__ == '__main__':
    main()
