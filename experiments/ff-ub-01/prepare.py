import random
import sys
from collections import Counter
import numpy as np
from common import *
from english import render

sys.path.insert(0,str(REPO/'experiments/ff-s15-bank-expanded-01'))
from teacher import observable_clause

VARIANTS=['base','paraphrase','renamed','negated','distractors','entity_swap']

def choose(split, quota):
    folder=CACHE/split
    qs=np.load(folder/'queries.npy',mmap_mode='r')
    ys=np.load(folder/'labels.npy',mmap_mode='r')
    offsets=np.load(folder/'query_offsets.npy')
    meta=list(rows(folder/'meta.jsonl'));order=list(range(len(meta)))
    random.Random(SEED+len(split)).shuffle(order)
    count=Counter();selected={};families=set()
    for i in order:
        m=meta[i]
        if m['family_id'] in families:continue
        a,b=offsets[i:i+2];local=qs[a:b];labels=ys[a:b]
        opportunities=[]
        for p in ('AT','HOLDS','STATE'):
            mask=(local[:,0]==PRED.index(p)) & (local[:,4]==0)
            for base in (0,1,2):
                indices=np.flatnonzero(mask & (labels==base))
                if not len(indices):continue
                for negative in (False,True):
                    target=1-base if negative and base!=2 else base
                    cell=(p,target,negative)
                    if count[cell]<quota:opportunities.append((count[cell],stable(m['root_id']+str(cell)),indices,cell))
        if not opportunities:continue
        _,_,indices,cell=min(opportunities,key=lambda x:(x[0],x[1]))
        k=int(indices[stable(m['root_id'])%len(indices)]);q=local[k]
        key=tuple([PRED[q[0]],*[SYMBOL[v] for v in q[1:4] if v]])
        selected[m['root_id']]={'family_id':m['family_id'],'stage':m['stage'],
                               'key':key,'negative':cell[2],'target':cell[1]}
        count[cell]+=1;families.add(m['family_id'])
        if len(count)==18 and min(count.values())==quota:break
    assert len(count)==18 and min(count.values())==quota,dict(count)
    return selected,dict((str(k),v) for k,v in count.items())

def main():
    OUT.mkdir(exist_ok=True,parents=True)
    selections={s:choose(s,n) for s,n in [('TRAIN',56),('DEV',17)]}
    assert not {m['family_id'] for m in selections['TRAIN'][0].values()} & {m['family_id'] for m in selections['DEV'][0].values()}
    census={};bound={}
    for split,(selection,cells) in selections.items():
        examples=[];found=set();manifest=read(BANK/f'{split}-MANIFEST.json')
        # Only public observation is consumed for rendering and target derivation.
        for relative,h in sorted(manifest['bindings']['targets'].items()):
            if len(found)==len(selection):break
            shard=BANK/relative;assert sha(shard)==h
            bound[relative]=h
            for row in rows(shard):
                identity=row['root_id']
                if identity not in selection:continue
                m=selection[identity];o=row['observation'];key=m['key'];negative=m['negative']
                label=['SATISFIED','VIOLATED','UNKNOWN'].index(observable_clause(key,negative,o))
                assert label==m['target'];found.add(identity)
                for variant in ['base'] if split=='TRAIN' else VARIANTS:
                    q=key;neg=negative
                    if variant=='negated':neg=not neg
                    if variant=='entity_swap':
                        alternatives=[b['id'] for b in o['bindings'] if b['id']!=key[1]]
                        alternatives.sort(key=lambda x:stable(identity+x))
                        changed=[v for v in alternatives if observable_clause((key[0],v,*key[2:]),neg,o)!=observable_clause(key,neg,o)]
                        q=(key[0],(changed or alternatives)[0],*key[2:])
                    y=['SATISFIED','VIOLATED','UNKNOWN'].index(observable_clause(q,neg,o))
                    text=render(o,q,neg,identity,variant)
                    examples.append({'case_id':identity+':'+variant,'root_id':identity,'family_id':m['family_id'],
                        'stage':m['stage'],'split':split,'variant':variant,'predicate':q[0],
                        'query':list(q),'negative':neg,'label':y,'base_label':label,**text})
        assert found==selection.keys()
        examples.sort(key=lambda x:stable(x['case_id']))
        jsonl(OUT/f'{split}.jsonl',examples)
        census[split]={'cases':len(examples),'independent_seed_families':len(found),'cells':cells,
                       'variant_counts':dict(Counter(e['variant'] for e in examples))}
    write(OUT/'DATA-RECEIPT.json',{'bank_release':read(BANK/'RELEASE-SEAL-v03.json')['release_identity'] if 'release_identity' in read(BANK/'RELEASE-SEAL-v03.json') else '720b5f077c9f72d7eded5b1216c93fb39839c1665de77247972fc658e2644b29',
        'population':census,'source_shards':bound,'targets':'public observable_clause only; no hidden truth',
        'projection':'AT/HOLDS/CONTAINS/STATE and their completeness records; public CONNECTED distractors only in shift',
        'family_disjoint':True,'selection':'one case per independent seed family; balanced predicate/class/question-negation cells',
        'protected_evaluation_opened':False,'TRAIN_sha256':sha(OUT/'TRAIN.jsonl'),'DEV_sha256':sha(OUT/'DEV.jsonl')})
    print(json.dumps(census),flush=True)

if __name__=='__main__':main()
