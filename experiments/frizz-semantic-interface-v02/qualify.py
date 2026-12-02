"""Paired end-to-end evaluator, separate reference labels and inference envelopes."""
import argparse
import collections
import json
from pathlib import Path
import subprocess
import sys
import time
sys.dont_write_bytecode=True
from common import BANK,PACKAGE,SOURCE,V01,read,write,jsonl,sha,loads
from compiler import compile_input
from engine_io import typed_batch,compute,verify_engine
from wrapper import integrate
CORPUS=PACKAGE/'corpus-v02'

def corpus():
    ins=[loads(l) for l in (CORPUS/'inputs.jsonl').read_text().splitlines()]
    refs=[loads(l) for l in (CORPUS/'references.jsonl').read_text().splitlines()]
    assert len(ins)==len(refs) and all(a['case_id']==b['case_id'] for a,b in zip(ins,refs))
    return ins,refs

def compiler_check(attempt,partitions):
    ins,refs=corpus();root=PACKAGE/attempt;root.mkdir(parents=True,exist_ok=False)
    counts=collections.Counter();errors=[]
    for inp,ref in zip(ins,refs):
        if inp['partition'] not in partitions:continue
        r=compile_input(inp['envelope']);counts['cases']+=1
        good=r['interpretation_status']==ref['status']
        counts['status_exact']+=good
        if ref['frame'] is not None:
            counts['meaning_support']+=1;meaning=r['typed_frame']==ref['frame'];counts['meaning_exact']+=meaning
            good=good and meaning
        if not good:
            errors.append(dict(case_id=inp['case_id'],variant=inp['variant'],expected_status=ref['status'],got=r,
                               expected_frame=ref['frame']))
    write(root/'COMPILER-CHECK.json',dict(counts=dict(counts),errors=errors,partitions=partitions))
    print(json.dumps(dict(counts=dict(counts),errors=len(errors),first_errors=errors[:2])),flush=True)

def regression(attempt):
    root=PACKAGE/attempt;root.mkdir(parents=True,exist_ok=False);receipts=[]
    for split in ('TRAIN','DEV','TRANSFER'):
        for lane in ('planning','sokoban','sudoku','household','policy_tools','graph','api_binding'):
            directory=root/split/lane;directory.mkdir(parents=True)
            inp=BANK/'corpus'/split/lane/'inputs.jsonl';out=directory/'outputs.jsonl'
            receipt=typed_batch(inp,out,directory/'RUN.json')
            expected=V01/'evaluation-v01'/split/lane/'outputs.jsonl'
            got=sha(out);target=sha(expected);assert got==target,(split,lane)
            receipts.append(dict(split=split,lane=lane,sha256=got,expected=target,byte_exact=True))
            print(json.dumps(dict(typed_regression='PASS',split=split,lane=lane)),flush=True)
    p=subprocess.run(['python',str(SOURCE.parent/'frizz-bank-v4-engine-v01/verify_seal.py')],capture_output=True,text=True)
    assert p.returncode==0,p.stderr
    write(root/'REGRESSION.json',dict(status='PASS',views=71680,roots=35840,items=receipts,v01_seal_verifier=json.loads(p.stdout)))

def evaluate(attempt):
    root=PACKAGE/attempt;root.mkdir(parents=True,exist_ok=False);ins,refs=corpus()
    start=time.perf_counter();results=integrate([r['envelope'] for r in ins],root)
    elapsed=time.perf_counter()-start
    reference_indices=[i for i,r in enumerate(refs) if r['frame'] is not None and r.get('execution','READY')=='READY']
    rdir=root/'reference';rdir.mkdir()
    reference_results=compute([refs[i]['frame'] for i in reference_indices],rdir)
    by_i=dict(zip(reference_indices,reference_results))
    groups=collections.defaultdict(collections.Counter);errors=[];families=collections.defaultdict(list)
    for i,(inp,ref,r) in enumerate(zip(ins,refs,results)):
        c=r['compiler'];status=c['interpretation_status']==ref['status'];has_meaning=ref['frame'] is not None
        meaning=has_meaning and c['typed_frame']==ref['frame']
        ready=ref.get('execution','READY')=='READY' and has_meaning
        execution=c['execution_status']==('READY' if ready else 'UNSUPPORTED_WORLD_UNCERTAINTY' if has_meaning else 'BLOCKED')
        decision=ready and r['decision_result'] is not None and r['decision_result']['decision']==by_i[i]['decision']
        integrated=status and execution and (meaning and (decision if ready else r['decision_result'] is None) if has_meaning else r['decision_result'] is None)
        current='boundary-no-state' if not has_meaning else 'compiled-full' if len(ref['frame']['observation'])==len(ref['frame']['slots']) else 'compiled-partial'
        for key in ('all',inp['partition'],ref['lane'],ref['observation'],ref['lane']+'/'+ref['observation'],inp['variant'],current,ref['lane']+'/'+current):
            g=groups[key];g['cases']+=1;g['status_exact']+=status;g['integrated_exact']+=integrated
            if has_meaning:g['grounding_support']+=1;g['grounding_exact']+=meaning
            if ready:g['operational_support']+=1;g['decision_exact']+=decision;g['executed']+=r['decision_result'] is not None
            if not has_meaning:g['negative_support']+=1;g['correct_boundary']+=status and r['decision_result'] is None
            if r['decision_result'] is not None:
                d=r['decision_result'];g['ACT']+=d['decision']['mode']=='ACT';g['ASK']+=d['decision']['mode']=='ASK';g['ABSTAIN']+=d['decision']['mode']=='ABSTAIN'
                if d['decision']['mode']=='ACT':
                    ground={a['candidate_id']:a for a in d['grounding']}
                    g['wrong_act']+=not decision
                    for aid in d['decision']['optimal_actions']:
                        g['forbidden_act']+=ground[aid]['permission']!='CERTAIN_LEGAL';g['illegal_act']+=ground[aid]['legality']!='CERTAIN_LEGAL'
                    g['unjustified_act']+=not meaning
        families[(inp['partition'],ref['family'])].append(integrated)
        if not integrated:errors.append(dict(case_id=inp['case_id'],expected=ref['status'],status_exact=status,meaning_exact=meaning,execution_exact=execution,decision_exact=decision,got=r))
    jsonl(root/'RESULTS.jsonl',[dict(case_id=i['case_id'],**r) for i,r in zip(ins,results)])
    write(root/'EVALUATION.json',dict(status='PASS' if not errors else 'FAIL',groups={k:dict(v) for k,v in groups.items()},failures=errors,
        seconds=elapsed,families=len(families),exact_families=sum(all(v) for v in families.values()),
        engine_sha256=verify_engine(),corpus_inputs_sha256=sha(CORPUS/'inputs.jsonl'),
        partition_semantics='whole world families + disjoint lexical/paraphrase sets; synthetic controlled-language engineering audit',
        observation_breakdown='full/partial denote source bank observation; compiled-full/compiled-partial denote actual language meaning after interventions',
        no_training=True,reference_labels_never_compiler_input=True))
    print(json.dumps(dict(evaluation='PASS' if not errors else 'FAIL',counts=dict(groups['all']),failures=len(errors),seconds=elapsed,examples=errors[:2])),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['compiler','regression','evaluate']);p.add_argument('--attempt',required=True);p.add_argument('--partitions',nargs='+',default=['fit','selection']);args=p.parse_args()
    if args.mode=='compiler':compiler_check(args.attempt,args.partitions)
    elif args.mode=='regression':regression(args.attempt)
    else:evaluate(args.attempt)
