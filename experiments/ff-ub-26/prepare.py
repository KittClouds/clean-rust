"""Freeze public worlds, exhaustive input catalog and novelty before inference."""
import ast
import shutil
from collections import Counter

import numpy as np

from common import *
from worlds import generate,coordinates,NODES,PREMISES
from language import render,parse,test
from oracle import solve,validate
from executor import execute,verify_proof

def catalog(public):
    ids=np.full((len(public),NODES,PREMISES),-1,np.int32); pairs=[]; index={}
    for wi,row in enumerate(public):
        for current in range(NODES):
            if current==row['goal']: continue
            frame=coordinates(row,current)
            for j,f in enumerate(row['facts']):
                key=(int(frame[f['child']][6:]),int(frame[f['parent']][6:]))
                if key not in index: index[key]=len(pairs); pairs.append(key)
                ids[wi,current,j]=index[key]
    texts={arm:[render(a,b,arm) for a,b in pairs] for arm in ARMS}
    for arm in ARMS:
        assert [parse(t['fact']) for t in texts[arm]]==pairs
    return texts,ids

def preflight(public,truth):
    for row,t in zip(public,truth):
        label,steps=solve(row); assert label==t['expected_label']
        assert sum(not s['stop'] for s in steps)==t['depth']
        successors=validate(row)
        answer=execute(row,lambda c:successors[c][1] if c in successors else PREMISES)
        assert answer['label']==label and verify_proof(row,answer)
        assert execute(row,lambda c:PREMISES)['label']==3
        wrong=next(f['premise_id'] for f in row['facts'] if f['child']!=row['start'])
        assert execute(row,lambda c:wrong)['label']==3
        if label==2:
            terminal=steps[-1]['current']
            positive={**row,'facts':row['facts']+[dict(premise_id=12,child=terminal,parent=row['goal'])]}
            assert solve(positive)[0]==0
    assert Counter(t['expected_label'] for t in truth)=={0:360,1:180,2:180}
    return dict(roots_replayed=len(public),oracle_executor_agreement=True,
        wrong_subject_and_premature_STOP_rejected=True,UNKNOWN_compatible_completion_witnesses=180)

def novelty(texts,public,ids):
    oldtexts=list(rows(UB25/'PREMISE-TEXTS.jsonl'))
    oldids=np.load(UB25/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    used=set()
    for t in rows(UB25/'TRAIN-TEACHER.jsonl'):
        for s in t['oracle_trace']: used.update(map(int,oldids[t['world_index'],s['current']]))
    train={oldtexts[i]['text'] for i in used}; pairs={parse(oldtexts[i]['fact']) for i in used}
    allold=set(r['case_id'] for r in rows(UB25/'PUBLIC.jsonl'))
    assert not allold.intersection(r['case_id'] for r in public)
    oldworlds={canonical_sha({k:r[k] for k in ('facts','start','goal','complete')}) for r in rows(UB25/'PUBLIC.jsonl')}
    assert not oldworlds.intersection(canonical_sha({k:r[k] for k in ('facts','start','goal','complete')}) for r in public)
    # All possible public current states, including off-trajectory ones, enter the gate.
    result={}
    for arm in ARMS:
        current={r['text'] for r in texts[arm]}; overlap=len(current&train)
        result[arm]=dict(unique_contexts=len(current),TRAIN_text_matches=overlap,
            TRAIN_novel_contexts=len(current-train),novel_fraction=len(current-train)/len(current),
            coordinate_pair_matches=sum(parse(r['fact']) in pairs for r in texts[arm]))
        if arm!='original': assert overlap==0 and len(current-train)>=300
    return dict(status='PASS_BEFORE_SCORING',actual_TRAIN_used_contexts=len(train),arms=result,
        old_world_and_case_matches=0,scope='Textual local-context novelty; same coordinate relation vocabulary and functional graph motifs retained. Not a new semantic task.')

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent(); language_tests=test()
    public,truth,families=generate(); checks=preflight(public,truth)
    assert len(public)==720 and len(families)==180
    texts,ids=catalog(public); audit=novelty(texts,public,ids)
    oracle=[]
    for wi,(r,t) in enumerate(zip(public,truth)):
        label,trace=solve(r); oracle.append({**t,'world_index':wi,'label':label,'oracle_trace':trace})
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for name,rr in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',oracle),('FAMILIES.jsonl',families)):
        jsonl(OUT/name,rr)
    for arm in ARMS: jsonl(OUT/(arm+'-TEXTS.jsonl'),texts[arm])
    save_npy(OUT/'STATE-FEATURE-IDS.npy',ids)
    for name in ('SELECTOR-head.pt','SELECTOR-SCALER.npz'): shutil.copy2(UB25/name,OUT/name)
    write(OUT/'INPUT-AUDIT.json',dict(roots=720,families=180,families_per_depth=60,
        query_depths=[3,4,5],entities=40,candidates=12,public_currents_per_root=39,
        preflight=checks,language_tests=language_tests,protected_evaluation_opened=False))
    write(OUT/'NOVELTY-AUDIT.json',audit)
    write(OUT/'MODEL-FREEZE.json',dict(parent=UB25_MANIFEST,model_revision=REVISION,
        artifacts={n:sha(OUT/n) for n in ('SELECTOR-head.pt','SELECTOR-SCALER.npz')},
        executor_sha256=sha(HERE/'executor.py'),backbone_frozen=True,updates=0))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-26',status='FROZEN_BEFORE_NEW_INFERENCE',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},
        input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parent_manifest_sha256=UB25_MANIFEST,model_revision=REVISION,arms=list(ARMS),
        namespace=NAMESPACE,population='720 fresh public roots/180 independent seed families,60 families per query depth3,4,5; four complete/partial and positive/unreachable siblings per family',
        semantics='Unchanged FUNCTIONAL-STRICT-CONTAINMENT-v1; immediate parent unique, transitivity and closure decisions programmed. New surface words preserve immediacy and argument direction.',
        inference='All39 non-goal current states and all12 candidates scored plus frozen learned STOP. No labels, path, depth, applicability mask, parser result or reachability enters the head. Commit all logits/traces before oracle scoring.',
        surface='Same final query768+premise768 joint local encoding, FP32, batch4, no truncation. Full premise span follows changed sentence. Same exact parent scaler, weights, STOP and executor.',
        primary='Full valid-chain success by depth and wording; paired family differences; teacher-forced edge/STOP accuracy; FALSE/UNKNOWN pairs; first failed step and wrong-direction choices',
        novelty_gate='Every novel-arm local input must be TRAIN-text-novel with at least300 distinct new contexts. No model-result-based panel filtering.',
        bootstrap=dict(unit='family',replicates=5000,seed_rule='stable([SEED,key])'),
        limitations='Two fixed finite English constructions, same graph motifs and coordinate vocabulary; textual novelty is not semantic novelty. Exact lexical subject matching solves the original task. No claim of learned transitivity or neural superiority to rules.',
        replay=dict(feature_absolute_tolerance=1e-4,logit_absolute_tolerance=1e-6,features_per_arm=24),
        training=False,protected_evaluation_opened=False))
    print('DESIGN_FROZEN',len(public),'roots',len(texts['original']),'contexts per arm',audit,flush=True)

if __name__=='__main__': main()
