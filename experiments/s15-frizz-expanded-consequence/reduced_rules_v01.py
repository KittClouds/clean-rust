"""TRAIN-only family split and task-wise adaptive-fit rules, no DEV selection."""
import hashlib
import math
from torch.nn import functional as F
from common import *
from campaign_shift_v01 import guard_shift

REDUCED = OUT / 'reduced-campaign-v01'
CONTRACT = REDUCED / 'CONTRACT.json'
SPLIT = REDUCED / 'TRAIN-SPLIT.json'
ACTIVE = ('effects', 'goal', 'numeric')
RULES = {'checkpoints': [0, 4, 8, 12, 16], 'maximum_epochs': 16,
         'minimum_root_support': 200, 'relative_improvement': .02,
         'absolute_improvement': .0001,
         'continue_if': 'At least one same task loss improves materially on BOTH fit-probe and TRAIN-val',
         'near_ceiling_stop': False, 'no_best_checkpoint_selection': True}


def family_bucket(family):
    key = b'FRIZZ_REDUCED_TRAIN_SPLIT_V01\0' + family.encode('utf-8')
    return int.from_bytes(hashlib.sha256(key).digest(), 'big') % 20


def role(family):
    return 'TRAIN_val' if family_bucket(family) == 0 else 'fit'


def scheduler_decision(epoch, current, previous, rules=RULES):
    if epoch not in rules['checkpoints'][1:]:
        raise ValueError('not a declared four-epoch fit-adequacy boundary')
    if epoch >= rules['maximum_epochs']:
        return {'continue': False, 'reason': 'PROSPECTIVE_DOSE_CEILING', 'improving_tasks': []}
    improving, supported = [], []
    names = set(current['fit_probe']) & set(current['TRAIN_val'])
    for name in sorted(names):
        cells = [panel[name] for assessment in (current, previous)
                 for panel in (assessment['fit_probe'], assessment['TRAIN_val'])]
        if any(cell['root_support'] < rules['minimum_root_support'] for cell in cells):
            continue
        if any(not math.isfinite(cell['mean']) for cell in cells):
            raise ValueError('nonfinite fit-adequacy instrument')
        supported.append(name)
        both = []
        for population in ('fit_probe', 'TRAIN_val'):
            old, new = previous[population][name]['mean'], current[population][name]['mean']
            both.append(old - new >= max(rules['absolute_improvement'],
                                        rules['relative_improvement'] * max(abs(old), 1e-8)))
        if all(both):
            improving.append(name)
    return {'continue': bool(improving), 'improving_tasks': improving,
            'supported_tasks': supported,
            'reason': 'PAIRED_TRAIN_IMPROVEMENT' if improving else (
                'TASK_WISE_TRAIN_PLATEAU_NOT_CAPABILITY_CEILING' if supported else
                'INSUFFICIENT_TRAIN_HOLDOUT_SUPPORT')}


def field_losses(out, t):
    """Explicit legal/finite masks; each field remains an independent scalar."""
    legal = t['legal_successor_mask']
    if not legal.any():
        return {}
    result = {}
    bce = F.binary_cross_entropy_with_logits(out['effects'][legal], t['effects'][legal], reduction='none')
    for k, name in enumerate(('actual_add', 'actual_remove', 'operator_add', 'operator_remove')):
        positive = t['effects'][legal, :, k].bool()
        terms = [bce[..., k][mask].mean() for mask in (positive, ~positive) if mask.any()]
        result['effects/' + name] = float(torch.stack(terms).mean())
    for key, names in (('goal', ('added', 'removed', 'progressing')),
                       ('reach', ('dead_end', 'policy_unreachable', 'terminal'))):
        for k, name in enumerate(names):
            result[key + '/' + name] = float(F.binary_cross_entropy_with_logits(out[key][legal, k], t[key][legal, k]))
    for k, name in enumerate(('distance', 'environment_cost', 'policy_cost')):
        finite = legal & t['numeric_mask'][:, k]
        if not finite.any():
            continue
        y = t['numeric'][finite, k]
        logits = out[name][finite]
        result[name + '/regression'] = float(F.smooth_l1_loss(out['numeric'][finite, k], y / (8., 24., 24.)[k]))
        result[name + '/classification'] = float(F.cross_entropy(logits, y.long()))
        target = torch.arange(logits.shape[-1] - 1)[None] >= y[:, None]
        result[name + '/ordinal'] = float(F.mse_loss(logits.softmax(-1).cumsum(-1)[:, :-1], target.float()))
    if any(not math.isfinite(value) for value in result.values()):
        raise ValueError('nonfinite task loss')
    return result


def guard_reduced():
    guard_shift()
    contract = read(CONTRACT)
    if sha(OUT / 'CURRENT-FIT-24-INDEPENDENT-RECHECK-v01.json') != contract['current_fit_recheck_sha256']:
        raise ValueError('current fit boundary binding drift')
    if sha(SPLIT) != contract['TRAIN_split_sha256']:
        raise ValueError('TRAIN family split drift')
    for name, expected in contract['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('reduced source drift ' + name)
    for name, expected in contract['inputs'].items():
        if sha(OUT / name) != expected:
            raise ValueError('reduced input drift ' + name)
    return contract


def guard_cache_headers(split):
    # Each subsequent common.load hashes the full tensor file. Here additionally
    # pin the sidecar-declared identity to the prospective immutable split.
    for directory, bindings in (('TRAIN', split['cache_chunk_bindings']),
                                ('TRAIN-targets', split['target_chunk_bindings'])):
        if {p.name for p in (CACHE / directory).glob('*.pt')} != set(bindings):
            raise ValueError('sealed TRAIN cache chunk inventory drift')
        for name, expected in bindings.items():
            if read((CACHE / directory / name).with_suffix('.json'))['sha256'] != expected:
                raise ValueError('sealed TRAIN cache identity drift ' + directory + '/' + name)
