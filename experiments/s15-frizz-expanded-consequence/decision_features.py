"""Prepared observable-goal pooling and diagnostic-only teacher substitutions."""
import torch

EFFECT_CHANNELS = ('actual_added', 'actual_removed', 'operator_added', 'operator_removed')
NUMERIC_HEADS = ('distance', 'environment_cost', 'policy_cost')
SCALES = (8., 24., 24.)
SWAPS = {
    'all_learned': (),
    'gold_effects': ('effects',),
    'gold_goal_progress': ('goal',),
    'gold_distance_cost': ('numeric', 'reach'),
    'gold_effects_goal_progress': ('effects', 'goal'),
    'gold_effects_distance_cost': ('effects', 'numeric', 'reach'),
    'all_gold_consequence': ('effects', 'goal', 'numeric', 'reach')}


def decoded_fields(prediction):
    """Named output heads only; no latent state, existing utility, or targets."""
    result = {name: prediction[name].sigmoid() for name in ('effects', 'goal', 'reach')}
    result['numeric'] = prediction['numeric'].clone()
    expected = []
    for name, scale in zip(NUMERIC_HEADS, SCALES):
        logits = prediction[name]
        if logits.shape[-1] != int(scale) + 1:
            raise ValueError('frozen numeric class count')
        expected.append(logits.softmax(-1) @ torch.arange(
            logits.shape[-1], dtype=logits.dtype, device=logits.device) / scale)
    result['ordinal'] = torch.stack(expected, -1)
    return result


def substitute(fields, teacher, path):
    """Oracle only: replace available successors, never filter with gold legality.

    Null certified numeric fields retain the learned numeric estimate while their
    explicit reachability categories are substituted. Unavailable/illegal fields
    retain predictions. No availability bit enters the decoder feature vector.
    """
    if path not in SWAPS:
        raise ValueError('undeclared oracle substitution')
    result = {name: value.clone() for name, value in fields.items()}
    selected = SWAPS[path]
    if not selected:
        return result, {'oracle': False, 'replaced_successor_candidates': 0,
                        'finite_numeric_replacements': [0, 0, 0], 'null_numeric_replacements': [0, 0, 0]}
    legal = teacher['legal_successor_mask'].bool()
    for name in ('effects', 'goal', 'reach'):
        if name in selected:
            result[name][legal] = teacher[name][legal]
    finite_counts, null_counts = [0] * 3, [0] * 3
    if 'numeric' in selected:
        for k, scale in enumerate(SCALES):
            finite = legal & teacher['numeric_mask'][:, k]
            value = teacher['numeric'][finite, k] / scale
            result['numeric'][finite, k] = value
            result['ordinal'][finite, k] = value
            finite_counts[k] = int(finite.sum())
            null_counts[k] = int((legal & ~teacher['numeric_mask'][:, k]).sum())
    return result, {'oracle': True, 'replaced_successor_candidates': int(legal.sum()),
                    'finite_numeric_replacements': finite_counts,
                    'null_numeric_replacements': null_counts,
                    'unavailable_or_illegal_fields': 'Predictions retained; no gold menu pruning',
                    'null_numeric_fields': 'No numeric-zero imputation; explicit reach category only',
                    'custody': 'Simulator truth substitution diagnostic, not deployable inference'}


def layout(vocabulary):
    """Public TRAIN predicate vocabulary plus a fixed UNK column."""
    predicates = ['<UNK>', *vocabulary['predicates']]
    names, groups = [], {}

    def group(name, fields):
        start = len(names)
        names.extend(fields)
        groups[name] = (start, len(names))

    summaries = ['fraction', 'count_over_16', 'goal_fact', 'goal_predicate',
                 'goal_entity_overlap', 'candidate_argument_overlap']
    group('effects', [channel + '/' + name for channel in EFFECT_CHANNELS
                     for name in summaries + ['predicate/' + p for p in predicates]])
    group('goal_progress', ['goal_added', 'goal_removed', 'goal_progressing'])
    group('distance', ['distance_regression_scaled', 'distance_expected_class_scaled'])
    group('cost', ['environment_regression_scaled', 'policy_regression_scaled',
                   'environment_expected_class_scaled', 'policy_expected_class_scaled'])
    group('dead_end', ['dead_end', 'policy_unreachable', 'terminal'])
    group('public_edge_cost', ['public_first_edge_cost_over_24'])
    return names, groups


def feature_map(fields, fact_keys, actions, goal, public_edge_cost, vocabulary):
    """Fixed unary consequence summaries grounded by observable identities only."""
    n, f = len(actions), len(fact_keys)
    if fields['effects'].shape != (n, f, 4):
        raise ValueError('candidate/fact consequence binding shape')
    for name in ('goal', 'reach', 'numeric', 'ordinal'):
        if fields[name].shape != (n, 3):
            raise ValueError('named consequence head shape ' + name)
    if len(set(map(tuple, fact_keys))) != f:
        raise ValueError('duplicate observable fact query')
    if len({x['id'] for x in actions}) != n:
        raise ValueError('duplicate observable candidate identity')
    for name, value in fields.items():
        if not torch.isfinite(value).all():
            raise ValueError('nonfinite decoded field ' + name)
    goal_key = (goal['predicate'], *goal['args'])
    goal_entities = set(goal['args'])
    known_predicates = set(vocabulary['predicates'])
    predicates = ['<UNK>', *vocabulary['predicates']]
    probability = fields['effects']
    device, dtype = probability.device, probability.dtype

    def mask(values):
        return torch.tensor(values, device=device, dtype=dtype)

    def pool(weights):
        return (probability * weights[None, :, None]).sum(1) / weights.sum().clamp_min(1)

    exact_goal = mask([tuple(k) == goal_key for k in fact_keys])
    goal_predicate = mask([k[0] == goal['predicate'] for k in fact_keys])
    goal_overlap = mask([bool(set(k[1:]) & goal_entities) for k in fact_keys])
    arguments = torch.stack([mask([bool(set(k[1:]) & set(a['args'].values())) for k in fact_keys])
                             for a in actions])
    arg_pool = (probability * arguments[..., None]).sum(1) / arguments.sum(1).clamp_min(1)[:, None]
    columns = [probability.mean(1) if f else probability.sum(1), probability.sum(1) / 16,
               pool(exact_goal), pool(goal_predicate), pool(goal_overlap), arg_pool]
    for predicate in predicates:
        membership = [k[0] not in known_predicates if predicate == '<UNK>' else k[0] == predicate
                      for k in fact_keys]
        columns.append(pool(mask(membership)))
    effects = torch.stack(columns, -1).flatten(1)
    edge = torch.as_tensor(public_edge_cost, dtype=dtype, device=device)
    if edge.shape != (n,) or not torch.isfinite(edge).all():
        raise ValueError('public edge-cost shape/value')
    result = torch.cat([effects, fields['goal'], fields['numeric'][:, :1], fields['ordinal'][:, :1],
                        fields['numeric'][:, 1:], fields['ordinal'][:, 1:], fields['reach'], edge[:, None] / 24], -1)
    names, _ = layout(vocabulary)
    if result.shape != (n, len(names)) or not torch.isfinite(result).all():
        raise ValueError('downstream feature ABI mismatch')
    return result


def ablate_normalized(features, vocabulary, component):
    """TRAIN-mean replacement in standardized coordinates; no decoder refit."""
    _, groups = layout(vocabulary)
    if component not in ('effects', 'goal_progress', 'distance', 'cost', 'dead_end'):
        raise ValueError('undeclared reverse ablation')
    result = features.clone()
    start, stop = groups[component]
    result[:, start:stop] = 0
    return result
