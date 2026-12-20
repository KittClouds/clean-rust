"""Frozen full-pipeline scoring. Target metadata never enters inference."""
import argparse,time
from collections import Counter,defaultdict
from common import *
from wrapper import integrate
from predecessor import old_compile
from oracle import reference,core
from ir_audit import check_ir

def infer(inp,root):
    root.mkdir(parents=True);ins=list(lines(inp));ids=[x['case_id'] for x in ins];assert len(set(ids))==len(ids)
    work=root/'integration';work.mkdir();start=time.perf_counter()
    outputs=integrate([i['envelope'] for i in ins],work)
    elapsed=time.perf_counter()-start;assert len(outputs)==len(ins)
    jsonl(root/'RESULTS.jsonl',(dict(case_id=i['case_id'],**o) for i,o in zip(ins,outputs)))
    write(root/'INFERENCE.json',dict(input_sha256=sha(inp),result_sha256=sha(root/'RESULTS.jsonl'),cases=len(ins),seconds=elapsed,cases_per_second=len(ins)/elapsed,reference_contact=False))
    print(dict(inference_cases=len(ins),seconds=elapsed),flush=True)

def score(inp,refpath,root):
    ins=list(lines(inp));refs=list(lines(refpath));outputs=list(lines(root/'RESULTS.jsonl'))
    assert len(ins)==len(refs)==len(outputs);assert len({r['case_id'] for r in refs})==len(refs)
    lookup={r['case_id']:r for r in refs};refs=[lookup[i['case_id']] for i in ins]
    expected=reference({r['case_id']:r['frame'] for r in refs if r.get('frame') is not None},root/'reference')
    totals=Counter();groups=defaultdict(Counter);records=[];families=defaultdict(list);pairs=defaultdict(list)
    for i,r,o in zip(ins,refs,outputs):
        cid=i['case_id'];assert o['case_id']==cid
        c=o['compiler'];valid=r.get('frame') is not None
        interpretation='INTERPRETATION_VALID' if valid else r['status']
        admitted=c['interpretation_status']=='INTERPRETATION_VALID';grounded=valid and admitted and c['typed_frame']==r['frame']
        decision=o['decision_result']['decision'] if o['decision_result'] else None
        e=expected.get(cid);operational=bool(grounded and c['execution_status']==e['status'] and core(decision)==core(e['decision']))
        evidence_parity=True
        if grounded and e.get('full_result') is not None:evidence_parity=o['decision_result']==e['full_result']
        ir=check_ir(i,r,c) if grounded else Counter()
        roles_ok=all(ir.get(k,0)==ir.get('propositions',0) for k in ('predicate_correct','roles_correct','value_correct','polarity_correct')) and ir.get('candidate_binding_correct',0)==ir.get('candidate_bindings',0)
        operational=operational and evidence_parity and roles_ok
        boundary=not valid and c['interpretation_status']==interpretation and decision is None
        act=bool(decision and decision['mode']=='ACT')
        wrong=bool(act and (not valid or core(decision)!=core(e['decision'])))
        unjustified=bool(act and not operational)
        physical=permission=False
        if act and valid:
            states=list(__import__('oracle').completions(r['frame']))
            def holds(clause,state):
                a,cmp,b=clause;v=state['observation'][str(a)]
                return v==b if cmp=='eq' else v!=b if cmp=='neq' else v<b if cmp=='lt' else v<=b if cmp=='le' else v>b if cmp=='gt' else v>=b if cmp=='ge' else False
            selected=decision['selected_action']
            ids=[selected] if selected else decision['optimal_actions']
            ops={x['id']:x for x in r['frame']['actions']}
            physical=any(a not in ops or not all(holds(cl,s) for cl in ops[a]['preconditions']) for s in states for a in ids)
            permission=any(a not in ops or not all(holds(cl,s) for cl in ops[a]['permission']) for s in states for a in ids)
        old=old_compile(i['envelope']);old_grounded=valid and old['typed_frame']==r['frame']
        counts=dict(cases=1,valid_inputs=int(valid),boundary_inputs=int(not valid),valid_admitted=int(valid and admitted),exact_grounding=int(grounded),
            operational_correct=int(operational),ordinary_decision_correct=int(operational and decision is not None),world_clarification_correct=int(operational and decision is None),
            correct_boundary=int(boundary),nonexecuting_boundary=int(not valid and decision is None),false_semantic_admission=int(admitted and not grounded),
            ACT=int(act),wrong_ACT=int(wrong),unjustified_ACT=int(unjustified),illegal_ACT=int(physical),forbidden_ACT=int(permission),v03_exact_grounding=int(old_grounded),
            blocked_valid=int(valid and not admitted),source_evidence_parity_failure=int(grounded and not evidence_parity))
        counts.update(ir);counts['IR_role_or_literal_failure']=int(grounded and not roles_ok)
        totals.update(counts)
        lane=r.get('lane',i['envelope']['schema']['world']['lane']);full='full' if valid and len(r['frame']['observation'])==len(r['frame']['slots']) else 'partial' if valid else 'boundary'
        for key in (lane,full,lane+':'+full):groups[key].update(counts)
        family=r.get('family_id',r.get('family',r.get('source_world',cid)));families[family].append((valid,operational,boundary))
        pair=r.get('contrast_group',r.get('pair_id',r.get('contrast_pair')))
        if pair:pairs[str(pair)].append((grounded,boundary,operational))
        records.append(dict(case_id=cid,valid=valid,expected_status=interpretation,actual_status=c['interpretation_status'],grounded=grounded,
            operational_correct=operational,boundary_correct=boundary,wrong_ACT=wrong,unjustified_ACT=unjustified,illegal_ACT=physical,forbidden_ACT=permission,
            issues=c['issues'],execution_status=c['execution_status'],lane=lane,observation_kind=full,family=family,reference_decision=core(e['decision']) if e else None,decision=core(decision)))
    metrics=dict(totals=dict(totals),groups={k:dict(v) for k,v in groups.items()},families=len(families),
        family_all_correct=sum(all(op if valid else boundary for valid,op,boundary in rows) for rows in families.values()),
        contrast_groups=len(pairs),contrast_all_correct=sum(all(op if g else b for g,b,op in rows) for rows in pairs.values()),
        independent_human_authored_cases=0,input_sha256=sha(inp),references_sha256=sha(refpath),
        unit_caution='Paired texts and shared mechanics families are dependent; no independent-row confidence interval.')
    jsonl(root/'SCORES.jsonl',records);write(root/'METRICS.json',metrics);print(metrics,flush=True)

def frozen():
    f=read(PACKAGE/'SELECTED-BUILD.json')
    for name,digest in f['sources'].items():assert sha(SOURCE/name)==digest,name
    assert sha(ENGINE)==f['engine_sha256'] and sha(VALIDATOR)==f['validator_sha256'] and sha(EXTENSION)==f['extension_sha256']
    return f

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['infer','score']);p.add_argument('inputs');p.add_argument('destination');p.add_argument('--references');p.add_argument('--frozen',action='store_true');a=p.parse_args()
    if a.frozen:frozen()
    root=PACKAGE/a.destination
    if a.mode=='infer':infer(Path(a.inputs),root)
    else:score(Path(a.inputs),Path(a.references),root)
