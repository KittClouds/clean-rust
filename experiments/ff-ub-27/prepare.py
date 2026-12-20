"""Prospective data/fit/evaluation freeze; no model or probe fitting."""
import ast
import shutil
from collections import Counter
import numpy as np
from common import *
from panel import generate,role

def catalog(menus):
    language=frozen('language',UB26)
    ids=np.empty((len(menus),12),np.int32); pairs=[]; index={}
    for i,row in enumerate(menus):
        for j,f in enumerate(row['facts']):
            key=(f['child'],f['parent'])
            if key not in index: index[key]=len(pairs); pairs.append(key)
            ids[i,j]=index[key]
    texts={a:[language.render(x,y,a) for x,y in pairs] for a in ARMS}
    for a in ARMS: assert [language.parse(t['fact']) for t in texts[a]]==pairs
    return texts,ids

def audit(menus,families,probe,truth,texts,ids):
    trainshapes={t['graph_shape'] for t in truth if t['split']=='TRAIN'}
    testshapes={t['graph_shape'] for t in truth if t['split']=='EVAL'}
    assert not trainshapes&testshapes
    oldfamilies={r['family_id'] for root in (UB25,UB26) for r in rows(root/'FAMILIES.jsonl')}
    assert not oldfamilies&{f['family_id'] for f in families}
    trainids=set(ids[[i for i,r in enumerate(menus) if r['split']=='TRAIN']].ravel().tolist())
    testids=set(ids[[i for i,r in enumerate(menus) if r['split']=='EVAL']].ravel().tolist())
    assert not trainids&testids
    for a in ARMS:
        assert not {texts[a][i]['text'] for i in trainids}&{texts[a][i]['text'] for i in testids}
    census=Counter((p['split'],p['label']) for p in probe)
    assert census=={('TRAIN',0):120,('TRAIN',1):120,('TRAIN',2):120,('EVAL',0):60,('EVAL',1):60,('EVAL',2):60}
    for row,t in zip(menus,truth):
        assert t['roles']==[role(f) for f in row['facts']]
        if t['selected']!=12: assert row['facts'][t['selected']]['child']==0
    return dict(status='PASS_BEFORE_FITTING',TRAIN_families=120,EVAL_families=60,
        TRAIN_probe_examples_per_role_per_syntax=120,EVAL_probe_examples_per_role_per_syntax=60,
        TRAIN_probe_examples=1080,EVAL_probe_examples=540,full_menus=360,
        TRAIN_graph_shapes=len(trainshapes),EVAL_graph_shapes=len(testshapes),graph_shape_overlap=0,
        exact_probe_TRAIN_EVAL_text_overlap=0,TRAIN_unique_coordinate_pairs=len(trainids),EVAL_unique_coordinate_pairs=len(testids),
        TRAIN_nonquery_coordinates=list(range(2,20)),EVAL_nonquery_coordinates=list(range(26,40)),
        all_candidates_retained=12,public_current=0,public_goal=1,protected_evaluation_opened=False)

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    menus,families,probe,truth=generate(); texts,ids=catalog(menus)
    checks=audit(menus,families,probe,truth,texts,ids)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    public_probe=[{k:v for k,v in r.items() if k!='label'} for r in probe]
    for n,r in (('PUBLIC-MENUS.jsonl',menus),('FAMILIES.jsonl',families),('PROBE-INDEX.jsonl',public_probe),
        ('TRAIN-PROBE-TEACHER.jsonl',[r for r in probe if r['split']=='TRAIN']),
        ('EVAL-PROBE-TRUTH.jsonl',[r for r in probe if r['split']=='EVAL']),('MENU-TRUTH.jsonl',truth)):
        jsonl(OUT/n,r)
    for a in ARMS: jsonl(OUT/(a+'-TEXTS.jsonl'),texts[a])
    save_npy(OUT/'MENU-FEATURE-IDS.npy',ids)
    for n in ('SELECTOR-head.pt','SELECTOR-SCALER.npz'): shutil.copy2(UB25/n,OUT/n)
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-27',status='FROZEN_BEFORE_FITTING_OR_EVALUATION',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB25=UB25_MANIFEST,UB26=UB26_MANIFEST),model_revision=REVISION,
        population=checks,roles=['OUTGOING','INCOMING','UNRELATED'],
        inputs='Only final contextual Q768+premise768 features of the exact UB25 local question/premise interface. Current Entity0,goal Entity1. No parsed role,graph structure,split metadata or applicability flag enters either learned head.',
        fit=dict(family='One multinomial linear logistic probe,1536->3,4611 parameters',
            scaler='Exact frozen UB25 TRAIN scaler; no new feature selection or scaling',
            objective='Multiclass mean CE+.5*sum(weight**2)/N,C=1,Torch CPU FP64 LBFGS,strong_wolfe,max_iter1000,tolerance_grad1e-7,tolerance_change1e-9,4threads',
            labels='One OUTGOING,INCOMING,UNRELATED candidate per TRAIN family,all three syntaxes;1080 balanced cases',
            selection='One fixed fit,no hyperparameter search,no EVAL-based selection'),
        comparator='Exact UB25 head,scaler,STOP bias remain frozen; full12-candidate menus, no mask or executor change',
        probe_menu_rule='Select maximum P(OUTGOING) among all12 only when at least one candidate argmax role is OUTGOING; otherwise STOP. No threshold fit or oracle eligibility. Also report unrestricted outgoing ranking on supported menus.',
        primary='Per-syntax heldout role accuracy/BA/macroF1 and confusion; exact menu role vector; next-step choice and STOP; paired family comparison with frozen selector',
        structural_holdout='TRAIN12-edge path forests;EVAL12-edge converging forests with multiple incoming distractors. At most one outgoing edge remains; no branching search. Exact forest isomorphism signatures disjoint.',
        lexical_holdout='Disjoint nonquery coordinate ranges prevent identical local texts across probe TRAIN/EVAL. All syntax templates taught;this tests decoding across unseen coordinates and graph families,not unseen English.',
        bootstrap=dict(unit='family',replicates=5000,seed_rule='stable([SEED,key])'),
        cache_policy='Reuse exact-text hash-verified UB26 raw features;encode only missing contexts using the unchanged frozen extraction kernel. Replay sampled features against fresh encoding.',
        inference_policy='Commit probe and frozen-selector predictions before EVAL role/menu truth scoring. Generator derivations allowed for instrument validation;protected evaluation never contacted.',
        limits='Successful probe establishes bounded linear accessibility,not causal use or unrestricted grammar. Global structure is not in the local feature text; graph holdout prevents family reuse,not proof of graph reasoning.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks,flush=True)

if __name__=='__main__': main()
