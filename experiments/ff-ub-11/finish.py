"""Freeze source, report interpretation, hash artifacts and issue completion receipt."""
from datetime import datetime, timezone
import shutil

from common import *
from extract import check_design


def percent(x):
    return f'{100 * x:.1f}%'


def main():
    parents = verify_inputs(full=True)
    verify_parent(UB10, full=True)
    check_design()
    replay = read(OUT / 'REPLAY.json')
    assert replay['status'] == 'PASS' and replay['fresh_process']
    assert not (OUT / 'RUN-MANIFEST.json').exists()
    m = read(OUT / 'METRICS.json')
    prep = read(OUT / 'PREPARATION.json')
    fit = read(OUT / 'FIT-RECEIPT.json')
    extraction = read(OUT / 'EXTRACTION.json')
    old, new = m['metrics']['UB09'], m['metrics']['UB11']
    lines = ['# FF-UB-11: entity-coordinate normalization', '',
        '## Construction', '',
        'One head was trained on the unchanged 448 HOLDS TRAIN cases (336 families, including the existing 112 wrong-holder contrasts). The backbone, final-layer question/item-evidence pooling, public evidence selector, 98,563-parameter head, seed, optimizer, batch ordering and 900-update budget are inherited from FF-UB-09. No backbone parameters were trained.', '',
        'The new input-only compiler reads the controlled English observation and question. Entities are recognized in public grammatical roles, assigned Entity0, Entity1, etc. by first occurrence in the observation and then the question, and replaced simultaneously. Completeness inventories are sets: after substitution, their entries are sorted by entity coordinate to remove the renderer’s alphabetical-name order. Question polarity is handled by the unchanged UB-07 compiler and three-valued negation. The implementation receives no hidden entity IDs, labels or root/family metadata.', '',
        f"All {prep['semantic_replays']} input/label replays passed. Every one of the 102 base/renamed DEV pairs has byte-identical canonical positive-proposition input, and all 34 truth-changing holder-swap pairs remain distinct. Cross-split exact canonical-text collisions: {prep['cross_split_exact_canonical_text_collisions']}; conflicting positive labels per canonical input: zero. TRAIN/DEV family identities are disjoint.", '',
        'The standardizer was refit on the 448 canonicalized TRAIN inputs only, with the inherited standard-deviation floor. Consequently this measures the complete normalized interface and its refitted scaler, not an isolated tokenizer effect. One final head was selected prospectively at epoch 225; no DEV thresholds or checkpoint selection were used.', '',
        '## Existing HOLDS DEV results', '',
        '| Endpoint | UB-09 | UB-11 | Difference |',
        '|---|---:|---:|---:|']
    for view in VIEWS:
        a, b = old['by_view'][view]['accuracy'], new['by_view'][view]['accuracy']
        lines.append(f'| {view} accuracy (102 rows) | {percent(a)} | {percent(b)} | {100*(b-a):+.1f} pp |')
    lines += [f"| All HOLDS accuracy (612 rows) | {percent(old['all']['accuracy'])} | {percent(new['all']['accuracy'])} | {100*(new['all']['accuracy']-old['all']['accuracy']):+.1f} pp |", '']
    binding = m['pairs']['truth_changing_34']
    a, b = binding['totals']['UB09']['both_views_correct'], binding['totals']['UB11']['both_views_correct']
    lines += [f'Both-correct truth-changing pairs: **{int(a)}/34 → {int(b)}/34**.', '']
    for view in ('renamed', 'entity_swap', 'distractors'):
        a, b = old['by_view'][view], new['by_view'][view]
        lines += [f"{view}: UNKNOWN recall {percent(a['recall']['UNKNOWN'])} → {percent(b['recall']['UNKNOWN'])}; UNKNOWN precision {percent(a['precision']['UNKNOWN'])} → {percent(b['precision']['UNKNOWN'])}; known cases incorrectly assigned UNKNOWN {a['false_abstention_on_known_count']} → {b['false_abstention_on_known_count']}. UB-11 confusion matrix (true rows / predicted columns, TRUE/FALSE/UNKNOWN): `{b['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN']}`.", '']
    lines += ['## Paired exploratory uncertainty', '',
              '| View | Accuracy change | Paired-root bootstrap 95% interval |',
              '|---|---:|---:|']
    for view in VIEWS:
        item = m['per_view_bootstrap'][view]
        lo, hi = item['paired_root_bootstrap_95CI']
        lines.append(f"| {view} | {100*item['delta']:+.1f} pp | [{100*lo:+.1f}, {100*hi:+.1f}] pp |")
    pair_ci = binding['bootstrap']['both_views_correct']
    lo, hi = pair_ci['paired_root_bootstrap_95CI']
    lines += ['', f"Truth-changing both-correct change: {100*pair_ci['delta']:+.1f} pp, interval [{100*lo:+.1f}, {100*hi:+.1f}] pp (34 paired families, 2,000 bootstrap draws).", '',
        'These are exploratory paired measurements on previously inspected DEV worlds, not fresh generalization evidence. Only one training seed and one coordinate representation were fitted. All six views share 102 families; 612 rows are not 612 independent worlds.', '',
        '## Interpretation', '',
        'Name invariance is engineered here: identical canonical inputs and deterministic cached inference force identical predictions on base/renamed pairs. That equality is an implementation result, not evidence that the encoder learned arbitrary-name robustness. Participant binding is assessed separately with truth-changing holder swaps. Wording and distractor transfer must also be assessed independently.', '']
    overall_delta = new['all']['accuracy'] - old['all']['accuracy']
    binding_delta = binding['totals']['UB11']['both_views_correct'] - binding['totals']['UB09']['both_views_correct']
    if overall_delta > 0 and binding_delta >= 0:
        disposition = 'NORMALIZED_INTERFACE_PROMISING_ON_EXISTING_DEV'
        interpretation = 'The normalized package improves overall accuracy on this existing DEV panel while preserving the primary binding count. It is a promising manufactured interface; per-view tradeoffs remain part of the result, and no untested language or world transfer is claimed.'
    elif overall_delta >= 0 and binding_delta < 0:
        disposition = 'NAME_INVARIANCE_WITH_BINDING_TRADEOFF_KEEP_UB09_REFERENCE'
        interpretation = 'Engineered name invariance improves the aggregate panel but harms the primary both-correct binding endpoint. Preserve it as a tradeoff and retain UB-09 as the reference.'
    else:
        disposition = 'NAME_INVARIANCE_WITH_CAPABILITY_TRADEOFF_KEEP_UB09_REFERENCE'
        interpretation = 'The compiler removes surface-name variation, but the complete normalized readout does not improve overall accuracy on this panel. Preserve the failed/tradeoff construction and retain UB-09 as the reference. This does not establish a universal limit of coordinate normalization.'
    lines += [f'**Disposition: {disposition}**', '', interpretation, '',
        '## Cost and verification', '',
        f"Fresh frozen extraction: {extraction['unique_texts']} unique canonical texts, {extraction['seconds_excluding_model_load']:.2f} s excluding model load, peak allocated CUDA memory {extraction['peak_cuda_allocated_bytes']/1024**2:.1f} MiB. Single-head fit: {fit['seconds']:.2f} s, 225 epochs, 900 updates, 100,800 row presentations. Raw feature caches, predictions, confidence, all errors and training curves are retained.", '',
        f"Fresh-process replay passed {replay['semantic_replays']} semantic replays, {replay['independent_metric_checks']} independent confusion/precision/recall checks and {replay['independent_pair_bootstrap_checks']} independent pair-bootstrap checks. Saved-head maximum probability delta {replay['saved_head_max_probability_delta']:.3g}; sampled original-batch encoder feature delta {max(replay['sampled_feature_max_deltas'].values()):.3g}; exact argmax agreement. Parent packages were unchanged. Protected evaluation remained unopened.", '']
    (OUT / 'REPORT.md').write_text('\n'.join(lines), encoding='utf-8')
    write(OUT / 'DISPOSITION.json', {'disposition': disposition,
        'interpretation': interpretation, 'ub09_preserved': True,
        'name_invariance_engineered_not_learned': True,
        'protected_evaluation_opened': False})
    source = OUT / 'source'
    source.mkdir()
    for p in HERE.glob('*.py'):
        shutil.copyfile(p, source / p.name)
    parent_hashes = {str(p): sha(p / 'RUN-MANIFEST.json') for p in [*parents, UB10]}
    manifest = {'identity': 'FF-UB-11', 'status': 'COMPLETE_AND_REPLAYED',
        'created_utc': datetime.now(timezone.utc).isoformat(), 'model_revision': REVISION,
        'parent_manifest_hashes': parent_hashes, 'protected_evaluation_opened': False,
        'files': {p.relative_to(OUT).as_posix(): sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}}
    write(OUT / 'RUN-MANIFEST.json', manifest)
    write(OUT / 'COMPLETION-RECEIPT.json', {'identity': 'FF-UB-11', 'status': 'COMPLETE_AND_REPLAYED',
        'run_manifest_sha256': sha(OUT / 'RUN-MANIFEST.json'), 'files': len(manifest['files'])})
    print('SEALED', sha(OUT / 'RUN-MANIFEST.json'), disposition, flush=True)


if __name__ == '__main__':
    main()
