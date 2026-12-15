import shutil

from common import *


SOURCE_NAMES = ['common.py', 'semantics.py', 'prepare.py', 'extract.py', 'score.py',
                'analyze.py', 'verify.py', 'verify_pairs.py', 'tests.py', 'finish.py']


def fmt_percent(value):
    return f'{100 * value:.1f}%'


def report_text(metrics, paired, extraction, scoring, replay, pair_replay, prep):
    lines = [
        '# FF-UB-06: question-operator and wrapper diagnostic', '',
        'This is an inference-only, exploratory diagnostic on the existing 306 DEV families. '
        'The observation text, proposition, entity names, and public label source are held fixed while six '
        'question constructions vary. No training, new worlds, threshold selection, or protected evaluation occurred.', '',
        'Each family contributes one direct P question, one direct not-P question, and four embedded forms '
        '(inner P/not-P × outer true/false). Targets use the public three-valued observable-clause rule: '
        'TRUE/FALSE swap under negation and UNKNOWN remains UNKNOWN. The base proposition is balanced at '
        '102 TRUE, 102 FALSE, and 102 UNKNOWN; AT, HOLDS, and STATE each contribute 102 families. '
        'D_P and D_NOTP each contain all 306 families, so their accuracy is not directly comparable to the '
        'original mixed-negative base benchmark.', '',
        'The same frozen UB02 question-span features were scored by the original UB02 scaler/head (primary) '
        'and the original UB04 scaler/head (secondary diagnostic). UB02’s head/scaler remain the champion. '
        'Six hundred twelve direct features and 306 FF-UB-05 embedded features were reused; only 918 texts were encoded.', '',
        '## Per-construction results', '',
        '| Construction | UB02 accuracy | TRUE recall | Correct / incorrect confidence | UB04 accuracy | TRUE recall | Correct / incorrect confidence |',
        '|---|---:|---:|---:|---:|---:|---:|',
    ]
    for condition in CONDITIONS:
        a, b = metrics['heads']['UB02'][condition], metrics['heads']['UB04'][condition]
        ac = '—' if a['mean_confidence_correct'] is None else f"{a['mean_confidence_correct']:.3f} / {a['mean_confidence_incorrect']:.3f}"
        bc = '—' if b['mean_confidence_correct'] is None else f"{b['mean_confidence_correct']:.3f} / {b['mean_confidence_incorrect']:.3f}"
        lines.append(f"| {condition} | {fmt_percent(a['accuracy'])} | {fmt_percent(a['TRUE_recall'])} | {ac} | {fmt_percent(b['accuracy'])} | {fmt_percent(b['TRUE_recall'])} | {bc} |")
    lines += ['', 'Confusion matrices use rows = target TRUE, FALSE, UNKNOWN and columns = predicted TRUE, FALSE, UNKNOWN.', '']
    for head in ('UB02', 'UB04'):
        lines.append(f'**{head} confusion matrices**')
        lines.append('')
        for condition in CONDITIONS:
            cm = metrics['heads'][head][condition]['confusion']
            lines.append(f'- `{condition}`: `{cm}`; TRUE recall {fmt_percent(metrics["heads"][head][condition]["TRUE_recall"])}.')
        lines.append('')
    lines += ['## Paired diagnostics', '',
              'Bootstrap intervals resample whole families (306 unique family/root units, 2,000 draws). They are descriptive intervals for this inspected DEV set, not a generalization claim.', '']
    for head in ('UB02', 'UB04'):
        diag = paired['heads'][head]
        p = diag['factorial_accuracy_contrasts']['direct_vs_embedded_P_core_true']
        n = diag['factorial_accuracy_contrasts']['direct_vs_embedded_NOTP']
        inter = diag['factorial_accuracy_contrasts']['interaction_difference_in_differences']
        lines.append(f'**{head}.** The same-polarity direct-to-embedded-true contrast is {100*p["accuracy_delta_b_minus_a"]:+.1f} pp '
                     f'(95% paired bootstrap CI {100*p["paired_bootstrap_95_ci"][0]:+.1f} to {100*p["paired_bootstrap_95_ci"][1]:+.1f}) for P, '
                     f'and {100*n["accuracy_delta_b_minus_a"]:+.1f} pp (CI {100*n["paired_bootstrap_95_ci"][0]:+.1f} to {100*n["paired_bootstrap_95_ci"][1]:+.1f}) for not-P. '
                     'These contrasts combine the direct-versus-embedded construction and the explicit outer true operator.')
        truth = diag['truth_changing_pairs']
        direct_flip = truth['D_P__D_NOTP']
        pflip = truth['E_P_TRUE__E_P_FALSE']
        nflip = truth['E_NOTP_TRUE__E_NOTP_FALSE']
        lines.append(f'For the direct P/not-P pair, known-truth predictions were exact TRUE/FALSE complements '
                     f'in {direct_flip["known_exact_TF_prediction_complement"]}/204 cases and both forms were correct '
                     f'in {direct_flip["known_both_correct"]}/204; UNKNOWN predictions stayed stable in '
                     f'{direct_flip["unknown_prediction_stability"]}/102 cases.')
        lines.append(f'Known-truth embedded outer flips produced exact complementary TRUE/FALSE predictions for '
                     f'{pflip["known_exact_TF_prediction_complement"]}/204 P-core pairs and '
                     f'{nflip["known_exact_TF_prediction_complement"]}/204 not-P-core pairs; both forms were correct '
                     f'in {pflip["known_both_correct"]}/204 and {nflip["known_both_correct"]}/204 pairs. '
                     f'On the 102 UNKNOWN families, predictions stayed stable for {pflip["unknown_prediction_stability"]}/102 '
                     f'P-core and {nflip["unknown_prediction_stability"]}/102 not-P-core outer flips; both predictions were UNKNOWN '
                     f'in {pflip["unknown_both_predicted_UNKNOWN"]}/102 and {nflip["unknown_both_predicted_UNKNOWN"]}/102.')
        p_triple = diag['equivalent_question_trios']['P']
        n_triple = diag['equivalent_question_trios']['NOT_P']
        lines.append(f'Across three semantically equivalent forms, every prediction agreed for {p_triple["all_predictions_agree"]}/306 P families '
                     f'and {n_triple["all_predictions_agree"]}/306 not-P families; all three forms were correct for '
                     f'{p_triple["all_three_correct"]}/306 and {n_triple["all_three_correct"]}/306.')
        lines.append(f'The 2×2 embedded accuracy interaction (outer true/false contrast under inner not-P minus the contrast under inner P) '
                     f'was {100*inter["mean"]:+.1f} pp (95% CI {100*inter["paired_bootstrap_95_ci"][0]:+.1f} to {100*inter["paired_bootstrap_95_ci"][1]:+.1f}).')
        lines.append('')
    lines += [
        '## Interpretation and limits', '',
        'The largest primary-head change occurs when a direct question becomes an embedded claim with an explicit outer operator. '
        'That is a sensitivity of the tested frozen question interface. Because the embedded-positive comparison changes both wrapper '
        'and outer-true wording, it does not isolate a single linguistic mechanism or establish a general encoder limitation. '
        'The low exact-flip and both-correct rates show that the frozen heads rarely preserve the requested truth inversion on known propositions; '
        'UNKNOWN target semantics are preserved by construction, while prediction stability is measured separately above.', '',
        'All conclusions are bounded to these six question constructions on the inspected DEV families. No threshold was selected, '
        'no new examples were generated, and no generalization or protected-evaluation claim is made.', '',
        '## Replay and provenance', '',
        f"Fresh-process replay passed for all {replay['semantic_rows_rechecked']} semantic rows and all {replay['prediction_rows_rechecked']} saved predictions. "
        f"Sample re-extraction covered {replay['sample_reextraction_count']} uncached rows; maximum feature delta was "
        f"{replay['sample_reextraction_max_abs_feature_delta']:.3g} under the frozen pooling replay tolerance 1e-4. "
        f"Full frozen-head probability replay had max deltas UB02 {replay['full_score_probability_max_abs_deltas']['UB02']:.3g} and "
        f"UB04 {replay['full_score_probability_max_abs_deltas']['UB04']:.3g}, with exact argmax parity. "
        f"The CPU-only paired replay rechecked {pair_replay['paired_summary_fields_replayed']} paired/bootstrap fields. "
        f"New encoding took {extraction['encoding_seconds']:.2f}s after {extraction['load_seconds']:.2f}s model load; scoring took {scoring['seconds']:.2f}s.", '',
        'The raw question/feature/probability, error, prediction, root-pair, metrics, replay, source snapshot, and failed verifier-attempt artifacts are retained alongside this report.',
    ]
    return '\n'.join(lines) + '\n'


def main():
    assert read(OUT / 'REPLAY.json')['status'] == 'PASS'
    assert read(OUT / 'PAIRED-REPLAY.json')['status'] == 'PASS'
    assert len(list(rows(OUT / 'CASES.jsonl'))) == 1836
    assert read(OUT / 'PREPARATION.json')['protected_evaluation_opened'] is False
    quick = verify_quick_inputs()
    replay = read(OUT / 'REPLAY.json')
    for root in (BASE, UB02, UB04, UB05):
        assert sha(root / 'RUN-MANIFEST.json') == replay['parent_run_manifest_sha256'][str(root)]
    source_dir = OUT / 'source'
    source_dir.mkdir(exist_ok=True)
    source_hashes = {}
    for name in SOURCE_NAMES:
        src, dst = HERE / name, source_dir / name
        assert src.is_file()
        if dst.exists():
            assert sha(dst) == sha(src), ('existing source snapshot differs', name)
        else:
            shutil.copyfile(src, dst)
        source_hashes[name] = sha(dst)
        assert sha(src) == source_hashes[name]
    assert {path.name for path in source_dir.iterdir()} == set(SOURCE_NAMES)
    parent_identities = {
        str(root): {'identity': quick[root].get('identity', root.name), 'status': quick[root]['status'],
                    'run_manifest_sha256': sha(root / 'RUN-MANIFEST.json'),
                    'manifest_files': len(quick[root]['files'])}
        for root in (BASE, UB02, UB04, UB05)
    }
    write(OUT / 'PARENT-IDENTITIES.json', parent_identities)
    seal = read(BANK / 'RELEASE-SEAL-v03.json')
    snapshot = {
        'identity': 'FF-UB-06', 'experiment_sources': source_hashes,
        'frozen_implementations': {
            f'{root.name}/source/{name}': digest
            for root, name, digest in [
                (BASE, 'extract.py', quick[BASE]['files']['source/extract.py']),
                (BASE, 'english.py', quick[BASE]['files']['source/english.py']),
                (BASE, 'fit.py', quick[BASE]['files']['source/fit.py']),
                (UB02, 'pooling.py', quick[UB02]['files']['source/pooling.py']),
                (BANK, 'teacher.py', seal['files']['source/teacher.py']),
                (BANK, 'worlds.py', seal['files']['source/worlds.py']),
            ]
        },
        'observable_algebra_policy': 'hash-pinned reference only; FF-UB-06 reads only allowlisted public observation fields and never imports world generators or hidden truth readers',
        'failed_verifier_attempts_preserved': ['VERIFY-ATTEMPT-01.json', 'VERIFY-ATTEMPT-02.json'],
    }
    write(OUT / 'SOURCE-SNAPSHOT.json', snapshot)
    report = read(OUT / 'METRICS.json')
    paired = read(OUT / 'PAIRED-DIAGNOSTICS.json')
    extraction = read(OUT / 'EXTRACTION.json')
    scoring = read(OUT / 'SCORING.json')
    pair_replay = read(OUT / 'PAIRED-REPLAY.json')
    report_md = report_text(report, paired, extraction, scoring, replay, pair_replay, read(OUT / 'PREPARATION.json'))
    with (OUT / 'REPORT.md').open('x', encoding='utf-8') as stream:
        stream.write(report_md)
    result = {
        'identity': 'FF-UB-06', 'status': 'COMPLETE_AND_REPLAYED',
        'inference_only': True, 'protected_evaluation_opened': False,
        'conditions': CONDITIONS, 'families': 306,
        'new_texts_encoded': extraction['new_texts_encoded'],
        'heads': {head: {condition: {
            'accuracy': report['heads'][head][condition]['accuracy'],
            'TRUE_recall': report['heads'][head][condition]['TRUE_recall'],
            'confusion': report['heads'][head][condition]['confusion'],
            'mean_confidence_correct': report['heads'][head][condition]['mean_confidence_correct'],
            'mean_confidence_incorrect': report['heads'][head][condition]['mean_confidence_incorrect'],
        } for condition in CONDITIONS} for head in ('UB02', 'UB04')},
        'primary_direct_to_embedded_true_accuracy_deltas': {
            head: {'P': paired['heads'][head]['factorial_accuracy_contrasts']['direct_vs_embedded_P_core_true'],
                   'NOT_P': paired['heads'][head]['factorial_accuracy_contrasts']['direct_vs_embedded_NOTP']}
            for head in ('UB02', 'UB04')},
        'paired_replay_status': pair_replay['status'], 'fresh_replay_status': replay['status'],
        'report_sha256': bytes_sha(report_md.encode('utf-8')),
        'limitations': ['exploratory inspected DEV only', 'no generalization claim',
                        'embedded wrapper and outer truth operator are a combined construction contrast'],
    }
    write(OUT / 'RESULT.json', result)
    files = {}
    for path in sorted(p for p in OUT.rglob('*') if p.is_file() and p.name not in ('RUN-MANIFEST.json', 'COMPLETION-RECEIPT.json')):
        files[path.relative_to(OUT).as_posix()] = sha(path)
    manifest = {
        'identity': 'FF-UB-06', 'status': 'COMPLETE_AND_REPLAYED',
        'experiment': 'frozen six-construction question operator and wrapper diagnostic',
        'model_revision': REVISION, 'heads_frozen': True, 'scalers_frozen': True,
        'head_training_performed': False, 'protected_evaluation_opened': False,
        'threshold_selection': False, 'new_worlds_generated': False,
        'conditions': CONDITIONS, 'paired_families': 306, 'unique_root_units': 306,
        'new_texts_encoded': 918, 'cached_direct_rows': 612, 'reused_FF_UB_05_OP_rows': 306,
        'primary_head': 'UB02', 'secondary_head': 'UB04',
        'parents': parent_identities, 'source_snapshot_sha256': sha(OUT / 'SOURCE-SNAPSHOT.json'),
        'replay_sha256': sha(OUT / 'REPLAY.json'), 'paired_replay_sha256': sha(OUT / 'PAIRED-REPLAY.json'),
        'files': files,
    }
    write(OUT / 'RUN-MANIFEST.json', manifest)
    receipt = {
        'identity': 'FF-UB-06', 'status': 'COMPLETE_AND_REPLAYED',
        'run_manifest_sha256': sha(OUT / 'RUN-MANIFEST.json'),
        'report_sha256': sha(OUT / 'REPORT.md'), 'file_count': len(files),
        'fresh_replay': 'PASS', 'paired_replay': 'PASS',
        'protected_evaluation_opened': False, 'training_or_calibration': False,
    }
    write(OUT / 'COMPLETION-RECEIPT.json', receipt)
    for name, digest in manifest['files'].items():
        assert sha(OUT / Path(name)) == digest, ('sealed output changed', name)
    assert sha(OUT / 'RUN-MANIFEST.json') == receipt['run_manifest_sha256']
    print('SEALED', receipt['run_manifest_sha256'], 'files', len(files), flush=True)


if __name__ == '__main__':
    main()
