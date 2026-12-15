"""Prospective one-edge action contrasts; labels never enter pointwise texts."""
import copy
import random
import re
from collections import Counter
import numpy as np
from common import *
from runtime import coordinates,language,executor

def oracle(row):
    """Visible functional walk; preparation only, never selector input."""
    current=row['start']; seen=set(); trace=[]
    while current!=row['goal']:
        assert current not in seen; seen.add(current)
        outgoing=[f for f in row['facts'] if f['child']==current]
        assert len(outgoing)<=1
        y=outgoing[0]['premise_id'] if outgoing else 12
        trace.append(dict(current=current,choice=y))
        if y==12: return dict(label=1 if row['complete'][current] else 2,trace=trace,local_target=trace[0]['choice'])
        current=outgoing[0]['parent']
    return dict(label=0,trace=trace,local_target=trace[0]['choice'] if trace else None)

def closure(row):
    """Independent all-pairs directed closure checks graph semantics."""
    reach=np.zeros((40,40),bool)
    for f in row['facts']: reach[f['child'],f['parent']]=True
    for k in range(40): reach |= reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    assert len({f['child'] for f in row['facts']})==12
    return reach

def generate():
    skeleton=[]
    for i in range(60):
        seed=stable([NAMESPACE,i]); rng=random.Random(seed)
        nodes=list(range(40)); rng.shuffle(nodes)
        names=['Visible'+hex(rng.getrandbits(64))[2:] for _ in range(40)]
        assert len(set(names))==40
        skeleton.append((i,seed,nodes,names))
    ranked=sorted(skeleton,key=lambda r:canonical_sha(r[3])); ranks={r[0]:j for j,r in enumerate(ranked)}
    public=[]; truth=[]; families=[]
    for i,seed,nodes,names in skeleton:
        rng=random.Random(stable([seed,'nuisance-order']))
        current,goal,other=nodes[:3]; reserve=nodes[23]; rank=ranks[i]
        trap=rank%12; edit=(trap+1+(rank//12)%11)%12
        nuisance=[(nodes[3+2*j],nodes[4+2*j]) for j in range(10)]; rng.shuffle(nuisance)
        syntax=list(FORMS)*4; random.Random(stable([names,'syntax'])).shuffle(syntax)
        family='UB41F:'+str(i).zfill(3)
        for state in ('STOP','CONTINUE','CONTROL'):
            facts=[]; unused=iter(nuisance)
            for j in range(12):
                if j==trap: a,b=goal,current
                elif j==edit:
                    a,b=(other,current) if state=='STOP' else (current,other) if state=='CONTINUE' else (other,reserve)
                else: a,b=next(unused)
                facts.append(dict(premise_id=j,child=a,parent=b))
            row=dict(case_id=family+':'+state,family_id=family,split='EVAL',names=names,
                facts=facts,complete=[True]*40,start=current,goal=goal,public_statement_forms=syntax)
            t=oracle(row); reach=closure(row)
            assert not reach[current,goal] and t['label']==1
            assert t['local_target']==(edit if state=='CONTINUE' else 12)
            assert len(t['trace'])==(2 if state=='CONTINUE' else 1)
            public.append(row)
            truth.append(dict(case_id=row['case_id'],family_id=family,state=state,trap_slot=trap,
                edited_slot=edit,other=other,**t))
        families.append(dict(family_id=family,seed=seed,independent_index=i,namespace=NAMESPACE,
            public_entity_inventory_sha256=canonical_sha(names),trap_slot=trap,edited_slot=edit))
    return public,truth,families

def catalogs(public,history):
    prior={a:list(rows(UB40/(a+'-TEXTS.jsonl'))) for a in FORMS}
    pairs=[language().parse(r['fact']) for r in prior['original']]; index={p:i for i,p in enumerate(pairs)}
    assert len(index)==len(pairs)
    def ids_for(pop):
        ids=np.full((len(pop),40,12),-1,np.int32)
        for ri,row in enumerate(pop):
            for current in range(40):
                if current==row['goal']: continue
                m=coordinates(row,current)
                for j,f in enumerate(row['facts']):
                    pair=(int(m[f['child']][6:]),int(m[f['parent']][6:]))
                    if pair not in index: index[pair]=len(pairs); pairs.append(pair)
                    ids[ri,current,j]=index[pair]
        return ids
    ids=dict(FRESH=ids_for(public),HISTORY=ids_for(history))
    texts={a:[language().render(x,y,a) for x,y in pairs] for a in FORMS}
    for a in FORMS: assert texts[a][:len(prior[a])]==prior[a]
    return texts,ids

def graph_key(row):
    return canonical_sha([sorted((f['child'],f['parent']) for f in row['facts']),row['start'],row['goal'],row['complete']])

def audit(public,truth,families,history,texts,ids):
    assert len(public)==len(truth)==180 and len(families)==60 and len(history)==720
    assert all(len(p['facts'])==12 and len(p['names'])==40 for p in public)
    assert len({graph_key(p) for p in public})==180
    seeds=set(); historical_keys=set()
    for root in (UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33,UB34,UB35,UB36,UB37,UB38,UB39,UB40):
        for path in (root/'FAMILIES.jsonl',root/'FIT-FAMILIES.jsonl'):
            if path.exists():
                for r in rows(path):
                    if 'seed' in r: seeds.add(r['seed'])
        for name in ('PUBLIC.jsonl','PUBLIC-GRAPHS.jsonl','TRAIN-PUBLIC.jsonl','TRAIN-DERIVED-PUBLIC.jsonl','HISTORICAL-PUBLIC.jsonl'):
            path=root/name
            if path.exists():
                for r in rows(path):
                    if all(k in r for k in ('facts','start','goal','complete')): historical_keys.add(graph_key(r))
    assert not seeds.intersection(r['seed'] for r in families)
    assert not historical_keys.intersection(graph_key(r) for r in public)
    graph_checks=0; text_checks=0; changed=[]
    for i,family in enumerate(families):
        a,b,c=public[3*i:3*i+3]; ta,tb,tc=truth[3*i:3*i+3]; edit=family['edited_slot']; trap=family['trap_slot']
        assert ta['local_target']==tc['local_target']==12 and tb['local_target']==edit
        for k in ('names','complete','start','goal','public_statement_forms'): assert a[k]==b[k]==c[k]
        assert Counter(a['public_statement_forms'])==Counter(dict.fromkeys(FORMS,4))
        diff=[j for j in range(12) if a['facts'][j]!=b['facts'][j]]; assert diff==[edit]
        ea,eb=a['facts'][edit],b['facts'][edit]
        assert (ea['child'],ea['parent'])==(eb['parent'],eb['child'])
        assert a['facts'][trap]==b['facts'][trap]==c['facts'][trap]
        assert a['facts'][trap]['child']==a['goal'] and a['facts'][trap]['parent']==a['start']
        for row,t in ((a,ta),(b,tb),(c,tc)):
            reach=closure(row); assert not reach[row['start'],row['goal']]
            assert oracle(row)=={k:t[k] for k in ('label','trace','local_target')}
            p=executor().execute(row,lambda cur:next((f['premise_id'] for f in row['facts'] if f['child']==cur),12))
            assert p['valid'] and p['label']==1 and executor().verify_proof(row,p); graph_checks+=1
        for current in range(40):
            if current==a['goal']: continue
            assert coordinates(a,current)==coordinates(b,current)==coordinates(c,current)
            da,db=ids['FRESH'][3*i,current],ids['FRESH'][3*i+1,current]
            assert np.array_equal(da[np.arange(12)!=edit],db[np.arange(12)!=edit]) and da[edit]!=db[edit]
            for form in FORMS:
                aa=texts[form][da[edit]]; bb=texts[form][db[edit]]
                assert aa['question']==bb['question']==language().QUESTION
                assert Counter(re.findall(r'\w+|[^\w\s]',aa['fact']))==Counter(re.findall(r'\w+|[^\w\s]',bb['fact']))
                x,y=language().parse(aa['fact']); assert language().parse(bb['fact'])==(y,x)
                text_checks+=1
        changed.append([a['facts'][edit],b['facts'][edit]])
    for form in FORMS:
        for text in texts[form]:
            x,y=language().parse(text['fact']); assert language().render(x,y,form)==text
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',independent_families=60,primary_states=120,single_incoming_controls=60,
        historical_roots=720,graph_oracle_certificates=graph_checks,edited_word_multiset_checks=text_checks,
        paired_unchanged_inputs_exact=True,all40_public_coordinates_preserved=True,
        trap_slot_counts=dict(Counter(f['trap_slot'] for f in families)),edited_slot_counts=dict(Counter(f['edited_slot'] for f in families)),
        mixed_trap_edited_form_counts=dict(Counter(a['public_statement_forms'][t['trap_slot']]+'|'+a['public_statement_forms'][t['edited_slot']]
            for a,t in zip(public[::3],truth[::3]))),
        prior_family_seed_matches=0,prior_full_functional_graph_matches=0,prior_graph_keys_checked=len(historical_keys),
        public_graphs_acyclic_functional=True,all_final_targets_FALSE=True,syntactic_direction_roundtrip=True,
        unique_pointwise_contexts=len(texts['original']),old_feature_prefix=len(list(rows(UB40/'original-TEXTS.jsonl'))),
        local_symbolic_ceiling=dict(correct=120,total=120,both_correct=60),
        limits='Fresh full graphs and families;many local ordinal premise packets are previously observed. Finite grammar,coordinates,executor and completeness logic remain programmed.',
        protected_evaluation_opened=False)
