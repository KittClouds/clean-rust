"""Run/replay the fixed-dose SSA-D07 crossed-diversity diagnostic."""
from __future__ import annotations

import json
import os
import platform
import re
import subprocess
import sys
import time
from collections import defaultdict
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1',
                  TOKENIZERS_PARALLELISM='false', CUDA_VISIBLE_DEVICES='')
sys.dont_write_bytecode = True

HERE = Path(__file__).resolve().parent
SSA = HERE.parent
D03 = SSA / 'ssa-d03'
D05 = SSA / 'ssa-d05'
for path in (HERE, SSA, D03, D05):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))

import torch
from transformers import AutoTokenizer

import diagnostic_d02 as d02
import diagnostic_d03 as d03
from common import digest, jsonl, lines, read, sha, write
from dag_readout_v04 import token_record
from panel_d07 import (PROTOCOL, build_evaluation, build_training,
                       select_name_rosters)
from readouts_d05 import (FEATURE_WIDTH, fit_one_epoch, make_optimizer,
                          make_projections, new_model, ordered_pair_features,
                          pair_scores, text_context)

OUT = Path('C:/phoenix-target-overgraph/ssa-d07-two-axis-binding-20261018-v01')
D05_OUT = Path('C:/phoenix-target-overgraph/ssa-d05-binding-lesson-20261018-v01')
D05LEX_OUT = Path('C:/phoenix-target-overgraph/ssa-d05-lexical-20261018-v01')
D06_OUT = Path('C:/phoenix-target-overgraph/ssa-d06-supervision-support-20261018-v01')
D03_OUT = Path('C:/phoenix-target-overgraph/ssa-d03-binding-test-20261018-v04')
D04_OUT = Path('C:/phoenix-target-overgraph/ssa-d04-role-accessibility-20261018-v02')
CODE_FILES = ('PROTOCOL-v01.json', 'panel_d07.py', 'run_d07.py', 'test_d07.py', 'README.md')
UPSTREAM_FILES = (
    SSA / 'common.py', SSA / 'diagnostic_d02.py', D03 / 'diagnostic_d03.py',
    SSA / 'dag_readout_v04.py', SSA / 'graph_v04.py', SSA / 'graph_v03.py',
    SSA / 'graph_v02.py', SSA / 'graph.py', SSA / 'registry_v02.py',
    SSA / 'score_v04.py', D05 / 'readouts_d05.py',
)


def _verify_sealed_output(root: Path, expected_hash: str, identity: str) -> dict:
    final_path = root / 'FINAL-RECEIPT.json'
    if sha(final_path) != expected_hash:
        raise ValueError('D07_PREDECESSOR_FINAL_HASH:' + root.name)
    final = read(final_path)
    if final.get('identity') != identity:
        raise ValueError('D07_PREDECESSOR_IDENTITY:' + root.name)
    for relative, expected in final.get('output_hashes', {}).items():
        if relative == 'FINAL-RECEIPT.json':
            continue
        if sha(root / relative) != expected:
            raise ValueError('D07_PREDECESSOR_MEMBER_HASH:' + relative)
    finished_path = root / 'FINISHED.json'
    if read(finished_path).get('final_receipt_sha256') != expected_hash:
        raise ValueError('D07_PREDECESSOR_FINISHED_LINK:' + root.name)
    return {'identity': identity, 'root': str(root),
            'final_receipt_sha256': expected_hash,
            'finished_sha256': sha(finished_path)}


def _verify_predecessors() -> dict:
    d05_receipt = _verify_sealed_output(
        D05_OUT, PROTOCOL['predecessors']['D05_final_receipt_sha256'],
        PROTOCOL['predecessors']['D05_identity'])
    d06_receipt = _verify_sealed_output(
        D06_OUT, PROTOCOL['predecessors']['D06_final_receipt_sha256'],
        PROTOCOL['predecessors']['D06_identity'])
    d05_protocol = read(D05_OUT / 'PROTOCOL.json')
    encoder = d05_protocol['protocol']['predecessors']
    for key in ('frozen_encoder_revision', 'frozen_encoder_weights_sha256'):
        protocol_key = 'encoder_revision' if key == 'frozen_encoder_revision' else 'encoder_weights_sha256'
        if encoder[key] != PROTOCOL['predecessors'][protocol_key]:
            raise ValueError('D07_ENCODER_CONTRACT:' + key)
    d02_receipts = d03.verify_d02_sources()
    actual_encoder = d02_receipts['frozen_encoder']
    if actual_encoder['revision'] != PROTOCOL['predecessors']['encoder_revision']:
        raise ValueError('D07_ENCODER_REVISION')
    if actual_encoder['weights_sha256'] != PROTOCOL['predecessors']['encoder_weights_sha256']:
        raise ValueError('D07_ENCODER_WEIGHTS')
    return {'D05': d05_receipt, 'D06': d06_receipt,
            'D02_development_encoder': actual_encoder,
            'D02_development_source_receipts': d02_receipts}


def _runtime_hashes() -> tuple[dict[str, str], dict[str, str]]:
    local = {name: sha(HERE / name) for name in CODE_FILES}
    upstream = {str(path.relative_to(SSA)).replace('\\', '/'): sha(path)
                for path in UPSTREAM_FILES}
    return local, upstream


def _check_code_freeze(frozen: dict) -> None:
    local, upstream = _runtime_hashes()
    if local != frozen['local_code_sha256'] or upstream != frozen['upstream_code_sha256']:
        raise ValueError('D07_FROZEN_CODE_MISMATCH')


def _prior_public_names() -> set[str]:
    """Read only already-open development inputs; never references or labels."""
    roots = [d02.CORPUS, D03_OUT, D04_OUT, D05_OUT, D05LEX_OUT, D06_OUT]
    result: set[str] = set()
    for root in roots:
        for filename in ('INPUTS.jsonl', 'TRAINING-INPUTS.jsonl'):
            path = root / filename
            if not path.exists():
                continue
            for row in lines(path):
                result.update(entity['name'].casefold()
                              for entity in row.get('entities', []))
    return result


def _feature_key(row_id: str) -> str:
    return row_id


def _extract_feature_cache(training_inputs: list[dict], eval_inputs: list[dict]
                           ) -> tuple[dict[str, torch.Tensor], dict]:
    rows = [*training_inputs, *eval_inputs]
    if len({row['id'] for row in rows}) != len(rows):
        raise ValueError('D07_FEATURE_INPUT_ID_COLLISION')
    tokenizer = AutoTokenizer.from_pretrained(
        d02.MODEL, local_files_only=True, trust_remote_code=True)
    records = [token_record(tokenizer, row) for row in rows]
    hidden_rows = d02.extract_features(records)
    projections = make_projections()
    features: dict[str, torch.Tensor] = {}
    for row, record, hidden in zip(rows, records, hidden_rows):
        features[_feature_key(row['id'])] = ordered_pair_features(
            text_context(hidden, record), hidden, record, projections)
    if len(features) != len(rows):
        raise ValueError('D07_FEATURE_COUNT')
    shapes = {tuple(feature.shape) for feature in features.values()}
    if shapes != {(2, FEATURE_WIDTH)}:
        raise ValueError('D07_FEATURE_ABI')
    return features, {'input_rows': len(rows), 'feature_rows': len(features),
                      'feature_shape': [2, FEATURE_WIDTH],
                      'encoder_revision': d02.REVISION,
                      'device': 'cpu', 'cuda_initialized': torch.cuda.is_initialized()}


def _save_features(features: dict[str, torch.Tensor], train_targets: list[dict],
                   eval_inputs: list[dict]) -> tuple[Path, dict]:
    train_ids = {arm: [target['id'] for target in train_targets if target['arm'] == arm]
                 for arm in ('low_diversity', 'high_diversity')}
    train_x = {arm: torch.stack([features[_feature_key(row_id)] for row_id in ids])
               for arm, ids in train_ids.items()}
    train_y = {arm: torch.tensor([target['target_class'] for target in train_targets
                                  if target['arm'] == arm], dtype=torch.long)
               for arm in train_ids}
    eval_x = torch.stack([features[_feature_key(row['id'])] for row in eval_inputs])
    cache = {'train_x': train_x, 'train_y': train_y,
             'eval_x': eval_x, 'eval_ids': [row['id'] for row in eval_inputs]}
    path = OUT / 'FEATURES.pt'
    torch.save(cache, path)
    receipt = {'sha256': sha(path), 'training_shapes': {
        arm: list(tensor.shape) for arm, tensor in train_x.items()},
        'evaluation_shape': list(eval_x.shape),
        'feature_width': FEATURE_WIDTH, 'device': 'cpu'}
    write(OUT / 'FEATURE-RECEIPT.json', receipt)
    return path, receipt


def _fit(arm: str, seed: int, train_x: torch.Tensor, train_y: torch.Tensor) -> dict:
    if tuple(train_x.shape) != (64, 2, FEATURE_WIDTH) or train_y.numel() != 64:
        raise ValueError('D07_FIXED_DOSE_SHAPE:' + arm)
    model = new_model(seed)
    optimizer = make_optimizer(model)
    history = []
    ckpt_root = OUT / 'checkpoints' / arm / f'seed-{seed}'
    ckpt_root.mkdir(parents=True, exist_ok=False)
    for update in range(1, 65):
        loss = fit_one_epoch(model, optimizer, train_x, train_y)
        with torch.no_grad():
            exact = int((pair_scores(model, train_x).argmax(-1) == train_y).sum())
        history.append({'update': update, 'loss': loss, 'train_exact': exact,
                        'train_support': int(train_y.numel())})
        if update % 4 == 0:
            checkpoint = {'state_dict': {key: value.detach().cpu().clone()
                                         for key, value in model.state_dict().items()},
                          'update': update, 'seed': seed, 'arm': arm}
            checkpoint_path = ckpt_root / f'update-{update:02d}.pt'
            torch.save(checkpoint, checkpoint_path)
            history[-1]['checkpoint_sha256'] = sha(checkpoint_path)
    final_path = ckpt_root / 'SELECTED.pt'
    torch.save({'state_dict': {key: value.detach().cpu().clone()
                               for key, value in model.state_dict().items()},
                'update': 64, 'seed': seed, 'arm': arm}, final_path)
    model.eval().requires_grad_(False)
    return {
        'fit_id': f'{arm}-seed-{seed}', 'arm': arm, 'seed': seed,
        'updates': 64, 'training_rows': int(train_y.numel()),
        'parameter_count': sum(parameter.numel() for parameter in model.parameters()),
        'endpoint_rule': 'fixed update 64; no validation/audit checkpoint selection',
        'selected_checkpoint': str(final_path.relative_to(OUT)).replace('\\', '/'),
        'selected_checkpoint_sha256': sha(final_path),
        'train_exact_at_endpoint': int((pair_scores(model, train_x).argmax(-1) == train_y).sum()),
        'history': history,
    }


def _load_model(fit: dict) -> torch.nn.Linear:
    model = new_model(fit['seed'])
    path = OUT / fit['selected_checkpoint']
    if sha(path) != fit['selected_checkpoint_sha256']:
        raise ValueError('D07_CHECKPOINT_HASH:' + fit['fit_id'])
    checkpoint = torch.load(path, map_location='cpu', weights_only=True)
    if checkpoint['update'] != 64 or checkpoint['seed'] != fit['seed'] or checkpoint['arm'] != fit['arm']:
        raise ValueError('D07_CHECKPOINT_CONTRACT:' + fit['fit_id'])
    model.load_state_dict(checkpoint['state_dict'], strict=True)
    return model.eval().requires_grad_(False)


def _predict_all(eval_inputs: list[dict], eval_x: torch.Tensor,
                 fits: list[dict]) -> list[dict]:
    if len(eval_inputs) != 512 or tuple(eval_x.shape) != (512, 2, FEATURE_WIDTH):
        raise ValueError('D07_PREDICTION_INPUT_ABI')
    output = []
    for fit in fits:
        model = _load_model(fit)
        with torch.no_grad():
            scores = pair_scores(model, eval_x).detach().cpu().double().tolist()
        for row, score in zip(eval_inputs, scores):
            choice = int(max(range(2), key=lambda index: score[index]))
            output.append({'model_id': fit['fit_id'], 'id': row['id'],
                           'predicted_class': choice,
                           'predicted': {'relation': 'TRUSTS',
                               'arguments': {'agent': 'agent-a' if choice == 0 else 'agent-b',
                                             'recipient': 'agent-b' if choice == 0 else 'agent-a'}},
                           'scores': [float(score[0]), float(score[1])]})
    for model_id, which in (('surface-first-mention', 'first'),
                            ('surface-last-mention', 'last')):
        for row in eval_inputs:
            entity_positions = []
            for entity in row['entities']:
                matches = list(re.finditer(
                    r'(?<!\w)' + re.escape(entity['name']) + r'(?!\w)',
                    row['text'], flags=re.IGNORECASE))
                if not matches:
                    raise ValueError('D07_SURFACE_CONTROL_MISSING_ENTITY')
                pos = matches[0].start() if which == 'first' else matches[-1].start()
                entity_positions.append(pos)
            agent_index = min(range(2), key=entity_positions.__getitem__) if which == 'first' else max(
                range(2), key=entity_positions.__getitem__)
            choice = int(agent_index == 1)
            output.append({'model_id': model_id, 'id': row['id'],
                           'predicted_class': choice,
                           'predicted': {'relation': 'TRUSTS',
                               'arguments': {'agent': 'agent-a' if choice == 0 else 'agent-b',
                                             'recipient': 'agent-b' if choice == 0 else 'agent-a'}},
                           'scores': None})
    return output


def _square_metrics(targets: list[dict], predictions: dict[str, dict]) -> dict:
    target_by_id = {target['id']: target for target in targets}
    exact = {item_id: predictions[item_id]['predicted'] == {
        'relation': target['relation'], 'arguments': target['arguments']}
        for item_id, target in target_by_id.items()}
    square_groups: dict[str, list[dict]] = defaultdict(list)
    family_groups: dict[str, list[dict]] = defaultdict(list)
    panel_groups: dict[int, list[dict]] = defaultdict(list)
    for target in targets:
        square_groups[target['square_id']].append(target)
        family_groups[target['construction_family']].append(target)
        panel_groups[target['panel_index']].append(target)
    def summarize(rows: list[dict]) -> dict:
        role_agent = sum(predictions[row['id']]['predicted']['arguments']['agent'] ==
                         row['arguments']['agent'] for row in rows)
        role_recipient = sum(predictions[row['id']]['predicted']['arguments']['recipient'] ==
                             row['arguments']['recipient'] for row in rows)
        complete_squares = sum(len(cells) == 4 and all(exact[cell['id']] for cell in cells)
                               for cells in _groups(rows, 'square_id').values())
        voice_pairs = []
        reversal_pairs = []
        for cells in _groups(rows, 'square_id').values():
            by_cell = {(cell['voice'], cell['direction']): cell for cell in cells}
            for direction in (0, 1):
                active = by_cell['active', direction]
                passive = by_cell['passive', direction]
                voice_pairs.append(
                    predictions[active['id']]['predicted'] == predictions[passive['id']]['predicted']
                    and exact[active['id']] and exact[passive['id']])
            for voice in ('active', 'passive'):
                forward = by_cell[voice, 0]
                reverse = by_cell[voice, 1]
                forward_pred = predictions[forward['id']]['predicted']['arguments']
                reverse_pred = predictions[reverse['id']]['predicted']['arguments']
                reversal_pairs.append(exact[forward['id']] and exact[reverse['id']] and
                    forward_pred['agent'] == reverse_pred['recipient'] and
                    forward_pred['recipient'] == reverse_pred['agent'])
        row_count = len(rows)
        support_squares = len(_groups(rows, 'square_id'))
        return {
            'rows': row_count,
            'row_exact': sum(exact[row['id']] for row in rows),
            'row_accuracy': sum(exact[row['id']] for row in rows) / row_count if row_count else None,
            'agent_role_exact': role_agent,
            'agent_role_accuracy': role_agent / row_count if row_count else None,
            'recipient_role_exact': role_recipient,
            'recipient_role_accuracy': role_recipient / row_count if row_count else None,
            'complete_squares_exact': complete_squares,
            'square_support': support_squares,
            'active_passive_consistent_pairs_exact': sum(voice_pairs),
            'voice_pair_support': len(voice_pairs),
            'role_reversal_exact_pairs': sum(reversal_pairs),
            'reversal_pair_support': len(reversal_pairs),
        }
    matrix = {}
    for name_status in ('familiar_names', 'new_names'):
        for construction_status in ('familiar_construction', 'heldout_construction'):
            local = [target for target in targets if target['name_status'] == name_status
                     and target['construction_status'] == construction_status]
            matrix[f'{name_status}|{construction_status}'] = summarize(local)
    per_family = {family: summarize(rows) for family, rows in sorted(family_groups.items())}
    per_panel = {str(panel): summarize(rows) for panel, rows in sorted(panel_groups.items())}
    per_panel_cell = {}
    joint_panel = {}
    for panel in sorted(panel_groups):
        per_panel_cell[str(panel)] = {}
        for name_status in ('familiar_names', 'new_names'):
            for construction_status in ('familiar_construction', 'heldout_construction'):
                local = [target for target in targets if target['panel_index'] == panel and
                         target['name_status'] == name_status and
                         target['construction_status'] == construction_status]
                per_panel_cell[str(panel)][f'{name_status}|{construction_status}'] = summarize(local)
        joint_rows = [target for target in targets if target['panel_index'] == panel and
                      target['name_status'] == 'new_names' and
                      target['construction_status'] == 'heldout_construction']
        joint_panel[str(panel)] = summarize(joint_rows)
    return {'matrix_cells': matrix, 'by_construction_family': per_family,
            'by_name_panel': per_panel, 'by_name_panel_and_matrix_cell': per_panel_cell,
            'joint_transfer_by_fresh_name_panel': joint_panel,
            'overall': summarize(targets)}


def _groups(rows: list[dict], key: str) -> dict:
    groups: dict[str, list[dict]] = defaultdict(list)
    for row in rows:
        groups[row[key]].append(row)
    return groups


def _paired_invariance(targets: list[dict], predictions: dict[str, dict]) -> dict:
    by_name = {}
    by_construction = {}
    joint = []
    for target in targets:
        common = (target['world_id'], target['construction_family'],
                  target['voice'], target['direction'])
        by_name[target['name_status'], *common] = target
        by_construction[(target['name_status'], target['panel_index'], target['world_id'],
                         target['family_index'], target['voice'], target['direction'],
                         target['construction_status'])] = target
    rename_agree = rename_exact = 0
    rename_support = 0
    for target in targets:
        if target['name_status'] != 'familiar_names':
            continue
        key = ('new_names', target['world_id'], target['construction_family'],
               target['voice'], target['direction'])
        other = by_name.get(key)
        if other is None:
            raise ValueError('D07_RENAME_PAIR_MISSING')
        first = predictions[target['id']]['predicted']
        second = predictions[other['id']]['predicted']
        rename_agree += first == second
        rename_exact += (first == {'relation': 'TRUSTS', 'arguments': target['arguments']} and
                         second == {'relation': 'TRUSTS', 'arguments': other['arguments']})
        rename_support += 1

    construction_agree = construction_exact = 0
    construction_support = 0
    for target in targets:
        if target['construction_status'] != 'familiar_construction':
            continue
        other_status = 'heldout_construction'
        key = (target['name_status'], target['panel_index'], target['world_id'],
               target['family_index'], target['voice'], target['direction'], other_status)
        other = by_construction.get(key)
        if other is None:
            raise ValueError('D07_CONSTRUCTION_PAIR_MISSING')
        first = predictions[target['id']]['predicted']
        second = predictions[other['id']]['predicted']
        construction_agree += first == second
        construction_exact += (first == {'relation': 'TRUSTS', 'arguments': target['arguments']} and
                               second == {'relation': 'TRUSTS', 'arguments': other['arguments']})
        construction_support += 1

    joint_support = 0
    joint_exact = 0
    both = {}
    for target in targets:
        if target['name_status'] == 'familiar_names' and target['construction_status'] == 'familiar_construction':
            key = (target['world_id'], target['family_index'], target['voice'], target['direction'])
            both[key] = target
    for key, first_target in both.items():
        heldout_target = by_construction.get((
            'new_names', first_target['panel_index'], first_target['world_id'],
            first_target['family_index'], first_target['voice'], first_target['direction'],
            'heldout_construction'))
        if heldout_target is None:
            raise ValueError('D07_JOINT_CONSTRUCTION_PAIR_MISSING')
        a = predictions[first_target['id']]['predicted']
        b = predictions[heldout_target['id']]['predicted']
        joint_exact += a == b and a == {
            'relation': 'TRUSTS', 'arguments': first_target['arguments']}
        joint_support += 1

    return {
        'name_renaming': {'agreement': rename_agree, 'both_exact_and_agree': rename_exact,
                          'support': rename_support},
        'construction_change': {'agreement': construction_agree,
                                'both_exact_and_agree': construction_exact,
                                'support': construction_support},
        'joint_name_and_construction_transfer': {'same_typed_output_and_exact': joint_exact,
                                                  'support': joint_support},
    }


def _score(predictions: list[dict], targets: list[dict]) -> dict:
    by_model: dict[str, dict[str, dict]] = defaultdict(dict)
    for item in predictions:
        if item['id'] in by_model[item['model_id']]:
            raise ValueError('D07_DUPLICATE_PREDICTION:' + item['id'])
        by_model[item['model_id']][item['id']] = item
    expected_ids = {target['id'] for target in targets}
    result = {}
    for model_id, mapping in sorted(by_model.items()):
        if set(mapping) != expected_ids:
            raise ValueError('D07_PREDICTION_ID_SET:' + model_id)
        result[model_id] = {
            'exactness': _square_metrics(targets, mapping),
            'invariance': _paired_invariance(targets, mapping),
        }
    if len(result) != 6:
        raise ValueError('D07_MODEL_COUNT')
    result['paired_treatment_contrast'] = _treatment_contrast(targets, by_model)
    return result


def _treatment_contrast(targets: list[dict], by_model: dict[str, dict[str, dict]]) -> dict:
    result = {}
    for seed in (101, 211):
        low = by_model[f'low_diversity-seed-{seed}']
        high = by_model[f'high_diversity-seed-{seed}']
        for name_status in ('familiar_names', 'new_names'):
            for construction_status in ('familiar_construction', 'heldout_construction'):
                local = [target for target in targets if target['name_status'] == name_status
                         and target['construction_status'] == construction_status]
                high_only = low_only = ties = 0
                for target in local:
                    expected = {'relation': target['relation'], 'arguments': target['arguments']}
                    l_ok = low[target['id']]['predicted'] == expected
                    h_ok = high[target['id']]['predicted'] == expected
                    high_only += h_ok and not l_ok
                    low_only += l_ok and not h_ok
                    ties += l_ok == h_ok
                # Square contrasts preserve the paired-world unit.
                square_delta = {'high_only': 0, 'low_only': 0, 'tie': 0}
                groups = _groups(local, 'square_id')
                for cells in groups.values():
                    l_ok = all(low[cell['id']]['predicted'] == {
                        'relation': cell['relation'], 'arguments': cell['arguments']} for cell in cells)
                    h_ok = all(high[cell['id']]['predicted'] == {
                        'relation': cell['relation'], 'arguments': cell['arguments']} for cell in cells)
                    key = 'high_only' if h_ok and not l_ok else 'low_only' if l_ok and not h_ok else 'tie'
                    square_delta[key] += 1
                result[f'seed-{seed}|{name_status}|{construction_status}'] = {
                    'paired_rows': len(local), 'high_only_exact_rows': high_only,
                    'low_only_exact_rows': low_only, 'row_ties': ties,
                    'paired_squares': len(groups), **{f'square_{key}': value
                                                     for key, value in square_delta.items()}}
    return result


def _all_predictions(cache: dict, eval_inputs: list[dict], fits: list[dict]) -> list[dict]:
    eval_x = cache['eval_x']
    if cache['eval_ids'] != [row['id'] for row in eval_inputs]:
        raise ValueError('D07_FEATURE_EVAL_ORDER')
    return _predict_all(eval_inputs, eval_x, fits)


def _replay() -> None:
    if (OUT / 'FINAL-RECEIPT.json').exists():
        raise ValueError('D07_REPLAY_AFTER_FINALIZATION')
    frozen = read(OUT / 'FROZEN-IMPLEMENTATION.json')
    _check_code_freeze(frozen)
    frozen_digest = frozen.get('frozen_manifest_sha256')
    digest_body = dict(frozen)
    digest_body.pop('frozen_manifest_sha256', None)
    if digest(digest_body) != frozen_digest:
        raise ValueError('D07_FROZEN_MANIFEST_DIGEST')
    rows = list(lines(OUT / 'INPUTS.jsonl'))
    targets = read(OUT / 'TARGETS.json')['items']
    training_rows = list(lines(OUT / 'TRAINING-INPUTS.jsonl'))
    training_examples = list(lines(OUT / 'TRAINING-EXAMPLES.jsonl'))
    if digest(rows) != frozen['evaluation_inputs_sha256']:
        raise ValueError('D07_REPLAY_INPUTS')
    if digest(targets) != frozen['evaluation_targets_sha256']:
        raise ValueError('D07_REPLAY_TARGETS')
    if digest(training_rows) != frozen['training_inputs_sha256']:
        raise ValueError('D07_REPLAY_TRAIN_INPUTS')
    if digest(training_examples) != frozen['training_examples_sha256']:
        raise ValueError('D07_REPLAY_TRAIN_TARGETS')
    if sha(OUT / 'FEATURES.pt') != read(OUT / 'FEATURE-RECEIPT.json')['sha256']:
        raise ValueError('D07_REPLAY_FEATURE_HASH')
    cache = torch.load(OUT / 'FEATURES.pt', map_location='cpu', weights_only=True)
    fits = read(OUT / 'FIT-RESULTS.json')['fits']
    predictions = _all_predictions(cache, rows, fits)
    if digest(predictions) != digest(read(OUT / 'PREDICTIONS.json')['items']):
        raise ValueError('D07_REPLAY_PREDICTIONS')
    commitment = read(OUT / 'PREDICTION-COMMITMENT.json')
    if commitment['predictions_sha256'] != sha(OUT / 'PREDICTIONS.json'):
        raise ValueError('D07_REPLAY_COMMITMENT')
    metrics = _score(predictions, targets)
    if digest(metrics) != digest(read(OUT / 'RESULTS.json')['metrics']):
        raise ValueError('D07_REPLAY_SCORER')
    replay = {
        'identity': PROTOCOL['identity'],
        'status': 'FRESH_PROCESS_FROZEN_FEATURE_PREDICTION_AND_SCORER_REPLAY_PASS',
        'predictions_sha256': sha(OUT / 'PREDICTIONS.json'),
        'results_sha256': sha(OUT / 'RESULTS.json'),
        'feature_cache_sha256': sha(OUT / 'FEATURES.pt'),
        'prediction_rows': len(predictions),
        'model_count': len(fits) + 2,
        'exact_prediction_digest_match': True,
        'exact_scorer_digest_match': True,
        'encoder_reextracted': False,
        'replay_boundary': 'Saved frozen feature cache and frozen checkpoints; encoder extraction is not repeated.'
    }
    write(OUT / 'REPLAY.json', replay)
    print(json.dumps(replay, sort_keys=True))


def _render_report(metrics: dict, fits: list[dict], frozen: dict) -> str:
    lines_out = [
        '# SSA-D07 · The Two-Axis Binding Experiment', '',
        '## Scope and verdict boundary', '',
        'This is a bounded synthetic development diagnostic, not independent language qualification. It compares two fixed 64-row curricula on one frozen LFM2.5 feature interface and the unchanged 641-parameter D05 joint-pair head. The family unit is the locally authored template pair; repeated sentence cells and seeds are not independent samples.', '',
        '## Design', '',
        '- Low diversity: 2 frame families, 8 of 16 matched world-pairs per family; high diversity: 16 families, one world-pair per family.',
        '- Each condition has 64 fit sentences (16 world-pairs × active/passive × forward/reversed), the same names/worlds/labels, seeds 101/211, and 64 full-batch CPU updates. Only family allocation differs.',
        '- The audit crosses familiar/new names with familiar/held-out frames. Familiar-name test pairs are new pairings among names seen in training. Four fresh name panels each contribute four worlds; 32 fresh names are disjoint from opened predecessor development inputs.',
        '- Endpoint is fixed at update 64; no validation-selected epoch, threshold, or audit-directed repair.',
        '- Frame equivalence is stipulated locally. The held-out families are exact finite template holdouts, not proof of unrestricted syntactic generalization.', '',
        '## Primary: complete squares by matrix cell', '',
        '| model | familiar names / familiar frames | familiar names / held-out frames | new names / familiar frames | new names / held-out frames |',
        '|---|---:|---:|---:|---:|'
    ]
    for model_id in sorted(key for key in metrics if key != 'paired_treatment_contrast'):
        cells = metrics[model_id]['exactness']['matrix_cells']
        values = [cells[f'{name}|{construction}']['complete_squares_exact']
                  for name, construction in (
                      ('familiar_names', 'familiar_construction'),
                      ('familiar_names', 'heldout_construction'),
                      ('new_names', 'familiar_construction'),
                      ('new_names', 'heldout_construction'))]
        lines_out.append(f"| {model_id} | " + ' | '.join(f'{value}/32' for value in values) + ' |')
    lines_out.extend(['', '## Exact rows, role reversal, and invariance', '',
        '| model | cell | row exact / 128 | agent / 128 | recipient / 128 | voice pairs / 64 | reversal pairs / 64 |',
        '|---|---|---:|---:|---:|---:|---:|'])
    for model_id in sorted(key for key in metrics if key != 'paired_treatment_contrast'):
        for cell, result in metrics[model_id]['exactness']['matrix_cells'].items():
            lines_out.append(f"| {model_id} | {cell} | {result['row_exact']}/128 | "
                f"{result['agent_role_exact']}/128 | {result['recipient_role_exact']}/128 | "
                f"{result['active_passive_consistent_pairs_exact']}/64 | "
                f"{result['role_reversal_exact_pairs']}/64 |")
        inv = metrics[model_id]['invariance']
        lines_out.append(f"| {model_id} | name-renaming agreement | "
            f"{inv['name_renaming']['agreement']}/{inv['name_renaming']['support']} | — | — | — | — |")
        lines_out.append(f"| {model_id} | construction-change agreement | "
            f"{inv['construction_change']['agreement']}/{inv['construction_change']['support']} | — | — | — | — |")
        lines_out.append(f"| {model_id} | joint name+construction exact | "
            f"{inv['joint_name_and_construction_transfer']['same_typed_output_and_exact']}/"
            f"{inv['joint_name_and_construction_transfer']['support']} | — | — | — | — |")
    lines_out.extend(['', '## Joint-transfer squares by fresh name panel', '',
        'Each panel contributes eight held-out-frame squares. These are repeated controlled panels, not eight independent language families.', '',
        '| model | panel 0 / 8 | panel 1 / 8 | panel 2 / 8 | panel 3 / 8 |',
        '|---|---:|---:|---:|---:|'])
    for model_id in sorted(key for key in metrics if key != 'paired_treatment_contrast'):
        panel_results = metrics[model_id]['exactness']['joint_transfer_by_fresh_name_panel']
        counts = [panel_results[str(panel)]['complete_squares_exact'] for panel in range(4)]
        lines_out.append(f"| {model_id} | " + ' | '.join(f'{count}/8' for count in counts) + ' |')
    lines_out.extend(['', '## Matched high-minus-low comparison', '',
        'The following is descriptive, paired on identical audit rows and square/world IDs; the two seeds are reported separately and are not treated as independent bank samples.', '',
        '| seed | matrix cell | high-only exact rows | low-only exact rows | high-only exact squares | low-only exact squares |',
        '|---:|---|---:|---:|---:|---:|'])
    for key, value in metrics['paired_treatment_contrast'].items():
        seed, name_status, construction_status = key.split('|')
        lines_out.append(f"| {seed.removeprefix('seed-')} | {name_status} / {construction_status} | "
            f"{value['high_only_exact_rows']}/{value['paired_rows']} | "
            f"{value['low_only_exact_rows']}/{value['paired_rows']} | "
            f"{value['square_high_only']}/{value['paired_squares']} | "
            f"{value['square_low_only']}/{value['paired_squares']} |")
    lines_out.extend(['', '## Controls and fit receipts', '',
        'First-mention and last-mention controls are deterministic surface baselines. They are not trained or treated as semantic systems.', '',
        '| fit | endpoint train exact | checkpoint SHA-256 |', '|---|---:|---|'])
    for fit in fits:
        lines_out.append(f"| {fit['fit_id']} | {fit['train_exact_at_endpoint']}/64 | "
                         f"`{fit['selected_checkpoint_sha256']}` |")
    for model_id in ('surface-first-mention', 'surface-last-mention'):
        cell = metrics[model_id]['exactness']['matrix_cells']['new_names|heldout_construction']
        lines_out.append(f"\n{model_id}: {cell['row_exact']}/{cell['rows']} exact rows; "
                         f"{cell['complete_squares_exact']}/{cell['square_support']} exact squares.")
    lines_out.extend(['', '## Reproducibility and limits', '',
        f"- Frozen local implementation digest: `{frozen['frozen_manifest_sha256']}`.",
        '- Fresh subprocess replay recomputed predictions from saved frozen feature tensors and checkpoints, then independently reran the scorer. Encoder extraction was not repeated during replay.',
        '- No D05/D06 final-evaluation row was used for training, selection, or target construction. Only predecessor receipt hashes and already-open development input/template bytes were checked for lineage and disjointness.',
        '- Two seeds and four name panels provide repeated controlled diagnostics, not population-level uncertainty bounds. The primary unit is the world/frame square.',
        '- Any high-diversity advantage is specific to this fixed row budget, authored frames, feature interface, and optimizer. It does not establish that syntax alone was isolated from every template-level cue.',
        '- No result grants operational authority, qualifies natural-language understanding, or justifies backbone adaptation by itself.', ''])
    return '\n'.join(lines_out)


def _run() -> None:
    started = time.perf_counter()
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    if OUT.exists():
        raise FileExistsError('D07_OUTPUT_ALREADY_EXISTS; preserve it and choose a new identity')
    predecessor_receipts = _verify_predecessors()
    forbidden_names = _prior_public_names()
    rosters = select_name_rosters(forbidden_names)
    fit_inputs, fit_targets, family_map = build_training(rosters['training'])
    eval_inputs, eval_targets = build_evaluation(rosters)
    _verify_name_and_pair_partitions(rosters, fit_inputs, fit_targets, eval_inputs, eval_targets,
                                     forbidden_names)
    OUT.mkdir(parents=True, exist_ok=False)
    (OUT / 'checkpoints').mkdir()
    write(OUT / 'PROTOCOL.json', PROTOCOL)
    write(OUT / 'PREDECESSOR-RECEIPTS.json', predecessor_receipts)
    write(OUT / 'NAME-PARTITIONS.json', rosters)
    jsonl(OUT / 'INPUTS.jsonl', eval_inputs)
    write(OUT / 'TARGETS.json', {'status': 'LOCAL_SYNTHETIC_STIPULATED_TARGETS',
                                 'items': eval_targets})
    jsonl(OUT / 'TRAINING-INPUTS.jsonl', fit_inputs)
    jsonl(OUT / 'TRAINING-EXAMPLES.jsonl', fit_targets)
    local_hashes, upstream_hashes = _runtime_hashes()
    frozen = {
        'identity': PROTOCOL['identity'],
        'status': 'FROZEN_BEFORE_ENCODER_EXTRACTION_AND_FIT',
        'protocol_sha256': sha(HERE / 'PROTOCOL-v01.json'),
        'local_code_sha256': local_hashes,
        'upstream_code_sha256': upstream_hashes,
        'predecessors': predecessor_receipts,
        'encoder_revision': d02.REVISION,
        'encoder_weights_sha256': predecessor_receipts['D02_development_encoder']['weights_sha256'],
        'name_partition_sha256': sha(OUT / 'NAME-PARTITIONS.json'),
        'training_inputs_sha256': digest(fit_inputs),
        'training_examples_sha256': digest(fit_targets),
        'evaluation_inputs_sha256': digest(eval_inputs),
        'evaluation_targets_sha256': digest(eval_targets),
        'training_support': {'rows_per_arm': 64, 'world_pairs': 16,
                             'low_families': 2, 'high_families': 16},
        'evaluation_support': {'rows': 512, 'squares_per_matrix_cell': 32,
                               'name_panels': 4, 'fresh_names': 32},
        'fit_seeds': [101, 211], 'fixed_updates_per_fit': 64,
        'device': 'cpu', 'cuda_visible_devices': '',
        'torch_version': torch.__version__, 'python_version': platform.python_version(),
        'family_map': family_map,
        'name_disjointness': {'predecessor_development_names': len(forbidden_names),
                              'selected_D07_names': 64, 'intersection': []},
    }
    frozen['frozen_manifest_sha256'] = digest(frozen)
    write(OUT / 'FROZEN-IMPLEMENTATION.json', frozen)
    write(OUT / 'STARTED.json', {'status': frozen['status'],
        'frozen_manifest_sha256': frozen['frozen_manifest_sha256'],
        'started_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())})
    _check_code_freeze(frozen)

    features, feature_receipt = _extract_feature_cache(fit_inputs, eval_inputs)
    _save_features(features, fit_targets, eval_inputs)
    if feature_receipt['feature_rows'] != 640:
        raise ValueError('D07_EXTRACTED_FEATURE_SUPPORT')
    _check_code_freeze(frozen)

    cache = torch.load(OUT / 'FEATURES.pt', map_location='cpu', weights_only=True)
    fits = []
    for arm in ('low_diversity', 'high_diversity'):
        for seed in (101, 211):
            fits.append(_fit(arm, seed, cache['train_x'][arm], cache['train_y'][arm]))
    write(OUT / 'FIT-RESULTS.json', {'fits': fits,
        'matched_conditions': True, 'endpoint_update': 64,
        'train_rows_per_fit': 64, 'trainable_parameters': 641,
        'no_validation_or_audit_selection': True})
    _check_code_freeze(frozen)

    predictions = _all_predictions(cache, eval_inputs, fits)
    write(OUT / 'PREDICTIONS.json', {'status': 'COMMITTED_BEFORE_SCORING',
                                    'items': predictions})
    write(OUT / 'PREDICTION-COMMITMENT.json', {
        'status': 'PREDICTIONS_COMMITTED_BEFORE_TARGET_JOIN',
        'row_count': len(predictions), 'model_ids': sorted({row['model_id'] for row in predictions}),
        'input_sha256': sha(OUT / 'INPUTS.jsonl'),
        'predictions_sha256': sha(OUT / 'PREDICTIONS.json')})
    metrics = _score(predictions, eval_targets)
    write(OUT / 'RESULTS.json', {'identity': PROTOCOL['identity'], 'metrics': metrics,
        'training_support': frozen['training_support'],
        'evaluation_support': frozen['evaluation_support'],
        'scope_note': 'Fixed-dose synthetic development only; locally stipulated semantics.'})
    (OUT / 'REPORT.md').write_text(_render_report(metrics, fits, frozen),
                                   encoding='utf-8', newline='\n')
    env = dict(os.environ)
    env['CUDA_VISIBLE_DEVICES'] = ''
    proc = subprocess.run([sys.executable, str(Path(__file__).resolve()), '--replay'],
                          env=env, check=False, capture_output=True, text=True)
    if proc.returncode:
        raise RuntimeError('D07_FRESH_PROCESS_REPLAY_FAILED:' + proc.stderr[-2000:])

    output_paths = sorted(path for path in OUT.rglob('*') if path.is_file() and
                          path.name not in {'RECEIPT.json', 'FINAL-RECEIPT.json', 'FINISHED.json'})
    output_hashes = {str(path.relative_to(OUT)).replace('\\', '/'): sha(path)
                     for path in output_paths}
    write(OUT / 'RECEIPT.json', {'identity': PROTOCOL['identity'],
        'status': 'COMPLETE_BOUNDED_DEVELOPMENT_DIAGNOSTIC',
        'output_hashes': output_hashes,
        'D05_final_receipt_sha256': sha(D05_OUT / 'FINAL-RECEIPT.json'),
        'D06_final_receipt_sha256': sha(D06_OUT / 'FINAL-RECEIPT.json'),
        'elapsed_seconds': time.perf_counter() - started})
    receipt_hash = sha(OUT / 'RECEIPT.json')
    write(OUT / 'FINAL-RECEIPT.json', {'identity': PROTOCOL['identity'],
        'status': 'SEALED_DEVELOPMENT_DIAGNOSTIC', 'receipt_sha256': receipt_hash,
        'output_hashes': {'RECEIPT.json': receipt_hash, **output_hashes},
        'replay_sha256': sha(OUT / 'REPLAY.json')})
    write(OUT / 'FINISHED.json', {'status': 'FINISHED',
        'final_receipt_sha256': sha(OUT / 'FINAL-RECEIPT.json'),
        'results_sha256': sha(OUT / 'RESULTS.json'),
        'finished_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())})
    print(json.dumps({'identity': PROTOCOL['identity'],
                      'final_receipt_sha256': sha(OUT / 'FINAL-RECEIPT.json'),
                      'result_cells': metrics['low_diversity-seed-101']['exactness']['matrix_cells']},
                     sort_keys=True))


def _verify_name_and_pair_partitions(rosters: dict, fit_inputs: list[dict],
                                     fit_targets: list[dict], eval_inputs: list[dict],
                                     eval_targets: list[dict], forbidden_names: set[str]) -> None:
    selected_names = {name.casefold() for kind in ('training', 'fresh')
                      for roster in rosters[kind] for name in roster}
    if selected_names & forbidden_names:
        raise ValueError('D07_ANCESTOR_NAME_COLLISION')
    train_names = {name.casefold() for roster in rosters['training'] for name in roster}
    fresh_names = {name.casefold() for roster in rosters['fresh'] for name in roster}
    if train_names & fresh_names or len(train_names) != 32 or len(fresh_names) != 32:
        raise ValueError('D07_NAME_PARTITION')
    fit_rows = {row['id']: row for row in fit_inputs}
    audit_rows = {row['id']: row for row in eval_inputs}
    train_pairs = set()
    for target in fit_targets:
        if target['arm'] == 'low_diversity' and target['voice'] == 'active' and target['direction'] == 0:
            train_pairs.add(tuple(entity['name'].casefold() for entity in fit_rows[target['id']]['entities']))
    familiar_pairs = set()
    for target in eval_targets:
        if target['name_status'] == 'familiar_names' and target['voice'] == 'active' and target['direction'] == 0:
            familiar_pairs.add(tuple(entity['name'].casefold() for entity in audit_rows[target['id']]['entities']))
    if train_pairs & familiar_pairs or len(train_pairs) != 16 or len(familiar_pairs) != 16:
        raise ValueError('D07_FAMILIAR_NAME_PAIRING_NOT_HELD_OUT')


def main() -> None:
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    if '--replay' in sys.argv:
        _replay()
    else:
        _run()


if __name__ == '__main__':
    main()
