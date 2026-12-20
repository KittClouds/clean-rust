from common import *


def pp(value):
    return f'{100 * value:+.1f} pp'


def interval(value):
    lo, hi = value['paired_root_bootstrap_95CI']
    return f"{pp(value['estimate'])} ({pp(lo)}, {pp(hi)})"


def main():
    manifests = verify_inputs()
    revision_dir = OUT / 'source' / 'revision-3'
    revision_dir.mkdir(exist_ok=False)
    finish_source = HERE / 'finish.py'
    finish_snapshot = revision_dir / 'finish.py'
    finish_bytes = finish_source.read_bytes()
    with finish_snapshot.open('xb') as stream:
        stream.write(finish_bytes)
    finish_digest = bytes_sha(finish_bytes)
    assert sha(finish_snapshot) == sha(finish_source) == finish_digest
    write(OUT / 'SOURCE-SNAPSHOT-v03.json', {
        'reason': 'final report and seal source',
        'source_directory': 'source/revision-3/',
        'files': {'finish.py': {'workspace_sha256': finish_digest, 'snapshot_sha256': finish_digest}},
        'revision_source_matches_snapshot': True,
    })
    replay = read(OUT / 'REPLAY.json')
    assert replay['status'] == 'PASS' and replay['fresh_process']
    result = read(OUT / 'RESULT.json')
    extraction = read(OUT / 'EXTRACTION.json')
    scoring = read(OUT / 'SCORING.json')
    assert result['unique_paired_units'] == 306

    cells = {
        'OO': 'original observation + original question',
        'OP': 'original observation + paraphrase question',
        'PO': 'paraphrase observation + original question',
        'PP': 'paraphrase observation + paraphrase question',
    }
    lines = [
        '# FF-UB-05: Observation and question crossover',
        '',
        '**Question wording has the larger measured effect on these explored DEV families.** Observation wording also matters, and the effects interact. For both frozen heads, changing only the question lowers accuracy more than changing only the observation. The positive interaction means the paraphrase-question penalty is smaller when paired with a paraphrased observation; it does not mean the combined paraphrases create an additional penalty.',
        '',
        'This is an inference-only crossover over the same 306 existing DEV families. It is exploratory and makes no new generalization claim or threshold. Labels, queries, negation, predicates and entity mappings are identical in every cell. No training, calibration, protected evaluation, truth reader or generator was used.',
        '',
        '## Four-cell results',
        '',
        'The confusion matrices use rows for actual labels and columns for predicted labels, ordered TRUE, FALSE, UNKNOWN.',
        '',
        '| Head | Cell | Composition | Accuracy | TRUE recall | Confusion matrix |',
        '|---|---|---|---:|---:|---|',
    ]
    for head in ('UB02', 'UB04'):
        for cell in CELLS:
            metric = result['heads'][head]['cells'][cell]
            true_hits = metric['confusion'][0][0]
            true_total = metric['support'][0]
            matrix = json.dumps(metric['confusion'], separators=(',', ':'))
            lines.append(f"| {head} | {cell} | {cells[cell]} | {100*metric['accuracy']:.2f}% | "
                         f"{true_hits}/{true_total} ({100*metric['recall'][0]:.2f}%) | `{matrix}` |")

    effect_names = [
        'observation_given_original_question',
        'observation_given_paraphrase_question',
        'question_given_original_observation',
        'question_given_paraphrase_observation',
        'interaction_question_effect_at_paraphrase_observation_minus_original_observation',
    ]
    titles = ['Obs. effect at original Q', 'Obs. effect at paraphrase Q',
              'Question effect at original O', 'Question effect at paraphrase O',
              'Interaction: question effect difference']
    lines += ['', '## Paired accuracy effects', '',
              'Each estimate is a within-family accuracy difference. The interaction is `(PP − PO) − (OP − OO)`. '
              'Intervals resample the 306 family IDs as paired units 2,000 times.', '',
              '| Head | ' + ' | '.join(titles) + ' |',
              '|---|' + '---:|' * len(titles)]
    for head in ('UB02', 'UB04'):
        effects = result['heads'][head]['accuracy_contrasts']
        lines.append('| ' + head + ' | ' + ' | '.join(interval(effects[name]) for name in effect_names) + ' |')

    lines += [
        '',
        'For UB02, paraphrasing the question with the original observation lowers accuracy by 38.6 points; the question effect with a paraphrased observation is −15.7 points. The interaction is +22.9 points (95% CI +16.3 to +29.4). With the original question held fixed, paraphrasing the observation lowers accuracy by 18.6 points. With the paraphrased question, the observation contrast is +4.2 points (95% CI −0.3 to +9.2).',
        '',
        'For UB04, the question effects are −24.5 and −18.3 points, depending on observation wording. The interaction is +6.2 points (95% CI −0.3 to +12.1), so these DEV cases do not resolve whether that smaller interaction differs from zero. Observation paraphrasing lowers accuracy by 11.8 points with the original question and by 5.6 points with the paraphrased question.',
        '',
        'The TRUE-class change localizes the most severe UB04 OP behavior: TRUE recall is 6/102 in OP versus 78/102 in OO, and falls to 0/102 in PP. UB02 TRUE recall is 28/102 in OP and 9/102 in PP, versus 82/102 in OO. This points to strong question-form sensitivity in these cases while leaving a separate observation wording cost; it does not isolate an encoder-wide cause.',
        '',
        '## Paired root diagnostics',
        '',
        'The table shows prediction flips and correctness changes for each one-factor comparison. “Improved / regressed” counts roots that changed from wrong to correct / correct to wrong.',
        '',
        '| Change | UB02 flips (improved / regressed) | UB04 flips (improved / regressed) |',
        '|---|---:|---:|',
    ]
    transition_labels = [
        ('observation_original_question_OO_to_PO', 'OO → PO: observation, original question'),
        ('observation_paraphrase_question_OP_to_PP', 'OP → PP: observation, paraphrase question'),
        ('question_original_observation_OO_to_OP', 'OO → OP: question, original observation'),
        ('question_paraphrase_observation_PO_to_PP', 'PO → PP: question, paraphrase observation'),
    ]
    for key, label in transition_labels:
        left = result['heads']['UB02']['paired_transitions'][key]
        right = result['heads']['UB04']['paired_transitions'][key]
        lines.append(f"| {label} | {left['prediction_changed']} ({left['improved_wrong_to_correct']} / {left['regressed_correct_to_wrong']}) | "
                     f"{right['prediction_changed']} ({right['improved_wrong_to_correct']} / {right['regressed_correct_to_wrong']}) |")

    lines += [
        '',
        'Per-family predictions, all class probabilities and semantic pair hashes are retained in `ROOT-DIAGNOSTICS.jsonl`. Per-case predictions and full mistakes are in `PREDICTIONS.jsonl` and `ERRORS.jsonl`.',
        '',
        '## Inference and replay',
        '',
        f"Only the 612 OP/PO crossover texts were newly encoded; OO/PP reused the cached UB02 question-span features byte-for-byte. Extraction took {extraction['extraction_seconds']:.2f}s after {extraction['load_seconds']:.2f}s model loading, with a {extraction['CUDA_peak_allocated_bytes']/2**20:.1f} MiB PyTorch CUDA allocation peak. Both frozen heads scored all 1,224 rows in {scoring['seconds']:.3f}s.",
        '',
        'Scoring the reused OO/PP features reproduces both parent packages with exact argmax agreement and maximum probability delta below 5.7e−7. A fresh-process replay rechecked all semantic compositions, rescored both heads, reproduced all metrics and bootstrap contrasts, and re-extracted 16 OP/PO feature samples. Parent package hashes remained unchanged.',
        '',
        'The first replay attempt stopped at a verifier assertion that compared an empty set of missing model keys to an empty list. Its source and failure record are preserved. The versioned verifier correction passed the full replay; no model or head was changed.',
        '',
        'The full inference artifacts, paired-root diagnostics, timings, parent hashes, source snapshots, replay record and completion receipt are retained under the FF-UB-05 output package. Protected evaluation remains unopened.',
        '',
    ]
    with (OUT / 'REPORT.md').open('x', encoding='utf-8') as stream:
        stream.write('\n'.join(lines))
    write(OUT / 'DISPOSITION.json', {
        'identity': 'FF-UB-05',
        'status': 'COMPLETE_AND_REPLAYED',
        'finding': 'question wording has the larger measured effect; observation wording also matters; interaction is head-dependent',
        'scope': 'exploratory inference-only crossover on 306 existing DEV families',
        'no_new_generalization_claim': True,
        'no_training_or_thresholds': True,
        'protected_evaluation_opened': False,
        'carry_forward': 'retain UB02 as the primary reference; do not promote crossover DEV results to qualification',
    })

    for root in (BASE, UB02, UB04):
        verify_parent(root)
    external_hashes = read(BASE / 'EXTRACTION.json')['model_files']
    for name, digest in external_hashes.items():
        assert sha(MODEL / name) == digest
    files = {
        str(path.relative_to(OUT)).replace('\\', '/'): sha(path)
        for path in OUT.rglob('*') if path.is_file() and path.name != 'RUN-MANIFEST.json'
        and path.name != 'COMPLETION-RECEIPT.json'
    }
    parent_manifests = {str(root): sha(root / 'RUN-MANIFEST.json') for root in (BASE, UB02, UB04)}
    run_manifest = {
        'identity': 'FF-UB-05',
        'status': 'COMPLETE_AND_REPLAYED',
        'disposition': 'QUESTION_WORDING_HAS_LARGER_EFFECT_WITH_OBSERVATION_COST_AND_CONTEXT_DEPENDENT_INTERACTION',
        'files': files,
        'parents': parent_manifests,
        'model_revision': REVISION,
        'external_model_path': str(MODEL),
        'external_model_files': external_hashes,
        'unique_paired_units': 306,
        'new_texts_encoded': 612,
        'head_training_performed': False,
        'protected_evaluation_opened': False,
        'replay_status': replay['status'],
    }
    write(OUT / 'RUN-MANIFEST.json', run_manifest)
    write(OUT / 'COMPLETION-RECEIPT.json', {
        'identity': 'FF-UB-05',
        'status': 'COMPLETE_AND_REPLAYED',
        'run_manifest_sha256': sha(OUT / 'RUN-MANIFEST.json'),
        'manifest_file_count': len(files),
        'parent_manifests': parent_manifests,
        'report_sha256': sha(OUT / 'REPORT.md'),
        'replay_sha256': sha(OUT / 'REPLAY.json'),
    })
    print('COMPLETE', OUT / 'REPORT.md', 'files', len(files), flush=True)


if __name__ == '__main__':
    main()
