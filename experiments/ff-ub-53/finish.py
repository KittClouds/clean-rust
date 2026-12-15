"""Fresh-process regeneration, full replay, bounded report, and immutable seal."""
import shutil
import time
import numpy as np
from common import *
from surfaces import pairs, key


def replay():
    from transformers import AutoTokenizer
    from engine import Engine
    from population import generate, audit
    from catalog import build
    from features import witness, context, cache_key
    from precontact import regression_data, neutral_ledger
    from infer import load_populations, rollout_records
    from score import metrics

    check_freeze()
    verify_parent()
    selection = read(OUT / 'ALIAS-SELECTION.json')
    assert selection == read(UB51 / 'ALIAS-SELECTION.json')
    fresh, oracle, families = generate()
    assert fresh == list(rows(OUT / 'PUBLIC.jsonl'))
    assert oracle == list(rows(OUT / 'EVAL-ORACLE.jsonl'))
    assert families == list(rows(OUT / 'FAMILIES.jsonl'))
    audit_result = audit(fresh, oracle, families, selection)
    regression, regression_oracle = regression_data()
    flat_regression = [row for rows_ in regression.values() for row in rows_]
    assert flat_regression == list(rows(OUT / 'REGRESSION-PUBLIC.jsonl'))
    assert regression_oracle == list(rows(OUT / 'REGRESSION-ORACLE.jsonl'))

    engine = Engine()
    catalog, groups, menus, sample = build(engine.tokenizer, fresh, regression, selection)
    assert catalog == list(rows(OUT / 'EVAL-CATALOG.jsonl'))
    assert groups == list(rows(OUT / 'EVAL-SOURCE-BATCHES.jsonl'))
    assert menus == list(rows(OUT / 'REQUEST-MENUS.jsonl'))
    assert sample == read(OUT / 'REPLAY-SAMPLE.json')['group_ids']
    assert neutral_ledger(menus, catalog) == list(rows(OUT / 'NEUTRAL-SELECTION.jsonl'))
    stored_audit = read(OUT / 'INPUT-AUDIT.json')
    assert stored_audit['fresh_families'] == audit_result['fresh_families'] == 60
    assert stored_audit['old_seed_matches'] == stored_audit['old_graph_matches'] == 0
    assert stored_audit['surfaces'] == 35 and stored_audit['fresh_initial_menus'] == 16800

    engine.raw = np.load(OUT / 'EVAL-FEATURES.npy', mmap_mode='r')
    parent_raw = np.load(UB51 / 'EVAL-FEATURES.npy', mmap_mode='r')
    replay_witnesses = {r['group_id']: r for r in rows(OUT / 'ENCODER-WITNESSES.jsonl')}
    feature_targets = 0
    for group_id in sample:
        value, digest = witness(engine, groups[group_id])
        recorded = replay_witnesses[group_id]
        assert digest == recorded['rows_sha256'] and recorded['repeated_exact']
        for target in groups[group_id]['targets']:
            record = catalog[target['feature_id']]
            actual = value[target['slot']].view(np.uint32)
            stored = engine.raw[target['feature_id']].view(np.uint32)
            assert np.array_equal(actual, stored)
            if record['historical']:
                assert np.array_equal(stored, parent_raw[record['parent_feature_id']].view(np.uint32))
            feature_targets += 1
    cache_context = context()
    cache = {r['feature_id']: r for r in rows(OUT / 'CACHE-IDENTITIES.jsonl')}
    for record in catalog:
        if record['historical']:
            assert np.array_equal(engine.raw[record['feature_id']].view(np.uint32),
                                  parent_raw[record['parent_feature_id']].view(np.uint32))
            assert cache[record['feature_id']]['cache_identity'] == cache_key(
                record, groups[record['source_group']], cache_context)

    replay_requests = []
    states = {}
    for index, menu in enumerate(menus):
        request = engine.evaluate_menu(menu)
        replay_requests.append(request)
        states[(menu['domain'], menu['case_id'], menu['surface'], menu['condition'], menu['current'])] = request
        if index % 1000 == 0:
            print('FF53_REPLAY_SCORE', index, '/', len(menus), flush=True)
    stored_requests = list(rows(OUT / 'REQUESTS.jsonl'))
    assert replay_requests == stored_requests
    populations = load_populations()
    replay_proofs = rollout_records(states, menus, populations)
    assert replay_proofs == list(rows(OUT / 'PROOFS.jsonl'))
    result, details, errors, families_out, symbolic = metrics()
    assert result == read(OUT / 'METRICS.json')
    assert details == list(rows(OUT / 'LOCAL-DECISION-LEDGER.jsonl'))
    assert errors == list(rows(OUT / 'EXECUTION-ERRORS.jsonl'))
    assert families_out == list(rows(OUT / 'FAMILY-SUCCESS.jsonl'))
    assert symbolic == list(rows(OUT / 'SYMBOLIC-CERTIFICATES.jsonl'))
    dependencies = read(UB51 / 'STATISTICS-DEPENDENCY-RECEIPT.json')
    for name, digest in dependencies['files'].items():
        assert sha(DEPENDENCIES / name) == digest
    assert sha(HERE / 'executor.py') == sha(UB25 / 'source' / 'executor.py')
    return dict(status='PASS', fresh_process=True, regenerated_families=60,
        graph_siblings=120, fresh_surfaces=35, fresh_initial_menus=16800,
        all_catalogs_and_neutral_choices_exact=True, source_groups_reencoded_twice=len(sample),
        feature_targets_reencoded=feature_targets, parent_cache_vectors_bit_identical=True,
        all_R_Q_N_score_vectors_and_choices_exact=True, all_execution_traces_exact=True,
        all_metrics_bootstraps_and_errors_exact=True, protected_evaluation_opened=False)


def report():
    metrics = read(OUT / 'METRICS.json')
    extraction = read(OUT / 'EXTRACTION.json')
    audit = read(OUT / 'INPUT-AUDIT.json')
    replay_result = read(OUT / 'REPLAY.json')
    disposition = metrics['disposition']
    lines = ['# FF-UB-53: Goal-Invariant Evidence Arbitration', '', f'**{disposition}**', '',
        'Frozen inference only. The FF48 Moving-Current head and FF28 TRAIN scaler are unchanged; there was no fitting, threshold search, calibration, policy arbitration, backbone update, or protected evaluation contact. FF40 remains the canonical reference. R, Q, and N were scored on the same public menus and executed by the same rejecting executor.', '',
        'R applies the original raw premise logits against the learned STOP score. Q applies the FF51 comparison: for an incident premise it subtracts the score of the same premise under a question about the other named entity, preserving the real Goal. N uses that same question contrast and positive-only STOP rule, with one neutral Goal selected before model contact for each public family and alias surface. The selected neutral identifier is shared across both siblings, all reached Current states, and all grammar views; it is absent from all 40 aliases used in that menu. Its selection uses only the namespace, public family ID, surface and collision scan. Tokenization is audited and does not choose the identifier.', '',
        'Q and N both apply the same programmed identity-incidence filter: a premise that does not mention Current is ineligible. The filter does not parse direction or choose an outgoing edge, and its contribution is reported as engineering. All other choices come from the frozen scores. The executor rejected invalid choices without fallback.', '',
        '## Fresh full-menu decisions', '',
        '| Policy | Initial correct | STOP correct | CONTINUE correct | Both siblings correct across all 35 mixed surfaces /60 | Mixed surface pairs /2100 |',
        '|---|---:|---:|---:|---:|---:|']
    for policy in ('R', 'Q', 'N'):
        initial = metrics['initial'][policy]
        primary = metrics['primary'][policy]
        lines.append(f"| {policy} | {initial['correct']}/{initial['decisions']} | {initial['stop_correct']}/{initial['stop_decisions']} | {initial['continue_correct']}/{initial['continue_decisions']} | {primary['all35_mixed_pairs_joint_families']}/60 | {primary['surface_pair_successes']}/2100 |")
    lines += ['', 'The unit for the final two columns is the independent family, with sibling states kept together. The full family success vectors and all 35 surface cells are retained in FAMILY-SUCCESS.jsonl and METRICS.json. Exact binomial intervals and whole-family paired bootstrap intervals accompany the reported rates.', '',
        '| Grammar view | R both-correct surface pairs /2100 | Q /2100 | N /2100 |',
        '|---|---:|---:|---:|']
    for condition in CONDITIONS:
        totals = []
        for policy in ('R', 'Q', 'N'):
            totals.append(sum(metrics['matrix'][f'{policy}|{key(c, n)}|{condition}']['both_siblings_correct']
                              for c, n in pairs(read(OUT / 'ALIAS-SELECTION.json'))))
        lines.append(f'| {condition} | {totals[0]}/2100 | {totals[1]}/2100 | {totals[2]}/2100 |')
    lines += ['', '## How the policies differ', '',
        '| Comparison | R/Q/N disagreements |', '|---|---:|']
    for name, count in metrics['complementary_errors'].items():
        lines.append(f'| {name} | {count} |')
    lines += ['',
        'The paired effects compare each family’s mean mixed surface-pair rate and resample the 60 families as clusters. They preserve all 35 surfaces and both siblings within each sampled family. These differences describe the tested panel; they do not turn the repeated menus into independent cases.', '',
        '## Unrelated candidates and execution', '',
        '| Policy | Unrelated candidate occurrences | Unrelated selected |', '|---|---:|---:|']
    for policy in ('R', 'Q', 'N'):
        value = metrics['unrelated_incidence_filter'][policy]
        lines.append(f"| {policy} | {value.get('occurrences', 0)} | {value.get('selected', 0)} |")
    lines += ['',
        'For Q and N, absent-Current premises are excluded by the declared programmatic incidence test. Their zero selections therefore measure that filter, not a learned ability to recognize unrelated evidence. For each uncorrected proof, the scorer separately records a wrong initial action, a later failure, certificate validity and correctness against the finite graph evaluator. Rejected actions remain controller errors.', '',
        '| Domain / policy | Roots | Valid certificates | Oracle-correct outcomes | Initial errors | Later errors |', '|---|---:|---:|---:|---:|---:|']
    for name, value in metrics['semantics'].items():
        lines.append(f"| {name} | {value['roots']} | {value['valid']} | {value['oracle_correct']} | {value['initial_errors']} | {value['later_errors']} |")
    lines += ['',
        f"The independent finite graph rule certified {metrics['symbolic_fresh_rollouts']}/{metrics['symbolic_fresh_rollouts']} fresh executions. This is the correctness ceiling for the declared finite grammar; it does not show neural computation is necessary.", '',
        '## Historical controls, arithmetic and custody', '',
        f"The exact frozen parent is FF51 manifest `{UB51_MANIFEST}`. Parent-preserving feature inputs reused **{extraction['known_exact_reused_features']}** pointwise vectors bit-for-bit; **{extraction['new_features']}** vectors were encoded with the fixed canonical R four-row source grouping. The extraction replay encoded **{extraction['source_groups_reencoded_twice']}** selected source groups twice. FF51 historical and UB42 panels were evaluated separately from fresh families. Where their exact request keys overlap, raw score and Q contrast equality against sealed FF51 outputs is reported in METRICS.json; unmatched historical states are not claimed as exact reproductions.", '',
        'All 60 fresh families and their 35 alias surfaces were fixed before encoder contact. The neutral Goal was not selected from performance. All R/Q/N scores, choices and uncorrected execution traces were committed before the independent scoring phase opened the public synthetic oracle files. The inspected FF52 witness remains historical and is not part of the fresh primary endpoint. The protected evaluation remained closed.', '',
        f"Fresh-process replay regenerated the full population and feature catalog, re-encoded **{replay_result['source_groups_reencoded_twice']}** source groups twice, reproduced all scores, actions, traces, family metrics, intervals and bootstrap results, and independently validated the certificates. It passed with status **{replay_result['status']}**. The fresh panel contains **{audit['fresh_families']}** independent families; the repeated surface and grammar results are correlated within them.", '',
        'No result here identifies a unique internal transformer mechanism. The neutral-Goal policy is an experimental inference interface and is not promoted to replace the raw frozen controller. Further training, threshold changes, or backbone adaptation would require a separately sealed experiment.', '',
        f'Encoder revision: `{REVISION}`. Head SHA256: `{read(OUT / "MODEL-FREEZE.json")["artifacts"]["MOVING-head.pt"]}`. Scaler SHA256: `{read(OUT / "MODEL-FREEZE.json")["artifacts"]["SELECTOR-SCALER.npz"]}`.', '']
    width = None
    for line in lines:
        if line.startswith('|'):
            if width is None:
                width = line.count('|')
            assert line.count('|') == width, ('markdown-table-width', line)
        else:
            width = None
    with (OUT / 'REPORT.md').open('x', encoding='utf-8') as stream:
        stream.write('\n'.join(lines))
    write(OUT / 'DISPOSITION.json', dict(status=disposition, training_updates=0,
        backbone_updates=0, threshold_search=False, post_eval_repair=False,
        reference_promoted=False, protected_evaluation_opened=False))


def main():
    started = time.perf_counter()
    result = replay()
    result['seconds'] = time.perf_counter() - started
    write(OUT / 'REPLAY.json', result)
    report()
    check_freeze()
    ledger = HERE.parent / 'frozen-fabrique-exposure-ledger'
    write(ledger / (NAMESPACE + '-REPLAY.json'), dict(experiment='FF-UB-53', status='PASS',
        replay_sha256=sha(OUT / 'REPLAY.json'), protected_evaluation='CLOSED'))
    for file in ledger.glob(NAMESPACE + '-*.json'):
        shutil.copyfile(file, OUT / 'exposure-ledger' / file.name)
    files = {str(path.relative_to(OUT)).replace('\\', '/'): sha(path)
             for path in sorted(OUT.rglob('*')) if path.is_file()}
    write(OUT / 'RUN-MANIFEST.json', dict(identity='FF-UB-53', status='COMPLETE_AND_REPLAYED',
        parent=UB51_MANIFEST, training_updates=0, backbone_updates=0,
        protected_evaluation_opened=False, files=files))
    write(OUT / 'RELEASE-IDENTITY.json', dict(identity='FF-UB-53-20261018-v02',
        run_manifest_sha256=sha(OUT / 'RUN-MANIFEST.json'), sealed_path=str(OUT)))
    print('FF53_SEALED', sha(OUT / 'RUN-MANIFEST.json'), flush=True)


if __name__ == '__main__':
    main()
