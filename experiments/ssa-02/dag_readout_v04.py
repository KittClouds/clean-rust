"""Amendment2 same-capacity DAG readouts; explicit clock, no grammar admission."""
import re
import torch
from torch import nn
from graph_v04 import (assemble, validate_input, OPERATORS, TIMES,
                       REFERENCE_STATES, SOURCE_TYPES, operator, ref)
from graph import REASONS, significant, extent
from registry_v02 import RELATIONS, ROLE_TYPES

NODES = 12
WIDTH = 192
KINDS = ('CONTENT', 'OPERATOR', 'AND', 'NONE')
ROLES = tuple(ROLE_TYPES)
REFS = ('attribution', 'endorser', 'authority_claimant', 'holder', 'record', 'evidence_scope')
REF_TYPES = (SOURCE_TYPES, SOURCE_TYPES, SOURCE_TYPES, ('agent', 'source', 'record'), ('record', 'source'), ('evidence_scope', 'record', 'source'))
VALUES = (None, 'movement', 'refund')
ENDORSEMENTS = ('UNSPECIFIED', 'ENDORSED', 'DISAVOWED')
AUTHORITIES = ('NOT_ESTABLISHED', 'EXPLICITLY_AUTHORIZED', 'EXPLICITLY_UNAUTHORIZED')
RESIDUALS = tuple(range(-8, 9))
LABELS = dict(kind=KINDS, relation=tuple(RELATIONS), operator=OPERATORS,
              value=VALUES, operator_time=TIMES, proposition_time=TIMES,
              endorsement=ENDORSEMENTS, source_authority=AUTHORITIES, reason=REASONS)


def token_record(tokenizer, row, reference=None):
    validate_input(row)
    prefix = 'Reference time: '+row['reference_time']['value']+'\n'
    encoded = tokenizer(prefix+row['text'], return_offsets_mapping=True, truncation=False)
    if len(encoded['input_ids']) > 192: raise ValueError('OVERLENGTH_NO_TRUNCATION')
    raw_offsets = encoded.pop('offset_mapping')
    offsets = [(max(0, a-len(prefix)), max(0, z-len(prefix))) if z > len(prefix) else (0, 0) for a, z in raw_offsets]
    base, _ = extent(row)
    intervals = []
    for entity in row['entities']:
        spans = []
        for name in (entity['name'], *entity.get('aliases', [])):
            spans.extend((m.start(), m.end()) for m in re.finditer(r'(?<!\w)'+re.escape(name)+r'(?!\w)', row['text'], re.I))
        intervals.append(spans)
    mentions = []
    for owner, spans in enumerate(intervals):
        unique = [(a, z) for a, z in spans if not any(a < y and x < z for other, group in enumerate(intervals) if other != owner for x, y in group)]
        mentions.append([i for i, (x, y) in enumerate(offsets) if x < y and any(x < z and a < y for a, z in unique)])
    result = dict(row=row, encoded=encoded, offsets=offsets, mentions=mentions)
    if reference is None: return result
    from graph_v04 import validate
    validate(row, reference)
    allnodes = {n['id']: n for key in ('contents', 'operators', 'groups') for n in reference[key]}
    entity_index = {e['id']: i for i, e in enumerate(row['entities'])}
    bio = [0]*len(offsets); spans = []; targets = []
    def indexes(span):
        a, z = (v-base for v in span)
        ids = [i for i, (x, y) in enumerate(offsets) if x < y and x < z and a < y]
        if not ids: raise ValueError('NO_TARGET_TOKENS')
        return ids
    for constituent in reference['constituents']:
        ids = indexes(constituent['span'])
        if any(bio[i] for i in ids): raise ValueError('OVERLAPPING_CONSTITUENTS_OUTSIDE_INITIAL_HEAD')
        bio[ids[0]] = 1
        for i in ids[1:]: bio[i] = 2
        spans.append(ids)
        target = {key: [-100]*NODES for key in LABELS}
        target.update(kind=[KINDS.index('NONE')]*NODES, roles=[[-100]*len(ROLES) for _ in range(NODES)],
                      ref_status=[[-100]*len(REFS) for _ in range(NODES)], ref_entity=[[-100]*len(REFS) for _ in range(NODES)],
                      attachment=[-100]*NODES, members=[[-100]*NODES for _ in range(NODES)],
                      evidence=[[-100, -100] for _ in range(NODES)], residuals=[[-100, -100] for _ in range(NODES)], root=-100,
                      acquisition=0 if constituent['status'] == 'ACCOUNTED' else 1)
        if constituent['status'] == 'UNRESOLVED':
            target['reason'][0] = REASONS.index(constituent['reason']); targets.append(target); continue
        if len(constituent['root_ids']) != 1: raise ValueError('MULTI_ROOT_CONSTITUENT_CAPACITY')
        root = constituent['root_ids'][0]; ordered = []; visited = set()
        def walk(node_id):
            if node_id in visited: return
            visited.add(node_id); ordered.append(node_id); node = allnodes[node_id]
            children = node['members'] if node.get('type') == 'AND' else [node['target']] if 'target' in node else []
            for child in children: walk(child)
        walk(root)
        if len(ordered) > NODES: raise ValueError('NODE_OVERFLOW_NO_TRUNCATION')
        node_index = {node_id: i for i, node_id in enumerate(ordered)}; target['root'] = node_index[root]
        for i, node_id in enumerate(ordered):
            node = allnodes[node_id]; kind = 'CONTENT' if 'relation' in node else 'AND' if node['type'] == 'AND' else 'OPERATOR'
            target['kind'][i] = KINDS.index(kind)
            if len(node['evidence_intervals']) != 1: raise ValueError('MULTI_INTERVAL_NODE_CAPACITY')
            a, z = node['evidence_intervals'][0]; evid = indexes([a, z]); first, last = evid[0], evid[-1]
            residuals = [a-base-offsets[first][0], z-base-offsets[last][1]]
            if any(v not in RESIDUALS for v in residuals): raise ValueError('EVIDENCE_RESIDUAL_CAPACITY')
            target['evidence'][i] = [first, last]; target['residuals'][i] = [RESIDUALS.index(v) for v in residuals]
            if kind == 'CONTENT':
                target['relation'][i] = tuple(RELATIONS).index(node['relation']); target['value'][i] = VALUES.index(node['value'])
                target['roles'][i] = [entity_index[node['arguments'][role]] if role in node['arguments'] else len(mentions) for role in ROLES]
            elif kind == 'AND':
                target['members'][i] = [int(ordered[j] in node['members']) for j in range(NODES) if j < len(ordered)] + [0]*(NODES-len(ordered))
            else:
                target['operator'][i] = OPERATORS.index(node['type']); target['attachment'][i] = node_index[node['target']]
                for key in ('operator_time', 'proposition_time'): target[key][i] = TIMES.index(node[key])
                target['endorsement'][i] = ENDORSEMENTS.index(node['endorsement']['status'])
                target['source_authority'][i] = AUTHORITIES.index(node['source_authority']['status'])
                references = [node['attribution'], node['endorsement']['by'], node['source_authority']['by'],
                              node['epistemic']['holder'], node['epistemic']['record'], node['epistemic']['evidence_scope']]
                target['ref_status'][i] = [REFERENCE_STATES.index(v['status']) for v in references]
                target['ref_entity'][i] = [entity_index[v['entity_id']] if v['status'] == 'KNOWN' else len(mentions) for v in references]
        targets.append(target)
    result.update(bio=bio, spans=spans, targets=targets)
    return result


class Readout(nn.Module):
    def __init__(self, arm, hidden=1024, width=WIDTH):
        super().__init__()
        if arm not in ('R1', 'R2'): raise ValueError('ARM')
        self.arm = arm; self.width = width
        self.local = nn.Sequential(nn.Linear(hidden, width), nn.GELU(), nn.LayerNorm(width))
        self.boundary = nn.Linear(width, 3); self.acquisition = nn.Linear(width, 2)
        self.node_queries = nn.Parameter(torch.randn(NODES, width)*.02)
        self.start_query = nn.Linear(width, width, bias=False); self.end_query = nn.Linear(width, width, bias=False)
        self.coordinates = nn.ModuleDict({key: nn.Linear(width, len(values)) for key, values in LABELS.items()})
        self.attachment = nn.Linear(width, NODES); self.members = nn.Linear(width, NODES); self.root = nn.Linear(width, NODES)
        self.residual = nn.Linear(width, 2*len(RESIDUALS)); self.ref_status = nn.Linear(width, len(REFS)*len(REFERENCE_STATES))
        self.key = nn.Linear(width, width, bias=False)
        self.pointer_queries = nn.ModuleList(nn.Linear(width, width, bias=False) for _ in range(len(ROLES)+len(REFS)))
        self.none = nn.Parameter(torch.zeros(len(ROLES)+len(REFS), width))

    def forward(self, hidden, record, spans=None):
        local = self.local(hidden); boundary = self.boundary(local)
        spans = record.get('spans', []) if spans is None else spans
        if not spans: return dict(boundary=boundary, spans=[])
        pooled = torch.stack([local[ids].mean(0) for ids in spans]); queries = pooled[:, None, :]+self.node_queries[None, :, :]
        start = self.start_query(queries) @ local.T / self.width**.5
        end = self.end_query(queries) @ local.T / self.width**.5
        mask = torch.ones(len(spans), len(local), dtype=torch.bool, device=local.device)
        for i, ids in enumerate(spans): mask[i, ids] = False
        start = start.masked_fill(mask[:, None, :], -1e4); end = end.masked_fill(mask[:, None, :], -1e4)
        parts = ((start+end)*.5).softmax(-1) @ local + self.node_queries[None, :, :] if self.arm == 'R2' else queries
        keys = self.key(torch.stack([local[ids].mean(0) if ids else local.new_zeros(self.width) for ids in record['mentions']]))
        def pointer(index, allowed):
            query = self.pointer_queries[index](parts); logits = query @ keys.T / self.width**.5
            absent = [not ids or e['type'] not in allowed for ids, e in zip(record['mentions'], record['row']['entities'])]
            logits = logits.masked_fill(torch.tensor(absent, device=local.device), -1e4)
            return torch.cat([logits, (query*self.none[index]).sum(-1, keepdim=True)/self.width**.5], -1)
        roles = torch.stack([pointer(i, ROLE_TYPES[role]) for i, role in enumerate(ROLES)], 2)
        references = torch.stack([pointer(len(ROLES)+i, kinds) for i, kinds in enumerate(REF_TYPES)], 2)
        result = dict(boundary=boundary, spans=spans, acquisition=self.acquisition(pooled), root=self.root(pooled),
                      attachment=self.attachment(parts), members=self.members(parts), roles=roles, ref_entity=references,
                      ref_status=self.ref_status(parts).reshape(len(spans), NODES, len(REFS), len(REFERENCE_STATES)),
                      start=start, end=end, residuals=self.residual(parts).reshape(len(spans), NODES, 2, len(RESIDUALS)),
                      node_embeddings=parts)
        result.update({key: module(parts) for key, module in self.coordinates.items()})
        return result


def loss(output, record):
    device = output['boundary'].device; terms = {}; denominators = {}
    def add(name, logits, values):
        target = torch.tensor(values, device=device).reshape(-1); count = int((target != -100).sum())
        if count:
            terms[name] = nn.functional.cross_entropy(logits.reshape(-1, logits.shape[-1]), target); denominators[name] = count
    add('composition', output['boundary'], record['bio'])
    if record['targets']:
        for key in (*LABELS, 'root', 'acquisition', 'attachment', 'roles', 'ref_entity', 'ref_status', 'residuals'):
            add(key, output[key], [t[key] for t in record['targets']])
        for key, coordinate in (('start', 0), ('end', 1)):
            add('evidence_'+key, output[key], [[v[coordinate] for v in t['evidence']] for t in record['targets']])
        target = torch.tensor([t['members'] for t in record['targets']], device=device)
        mask = target != -100
        if mask.any():
            terms['group_membership'] = nn.functional.binary_cross_entropy_with_logits(output['members'][mask], target[mask].float())
            denominators['group_membership'] = int(mask.sum())
    return sum(terms.values()), terms, denominators


def unresolved_graph(row, reason='NOT_ACQUIRED'):
    return assemble(row, [], [], [], [dict(id='u', span=list(extent(row)), root_ids=[], status='UNRESOLVED', reason=reason)])


def decode(head, hidden, record):
    from readout import predicted_spans
    row = record['row']; base, end = extent(row)
    try: spans = predicted_spans(head(hidden, record, spans=[])['boundary'], record['offsets'])
    except ValueError: return unresolved_graph(row, 'OVER_CAPACITY')
    output = head(hidden, record, spans=spans); contents = []; operators = []; groups = []; roots = []; constituents = []; covered = bytearray(end-base)
    for i, ids in enumerate(spans):
        span = [base+record['offsets'][ids[0]][0], base+record['offsets'][ids[-1]][1]]
        try:
            if int(output['acquisition'][i].argmax()) != 0: raise ValueError(REASONS[int(output['reason'][i, 0].argmax())])
            cs = []; ops = []; gs = []
            def node_id(index): return f'n{i}-{index}'
            for j, kind_index in enumerate(output['kind'][i].argmax(-1).tolist()):
                kind = KINDS[kind_index]
                if kind == 'NONE': continue
                first = int(output['start'][i, j].argmax()); last = int(output['end'][i, j].argmax()); residual = output['residuals'][i, j].argmax(-1).tolist()
                a = base+record['offsets'][first][0]+RESIDUALS[residual[0]]; z = base+record['offsets'][last][1]+RESIDUALS[residual[1]]
                if not span[0] <= a < z <= span[1]: raise ValueError('INCOMPLETE_ASSERTION')
                evidence = [[a, z]]
                if kind == 'CONTENT':
                    relation = tuple(RELATIONS)[int(output['relation'][i, j].argmax())]; arguments = {}
                    for role in RELATIONS[relation]:
                        index = int(output['roles'][i, j, ROLES.index(role)].argmax())
                        if index == len(row['entities']): raise ValueError('UNRESOLVED_REFERENCE')
                        arguments[role] = row['entities'][index]['id']
                    cs.append(dict(id=node_id(j), relation=relation, arguments=arguments, value=VALUES[int(output['value'][i, j].argmax())], evidence_intervals=evidence))
                elif kind == 'AND':
                    members = [node_id(k) for k, flag in enumerate(output['members'][i, j].sigmoid().tolist()) if flag >= .5]
                    gs.append(dict(id=node_id(j), type='AND', members=members, evidence_intervals=evidence))
                else:
                    references = []
                    for k in range(len(REFS)):
                        status = REFERENCE_STATES[int(output['ref_status'][i, j, k].argmax())]
                        index = int(output['ref_entity'][i, j, k].argmax())
                        if status == 'KNOWN' and index == len(row['entities']): raise ValueError('UNRESOLVED_REFERENCE')
                        references.append(ref(row['entities'][index]['id'] if status == 'KNOWN' else None, status))
                    ops.append(operator(node_id(j), OPERATORS[int(output['operator'][i, j].argmax())], node_id(int(output['attachment'][i, j].argmax())), evidence,
                        operator_time=TIMES[int(output['operator_time'][i, j].argmax())], proposition_time=TIMES[int(output['proposition_time'][i, j].argmax())],
                        attribution=references[0], endorsement=ENDORSEMENTS[int(output['endorsement'][i, j].argmax())], endorser=references[1],
                        source_authority=AUTHORITIES[int(output['source_authority'][i, j].argmax())], authority_claimant=references[2], holder=references[3], record=references[4], evidence_scope=references[5]))
            root = node_id(int(output['root'][i].argmax())); constituent = dict(id=f'c{i}', span=span, root_ids=[root], status='ACCOUNTED', reason=None)
            test_row = dict(row, text=row['text'][span[0]-base:span[1]-base], source_span=span)
            assemble(test_row, cs, ops, [root], [constituent], gs)
            contents.extend(cs); operators.extend(ops); groups.extend(gs); roots.append(root); constituents.append(constituent)
        except (ValueError, KeyError, IndexError) as error:
            reason = str(error) if str(error) in REASONS else 'INCOMPLETE_ASSERTION'
            constituents.append(dict(id=f'c{i}', span=span, root_ids=[], status='UNRESOLVED', reason=reason))
        covered[span[0]-base:span[1]-base] = b'\x01'*(span[1]-span[0])
    index = 0
    while index < len(covered):
        if covered[index]: index += 1; continue
        first = index
        while index < len(covered) and not covered[index]: index += 1
        if any(significant(c) for c in row['text'][first:index]): constituents.append(dict(id=f'gap{first}', span=[base+first, base+index], root_ids=[], status='UNRESOLVED', reason='NOT_ACQUIRED'))
    try: return assemble(row, contents, operators, roots, constituents, groups)
    except ValueError as error:
        if str(error) != 'NODE_CAP': raise
        return unresolved_graph(row, 'OVER_CAPACITY')
