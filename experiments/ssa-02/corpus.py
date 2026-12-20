"""Small Frizz-authored contrasted population, never independent qualification."""
import random
from graph import RELATIONS, assemble, signatures
from common import PACKAGE, SOURCE, digest, jsonl, sha, write

FORMS = {
    'CONSENT': ('{a} consented to the operation', '{a} gave consent'),
    'IDENTITY_VERIFIED': ('{a} has a verified identity', 'identity verification is complete for {a}'),
    'AUTHENTICATED': ('{a} is authenticated', '{a} passed authentication'),
    'ELIGIBLE': ('{a} is eligible', '{a} meets the eligibility requirements'),
    'REFUND_COMPLETED': ('{a} received a completed refund', 'the refund for {a} is complete'),
    'HOLDS': ('{a} holds {o}', '{a} currently possesses {o}'),
    'OWNS': ('{a} owns {o}', '{o} belongs to {a}'),
    'AT': ('{a} is in {l}', '{a} is located at {l}'),
    'OPEN': ('{o} is open', '{o} is not closed'),
    'DELIVERED': ('{o} has been delivered', 'delivery of {o} is complete'),
    'PERMITTED': ('{a} is permitted to request a refund', '{a} has permission for a refund'),
    'REQUESTED': ('{a} requested a refund', '{a} made a refund request'),
    'TRANSFERRED': ('{a} transferred {o} to {b}', '{b} received {o} from {a} in a transfer'),
    'TRUSTS': ('{a} trusts {b}', '{b} is trusted by {a}'),
}
CHAINS = (
    ('ASSERT',), ('ASSERT', 'NEGATE'), ('REPORT',), ('QUOTE',),
    ('HISTORICAL',), ('GOAL',), ('HYPOTHETICAL',), ('UNCERTAIN',),
    ('NOT_STATED',), ('INSUFFICIENT_EVIDENCE',), ('REPORT', 'NEGATE'),
    ('ASSERT', 'NEGATE', 'REPORT'),
)
PREFIX = {
    'NEGATE': ('It is false that ', 'It is not true that '),
    'REPORT': ('{s} reported that ', '{s} says that '),
    'QUOTE': ('{s} is quoted as saying: ', 'In a quotation from {s}: '),
    'HISTORICAL': ('The earlier record established that ', 'In the historical record, '),
    'GOAL': ('The goal is that ', 'The desired outcome is that '),
    'HYPOTHETICAL': ('Suppose hypothetically that ', 'Consider the hypothetical case where '),
    'UNCERTAIN': ('The status is explicitly unknown: ', 'It is explicitly unknown whether '),
    'NOT_STATED': ('The record does not state whether ', 'The status is not stated: '),
    'INSUFFICIENT_EVIDENCE': ('The current evidence does not establish whether ', 'Evidence is insufficient to establish that '),
}
NAMES = ('Nia', 'Devon', 'Mira', 'Ari', 'Robin', 'Jules', 'Sasha', 'Ellis', 'Noor', 'Casey')


def registry(rng, relation):
    names = rng.sample(NAMES, 3)
    values = [('a', 'agent', names[0]), ('b', 'agent', names[1]), ('s', 'agent', names[2])]
    kind = 'door' if relation == 'OPEN' else 'parcel' if relation == 'DELIVERED' else 'key'
    values += [('o', kind, f'{kind} {rng.randrange(100, 999)}'), ('l', 'location', f'room {rng.randrange(10, 99)}')]
    entries = [dict(id=f'e-{rng.getrandbits(48):012x}', type=t, name=n) for _, t, n in values]
    bindings = {key: entry for (key, _, _), entry in zip(values, entries)}
    rng.shuffle(entries)
    return entries, bindings


def assertion(relation, chain, entities, binding, variant=0, offset=0, index=0):
    names = {k: v['name'] for k, v in binding.items()}
    atom = FORMS[relation][variant].format(**names)
    text = atom; trigger_spans = {}; content_span = [0, len(atom)]
    for slot in reversed(range(len(chain))):
        kind = chain[slot]
        if kind == 'ASSERT':
            trigger_spans[slot] = [0, len(text)]
            continue
        prefix = PREFIX[kind][variant].format(**names)
        delta = len(prefix)
        content_span = [x+delta for x in content_span]
        trigger_spans = {k: [x+delta for x in v] for k, v in trigger_spans.items()}
        text = prefix + text
        trigger_spans[slot] = [0, delta]
    text += '.'
    content_id = f'p{index}'
    roles = {'agent': 'a', 'recipient': 'b', 'object': 'o', 'location': 'l'}
    content = dict(id=content_id, relation=relation,
                   arguments={role: binding[roles[role]]['id'] for role in RELATIONS[relation]},
                   value='refund' if relation in ('PERMITTED', 'REQUESTED') else None,
                   evidence_intervals=[[x+offset for x in content_span]])
    target = content_id; operators = []
    for slot in reversed(range(len(chain))):
        kind = chain[slot]; node_id = f'o{index}-{slot}'
        operators.append(dict(id=node_id, type=kind, target=target,
                              source=binding['s']['id'] if kind in ('REPORT', 'QUOTE') else None,
                              time='PAST' if kind == 'HISTORICAL' else 'FUTURE' if kind == 'GOAL' else 'UNSPECIFIED' if kind == 'NEGATE' else 'PRESENT',
                              endorsement='UNSPECIFIED',
                              evidence_intervals=[[x+offset for x in trigger_spans[slot]]]))
        target = node_id
    constituent = dict(id=f'c{index}', span=[offset, offset+len(text)], root_ids=[target], status='ACCOUNTED', reason=None)
    return text, content, operators, target, constituent


def run():
    root = PACKAGE / 'development-v01'; root.mkdir(parents=True, exist_ok=False)
    rows = []; refs = []; split = {}; review = []; pairs = []
    for replica in range(3):
        for relation_index, relation in enumerate(RELATIONS):
            rng = random.Random(12000+replica*100+relation_index)
            entities, bindings = registry(rng, relation)
            family = f'contrast-{replica}-{relation_index}'
            for chain_index, chain in enumerate(CHAINS):
                variant = rng.randrange(2)
                text, content, ops, target, constituent = assertion(relation, chain, entities, bindings, variant)
                row = dict(id=f'{family}-{chain_index}', family=family, text=text, entities=entities,
                           source_span=[0, len(text)], source_status='SOURCE_SELECTED')
                graph = assemble(row, [content], ops, [target], [constituent])
                rows.append(row); refs.append(graph); split[row['id']] = 'TRAIN_VAL' if replica == 2 else 'TRAIN_FIT'
                review.append(dict(id=row['id'], author='Frizz agent', independent_adjudication=False,
                                   explicit_relation=relation, outer_to_inner=list(chain),
                                   meanings=signatures(graph), source_sha256=digest(text)))
            for chain_index in range(1, len(CHAINS)):
                pairs.append(dict(ids=[f'{family}-0', f'{family}-{chain_index}'], kind='CONTENT_INVARIANT_OPERATOR_CHANGE', family=family))
    # Multi-claim frames retain every constituent; actor and registry order vary.
    for replica in range(3):
        for index in range(12):
            rng = random.Random(30000+replica*100+index)
            relations = ('IDENTITY_VERIFIED', 'CONSENT') if index < 6 else ('HOLDS', 'OWNS')
            entities, bindings = registry(rng, relations[0]); text = ''; cs = []; ops = []; roots = []; constituents = []
            for j, relation in enumerate(relations):
                if j: text += '\n'
                chain = CHAINS[(index+j) % len(CHAINS)]
                part, content, operators, target, constituent = assertion(relation, chain, entities, bindings, rng.randrange(2), len(text), j)
                text += part; cs.append(content); ops.extend(operators); roots.append(target); constituents.append(constituent)
            family = f'composition-{replica}-{index}'
            row = dict(id=family, family=family, text=text, entities=entities, source_span=[0, len(text)])
            rows.append(row); refs.append(assemble(row, cs, ops, roots, constituents))
            split[row['id']] = 'TRAIN_VAL' if replica == 2 else 'TRAIN_FIT'
            review.append(dict(id=row['id'], author='Frizz agent', independent_adjudication=False, all_constituents_explicit=True))
    assert {r['family'] for r in rows if split[r['id']] == 'TRAIN_FIT'}.isdisjoint(
        {r['family'] for r in rows if split[r['id']] == 'TRAIN_VAL'})
    jsonl(root / 'INPUTS.jsonl', rows); jsonl(root / 'REFERENCES.jsonl', refs)
    jsonl(root / 'REVIEW.jsonl', review); jsonl(root / 'PAIRS.jsonl', pairs); write(root / 'SPLIT.json', split)
    write(root / 'MANIFEST.json', dict(status='CONTROLLED_DEVELOPMENT_NOT_INDEPENDENT_QUALIFICATION',
          rows=len(rows), fit=sum(v == 'TRAIN_FIT' for v in split.values()), validation=sum(v == 'TRAIN_VAL' for v in split.values()),
          families=len({r['family'] for r in rows}), operators=list(PREFIX), family_disjoint=True,
          authorship='Frizz agent deterministic composition; no human authorship claim',
          linguistic_novelty_claim=False, source_sha256=sha(SOURCE / 'corpus.py'),
          files={p.name: sha(p) for p in root.iterdir() if p.is_file()}))
    print('CORPUS_PASS', len(rows), flush=True)


if __name__ == '__main__':
    run()
