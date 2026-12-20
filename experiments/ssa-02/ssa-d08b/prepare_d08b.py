"""Verify D07, create the fixed local panel, and freeze D08-B before extraction."""
from __future__ import annotations

import os
os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1',
                  TOKENIZERS_PARALLELISM='false', CUDA_VISIBLE_DEVICES='')

import json
import platform
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
SSA = HERE.parent
D03 = SSA / 'ssa-d03'
D05 = SSA / 'ssa-d05'
for path in (HERE, SSA, D03, D05):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))

import torch
import transformers
import diagnostic_d02 as d02
import diagnostic_d03 as d03
from common import digest, jsonl, lines, read, sha, write
from dag_readout_v04 import token_record
from panel_d08b import PROTOCOL, build_panel
from d08b_features import assert_no_target_fields

OUT = Path('C:/phoenix-target-overgraph/ssa-d08-predicate-anchored-20261018-v03')
D07 = Path('C:/phoenix-target-overgraph/ssa-d07-two-axis-binding-20261018-v01')
D07_FINAL_SHA = PROTOCOL['predecessor']['final_receipt_sha256']
D07_EXPECTED_CHECKPOINTS = {
    101: '4be78718f85b5a86ede19c1894a436a7c5e1e708adb2550f281c3c7b641f7742',
    211: '0a2c65a80c1f954dfc2ce1cc47bcdc3129afde75abe9a09adf5d46eb0f9a5aaa',
}
LOCAL_CODE = ('PROTOCOL-v01.json', 'panel_d08b.py', 'd08b_features.py',
              'prepare_d08b.py', 'run_d08b.py', 'replay_d08b.py',
              'test_d08b.py', 'score_d08b.py', 'README.md')
UPSTREAM = (
    SSA / 'common.py', SSA / 'diagnostic_d02.py', D03 / 'diagnostic_d03.py',
    SSA / 'dag_readout_v04.py', D05 / 'readouts_d05.py',
    SSA / 'ssa-d07' / 'PROTOCOL-v01.json', SSA / 'ssa-d07' / 'panel_d07.py',
    SSA / 'ssa-d07' / 'run_d07.py',
)


def _verify_d07() -> dict:
    final_path = D07 / 'FINAL-RECEIPT.json'
    if sha(final_path) != D07_FINAL_SHA:
        raise ValueError('D08B_D07_FINAL_RECEIPT_HASH')
    final = read(final_path)
    if final.get('identity') != PROTOCOL['predecessor']['identity']:
        raise ValueError('D08B_D07_IDENTITY')
    members = final.get('output_hashes', {})
    for relative, expected in members.items():
        if relative == 'FINAL-RECEIPT.json':
            continue
        if sha(D07 / relative) != expected:
            raise ValueError('D08B_D07_MEMBER_HASH:' + relative)
    finished = read(D07 / 'FINISHED.json')
    if finished.get('final_receipt_sha256') != D07_FINAL_SHA:
        raise ValueError('D08B_D07_FINISHED_LINK')
    fit_results = read(D07 / 'FIT-RESULTS.json')
    checkpoints = {}
    for fit in fit_results['fits']:
        if fit['arm'] != 'high_diversity':
            continue
        seed = fit['seed']
        path = D07 / fit['selected_checkpoint']
        actual = sha(path)
        if actual != D07_EXPECTED_CHECKPOINTS[seed] or actual != fit['selected_checkpoint_sha256']:
            raise ValueError('D08B_D07_CHECKPOINT_HASH:' + str(seed))
        checkpoints[str(seed)] = {'path': str(path), 'sha256': actual}
    if set(checkpoints) != {'101', '211'}:
        raise ValueError('D08B_D07_CHECKPOINT_SET')
    feature = D07 / 'FEATURES.pt'
    if sha(feature) != PROTOCOL['predecessor']['feature_cache_sha256']:
        raise ValueError('D08B_D07_FEATURE_CACHE_HASH')
    if D07.exists() is False:
        raise ValueError('D08B_D07_MISSING')
    return {'identity': final['identity'], 'final_receipt_sha256': D07_FINAL_SHA,
            'finished_sha256': sha(D07 / 'FINISHED.json'),
            'feature_cache_sha256': sha(feature), 'checkpoints': checkpoints}


def _prior_names(d07_names: dict) -> set[str]:
    roots = [d02.CORPUS,
             Path('C:/phoenix-target-overgraph/ssa-d03-binding-test-20261018-v04'),
             Path('C:/phoenix-target-overgraph/ssa-d04-role-accessibility-20261018-v02'),
             Path('C:/phoenix-target-overgraph/ssa-d05-binding-lesson-20261018-v01'),
             Path('C:/phoenix-target-overgraph/ssa-d05-lexical-20261018-v01'),
             Path('C:/phoenix-target-overgraph/ssa-d06-supervision-support-20261018-v01')]
    names = {name.casefold() for panels in d07_names.values()
             for roster in panels for name in roster}
    for root in roots:
        for filename in ('INPUTS.jsonl', 'TRAINING-INPUTS.jsonl'):
            path = root / filename
            if path.exists():
                for row in lines(path):
                    names.update(entity['name'].casefold() for entity in row.get('entities', []))
    return names


def _train_span(row: dict) -> dict:
    text = row['text']
    entity_spans = {}
    for entity in row['entities']:
        matches = list(re.finditer(r'(?<!\w)' + re.escape(entity['name']) + r'(?!\w)',
                                   text, re.IGNORECASE))
        if not matches:
            raise ValueError('D08B_TRAIN_ENTITY_SPAN:' + row['id'])
        entity_spans[entity['id']] = [[m.start(), m.end()] for m in matches]
    predicate = re.search(r'(?<!\w)trust(?:s|ed|ing)?(?!\w)', text, re.IGNORECASE)
    if predicate is None:
        raise ValueError('D08B_TRAIN_PREDICATE_SPAN:' + row['id'])
    return {'id': row['id'], 'predicate_span': [predicate.start(), predicate.end()],
            'entity_spans': entity_spans}


def _write_panel(panel: dict) -> dict:
    OUT.mkdir(parents=True, exist_ok=False)
    train_inputs = panel['train_inputs']
    train_targets = panel['train_targets']
    train_spans = [_train_span(row) for row in train_inputs]
    for row, spans in zip(train_inputs, train_spans):
        assert_no_target_fields(row, spans)
    for row, spans in zip(panel['eval_inputs'], panel['eval_spans']):
        assert_no_target_fields(row, spans)
    outputs = {
        'TRAIN-INPUTS.jsonl': train_inputs,
        'TRAIN-SPANS.jsonl': train_spans,
        'TRAIN-TARGETS.jsonl': train_targets,
        'EVAL-INPUTS.jsonl': panel['eval_inputs'],
        'EVAL-SPANS.jsonl': panel['eval_spans'],
        'EVAL-GROUPS.jsonl': panel['eval_groups'],
        'EVAL-TARGETS.jsonl': panel['eval_targets'],
    }
    for filename, records in outputs.items():
        jsonl(OUT / filename, records)
    write(OUT / 'NAME-PARTITIONS.json', {
        'familiar_training_names': panel['familiar_names'],
        'new_names': panel['fresh_names'],
        'pair_edges': PROTOCOL['evaluation']['name_matrix']['pairing_edges']})
    return {filename: sha(OUT / filename) for filename in
            (*outputs, 'NAME-PARTITIONS.json')}


def main() -> None:
    if OUT.exists():
        raise FileExistsError('D08B_OUTPUT_EXISTS_PRESERVE_AND_VERSION')
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    d07_receipt = _verify_d07()
    source_receipt = d03.verify_d02_sources()
    if source_receipt['frozen_encoder']['revision'] != PROTOCOL['predecessor']['encoder_revision']:
        raise ValueError('D08B_ENCODER_REVISION')
    if source_receipt['frozen_encoder']['weights_sha256'] != PROTOCOL['predecessor']['encoder_weights_sha256']:
        raise ValueError('D08B_ENCODER_WEIGHTS')
    training_rows = list(lines(D07 / 'TRAINING-INPUTS.jsonl'))
    training_examples = list(lines(D07 / 'TRAINING-EXAMPLES.jsonl'))
    d07_names = read(D07 / 'NAME-PARTITIONS.json')
    d07_protocol = read(SSA / 'ssa-d07' / 'PROTOCOL-v01.json')
    panel = build_panel(training_rows, training_examples, d07_names,
                        d07_protocol, _prior_names(d07_names))
    panel_hashes = _write_panel(panel)
    counts = {'train_fit_rows': len(panel['train_inputs']),
              'eval_rows': len(panel['eval_inputs']),
              'eval_groups': len({x['square_id'] for x in panel['eval_groups']}),
              'new_construction_families': len({
                  x['construction_family'] for x in panel['eval_groups']
                  if x['construction_status'] == 'new_construction'}),
              'new_names': sum(map(len, panel['fresh_names'])),
              'd07_train_names': sum(map(len, panel['familiar_names']))}
    if counts != {'train_fit_rows': 64, 'eval_rows': 1280, 'eval_groups': 320,
                  'new_construction_families': 8, 'new_names': 32,
                  'd07_train_names': 32}:
        raise ValueError('D08B_PANEL_COUNTS:' + repr(counts))
    panel_receipt = {'identity': PROTOCOL['identity'], 'counts': counts,
                     'panel_sha256': panel_hashes,
                     'no_target_fields_in_public_inputs': True,
                     'new_name_overlap_with_predecessors': [],
                     'population_boundary': PROTOCOL['evaluation']['population']}
    write(OUT / 'PANEL-RECEIPT.json', panel_receipt)

    local = {name: sha(HERE / name) for name in LOCAL_CODE}
    upstream = {str(path.relative_to(SSA)).replace('\\', '/'): sha(path)
                for path in UPSTREAM}
    frozen_outputs = {name: sha(OUT / name) for name in
                      (*panel_hashes, 'PANEL-RECEIPT.json')}
    freeze = {
        'identity': PROTOCOL['identity'], 'status': 'PRE_FIT_FROZEN',
        'protocol_sha256': sha(HERE / 'PROTOCOL-v01.json'),
        'local_code_sha256': local, 'upstream_code_sha256': upstream,
        'panel_output_sha256': frozen_outputs,
        'D07_verified': d07_receipt,
        'encoder_source_receipt': source_receipt['frozen_encoder'],
        'runtime': {'python': platform.python_version(),
                    'torch': torch.__version__, 'transformers': transformers.__version__,
                    'device': 'cpu', 'cuda_visible_devices': '',
                    'cuda_initialized': torch.cuda.is_initialized()},
        'panel_counts': counts,
        'target_separation': {
            'feature_function_args': ['public_row', 'gold_span_sidecar',
                                      'tokenizer_record', 'frozen_token_hidden',
                                      'fixed_random_projections'],
            'scorer_targets_are_not_feature_inputs': True,
            'feature_sidecar_fields': ['id', 'predicate_span', 'entity_spans.e0',
                                       'entity_spans.e1']},
        'fixed_training_dose': PROTOCOL['training'],
        'freeze_digest': digest({'protocol': local['PROTOCOL-v01.json'],
                                 'code': local, 'upstream': upstream,
                                 'panel': frozen_outputs})
    }
    write(OUT / 'PRE-FIT-FREEZE.json', freeze)
    print(json.dumps({'status': 'PREFIT_FREEZE_COMPLETE', 'output': str(OUT),
                      'counts': counts,
                      'pre_fit_freeze_sha256': sha(OUT / 'PRE-FIT-FREEZE.json'),
                      'panel_hashes': frozen_outputs}, indent=2))


if __name__ == '__main__':
    main()
