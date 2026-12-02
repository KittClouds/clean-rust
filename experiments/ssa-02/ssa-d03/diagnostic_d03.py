"""SSA-D03: paired role-reversal diagnostic; synthetic development only."""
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
if str(PARENT) not in sys.path:
    sys.path.insert(0, str(PARENT))

import diagnostic_d02 as d02
from common import digest, jsonl, lines, read, sha, write
from dag_readout_v04 import KINDS, Readout, decode, token_record
from graph_v04 import validate
from panel_d03 import FRAMES, NAME_PAIRS, build_panel, equivalence_groups, reversal_groups
from probes_d03 import (RELATION_REPRESENTATIONS, ROLE_DIMS, ROLE_REPRESENTATIONS,
    build_d02_samples, fit_relation_probe, fit_role_probe, fit_surface_controls,
    fit_surface_relation, lexical_construction_predictions, predict_relation_probe,
    predict_role_probe, predict_surface_relation, predict_surface_role,
    predictions_from_head_output, role_order_predictions)
from score_v04 import case

OUT = Path('C:/phoenix-target-overgraph/ssa-d03-binding-test-20261018-v04')
CORPUS = d02.CORPUS
RUN = d02.RUN
D02_OUT = d02.OUT
FEATURES = d02.FEATURES
EXPECTED_D02_RECEIPT = 'e3a6f1c1e5afea84b6abab284abfb2f4a557f254421069b114715a80c11591ee'
EXPECTED_D02_RESULTS = 'b5125eddcfbaa5e53b24d416f92d90221d6244d1e4a9ea516f60f4845d7ef230'
EXPECTED_D02_SYNTHETIC = '91aaf57e8d9ed08182020c618c53dc4d4758ee761e68b13f35b315a622ebdea9'
EXPECTED_D02_SURFACE_ADDENDUM = '506fd0c97f41409e5d15f6c6b6703abd013da5593323c4239b8fb76e64453d24'
EXPECTED_FEATURE_SHA = d02.FEATURE_SHA
EXPECTED_HEADS = dict(d02.HEAD_HASHES)
PROTOCOL_PATH = HERE / 'PROTOCOL-v04.json'


def verify_d02_sources() -> dict:
    if sha(D02_OUT / 'FINAL-RECEIPT.json') != EXPECTED_D02_RECEIPT:
        raise ValueError('D02_FINAL_RECEIPT_HASH_MISMATCH')
    if sha(D02_OUT / 'PROBE-RESULTS.json') != EXPECTED_D02_RESULTS:
        raise ValueError('D02_PROBE_RESULTS_HASH_MISMATCH')
    if sha(D02_OUT / 'SYNTHETIC-COUNTERFACTUAL.json') != EXPECTED_D02_SYNTHETIC:
        raise ValueError('D02_SYNTHETIC_HASH_MISMATCH')
    for name, expected in d02.SOURCE_HASHES.items():
        if sha(CORPUS / name) != expected:
            raise ValueError('D02_CORPUS_HASH_MISMATCH:' + name)
    if sha(FEATURES) != EXPECTED_FEATURE_SHA:
        raise ValueError('D02_FEATURE_CACHE_HASH_MISMATCH')
    receipt = read(D02_OUT / 'FINAL-RECEIPT.json')
    for name, expected in receipt['output_hashes'].items():
        if name in {'FINAL-RECEIPT.json'}:
            continue
        if sha(D02_OUT / name) != expected:
            raise ValueError('D02_RECEIPT_MEMBER_MISMATCH:' + name)
    review = Path('C:/phoenix-target-overgraph/ssa-d02-weighing-proposition-review-20261018-v02')
    if sha(review / 'RECEIPT.json') != EXPECTED_D02_SURFACE_ADDENDUM:
        raise ValueError('D02_SURFACE_ADDENDUM_RECEIPT_MISMATCH')
    for arm, expected in EXPECTED_HEADS.items():
        model = RUN / f'{arm}-seed-{d02.SEEDS[arm]}'
        if sha(model / 'HEAD.pt') != expected:
            raise ValueError('D02_FROZEN_HEAD_HASH_MISMATCH:' + arm)
    return dict(
        d02_final_receipt_sha256=EXPECTED_D02_RECEIPT,
        d02_probe_results_sha256=EXPECTED_D02_RESULTS,
        d02_synthetic_sha256=EXPECTED_D02_SYNTHETIC,
        d02_surface_addendum_receipt_sha256=EXPECTED_D02_SURFACE_ADDENDUM,
        d02_corpus_manifest_sha256=sha(CORPUS / 'MANIFEST.json'),
        d02_corpus_files={name: sha(CORPUS / name) for name in d02.SOURCE_HASHES},
        frozen_feature_cache_sha256=sha(FEATURES),
        frozen_heads={arm: dict(path=str(RUN / f'{arm}-seed-{d02.SEEDS[arm]}' / 'HEAD.pt'),
                                sha256=sha(RUN / f'{arm}-seed-{d02.SEEDS[arm]}' / 'HEAD.pt'))
                      for arm in EXPECTED_HEADS},
        frozen_encoder=dict(revision=d02.REVISION,
            weights_sha256=sha(d02.MODEL / 'model.safetensors'),
            tokenizer_json_sha256=sha(d02.MODEL / 'tokenizer.json'),
            tokenizer_config_sha256=sha(d02.MODEL / 'tokenizer_config.json'),
            config_sha256=sha(d02.MODEL / 'config.json'),
            modeling_source_sha256=sha(d02.MODEL / 'modeling_lfm2_bidirectional.py')),
        inference_closure={name: sha(PARENT / name) for name in (
            'common.py', 'dag_readout_v04.py', 'readout.py', 'graph_v04.py',
            'graph_v03.py', 'graph_v02.py', 'graph.py', 'registry_v02.py', 'score_v04.py',
            'diagnostic_d02.py')},
    )


def prepare_panel() -> tuple[list[dict], list[dict], list[dict], list[dict]]:
    rows, refs = build_panel()
    corpus_rows = list(lines(CORPUS / 'INPUTS.jsonl'))
    corpus_names = {entity['name'].casefold() for row in corpus_rows for entity in row['entities']}
    d02_names = {name.casefold() for pair in d02.SYNTHETIC_NAME_PAIRS for name in pair}
    panel_names = {entity['name'].casefold() for row in rows for entity in row['entities']}
    if corpus_names & panel_names or d02_names & panel_names:
        raise ValueError('D03_NAME_OVERLAP')
    corpus_refs = list(lines(CORPUS / 'REFERENCES.jsonl'))
    split = read(CORPUS / 'SPLIT.json')
    train_templates = set()
    for row, graph in zip(corpus_rows, corpus_refs):
        if split[row['id']] != 'TRAIN_FIT':
            continue
        for content in graph['contents']:
            train_templates.add(d02.anonymize_clause(row, content['evidence_intervals'][0]))
    frame_templates = {}
    for row, graph in zip(rows, refs):
        frame_id = row['d03']['construction']
        frame_templates[frame_id] = d02.anonymize_clause(
            row, graph['contents'][0]['evidence_intervals'][0])
    overlap = {family: template for family, template in frame_templates.items()
               if template in train_templates}
    if overlap:
        raise ValueError('D03_CONSTRUCTION_TEMPLATE_OVERLAP:' + json.dumps(overlap, sort_keys=True))
    metadata: list[dict] = []
    public_rows: list[dict] = []
    for i, row in enumerate(rows):
        item = row.pop('d03')
        item['row_id'] = f'd03-case-{i:03d}'
        item['source_row_id'] = row['id']
        item['anonymized_template'] = frame_templates[item['construction']]
        row.pop('family', None)
        row['id'] = item['row_id']
        refs[i]['input_id'] = item['row_id']
        validate(row, refs[i])
        metadata.append(item)
        public_rows.append(row)
    return public_rows, refs, metadata, [dict(construction=k, template=v,
        exact_train_template_overlap=False) for k, v in sorted(frame_templates.items())]


def target_items(rows: list[dict], refs: list[dict], metadata: list[dict]) -> list[dict]:
    result = []
    for row, graph, sidecar in zip(rows, refs, metadata):
        item = dict(sidecar)
        item.update(id=row['id'], relation=graph['contents'][0]['relation'],
                    arguments=graph['contents'][0]['arguments'])
        result.append(item)
    return result


def prepare_d02_training(tokenizer) -> tuple[list[dict], dict[str, list[dict]], dict, dict]:
    rows = list(lines(CORPUS / 'INPUTS.jsonl'))
    refs = list(lines(CORPUS / 'REFERENCES.jsonl'))
    split = read(CORPUS / 'SPLIT.json')
    if len(rows) != 621 or len(refs) != len(rows):
        raise ValueError('D02_TRAINING_CORPUS_CARDINALITY')
    if any(row['id'] != ref['input_id'] for row, ref in zip(rows, refs)):
        raise ValueError('D02_TRAINING_CORPUS_ORDER')
    if {row['family'] for row in rows if split[row['id']] == 'TRAIN_FIT'} & {
            row['family'] for row in rows if split[row['id']] == 'TRAIN_VAL'}:
        raise ValueError('D02_TRAIN_FAMILY_CROSSING')
    features = torch.load(FEATURES, map_location='cpu', weights_only=True)
    capacity = read(RUN / 'TOKEN-CAPACITY.json')
    records = [token_record(tokenizer, row, ref) for row, ref in zip(rows, refs)]
    order = digest([record['encoded']['input_ids'] for record in records])
    if order != capacity['input_ids_order_sha256']:
        raise ValueError('D02_TOKEN_CACHE_ORDER_MISMATCH')
    if len(features) != len(rows):
        raise ValueError('D02_FEATURE_CACHE_ROWS')
    heads = {}
    for arm, expected in EXPECTED_HEADS.items():
        head = Readout(arm)
        path = RUN / f'{arm}-seed-{d02.SEEDS[arm]}' / 'HEAD.pt'
        head.load_state_dict(torch.load(path, map_location='cpu', weights_only=True), strict=True)
        head.eval().requires_grad_(False)
        heads[arm] = head
    samples = build_d02_samples(rows, refs, split, features, records, heads)
    holdouts = d02.choose_template_holdouts(samples['R1'])
    notes = dict(rows=len(rows), train_fit=sum(value == 'TRAIN_FIT' for value in split.values()),
        train_val=sum(value == 'TRAIN_VAL' for value in split.values()),
        family_disjoint=True, d02_token_order_sha256=order,
        feature_bytes=sum(t.numel() * t.element_size() for t in features),
        relation_template_holdouts=holdouts,
        train_fit_only_for_probe_fit=True)
    return rows, samples, holdouts, dict(heads=heads, notes=notes)


def predict_probe_ladders(heads: dict, train_samples: dict[str, list[dict]],
                          holdouts: dict, panel_samples: dict[str, list[dict]],
                          rows: list[dict], refs: list[dict]) -> tuple[dict, dict]:
    role_models = {}
    relation_models = {}
    role_predictions = {}
    relation_predictions = {}
    fit_receipts = {}
    for arm, samples in train_samples.items():
        fit_receipts[arm] = dict(role={}, relation={})
        for rep_name, (representation, _, dimensions) in ROLE_REPRESENTATIONS.items():
            for role in ('agent', 'recipient'):
                key = (arm, role, rep_name)
                role_models[key] = {}
                fit_receipts[arm]['role'][f'{role}:{rep_name}'] = {}
                for dimension in dimensions:
                    model = fit_role_probe(samples, role, representation,
                        'raw' if rep_name == 'raw' else 'local', dimension, holdouts)
                    role_models[key][dimension] = model
                    fit_receipts[arm]['role'][f'{role}:{rep_name}'][str(dimension)] = dict(
                        groups=model['fit_groups'], candidates=model['fit_candidates'],
                        split=model['fit_split'], alpha=d02.ALPHA,
                        projection_seed=d02.PROJECTION_SEED + 17)
                    role_predictions[(arm, role, rep_name, dimension)] = predict_role_probe(
                        model, panel_samples[arm])
        for rep_name, (_, dimensions) in RELATION_REPRESENTATIONS.items():
            relation_models[(arm, rep_name)] = {}
            fit_receipts[arm]['relation'][rep_name] = {}
            for dimension in dimensions:
                model = fit_relation_probe(samples, rep_name, dimension, holdouts)
                relation_models[(arm, rep_name)][dimension] = model
                fit_receipts[arm]['relation'][rep_name][str(dimension)] = dict(
                    nodes=model['fit_nodes'], support=model['fit_support'],
                    split=model['fit_split'], alpha=d02.ALPHA,
                    projection_seed=d02.PROJECTION_SEED)
                relation_predictions[(arm, rep_name, dimension)] = predict_relation_probe(
                    model, panel_samples[arm])
    surface_role_models = {role: fit_surface_controls(train_samples['R1'], role, holdouts)
                           for role in ('agent', 'recipient')}
    surface_roles = {role: predict_surface_role(model, rows)
                     for role, model in surface_role_models.items()}
    surface_relation_model = fit_surface_relation(train_samples['R1'], holdouts)
    surface_relations = predict_surface_relation(surface_relation_model, rows)
    fit_receipts['surface'] = dict(
        role={role: dict(groups=model['fit_groups'], candidates=model['fit_candidates'],
                         split=model['fit_split'], alpha=d02.ALPHA)
              for role, model in surface_role_models.items()},
        relation=dict(nodes=surface_relation_model['fit_nodes'], labels=surface_relation_model['labels'],
                      split=surface_relation_model['fit_split'], alpha=d02.ALPHA))
    del role_models, relation_models
    return dict(role=role_predictions, relation=relation_predictions,
                surface_roles=surface_roles, surface_relations=surface_relations,
                fit_receipts=fit_receipts)


def locate_content(record: dict) -> tuple[int, int]:
    for ci, target in enumerate(record['targets']):
        for ni, kind in enumerate(target['kind']):
            if kind == KINDS.index('CONTENT'):
                return ci, ni
    raise ValueError('D03_GOLD_CONTENT_TARGET_MISSING')


def serial_prediction(value: dict) -> dict:
    return dict(relation=value.get('relation'), arguments=dict(value.get('arguments', {})))


def prepare_d03_model_outputs(heads: dict, rows: list[dict], refs: list[dict],
                              tokenizer) -> tuple[dict[str, list[dict]], dict[str, list[dict]],
                                                 dict[str, list[dict]], dict[str, list[dict]]]:
    input_records = [token_record(tokenizer, row) for row in rows]
    gold_records = [token_record(tokenizer, row, graph) for row, graph in zip(rows, refs)]
    if any(record['encoded']['input_ids'] != gold['encoded']['input_ids']
           for record, gold in zip(input_records, gold_records)):
        raise ValueError('D03_GOLD_CONTROL_CHANGED_TOKEN_INPUT')
    if any('targets' in record or 'spans' in record for record in input_records):
        raise ValueError('D03_INPUT_ONLY_RECORD_HAS_REFERENCE_FIELDS')
    features = d02.extract_features(input_records)
    if len(features) != 128:
        raise ValueError('D03_FEATURE_EXTRACTION_CARDINALITY')
    panel_samples: dict[str, list[dict]] = {}
    gold_outputs = {}
    decoded = {}
    for arm, head in heads.items():
        panel_samples[arm] = []
        gold_outputs[arm] = []
        decoded[arm] = []
        for row, graph, input_record, gold_record, hidden in zip(rows, refs, input_records, gold_records, features):
            with torch.no_grad():
                gold_output = head(hidden, gold_record)
                full_graph = decode(head, hidden, input_record)
            gold_outputs[arm].append((gold_output, locate_content(gold_record)))
            ci, ni = locate_content(gold_record)
            node = gold_output['node_embeddings'][ci, ni]
            local = head.local(hidden)
            first, last = gold_record['targets'][ci]['evidence'][ni]
            panel_samples[arm].append(dict(
                row=row, record=input_record, raw=hidden[first:last + 1].mean(0).detach().cpu().float(),
                local_full=local, local=local[first:last + 1].mean(0).detach().cpu().float(),
                node=node.detach().cpu().float(), hidden=hidden,
            ))
            decoded[arm].append(full_graph)
    if any(len(samples) != 128 for samples in panel_samples.values()):
        raise ValueError('D03_PANEL_SAMPLE_DUPLICATION')
    return gold_outputs, decoded, panel_samples, dict(input_records=input_records, gold_records=gold_records)


def build_predictions(heads: dict, rows: list[dict], refs: list[dict], metadata: list[dict],
                      probe_predictions: dict, gold_outputs: dict, decoded: dict,
                      panel_samples: dict[str, list[dict]]) -> tuple[list[dict], dict]:
    predictions: dict[str, list[dict]] = {}
    gold_span = {}
    for arm, values in gold_outputs.items():
        head_rows = []
        for (output, (ci, ni)), row in zip(values, rows):
            head_rows.append(predictions_from_head_output(output, row, ci, ni))
        predictions[f'head_{arm}_gold_span'] = head_rows
        predictions[f'head_{arm}_input_decode'] = [dict(
            relation=(graph['contents'][0]['relation'] if len(graph.get('contents', [])) == 1 else None),
            arguments=(graph['contents'][0]['arguments'] if len(graph.get('contents', [])) == 1 else {}))
            for graph in decoded[arm]]
        gold_span[arm] = [dict(
            predicted_relation=item['relation'], predicted_arguments=item['arguments'],
            input_decode_graph_id=decode_item.get('input_id'))
            for item, decode_item in zip(head_rows, decoded[arm])]

    role_probe_cases = {}
    for arm in heads:
        for rep_name, (_, _, dims) in ROLE_REPRESENTATIONS.items():
            for dimension in dims:
                role_preds = {}
                for role in ('agent', 'recipient'):
                    role_preds[role] = probe_predictions['role'][(arm, role, rep_name, dimension)]
                if rep_name == 'raw':
                    rel_key = (arm, 'raw', 1024)
                else:
                    rel_key = (arm, rep_name, 192)
                rel_values = probe_predictions['relation'][rel_key]
                role_probe_cases[f'{arm}_{rep_name}_{dimension}'] = [dict(
                    relation=rel_values[i], arguments={
                        role: rows[i]['entities'][role_preds[role][i]]['id'] if role_preds[role][i] is not None else None
                        for role in ('agent', 'recipient')}) for i in range(len(rows))]
    predictions.update({f'probe_{name}': values for name, values in role_probe_cases.items()})

    surface_role_only = {}
    for mode in ('first', 'last'):
        indexes = role_order_predictions(panel_samples['R1'], mode)
        surface_role_only[f'position_{mode}_mention'] = [dict(relation=None, arguments={
            role: rows[i]['entities'][indexes[i][role]]['id'] if indexes[i][role] is not None else None
            for role in ('agent', 'recipient')}) for i in range(len(rows))]
    predictions.update(surface_role_only)
    construction = lexical_construction_predictions(rows)
    predictions['surface_lexical_construction'] = construction
    surface_ngram = []
    for i, row in enumerate(rows):
        surface_ngram.append(dict(relation=probe_predictions['surface_relations'][i], arguments={
            role: row['entities'][probe_predictions['surface_roles'][role][i]]['id']
            if probe_predictions['surface_roles'][role][i] is not None else None
            for role in ('agent', 'recipient')}))
    predictions['surface_candidate_ngram'] = surface_ngram

    # Gold-relation control intentionally changes scoring only; role logits are relation-independent.
    for arm in heads:
        source = predictions[f'head_{arm}_gold_span']
        predictions[f'head_{arm}_gold_span_gold_relation_control'] = [dict(
            relation=refs[i]['contents'][0]['relation'], arguments=item['arguments'])
            for i, item in enumerate(source)]

    full_details = {arm: [dict(input_id=graph.get('input_id'),
        contents=graph.get('contents', []), operators=graph.get('operators', []),
        constituents=graph.get('constituents', [])) for graph in decoded[arm]] for arm in heads}
    flattened = []
    for method, items in predictions.items():
        for i, item in enumerate(items):
            flattened.append(dict(method=method, row_id=rows[i]['id'], prediction=serial_prediction(item)))
    return flattened, dict(method_predictions=predictions, gold_span_details=gold_span,
                           full_decode_details=full_details)


def metric_for_predictions(predictions: list[dict], rows: list[dict], refs: list[dict],
                           metadata: list[dict],
                           reversal: list[dict], equivalence: list[dict]) -> dict:
    truth = [dict(relation=graph['contents'][0]['relation'],
                  arguments=graph['contents'][0]['arguments']) for graph in refs]
    predicate = [item.get('relation') == target['relation'] for item, target in zip(predictions, truth)]
    agent = [item.get('arguments', {}).get('agent') == target['arguments']['agent']
             for item, target in zip(predictions, truth)]
    recipient = [item.get('arguments', {}).get('recipient') == target['arguments']['recipient']
                 for item, target in zip(predictions, truth)]
    both = [a and r for a, r in zip(agent, recipient)]
    typed = [p and b for p, b in zip(predicate, both)]
    reversal_exact = []
    reversal_details = []
    for group in reversal:
        i0, i1 = group['indexes']
        reversal_exact.append(both[i0] and both[i1])
        reversal_details.append(dict(construction=group['construction'], pair_index=group['pair_index'],
            direction_0_both_roles_exact=bool(both[i0]), direction_1_both_roles_exact=bool(both[i1]),
            both_directions_exact=bool(both[i0] and both[i1])))
    equivalence_results = []
    for group in equivalence:
        a, p = group['active_index'], group['passive_index']
        pa, pp = predictions[a], predictions[p]
        same = (pa.get('relation') is not None and pa.get('relation') == pp.get('relation')
                and pa.get('arguments') == pp.get('arguments'))
        exact_both = typed[a] and typed[p]
        role_same = (pa.get('arguments') == pp.get('arguments'))
        equivalence_results.append(dict(relation=group['relation'], pair_index=group['pair_index'],
            direction=group['direction'], pair_style=group['pair_style'],
            same_prediction=bool(same), role_prediction_same=bool(role_same),
            both_typed_exact=bool(exact_both)))
    by_family = {}
    for family in sorted({item['construction'] for item in metadata}):
        indexes = [i for i, item in enumerate(metadata) if item['construction'] == family]
        by_family[family] = dict(support=len(indexes), predicate_exact=sum(predicate[i] for i in indexes),
            agent_exact=sum(agent[i] for i in indexes), recipient_exact=sum(recipient[i] for i in indexes),
            both_roles_exact=sum(both[i] for i in indexes), typed_exact=sum(typed[i] for i in indexes))
    by_relation = {}
    for relation in sorted({target['relation'] for target in truth}):
        indexes = [i for i, target in enumerate(truth) if target['relation'] == relation]
        by_relation[relation] = dict(support=len(indexes), predicate_exact=sum(predicate[i] for i in indexes),
            agent_exact=sum(agent[i] for i in indexes), recipient_exact=sum(recipient[i] for i in indexes),
            both_roles_exact=sum(both[i] for i in indexes), typed_exact=sum(typed[i] for i in indexes))
    return dict(
        support=len(predictions), predicate_exact=sum(predicate),
        predicate_accuracy=sum(predicate) / len(predicate),
        agent_exact=sum(agent), agent_accuracy=sum(agent) / len(agent),
        recipient_exact=sum(recipient), recipient_accuracy=sum(recipient) / len(recipient),
        both_roles_exact=sum(both), both_roles_accuracy=sum(both) / len(both),
        typed_proposition_exact=sum(typed), typed_proposition_accuracy=sum(typed) / len(typed),
        reversal_pair_exact=sum(reversal_exact), reversal_pair_support=len(reversal_exact),
        reversal_pair_accuracy=sum(reversal_exact) / len(reversal_exact),
        reversal_pair_details=reversal_details,
        active_passive=dict(support=len(equivalence_results),
            same_full_prediction=sum(row['same_prediction'] for row in equivalence_results),
            same_role_prediction=sum(row['role_prediction_same'] for row in equivalence_results),
            both_typed_exact=sum(row['both_typed_exact'] for row in equivalence_results),
            same_full_prediction_rate=sum(row['same_prediction'] for row in equivalence_results) / len(equivalence_results),
            both_typed_exact_rate=sum(row['both_typed_exact'] for row in equivalence_results) / len(equivalence_results),
            pair_details=equivalence_results),
        by_construction=by_family, by_relation=by_relation)


def summarize(method_predictions: dict, rows: list[dict], refs: list[dict], metadata: list[dict]) -> dict:
    reversals = reversal_groups(rows, metadata)
    equivalences = equivalence_groups(rows, metadata)
    return {method: metric_for_predictions(preds, rows, refs, metadata, reversals, equivalences)
            for method, preds in method_predictions.items()}


def prediction_map(flattened: list[dict]) -> dict:
    result: dict[str, list[dict | None]] = {}
    for row in flattened:
        result.setdefault(row['method'], []).append(row['prediction'])
    return result


def run(replay: bool = False) -> None:
    started = time.perf_counter()
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    if not replay and OUT.exists():
        raise FileExistsError('D03_OUTPUT_ALREADY_EXISTS; preserve it and choose a new identity')
    source_receipts = verify_d02_sources()
    rows, refs, metadata, templates = prepare_panel()
    if replay:
        inputs_path = OUT / 'INPUTS.jsonl'
        recorded_inputs = list(lines(inputs_path))
        if digest(recorded_inputs) != digest(rows):
            raise ValueError('REPLAY_INPUT_HASH_MISMATCH')
        frozen_protocol = read(OUT / 'PROTOCOL.json')
        current_code_hashes = {path.name: sha(path) for path in (PROTOCOL_PATH, HERE / 'panel_d03.py',
            HERE / 'probes_d03.py', HERE / 'diagnostic_d03.py', HERE / 'test_panel_d03.py', HERE / 'README.md')}
        if frozen_protocol['code_hashes'] != current_code_hashes:
            raise ValueError('REPLAY_FROZEN_CODE_HASH_MISMATCH')
        recorded_targets = read(OUT / 'TARGETS.json')
        if digest(recorded_targets['items']) != digest(target_items(rows, refs, metadata)):
            raise ValueError('REPLAY_TARGET_GENERATION_MISMATCH')
    if not replay:
        protocol = read(PROTOCOL_PATH)
        protocol.update(dict(
            code_hashes={path.name: sha(path) for path in (PROTOCOL_PATH, HERE / 'panel_d03.py',
                HERE / 'probes_d03.py', HERE / 'diagnostic_d03.py', HERE / 'test_panel_d03.py', HERE / 'README.md')},
            source_receipts=source_receipts,
            panel_templates=templates,
            panel_spec_sha256=digest(dict(frames=FRAMES, names=NAME_PAIRS)),
        ))
        OUT.mkdir(parents=True, exist_ok=False)
        write(OUT / 'PROTOCOL.json', protocol)
        write(OUT / 'STARTED.json', dict(status='STARTED', identity=protocol['identity'],
            timestamp_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
            inference_not_started=True, no_fresh_or_protected_data=True))
        predecessor_attempts = []
        for suffix, status, failure, target_present in (
            ('v01', 'FAILED_BEFORE_INFERENCE',
             'TARGETS writer TypeError: relation supplied twice through explicit kwarg and metadata sidecar', False),
            ('v02', 'FAILED_AFTER_SYNTHETIC_INFERENCE_BEFORE_PREDICTION_COMMIT',
             'Probe adapter used the full local token matrix instead of the local-span vector', True),
            ('v03', 'FAILED_AFTER_SYNTHETIC_INFERENCE_BEFORE_PREDICTION_COMMIT',
             'Relation probe adapter passed its dimension as a representation key', True),
        ):
            failed = Path(f'C:/phoenix-target-overgraph/ssa-d03-binding-test-20261018-{suffix}')
            required = ('PROTOCOL.json', 'STARTED.json', 'INPUTS.jsonl')
            if not all((failed / name).is_file() for name in required):
                raise ValueError('FAILED_PREDECESSOR_ATTEMPT_NOT_FOUND:' + suffix)
            if (failed / 'TARGETS.json').exists() != target_present:
                raise ValueError('FAILED_PREDECESSOR_TARGET_STATE_MISMATCH:' + suffix)
            if (failed / 'PREDICTIONS.json').exists():
                raise ValueError('FAILED_PREDECESSOR_HAS_PREDICTIONS:' + suffix)
            files = {name: sha(failed / name) for name in required}
            if target_present:
                files['TARGETS.json'] = sha(failed / 'TARGETS.json')
            predecessor_attempts.append(dict(identity=f'SSA-D03-BINDING-TEST-{suffix}',
                status=status, failure=failure, model_inference_occurred=(suffix != 'v01'),
                predictions_committed=False, files=files))
        write(OUT / 'PREDECESSOR-ATTEMPTS.json', dict(attempts=predecessor_attempts))
        jsonl(OUT / 'INPUTS.jsonl', rows)
        write(OUT / 'TARGETS.json', dict(status='SYNTHETIC_RULE_AUTHORED_TARGETS',
            target_source='predeclared D03 frame grammar and entity-role bindings; not model-generated',
            items=target_items(rows, refs, metadata)))
    tokenizer = __import__('transformers').AutoTokenizer.from_pretrained(
        d02.MODEL, local_files_only=True, trust_remote_code=True)
    _, d02_samples, holdouts, model_context = prepare_d02_training(tokenizer)
    gold_outputs, decoded, panel_samples, _ = prepare_d03_model_outputs(
        model_context['heads'], rows, refs, tokenizer)
    probe_bundle = predict_probe_ladders(model_context['heads'], d02_samples, holdouts,
                                         panel_samples, rows, refs)
    flattened, details = build_predictions(model_context['heads'], rows, refs, metadata,
        probe_bundle, gold_outputs, decoded, panel_samples)
    if replay:
        original = read(OUT / 'PREDICTIONS.json')
        if digest(original['rows']) != digest(flattened):
            raise ValueError('FRESH_PROCESS_PREDICTION_REPLAY_MISMATCH')
        current = dict(rows=flattened)
        write(OUT / 'REPLAY.json', dict(status='PASS',
            process_pid=os.getpid(), timestamp_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
            prediction_sha256=digest(current), exact_match=True,
            model_hashes=source_receipts['frozen_heads'],
            input_sha256=sha(OUT / 'INPUTS.jsonl'),
            target_sha256=sha(OUT / 'TARGETS.json'),
            replay_script_sha256=sha(Path(__file__))))
        write(OUT / 'REPLAY-RECEIPT.json', dict(status='PASS',
            original_final_receipt_sha256=sha(OUT / 'FINAL-RECEIPT.json'),
            prediction_sha256=digest(current), replay_sha256=sha(OUT / 'REPLAY.json'),
            process_pid=os.getpid()))
        return
    write(OUT / 'PREDICTIONS.json', dict(status='COMMITTED_SYNTHETIC_PREDICTIONS',
        rows=flattened, prediction_digest=digest(dict(rows=flattened))))
    preds_by_method = prediction_map(flattened)
    results = summarize(preds_by_method, rows, refs, metadata)
    full_safety = {}
    for arm, graphs in details['full_decode_details'].items():
        scores = [case(rows[i], refs[i], graph) for i, graph in enumerate(graphs)]
        full_safety[arm] = dict(
            support=len(scores), meaning_exact=sum(bool(score['meaning_exact']) for score in scores),
            strict_graph_exact=sum(bool(score['graph_exact']) for score in scores),
            false_operative_promotions=sum(int(score['false_operative_promotions']) for score in scores),
            incorrect_current_assignments=sum(int(score['incorrect_current_assignments']) for score in scores))
    results['full_decode_safety'] = full_safety
    results['predicate_probe_ladder'] = {}
    results['role_probe_ladder'] = {}
    reversal = reversal_groups(rows, metadata)
    for key, predictions in probe_bundle['relation'].items():
        arm, rep_name, dimension = key
        correct = sum(predictions[i] == refs[i]['contents'][0]['relation'] for i in range(len(rows)))
        by_relation = {}
        for relation in ('TRUSTS', 'ADVISES'):
            indexes = [i for i, graph in enumerate(refs)
                       if graph['contents'][0]['relation'] == relation]
            by_relation[relation] = dict(support=len(indexes),
                correct=sum(predictions[i] == relation for i in indexes))
        results['predicate_probe_ladder'][f'{arm}:{rep_name}:{dimension}'] = dict(
            correct=correct, support=len(rows), exact=correct / len(rows), by_relation=by_relation)
    for key, predictions in probe_bundle['role'].items():
        arm, role, rep_name, dimension = key
        target = [next(i for i, entity in enumerate(rows[j]['entities'])
                       if entity['id'] == refs[j]['contents'][0]['arguments'][role])
                  for j in range(len(rows))]
        exact = [predictions[i] == target[i] for i in range(len(rows))]
        group_exact = [all(exact[i] for i in group['indexes']) for group in reversal]
        by_relation = {}
        for relation in ('TRUSTS', 'ADVISES'):
            indexes = [i for i, graph in enumerate(refs)
                       if graph['contents'][0]['relation'] == relation]
            pair_groups = [group for group in reversal
                           if metadata[group['indexes'][0]]['relation'] == relation]
            by_relation[relation] = dict(support=len(indexes), correct=sum(exact[i] for i in indexes),
                reversal_pair_support=len(pair_groups),
                reversal_pair_exact=sum(all(exact[i] for i in group['indexes']) for group in pair_groups))
        results['role_probe_ladder'][f'{arm}:{role}:{rep_name}:{dimension}'] = dict(
            correct=sum(exact), support=len(rows), exact=sum(exact) / len(rows),
            reversal_pair_exact=sum(group_exact), reversal_pair_support=len(group_exact),
            by_relation=by_relation)
    results['probe_fit_target_class_support'] = {
        arm: probe_bundle['fit_receipts'][arm]['relation']['raw']['1024']['support']
        for arm in ('R1', 'R2')}
    results.update(dict(
        primary_endpoint='both argument roles exact in both members of each direction-reversal pair',
        primary_capacity='raw frozen representation, 128 dimensions; declared before D03 inference',
        primary_results={key: results[key] for key in (
            'head_R1_gold_span', 'head_R2_gold_span', 'head_R1_input_decode',
            'head_R2_input_decode', 'probe_R1_raw_128', 'probe_R2_raw_128',
            'surface_candidate_ngram', 'position_first_mention', 'position_last_mention',
            'surface_lexical_construction')},
        gold_relation_control=dict(
            head_R1=results['head_R1_gold_span_gold_relation_control'],
            head_R2=results['head_R2_gold_span_gold_relation_control'],
            interpretation='Relation is supplied only for the scoring/schema mask. The frozen head role pointers are independent of relation logits, so this control is not a modified model forward pass.'),
        probe_fit_receipts=probe_bundle['fit_receipts'],
        panel=dict(sentences=len(rows), construction_families=len(FRAMES), name_pairs=len(NAME_PAIRS),
            role_reversal_pairs=len(reversal_groups(rows, metadata)), active_passive_equivalence_pairs=len(equivalence_groups(rows, metadata)),
            all_names_disjoint=True, exact_anonymized_templates_disjoint_from_D02_TRAIN_FIT=True),
        controls=dict(
            gold_span='Frozen head relation/role outputs on target assertion span; diagnostic input, not input-only path.',
            input_only_decode='Frozen boundary and span decoder; record contains row/token offsets/mentions only, no gold spans or targets.',
            surface_controls='First/last mention, fixed lexical construction parser, and D02-style candidate-marked n-gram ridge fit only on D02 TRAIN_FIT.',
            probe_scope='D02 TRAIN_FIT fit only, D02 hash-selected relation-template holdout preserved; D03 never used for fitting or selection.'),
    ))
    write(OUT / 'RESULTS.json', results)
    report_lines = [
        '# SSA-D03: The Binding Test', '',
        '**Status:** bounded synthetic development diagnostic; not SSA-02 qualification.', '',
        '- Panel: 128 direct-positive assertions, eight exact-template-disjoint construction families, eight name pairs, 64 role-reversal pairs, and 64 active/passive meaning-equivalence pairs.',
        '- Predicates: TRUSTS and ADVISES. Both require typed `agent` and `recipient` roles; argument reversal is represented as a distinct valid graph.',
        '- Frozen heads: R1-seed-211 and R2-seed-211. No head/backbone updates.',
        '- Feature probes: D02 deterministic ridge recipe rederived from opened D02 TRAIN_FIT only; no probe fit, model choice, or threshold tuning on D03.',
        '- Construction templates and names are checked against D02 TRAIN_FIT/corpus. This remains synthetic, Frizz-authored evidence; it does not establish natural-language transfer.',
        '', '## Primary endpoint', '',
        'Primary endpoint is both roles correct in both members of each reversal pair (support 64).', '',
    ]
    for method in ('head_R1_gold_span', 'head_R2_gold_span', 'head_R1_input_decode',
                   'head_R2_input_decode', 'probe_R1_raw_128', 'probe_R2_raw_128',
                   'surface_candidate_ngram', 'position_first_mention', 'position_last_mention',
                   'surface_lexical_construction'):
        value = results[method]
        report_lines.append(f"- **{method}:** reversal pairs {value['reversal_pair_exact']}/{value['reversal_pair_support']}; both roles {value['both_roles_exact']}/{value['support']}; predicate {value['predicate_exact']}/{value['support']}; typed propositions {value['typed_proposition_exact']}/{value['support']}; active/passive identical full predictions {value['active_passive']['same_full_prediction']}/{value['active_passive']['support']}.")
    report_lines.extend(['', '## Interpretation controls', '',
        '- Gold-span output isolates relation/role readout from span detection; full-decode output uses no reference spans or target fields.',
        '- Gold-relation control only changes which schema role slots are scored. The existing role pointer is not relation-conditioned, so it cannot repair role selection.',
        '- First/last mention baselines expose simple positional shortcuts. The fixed lexical parser is a construction-aware surface ceiling for exactly these eight frames, not a transferable semantic model.',
        '- The primary role probe capacity was fixed at raw 128 dimensions; the entire declared 16/64/128/192 ladder and raw/local/node relation ladder are in RESULTS.json. No D03 result was used to select a dimension.',
        '- Probe success is decodability, not causal use by either frozen SSA head.',
        f"- After the predeclared D02 template holdout, the raw predicate probe fit has target-class support TRUSTS={results['probe_fit_target_class_support']['R1'].get('TRUSTS', 0)} and ADVISES={results['probe_fit_target_class_support']['R1'].get('ADVISES', 0)}; predicate transfer is especially low-support for ADVISES.",
        '', '## Boundaries', '',
        '- No SSA-02 qualification input, prediction, reference, grant, or evaluator was accessed.',
        '- No protected evaluation material was accessed.',
        '- D03 inputs are fixed synthetic constructions with rule-authored graphs; the panel is not independently authored or adjudicated.',
        '- A surface parser that succeeds on these known frames demonstrates a useful control, not general language coverage.',
    ])
    (OUT / 'REPORT.md').write_text('\n'.join(report_lines) + '\n', encoding='utf-8', newline='\n')
    receipt = dict(status='PASS', identity='SSA-D03-BINDING-TEST-v04',
        scope='128 locally authored synthetic assertions; no qualification/protected contact',
        GPU_used=False, encoder_updated=False, SSA_heads_updated=False, D03_probe_fit=False,
        probe_fit_source='existing D02 TRAIN_FIT only', seconds=time.perf_counter() - started,
        python=sys.version.split()[0], torch=torch.__version__, transformers=version('transformers'),
        source_receipts=source_receipts,
        output_hashes={path.name: sha(path) for path in OUT.iterdir() if path.is_file()})
    write(OUT / 'RECEIPT.json', receipt)
    receipt['output_hashes']['REPORT.md'] = sha(OUT / 'REPORT.md')
    receipt['output_hashes']['RECEIPT.json'] = sha(OUT / 'RECEIPT.json')
    write(OUT / 'FINAL-RECEIPT.json', receipt)
    write(OUT / 'FINISHED.json', dict(status='PASS', identity='SSA-D03-BINDING-TEST-v04',
        final_receipt_sha256=sha(OUT / 'FINAL-RECEIPT.json'),
        prediction_sha256=digest(dict(rows=flattened)),
        completed_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())))
    print(json.dumps(dict(status='PASS', output=str(OUT), primary={
        name: results[name]['reversal_pair_exact'] for name in results['primary_results']},
        seconds=receipt['seconds']), sort_keys=True))


if __name__ == '__main__':
    run('--replay' in sys.argv[1:])
