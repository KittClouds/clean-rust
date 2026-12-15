"""Fresh nested menus; distractors add competition without changing valid moves."""
import random
import re
from collections import Counter
import numpy as np
from common import *
from runtime import coordinates,language,executor

def closure(row):
    reach=np.zeros((40,40),bool)
    for f in row['facts']: reach[f['child'],f['parent']]=True
    for k in range(40): reach |= reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    assert len({f['child'] for f in row['facts']})==len(row['facts'])
    return reach

def oracle(row):
    current=row['start']; seen=set(); trace=[]; n=len(row['facts'])
    while current!=row['goal']:
        assert current not in seen; seen.add(current)
        out=[f for f in row['facts'] if f['child']==current]; assert len(out)<=1
        choice=out[0]['premise_id'] if out else n
        trace.append(dict(current=current,choice=choice))
        if not out: return dict(label=1 if row['complete'][current] else 2,trace=trace,local_target=trace[0]['choice'])
        current=out[0]['parent']
    return dict(label=0,trace=trace,local_target=trace[0]['choice'] if trace else None)

def generate():
    skeleton=[]
    for i in range(60):
        seed=stable([NAMESPACE,i]); rng=random.Random(seed)
        nodes=list(range(40)); rng.shuffle(nodes)
        names=['Public'+hex(rng.getrandbits(64))[2:] for _ in range(40)]
        skeleton.append((i,seed,nodes,names))
    ranked=sorted(skeleton,key=lambda r:canonical_sha(r[3])); ranks={r[0]:j for j,r in enumerate(ranked)}
    public={n:[] for n in COUNTS}; truth={n:[] for n in COUNTS}; families=[]
    for i,seed,nodes,names in skeleton:
        current,goal,other=nodes[:3]; rank=ranks[i]
        trap=rank%12; edit=(trap+1+(rank//12)%11)%12
        rng=random.Random(stable([names,'base-facts']))
        nuisance=[(nodes[3+2*j],nodes[4+2*j]) for j in range(10)]; rng.shuffle(nuisance)
        occupied={a for a,b in nuisance}|{current,goal,other}
        available=[a for a in nodes if a not in occupied]; rng.shuffle(available)
        assert len(available)==27
        # Each added block:8 incoming-current near misses,2 incoming-goal,2 incoming-other.
        additions=[]; kinds=[]; syntax=[]
        for block in range(3):
            fs=list(FORMS)*4; random.Random(stable([names,'syntax',block])).shuffle(fs); syntax+=fs
            if block==0: continue
            parents=[current]*8+[goal]*2+[other]*2
            random.Random(stable([names,'added-parent-order',block])).shuffle(parents)
            for j,b in enumerate(parents):
                additions.append((available[(block-1)*12+j],b))
                kinds.append('incoming_current' if b==current else 'incoming_goal' if b==goal else 'incoming_other')
        family='UB44F:'+str(i).zfill(3)
        for state in ('STOP','CONTINUE'):
            facts=[]; rest=iter(nuisance)
            for slot in range(12):
                if slot==trap: a,b=goal,current
                elif slot==edit: a,b=(other,current) if state=='STOP' else (current,other)
                else: a,b=next(rest)
                facts.append(dict(premise_id=slot,child=a,parent=b))
            facts += [dict(premise_id=12+j,child=a,parent=b) for j,(a,b) in enumerate(additions)]
            for n in COUNTS:
                row=dict(case_id=family+':'+state+':N'+str(n),family_id=family,split='EVAL',names=names,
                    facts=facts[:n],complete=[True]*40,start=current,goal=goal,public_statement_forms=syntax[:n])
                t=oracle(row); reach=closure(row)
                assert not reach[current,goal] and t['label']==1
                assert t['local_target']==(edit if state=='CONTINUE' else n)
                public[n].append(row)
                truth[n].append(dict(case_id=row['case_id'],family_id=family,state=state,trap_slot=trap,
                    edited_slot=edit,other=other,added_premise_kinds=kinds[:n-12],**t))
        families.append(dict(family_id=family,seed=seed,namespace=NAMESPACE,trap_slot=trap,edited_slot=edit,
            public_entity_inventory_sha256=canonical_sha(names)))
    return public,truth,families

def catalogs(public):
    prior={a:list(rows(UB42/(a+'-TEXTS.jsonl'))) for a in FORMS}
    pairs=[language().parse(r['fact']) for r in prior['original']]; index={p:i for i,p in enumerate(pairs)}
    def make(pop,n):
        ids=np.full((len(pop),40,n),-1,np.int32)
        for ri,row in enumerate(pop):
            for current in range(40):
                if current==row['goal']: continue
                m=coordinates(row,current)
                for j,f in enumerate(row['facts']):
                    pair=(int(m[f['child']][6:]),int(m[f['parent']][6:]))
                    if pair not in index: index[pair]=len(pairs); pairs.append(pair)
                    ids[ri,current,j]=index[pair]
        return ids
    ids={n:make(public[n],n) for n in COUNTS}
    texts={a:[language().render(x,y,a) for x,y in pairs] for a in FORMS}
    for a in FORMS: assert texts[a][:len(prior[a])]==prior[a]
    return texts,ids

def graph_key(row):
    return canonical_sha([sorted((f['child'],f['parent']) for f in row['facts']),row['start'],row['goal'],row['complete']])

def audit(public,truth,families,texts,ids):
    oldseeds=set(); oldgraphs=set()
    for root in (UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33,UB34,UB35,UB36,UB37,UB38,UB39,UB40,UB41,UB42,UB43):
        for name in ('FAMILIES.jsonl','FIT-FAMILIES.jsonl'):
            if (root/name).exists(): oldseeds.update(r['seed'] for r in rows(root/name) if 'seed' in r)
        for name in ('PUBLIC.jsonl','PUBLIC-GRAPHS.jsonl','TRAIN-PUBLIC.jsonl','TRAIN-DERIVED-PUBLIC.jsonl','HISTORICAL-PUBLIC.jsonl','PUBLIC-12.jsonl','PUBLIC-24.jsonl','PUBLIC-36.jsonl'):
            if (root/name).exists():
                for r in rows(root/name):
                    if all(k in r for k in ('facts','start','goal','complete')): oldgraphs.add(graph_key(r))
    assert not oldseeds.intersection(r['seed'] for r in families)
    checked=0; nested=0; equivalences=0
    for n in COUNTS:
        assert len(public[n])==len(truth[n])==120
        assert len({graph_key(r) for r in public[n]})==120
        assert not oldgraphs.intersection(graph_key(r) for r in public[n])
        for ri,(row,t) in enumerate(zip(public[n],truth[n])):
            reach=closure(row); current=row['start']; assert not reach[current,row['goal']]
            assert len(row['names'])==len(set(row['names']))==40 and len(row['facts'])==n
            assert [f['premise_id'] for f in row['facts']]==list(range(n))
            assert oracle(row)=={k:t[k] for k in ('label','trace','local_target')}
            assert sum(f['child']==current for f in row['facts'])==(ri%2)
            assert not any(f['child']==t['other'] for f in row['facts'][12:])
            assert Counter(row['public_statement_forms'])==Counter({a:n//3 for a in FORMS})
            if n>12:
                old=public[n-12][ri]
                for k in ('names','start','goal','complete'): assert old[k]==row[k]
                assert row['facts'][:n-12]==old['facts'] and row['public_statement_forms'][:n-12]==old['public_statement_forms']
                assert np.array_equal(ids[n][ri,:,:n-12],ids[n-12][ri]); nested+=1
            p=executor().execute(row,lambda cur:next((f['premise_id'] for f in row['facts'] if f['child']==cur),n))
            assert p['valid'] and p['label']==1 and executor().verify_proof(row,p); checked+=1
        for fi in range(60):
            a,b=public[n][2*fi:2*fi+2]; edit=families[fi]['edited_slot']; trap=families[fi]['trap_slot']
            assert [j for j in range(n) if a['facts'][j]!=b['facts'][j]]==[edit]
            assert a['facts'][trap]==b['facts'][trap]
            assert a['facts'][trap]['child']==a['goal'] and a['facts'][trap]['parent']==a['start']
            assert a['public_statement_forms']==b['public_statement_forms']
            assert coordinates(a,a['start'])==coordinates(b,b['start'])
            keep=np.arange(n)!=edit
            assert np.array_equal(ids[n][2*fi,:,keep],ids[n][2*fi+1,:,keep])
            for form in FORMS:
                ia,ib=ids[n][2*fi,a['start'],edit],ids[n][2*fi+1,b['start'],edit]
                aa,bb=texts[form][ia],texts[form][ib]
                assert Counter(re.findall(r'\w+|[^\w\s]',aa['fact']))==Counter(re.findall(r'\w+|[^\w\s]',bb['fact']))
                x,y=language().parse(aa['fact']); assert language().parse(bb['fact'])==(y,x); equivalences+=1
    for form in FORMS:
        for text in texts[form]:
            x,y=language().parse(text['fact']); assert language().render(x,y,form)==text
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',independent_families=60,states_per_menu_size=120,menu_sizes=list(COUNTS),
        public_entities=40,graph_certificates=checked,nested_state_input_checks=nested,
        reversed_edge_word_multiset_checks=equivalences,prior_family_seed_matches=0,prior_graph_matches=0,
        prior_functional_graph_keys_checked=len(oldgraphs),all_graphs_acyclic_and_functional=True,
        all_added_premises_locally_inapplicable=True,added_profile_per_block=dict(incoming_current=8,incoming_goal=2,incoming_other=2),
        balanced_trap_slots={str(k):v for k,v in Counter(f['trap_slot'] for f in families).items()},
        balanced_edited_slots={str(k):v for k,v in Counter(f['edited_slot'] for f in families).items()},
        exact_nested_coordinates_and_feature_ids=True,exact_sibling_unchanged_feature_ids=True,
        pointwise_contexts=len(texts['original']),old_prefix=len(list(rows(UB42/'original-TEXTS.jsonl'))),
        symbolic_rule_ceiling=dict(local_states=360,local_correct=360,paired_families_per_size=60),
        protected_evaluation_opened=False)
