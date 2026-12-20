"""CPU mask indices with the same ordered loss reductions as losses.py."""
import torch
from torch.nn import functional as F
from losses import SCALE


def plan_loss(teachers):
    legal = teachers['legal_successor_mask']
    if legal.device.type != 'cpu':
        raise ValueError('plan only from CPU TRAIN teacher masks')
    ids = legal.nonzero().flatten()
    sections = {'legal': ids}
    if len(ids):
        y = teachers['effects'][ids]
        for k in range(4):
            positive = y[..., k].bool().flatten()
            sections['positive-' + str(k)] = positive.nonzero().flatten()
            sections['negative-' + str(k)] = (~positive).nonzero().flatten()
    for k in range(3):
        sections['numeric-' + str(k)] = (legal & teachers['numeric_mask'][:, k]).nonzero().flatten()
    ordered = sections['numeric-0']
    sections['ordered'] = ordered
    cost = teachers['numeric'][ordered, 0]
    sections['pairs'] = (cost[:, None] < cost[None, :]).flatten().nonzero().flatten()
    offsets, pieces, size = {}, [], 0
    for key, value in sections.items():
        offsets[key] = (size, size + len(value))
        pieces.append(value)
        size += len(value)
    return {'indices': torch.cat(pieces), 'offsets': offsets}


def device_plan(plan, device):
    packed = plan['indices'].to(device)
    return {key: packed[a:b] for key, (a, b) in plan['offsets'].items()}


def consequence_loss(out, t, active, plan):
    ids = plan['legal']
    zero = out['state'].sum() * 0
    parts = {}
    if not len(ids):
        return zero, parts
    if 'effects' in active:
        y, p = t['effects'].index_select(0, ids), out['effects'].index_select(0, ids)
        bce = F.binary_cross_entropy_with_logits(p, y, reduction='none')
        fields = []
        for k in range(4):
            terms = []
            for prefix in ('positive-', 'negative-'):
                ix = plan[prefix + str(k)]
                if len(ix):
                    terms.append(bce[..., k].reshape(-1).index_select(0, ix).mean())
            fields.append(torch.stack(terms).mean())
        parts['effects'] = torch.stack(fields).mean()
    if 'goal' in active:
        parts['goal'] = F.binary_cross_entropy_with_logits(out['goal'].index_select(0, ids), t['goal'].index_select(0, ids))
    if 'numeric' in active:
        parts['reach'] = F.binary_cross_entropy_with_logits(out['reach'].index_select(0, ids), t['reach'].index_select(0, ids))
        scale = SCALE.to(out['state'].device)
        terms, class_terms, ordinal = [], [], []
        for k, name in enumerate(('distance', 'environment_cost', 'policy_cost')):
            ix = plan['numeric-' + str(k)]
            if not len(ix):
                continue
            y = t['numeric'].index_select(0, ix)[:, k]
            logits = out[name].index_select(0, ix)
            terms.append(F.smooth_l1_loss(out['numeric'].index_select(0, ix)[:, k], y / scale[k]))
            class_terms.append(F.cross_entropy(logits, y.long()))
            cdf = logits.softmax(-1).cumsum(-1)[:, :-1]
            target = torch.arange(logits.shape[-1] - 1, device=y.device)[None] >= y[:, None]
            ordinal.append(F.mse_loss(cdf, target.float()))
        if terms:
            parts['regression'] = torch.stack(terms).mean()
            parts['classification'] = torch.stack(class_terms).mean()
            parts['ordinal'] = torch.stack(ordinal).mean()
    if 'ordering' in active:
        ordered, pairs = plan['ordered'], plan['pairs']
        if len(ordered) > 1 and len(pairs):
            u = out['utility'].index_select(0, ordered)
            delta = (u[:, None] - u[None, :]).reshape(-1).index_select(0, pairs)
            parts['ordering'] = F.softplus(-delta).mean()
    return sum(parts.values(), zero), parts
