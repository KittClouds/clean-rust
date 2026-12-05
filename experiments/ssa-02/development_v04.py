"""Final bounded development additions: matched predicate/role controls.

Retains all prior corpus versions. No independent qualification claim.
"""
import random
from common import PACKAGE, SOURCE, lines, read, sha, jsonl, write
from development_v03 import build, content, wrap, supplement_entities
from corpus import registry
from graph_v04 import signatures, validate


def run():
    old = PACKAGE / 'development-v03'; manifest = read(old / 'MANIFEST.json')
    for name, expected in manifest['files'].items(): assert sha(old / name) == expected
    rows = list(lines(old / 'INPUTS.jsonl')); refs = list(lines(old / 'REFERENCES.jsonl'))
    reviews = list(lines(old / 'REVIEW.jsonl')); pairs = list(lines(old / 'PAIRS.jsonl')); split = read(old / 'SPLIT.json')
    for replica in range(3):
        entities, bindings = registry(random.Random(88000+replica), 'CONSENT')
        entities, added = supplement_entities(entities, 88000+replica)
        bindings.update(r=added[0], scope=added[1]); family = f'binding-{replica}'
        expressions = [wrap(kind, content(relation, bindings, reversed_roles=reverse), bindings)
                       for kind, relation, reverse in (
                           ('ASSERT', 'CONSENT', False), ('ASSERT', 'IDENTITY_VERIFIED', False),
                           ('REPORT', 'CONSENT', False), ('ASSERT', 'TRUSTS', False),
                           ('ASSERT', 'TRUSTS', True), ('REPORT', 'TRUSTS', False))]
        for index, expression in enumerate(expressions):
            row, graph = build(f'{family}-{index}', family, entities, bindings, [expression], 0)
            rows.append(row); refs.append(graph)
            split[row['id']] = 'TRAIN_VAL' if replica == 2 else 'TRAIN_FIT'
            reviews.append(dict(id=row['id'], author='Frizz agent', independent_adjudication=False,
                                complete_targets=signatures(graph), all_constituents_explicit=True))
        for a, b, kind in ((0,1,'RELATION'), (0,2,'OPERATOR'), (3,4,'ROLE'), (3,5,'OPERATOR')):
            pairs.append(dict(ids=[f'{family}-{a}', f'{family}-{b}'], family=family, kind=kind))
    # All original families supply content-preserving operator contrasts too.
    grouped = {}
    for row, graph in zip(rows, refs):
        validate(row, graph)
        if row['family'].startswith('family-') and len(graph['contents']) == 1:
            grouped.setdefault(row['family'], []).append(row['id'])
    for family, ids in grouped.items():
        for other in ids[1:]: pairs.append(dict(ids=[ids[0],other], family=family, kind='OPERATOR'))
    assert {r['family'] for r in rows if split[r['id']] == 'TRAIN_FIT'}.isdisjoint(
           {r['family'] for r in rows if split[r['id']] == 'TRAIN_VAL'})
    root = PACKAGE / 'development-v04'; root.mkdir(exist_ok=False)
    for name, values in (('INPUTS',rows),('REFERENCES',refs),('REVIEW',reviews),('PAIRS',pairs)):
        jsonl(root / f'{name}.jsonl', values)
    write(root / 'SPLIT.json', split)
    write(root / 'MANIFEST.json', dict(status='DEVELOPMENT_ONLY_PREFIT_CANDIDATE', rows=len(rows),
          fit=sum(v=='TRAIN_FIT' for v in split.values()), validation=sum(v=='TRAIN_VAL' for v in split.values()),
          family_disjoint=True, independent_linguistic_qualification=False, author='Frizz agent',
          parent_manifest_sha256=sha(old / 'MANIFEST.json'), original_540_preserved=True,
          source_sha256=sha(SOURCE / 'development_v04.py'),
          files={p.name:sha(p) for p in root.iterdir() if p.is_file()}))
    print('FINAL_DEVELOPMENT',len(rows),flush=True)


if __name__ == '__main__': run()
