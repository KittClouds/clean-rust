"""New public families; unchanged five-statement surface, exhaustive pool orders."""
import itertools
import random
import re
from collections import Counter, deque
from functools import lru_cache
import numpy as np
from common import *

QUESTION='Which initial edge from Entity0 reaches Entity1 after two additional transitions?'
PERMS=tuple(itertools.permutations(range(4)))
UNIFORM=tuple(a+'__'+b for a in FORMS for b in FORMS)
CASES=tuple(('mixed','P'+str(i).zfill(2)) for i in range(24))+tuple((v,o) for v in UNIFORM for o in ORDERS)

def key(view,order): return view+'|'+order

@lru_cache(maxsize=1)
def language(): return frozen('language',UB26)

def generate():
    # Inherit exactly the UB37 graph generator, prospectively bind new namespace.
    parent=frozen('data',UB37)
    parent.NAMESPACE=NAMESPACE
    worlds,truth,families=parent.generate()
    for row in worlds+truth+families:
        row['family_id']=row['family_id'].replace('UB37F:','UB38F:')
        if 'world_id' in row: row['world_id']=row['world_id'].replace('UB37F:','UB38F:')
        if row['split']=='TRAIN': row['split']='FIT'
    return worlds,truth,families

def coarse_pool(row):
    return sorted((e for e in row['edges'] if e['observable_channel']=='CONTINUATION_POOL'),key=lambda e:e['premise_id'])

def grammar(row,candidate,view):
    if view!='mixed': a,b=view.split('__'); return a,(b,)*4
    return row['public_statement_forms'][candidate],tuple(row['public_statement_forms'][2:6])

def permutation(row,order):
    if order.startswith('P'): return PERMS[int(order[1:])]
    p=tuple(row['observable_pool_order']); return p if order=='INPUT_ORDER' else p[::-1]

def catalog(worlds):
    lang=language(); texts=[]; lookup={}
    ids={key(v,o):np.full((len(worlds),2),-1,np.int32) for v,o in CASES}
    ids[key('mixed','INPUT_ORDER')]=np.full((len(worlds),2),-1,np.int32)
    ids[key('mixed','REVERSED_ORDER')]=np.full((len(worlds),2),-1,np.int32)
    for i,row in enumerate(worlds):
        pool=coarse_pool(row); assert len(pool)==4
        cases=CASES if row['split']=='EVAL' else CASES[:24]
        for view,order in cases:
            selected=permutation(row,order)
            for candidate in (0,1):
                edge=row['edges'][candidate]; cf,pf=grammar(row,candidate,view)
                fact=lang.render(edge['source'],edge['destination'],cf)['fact']
                more=[lang.render(e['source'],e['destination'],pf[j])['fact'] for j,e in enumerate(pool)]
                statements=[fact]+[more[j] for j in selected]
                prefixes=['Premise: ']+[f'Continuation {j}: ' for j in range(1,5)]
                text=''; spans=[]
                for prefix,sentence in zip(prefixes,statements):
                    text+=prefix; begin=len(text); text+=sentence; spans.append([begin,len(text)]); text+='\n'
                text+='Question: '; qstart=len(text); text+=QUESTION
                r=dict(text=text,candidate_fact=fact,continuation_facts=statements[1:],question=QUESTION,
                    evidence_spans=spans,question_start=qstart,candidate_form=cf,continuation_forms=[pf[j] for j in selected])
                if text not in lookup: lookup[text]=len(texts); texts.append(r)
                ids[key(view,order)][i,candidate]=lookup[text]
        for order in ORDERS:
            pi=PERMS.index(permutation(row,order))
            ids[key('mixed',order)][i]=ids[key('mixed','P'+str(pi).zfill(2))][i]
    return texts,ids

def text_rule(record):
    lang=language(); source,destination=lang.parse(record['candidate_fact'])
    pool=list(map(lang.parse,record['continuation_facts']))
    return source==0 and any(a==destination and any(u==b and v==1 for u,v in pool) for a,b in pool)

def fit_records(worlds,truth,ids):
    result=[]
    for t in truth:
        if t['split']!='FIT': continue
        for view,order in CASES[:24]:
            for c in (0,1):
                result.append(dict(family_id=t['family_id'],world_id=t['world_id'],world_index=t['world_index'],
                    view=view,order=order,candidate=c,feature_id=int(ids[key(view,order)][t['world_index'],c]),
                    label=int(c==t['correct_candidate']),split='FIT'))
    return result

def audit(worlds,truth,families,texts,ids):
    assert len(worlds)==520 and len(families)==260
    roots=(UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33,UB34,UB35,UB36,UB37)
    oldseeds={r['seed'] for root in roots for r in rows(root/'FAMILIES.jsonl')}
    assert not oldseeds&{r['seed'] for r in families}
    textsets={'FIT':set(),'EVAL':set()}; labels={}; forms=Counter(); quotas=Counter()
    for i,row in enumerate(worlds):
        assert row['family_id'].startswith('UB38F:')
        if i%2==0:
            twin=worlds[i+1]
            assert row['family_id']==twin['family_id'] and [j for j in range(12) if row['edges'][j]!=twin['edges'][j]]==[4,5]
            assert row['public_statement_forms']==twin['public_statement_forms']
            assert row['observable_pool_order']==twin['observable_pool_order']
            for slot,form in enumerate(row['public_statement_forms']): forms[row['split'],slot,form]+=1
            quotas[row['split'],tuple(row['observable_pool_order'])]+=1
        assert truth[i]['correct_candidate']==i%2 and len(truth[i]['witness'])==3
        for view,order in CASES if row['split']=='EVAL' else CASES[:24]:
            a,b=[texts[int(ids[key(view,order)][i,c])] for c in (0,1)]
            assert a['continuation_facts']==b['continuation_facts']
            for c,r in enumerate((a,b)):
                fid=int(ids[key(view,order)][i,c]); label=int(c==truth[i]['correct_candidate'])
                assert text_rule(r)==bool(label) and labels.setdefault(fid,label)==label
                textsets[row['split']].add(r['text'])
                assert len(r['evidence_spans'])==5
                assert sum(bool(re.search(r'\bEntity1\b',s)) for s in r['continuation_facts'])==2
                if i%2==0:
                    other=texts[int(ids[key(view,order)][i+1,c])]
                    assert r['candidate_fact']==other['candidate_fact']
                    assert sorted(re.findall(r'\w+',r['text']))==sorted(re.findall(r'\w+',other['text']))
    assert not textsets['FIT']&textsets['EVAL']
    assert not {canonical_sha(r['edges']) for r in worlds[:400]}&{canonical_sha(r['edges']) for r in worlds[400:]}
    for split in ('FIT','EVAL'):
        assert len([p for s,p in quotas if s==split])==24
        for slot in range(6): assert max(forms[split,slot,f] for f in FORMS)-min(forms[split,slot,f] for f in FORMS)<=1
    teacher=fit_records(worlds,truth,ids); assert len(teacher)==19200 and sum(r['label'] for r in teacher)==9600
    oldtexts={r['text'] for r in rows(UB37/'TEXTS.jsonl')}
    return dict(status='PASS_BEFORE_FIT',FIT_families=200,EVAL_families=60,FIT_worlds=400,EVAL_worlds=120,
        FIT_labeled_candidate_exposures=len(teacher),unique_texts={s:len(v) for s,v in textsets.items()},
        historical_UB37_exact_text_matches={s:len(v&oldtexts) for s,v in textsets.items()},
        FIT_EVAL_text_graph_seed_overlap=0,prior_public_family_seed_overlap=0,conflicting_text_labels=0,
        all24_permutations_per_family=True,mixed_grammar_both_splits=True,shared_pool_candidate_independent=True,
        pair_changes_only_terminal_directions=True,paired_word_multisets_identical=True,
        primary_input_permutation_quota={str(k):v for k,v in sorted(quotas.items())},
        per_edge_grammar_marginals={str(k):v for k,v in sorted(forms.items())},
        no_graph_witness_or_join_in_model_fields=True,protected_evaluation_opened=False)
