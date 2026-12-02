"""Deterministic registry renaming/order controls without semantic/action labels."""
import copy,random,re
from common import digest
from semantic import graph

def rename(row,g,seed=91):
    rng=random.Random(digest((seed,row['id'])));r=copy.deepcopy(row)
    mapping={e['id']:f'e-{rng.getrandbits(64):016x}' for e in row['entities']}
    names={e['id']:f'R{rng.randrange(1000,9999)} {rng.choice(("alo","bex","cim","dax","eka","fen"))}' for e in row['entities']}
    matches=[]
    for e in row['entities']:
        for m in re.finditer(r'(?<!\w)'+re.escape(e['name'])+r'(?!\w)',row['text'],re.IGNORECASE):
            matches.append((m.start(),m.end(),names[e['id']]))
    matches.sort();last=0;pieces=[];deltas=[]
    for a,z,new in matches:
        if a<last:raise ValueError('AMBIGUOUS_REGISTRY_RENAME')
        pieces.extend((row['text'][last:a],new));deltas.append((a,z,len(new)-(z-a)));last=z
    pieces.append(row['text'][last:]);r['text']=''.join(pieces)
    def pos(i):
        if any(a<i<z for a,z,d in deltas):raise ValueError('EVIDENCE_SPLITS_ENTITY_MENTION')
        return i+sum(d for a,z,d in deltas if z<=i)
    base=row.get('source_span',[0,len(row['text'])])[0]
    def span(s):return [base+pos(i-base) for i in s]
    r['source_span']=[base,base+len(r['text'])]
    for e in r['entities']:old=e['id'];e.update(id=mapping[old],name=names[old],aliases=[])
    rng.shuffle(r['entities'])
    if 'operational_context' in r:
        schema=r['operational_context']['schema'];schema['primary_agent']=mapping[schema['primary_agent']]
        schema['entities']=r['entities']
        schema['locations']={k:mapping[v] for k,v in schema['locations'].items()}
        for c in schema.get('candidates',[]):c['roles']={k:mapping.get(v,v) for k,v in c['roles'].items()}
    cs=[]
    for c in g['claims']:
        c=copy.deepcopy(c);c['arguments']={k:mapping[v] for k,v in c['arguments'].items()}
        c['evidence_intervals']=[span(s) for s in c['evidence_intervals']];cs.append(c)
    unresolved=[dict(span=span(u['span']),reason=u['reason']) for u in g['constituents'] if u['status']=='UNRESOLVED']
    return r,graph(r,cs,unresolved),dict(referents=mapping,names=names,seed=seed)
