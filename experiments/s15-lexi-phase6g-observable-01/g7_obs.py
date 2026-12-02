"""Public-text-only relational interpretation; no canonical record accepted."""
import re
from collections import Counter,defaultdict
SAT,VIOL,UNK,NA=0,1,2,3
LEGAL,ILLEGAL,UNRESOLVED=0,1,2
PREDS=('AT','HOLDS','CONTAINS','STATE','CONNECTED','BLOCKED')
ENTITY=r'(<e\d+>)'
PAIR_PATTERNS={
 'AT':[(ENTITY+r' (?:is at|can be found at|is located at|is in|stands at|is currently at) '+ENTITY,False),(r'at '+ENTITY+r' there is '+ENTITY,True)],
 'HOLDS':[(ENTITY+r' (?:holds|carries) '+ENTITY,False),(ENTITY+r' has '+ENTITY+r' in hand',False)],
 'CONTAINS':[(ENTITY+r' contains '+ENTITY,False),(ENTITY+r' is inside '+ENTITY,True),(r'inside '+ENTITY+r' is '+ENTITY,False)],
 'CONNECTED':[(r'you can go from '+ENTITY+r' to '+ENTITY,False),(ENTITY+r' leads to '+ENTITY,False),(r'there is a path from '+ENTITY+r' to '+ENTITY,False)],
 'BLOCKED':[(r'going from '+ENTITY+r' to '+ENTITY+r' is prohibited',False),(r'the way from '+ENTITY+r' to '+ENTITY+r' is blocked',False)]}

def normalize(p):
    owners=defaultdict(set)
    for b in p['bindings']:
        for n in [b['id'],b['name'],*b.get('aliases',[])]:owners[n.casefold()].add(b['id'])
    names={n:next(iter(ids)) for n,ids in owners.items() if len(ids)==1}
    pattern=r'(?<!\w)(?:'+'|'.join(re.escape(n) for n in sorted(names,key=len,reverse=True))+r')(?!\w)'
    text=re.sub(pattern,lambda m:'<'+names[m[0].casefold()]+'>',p['input_text'].casefold())
    return re.sub(r'\bthe\s+(?=<e\d+>)','',text)

def fact_key(text):
    text=' '.join(text.split())
    for pred,patterns in PAIR_PATTERNS.items():
        for pat,reverse in patterns:
            m=re.fullmatch(pat,text)
            if m:
                a,b=[v[1:-1] for v in m.groups()]
                return (pred,b,a) if reverse else (pred,a,b)
    m=re.fullmatch(ENTITY+r' (?:is|currently stands) (open|closed|active|inactive)',text)
    if m:
        e,v=m.groups();return ('STATE',e[1:-1],'openness' if v in ('open','closed') else 'activation',v)
    return None

def parse(p):
    text=normalize(p);records=[];ignored=[]
    pattern=r'\brecord\s+(.*?);\s*source\s+([^;]+);\s*confidence\s+(\d+)%(?:;\s*validity ticks\s*\[(\d+),(\d+|none)\))?'
    for m in re.finditer(pattern,text,re.S):
        key=fact_key(m[1]);source=m[2].strip();confidence=int(m[3]);start=int(m[4] or 0);end=None if not m[5] or m[5]=='none' else int(m[5])
        if key is None:ignored.append(m[1]);continue
        records.append({'key':key,'direct':source=='direct' and confidence==100,'source':source,'confidence':confidence,'active':start<=0 and (end is None or end>0),'valid_from':start,'valid_to':end})
    gates=[]
    patterns=[r'to go from '+ENTITY+r' to '+ENTITY+r', '+ENTITY+r' must be (open|closed|active|inactive)',ENTITY+r' must be (open|closed|active|inactive) before passing from '+ENTITY+r' to '+ENTITY]
    for k,pat in enumerate(patterns):
        for m in re.finditer(pat,text):
            if k==0:a,b,e,v=m.groups()
            else:e,v,a,b=m.groups()
            gates.append((m.start(),(a[1:-1],b[1:-1]),(e[1:-1],'openness' if v in ('open','closed') else 'activation',v)))
    gates.sort()
    return {'records':records,'gates':[{'edge':list(a),'cond':list(c)} for _,a,c in gates],'ignored_nonoperational_records':len(ignored)}

def location_subject(k):return k[1] if k[0]=='AT' else k[2] if k[0] in ('HOLDS','CONTAINS') else None

def status(key,negative,records):
    direct={tuple(r['key']) for r in records if r['direct'] and r['active']}
    # A location slot is exclusive across AT/HOLDS/CONTAINS, as in BANK's conflict algebra.
    if key[0] in ('AT','HOLDS','CONTAINS'):
        alternatives={k for k in direct if location_subject(k)==location_subject(key)}
    elif key[0]=='STATE':alternatives={k for k in direct if k[0]=='STATE' and k[1:3]==key[1:3]}
    else:alternatives={key} if key in direct else set()
    if len(alternatives)>1:value=UNK
    elif key in alternatives:value=SAT
    elif alternatives:value=VIOL
    else:value=UNK
    return (VIOL if value==SAT else SAT if value==VIOL else UNK) if negative else value

def clause_rows(p,parsed,Act):
    gmap=defaultdict(list)
    for g in parsed['gates']:gmap[tuple(g['edge'])].append(tuple(g['cond']))
    rows=[]
    for raw in p['actions']:
        a=Act(raw,gmap);out={}
        for sign,keys in [('positive',a.pre),('negative',a.neg)]:
            seen=Counter()
            for key in keys:
                n=f'{a.type}:{sign}:{key[0]}:{seen[key[0]]}';seen[key[0]]+=1
                out[n]=status(key,sign=='negative',parsed['records'])
        rows.append(out)
    return rows

def compose(values):
    import numpy as np
    values=np.asarray(values)
    return np.where((values==VIOL).any(-1),ILLEGAL,np.where((values==UNK).any(-1),UNRESOLVED,LEGAL)).astype(np.int8)
