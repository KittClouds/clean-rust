"""One bounded source-role readout; same frozen NLI, no world labels."""
import re
from util import *
from bridge import call
def canonical(text,schema):
    # Identity normalization is a feature transform, never an admission filter.
    try:text,_=call('semantic','normalize',text,schema)
    except Exception:pass
    return re.sub(r'\s+',' ',re.sub(r'\d+','#',text)).strip(' .:!?\n\t')
def features(text,schema):return call('role_head','features',canonical(text,schema))
_head=None
def predict(text,schema):
    import numpy as np
    global _head
    if _head is None:_head=read(PACKAGE/'ROUTING-HEAD.json')
    x=features(text,schema);z=x@np.asarray(_head['weights']);p=np.exp(z-z.max());p/=p.sum();ix=np.argsort(p)[::-1]
    return dict(label=_head['labels'][int(ix[0])],score=float(p[ix[0]]),margin=float(p[ix[0]]-p[ix[1]]),scores=dict(zip(_head['labels'],map(float,p))),
        normalized=canonical(text,schema),source='FROZEN_NLI_ROUTING_HEAD_V07')
def fit():
    import numpy as np
    from engine import ROLES
    from routing import segments,trim
    root=PACKAGE/'routing-fit-v01';root.mkdir(parents=True,exist_ok=False)
    write(root/'PROSPECTIVE.json',dict(updates=800,learning_rate=.15,weight_decay=.002,seed=707,
        family_split='sha256 family modulo 5: 0 audit, 1 selection, 2/3/4 fit',
        threshold=.70,margin=.25,architecture_search=False,backbone_updates=False,world_and_decision_label_supervision=False,
        controls='colon removal/addition and heading/body split, tests passed before this fit',
        rationale='Initial routing tested; correctly supplied routing still only 11/172. Train only routing roles on actual opened source certificates.'))
    ins={i['case_id']:i for i in lines(INPUTS)};rows=[]
    for r in lines(REFERENCES):
        i=ins[r['case_id']];text=i['envelope']['text'];schema=i['envelope']['schema'];part=int(hashed(r['family'])[:8],16)%5
        split='audit' if part==0 else 'selection' if part==1 else 'fit'
        for b in r['annotations']['source_scope_certificates']:
            role=ROLES[b['scope']];label='HEADER_'+role
            # Literal authored titles only; no proposition values enter features.
            for t in (b['title'].rstrip(':'),b['title'].rstrip(':')+':'):
                rows.append(dict(case_id=r['case_id'],family=r['family'],split=split,text=t,label=label,schema=schema))
            a,z=b['body_span'];ss,q=segments(text[a:z])
            for s in ss:
                t=trim(text[a:z],s)['quote']
                if t:rows.append(dict(case_id=r['case_id'],family=r['family'],split=split,text=t,label='BODY',schema=schema))
    labels=sorted({r['label'] for r in rows});cache={};xs=[]
    for j,r in enumerate(rows):
        k=canonical(r['text'],r['schema'])
        if k not in cache:cache[k]=features(r['text'],r['schema'])
        xs.append(cache[k])
        if j%250==0:print('Routing features',j,len(rows),'unique',len(cache),flush=True)
    x=np.stack(xs);y=np.asarray([labels.index(r['label']) for r in rows]);fit=np.array([r['split']=='fit' for r in rows]);xf=x[fit];yf=y[fit]
    w=np.zeros((x.shape[1],len(labels)));one=np.eye(len(labels))[yf]
    for _ in range(800):
        logits=xf@w;p=np.exp(logits-logits.max(axis=1,keepdims=True));p/=p.sum(axis=1,keepdims=True)
        w-=.15*(xf.T@(p-one)/len(yf)+.002*w)
    write(PACKAGE/'ROUTING-HEAD.json',dict(labels=labels,weights=w.tolist(),feature_version='frozen v06 60 NLI probabilities + bias',
        backbone_frozen=True,normalization='declared public aliases, numerical nuisance normalization, terminal punctuation normalization',
        threshold=.70,margin=.25,fit_receipt=str(root/'PROSPECTIVE.json')))
    logits=x@w;ps=np.exp(logits-logits.max(axis=1,keepdims=True));ps/=ps.sum(axis=1,keepdims=True)
    out=[];counts={}
    for r,p in zip(rows,ps):
        ix=np.argsort(p)[::-1];pred=labels[int(ix[0])];sure=float(p[ix[0]])>=.70 and float(p[ix[0]]-p[ix[1]])>=.25
        out.append({k:v for k,v in r.items() if k!='schema'}|dict(prediction=pred,confident=sure,correct=pred==r['label']))
        c=counts.setdefault(r['split'],dict(support=0,correct=0,confident=0,confident_wrong=0));c['support']+=1;c['correct']+=pred==r['label'];c['confident']+=sure;c['confident_wrong']+=sure and pred!=r['label']
    jsonl(root/'PREDICTIONS.jsonl',out);write(root/'FIT.json',dict(counts=counts,unique_features=len(cache),model=call('nli','model').stats(),
        family_units=True,dependent_colon_variants=True,not_independent_qualification=True))
    print(counts,flush=True)
if __name__=='__main__':fit()
