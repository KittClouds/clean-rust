"""Fixed, target-separated scoring for the D08-B local development panel."""
from __future__ import annotations

from collections import defaultdict
from pathlib import Path

from common import lines, read, sha


def _ratio(numerator: int, denominator: int) -> dict:
    return {'correct': numerator, 'support': denominator,
            'rate': numerator / denominator if denominator else None}


def _model_metrics(model_id: str, predictions: dict[str, int],
                   targets: dict[str, int], groups: dict[str, dict]) -> dict:
    row_ids = [key for key in targets if key in predictions]
    exact = sum(predictions[key] == targets[key] for key in row_ids)
    rows_by_bucket = defaultdict(list)
    squares = defaultdict(list)
    for row_id in row_ids:
        group = groups[row_id]
        rows_by_bucket[(group['name_status'], group['construction_status'])].append(row_id)
        squares[group['square_id']].append(row_id)

    square_exact = sum(all(predictions[key] == targets[key] for key in members)
                       and len(members) == 4 for members in squares.values())
    voice_correct = voice_support = reversal_correct = reversal_support = 0
    for members in squares.values():
        by_cell = {(groups[key]['voice'], groups[key]['direction']): key for key in members}
        for direction in (0, 1):
            active = by_cell.get(('active', direction))
            passive = by_cell.get(('passive', direction))
            if active is not None and passive is not None:
                voice_support += 1
                voice_correct += predictions[active] == predictions[passive]
        for voice in ('active', 'passive'):
            forward = by_cell.get((voice, 0))
            reverse = by_cell.get((voice, 1))
            if forward is not None and reverse is not None:
                reversal_support += 1
                reversal_correct += (predictions[forward] == 0 and
                                     predictions[reverse] == 1)

    bucket_metrics = {}
    for (name_status, construction_status), ids in sorted(rows_by_bucket.items()):
        local_squares = defaultdict(list)
        for row_id in ids:
            local_squares[groups[row_id]['square_id']].append(row_id)
        bucket_metrics[f'{name_status}/{construction_status}'] = {
            'row_exact': _ratio(sum(predictions[k] == targets[k] for k in ids), len(ids)),
            'complete_squares': _ratio(sum(
                len(keys) == 4 and all(predictions[k] == targets[k] for k in keys)
                for keys in local_squares.values()), len(local_squares)),
            'square_support': len(local_squares)}

    # Same abstract pair, same family/cell, but re-rendered with another name panel.
    paired = defaultdict(dict)
    for row_id in row_ids:
        group = groups[row_id]
        key = (group['panel'], group['pair_index'], group['construction_family'],
               group['voice'], group['direction'])
        paired[key][group['name_status']] = predictions[row_id]
    renaming_pairs = [value for value in paired.values()
                      if 'familiar_names' in value and 'new_names' in value]
    renaming_agree = sum(value['familiar_names'] == value['new_names']
                         for value in renaming_pairs)

    # Cross-family agreement compares predicted class on the same panel/pair/cell.
    across_families = defaultdict(set)
    for row_id in row_ids:
        group = groups[row_id]
        if group['construction_status'] != 'new_construction':
            continue
        key = (group['name_status'], group['panel'], group['pair_index'],
               group['voice'], group['direction'])
        across_families[key].add(predictions[row_id])
    family_agree = sum(len(values) == 1 for values in across_families.values())

    focus = [key for key in row_ids
             if groups[key]['name_status'] == 'new_names' and
             groups[key]['construction_status'] == 'new_construction']
    focus_squares = {groups[key]['square_id'] for key in focus}
    return {
        'model_id': model_id,
        'row_exact': _ratio(exact, len(row_ids)),
        'complete_four_cell_squares': _ratio(square_exact, len(squares)),
        'active_passive_same_meaning_agreement': _ratio(voice_correct, voice_support),
        'role_reversal_correctness': _ratio(reversal_correct, reversal_support),
        'paired_name_renaming_agreement': _ratio(renaming_agree, len(renaming_pairs)),
        'new_family_cross_construction_agreement': _ratio(family_agree, len(across_families)),
        'new_construction_new_name_primary': {
            'row_exact': _ratio(sum(predictions[k] == targets[k] for k in focus), len(focus)),
            'complete_four_cell_squares': _ratio(sum(
                len([k for k in focus if groups[k]['square_id'] == square]) == 4 and
                all(predictions[k] == targets[k] for k in focus
                    if groups[k]['square_id'] == square)
                for square in focus_squares), len(focus_squares)),
            'rows': len(focus), 'squares': len(focus_squares)},
        'buckets': bucket_metrics,
        'scored_rows': len(row_ids), 'scored_squares': len(squares),
    }


def score_predictions(output: Path) -> dict:
    commitment = read(output / 'PREDICTION-COMMITMENT.json')
    if sha(output / 'PREDICTIONS.jsonl') != commitment['predictions_sha256']:
        raise ValueError('D08B_PREDICTION_COMMITMENT_HASH')
    # Read target-bearing files only in this scorer, called after commitment/replay.
    target_rows = list(lines(output / 'EVAL-TARGETS.jsonl'))
    group_rows = list(lines(output / 'EVAL-GROUPS.jsonl'))
    pred_rows = list(lines(output / 'PREDICTIONS.jsonl'))
    targets = {row['id']: row['target_class'] for row in target_rows}
    groups = {row['id']: row for row in group_rows}
    by_model = defaultdict(dict)
    for row in pred_rows:
        if row['id'] in by_model[row['model_id']]:
            raise ValueError('D08B_DUPLICATE_PREDICTION')
        by_model[row['model_id']][row['id']] = row['predicted_class']
    if len(targets) != 1280 or set(targets) != set(groups):
        raise ValueError('D08B_SCORER_TARGET_GROUP_ABI')
    metrics = [_model_metrics(model_id, prediction, targets, groups)
               for model_id, prediction in sorted(by_model.items())]
    primary = [item for item in metrics
               if item['model_id'].startswith(('d07_frozen_', 'role_neutral-',
                                               'predicate_anchored-'))]
    return {
        'identity': 'SSA-D08B-PREDICATE-ANCHORED-BINDING-v03',
        'status': 'SCORED_DEVELOPMENT_ONLY',
        'prediction_commitment_sha256': sha(output / 'PREDICTION-COMMITMENT.json'),
        'target_sha256': sha(output / 'EVAL-TARGETS.jsonl'),
        'group_sha256': sha(output / 'EVAL-GROUPS.jsonl'),
        'panel_rows': len(targets),
        'primary_summary': metrics,
        'predictions_by_condition': metrics,
        'interpretation_boundary': 'Locally stipulated synthetic TRUSTS cases; no qualification or natural-language generalization claim.'}
