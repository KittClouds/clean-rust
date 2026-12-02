"""BANK-v5 safe five-stage loader; diagnostic entries and hidden labels require explicit opt-in."""
import json
from pathlib import Path
import sys

sys.dont_write_bytecode = True

from reference import parse_public_frame

ENTRY_POINTS = (
    'observation_to_grounding',
    'gold_grounding_to_consequence',
    'gold_consequence_to_decision',
    'belief_state_to_request_policy',
    'integrated',
)


def load(root, split, lane, entry='observation_to_grounding', allow_diagnostic=False):
    if entry not in ENTRY_POINTS:
        raise ValueError(f'UNKNOWN_ENTRY_POINT:{entry}')
    if entry == 'belief_state_to_request_policy' and not allow_diagnostic:
        raise PermissionError('BELIEF_STATE_TO_REQUEST_POLICY_IS_DIAGNOSTIC_ONLY')

    directory = Path(root) / 'corpus' / split / lane
    inputs_path = directory / 'inputs.jsonl'
    targets_path = directory / 'targets.jsonl'
    diag_path = directory / 'diagnostics.jsonl'

    if entry == 'integrated' and not targets_path.exists():
        # Integrated public-input-only mode: runnable with targets.jsonl absent.
        with inputs_path.open(encoding='utf-8') as inf:
            for line in inf:
                row = json.loads(line)
                frame = parse_public_frame(row['input_text'], row['view'])
                yield frame, {'root_id': row['root_id'], 'view': row['view'], 'targets_available': False}
        return

    with targets_path.open(encoding='utf-8') as tf, inputs_path.open(encoding='utf-8') as inf:
        df = diag_path.open(encoding='utf-8') if (entry == 'belief_state_to_request_policy' and diag_path.exists()) else None
        try:
            for target_line in tf:
                target = json.loads(target_line)
                diag = json.loads(next(df)) if df is not None else None
                if diag is not None and diag['root_id'] != target['root_id']:
                    raise ValueError('DIAGNOSTIC_ALIGNMENT')
                for _ in range(2):
                    row = json.loads(next(inf))
                    if row['root_id'] != target['root_id']:
                        raise ValueError('TARGET_ALIGNMENT')
                    frame = parse_public_frame(row['input_text'], row['view'])
                    labels = {
                        'grounding': target['grounding'],
                        'decision': target['decision'],
                        'grounded_observation': target['grounded_observation'],
                        'goal_clauses': target['goal_clauses'],
                        'supervision_masks': target['supervision_masks'],
                    }
                    for field in (
                        'canonical_consequences',
                        'canonical_optimal_actions',
                        'pairwise_consequence_coordinates',
                    ):
                        if allow_diagnostic or target['supervision_masks'][field]:
                            labels[field] = target[field]

                    if entry == 'observation_to_grounding':
                        yield frame, {k: labels[k] for k in ('grounding', 'grounded_observation', 'goal_clauses')}
                    elif entry == 'gold_grounding_to_consequence':
                        if 'canonical_consequences' in labels:
                            yield {
                                'frame': frame,
                                'gold_grounding': labels['grounding'],
                                'gold_grounded_observation': labels['grounded_observation'],
                            }, {'consequences': labels['canonical_consequences']}
                    elif entry == 'gold_consequence_to_decision':
                        if 'canonical_consequences' in labels:
                            yield {'candidate_consequences': labels['canonical_consequences']}, {
                                'decision': labels['decision']
                            }
                    elif entry == 'belief_state_to_request_policy':
                        if diag is None:
                            raise FileNotFoundError(f'Missing diagnostics.jsonl at {diag_path}')
                        yield {
                            'frame': frame,
                            'belief_completions': diag['inquiry_proof']['per_completion_optima'],
                            'requests': frame['requests'],
                            'budget': frame['budget'],
                            'depth_cap': frame['depth_cap'],
                        }, {
                            'decision': target['decision'],
                            'pareto_frontier': diag['inquiry_proof']['pareto_frontier'],
                        }
                    else:
                        yield frame, labels
            if next(inf, None) is not None:
                raise ValueError('EXTRA_INPUT_ROWS')
        finally:
            if df is not None:
                df.close()
