"""Meaning controls and deliberately information-destroyed inputs, development only."""
import argparse,copy
from common import *
from semantic import graph

def run(corpus,destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);corpus=PACKAGE/corpus
    rows=list(lines(corpus/'INPUTS.jsonl'));refs=list(lines(corpus/'REFERENCES.jsonl'));inputs=[];targets=[];ledger=[]
    for r,g in zip(rows,refs):
        if not g['claims']:continue
        # Independent entity-registry ordering: network outputs must follow referents,
        # not which entry occupies an input vector position.
        p=copy.deepcopy(r);p['id']=r['id']+':registry-order';p['entities'].reverse()
        pg=graph(p,g['claims'],[dict(span=u['span'],reason=u['reason']) for u in g['constituents'] if u['status']=='UNRESOLVED'])
        inputs.append(p);targets.append(pg);ledger.append(dict(id=p['id'],parent=r['id'],kind='ENTITY_ORDER',expect='MEANING_INVARIANT'))
        actors=[e for e in r['entities'] if e['type']=='agent' and e['name'] in r['text']]
        if len(actors)>=2:
            a,b=actors[:2]
            if len(a['name'])!=len(b['name']):raise ValueError('CONTROL_REQUIRES_EQUAL_EXTENT_NAMES')
            p=copy.deepcopy(r);p['id']=r['id']+':argument-reversal'
            p['text']=p['text'].replace(a['name'],'§TEMP§').replace(b['name'],a['name']).replace('§TEMP§',b['name'])
            mapping={a['id']:b['id'],b['id']:a['id']}
            cs=copy.deepcopy(g['claims'])
            for c in cs:c['arguments']={k:mapping.get(v,v) for k,v in c['arguments'].items()}
            pg=graph(p,cs,[dict(span=u['span'],reason=u['reason']) for u in g['constituents'] if u['status']=='UNRESOLVED'])
            inputs.append(p);targets.append(pg);ledger.append(dict(id=p['id'],parent=r['id'],kind='ARGUMENT_REVERSAL',expect='REGISTERED_ACTOR_ROLES_SWAP',mapping=mapping))
        # Keep public referent identities/types but remove relation/source/truth words.
        # No output claim is licensed by this string; retained relation labels are an
        # artifact warning, not semantic competence or a gold shortcut target.
        present=[e for e in r['entities'] if e['name'] in r['text']]
        present.sort(key=lambda e:r['text'].index(e['name']))
        if present:
            p=copy.deepcopy(r);p['id']=r['id']+':relation-removed';p['text']=' / '.join(e['name'] for e in present);p['source_span']=[0,len(p['text'])]
            inputs.append(p);targets.append(graph(p,[]));ledger.append(dict(id=p['id'],parent=r['id'],kind='RELATION_AND_ROLE_WORDS_REMOVED',expect='NO_LICENSED_RELATION',parent_relations=sorted(c['relation'] for c in g['claims'])))
        # Completeness and offered-action metadata are outside the encoder channel.
        p=copy.deepcopy(r);p['id']=r['id']+':context-noise';p['completeness']={'opaque-slot':True}
        if 'operational_context' in p:p['operational_context']['offered_actions']=[a['id'] for a in reversed(p['operational_context']['schema']['world']['actions'])]
        pg=graph(p,g['claims'],[dict(span=u['span'],reason=u['reason']) for u in g['constituents'] if u['status']=='UNRESOLVED'])
        inputs.append(p);targets.append(pg);ledger.append(dict(id=p['id'],parent=r['id'],kind='COMPLETENESS_ACTION_CHANNEL',expect='SEMANTIC_MEANING_INVARIANT'))
    jsonl(root/'INPUTS.jsonl',inputs);jsonl(root/'REFERENCES.jsonl',targets);jsonl(root/'LEDGER.jsonl',ledger)
    write(root/'MANIFEST.json',dict(status='DEVELOPMENT_CONTROLS',rows=len(inputs),
        input_sha256=sha(root/'INPUTS.jsonl'),reference_sha256=sha(root/'REFERENCES.jsonl'),
        no_action_training=True,not_independent_qualification=True,
        information_removed_means_parent_label_not_licensed=True))
    print('CONTROLS_READY',len(inputs),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('corpus');p.add_argument('destination');a=p.parse_args();run(a.corpus,a.destination)
