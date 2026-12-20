"""Freeze matched training exposures and fresh public transfer before fitting."""
import ast
import shutil
from collections import Counter
import numpy as np
from common import *
from worlds import generate,coordinates
from oracle import solve,validate
from executor import execute,verify_proof

def population():
    train=[r for r in rows(UB25/'PUBLIC.jsonl') if r['split']=='TRAIN']
    ev,targets,families=generate(); public=train+ev; oracle=[]
    for i,(r,t) in enumerate(zip(ev,targets),start=len(train)):
        label,trace=solve(r); assert label==t['expected_label']
        assert sum(not s['stop'] for s in trace)==t['depth']
        oracle.append({**t,'world_index':i,'label':label,'oracle_trace':trace})
    return public,oracle,families

def catalog(public):
    ids=np.full((len(public),40,12),-1,np.int32); pairs=[]; index={}
    for wi,row in enumerate(public):
        for current in range(40):
            if current==row['goal']: continue
            frame=coordinates(row,current)
            for j,f in enumerate(row['facts']):
                key=(int(frame[f['child']][6:]),int(frame[f['parent']][6:]))
                if key not in index: index[key]=len(pairs); pairs.append(key)
                ids[wi,current,j]=index[key]
    language=frozen('language',UB26); texts={a:[language.render(x,y,a) for x,y in pairs] for a in ARMS}
    for a in ARMS: assert [language.parse(t['fact']) for t in texts[a]]==pairs
    return texts,ids

def render_schedules(public):
    result={}
    for model,forms in (('CONTROL',[0,2]),('TEACHING',[0,2,1])):
        result[model]=np.array([[forms[(e+stable([NAMESPACE,r['case_id'],'render']))%len(forms)]
            for r in public[:800]] for e in range(200)],np.int8)
    return result

def audit(public,oracle,families,texts,ids,renderings):
    assert len(public)==1520 and len(oracle)==720 and len(families)==180
    assert public[:800]==[r for r in rows(UB25/'PUBLIC.jsonl') if r['split']=='TRAIN']
    oldfamilies=[r for root in (UB25,UB26,UB27) for r in rows(root/'FAMILIES.jsonl')]
    assert not {r['seed'] for r in oldfamilies}&{r['seed'] for r in families}
    oldworlds={canonical_sha({k:r[k] for k in ('facts','start','goal','complete')})
        for root in (UB25,UB26) for r in rows(root/'PUBLIC.jsonl')}
    assert not oldworlds&{canonical_sha({k:r[k] for k in ('facts','start','goal','complete')}) for r in public[800:]}
    for t in oracle:
        r=public[t['world_index']]; successors=validate(r)
        p=execute(r,lambda c:successors[c][1] if c in successors else 12)
        assert p['label']==t['label'] and verify_proof(r,p)
        assert execute(r,lambda c:12)['label']==3
    train=list(rows(UB25/'TRAIN-TEACHER.jsonl')); exposures={}
    assert len(train)==800
    for model,schedule in renderings.items():
        assert schedule.shape==(200,800)
        if model=='CONTROL': assert 1 not in schedule
        counts=Counter(ARMS[int(x)] for x in schedule.ravel()); steps=Counter(); stop=Counter()
        for ri,t in enumerate(train):
            perroot=Counter(map(int,schedule[:,ri]))
            for form,n in perroot.items():
                steps[ARMS[form]]+=n*len(t['oracle_trace'])
                stop[ARMS[form]]+=n*sum(s['stop'] for s in t['oracle_trace'])
        assert sum(counts.values())==160000 and sum(steps.values())==320000
        exposures[model]=dict(root_exposures=dict(counts),decision_exposures=dict(steps),STOP_exposures=dict(stop))
    traincontexts=set()
    for t in train:
        for s in t['oracle_trace']: traincontexts.update(map(int,ids[t['world_index'],s['current']]))
    evalcontexts=set()
    for t in oracle:
        for s in t['oracle_trace']: evalcontexts.update(map(int,ids[t['world_index'],s['current']]))
    return dict(TRAIN_roots=800,TRAIN_families=200,TRAIN_supported_depths=[1,2],EVAL_roots=720,EVAL_families=180,
        EVAL_depths=[3,4,5],EVAL_families_per_depth=60,all_candidates=12,entities=40,
        TRAIN_worlds_byte_equivalent_to_UB25=True,new_EVAL_seed_and_world_matches=0,
        role_labels_or_auxiliary_losses=False,render_exposures=exposures,
        local_contexts=dict(TRAIN_unique=len(traincontexts),EVAL_unique=len(evalcontexts),overlap=len(traincontexts&evalcontexts)),
        feature_catalog_contexts=len(texts['original']),oracle_executor_replay_roots=720,
        programmed_false_unknown=True,protected_evaluation_opened=False)

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    assert sha(HERE/'executor.py')==sha(UB25/'source'/'executor.py')
    assert sha(HERE/'oracle.py')==sha(UB25/'source'/'oracle.py')
    public,oracle,families=population(); texts,ids=catalog(public); renderings=render_schedules(public)
    checks=audit(public,oracle,families,texts,ids,renderings)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n,r in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',oracle),('FAMILIES.jsonl',families)):
        jsonl(OUT/n,r)
    for a in ARMS: jsonl(OUT/(a+'-TEXTS.jsonl'),texts[a])
    save_npy(OUT/'STATE-FEATURE-IDS.npy',ids)
    for m,v in renderings.items(): save_npy(OUT/(m+'-RENDER-SCHEDULE.npy'),v)
    for n in ('TRAIN-TEACHER.jsonl','ROOT-SCHEDULE.npy','SELECTOR-INITIAL.pt','SELECTOR-SCALER.npz'):
        shutil.copy2(UB25/n,OUT/n)
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-28',status='FROZEN_BEFORE_FITTING_AND_NEW_EVALUATION',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB25=UB25_MANIFEST,UB26=UB26_MANIFEST,UB27=UB27_MANIFEST),model_revision=REVISION,
        architecture='Original98434parameter Selector:1536->64 GELU dropout.1->1 plus learned scalar STOP;frozen151032576parameter UltraBERT',
        training=dict(models=list(MODELS),epochs=200,batch_roots=64,updates_each=2600,root_exposures_each=160000,
            decision_exposures_each=320000,optimizer='AdamW',lr=.001,weight_decay=.01,
            objective='Original per-root mean next-premise CE over gold TRAIN decision states,then mean over roots',
            initialization='Exact UB25 SELECTOR-INITIAL.pt in both arms,identical Torch seed and dropout-call schedule',
            scaling='Exact frozen UB25 SELECTOR-SCALER.npz in both arms,no refit',
            root_schedule='Exact UB25 ROOT-SCHEDULE.npy in both arms',
            syntax='One input-only rendering assigned per root/epoch,shared across all its teacher states and ALL12 candidates;CONTROL original/passive,TEACHING original/passive/contains;balanced rotation from case hash',
            selection='Fixed final epoch200,no EVAL-dependent fitting or rescue',auxiliary_role_labels=False),
        evaluation='720 fresh public EVAL roots/180 families at depths3,4,5;all three syntax forms per frozen model;same canonical menu,IDs,order and executor;all39 public non-goal states enumerated without oracle paths',
        primary='Full valid-chain success by depth/form;teacher-forced edges/STOP;first failed decision;FALSE/UNKNOWN pairs;positive TRUE controls;paired family differences',
        prediction_boundary='Commit all public-state logits and full executor rollouts for all six model/form combinations before reading new EVAL oracle for scoring',
        bootstrap=dict(unit='family',replicates=5000,seed_rule='stable([SEED,key])'),
        cache_policy='Hash-verified exact-text raw frozen features from UB26,UB27 and UB25;missing inputs use unchanged extraction kernel;TRAIN scaler never refitted',
        constraints='No role probes installed,no role labels,no applicability mask,no ranking repair,no executor corrections,no backbone training. FALSE/UNKNOWN closure and transitivity remain programmed.',
        limits='All three finite constructions taught to TEACHING;no unseen-grammar claim. Familiar canonical local contexts may recur despite independent full-world families and longer paths. No superiority over exact symbolic matching is claimed.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks,flush=True)

if __name__=='__main__': main()
