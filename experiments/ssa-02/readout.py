"""Matched flat/factored frozen-token readouts. No action or world inputs.

Both arms emit the same bounded operator chain contract and evidence targets.
R1 semantic heads pool the complete assertion. R2 semantic heads pool separately
localized content/operators via learned attention, with independently supervised
evidence boundaries. Slot order is outer-to-inner, not a grammar dispatcher.
"""
import re
import torch
from torch import nn
from graph import (RELATIONS, ROLES, OPERATORS, TIMES, ENDORSEMENTS, REASONS,
                   assemble, extent, significant, valid_role, validate_input)

SLOTS = 4
RELATION_LABELS = (*RELATIONS, 'UNRESOLVED')
OPERATOR_LABELS = (*OPERATORS, 'NONE')
VALUES = (None, 'movement', 'refund')
RESIDUALS = tuple(range(-8, 9))


def token_record(tokenizer, row, reference=None):
    validate_input(row)
    encoded = tokenizer(row['text'], return_offsets_mapping=True, truncation=False)
    if len(encoded['input_ids']) > 192:
        raise ValueError('OVERLENGTH_NO_TRUNCATION')
    offsets = encoded.pop('offset_mapping'); base, _ = extent(row)
    intervals = []
    for entity in row['entities']:
        spans = []
        for name in (entity['name'], *entity.get('aliases', [])):
            spans.extend((m.start(), m.end()) for m in re.finditer(r'(?<!\w)'+re.escape(name)+r'(?!\w)', row['text'], re.I))
        intervals.append(spans)
    mentions = []
    for owner, spans in enumerate(intervals):
        unique = [(a, z) for a, z in spans if not any(a < y and x < z for other, group in enumerate(intervals)
                    if other != owner for x, y in group)]
        mentions.append([i for i, (x, y) in enumerate(offsets) if x < y and any(x < z and a < y for a, z in unique)])
    result = dict(row=row, encoded=encoded, offsets=offsets, mentions=mentions)
    if reference is None:
        return result
    nodes = {n['id']: n for n in [*reference['contents'], *reference['operators']]}
    bio = [0] * len(offsets); spans = []; targets = []
    entity_index = {e['id']: i for i, e in enumerate(row['entities'])}
    def indexes(span):
        a, z = (v-base for v in span)
        selected = [i for i, (x, y) in enumerate(offsets) if x < y and x < z and a < y]
        if not selected:
            raise ValueError('NO_TARGET_TOKENS')
        return selected
    def evidence_target(node):
        if len(node['evidence_intervals']) != 1:
            raise ValueError('MULTI_INTERVAL_OUTSIDE_INITIAL_HEAD')
        a, z = node['evidence_intervals'][0]; ids = indexes([a, z])
        first, last = ids[0], ids[-1]
        residuals = (a-base-offsets[first][0], z-base-offsets[last][1])
        if any(v not in RESIDUALS for v in residuals):
            raise ValueError('EVIDENCE_RESIDUAL_OUTSIDE_HEAD')
        return [first, last], [RESIDUALS.index(v) for v in residuals]
    for constituent in reference['constituents']:
        ids = indexes(constituent['span'])
        if any(bio[i] for i in ids):
            raise ValueError('OVERLAPPING_CONSTITUENTS_OUTSIDE_INITIAL_HEAD')
        bio[ids[0]] = 1
        for i in ids[1:]: bio[i] = 2
        spans.append(ids)
        if constituent['status'] == 'UNRESOLVED':
            targets.append(dict(relation=len(RELATIONS), reason=REASONS.index(constituent['reason']),
                                value=-100, roles=[-100]*len(ROLES), operators=[len(OPERATORS)]*SLOTS,
                                times=[-100]*SLOTS, endorsements=[-100]*SLOTS, sources=[-100]*SLOTS,
                                attachments=[-100]*SLOTS, evidence=[[-100, -100]]*(SLOTS+1),
                                residuals=[[-100, -100]]*(SLOTS+1)))
            continue
        if len(constituent['root_ids']) != 1:
            raise ValueError('MULTI_ROOT_CONSTITUENT_OUTSIDE_INITIAL_HEAD')
        chain = []; node = nodes[constituent['root_ids'][0]]
        while 'target' in node:
            chain.append(node); node = nodes[node['target']]
        if len(chain) > SLOTS:
            raise ValueError('OPERATOR_OVERFLOW_NO_TRUNCATION')
        e, residual = evidence_target(node)
        target = dict(relation=list(RELATIONS).index(node['relation']), reason=-100, value=VALUES.index(node['value']),
                      roles=[entity_index[node['arguments'][role]] if role in node['arguments'] else len(mentions) for role in ROLES],
                      operators=[], times=[], endorsements=[], sources=[], attachments=[], evidence=[e], residuals=[residual])
        for slot in range(SLOTS):
            operator = chain[slot] if slot < len(chain) else None
            target['operators'].append(OPERATORS.index(operator['type']) if operator else len(OPERATORS))
            target['times'].append(TIMES.index(operator['time']) if operator else -100)
            target['endorsements'].append(ENDORSEMENTS.index(operator['endorsement']) if operator else -100)
            target['sources'].append(entity_index[operator['source']] if operator and operator['source'] else len(mentions) if operator else -100)
            target['attachments'].append(slot+2 if slot+1 < len(chain) else 0 if operator else -100)
            if operator:
                e, r = evidence_target(operator)
            else:
                e, r = [-100, -100], [-100, -100]
            target['evidence'].append(e); target['residuals'].append(r)
        targets.append(target)
    result.update(bio=bio, spans=spans, targets=targets)
    return result


class Readout(nn.Module):
    def __init__(self, arm, hidden=1024, width=192):
        super().__init__()
        if arm not in ('R1', 'R2'): raise ValueError('ARM')
        self.arm = arm; self.width = width
        self.local = nn.Sequential(nn.Linear(hidden, width), nn.GELU(), nn.LayerNorm(width))
        self.boundary = nn.Linear(width, 3)
        self.part_queries = nn.Parameter(torch.randn(SLOTS+1, width)*.02)
        self.evidence_query = nn.Linear(width, width, bias=False)
        self.evidence_end_query = nn.Linear(width, width, bias=False)
        self.residual = nn.Linear(width, 2*len(RESIDUALS))
        self.relation = nn.Linear(width, len(RELATION_LABELS)); self.value = nn.Linear(width, len(VALUES))
        self.reason = nn.Linear(width, len(REASONS))
        self.operator = nn.Linear(width, len(OPERATOR_LABELS)); self.time = nn.Linear(width, len(TIMES))
        self.endorsement = nn.Linear(width, len(ENDORSEMENTS)); self.attachment = nn.Linear(width, SLOTS+1)
        self.key = nn.Linear(width, width, bias=False)
        self.role_queries = nn.ModuleList(nn.Linear(width, width, bias=False) for _ in ROLES)
        self.source_query = nn.Linear(width, width, bias=False)
        self.none = nn.Parameter(torch.zeros(len(ROLES)+1, width))

    def forward(self, hidden, record, spans=None):
        local = self.local(hidden); boundary = self.boundary(local)
        spans = record.get('spans', []) if spans is None else spans
        if not spans: return dict(boundary=boundary, spans=[])
        pooled = torch.stack([local[ids].mean(0) for ids in spans])
        queries = pooled[:, None, :] + self.part_queries[None, :, :]
        start = self.evidence_query(queries) @ local.T / self.width**.5
        end = self.evidence_end_query(queries) @ local.T / self.width**.5
        mask = torch.ones(len(spans), len(local), dtype=torch.bool, device=local.device)
        for i, ids in enumerate(spans): mask[i, ids] = False
        start = start.masked_fill(mask[:, None, :], -1e4); end = end.masked_fill(mask[:, None, :], -1e4)
        if self.arm == 'R2':
            parts = ((start+end)*.5).softmax(-1) @ local
            parts = parts + self.part_queries[None, :, :]
        else:
            parts = queries
        content = parts[:, 0]; operators = parts[:, 1:]
        entity_keys = self.key(torch.stack([local[ids].mean(0) if ids else local.new_zeros(self.width) for ids in record['mentions']]))
        def pointer(query, index, role):
            scores = query @ entity_keys.T / self.width**.5
            disallowed = [not ids or not valid_role(role, e['type']) for ids, e in zip(record['mentions'], record['row']['entities'])]
            scores = scores.masked_fill(torch.tensor(disallowed, device=local.device), -1e4)
            return torch.cat([scores, (query*self.none[index]).sum(-1, keepdim=True)/self.width**.5], -1)
        roles = torch.stack([pointer(query(content), i, role) for i, (role, query) in enumerate(zip(ROLES, self.role_queries))], 1)
        sources = pointer(self.source_query(operators), len(ROLES), 'agent')
        return dict(boundary=boundary, spans=spans, relation=self.relation(content), value=self.value(content), reason=self.reason(content),
                    roles=roles, operators=self.operator(operators), times=self.time(operators), endorsements=self.endorsement(operators),
                    sources=sources, attachments=self.attachment(operators), start=start, end=end,
                    residuals=self.residual(parts).reshape(len(spans), SLOTS+1, 2, len(RESIDUALS)), content_embedding=content)


def loss(output, record):
    device = output['boundary'].device; terms = {}; denominators = {}
    def add(name, logits, targets):
        target = torch.tensor(targets, device=device); target = target.reshape(-1)
        logits = logits.reshape(-1, logits.shape[-1]); count = int((target != -100).sum())
        if count:
            terms[name] = nn.functional.cross_entropy(logits, target); denominators[name] = count
    add('composition', output['boundary'], record['bio'])
    if record['targets']:
        for key in ('relation', 'value', 'reason', 'roles', 'operators', 'times', 'endorsements', 'sources', 'attachments', 'residuals'):
            add(key, output[key], [target[key] for target in record['targets']])
        add('evidence_start', output['start'], [[x[0] for x in t['evidence']] for t in record['targets']])
        add('evidence_end', output['end'], [[x[1] for x in t['evidence']] for t in record['targets']])
    return sum(terms.values()), terms, denominators


def predicted_spans(logits, offsets):
    spans = []; current = []
    for index, (label, (a, z)) in enumerate(zip(logits.argmax(-1).tolist(), offsets)):
        if a == z: label = 0
        if label in (0, 1):
            if current: spans.append(current); current = []
        if label in (1, 2): current.append(index)
    if current: spans.append(current)
    if len(spans) > 16: raise ValueError('CLAIM_OVERFLOW_NO_TRUNCATION')
    return spans


def unresolved_graph(row, reason='NOT_ACQUIRED'):
    a, z = extent(row)
    return assemble(row, [], [], [], [dict(id='unresolved', span=[a, z], root_ids=[], status='UNRESOLVED', reason=reason)])


def decode(head, hidden, record):
    row = record['row']; base, end = extent(row)
    initial = head(hidden, record, spans=[])
    try: spans = predicted_spans(initial['boundary'], record['offsets'])
    except ValueError: return unresolved_graph(row, 'OVER_CAPACITY')
    output = head(hidden, record, spans=spans); contents = []; operators = []; roots = []; constituents = []; covered = bytearray(end-base)
    offsets = record['offsets']
    for i, ids in enumerate(spans):
        span = [base+offsets[ids[0]][0], base+offsets[ids[-1]][1]]
        def evidence(part):
            first = int(output['start'][i, part].argmax()); last = int(output['end'][i, part].argmax())
            residual = output['residuals'][i, part].argmax(-1).tolist()
            a = base+offsets[first][0]+RESIDUALS[residual[0]]
            z = base+offsets[last][1]+RESIDUALS[residual[1]]
            if not span[0] <= a < z <= span[1]: raise ValueError('PREDICTED_EVIDENCE')
            return [[a, z]]
        try:
            relation = RELATION_LABELS[int(output['relation'][i].argmax())]
            if relation == 'UNRESOLVED': raise ValueError('UNRESOLVED_RELATION')
            arguments = {}
            for role in RELATIONS[relation]:
                index = int(output['roles'][i, ROLES.index(role)].argmax())
                if index == len(row['entities']): raise ValueError('UNRESOLVED_REFERENCE')
                arguments[role] = row['entities'][index]['id']
            c = dict(id=f'p{i}', relation=relation, arguments=arguments, value=VALUES[int(output['value'][i].argmax())], evidence_intervals=evidence(0))
            kinds = [OPERATOR_LABELS[x] for x in output['operators'][i].argmax(-1).tolist()]
            n = next((j for j, kind in enumerate(kinds) if kind == 'NONE'), SLOTS)
            if n == 0 or any(kind != 'NONE' for kind in kinds[n:]): raise ValueError('OPERATOR_CHAIN_GAP')
            ops = []
            for slot in range(n):
                index = int(output['sources'][i, slot].argmax()); attachment = int(output['attachments'][i, slot].argmax())
                target = c['id'] if attachment == 0 else f'o{i}-{attachment-1}'
                ops.append(dict(id=f'o{i}-{slot}', type=kinds[slot], target=target,
                                source=None if index == len(row['entities']) else row['entities'][index]['id'],
                                time=TIMES[int(output['times'][i, slot].argmax())],
                                endorsement=ENDORSEMENTS[int(output['endorsements'][i, slot].argmax())], evidence_intervals=evidence(slot+1)))
            root = ops[0]['id']; constituent = dict(id=f'c{i}', span=span, root_ids=[root], status='ACCOUNTED', reason=None)
            test_row = dict(row, text=row['text'][span[0]-base:span[1]-base], source_span=span)
            assemble(test_row, [c], ops, [root], [constituent])
            contents.append(c); operators.extend(ops); roots.append(root); constituents.append(constituent)
        except (ValueError, KeyError, IndexError) as error:
            reason = str(error) if str(error) in REASONS else 'INCOMPLETE_ASSERTION'
            constituents.append(dict(id=f'c{i}', span=span, root_ids=[], status='UNRESOLVED', reason=reason))
        covered[span[0]-base:span[1]-base] = b'\x01'*(span[1]-span[0])
    index = 0
    while index < len(covered):
        if covered[index]: index += 1; continue
        first = index
        while index < len(covered) and not covered[index]: index += 1
        if any(significant(c) for c in row['text'][first:index]):
            constituents.append(dict(id=f'gap{first}', span=[base+first, base+index], root_ids=[], status='UNRESOLVED', reason='NOT_ACQUIRED'))
    return assemble(row, contents, operators, roots, constituents)
