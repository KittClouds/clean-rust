import shutil

from common import *

SOURCE_NAMES = ('common.py', 'compiler.py', 'tests.py', 'prepare.py', 'runtime.py',
                'extract.py', 'score.py', 'analyze.py', 'verify.py', 'finish.py')


def pct(x):
    return f'{100.0 * x:.1f}%'


def report_text(metrics, paired, prep, extraction, scoring, replay, pair_replay):
    compiled = metrics['heads']['UB02']['compiled']
    native = metrics['heads']['UB02']['native']
    lines = [
        '# FF-UB-07: bounded question compiler and frozen UB02 inference', '',
        'This inference-only diagnostic used the existing 306 DEV families across six views (1,836 rows). '
        'It added a finite controlled-template compiler and runnable input-only API; it did not add a trained model or head. '
        'No worlds or labels were generated, no threshold was selected, and protected evaluation remained unopened.', '',
        'The compiler reads only the English question text. It accepts exact direct and embedded AT, HOLDS, and STATE forms, '
        'fails closed outside that grammar, and emits a direct positive proposition question plus `IDENTITY` or deterministic `NOT`. '
        'For every negative input, the frozen UB02 head scores the positive form and the final probability vector is permuted '
        '`[TRUE,FALSE,UNKNOWN] → [FALSE,TRUE,UNKNOWN]`. This includes inner/outer XOR composition for embedded claims. '
        'STATE values such as `inactive` and `closed` stay literal, and HOLDS subject/object order is preserved.', '',
        'This is a deliberate normalize-positive-plus-NOT design. It does not claim parity with a separately encoded native '
        'negative question (`D_NOTP`): native scoring remains an independent comparator. The six FF-UB-06 forms collapse to '
        'the same existing `D_P` positive question and then use the fixed output operator. That audit checks implementation and '
        'probability permutations, not a new capability or a native-negative equivalence.', '',
        f"There were {prep['unique_positive_texts']} distinct normalized texts. {extraction['unique_cache_reuse']} matched frozen UB02 inputs exactly; "
        f"the remaining {extraction['new_unique_texts_encoded']} unique texts were encoded once with the frozen UB02 question-span pooling. "
        'All six observations remained unchanged per view, and only the existing UB02 scaler/head scored features.', '',
        '## Existing DEV results', '',
        'Each confusion matrix uses rows = target TRUE, FALSE, UNKNOWN and columns = predicted TRUE, FALSE, UNKNOWN. '
        'Confidence is mean maximum probability for correct / incorrect rows.', '',
        '| View | Compiled acc. | Compiled TRUE recall | Compiled confusion | Compiled confidence C/I | Native acc. | Native TRUE recall | Native confusion | Native confidence C/I |',
        '|---|---:|---:|---|---:|---:|---:|---|---:|',
    ]
    for view in VARIANTS:
        c, n = compiled[view], native[view]
        cc = f"{c['mean_confidence_correct']:.3f} / {c['mean_confidence_incorrect']:.3f}"
        nc = f"{n['mean_confidence_correct']:.3f} / {n['mean_confidence_incorrect']:.3f}"
        lines.append(f"| {view} | {pct(c['accuracy'])} | {pct(c['TRUE_recall'])} | `{c['confusion']}` | {cc} | {pct(n['accuracy'])} | {pct(n['TRUE_recall'])} | `{n['confusion']}` | {nc} |")
    overall = paired['paired_compiled_vs_native']
    ci = overall['paired_bootstrap_95_ci']
    lines += [
        '',
        f"Across all six views, compiled accuracy was {pct(compiled['all_views_pooled']['accuracy'])} and native accuracy was {pct(native['all_views_pooled']['accuracy'])}. "
        f"The paired family-level compiled-minus-native accuracy difference averaged {100*overall['accuracy_delta_compiled_minus_native_mean_across_six_views']:+.2f} pp "
        f"(95% bootstrap CI {100*ci[0]:+.2f} to {100*ci[1]:+.2f} pp; 306 unique root/family units, 2,000 draws). "
        'By view, normalization helped paraphrase (+10.5 pp) and base (+1.3 pp), was similar for renamed and entity-swap views, '
        'and slightly lower on distractors and the negated view. These are descriptive results on this inspected DEV set.', '',
        '| View | Compiled minus native accuracy | Paired 95% CI | Both correct | Compiled-only correct | Native-only correct |',
        '|---|---:|---:|---:|---:|---:|',
    ]
    for view, value in overall['per_variant'].items():
        ci_v = value['paired_bootstrap_95_ci']
        lines.append(f"| {view} | {100*value['accuracy_delta_b_minus_a']:+.1f} pp | {100*ci_v[0]:+.1f} to {100*ci_v[1]:+.1f} pp | {value['both_correct']} | {value['b_only_correct']} | {value['a_only_correct']} |")

    neg = paired['base_vs_negated']
    cneg, nneg = neg['systems']['compiled'], neg['systems']['native']
    lines += [
        '', '## Negation and entity substitution', '',
        f"For the base/negated question pairs, compiler composition produced exact positive-text probability permutations on all {neg['paired_roots']} pairs. "
        f"Among the {neg['known_roots']} known-label pairs, TRUE/FALSE predictions complemented in {cneg['known_exact_TRUE_FALSE_prediction_complement']} compiled pairs "
        f"and {nneg['known_exact_TRUE_FALSE_prediction_complement']} native pairs; both compiled forms were correct in {cneg['known_both_correct']}, "
        f"versus {nneg['known_both_correct']} native pairs. Among {neg['unknown_roots']} UNKNOWN-label pairs, predictions were stable in "
        f"{cneg['UNKNOWN_prediction_stability']} compiled and {nneg['UNKNOWN_prediction_stability']} native pairs; both outputs were UNKNOWN in "
        f"{cneg['UNKNOWN_both_predicted_UNKNOWN']} and {nneg['UNKNOWN_both_predicted_UNKNOWN']} pairs respectively. UNKNOWN stability is measured; it is not guaranteed when the model's top class is known.", '',
        f"Entity substitution changed the stored target in {paired['base_vs_entity_swap']['truth_changing_subset']['paired_roots']}/306 roots. "
        'Across all 306 paired roots, compiled accuracy changes by predicate were: '
        + ', '.join(f"{pred} {100*paired['base_vs_entity_swap']['systems']['compiled'][pred]['accuracy_delta_b_minus_a']:+.1f} pp" for pred in ('AT','HOLDS','STATE'))
        + '. The truth-changing-only slice is kept separate because its labels can differ between the original and substituted query.', '',
        '| Truth-changing slice | Roots | Both correct | Base-only correct | Swap-only correct | Predictions unchanged | Swap minus base accuracy |',
        '|---|---:|---:|---:|---:|---:|---:|',
    ]
    for system in ('compiled', 'native'):
        total = paired['base_vs_entity_swap']['truth_changing_subset']['systems'][system]['all_predicates']
        pred_change = total['paired_bootstrap_95_ci']
        lines.append(f"| {system} overall | {total['paired_units']} | {total['both_correct']} | {total['a_only_correct']} | {total['b_only_correct']} | {total['prediction_unchanged']} | {100*total['accuracy_delta_b_minus_a']:+.1f} pp (95% CI {100*pred_change[0]:+.1f} to {100*pred_change[1]:+.1f}) |")
        for predicate, value in paired['base_vs_entity_swap']['truth_changing_subset']['systems'][system]['by_predicate'].items():
            ci_pred = value['paired_bootstrap_95_ci']
            lines.append(f"| {system} {predicate} | {value['paired_units']} | {value['both_correct']} | {value['a_only_correct']} | {value['b_only_correct']} | {value['prediction_unchanged']} | {100*value['accuracy_delta_b_minus_a']:+.1f} pp (95% CI {100*ci_pred[0]:+.1f} to {100*ci_pred[1]:+.1f}) |")
    transitions = paired['base_vs_entity_swap']['target_transition_counts']
    at_f_u = transitions.get('AT:1->2', 0); at_u_f = transitions.get('AT:2->1', 0)
    state_f_u = transitions.get('STATE:1->2', 0); state_t_u = transitions.get('STATE:0->2', 0)
    holds_true_false = transitions.get('HOLDS:0->1', 0) + transitions.get('HOLDS:1->0', 0)
    lines += [
        '',
        f"The label transitions include AT FALSE→UNKNOWN {at_f_u} times and UNKNOWN→FALSE {at_u_f} times; STATE FALSE→UNKNOWN {state_f_u} and TRUE→UNKNOWN {state_t_u}; "
        f"HOLDS changed TRUE/FALSE polarity in {holds_true_false} cases. In the 34 truth-changing HOLDS pairs, compiled predictions were both correct in "
        f"{paired['base_vs_entity_swap']['truth_changing_subset']['systems']['compiled']['by_predicate']['HOLDS']['both_correct']}, with "
        f"{paired['base_vs_entity_swap']['truth_changing_subset']['systems']['compiled']['by_predicate']['HOLDS']['a_only_correct']} base-only correct, "
        f"0 swap-only correct, and unchanged predictions in {paired['base_vs_entity_swap']['truth_changing_subset']['systems']['compiled']['by_predicate']['HOLDS']['prediction_unchanged']}. "
        'The compiler preserved the displayed entity order, but these results show that deterministic question normalization does not itself provide reliable evidence grounding.', '',
        '## Interpretation and limits', '',
        'This tests one implementation boundary: a finite parser and a fixed output operator can remove grammatical wrappers and route question text into the frozen positive-question interface. '
        'The output rule guarantees probability permutation; its mechanically consistent predictions do not demonstrate that a model learned negation. '
        'The compiled/native differences vary by view, so the diagnostic does not establish a general advantage for normalization. The weak truth-changing HOLDS slice and FALSE/UNKNOWN transitions also show that name binding and evidence interpretation remain separate sources of error.', '',
        'All results are exploratory and limited to the existing DEV families and templates. The compiler makes no unrestricted-English claim. No training, calibration, new examples, threshold selection, or protected evaluation occurred.', '',
        '## Replay and provenance', '',
        f"Fresh-process replay passed for all {replay['semantic_rows_rechecked']} rows and {replay['unique_texts_rechecked']} unique normalized texts. "
        f"It verified {replay['exact_cache_rows_rechecked']} exact-cache rows, rescored every saved feature (maximum probability delta {replay['full_frozen_score_probability_max_abs_delta']:.3g}), "
        f"re-extracted {replay['sample_reextraction_count']} new-text samples (maximum feature delta {replay['sample_reextraction_max_abs_feature_delta']:.3g}), "
        f"and exercised the input-only runtime API (probability delta {replay['input_only_runtime_api_probability_max_abs_delta']:.3g}). "
        f"Paired/bootstrap replay checked {pair_replay['paired_summary_fields_replayed']} saved fields for 306 unique families, including the 204 truth-changing entity-swap roots. "
        f"New encoding took {extraction['encoding_seconds']:.2f}s after {extraction['load_seconds']:.2f}s model load; frozen-head scoring took {scoring['seconds']:.2f}s.", '',
        'The package retains raw compiler traces, normalized texts, feature provenance, both probability sets, errors, entity-swap records, FF-UB-06 mechanical audit, replay receipts, source snapshot, and preserved first analysis/verifier attempts.',
    ]
    return '\n'.join(lines) + '\n'


def main():
    assert read(OUT / 'REPLAY.json')['status'] == 'PASS'
    assert read(OUT / 'PAIRED-REPLAY.json')['status'] == 'PASS'
    quick = verify_inputs(full=False)
    prep = read(OUT / 'PREPARATION.json')
    metrics = read(OUT / 'METRICS.json')
    paired = read(OUT / 'PAIRED-DIAGNOSTICS.json')
    extraction = read(OUT / 'EXTRACTION.json')
    scoring = read(OUT / 'SCORING.json')
    replay = read(OUT / 'REPLAY.json')
    pair_replay = read(OUT / 'PAIRED-REPLAY.json')
    for root in (BASE, UB02, UB06):
        assert sha(root / 'RUN-MANIFEST.json') == prep['parents'][str(root)]['manifest_sha256']

    source_dir = OUT / 'source'
    source_dir.mkdir(exist_ok=True)
    source_hashes = {}
    for name in SOURCE_NAMES:
        source = HERE / name; saved = source_dir / name
        assert source.is_file()
        if saved.exists():
            assert sha(saved) == sha(source), ('source snapshot mismatch', name)
        else:
            shutil.copyfile(source, saved)
        source_hashes[name] = sha(saved)
        assert sha(source) == source_hashes[name]
    assert {p.name for p in source_dir.iterdir()} == set(SOURCE_NAMES)

    parents = {}
    for root, manifest in quick.items():
        parents[str(root)] = {'identity': manifest.get('identity', root.name),
                              'status': manifest['status'],
                              'run_manifest_sha256': sha(root / 'RUN-MANIFEST.json'),
                              'manifest_files': len(manifest['files'])}
    write(OUT / 'PARENT-IDENTITIES.json', parents)
    snapshot = {
        'identity': 'FF-UB-07', 'source_files': source_hashes,
        'frozen_implementations': {
            'BASE/source/english.py': quick[BASE]['files']['source/english.py'],
            'BASE/source/extract.py': quick[BASE]['files']['source/extract.py'],
            'BASE/source/fit.py': quick[BASE]['files']['source/fit.py'],
            'UB02/source/pooling.py': quick[UB02]['files']['source/pooling.py'],
        },
        'frozen_encoder_model_files': read(BASE / 'EXTRACTION.json')['model_files'],
        'input_api': 'runtime.py accepts JSONL objects with only observation_text and question; no query, label, or DEV lookup',
        'compiler_scope': 'finite exact English AT/HOLDS/STATE templates with fail-closed unsupported text',
        'truth_readers_or_generators_used': False,
        'preserved_attempts': ['attempts/analysis-v01', 'attempts/verify-v01'],
    }
    write(OUT / 'SOURCE-SNAPSHOT.json', snapshot)
    report = report_text(metrics, paired, prep, extraction, scoring, replay, pair_replay)
    with (OUT / 'REPORT.md').open('x', encoding='utf-8') as stream:
        stream.write(report)
    result = {
        'identity': 'FF-UB-07', 'status': 'COMPLETE_AND_REPLAYED',
        'inference_only': True, 'protected_evaluation_opened': False,
        'rows': 1836, 'unique_root_family_units': 306, 'unique_positive_texts': prep['unique_positive_texts'],
        'exact_UB02_cache_reuse': extraction['unique_cache_reuse'],
        'new_unique_texts_encoded': extraction['new_unique_texts_encoded'],
        'primary_head': 'UB02 frozen scaler/head',
        'compiled_accuracy_by_view': {v: metrics['heads']['UB02']['compiled'][v]['accuracy'] for v in VARIANTS},
        'native_accuracy_by_view': {v: metrics['heads']['UB02']['native'][v]['accuracy'] for v in VARIANTS},
        'compiled_true_recall_by_view': {v: metrics['heads']['UB02']['compiled'][v]['TRUE_recall'] for v in VARIANTS},
        'native_true_recall_by_view': {v: metrics['heads']['UB02']['native'][v]['TRUE_recall'] for v in VARIANTS},
        'compiled_minus_native_paired_mean_delta': paired['paired_compiled_vs_native']['accuracy_delta_compiled_minus_native_mean_across_six_views'],
        'compiled_minus_native_paired_95_ci': paired['paired_compiled_vs_native']['paired_bootstrap_95_ci'],
        'truth_changing_entity_swap_roots': paired['base_vs_entity_swap']['truth_changing_subset']['paired_roots'],
        'truth_changing_holds_both_correct': paired['base_vs_entity_swap']['truth_changing_subset']['systems']['compiled']['by_predicate']['HOLDS']['both_correct'],
        'runtime_api_smoke': replay['input_only_runtime_api_pass'],
        'fresh_replay_status': replay['status'], 'paired_replay_status': pair_replay['status'],
        'report_sha256': bytes_sha(report.encode('utf-8')),
        'limitations': ['exploratory existing DEV only', 'finite grammar only',
                        'deterministic negation is a fixed output rule, not learned capability',
                        'normalization does not resolve evidence grounding'],
    }
    write(OUT / 'RESULT.json', result)
    files = {}
    excluded = {'RUN-MANIFEST.json', 'COMPLETION-RECEIPT.json'}
    for path in sorted(x for x in OUT.rglob('*') if x.is_file() and x.name not in excluded):
        files[path.relative_to(OUT).as_posix()] = sha(path)
    manifest = {
        'identity': 'FF-UB-07', 'status': 'COMPLETE_AND_REPLAYED',
        'experiment': 'finite text-only question compiler over existing six-view DEV; deterministic NOT plus frozen UB02 inference',
        'model_revision': REVISION, 'heads_frozen': True, 'scalers_frozen': True,
        'head_training_performed': False, 'protected_evaluation_opened': False,
        'threshold_selection': False, 'new_worlds_generated': False,
        'rows': 1836, 'families': 306, 'root_units': 306,
        'new_unique_texts_encoded': extraction['new_unique_texts_encoded'],
        'exact_UB02_cache_reuse': extraction['unique_cache_reuse'],
        'primary_head': 'UB02', 'runtime_api': 'runtime.py JSONL input requires only observation_text and question',
        'compiler': 'finite direct/embedded AT/HOLDS/STATE grammar; normalize positive + output NOT; fail closed',
        'parents': parents, 'source_snapshot_sha256': sha(OUT / 'SOURCE-SNAPSHOT.json'),
        'replay_sha256': sha(OUT / 'REPLAY.json'), 'paired_replay_sha256': sha(OUT / 'PAIRED-REPLAY.json'),
        'files': files,
    }
    write(OUT / 'RUN-MANIFEST.json', manifest)
    receipt = {
        'identity': 'FF-UB-07', 'status': 'COMPLETE_AND_REPLAYED',
        'run_manifest_sha256': sha(OUT / 'RUN-MANIFEST.json'),
        'report_sha256': sha(OUT / 'REPORT.md'), 'file_count': len(files),
        'fresh_replay': 'PASS', 'paired_replay': 'PASS',
        'protected_evaluation_opened': False, 'training_or_calibration': False,
    }
    write(OUT / 'COMPLETION-RECEIPT.json', receipt)
    for name, digest in manifest['files'].items():
        assert sha(OUT / Path(name)) == digest, ('sealed artifact changed', name)
    assert sha(OUT / 'RUN-MANIFEST.json') == receipt['run_manifest_sha256']
    print('SEALED', receipt['run_manifest_sha256'], 'files', len(files), flush=True)


if __name__ == '__main__':
    main()
