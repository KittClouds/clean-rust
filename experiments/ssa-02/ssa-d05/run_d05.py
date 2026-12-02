"""Run or fresh-process replay the bounded SSA-D05 binding lesson."""
from __future__ import annotations

import json
import os
import platform
import sys
import time
from collections import defaultdict
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1',
                  TOKENIZERS_PARALLELISM='false', CUDA_VISIBLE_DEVICES='')
sys.dont_write_bytecode = True

import torch

HERE = Path(__file__).resolve().parent
SSA = HERE.parent
D03 = SSA / 'ssa-d03'
D04 = SSA / 'ssa-d04'
for path in (HERE, SSA, D03, D04):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))

import diagnostic_d02 as d02
import diagnostic_d03 as d03
from common import digest, jsonl, lines, read, sha, write
from dag_readout_v04 import token_record
from panel_d03 import REFERENCE_TIME as D03_REFERENCE_TIME
from panel_d05 import PROTOCOL as PANEL_PROTOCOL, build_panel, verify_panel_shape
from readouts_d05 import (FEATURE_WIDTH, fit_one_epoch, make_optimizer, make_projections,
                          new_model, ordered_pair_features, pair_scores, predict_classes,
                          text_context)

OUT = Path('C:/phoenix-target-overgraph/ssa-d05-binding-lesson-20261018-v01')
D03_OUT = Path('C:/phoenix-target-overgraph/ssa-d03-binding-test-20261018-v04')
D04_OUT = Path('C:/phoenix-target-overgraph/ssa-d04-role-accessibility-20261018-v02')
PROTOCOL_PATH = HERE / 'PROTOCOL-v01.json'
CODE_FILES = (
    'PROTOCOL-v01.json', 'panel_d05.py', 'readouts_d05.py', 'run_d05.py',
    'test_panel_d05.py', 'test_readouts_d05.py', 'test_metrics_d05.py',
)
FROZEN_UPSTREAM = (
    SSA / 'diagnostic_d02.py', SSA / 'common.py', SSA / 'registry_v02.py',
    SSA / 'graph.py', SSA / 'graph_v02.py', SSA / 'graph_v03.py', SSA / 'graph_v04.py',
    SSA / 'readout.py', SSA / 'dag_readout_v04.py',
    D03 / 'diagnostic_d03.py', D03 / 'probes_d03.py', D03 / 'panel_d03.py',
    D04 / 'PROTOCOL-v03.json',
)


def _verify_sealed_dir(root: Path, expected_final_sha: str, expected_identity: str) -> dict:
    final_path = root / 'FINAL-RECEIPT.json'
    if sha(final_path) != expected_final_sha:
        raise ValueError('D05_PREDECESSOR_FINAL_RECEIPT_HASH:' + str(root))
    final = read(final_path)
    if final.get('identity') != expected_identity:
        raise ValueError('D05_PREDECESSOR_IDENTITY:' + str(root))
    for name, expected in final.get('output_hashes', {}).items():
        if name == 'FINAL-RECEIPT.json':
            continue
        if sha(root / name) != expected:
            raise ValueError('D05_PREDECESSOR_MEMBER_HASH:' + name)
    finished = read(root / 'FINISHED.json')
    if finished.get('final_receipt_sha256') != expected_final_sha:
        raise ValueError('D05_PREDECESSOR_FINISHED_MISMATCH:' + str(root))
    return dict(path=str(root), final_receipt_sha256=expected_final_sha,
                results_sha256=sha(root / 'RESULTS.json') if (root / 'RESULTS.json').exists() else None,
                predictions_sha256=sha(root / 'PREDICTIONS.json') if (root / 'PREDICTIONS.json').exists() else None,
                finished_sha256=sha(root / 'FINISHED.json'))


def _upstream_receipts() -> dict:
    protocol = read(PROTOCOL_PATH)
    d02 = d03.verify_d02_sources()
    d03_receipt = _verify_sealed_dir(D03_OUT,
        protocol['predecessors']['D03_final_receipt_sha256'], 'SSA-D03-BINDING-TEST-v04')
    d04_receipt = _verify_sealed_dir(D04_OUT,
        protocol['predecessors']['D04_final_receipt_sha256'], 'SSA-D04-ROLE-ACCESSIBILITY-v03')
    if d04_receipt['results_sha256'] != protocol['predecessors']['D04_results_sha256']:
        raise ValueError('D05_D04_RESULTS_HASH_MISMATCH')
    if d04_receipt['predictions_sha256'] != protocol['predecessors']['D04_predictions_sha256']:
        raise ValueError('D05_D04_PREDICTIONS_HASH_MISMATCH')
    model = d02['frozen_encoder']
    if model['revision'] != protocol['predecessors']['frozen_encoder_revision']:
        raise ValueError('D05_ENCODER_REVISION_MISMATCH')
    if model['weights_sha256'] != protocol['predecessors']['frozen_encoder_weights_sha256']:
        raise ValueError('D05_ENCODER_WEIGHT_HASH_MISMATCH')
    return dict(D02=d02, D03=d03_receipt, D04=d04_receipt,
                upstream_code={str(path): sha(path) for path in FROZEN_UPSTREAM})


def _code_receipts() -> dict[str, str]:
    return {name: sha(HERE / name) for name in CODE_FILES}


def _direct_positive(sample: dict, graph: dict) -> bool:
    if sample['part'] != 'TRAIN_FIT' or sample['relation'] != 'TRUSTS':
        return False
    if not {'agent', 'recipient'} <= set(sample['entity_targets']):
        return False
    operators = graph['operators']
    contents = graph['contents']
    if len(operators) != 1 or len(contents) != 1:
        return False
    operator = operators[0]
    content = contents[0]
    return (operator['type'] == 'ASSERT' and operator['operator_time'] == 'PRESENT'
            and operator['proposition_time'] == 'PRESENT'
            and operator['target'] == content['id']
            and content['relation'] == 'TRUSTS'
            and len(graph['roots']) == 1 and graph['roots'][0] == operator['id'])


def _minimal_input(row_id: str, text: str, agent_name: str,
                   recipient_name: str) -> dict:
    return dict(
        id=row_id, text=text, source_span=[0, len(text)],
        reference_time={'value': D03_REFERENCE_TIME,
                        'provenance': 'PUBLIC_INPUT_METADATA'},
        entities=[
            {'id': 'agent-a', 'name': agent_name, 'type': 'agent', 'aliases': []},
            {'id': 'agent-b', 'name': recipient_name, 'type': 'agent', 'aliases': []},
        ],
        completeness={},
    )


def _training_rows(samples: list[dict], graphs: dict[str, dict], holdouts: dict) -> tuple[list[dict], dict]:
    broad = [sample for sample in samples if sample['part'] == 'TRAIN_FIT'
             and sample['relation'] == 'TRUSTS'
             and sample['template'] != holdouts['TRUSTS']
             and {'agent', 'recipient'} <= set(sample['entity_targets'])]
    selected = [sample for sample in broad if _direct_positive(sample, graphs[sample['row_id']])]
    if len(broad) != 22 or len(selected) != 8 or len({s['family'] for s in selected}) != 6:
        raise ValueError('D05_STRICT_TRAIN_SUPPORT_CHANGED')
    source_ids = {s['row_id'] for s in selected}
    if len(source_ids) != len(selected):
        raise ValueError('D05_DUPLICATE_SOURCE_EXAMPLE')
    examples: dict[str, list[dict]] = {'control': [], 'binding_lesson': []}
    for sample in selected:
        row = sample['row']
        target_agent = row['entities'][sample['entity_targets']['agent']]['name']
        target_recipient = row['entities'][sample['entity_targets']['recipient']]['name']
        active_original = f'{target_agent} trusts {target_recipient}.'
        active_reversed = f'{target_recipient} trusts {target_agent}.'
        passive_original = f'Trust in {target_recipient} is held by {target_agent}.'
        passive_reversed = f'Trust in {target_agent} is held by {target_recipient}.'
        views = {
            'control': [('active', active_original, 0), ('active', active_reversed, 1),
                        ('active_repeat', active_original, 0), ('active_repeat', active_reversed, 1)],
            'binding_lesson': [('active', active_original, 0), ('active_reversed', active_reversed, 1),
                               ('passive', passive_original, 0), ('passive_reversed', passive_reversed, 1)],
        }
        for arm, rows in views.items():
            for view_i, (form, text, target_class) in enumerate(rows):
                example_id = f'{arm}-{sample["row_id"]}-{view_i}'
                inp = _minimal_input(example_id, text, target_agent, target_recipient)
                examples[arm].append(dict(
                    id=example_id, source_id=sample['row_id'], source_family=sample['family'],
                    form=form, target_class=target_class, input=inp,
                ))
    for arm, rows in examples.items():
        if len(rows) != 32 or {item['target_class'] for item in rows} != {0, 1}:
            raise ValueError('D05_MATCHED_ARM_EXPOSURE:' + arm)
        if {item['source_family'] for item in rows} != {s['family'] for s in selected}:
            raise ValueError('D05_SOURCE_FAMILY_MISMATCH:' + arm)
    receipt = dict(broad_rows=len(broad), strict_direct_positive_rows=len(selected),
        source_families=sorted({s['family'] for s in selected}),
        source_ids=sorted(source_ids), presentations_per_arm={k: len(v) for k, v in examples.items()},
        source_rows_per_arm={k: len({r['source_id'] for r in v}) for k, v in examples.items()},
        family_counts={k: len({r['source_family'] for r in v}) for k, v in examples.items()},
        operator_selection='single root ASSERT, PRESENT/PRESENT, one TRUSTS content, no nested operators')
    return [*examples['control'], *examples['binding_lesson']], receipt


def _d02_validation(samples: list[dict]) -> list[dict]:
    result = [sample for sample in samples
              if sample['part'] == 'TRAIN_VAL' and sample['relation'] == 'TRUSTS'
              and {'agent', 'recipient'} <= set(sample['entity_targets'])]
    if len(result) != 18 or len({s['family'] for s in result}) != 3:
        raise ValueError('D05_TRAIN_VAL_SUPPORT_CHANGED')
    return result


def _tensor_pair_rows(rows: list[dict], keys: list[str], cache: dict[str, torch.Tensor],
                      projections: tuple[torch.Tensor, torch.Tensor]) -> tuple[torch.Tensor, torch.Tensor]:
    xs, ys = [], []
    for row in rows:
        record = row['record']
        hidden = cache[row['id']]
        ctx = text_context(hidden, record)
        xs.append(ordered_pair_features(ctx, hidden, record, projections))
        ys.append(int(row['target_class']))
    return torch.stack(xs), torch.tensor(ys, dtype=torch.long)


def _validation_rows(samples: list[dict], projections) -> tuple[torch.Tensor, list[dict]]:
    features, metadata = [], []
    for sample in samples:
        agent_i = sample['entity_targets']['agent']
        recipient_i = sample['entity_targets']['recipient']
        pair = ordered_pair_features(sample['raw'], sample['hidden'], sample['record'],
                                     projections, agent_i, recipient_i)
        features.append(pair)
        metadata.append(dict(id=sample['row_id'], family=sample['family'],
                             template=sample['template'], target_class=0))
    return torch.stack(features), metadata


def _fit_one(arm: str, seed: int, train_x: torch.Tensor, train_y: torch.Tensor,
             val_x: torch.Tensor, checkpoint_root: Path) -> tuple[dict, list[dict]]:
    model = new_model(seed)
    optimizer = make_optimizer(model)
    history = []
    best = None
    for epoch in range(1, 65):
        loss = fit_one_epoch(model, optimizer, train_x, train_y)
        train_exact = int((pair_scores(model, train_x).argmax(-1) == train_y).sum())
        if epoch % 4:
            history.append(dict(epoch=epoch, loss=loss, train_exact=train_exact))
            continue
        with torch.no_grad():
            val_pred = pair_scores(model, val_x).argmax(-1)
            val_exact = int((val_pred == 0).sum())
        checkpoint = dict(state_dict={k: v.detach().cpu().clone()
                                      for k, v in model.state_dict().items()},
                          epoch=epoch, validation_exact=val_exact,
                          validation_support=int(val_x.shape[0]))
        ckpt_path = checkpoint_root / f'epoch-{epoch:02d}.pt'
        torch.save(checkpoint, ckpt_path)
        history.append(dict(epoch=epoch, loss=loss, train_exact=train_exact,
                            train_support=int(train_y.numel()),
                            train_val_pair_exact=val_exact,
                            train_val_support=int(val_x.shape[0]),
                            checkpoint_sha256=sha(ckpt_path)))
        if best is None or val_exact > best['validation_exact']:
            best = dict(**checkpoint, path=str(ckpt_path), sha256=sha(ckpt_path))
    if best is None:
        raise ValueError('D05_NO_SELECTION_CHECKPOINT')
    best_path = checkpoint_root / 'BEST.pt'
    torch.save({key: best[key] for key in ('state_dict', 'epoch', 'validation_exact',
                                            'validation_support')}, best_path)
    model.load_state_dict(best['state_dict'], strict=True)
    receipt = dict(arm=arm, seed=seed, selected_epoch=best['epoch'],
        train_val_exact=best['validation_exact'], train_val_support=best['validation_support'],
        selection='highest exact D02 TRAIN_VAL ordered-pair accuracy; earliest checkpoint breaks ties',
        checkpoint=str(best_path.relative_to(OUT)).replace('\\', '/'), checkpoint_sha256=sha(best_path),
        parameter_count=sum(parameter.numel() for parameter in model.parameters()),
        training_presentations=int(train_y.numel()), train_exact_at_selected=int(
            (pair_scores(model, train_x).argmax(-1) == train_y).sum()))
    return dict(model=model, receipt=receipt), history


def _predictions(model: torch.nn.Linear, eval_rows: list[dict],
                 eval_features: torch.Tensor, targets: list[dict],
                 arm: str, seed: int) -> list[dict]:
    scores = pair_scores(model, eval_features).detach().cpu().double()
    predicted = scores.argmax(-1).tolist()
    result = []
    for row, target, score, choice in zip(eval_rows, targets, scores.tolist(), predicted):
        agent_id = 'agent-a' if choice == 0 else 'agent-b'
        recipient_id = 'agent-b' if choice == 0 else 'agent-a'
        result.append(dict(arm=arm, seed=seed, id=row['id'],
            predicted={'relation': 'TRUSTS', 'arguments': {'agent': agent_id,
                                                           'recipient': recipient_id}},
            expected={'relation': target['relation'], 'arguments': target['arguments']},
            predicted_class=choice,
            expected_class=0 if target['arguments']['agent'] == 'agent-a' else 1,
            scores=[float(value) for value in score]))
    return result


def _score_metrics(predictions: list[dict], targets: list[dict]) -> dict:
    target_by_id = {item['id']: item for item in targets}
    pred_by_id = {item['id']: item for item in predictions}
    rows = []
    for item_id, target in target_by_id.items():
        pred = pred_by_id[item_id]['predicted']['arguments']
        expected = target['arguments']
        rows.append(dict(id=item_id, square_id=target['square_id'],
            construction=target['construction'], voice=target['voice'],
            direction=target['direction'], agent_ok=pred['agent'] == expected['agent'],
            recipient_ok=pred['recipient'] == expected['recipient'],
            exact=pred == expected))
    square_groups: dict[str, list[dict]] = defaultdict(list)
    role_groups: dict[tuple[str, int], list[dict]] = defaultdict(list)
    reverse_groups: dict[tuple[str, str], list[dict]] = defaultdict(list)
    construction_groups: dict[str, list[dict]] = defaultdict(list)
    for row in rows:
        square_groups[row['square_id']].append(row)
        role_groups[(row['square_id'], row['direction'])].append(row)
        reverse_groups[(row['square_id'], row['voice'])].append(row)
        construction_groups[row['construction']].append(row)
    voice_consistency = []
    for key in sorted(role_groups):
        cells = role_groups[key]
        active = next(row for row in cells if row['voice'] == 'active')
        passive = next(row for row in cells if row['voice'] == 'passive')
        p_active = pred_by_id[active['id']]['predicted']['arguments']
        p_passive = pred_by_id[passive['id']]['predicted']['arguments']
        t_active = target_by_id[active['id']]['arguments']
        voice_consistency.append(p_active == p_passive and p_active == t_active)
    reversal_exact = [all(row['exact'] for row in group) for group in reverse_groups.values()]
    square_exact = [len(group) == 4 and all(row['exact'] for row in group)
                    for group in square_groups.values()]
    by_construction = {}
    for name, group in sorted(construction_groups.items()):
        by_construction[name] = dict(rows=len(group), row_exact=sum(r['exact'] for r in group),
            squares=sum(1 for square in square_groups.values()
                        if square and square[0]['construction'] == name
                        and all(row['exact'] for row in square)))
    support = len(rows)
    return dict(
        support=support,
        agent_exact=sum(row['agent_ok'] for row in rows),
        recipient_exact=sum(row['recipient_ok'] for row in rows),
        both_roles_exact=sum(row['exact'] for row in rows),
        row_exact=sum(row['exact'] for row in rows),
        row_accuracy=sum(row['exact'] for row in rows) / support,
        reversal_pair_exact=sum(reversal_exact), reversal_pair_support=len(reversal_exact),
        active_passive_same_roles_exact=sum(voice_consistency),
        active_passive_support=len(voice_consistency),
        complete_squares_exact=sum(square_exact), square_support=len(square_exact),
        by_voice={voice: dict(support=sum(r['voice'] == voice for r in rows),
            exact=sum(r['voice'] == voice and r['exact'] for r in rows))
            for voice in ('active', 'passive')},
        by_construction=by_construction,
    )


def _position_predictions(rows: list[dict], targets: list[dict], which: str) -> list[dict]:
    result = []
    for row, target in zip(rows, targets):
        starts = [row['text'].casefold().find(entity['name'].casefold())
                  for entity in row['entities']]
        if min(starts) < 0 or starts[0] == starts[1]:
            raise ValueError('D05_POSITION_CONTROL_MENTION')
        first = min(range(2), key=starts.__getitem__)
        chosen = first if which == 'first_mention' else 1 - first
        result.append(dict(id=row['id'], predicted_class=chosen,
            predicted={'relation': 'TRUSTS', 'arguments': {
                'agent': 'agent-a' if chosen == 0 else 'agent-b',
                'recipient': 'agent-b' if chosen == 0 else 'agent-a'}}))
    return result


def _metrics_for_control(rows: list[dict], targets: list[dict], which: str) -> dict:
    predictions = _position_predictions(rows, targets, which)
    normalized = []
    for pred, target in zip(predictions, targets):
        normalized.append(dict(**pred, expected={'relation': 'TRUSTS',
            'arguments': target['arguments']}))
    return _score_metrics(normalized, targets)


def _render_report(results: dict, fit_receipts: dict, support: dict) -> str:
    lines_out = [
        '# SSA-D05: The Binding Lesson', '',
        '**Status:** completed, bounded synthetic development diagnostic; not qualification.', '',
        '- Frozen LFM2.5 trunk; no backbone or historical SSA-head updates. Only four 641-parameter linear pair readouts were fit.',
        '- Fit provenance: D02 TRAIN_FIT only; 22 broad eligible rows, narrowed by the executable target contract to 8 direct positive current TRUSTS assertions across 6 source families.',
        '- D02 TRAIN_VAL: 18 TRUSTS content examples across 3 family-disjoint source families; used only for predeclared checkpoint selection. It contains mixed assertion operators.',
        '- Both arms received the same 8 source rows, 4 presentations per row, balanced original/reversed targets, matched seeds, projection, optimizer and 64-epoch maximum. The lesson changes two active-only presentations into passive-form presentations.',
        '- The D05 test panel is 128 locally authored rows / 32 complete four-cell squares, with 4 exact-template-disjoint frame families and 8 names disjoint from D02/D03/D04. Semantic equivalences are stipulated by this synthetic protocol, not independently adjudicated.',
        '- The complete-square metric is primary. First/last mention are positional controls. Per-seed scores are kept separate; squares are the unit, not rows or seed-duplicated cases.',
        '', '## Primary endpoint by seed', '',
        '| Arm | Seed | selected epoch | TRAIN-val pair exact | rows exact | reversal pairs | voice pairs | complete squares |',
        '|---|---:|---:|---:|---:|---:|---:|---:|',
    ]
    for key, receipt in sorted(fit_receipts.items()):
        metric = results['by_model'][key]
        lines_out.append(f"| {receipt['arm']} | {receipt['seed']} | {receipt['selected_epoch']} | {receipt['train_val_exact']}/{receipt['train_val_support']} | {metric['row_exact']}/{metric['support']} | {metric['reversal_pair_exact']}/{metric['reversal_pair_support']} | {metric['active_passive_same_roles_exact']}/{metric['active_passive_support']} | {metric['complete_squares_exact']}/{metric['square_support']} |")
    lines_out.extend(['', '## Positional controls', '',
        '| Control | rows exact | reversal pairs | active/passive pairs | complete squares |',
        '|---|---:|---:|---:|---:|'])
    for key, metric in results['controls'].items():
        lines_out.append(f"| {key} | {metric['row_exact']}/{metric['support']} | {metric['reversal_pair_exact']}/{metric['reversal_pair_support']} | {metric['active_passive_same_roles_exact']}/{metric['active_passive_support']} | {metric['complete_squares_exact']}/{metric['square_support']} |")
    lines_out.extend(['', '## Interpretation limits', '',
        '- A binding-lesson advantage is evidence for this readout, dose, source support and synthetic panel only; it is not a natural-language or end-to-end acquisition claim.',
        '- A control win or tie means this small intervention did not show incremental transfer; it does not prove that the frozen backbone lacks role information.',
        '- The active-only control has matched exposure and balanced argument directions, so the contrast isolates passive-form exposure within this task, not role reversal alone.',
        '- No D04 rows or labels were used for fitting, model selection, or checkpoint selection. No qualification or protected material was accessed.',
        '', '## Support and provenance', '',
        f"- D02 broad eligible support: {support['broad_rows']}; strict direct-positive support: {support['strict_direct_positive_rows']} rows in {len(support['source_families'])} source families.",
        '- Exact checkpoint, code, data, source, and fresh-process replay receipts are in `FINAL-RECEIPT.json` and `REPLAY-RECEIPT.json`.',
    ])
    return '\n'.join(lines_out) + '\n'


def _build_all_features(tokenizer, train_examples: list[dict], eval_rows: list[dict],
                        val_samples: list[dict], projections):
    all_examples = train_examples
    train_records = [token_record(tokenizer, example['input']) for example in all_examples]
    eval_records = [token_record(tokenizer, row) for row in eval_rows]
    unique_records: dict[str, dict] = {}
    for record in [*train_records, *eval_records]:
        unique_records[record['row']['id']] = record
    if len(unique_records) != len(train_records) + len(eval_records):
        raise ValueError('D05_DUPLICATE_FEATURE_RECORD_ID')
    encoded = d02.extract_features(list(unique_records.values()))
    hidden_by_id = dict(zip(unique_records, encoded))
    train_rows = []
    for example, record in zip(all_examples, train_records):
        hidden = hidden_by_id[example['id']]
        if hidden.shape[-1] != 1024:
            raise ValueError('D05_ENCODER_FEATURE_WIDTH')
        feature = ordered_pair_features(text_context(hidden, record), hidden, record, projections)
        train_rows.append(dict(id=example['id'], arm=example['arm'],
            source_id=example['source_id'], source_family=example['source_family'],
            form=example['form'], target_class=example['target_class'], features=feature))
    eval_features = []
    for row, record in zip(eval_rows, eval_records):
        hidden = hidden_by_id[row['id']]
        eval_features.append(ordered_pair_features(text_context(hidden, record), hidden,
                                                   record, projections))
    val_features, val_metadata = _validation_rows(val_samples, projections)
    val_receipt = [dict(id=meta['id'], family=meta['family'], template=meta['template'],
                        target_class=meta['target_class']) for meta in val_metadata]
    return train_rows, val_features, val_receipt, torch.stack(eval_features)


def _make_manifest(source_receipts: dict, support: dict, rows: list[dict], targets: list[dict]) -> dict:
    protocol = read(PROTOCOL_PATH)
    if protocol != PANEL_PROTOCOL:
        raise ValueError('D05_PROTOCOL_IMPORT_MISMATCH')
    return dict(identity=protocol['identity'], protocol=protocol,
        protocol_sha256=sha(PROTOCOL_PATH), code_sha256=_code_receipts(),
        upstream=source_receipts, training_support=support,
        panel=dict(rows=len(rows), targets=len(targets), panel_sha256=digest(dict(inputs=rows, targets=targets))),
        runtime=dict(python=sys.version, platform=platform.platform(), torch=torch.__version__,
            device='cpu', cuda_visible_devices=os.environ.get('CUDA_VISIBLE_DEVICES'),
            cuda_initialized=torch.cuda.is_initialized()))


def run() -> None:
    started = time.perf_counter()
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    if OUT.exists():
        raise FileExistsError('D05_OUTPUT_EXISTS_PRESERVE_AND_VERSION')
    source_receipts = _upstream_receipts()
    rows, targets = build_panel()
    verify_panel_shape(rows, targets)
    tokenizer = d02.load_tokenizer() if hasattr(d02, 'load_tokenizer') else None
    if tokenizer is None:
        from transformers import AutoTokenizer
        tokenizer = AutoTokenizer.from_pretrained(d02.MODEL, local_files_only=True,
                                                  trust_remote_code=True)
    source_rows = list(lines(d02.CORPUS / 'INPUTS.jsonl'))
    references = list(lines(d02.CORPUS / 'REFERENCES.jsonl'))
    refs = {item['input_id']: item for item in references}
    _, samples_by_arm, holdouts, _ = d03.prepare_d02_training(tokenizer)
    if [(s['row_id'], s['part'], s['relation'], s['entity_targets']) for s in samples_by_arm['R1']] != \
            [(s['row_id'], s['part'], s['relation'], s['entity_targets']) for s in samples_by_arm['R2']]:
        raise ValueError('D05_FROZEN_D02_ARM_SAMPLE_MISMATCH')
    all_samples = samples_by_arm['R1']
    train_examples, support = _training_rows(all_samples, refs, holdouts)
    val_samples = _d02_validation(all_samples)
    split = read(d02.CORPUS / 'SPLIT.json')
    train_families = {row['family'] for row in source_rows if split[row['id']] == 'TRAIN_FIT'}
    val_families = {row['family'] for row in source_rows if split[row['id']] == 'TRAIN_VAL'}
    if train_families & val_families:
        raise ValueError('D05_D02_FAMILY_SPLIT_CROSSING')
    if len(val_samples) != 18 or len({s['family'] for s in val_samples}) != 3:
        raise ValueError('D05_VALIDATION_SUPPORT_CHANGED')
    projections = make_projections()
    support['train_val_rows'] = len(val_samples)
    support['train_val_families'] = len({s['family'] for s in val_samples})
    support['train_val_family_disjoint'] = True
    support['train_family_name_overlap_with_val'] = sorted(
        ({e['name'].casefold() for row in source_rows if split[row['id']] == 'TRAIN_FIT'
          for e in row['entities']}) &
        ({e['name'].casefold() for row in source_rows if split[row['id']] == 'TRAIN_VAL'
         for e in row['entities']}))
    all_train_examples = []
    for arm in ('control', 'binding_lesson'):
        for item in train_examples:
            if item['id'].startswith(arm + '-'):
                all_train_examples.append(dict(**item, arm=arm))
    manifest = _make_manifest(source_receipts, support, rows, targets)
    OUT.mkdir(parents=True, exist_ok=False)
    write(OUT / 'FROZEN-IMPLEMENTATION.json', manifest)
    write(OUT / 'PROTOCOL.json', dict(**manifest, status='FROZEN_BEFORE_FIT'))
    jsonl(OUT / 'INPUTS.jsonl', rows)
    write(OUT / 'TARGETS.json', dict(status='SYNTHETIC_STIPULATED_TARGETS', items=targets))
    jsonl(OUT / 'TRAINING-EXAMPLES.jsonl', [dict(id=e['id'], arm=e['arm'],
        source_id=e['source_id'], source_family=e['source_family'], form=e['form'],
        text=e['input']['text'], target_class=e['target_class']) for e in all_train_examples])
    jsonl(OUT / 'TRAIN-VAL-INDEX.jsonl', [dict(id=s['row_id'], family=s['family'],
        relation=s['relation'], template=s['template']) for s in val_samples])
    write(OUT / 'STARTED.json', dict(status='FROZEN_BEFORE_FIT',
        frozen_implementation_sha256=sha(OUT / 'FROZEN-IMPLEMENTATION.json'),
        input_sha256=sha(OUT / 'INPUTS.jsonl'), target_sha256=sha(OUT / 'TARGETS.json'),
        started_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())))
    if _code_receipts() != manifest['code_sha256']:
        raise ValueError('D05_CODE_CHANGED_AFTER_FREEZE')
    write(OUT / 'INFERENCE-STARTED.json', dict(status='ENCODER_FEATURE_EXTRACTION_STARTED',
        source_examples=len(train_examples), panel_rows=len(rows), device='cpu'))
    train_feature_rows, val_x, val_metadata, eval_x = _build_all_features(
        tokenizer, all_train_examples, rows, val_samples, projections)
    train_by_arm = {arm: [row for row in train_feature_rows if row['arm'] == arm]
                    for arm in ('control', 'binding_lesson')}
    val_cache_rows = [dict(id=meta['id'], family=meta['family'],
        features=val_x[i]) for i, meta in enumerate(val_metadata)]
    torch.save(dict(train=train_feature_rows, train_val=val_cache_rows,
                    evaluation=eval_x), OUT / 'PAIR-FEATURES.pt')
    jsonl(OUT / 'TRAINING-FEATURE-INDEX.jsonl', [dict(id=row['id'], arm=row['arm'],
        source_id=row['source_id'], source_family=row['source_family'], form=row['form'],
        target_class=row['target_class']) for row in train_feature_rows])
    write(OUT / 'FEATURE-RECEIPT.json', dict(path='PAIR-FEATURES.pt',
        sha256=sha(OUT / 'PAIR-FEATURES.pt'), train_rows=len(train_feature_rows),
        train_val_rows=len(val_cache_rows), evaluation_rows=int(eval_x.shape[0]),
        feature_shape=list(eval_x.shape), frozen_encoder_revision=d02.REVISION,
        extraction='CPU inference using D02 frozen LFM2.5; no gradients; frozen weights'))
    write(OUT / 'FIT-STARTED.json', dict(status='MATCHED_READOUT_FIT_STARTED',
        arms=['control', 'binding_lesson'], seeds=read(PROTOCOL_PATH)['training']['seeds'],
        maximum_epochs=64, updates_per_epoch=1, no_backbone_update=True))
    val_x = torch.stack([row['features'] for row in val_cache_rows])
    fit_receipts: dict[str, dict] = {}
    histories = {}
    for arm in ('control', 'binding_lesson'):
        train_x = torch.stack([row['features'] for row in train_by_arm[arm]])
        train_y = torch.tensor([row['target_class'] for row in train_by_arm[arm]], dtype=torch.long)
        for seed in read(PROTOCOL_PATH)['training']['seeds']:
            key = f'{arm}-seed-{seed}'
            checkpoint_root = OUT / 'checkpoints' / key
            checkpoint_root.mkdir(parents=True, exist_ok=False)
            fit_result, history = _fit_one(arm, seed, train_x, train_y, val_x, checkpoint_root)
            fit_receipts[key] = fit_result['receipt']
            histories[key] = history
    write(OUT / 'FIT-RESULTS.json', dict(identity=read(PROTOCOL_PATH)['identity'],
        training_support=support, fits=fit_receipts, histories=histories))
    write(OUT / 'FIT-FINISHED.json', dict(status='MATCHED_READOUTS_FIT_COMPLETE',
        fit_results_sha256=sha(OUT / 'FIT-RESULTS.json'), checkpoints=len(fit_receipts) * 16,
        backbone_updated=False))
    predictions = []
    for key in sorted(fit_receipts):
        fit = fit_receipts[key]
        model = new_model(fit['seed'])
        best = torch.load(OUT / fit['checkpoint'], map_location='cpu', weights_only=True)
        model.load_state_dict(best['state_dict'], strict=True)
        predictions.extend(_predictions(model, rows, eval_x, targets, fit['arm'], fit['seed']))
    by_model = {}
    for key in sorted(fit_receipts):
        fit = fit_receipts[key]
        by_model[key] = _score_metrics([p for p in predictions if p['arm'] == fit['arm']
                                       and p['seed'] == fit['seed']], targets)
    controls = {name: _metrics_for_control(rows, targets, name)
                for name in ('first_mention', 'last_mention')}
    results = dict(identity=read(PROTOCOL_PATH)['identity'], primary_endpoint='complete four-cell square exactness',
        by_model=by_model, controls=controls,
        arm_summary={arm: dict(mean_square_exact=sum(by_model[f'{arm}-seed-{seed}']['complete_squares_exact']
                for seed in read(PROTOCOL_PATH)['training']['seeds']) / len(read(PROTOCOL_PATH)['training']['seeds']),
            per_seed={str(seed): by_model[f'{arm}-seed-{seed}']['complete_squares_exact']
                      for seed in read(PROTOCOL_PATH)['training']['seeds']})
            for arm in ('control', 'binding_lesson')},
        panel_support=dict(rows=len(rows), squares=len({t['square_id'] for t in targets}),
                           constructions=len({t['construction'] for t in targets})),
        selected_epochs={key: value['selected_epoch'] for key, value in fit_receipts.items()},
        elapsed_seconds=time.perf_counter() - started)
    write(OUT / 'PREDICTIONS.json', dict(status='COMMITTED_SYNTHETIC_PREDICTIONS', items=predictions))
    write(OUT / 'RESULTS.json', results)
    (OUT / 'REPORT.md').write_text(_render_report(results, fit_receipts, support),
                                   encoding='utf-8', newline='\n')
    write(OUT / 'FIT-REPORT.json', dict(support=support, fits=fit_receipts,
        code_sha256=manifest['code_sha256'], feature_sha256=sha(OUT / 'PAIR-FEATURES.pt')))
    artifact_names = [
        'FROZEN-IMPLEMENTATION.json', 'PROTOCOL.json', 'INPUTS.jsonl', 'TARGETS.json',
        'TRAINING-EXAMPLES.jsonl', 'TRAIN-VAL-INDEX.jsonl', 'STARTED.json',
        'INFERENCE-STARTED.json', 'PAIR-FEATURES.pt', 'TRAINING-FEATURE-INDEX.jsonl',
        'FEATURE-RECEIPT.json', 'FIT-STARTED.json', 'FIT-RESULTS.json',
        'FIT-FINISHED.json', 'PREDICTIONS.json', 'RESULTS.json', 'REPORT.md', 'FIT-REPORT.json',
    ]
    checkpoint_names = [str(path.relative_to(OUT)).replace('\\', '/')
                        for path in (OUT / 'checkpoints').rglob('*.pt')]
    artifact_names.extend(checkpoint_names)
    write(OUT / 'RECEIPT.json', dict(identity=read(PROTOCOL_PATH)['identity'],
        status='COMPLETE_SYNTHETIC_DEVELOPMENT_DIAGNOSTIC',
        output_hashes={name: sha(OUT / name) for name in sorted(artifact_names)},
        source_receipts=source_receipts, elapsed_seconds=time.perf_counter() - started))
    write(OUT / 'FINAL-RECEIPT.json', dict(identity=read(PROTOCOL_PATH)['identity'],
        receipt_sha256=sha(OUT / 'RECEIPT.json'),
        output_hashes={name: sha(OUT / name) for name in ['RECEIPT.json', *sorted(artifact_names)]}))
    write(OUT / 'FINISHED.json', dict(status='PASS', identity=read(PROTOCOL_PATH)['identity'],
        final_receipt_sha256=sha(OUT / 'FINAL-RECEIPT.json'),
        results_sha256=sha(OUT / 'RESULTS.json'),
        predictions_sha256=sha(OUT / 'PREDICTIONS.json')))
    print(json.dumps(dict(status='PASS', output=str(OUT), result_sha256=sha(OUT / 'RESULTS.json'),
        final_receipt_sha256=sha(OUT / 'FINAL-RECEIPT.json'),
        summary=results['arm_summary'], elapsed_seconds=results['elapsed_seconds']), sort_keys=True))


def replay() -> None:
    if not OUT.exists():
        raise FileNotFoundError('D05_OUTPUT_MISSING')
    final = read(OUT / 'FINAL-RECEIPT.json')
    if read(OUT / 'FINISHED.json').get('final_receipt_sha256') != sha(OUT / 'FINAL-RECEIPT.json'):
        raise ValueError('D05_FINISHED_RECEIPT_MISMATCH')
    for name, expected in final['output_hashes'].items():
        if sha(OUT / name) != expected:
            raise ValueError('D05_OUTPUT_MEMBER_HASH_MISMATCH:' + name)
    frozen = read(OUT / 'FROZEN-IMPLEMENTATION.json')
    if _code_receipts() != frozen['code_sha256']:
        raise ValueError('D05_FROZEN_CODE_CHANGED')
    features = torch.load(OUT / 'PAIR-FEATURES.pt', map_location='cpu', weights_only=True)
    eval_x = features['evaluation']
    rows = list(lines(OUT / 'INPUTS.jsonl'))
    targets = read(OUT / 'TARGETS.json')['items']
    fit_receipts = read(OUT / 'FIT-RESULTS.json')['fits']
    regenerated = []
    for key in sorted(fit_receipts):
        fit = fit_receipts[key]
        model = new_model(fit['seed'])
        best = torch.load(OUT / fit['checkpoint'], map_location='cpu', weights_only=True)
        model.load_state_dict(best['state_dict'], strict=True)
        regenerated.extend(_predictions(model, rows, eval_x, targets, fit['arm'], fit['seed']))
    committed = read(OUT / 'PREDICTIONS.json')['items']
    if digest(regenerated) != digest(committed):
        raise ValueError('D05_FRESH_PROCESS_PREDICTION_REPLAY_MISMATCH')
    results = read(OUT / 'RESULTS.json')
    recomputed = {key: _score_metrics([p for p in regenerated if p['arm'] == fit['arm']
                                      and p['seed'] == fit['seed']], targets)
                  for key, fit in fit_receipts.items()}
    if digest(recomputed) != digest(results['by_model']):
        raise ValueError('D05_FRESH_PROCESS_SCORE_REPLAY_MISMATCH')
    if (OUT / 'REPLAY.json').exists():
        raise FileExistsError('D05_REPLAY_ALREADY_EXISTS_PRESERVE')
    write(OUT / 'REPLAY.json', dict(status='PASS', fresh_process_pid=os.getpid(),
        final_receipt_sha256=sha(OUT / 'FINAL-RECEIPT.json'),
        prediction_digest=digest(regenerated), results_digest=digest(recomputed),
        exact_prediction_replay=True, exact_score_replay=True,
        evaluation_feature_sha256=sha(OUT / 'PAIR-FEATURES.pt'),
        protected_evaluation_opened=False))
    write(OUT / 'REPLAY-RECEIPT.json', dict(status='PASS',
        final_receipt_sha256=sha(OUT / 'FINAL-RECEIPT.json'),
        replay_sha256=sha(OUT / 'REPLAY.json'),
        prediction_sha256=digest(regenerated), score_sha256=digest(recomputed),
        process_pid=os.getpid()))
    print(json.dumps(dict(status='PASS', replay_sha256=sha(OUT / 'REPLAY.json'),
        prediction_digest=digest(regenerated), process_pid=os.getpid()), sort_keys=True))


def main() -> None:
    if '--replay' in sys.argv:
        replay()
    else:
        run()


if __name__ == '__main__':
    main()
