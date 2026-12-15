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
    old, previous, new = m['metrics']['UB09'], m['metrics']['UB11'], m['metrics']['UB12']
    assert read(OUT / 'NOVELTY-REPLAY.json')['status'] == 'PASS'
    lines = ['# FF-UB-12: query-role-anchored entity coordinates', '',
        '## Construction', '',
        'One head was trained on the unchanged 448 HOLDS TRAIN cases (336 families, including the existing 112 wrong-holder contrasts). The backbone, final-layer question/item-evidence pooling, public evidence selector, 98,563-parameter head, seed, optimizer, batch ordering and 900-update budget are inherited from FF-UB-09. No backbone parameters were trained.', '',
        'The new input-only compiler reads the controlled English observation and question. The queried holder is Entity0. The queried item is Entity1 when distinct; self-relations use Entity0 for both roles. Remaining entities follow first occurrence in the observation. Replacement is simultaneous and covers facts, query and completeness records. Public completeness inventories are sorted by coordinate after substitution, as in UB-11. Question polarity uses the unchanged UB-07 compiler and three-valued negation. No hidden entity IDs, labels or root/family metadata enter the compiler.', '',
        f"All {prep['semantic_replays']} input/label replays passed. Every one of the 102 base/renamed DEV pairs has byte-identical canonical positive-proposition input, and all 34 truth-changing holder-swap pairs remain distinct. Cross-split exact canonical-text collisions: {prep['cross_split_exact_canonical_text_collisions']}; conflicting positive labels per canonical input: zero. TRAIN/DEV family identities are disjoint.", '',
        f"Exact canonical-input overlap affects {prep['overlapping_dev_rows']} DEV rows across {len(prep['overlapping_dev_root_ids'])} families. Both input-novel and whole-overlapping-family-excluded sensitivity slices were declared before model contact; see NOVELTY-DIAGNOSTIC.md. Self-relation support: {prep['equal_role_rows_by_split']}. Collisions are checked using the positive proposition label, since the frozen logical operator legitimately reverses final TRUE/FALSE labels for the same encoded positive question.", '',
        'The standardizer was refit on the 448 canonicalized TRAIN inputs only, with the inherited standard-deviation floor. Consequently this measures the complete normalized interface and its refitted scaler, not an isolated tokenizer effect. One final head was selected prospectively at epoch 225; no DEV thresholds or checkpoint selection were used.', '',
        '## Existing HOLDS DEV results', '',
        '| Endpoint | UB-09 | UB-11 | UB-12 |',
        '|---|---:|---:|---:|']
    for view in VIEWS:
        a, b = old['by_view'][view]['accuracy'], new['by_view'][view]['accuracy']
        c = previous['by_view'][view]['accuracy']
        lines.append(f'| {view} accuracy (102 rows) | {percent(a)} | {percent(c)} | {percent(b)} |')
    lines += [f"| All HOLDS accuracy (612 rows) | {percent(old['all']['accuracy'])} | {percent(previous['all']['accuracy'])} | {percent(new['all']['accuracy'])} |", '']
    binding = m['pairs']['truth_changing_34']
    a, b = binding['totals']['UB09']['both_views_correct'], binding['totals']['UB12']['both_views_correct']
    c = binding['totals']['UB11']['both_views_correct']
    lines += [f'Both-correct truth-changing pairs: **UB-09 {int(a)}/34; UB-11 {int(c)}/34; UB-12 {int(b)}/34**.', '']
    for view in ('renamed', 'entity_swap', 'distractors'):
        a, c, b = old['by_view'][view], previous['by_view'][view], new['by_view'][view]
        lines += [f"{view} (UB-09 / UB-11 / UB-12): UNKNOWN recall {percent(a['recall']['UNKNOWN'])} / {percent(c['recall']['UNKNOWN'])} / {percent(b['recall']['UNKNOWN'])}; UNKNOWN precision {percent(a['precision']['UNKNOWN'])} / {percent(c['precision']['UNKNOWN'])} / {percent(b['precision']['UNKNOWN'])}; known cases incorrectly assigned UNKNOWN {a['false_abstention_on_known_count']} / {c['false_abstention_on_known_count']} / {b['false_abstention_on_known_count']}. UB-12 confusion matrix (true rows / predicted columns, TRUE/FALSE/UNKNOWN): `{b['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN']}`.", '']
    lines += ['## Paired exploratory uncertainty', '',
              '| View | UB-12 minus UB-09 | 95% interval | UB-12 minus UB-11 | 95% interval |',
              '|---|---:|---:|---:|---:|']
    for view in VIEWS:
        item = m['per_view_bootstrap'][view]
        lo, hi = item['paired_root_bootstrap_95CI']
        item11 = m['per_view_bootstrap_vs_UB11'][view]
        lo11, hi11 = item11['paired_root_bootstrap_95CI']
        lines.append(f"| {view} | {100*item['delta']:+.1f} pp | [{100*lo:+.1f}, {100*hi:+.1f}] pp | {100*item11['delta']:+.1f} pp | [{100*lo11:+.1f}, {100*hi11:+.1f}] pp |")
    pair_ci = binding['bootstrap']['both_views_correct']
    lo, hi = pair_ci['paired_root_bootstrap_95CI']
    lines += ['', f"Truth-changing both-correct change: {100*pair_ci['delta']:+.1f} pp, interval [{100*lo:+.1f}, {100*hi:+.1f}] pp (34 paired families, 2,000 bootstrap draws).", '',
        'These are exploratory paired measurements on previously inspected DEV worlds, not fresh generalization evidence. Only one training seed and one coordinate representation were fitted. All six views share 102 families; 612 rows are not 612 independent worlds.', '',
        '## Interpretation', '',
        'Name invariance is engineered here: identical canonical inputs and deterministic cached inference force identical predictions on base/renamed pairs. That equality is an implementation result, not evidence that the encoder learned arbitrary-name robustness. Participant binding is assessed separately with truth-changing holder swaps. Wording and distractor transfer must also be assessed independently.', '']
    binding_delta = binding['totals']['UB12']['both_views_correct'] - binding['totals']['UB09']['both_views_correct']
    if binding_delta >= 0:
        disposition = 'ROLE_ANCHORING_PRESERVES_PRIMARY_BINDING_ON_EXISTING_DEV'
        interpretation = 'Query-role anchoring preserves or improves the UB-09 primary both-correct binding count while giving engineered name invariance. All wording, distractor and false-abstention results above remain part of the outcome; this is one exploratory interface package, not an isolated token-role mechanism or a fresh generalization result.'
    else:
        disposition = 'ROLE_ANCHORING_DOES_NOT_RECOVER_UB09_PRIMARY_BINDING'
        interpretation = 'Query-role anchoring provides engineered name invariance, but does not recover the UB-09 primary both-correct binding count. Preserve the complete tradeoff and keep UB-09 as champion. This does not establish a universal limit of canonical tokens or role anchoring.'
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
    manifest = {'identity': 'FF-UB-12', 'status': 'COMPLETE_AND_REPLAYED',
        'created_utc': datetime.now(timezone.utc).isoformat(), 'model_revision': REVISION,
        'parent_manifest_hashes': parent_hashes, 'protected_evaluation_opened': False,
        'files': {p.relative_to(OUT).as_posix(): sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}}
    write(OUT / 'RUN-MANIFEST.json', manifest)
    write(OUT / 'COMPLETION-RECEIPT.json', {'identity': 'FF-UB-12', 'status': 'COMPLETE_AND_REPLAYED',
        'run_manifest_sha256': sha(OUT / 'RUN-MANIFEST.json'), 'files': len(manifest['files'])})
    print('SEALED', sha(OUT / 'RUN-MANIFEST.json'), disposition, flush=True)


if __name__ == '__main__':
    main()
