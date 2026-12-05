"""Freeze all public inputs, oracle custody, model bytes and plan before inference."""
import ast
import shutil
import subprocess
import sys
from common import *
from data import generate,catalogs,audit

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8'))
    assert not OUT.exists(); verify_parent()
    test=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    public,truth,families=generate(); history=list(rows(UB40/'HISTORICAL-PUBLIC.jsonl'))
    texts,ids=catalogs(public,history); result=audit(public,truth,families,history,texts,ids)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for name,r in (('PUBLIC-GRAPHS.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families)):
        jsonl(OUT/name,r)
    for name in ('HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl','HISTORICAL-SYNTAX.jsonl'):
        shutil.copy2(UB40/name,OUT/name)
    for a in FORMS: jsonl(OUT/(a+'-TEXTS.jsonl'),texts[a])
    for domain,index in ids.items(): save_npy(OUT/(domain+'-STATE-IDS.npy'),index)
    for root,source,target in ((UB40,'TEACHING-head.pt','UB40-head.pt'),(UB28,'TEACHING-head.pt','UB28-head.pt'),
        (UB40,'SELECTOR-SCALER.npz','SELECTOR-SCALER.npz')):
        shutil.copy2(root/source,OUT/target)
    write(OUT/'MODEL-FREEZE.json',dict(identity='FROZEN_UB40_TEACHING_AND_UB28_TEACHING',training_updates=0,
        artifacts={n:sha(OUT/n) for n in ('UB40-head.pt','UB28-head.pt','SELECTOR-SCALER.npz')},
        encoder_revision=REVISION,parameters_per_head=98434,scaler_refitted=False,head_selection=False))
    write(OUT/'INPUT-AUDIT.json',result)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=4,stdout=test.stdout,stderr=test.stderr))
    write(OUT/'MODEL-FACING-ABI.json',dict(identity='UNCHANGED_UB40_POINTWISE_SELECTOR',
        text='Premise: {fact}\nQuestion: Which premise gives the immediate container of Entity0? The goal is Entity1.',
        feature='Final-layer question768+single-premise768,original TRAIN standardizer',
        coordinates='Exact current0,goal1,remaining public ordinals ascending;40 entities,12 visible candidate slots',
        selector='1536->64->1 with learned scalar STOP;98434 parameters;all12 premises independently scored,no mask',
        model_receives=['canonical premise text','fixed canonical question'],
        scorer_only=['family','state kind','expected local action','graph closure','future trajectory'],
        executor='Byte-identical UB25 rejecting executor;no fallback or replacement action',protected_evaluation_opened=False))
    with (OUT/'LITERATURE-NOTE.md').open('x',encoding='utf-8') as f:
        f.write('# Design connections\n\n'
            '[Gardner et al., Contrast Sets](https://arxiv.org/abs/2004.02709) motivates controlled label-changing perturbations. Here exactly one directed edge changes the correct local action.\n\n'
            '[Rodionov and Prokhorenkova, Discrete Neural Algorithmic Reasoning](https://proceedings.mlr.press/v267/rodionov25a.html) motivates inspecting decisions and discrete state transitions separately. Their architectural guarantees do not establish guarantees for our learned selector.\n\n'
            '[AgentAbstain](https://arxiv.org/abs/2607.10059) uses paired act/abstain scenarios. Our STOP is a finite local no-outgoing-premise decision, not general agent abstention.\n')
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-41',status='FROZEN_BEFORE_NEW_EVAL_INFERENCE',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},
        input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB40=UB40_MANIFEST,UB28=UB28_MANIFEST),namespace=NAMESPACE,seed=SEED,
        model_revision=REVISION,training_updates=0,head_or_threshold_selection=False,population=result,
        primary='Mixed-syntax both-sibling local correctness/60:STOP in A,designated outward premise in B',
        secondary='Three uniform taught grammar forms;single-incoming terminal controls;uncorrected complete rollout;historical720-root regression',
        controlled_edit='Other->Current reverses to Current->Other;fixed Goal->Current trap,all other facts,slots,entities,coordinates,question and syntax unchanged',
        semantics='Acyclic functional directed graph,complete records;neither sibling reaches Goal. B must take one valid move,then STOP. Goal reachability is not the local selection target.',
        invariance='Require byte-identical unchanged pointwise packets,raw feature IDs and exact logits,including incoming trap and learned STOP. Only edited premise score can differ.',
        margins=['A STOP-best premise','B outgoing-STOP','B outgoing-best other action','edited score B-A','fixed trap and STOP identity'],
        bootstrap=dict(unit='60 independent families;all sibling states and grammar views retained',replicates=5000,seed=SEED),
        feature_policy='Exact UB40 catalog and raw-feature prefix;append new public ordinal contexts only. No scaler fit.',
        prediction_boundary='Input-only worker commits all logits and uncorrected traces before new EVAL oracle scoring',
        replay_tolerances=dict(features_absolute=1e-4,scores_absolute=1e-6),
        limits='Finite controlled grammar,programmed coordinates,termination verification and completeness logic;historical comparators not a new matched training comparison;engineered score identity not document robustness.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',result,flush=True)

if __name__=='__main__': main()
