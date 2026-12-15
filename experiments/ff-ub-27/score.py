"""Evaluate heldout direction and complete-menu choices after commitment."""
from collections import Counter,defaultdict
import re
import numpy as np
from common import *

def committed():
    p=read(OUT/'PREDICTION-COMMIT.json')
    assert p['status']=='COMMITTED_BEFORE_EVAL_TRUTH_SCORING'
    for n,h in p['files'].items(): assert sha(OUT/n)==h,n

def classification(gold,pred):
    cm=np.zeros((3,3),int)
    for y,p in zip(gold,pred): cm[int(y),int(p)]+=1
    true=np.diag(cm); support=cm.sum(1); precision=np.divide(true,cm.sum(0),out=np.zeros(3,float),where=cm.sum(0)>0)
    recall=np.divide(true,support,out=np.zeros(3,float),where=support>0)
    f1=np.divide(2*precision*recall,precision+recall,out=np.zeros(3,float),where=precision+recall>0)
    return dict(support=int(cm.sum()),correct=int(true.sum()),accuracy=float(true.sum()/cm.sum()),
        BA=float(recall.mean()),macro_F1=float(f1.mean()),confusion=cm.tolist(),
        class_support=support.tolist(),precision=precision.tolist(),recall=recall.tolist(),F1=f1.tolist())

def bootstrap(v,key):
    v=np.asarray(v,np.float64); rng=np.random.default_rng(stable([SEED,key]))
    b=v[rng.integers(0,len(v),size=(5000,len(v)))].mean(1)
    return dict(estimate=float(v.mean()),lo95=float(np.quantile(b,.025)),hi95=float(np.quantile(b,.975)),families=len(v),replicates=5000)

def calculate(predictions):
    truth=list(rows(OUT/'EVAL-PROBE-TRUTH.jsonl')); menus=list(rows(OUT/'MENU-TRUTH.jsonl'))
    ids=np.load(OUT/'MENU-FEATURE-IDS.npy',mmap_mode='r'); metrics={}; errors=[]
    for a in ARMS:
        p=predictions[a]; texts=list(rows(OUT/(a+'-TEXTS.jsonl')))
        gold=[t['label'] for t in truth]; guesses=[int(p['roles'][t['menu_index'],t['candidate']]) for t in truth]
        local=classification(gold,guesses); famlocal=defaultdict(list); unique=defaultdict(set); lexical=[]
        for t,guess in zip(truth,guesses):
            cid=int(ids[t['menu_index'],t['candidate']]); unique[t['label']].add(cid)
            famlocal[t['family_id']].append(int(guess==t['label']))
            values=list(map(int,re.findall(r'Entity(\d+)',texts[cid]['fact'])))
            lexical.append(0 if values[0]==0 else 1 if values[1]==0 else 2)
            if guess!=t['label']:
                errors.append(dict(arm=a,type='balanced_local_role',**t,predicted=guess,
                    text=texts[cid]['text'],probabilities=p['probabilities'][cid].tolist()))
        local['unique_contexts_by_role']={str(k):len(v) for k,v in unique.items()}
        local['family_bootstrap_accuracy']=bootstrap([np.mean(famlocal[f]) for f in sorted(famlocal)],'local:'+a)
        evalmenus=[t for t in menus if t['split']=='EVAL']; fullgold=[]; fullguess=[]
        counts=Counter(); family=defaultdict(lambda:defaultdict(list)); ranks=[]; prodroles=Counter()
        for t in evalmenus:
            i=t['menu_index']; y=t['selected']; fullgold.extend(t['roles']); fullguess.extend(p['roles'][i].tolist())
            vector=int(np.array_equal(p['roles'][i],t['roles'])); counts['exact_role_vectors']+=vector
            probe=int(p['probe_choice'][i]); production=int(p['production_choice'][i])
            counts[t['kind']+'_menus']+=1; counts[t['kind']+'_probe_correct']+=int(probe==y)
            counts[t['kind']+'_production_correct']+=int(production==y)
            if production!=12: prodroles[str(t['roles'][production])]+=1
            family[t['family_id']]['probe'].append(int(probe==y)); family[t['family_id']]['production'].append(int(production==y))
            if y!=12:
                score=p['probabilities'][ids[i],0]; rank=int(1+np.sum(score>score[y])); ranks.append(rank)
                counts['supported_unrestricted_argmax_correct']+=int(p['unrestricted_choice'][i]==y)
            if probe!=y or production!=y:
                errors.append(dict(arm=a,type='menu_choice',case_id=t['case_id'],family_id=t['family_id'],kind=t['kind'],
                    menu_index=i,gold=y,probe_choice=probe,production_choice=production,roles=t['roles'],
                    probe_role_predictions=p['roles'][i].tolist(),production_logits=p['production_logits'][i].tolist()))
        full=classification(fullgold,fullguess)
        fam={f:{k:float(np.mean(v)) for k,v in arms.items()} for f,arms in family.items()}
        menu=dict(roots=len(evalmenus),families=len(fam),counts=dict(counts),family_accuracy=fam,
            selected_production_role_counts=dict(prodroles),candidate_role_metrics=full,
            outgoing_MRR=float(np.mean(1/np.asarray(ranks))),outgoing_rank_histogram=dict(Counter(map(str,ranks))),
            exact_role_vector_rate=counts['exact_role_vectors']/len(evalmenus),
            probe_nextstep_accuracy=sum(counts[k+'_probe_correct'] for k in ('supported','terminal'))/len(evalmenus),
            production_nextstep_accuracy=sum(counts[k+'_production_correct'] for k in ('supported','terminal'))/len(evalmenus),
            probe_minus_production=bootstrap([fam[f]['probe']-fam[f]['production'] for f in sorted(fam)],'menu:'+a))
        metrics[a]=dict(balanced_local_roles=local,full_menus=menu,first_mention_rule=classification(gold,lexical),
            deterministic_parser_ceiling=1.0)
    return dict(arms=metrics,role_order=['OUTGOING','INCOMING','UNRELATED'],EVAL_probe_examples=540,
        EVAL_families=60,EVAL_menus_per_syntax=120,primary_population='Balanced role cases',
        production_selector_unchanged=True,protected_evaluation_opened=False),errors

def load_predictions():
    return {a:dict(np.load(OUT/(a+'-PREDICTIONS.npz'))) for a in ARMS}

def main():
    check_freeze(); committed(); m,e=calculate(load_predictions())
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e)
    for a,r in m['arms'].items():
        print(a,'local',r['balanced_local_roles']['accuracy'],'probe menu',r['full_menus']['probe_nextstep_accuracy'],
            'old selector',r['full_menus']['production_nextstep_accuracy'],flush=True)

if __name__=='__main__': main()
