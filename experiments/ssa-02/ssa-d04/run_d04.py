"""Frozen, synthetic-only SSA-D04 role-accessibility run and replay."""
from __future__ import annotations

import json
import os
import sys
import time
from importlib.metadata import version
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', TOKENIZERS_PARALLELISM='false')
sys.dont_write_bytecode = True

import torch

HERE = Path(__file__).resolve().parent
PARENT = HERE.parent
for path in (PARENT, HERE, PARENT / 'ssa-d03'):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))

import diagnostic_d02 as d02
import diagnostic_d03 as d03
from common import digest, jsonl, lines, read, sha, write
from dag_readout_v04 import token_record
from graph_v04 import validate
from panel_d03 import NAME_PAIRS as D03_NAME_PAIRS
from panel_d04 import (NAME_PAIRS, build_panel, equivalence_groups,
                       protocol_frames, reversal_groups, square_groups)
from probes_d03 import (ROLE_REPRESENTATIONS, fit_role_probe, role_order_predictions,
                        predict_role_probe, predictions_from_head_output)
from readouts_d04 import (PAIR_DIMS, fit_pair_readout, fit_surface_pair,
                          predict_pair_readout, predict_surface_pair)
from registry_v02 import ROLE_TYPES

OUT = Path('C:/phoenix-target-overgraph/ssa-d04-role-accessibility-20261018-v02')
PROTOCOL_PATH = HERE / 'PROTOCOL-v03.json'
PREDECESSOR = Path('C:/phoenix-target-overgraph/ssa-d04-role-accessibility-20261018-v01')
FROZEN_CODE = ('PROTOCOL-v03.json', 'panel_d04.py', 'readouts_d04.py',
               'run_d04.py', 'test_panel_d04.py', 'README.md')


def _verify_d03_seal() -> dict:
    final_path = d03.OUT / 'FINAL-RECEIPT.json'
    final = read(final_path)
    for name, expected in final['output_hashes'].items():
        if sha(d03.OUT / name) != expected:
            raise ValueError('D03_SEALED_MEMBER_HASH_MISMATCH:' + name)
    finished = read(d03.OUT / 'FINISHED.json')
    if finished.get('final_receipt_sha256') != sha(final_path):
        raise ValueError('D03_FINAL_RECEIPT_HASH_MISMATCH')
    if finished.get('status') != 'PASS' or final.get('status') != 'PASS':
        raise ValueError('D03_SEAL_NOT_PASS')
    return dict(final_receipt_sha256=sha(final_path),
        finished_sha256=sha(d03.OUT / 'FINISHED.json'),
        prediction_sha256=sha(d03.OUT / 'PREDICTIONS.json'),
        results_sha256=sha(d03.OUT / 'RESULTS.json'))


def _predecessor_receipt() -> dict:
    required = ('PROTOCOL.json', 'STARTED.json', 'INFERENCE-STARTED.json',
                'INPUTS.jsonl', 'TARGETS.json', 'PREDICTIONS.json')
    if not all((PREDECESSOR / name).is_file() for name in required):
        raise ValueError('D04_FAILED_PREDECESSOR_INCOMPLETE')
    if (PREDECESSOR / 'RESULTS.json').exists() or (PREDECESSOR / 'FINAL-RECEIPT.json').exists():
        raise ValueError('D04_PREDECESSOR_STATE_UNEXPECTED')
    return dict(identity='SSA-D04-ROLE-ACCESSIBILITY-v02',
        status='FAILED_AFTER_SYNTHETIC_PREDICTIONS_BEFORE_RESULTS_COMMIT',
        failure='Closeout summary passed sanitized public rows to the sidecar-indexed square grouper, raising KeyError d04. Predictions were committed; RESULTS, report, and final receipt were not. No metrics were inspected or used to alter the protocol.',
        files={name: sha(PREDECESSOR / name) for name in required},
        predictions_committed=True, results_committed=False,
        qualification_or_protected_access=False)


def _preflight_panel() -> tuple[list[dict], list[dict], list[dict], dict]:
    protocol = read(PROTOCOL_PATH)
    if protocol['panel']['frames_fixed'] != protocol_frames():
        raise ValueError('D04_PANEL_PROTOCOL_MISMATCH')
    if protocol['panel']['name_pairs_fixed'] != [list(pair) for pair in NAME_PAIRS]:
        raise ValueError('D04_NAME_PROTOCOL_MISMATCH')
    rows, refs = build_panel()
    corpus_rows = list(lines(d02.CORPUS / 'INPUTS.jsonl'))
    corpus_refs = list(lines(d02.CORPUS / 'REFERENCES.jsonl'))
    split = read(d02.CORPUS / 'SPLIT.json')
    train_templates = {d02.anonymize_clause(row, content['evidence_intervals'][0])
        for row, graph in zip(corpus_rows, corpus_refs)
        if split[row['id']] == 'TRAIN_FIT' for content in graph['contents']}
    d03_rows, d03_refs = build_panel_from_d03()
    d03_templates = {d02.anonymize_clause(row, graph['contents'][0]['evidence_intervals'][0])
                     for row, graph in zip(d03_rows, d03_refs)}
    d04_templates = {d02.anonymize_clause(row, graph['contents'][0]['evidence_intervals'][0])
                     for row, graph in zip(rows, refs)}
    corpus_names = {entity['name'].casefold() for row in corpus_rows for entity in row['entities']}
    d02_names = {name.casefold() for pair in d02.SYNTHETIC_NAME_PAIRS for name in pair}
    d03_names = {name.casefold() for pair in D03_NAME_PAIRS for name in pair}
    d04_names = {entity['name'].casefold() for row in rows for entity in row['entities']}
    if train_templates & d04_templates:
        raise ValueError('D04_D02_TRAIN_FIT_TEMPLATE_OVERLAP')
    if d03_templates & d04_templates:
        raise ValueError('D04_D03_TEMPLATE_OVERLAP')
    if (corpus_names | d02_names | d03_names) & d04_names:
        raise ValueError('D04_NAME_OVERLAP')
    if len(rows) != 128 or len(square_groups(rows)) != 32:
        raise ValueError('D04_PANEL_CARDINALITY')
    metadata = [dict(row['d04'], id=row['id']) for row in rows]
    public_rows = []
    for row, graph in zip(rows, refs):
        public = dict(row)
        public.pop('family')
        public.pop('d04')
        validate(public, graph)
        public_rows.append(public)
    audit = dict(
        D02_TRAIN_FIT_family_disjoint=True,
        exact_anonymized_template_overlap_D02_TRAIN_FIT=sorted(train_templates & d04_templates),
        exact_anonymized_template_overlap_D03=sorted(d03_templates & d04_templates),
        name_overlap_D02_corpus=sorted(corpus_names & d04_names),
        name_overlap_D02_synthetic=sorted(d02_names & d04_names),
        name_overlap_D03=sorted(d03_names & d04_names),
        D04_template_count=len(d04_templates),
        D04_templates=sorted(d04_templates),
        source_text_utf8_roundtrip=all(
            row['text'].encode('utf-8').decode('utf-8') == row['text'] for row in public_rows),
        non_ascii_codepoints=sum(ord(ch) > 127 for row in public_rows for ch in row['text']),
    )
    return public_rows, refs, metadata, audit


def build_panel_from_d03():
    # D03's authored synthetic panel is used only for an exact-template audit.
    from panel_d03 import build_panel
    return build_panel()


def _as_prediction(relation: str | None, arguments: dict | None) -> dict:
    return dict(relation=relation, arguments=dict(arguments or {}))


def _decode_prediction(graph: dict) -> dict:
    contents = graph.get('contents', [])
    if len(contents) != 1:
        return _as_prediction(None, {})
    node = contents[0]
    return _as_prediction(node.get('relation'), node.get('arguments'))


def _role_predictions_to_pairs(rows: list[dict], agent: list[int | None],
                               recipient: list[int | None]) -> list[dict]:
    output = []
    for row, a_i, r_i in zip(rows, agent, recipient):
        output.append(_as_prediction('TRUSTS', {
            'agent': row['entities'][a_i]['id'] if a_i is not None else None,
            'recipient': row['entities'][r_i]['id'] if r_i is not None else None}))
    return output


def _pair_metrics(predictions: list[dict], rows: list[dict], refs: list[dict],
                  metadata: list[dict]) -> dict:
    truth = [graph['contents'][0] for graph in refs]
    agent = [pred.get('arguments', {}).get('agent') == target['arguments']['agent']
             for pred, target in zip(predictions, truth)]
    recipient = [pred.get('arguments', {}).get('recipient') == target['arguments']['recipient']
                 for pred, target in zip(predictions, truth)]
    predicate = [pred.get('relation') == target['relation'] for pred, target in zip(predictions, truth)]
    typed = [a and r and p for a, r, p in zip(agent, recipient, predicate)]
    reversals = reversal_groups(rows, metadata)
    equivalents = equivalence_groups(rows, metadata)
    squares = square_groups(rows, metadata)
    reversal_exact = [all(agent[i] and recipient[i] and predicate[i] for i in group['indexes'])
                      for group in reversals]
    equivalence = []
    for group in equivalents:
        a, p = group['active_index'], group['passive_index']
        same = (predictions[a].get('relation') == predictions[p].get('relation')
                and predictions[a].get('arguments') == predictions[p].get('arguments'))
        equivalence.append(dict(same_prediction=bool(same),
            both_typed_exact=bool(typed[a] and typed[p])))
    square_results = [all(typed[i] for i in (group['active_forward'], group['active_reverse'],
        group['passive_forward'], group['passive_reverse'])) for group in squares]
    by_voice = {}
    for voice in ('active', 'passive'):
        indexes = [i for i, item in enumerate(metadata) if item['voice'] == voice]
        by_voice[voice] = dict(support=len(indexes), agent_exact=sum(agent[i] for i in indexes),
            recipient_exact=sum(recipient[i] for i in indexes),
            both_roles_exact=sum(agent[i] and recipient[i] for i in indexes),
            typed_exact=sum(typed[i] for i in indexes))
    by_construction = {}
    for family in sorted({item['construction'] for item in metadata}):
        indexes = [i for i, item in enumerate(metadata) if item['construction'] == family]
        by_construction[family] = dict(support=len(indexes),
            agent_exact=sum(agent[i] for i in indexes), recipient_exact=sum(recipient[i] for i in indexes),
            both_roles_exact=sum(agent[i] and recipient[i] for i in indexes),
            typed_exact=sum(typed[i] for i in indexes))
    by_family = {}
    for family in ('confidence', 'regard', 'count', 'deem'):
        indexes = [i for i, item in enumerate(metadata) if item['construction_family'] == family]
        family_squares = [j for j, group in enumerate(squares) if group['family'] == family]
        by_family[family] = dict(support=len(indexes), typed_exact=sum(typed[i] for i in indexes),
            square_support=len(family_squares), square_exact=sum(square_results[j] for j in family_squares))
    return dict(support=len(predictions), relation='TRUSTS (fixed by diagnostic; predicate recognition not tested)',
        predicate_exact=sum(predicate), agent_exact=sum(agent), agent_accuracy=sum(agent)/len(agent),
        recipient_exact=sum(recipient), recipient_accuracy=sum(recipient)/len(recipient),
        both_roles_exact=sum(a and r for a, r in zip(agent, recipient)),
        both_roles_accuracy=sum(a and r for a, r in zip(agent, recipient))/len(agent),
        typed_proposition_exact=sum(typed), typed_proposition_accuracy=sum(typed)/len(typed),
        role_reversal_pair_support=len(reversal_exact), role_reversal_pair_exact=sum(reversal_exact),
        active_passive_pair_support=len(equivalence),
        active_passive_same_prediction=sum(x['same_prediction'] for x in equivalence),
        active_passive_both_typed_exact=sum(x['both_typed_exact'] for x in equivalence),
        commuting_square_support=len(square_results), commuting_square_exact=sum(square_results),
        by_voice=by_voice, by_construction=by_construction, by_construction_family=by_family,
        reversal_details=[dict(group=g, exact=bool(ok)) for g, ok in zip(reversals, reversal_exact)],
        square_details=[dict(group=g, exact=bool(ok)) for g, ok in zip(squares, square_results)])


def _fit_and_predict(rows: list[dict], refs: list[dict], d02_samples: dict,
                     holdouts: dict, model_context: dict) -> tuple[dict, dict]:
    predictions: dict[str, list[dict]] = {}
    fit_receipts: dict = {}
    for arm in ('R1', 'R2'):
        samples = d02_samples[arm]
        gold_outputs, decoded, panel_samples, _ = model_context['panel_outputs'][arm]
        predictions[f'head_{arm}_gold_span'] = [predictions_from_head_output(output, row, ci, ni)
            for row, (output, (ci, ni)) in zip(rows, gold_outputs)]
        predictions[f'head_{arm}_input_only'] = [_decode_prediction(graph) for graph in decoded]
        fit_receipts[arm] = dict(role={}, pair={})
        role_models = {}
        for rep_name, (representation, _, dimensions) in ROLE_REPRESENTATIONS.items():
            if rep_name not in ('raw', 'local', 'node'):
                continue
            candidate_rep = 'raw' if rep_name == 'raw' else 'local'
            for dimension in (64, 128):
                for role in ('agent', 'recipient'):
                    model = fit_role_probe(samples, role, representation,
                        candidate_rep, dimension, holdouts)
                    role_models[(role, rep_name, dimension)] = predict_role_probe(
                        model, panel_samples)
                    fit_receipts[arm]['role'][f'{role}:{rep_name}:{dimension}'] = dict(
                        groups=model['fit_groups'], candidates=model['fit_candidates'],
                        split=model['fit_split'], alpha=d02.ALPHA,
                        projection_seed=d02.PROJECTION_SEED + 17)
                key = (arm, rep_name, dimension)
                predictions[f'role_{arm}_{rep_name}_{dimension}'] = _role_predictions_to_pairs(
                    rows, role_models[('agent', rep_name, dimension)],
                    role_models[('recipient', rep_name, dimension)])
        for rep_name in ('raw', 'local', 'node'):
            for dimension in PAIR_DIMS:
                model = fit_pair_readout(samples, holdouts, rep_name, dimension)
                predictions[f'pair_{arm}_{rep_name}_{dimension}'] = predict_pair_readout(
                    model, panel_samples)
                fit_receipts[arm]['pair'][f'{rep_name}:{dimension}'] = {
                    k: v for k, v in model.items()
                    if k not in ('train_x', 'train_y', 'context_projection', 'entity_projection')}
        # This pair-only condition is identical for R1 and R2; fit it once below.
        if arm == 'R1':
            for dimension in PAIR_DIMS:
                model = fit_pair_readout(samples, holdouts, 'entity_pair', dimension)
                predictions[f'pair_entity_pair_{dimension}'] = predict_pair_readout(
                    model, panel_samples)
                fit_receipts['entity_pair'] = {str(dimension): {
                    k: v for k, v in model.items()
                    if k not in ('train_x', 'train_y', 'context_projection', 'entity_projection')}}
        order_predictions = role_order_predictions(panel_samples, 'first')
        predictions[f'position_first_mention_{arm}'] = _role_predictions_to_pairs(rows,
            [v['agent'] for v in order_predictions], [v['recipient'] for v in order_predictions])
        order_predictions = role_order_predictions(panel_samples, 'last')
        predictions[f'position_last_mention_{arm}'] = _role_predictions_to_pairs(rows,
            [v['agent'] for v in order_predictions], [v['recipient'] for v in order_predictions])
    surface = fit_surface_pair(d02_samples['R1'], holdouts)
    # Surface pairs are text-only and therefore shared across head arms.
    surface_preds = predict_surface_pair(surface, model_context['panel_samples']['R1'], holdouts)
    predictions['surface_candidate_pair'] = surface_preds
    fit_receipts['surface_candidate_pair'] = {
        k: v for k, v in surface.items() if k not in ('train_x', 'train_y')}
    return predictions, fit_receipts


def _serialize_predictions(predictions: dict[str, list[dict]], rows: list[dict]) -> list[dict]:
    flattened = []
    for method, values in predictions.items():
        if len(values) != len(rows):
            raise ValueError('D04_PREDICTION_CARDINALITY:' + method)
        for row, prediction in zip(rows, values):
            flattened.append(dict(method=method, row_id=row['id'], prediction=prediction))
    return flattened


def _run_inference(public_rows: list[dict], refs: list[dict],
                   tokenizer) -> tuple[dict[str, list[dict]], dict]:
    _, d02_samples, holdouts, model_context = d03.prepare_d02_training(tokenizer)
    panel_outputs = {}
    panel_samples_by_arm = {}
    gold, decoded, panel_samples, records = d03.prepare_d03_model_outputs(
        model_context['heads'], public_rows, refs, tokenizer)
    for arm in model_context['heads']:
        panel_outputs[arm] = (gold[arm], decoded[arm], panel_samples[arm], records)
        panel_samples_by_arm[arm] = panel_samples[arm]
    model_context['panel_outputs'] = panel_outputs
    model_context['panel_samples'] = panel_samples_by_arm
    predictions, fit_receipts = _fit_and_predict(public_rows, refs, d02_samples,
                                                  holdouts, model_context)
    return predictions, dict(d02_train_notes=model_context['notes'],
        relation_template_holdout=holdouts, probe_fit_receipts=fit_receipts)


def _load_tokenizer():
    from transformers import AutoTokenizer
    return AutoTokenizer.from_pretrained(d02.MODEL, local_files_only=True, trust_remote_code=True)


def _code_hashes() -> dict:
    return {name: sha(HERE / name) for name in FROZEN_CODE}


def _prepare_protocol(source_receipts: dict, panel_audit: dict) -> dict:
    protocol = read(PROTOCOL_PATH)
    protocol['code_hashes'] = _code_hashes()
    protocol['source_receipts'] = source_receipts
    protocol['panel_audit'] = panel_audit
    protocol['panel_spec_sha256'] = digest(dict(frames=protocol['panel']['frames_fixed'],
                                                names=NAME_PAIRS))
    return protocol


def _verify_frozen_run(protocol: dict, rows: list[dict], refs: list[dict],
                       metadata: list[dict], source_receipts: dict) -> None:
    if protocol['code_hashes'] != _code_hashes():
        raise ValueError('D04_FROZEN_CODE_HASH_MISMATCH')
    if protocol['source_receipts'] != source_receipts:
        raise ValueError('D04_FROZEN_SOURCE_RECEIPT_MISMATCH')
    if read(OUT / 'PREDECESSOR-ATTEMPT.json') != _predecessor_receipt():
        raise ValueError('D04_PREDECESSOR_RECEIPT_MISMATCH')
    recorded_inputs = list(lines(OUT / 'INPUTS.jsonl'))
    if digest(recorded_inputs) != digest(rows):
        raise ValueError('D04_INPUT_REPLAY_MISMATCH')
    targets = read(OUT / 'TARGETS.json')
    target_items = [dict(metadata[i], relation=refs[i]['contents'][0]['relation'],
                         arguments=refs[i]['contents'][0]['arguments'])
                    for i in range(len(refs))]
    if digest(targets['items']) != digest(target_items):
        raise ValueError('D04_TARGET_REPLAY_MISMATCH')


def _render_report(results: dict, fit_receipts: dict, protocol: dict) -> str:
    lines_out = ['# SSA-D04: Representation and Role Accessibility', '',
        '**Status:** bounded synthetic development diagnostic; not independent qualification.', '',
        f"- Panel: {protocol['panel']['sentences']} assertions; {protocol['panel']['commuting_squares']} four-cell squares; TRUSTS only.",
        '- Frozen LFM2.5 encoder and R1/R2 seed-211 heads; no backbone/head updates and no D04 fit.',
        '- Readouts fit only on opened D02 TRAIN_FIT, excluding its preselected TRUSTS template holdout; D04 contributes no fitting or selection examples.',
        '- The exact templates and all names were checked for disjointness from D02 TRAIN_FIT and D03. The synthetic semantic equivalences were rule-authored, not independently adjudicated.',
        '- Predicate is fixed to TRUSTS. This measures role accessibility, not predicate recognition.',
        '', '## Primary endpoint: all four cells correct in a commuting square', '',
        '| Method | Agent | Recipient | Both roles | Typed rows | Reversal pairs | Active/passive | Exact squares |',
        '|---|---:|---:|---:|---:|---:|---:|---:|']
    for method, value in results.items():
        lines_out.append(f"| {method} | {value['agent_exact']}/{value['support']} | {value['recipient_exact']}/{value['support']} | {value['both_roles_exact']}/{value['support']} | {value['typed_proposition_exact']}/{value['support']} | {value['role_reversal_pair_exact']}/{value['role_reversal_pair_support']} | {value['active_passive_both_typed_exact']}/{value['active_passive_pair_support']} | {value['commuting_square_exact']}/{value['commuting_square_support']} |")
    lines_out.extend(['', '## Interpretation boundaries', '',
        '- A feature-probe result above position and surface controls demonstrates decodability on this authored panel only, not that either frozen head causally uses the information.',
        '- Gold-span head outputs isolate role readout given a supplied span; input-only decoding includes boundary/span finding and is the operationally relevant frozen-head comparison.',
        '- Position controls deliberately expose mention-order shortcuts. The pair surface control is a D02 TRAIN_FIT-trained, candidate-marked 1–3-gram ridge model.',
        '- Role-wise probes score roles independently; pairwise models choose an ordered distinct pair jointly. The pair-only condition has no clause context and is capacity-matched by a zero context block.',
        '- This TRUSTS-only result says nothing about ADVISES, policy predicates, natural-language generalization, or information absence from the encoder.',
        '- No SSA-02 qualification inputs or protected evaluation material were accessed.',
        '', '## Fit supports', '',
        'See `RESULTS.json` for exact D02 TRAIN_FIT row/candidate/pair supports, alpha, projection seeds, and conditions. No D04 tuning occurred.'])
    return '\n'.join(lines_out) + '\n'


def run(replay: bool = False) -> None:
    started = time.perf_counter()
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    source_receipts = d03.verify_d02_sources()
    d03_seal = _verify_d03_seal()
    predecessor = _predecessor_receipt()
    public_rows, refs, metadata, panel_audit = _preflight_panel()
    source_receipts['D03_sealed_development'] = d03_seal
    source_receipts['D04_predecessor_attempt'] = predecessor
    protocol = _prepare_protocol(source_receipts, panel_audit)
    if replay:
        frozen = read(OUT / 'PROTOCOL.json')
        _verify_frozen_run(frozen, public_rows, refs, metadata, source_receipts)
        if frozen != protocol:
            raise ValueError('D04_FROZEN_PROTOCOL_REPLAY_MISMATCH')
        tokenizer = _load_tokenizer()
        predictions, fitting = _run_inference(public_rows, refs, tokenizer)
        flattened = _serialize_predictions(predictions, public_rows)
        committed = read(OUT / 'PREDICTIONS.json')
        if digest(committed['rows']) != digest(flattened):
            raise ValueError('D04_FRESH_PROCESS_PREDICTION_REPLAY_MISMATCH')
        write(OUT / 'REPLAY.json', dict(status='PASS', process_pid=os.getpid(),
            timestamp_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
            prediction_sha256=digest(dict(rows=flattened)), exact_match=True,
            frozen_code_hashes=frozen['code_hashes'],
            input_sha256=sha(OUT / 'INPUTS.jsonl'), target_sha256=sha(OUT / 'TARGETS.json'),
            replay_script_sha256=sha(Path(__file__)), elapsed_seconds=time.perf_counter()-started))
        write(OUT / 'REPLAY-RECEIPT.json', dict(status='PASS',
            final_receipt_sha256=sha(OUT / 'FINAL-RECEIPT.json'),
            prediction_sha256=digest(dict(rows=flattened)), replay_sha256=sha(OUT / 'REPLAY.json'),
            process_pid=os.getpid(), fresh_process=True))
        return

    if OUT.exists():
        raise FileExistsError('D04_OUTPUT_EXISTS; preserve it and use a new versioned identity')
    OUT.mkdir(parents=True, exist_ok=False)
    write(OUT / 'PROTOCOL.json', protocol)
    write(OUT / 'STARTED.json', dict(status='PREINFERENCE_FROZEN',
        identity=protocol['identity'], timestamp_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
        inference_not_started=True, no_fresh_or_protected_data=True,
        frozen_code_hashes=protocol['code_hashes'], source_receipts=source_receipts))
    jsonl(OUT / 'INPUTS.jsonl', public_rows)
    target_items = [dict(metadata[i], relation=refs[i]['contents'][0]['relation'],
                         arguments=refs[i]['contents'][0]['arguments'])
                    for i in range(len(refs))]
    write(OUT / 'TARGETS.json', dict(status='SYNTHETIC_RULE_AUTHORED_TARGETS',
        target_source='fixed D04 frame grammar and role permutations; no model-generated targets',
        items=target_items))
    write(OUT / 'PREDECESSOR-ATTEMPT.json', predecessor)
    if digest(list(lines(OUT / 'INPUTS.jsonl'))) != digest(public_rows):
        raise ValueError('D04_WRITTEN_INPUT_UTF8_REPLAY_MISMATCH')
    write(OUT / 'INFERENCE-STARTED.json', dict(status='INFERENCE_STARTED',
        process_pid=os.getpid(), timestamp_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
        synthetic_only=True, no_qualification_or_protected_access=True))
    tokenizer = _load_tokenizer()
    predictions, fitting = _run_inference(public_rows, refs, tokenizer)
    flattened = _serialize_predictions(predictions, public_rows)
    # Commit every prediction before scoring against synthetic targets.
    write(OUT / 'PREDICTIONS.json', dict(status='COMMITTED_SYNTHETIC_PREDICTIONS',
        rows=flattened, prediction_digest=digest(dict(rows=flattened))))
    results = {method: _pair_metrics(values, public_rows, refs, metadata)
               for method, values in predictions.items()}
    write(OUT / 'RESULTS.json', dict(identity=protocol['identity'],
        primary_endpoint='exact typed TRUSTS proposition in all four cells of each square',
        panel=dict(cases=len(public_rows), squares=len(square_groups(public_rows, metadata)),
            reversal_pairs=len(reversal_groups(public_rows, metadata)),
            active_passive_pairs=len(equivalence_groups(public_rows, metadata))),
        methods=results, fit_receipts=fitting,
        interpretation=protocol['interpretation_rule']))
    (OUT / 'REPORT.md').write_text(_render_report(results, fitting, protocol),
        encoding='utf-8', newline='\n')
    artifact_names = ('PROTOCOL.json', 'STARTED.json', 'INPUTS.jsonl', 'TARGETS.json',
        'PREDECESSOR-ATTEMPT.json', 'INFERENCE-STARTED.json', 'PREDICTIONS.json',
        'RESULTS.json', 'REPORT.md')
    base = dict(status='PASS', identity=protocol['identity'],
        scope='128 synthetic TRUSTS assertions; no SSA-02 qualification or protected contact',
        GPU_used=False, encoder_updated=False, SSA_heads_updated=False, D04_probe_fit=False,
        readout_fit_source='D02 TRAIN_FIT only; no D04 examples',
        python=sys.version.split()[0], torch=torch.__version__, transformers=version('transformers'),
        elapsed_seconds=time.perf_counter()-started, source_receipts=source_receipts)
    receipt = dict(base, output_hashes={name: sha(OUT / name) for name in artifact_names})
    write(OUT / 'RECEIPT.json', receipt)
    final = dict(base, output_hashes=dict(receipt['output_hashes'],
        **{'RECEIPT.json': sha(OUT / 'RECEIPT.json')}))
    write(OUT / 'FINAL-RECEIPT.json', final)
    write(OUT / 'FINISHED.json', dict(status='PASS', identity=protocol['identity'],
        final_receipt_sha256=sha(OUT / 'FINAL-RECEIPT.json'),
        prediction_sha256=digest(dict(rows=flattened)),
        completed_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())))
    print(json.dumps(dict(status='PASS', output=str(OUT),
        methods={key: dict(squares=f'{value["commuting_square_exact"]}/{value["commuting_square_support"]}',
                           rows=f'{value["typed_proposition_exact"]}/{value["support"]}')
                 for key, value in results.items()}, seconds=base['elapsed_seconds']), sort_keys=True))


if __name__ == '__main__':
    run('--replay' in sys.argv[1:])
