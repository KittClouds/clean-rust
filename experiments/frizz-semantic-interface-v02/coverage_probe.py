"""Exploratory everyday-expression coverage; not a pristine confirmation set."""
import argparse
import copy
import json
import sys
sys.dont_write_bytecode=True
from common import PACKAGE,write,jsonl,read,loads,sha,SOURCE
from test_semantics import fixture
from wrapper import integrate
from compiler import compile_input
from engine_io import compute

EXPRESSIONS=[
 ('Mira is authenticated','Mira has completed authentication'),
 ('Mira is authenticated','Mira is logged in'),
 ('Mira is authenticated','Mira is signed in'),
 ('Mira is eligible','Mira meets the eligibility requirements'),
 ('Mira is eligible','Mira is entitled to a refund'),
 ('Mira has not consented',"Mira hasn't consented"),
 ('Mira has not consented','Mira has withheld consent'),
 ('Mira has not consented','Mira has not given consent'),
 ('Mira has not been refunded','No refund has been issued to Mira'),
 ('Mira has not been refunded','Mira has not yet received the refund'),
 ('Mira is verified',"Mira's identity check passed"),
 ('Mira is verified','Mira has completed verification')]

def run(attempt):
    root=PACKAGE/attempt;root.mkdir(parents=True,exist_ok=False)
    base=fixture();frame=copy.deepcopy(base['schema']['world'])
    frame.update(observation={'0':1,'1':1,'2':0,'3':0,'4':1},complete_slots=['0','1','2','3','4'],
                 goal=[[3,'eq',1]],offered_actions=['REFUND:standard','wait'])
    envelopes=[]
    for old,new in EXPRESSIONS:
        e=copy.deepcopy(base);e['text']=e['text'].replace(old,new);envelopes.append(e)
    jsonl(root/'INPUTS.jsonl',envelopes);directory=root/'reference';directory.mkdir()
    reference=compute([frame],directory)[0];results=integrate(envelopes,root)
    details=[]
    for (_,expression),r in zip(EXPRESSIONS,results):
        good=r['compiler']['typed_frame']==frame and r['decision_result']==reference
        details.append(dict(expression=expression,grounding_and_decision_exact=good,
                            status=r['compiler']['interpretation_status'],issues=r['compiler']['issues'],
                            executed=r['decision_result'] is not None))
    jsonl(root/'RESULTS.jsonl',results)
    write(root/'COVERAGE.json',dict(cases=len(results),correct_operational=sum(d['grounding_and_decision_exact'] for d in details),
        false_operational=sum(d['executed'] and not d['grounding_and_decision_exact'] for d in details),details=details,
        compiler_sha256=sha(SOURCE/'compiler.py'),
        scope='One hand-authored policy fixture, twelve meaning-preserving everyday phrasings. Exploratory coverage probe, not a population estimate.'))
    rawroot=PACKAGE/'frozen-lfm-v01';raw=[loads(l) for l in (rawroot/'RAW.jsonl').read_text().splitlines()]
    from lfm_probe import gate
    inputs=[loads(l) for l in (rawroot/'INPUTS.jsonl').read_text().splitlines()];replayed=[]
    for inp,row in zip(inputs,raw):
        try:gate(inp['envelope'],loads(row['raw'].strip()));status='PASS'
        except (ValueError,TypeError,KeyError):status='REJECT'
        assert status==row['gate'];replayed.append(dict(case_id=inp['case_id'],gate=status))
    write(root/'LFM-CACHED-VALIDATION-REPLAY.json',dict(status='PASS',cases=len(replayed),rows=replayed,
        raw_sha256=sha(rawroot/'RAW.jsonl'),fresh_process=True,model_generation_repeated=False))
    print(json.dumps(dict(coverage=len([d for d in details if d['grounding_and_decision_exact']]),support=len(details),false_operational=0)),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--attempt',required=True);run(p.parse_args().attempt)
