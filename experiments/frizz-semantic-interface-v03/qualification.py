"""Paired reference scoring, never imported by the production compiler.

The multi-slot oracle enumerates public domains independently in Python, then
asks the unchanged v01 executable about each fully observed completion.
"""
import argparse
import copy
import itertools
import time
from collections import Counter,defaultdict
from common import *
from engine_io import compute,extend
from wrapper import integrate
from grammar import LEGACY

def complete_frames(frame):
    missing=[i for i in range(len(frame['slots'])) if str(i) not in frame['observation']]
    combinations=1
    for i in missing:combinations*=len(frame['domains'][i])
    if combinations>1000000:raise ValueError('COMBINATION_CAP')
    for values in itertools.product(*(frame['domains'][i] for i in missing)):
        f=copy.deepcopy(frame);f['observation'].update({str(i):v for i,v in zip(missing,values)})
        state=[f['observation'][str(i)] for i in range(len(f['slots']))]
        validity=f.get('validity')
        if validity=='distinct' and state[0]==state[1]:continue
        if validity not in (None,'distinct'):raise ValueError('ORACLE_VALIDITY_NOT_QUALIFIED')
        f['complete_slots']=[str(i) for i in range(len(state))];yield f

def reference_results(frames,root):
    root.mkdir();single=[];multi=[];full=[];ranges={};out={}
    for key,f in frames.items():
        n=len(f['slots'])-len(f['observation'])
        if n<=1:single.append((key,f))
        else:
            variants=list(complete_frames(f));assert variants,'NO_ADMISSIBLE_COMPLETION'
            ranges[key]=(len(full),len(variants));full.extend(variants);multi.append(key)
    if single:
        eroot=root/'single';eroot.mkdir()
        for (key,f),r in zip(single,compute([f for key,f in single],eroot)):
            out[key]=dict(status='READY',decision=r['decision'],full_result=r)
    if full:
        eroot=root/'full-completions';eroot.mkdir();rs=compute(full,eroot)
        for key in multi:
            begin,count=ranges[key];parts=rs[begin:begin+count]
            sets=[set(r['decision']['optimal_actions']) for r in parts];common=set.intersection(*sets)
            conflict=any(s!=sets[0] for s in sets)
            if not common and conflict:out[key]=dict(status='NEEDS_WORLD_CLARIFICATION',decision=None,completion_count=count)
            else:
                ids=sorted(common);out[key]=dict(status='READY',decision=dict(mode='ACT' if ids else 'ABSTAIN',
                    optimal_actions=ids,selected_action=ids[0] if len(ids)==1 else None),completion_count=count)
        jsonl(root/'COMPLETION-RANGES.jsonl',(dict(case_id=k,begin=b,count=c) for k,(b,c) in ranges.items()))
    jsonl(root/'REFERENCE.jsonl',(dict(case_id=k,**v) for k,v in out.items()));return out

def decision_core(d):
    return {k:d[k] for k in ('mode','optimal_actions','selected_action')} if d is not None else None

def check_ir(inp,ref,compiler):
    """Reference ABI meanings; does not invoke interpreter rules or support checker."""
    schema=inp['envelope']['schema'];frame=ref['frame'];counts=Counter()
    predicates={'location':('AT','agent'),'key':('HAS_KEY','agent'),'door_open':('OPEN','door'),'parcel_held':('HELD','parcel'),
        'delivered':('DELIVERED','parcel'),'permit':('MOVEMENT_AUTHORIZED','agent'),'authenticated':('AUTHENTICATED','agent'),
        'eligible':('ELIGIBLE','agent'),'consent':('CONSENT','agent'),'refunded':('REFUNDED','agent'),'verified':('VERIFIED','agent')}
    for p in compiler['semantic_ir']['propositions']:
        name=frame['slots'][p['slot']];pred,kind=predicates[name]
        subject=schema['primary_agent'] if kind=='agent' else next(e['id'] for e in schema['entities'] if e['type']==kind)
        obj=None
        if name=='key':obj=next(e['id'] for e in schema['entities'] if e['type']=='key')
        if name=='parcel_held':obj=schema['primary_agent']
        if name=='location' and p['value'] is not None:obj=schema['locations'][str(p['value'])]
        expected=frame['observation'].get(str(p['slot'])) if p['scope']=='OBSERVATION' else next(v for i,op,v in frame['goal'] if i==p['slot']) if p['scope']=='GOAL' else p['value']
        counts['propositions']+=1;counts['predicate_correct']+=p['predicate']==pred
        counts['roles_correct']+=p['subject']==subject and (name=='location' and p['value'] is None or p['object']==obj)
        counts['value_correct']+=p['value']==expected
        polarity='UNSPECIFIED' if expected is None else 'NEGATIVE' if expected==0 and name!='location' else 'AFFIRMATIVE'
        counts['polarity_correct']+=p['polarity']==polarity
        span=p['source_span'];assert inp['envelope']['text'][span['start']:span['end']]==span['quote']
    for c in compiler['semantic_ir']['candidates']:
        expected=next(x for x in schema['candidates'] if x['id']==c['candidate_id']);counts['candidate_bindings']+=1
        counts['candidate_binding_correct']+=c['roles']==expected['roles'] and c['type']==expected['type']
    assert all(counts[k]==counts['propositions'] for k in ('predicate_correct','roles_correct','value_correct','polarity_correct')),counts
    assert counts['candidate_bindings']==counts['candidate_binding_correct'],counts
    return counts

def score(inputs,refs,outputs,reference,root):
    totals=Counter();groups=defaultdict(Counter);records=[];pairs=defaultdict(list)
    for inp,ref,result in zip(inputs,refs,outputs):
        assert inp['case_id']==ref['case_id'];cid=inp['case_id'];c=result['compiler'];valid=ref['status']=='INTERPRETATION_VALID'
        accepted=c['interpretation_status']=='INTERPRETATION_VALID';grounded=valid and c['typed_frame']==ref['frame']
        status_ok=c['interpretation_status']==ref['status'];decision=result['decision_result']['decision'] if result['decision_result'] is not None else None
        expected=reference.get(cid);operational=valid and grounded and expected['status']==c['execution_status'] and decision_core(decision)==decision_core(expected['decision'])
        if operational and expected.get('full_result') is not None:assert result['decision_result']==expected['full_result'],'SEALED_ENGINE_EVIDENCE_PARITY'
        ir_counts=check_ir(inp,ref,c) if grounded else Counter()
        act=decision is not None and decision['mode']=='ACT';wrong_act=act and not operational
        old=LEGACY.compile_input(inp['envelope']);old_grounded=valid and old['typed_frame']==ref['frame']
        counters=dict(cases=1,valid_inputs=int(valid),valid_admitted=int(valid and accepted),exact_grounding=int(grounded),
            correct_boundary=int(not valid and status_ok),boundary_inputs=int(not valid),false_semantic_admission=int(accepted and not grounded),
            operational_correct=int(operational),ordinary_decisions=int(valid and operational and decision is not None),
            world_clarifications=int(valid and operational and decision is None),wrong_ACT=int(wrong_act),ACTs=int(act),
            v02_exact_grounding=int(old_grounded),v02_executable=int(old_grounded and old['execution_status']=='READY'),
            valid_blocked=int(valid and not accepted))
        totals.update(counters)
        totals.update(ir_counts)
        for group in (ref['lane'],inp['population'],'full' if valid and len(ref['frame']['observation'])==len(ref['frame']['slots']) else 'partial' if valid else 'boundary'):
            groups[group].update(counters)
        if valid and ref.get('meaning_preserving'):pairs[ref['source_world']].append((grounded,decision_core(decision),c['execution_status']))
        records.append(dict(case_id=cid,expected_status=ref['status'],actual_status=c['interpretation_status'],grounded=grounded,
            boundary_correct=status_ok,operational_correct=operational,wrong_ACT=wrong_act,issues=c['issues'],
            execution_status=c['execution_status'],source_world=ref.get('source_world'),family=ref.get('family'),
            reference_decision=expected['decision'] if expected else None,decision=decision))
    pair_count=sum(len(v)==2 for v in pairs.values());pair_pass=sum(len(v)==2 and all(x[0] for x in v) and v[0][1:]==v[1][1:] for v in pairs.values())
    metrics=dict(totals=dict(totals),groups={k:dict(v) for k,v in groups.items()},paraphrase_pairs=pair_count,exact_pair_agreement=pair_pass,
        independent_human_authored_cases=0,qualification='agent-authored family-disjoint engineering corpus; shared lexical rules, no independent entailment oracle',
        corpus_source_hashes={k:sha(root.parent.parent/'language-corpus-v02'/root.name/k) for k in ('inputs.jsonl','references.jsonl')} if root.name in ('development','selection','audit') else {})
    jsonl(root/'SCORES.jsonl',records);write(root/'METRICS.json',metrics);return metrics

def language(partition,destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);corpus=PACKAGE/'language-corpus-v02'/partition
    ins=list(lines(corpus/'inputs.jsonl'));refs=list(lines(corpus/'references.jsonl'))
    start=time.perf_counter();work=root/'integration';work.mkdir();outputs=integrate([i['envelope'] for i in ins],work)
    elapsed=time.perf_counter()-start;jsonl(root/'RESULTS.jsonl',(dict(case_id=i['case_id'],**r) for i,r in zip(ins,outputs)))
    oracle=reference_results({r['case_id']:r['frame'] for r in refs if r['frame'] is not None},root/'reference')
    metrics=score(ins,refs,outputs,oracle,root);write(root/'TIMING.json',dict(seconds=elapsed,cases=len(ins),cases_per_second=len(ins)/elapsed))
    print(json.dumps(metrics),flush=True)

def historical(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    ins=list(lines(V02/'corpus-v02/inputs.jsonl'));old=list(lines(V02/'nl-final-v04/RESULTS.jsonl'))
    work=root/'integration';work.mkdir();rs=integrate([i['envelope'] for i in ins],work);mismatches=[];blocked={}
    for i,o,r in zip(ins,old,rs):
        assert i['case_id']==o['case_id'];oc=o['compiler'];c=r['compiler']
        if oc['interpretation_status']!=c['interpretation_status'] or oc['typed_frame']!=c['typed_frame']:mismatches.append(i['case_id'])
        if oc['execution_status']=='READY' and o['decision_result']!=r['decision_result']:mismatches.append(i['case_id']+':decision')
        if oc['interpretation_status']=='INTERPRETATION_VALID' and oc['execution_status']!='READY':blocked[i['case_id']]=oc['typed_frame']
        if oc['typed_frame'] is None and r['decision_result'] is not None:mismatches.append(i['case_id']+':boundary')
    jsonl(root/'RESULTS.jsonl',(dict(case_id=i['case_id'],**r) for i,r in zip(ins,rs)))
    oracle=reference_results(blocked,root/'blocked-reference');counts=Counter()
    for i,r in zip(ins,rs):
        key=i['case_id']
        if key in blocked:
            ref=oracle[key];decision=r['decision_result']['decision'] if r['decision_result'] else None
            assert r['compiler']['execution_status']==ref['status'] and decision_core(decision)==decision_core(ref['decision']),key
            counts[r['compiler']['execution_status']]+=1
            if decision:counts[decision['mode']]+=1
    challenges=list(lines(V02/'challenges-final-v01/CASES.jsonl'));oldc=list(lines(V02/'challenges-final-v01/RESULTS.jsonl'))
    cw=root/'challenges';cw.mkdir();cr=integrate([c['envelope'] for c in challenges],cw)
    for c,o,r in zip(challenges,oldc,cr):
        assert o['compiler']['interpretation_status']==r['compiler']['interpretation_status'] and o['compiler']['typed_frame']==r['compiler']['typed_frame'],c
        assert o['decision_result']==r['decision_result'],c
    write(root/'REGRESSION.json',dict(cases=len(ins),mismatches=mismatches,old_executable=sum(o['compiler']['execution_status']=='READY' for o in old),
        previously_blocked=len(blocked),recovered=dict(counts),challenges=len(challenges),pass_=not mismatches))
    assert not mismatches,mismatches;print(read(root/'REGRESSION.json'),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['development','selection','audit','historical']);p.add_argument('destination');a=p.parse_args()
    if a.mode=='audit':
        freeze=read(PACKAGE/'SELECTED-BUILD.json')
        for name,digest in freeze['sources'].items():assert sha(SOURCE/name)==digest,name
        assert sha(EXTENSION)==freeze['extension_sha256']
    if a.mode=='historical':historical(a.destination)
    else:language(a.mode,a.destination)
