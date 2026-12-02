"""Re-render intended development meanings under the canonical amended ABI.

Original 540 records are retained. This is Frizz-agent-authored controlled data,
not independent linguistic qualification or a repair to any opened audit.
"""
import random
from common import PACKAGE, SOURCE, digest, jsonl, lines, read, sha, write
from corpus import FORMS, registry
from graph_v04 import assemble, operator, ref, signatures
from registry_v02 import RELATIONS

CLOCK = dict(value='2026-10-11T00:00:00Z', provenance='PUBLIC_INPUT_METADATA')
EXTRA_FORMS = {'ADVISES': ('{a} advises {b}', '{b} receives advice from {a}'),
               'BORROWS': ('{a} borrows {o} from {b}', '{b} lends {o} to {a}')}


def content(relation, bindings, value=None, reversed_roles=False):
    role_names = {'agent': 'b' if reversed_roles else 'a', 'recipient': 'a' if reversed_roles else 'b',
                  'lender': 'b', 'object': 'o', 'location': 'l'}
    return dict(relation=relation, arguments={role: bindings[role_names[role]]['id'] for role in RELATIONS[relation]},
                value='refund' if relation in ('PERMITTED', 'REQUESTED') else value)


def wrap(kind, child, bindings, operator_time='PRESENT', proposition_time=None, **annotations):
    if proposition_time is None: proposition_time = 'PRESENT' if 'relation' in child or child.get('type') == 'AND' and all('relation' in c for c in child['members']) else 'NOT_APPLICABLE'
    if kind in ('REPORT', 'QUOTE'): annotations.setdefault('attribution', ref(bindings['s']['id']))
    if kind == 'UNCERTAIN': annotations.setdefault('holder', ref(bindings['a']['id']))
    if kind in ('EXPLICIT_UNKNOWN', 'NOT_STATED'): annotations.setdefault('record', ref(bindings['r']['id']))
    if kind == 'INSUFFICIENT_EVIDENCE': annotations.setdefault('evidence_scope', ref(bindings['scope']['id']))
    return dict(type=kind, child=child, operator_time=operator_time, proposition_time=proposition_time, annotations=annotations)


def build(row_id, family, entities, bindings, expressions, variant=0):
    by_id = {e['id']: e for e in entities}; cs = []; ops = []; gs = []; node_count = 0
    names = {k: e['name'] for k, e in bindings.items()}
    def named(reference): return by_id[reference['entity_id']]['name']
    def emit(expression, offset):
        nonlocal node_count
        node_id = f'n{node_count}'; node_count += 1
        if 'relation' in expression:
            relation = expression['relation']; role_names = dict(names)
            for role, entity_id in expression['arguments'].items():
                key = {'agent': 'a', 'recipient': 'b', 'lender': 'b', 'object': 'o', 'location': 'l'}[role]
                role_names[key] = by_id[entity_id]['name']
            text = (FORMS if relation in FORMS else EXTRA_FORMS)[relation][variant].format(**role_names)
            cs.append(dict(id=node_id, **expression, evidence_intervals=[[offset, offset+len(text)]]))
            return text, node_id
        if expression['type'] == 'AND':
            text = ''; members = []
            for child in expression['members']:
                if text: text += ' and '
                part, child_id = emit(child, offset+len(text)); text += part; members.append(child_id)
            gs.append(dict(id=node_id, type='AND', members=members, evidence_intervals=[[offset, offset+len(text)]]))
            return text, node_id
        kind = expression['type']; annotations = expression['annotations']
        event = 'Now, ' if expression['operator_time'] == 'PRESENT' else 'Earlier, ' if expression['operator_time'] == 'PAST' else ''
        prefixes = {
            'ASSERT': lambda: 'it is directly asserted that ', 'NEGATE': lambda: 'it is false that ',
            'REPORT': lambda: named(annotations['attribution'])+' reports that ',
            'QUOTE': lambda: named(annotations['attribution'])+' is quoted as saying that ',
            'GOAL': lambda: 'the goal is that ', 'HYPOTHETICAL': lambda: 'suppose hypothetically that ',
            'UNCERTAIN': lambda: named(annotations['holder'])+' is uncertain whether ',
            'EXPLICIT_UNKNOWN': lambda: named(annotations['record'])+' explicitly records the status as unknown for ',
            'NOT_STATED': lambda: named(annotations['record'])+' does not state whether ',
            'INSUFFICIENT_EVIDENCE': lambda: named(annotations['evidence_scope'])+' supplies insufficient evidence to establish whether ',
        }
        prefix = event+prefixes[kind]()
        if annotations.get('endorsement') in ('ENDORSED', 'DISAVOWED'):
            prefix = named(annotations['endorser'])+(' endorses' if annotations['endorsement'] == 'ENDORSED' else ' disavows')+' this report: '+prefix
        if annotations.get('source_authority') in ('EXPLICITLY_AUTHORIZED', 'EXPLICITLY_UNAUTHORIZED'):
            prefix = named(annotations['authority_claimant'])+(' declares the source authorized' if annotations['source_authority'] == 'EXPLICITLY_AUTHORIZED' else ' declares the source unauthorized')+' for this claim: '+prefix
        prefix += {'PRESENT': 'for the present state, ', 'PAST': 'for the earlier state, ', 'FUTURE': 'for the future state, ',
                   'UNSPECIFIED': '', 'NOT_APPLICABLE': ''}[expression['proposition_time']]
        part, child_id = emit(expression['child'], offset+len(prefix))
        ops.append(operator(node_id, kind, child_id, [[offset, offset+len(prefix)]],
                            operator_time=expression['operator_time'], proposition_time=expression['proposition_time'], **annotations))
        return prefix+part, node_id
    text = ''; roots = []; constituents = []
    for index, expression in enumerate(expressions):
        if text: text += '\n'
        offset = len(text); part, node_id = emit(expression, offset); text += part+'.'
        roots.append(node_id); constituents.append(dict(id=f'c{index}', span=[offset, len(text)], root_ids=[node_id], status='ACCOUNTED', reason=None))
    row = dict(id=row_id, family=family, text=text, entities=entities, source_span=[0, len(text)], reference_time=dict(CLOCK))
    return row, assemble(row, cs, ops, roots, constituents, gs)


def supplement_entities(entities, seed):
    rng = random.Random(seed); copied = [dict(e) for e in entities]
    added = [dict(id=f'record-{seed}', type='record', name=f'Record {rng.randrange(100,999)}'),
             dict(id=f'evidence-{seed}', type='evidence_scope', name=f'Inspection {rng.randrange(100,999)}')]
    copied.extend(added); rng.shuffle(copied)
    return copied, added


def run():
    original = PACKAGE / 'development-v01'; manifest = read(original / 'MANIFEST.json')
    for name, expected in manifest['files'].items(): assert sha(original / name) == expected
    old_rows = list(lines(original / 'INPUTS.jsonl')); old_refs = list(lines(original / 'REFERENCES.jsonl')); old_split = read(original / 'SPLIT.json')
    rows = []; refs = []; split = {}; reviews = []; pairs = []
    def add(row, graph, partition):
        rows.append(row); refs.append(graph); split[row['id']] = partition
        reviews.append(dict(id=row['id'], author='Frizz agent', independent_adjudication=False,
                            complete_targets=signatures(graph), all_constituents_explicit=True))
    for index, (old, old_graph) in enumerate(zip(old_rows, old_refs)):
        entities, added = supplement_entities(old['entities'], 90000+int(old['family'].split('-')[1])*1000+int(old['family'].split('-')[2]))
        by_id = {e['id']: e for e in entities}; expressions = []
        for root in old_graph['roots']:
            old_nodes = {n['id']: n for n in [*old_graph['contents'], *old_graph['operators']]}; chain = []; node = old_nodes[root]
            while 'target' in node: chain.append(node); node = old_nodes[node['target']]
            # Existing neutral roles are reused, not owner/subject heuristics.
            a_id = node['arguments'].get('agent', next(e['id'] for e in entities if e['type'] == 'agent'))
            source_id = next((o['source'] for o in chain if o['source']), next(e['id'] for e in entities if e['type'] == 'agent' and e['id'] != a_id))
            b_id = node['arguments'].get('recipient', next(e['id'] for e in entities if e['type'] == 'agent' and e['id'] not in (a_id, source_id)))
            bindings = dict(a=by_id[a_id], b=by_id[b_id], s=by_id[source_id], r=added[0], scope=added[1])
            bindings['o'] = next(e for e in entities if e['type'] in ('key', 'door', 'parcel'))
            bindings['l'] = next(e for e in entities if e['type'] == 'location')
            expression = {k: node[k] for k in ('relation', 'arguments', 'value')}
            for op in reversed(chain):
                kind = 'EXPLICIT_UNKNOWN' if op['type'] == 'UNCERTAIN' else 'ASSERT' if op['type'] == 'HISTORICAL' else op['type']
                event = 'PAST' if op['type'] == 'HISTORICAL' else 'NOT_APPLICABLE' if kind == 'NEGATE' else 'PRESENT'
                time = 'PAST' if op['type'] == 'HISTORICAL' else 'FUTURE' if kind == 'GOAL' else None
                expression = wrap(kind, expression, bindings, event, time)
            expressions.append(expression)
        row, graph = build(old['id'], old['family'], entities, bindings, expressions, index % 2)
        add(row, graph, old_split[old['id']])
    # Scope, source and time contrasts with identical public bindings.
    for replica in range(3):
        rng = random.Random(81000+replica); entities, bindings = registry(rng, 'CONSENT')
        entities, added = supplement_entities(entities, 81000+replica); bindings.update(r=added[0], scope=added[1])
        p, q = content('CONSENT', bindings), content('IDENTITY_VERIFIED', bindings)
        group = dict(type='AND', members=[p, q]); family = f'scope-{replica}'
        examples = [wrap('REPORT', group, bindings),
                    dict(type='AND', members=[wrap('REPORT', p, bindings), wrap('ASSERT', q, bindings)]),
                    wrap('ASSERT', wrap('NEGATE', group, bindings, 'NOT_APPLICABLE'), bindings),
                    dict(type='AND', members=[wrap('ASSERT', wrap('NEGATE', p, bindings, 'NOT_APPLICABLE'), bindings), wrap('ASSERT', q, bindings)]),
                    wrap('REPORT', p, bindings, 'PRESENT', 'PAST'), wrap('REPORT', p, bindings, 'PAST', 'PRESENT'),
                    wrap('REPORT', p, bindings, endorsement='ENDORSED', endorser=ref(bindings['b']['id'])),
                    wrap('REPORT', p, bindings, endorsement='DISAVOWED', endorser=ref(bindings['b']['id'])),
                    wrap('REPORT', p, bindings, source_authority='EXPLICITLY_AUTHORIZED', authority_claimant=ref(bindings['r']['id'])),
                    wrap('REPORT', p, bindings, source_authority='EXPLICITLY_UNAUTHORIZED', authority_claimant=ref(bindings['r']['id'])),
                    wrap('UNCERTAIN', p, bindings), wrap('EXPLICIT_UNKNOWN', p, bindings)]
        for index, expression in enumerate(examples):
            row, graph = build(f'{family}-{index}', family, entities, bindings, [expression], index % 2)
            add(row, graph, 'TRAIN_VAL' if replica == 2 else 'TRAIN_FIT')
        for a, b in ((0,1),(2,3),(4,5),(6,7),(8,9),(10,11)):
            pairs.append(dict(ids=[f'{family}-{a}',f'{family}-{b}'], family=family, kind='SEMANTIC_INTERVENTION'))
        # New nonprojectable registry and explicit role reversal.
        for relation in ('ADVISES', 'BORROWS', 'TRUSTS'):
            family = f'nonbank-{replica}-{relation}'
            for index, chain in enumerate(('ASSERT','REPORT','GOAL')):
                expression = wrap(chain, content(relation, bindings), bindings, proposition_time='FUTURE' if chain == 'GOAL' else None)
                row, graph = build(f'{family}-{index}', family, entities, bindings, [expression], index % 2)
                add(row, graph, 'TRAIN_VAL' if replica == 2 else 'TRAIN_FIT')
    assert {r['family'] for r in rows if split[r['id']] == 'TRAIN_FIT'}.isdisjoint({r['family'] for r in rows if split[r['id']] == 'TRAIN_VAL'})
    root = PACKAGE / 'development-v03'; root.mkdir(parents=True, exist_ok=False)
    jsonl(root / 'INPUTS.jsonl', rows); jsonl(root / 'REFERENCES.jsonl', refs); jsonl(root / 'REVIEW.jsonl', reviews)
    jsonl(root / 'PAIRS.jsonl', pairs); write(root / 'SPLIT.json', split)
    write(root / 'MANIFEST.json', dict(status='DEVELOPMENT_ONLY_PENDING_PREFIT_BINDING', rows=len(rows),
          fit=sum(v == 'TRAIN_FIT' for v in split.values()), validation=sum(v == 'TRAIN_VAL' for v in split.values()),
          family_disjoint=True, independent_linguistic_qualification=False, author='Frizz agent',
          original_540_preserved=True, original_manifest_sha256=sha(original / 'MANIFEST.json'),
          source_sha256=sha(SOURCE / 'development_v03.py'), files={p.name: sha(p) for p in root.iterdir() if p.is_file()}))
    print('AMENDED_DEVELOPMENT', len(rows), flush=True)


if __name__ == '__main__': run()
