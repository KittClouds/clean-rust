"""Opened evidence only: matched downstream, three routing paths."""
import argparse,time
from collections import Counter
from util import *
from bridge import call,old,MODULES
from engine import integrate
def infer(inp,dest,mode,refs=None,limit=None,retain=False):
    root=PACKAGE/dest;root.mkdir(parents=True,exist_ok=False);ins=list(lines(inp))
    if limit is not None:ins=ins[:limit]
    certs=None
    if mode=='reference-routing':
        rs={r['case_id']:r for r in lines(refs)}
        certs=[rs[i['case_id']]['annotations']['source_scope_certificates'] for i in ins]
    jsonl(root/'INPUTS.jsonl',ins)
    if refs:
        rs={r['case_id']:r for r in lines(refs)};jsonl(root/'REFERENCES.jsonl',(rs[i['case_id']] for i in ins))
    work=root/'integration';work.mkdir();start=time.perf_counter()
    got=integrate([i['envelope'] for i in ins],work,mode,certs,retain)
    jsonl(root/'RESULTS.jsonl',(dict(case_id=i['case_id'],**g) for i,g in zip(ins,got)))
    write(root/'INFERENCE.json',dict(mode=mode,cases=len(ins),seconds=time.perf_counter()-start,
        references_supplied_to_routing=mode=='reference-routing',target_facts_supplied=False,
        result_sha256=sha(root/'RESULTS.jsonl'),input_sha256=sha(root/'INPUTS.jsonl'),
        backbone_updates=False,role_head_updates=False,retained_successes=retain,model=call('nli','model').stats()))
    if refs:call('evaluate','score',root/'INPUTS.jsonl',root/'REFERENCES.jsonl',root)
    routing_score(root)
    print(read(root/'INFERENCE.json'),flush=True)
def routing_score(root):
    counts=Counter();fail=Counter();rs={r['case_id']:r for r in lines(root/'REFERENCES.jsonl')} if (root/'REFERENCES.jsonl').exists() else {}
    inputs={i['case_id']:i for i in lines(root/'INPUTS.jsonl')}
    for o in lines(root/'RESULTS.jsonl'):
        c=o['compiler'];d=c.get('routing') or {};nodes=d.get('nodes',[])
        counts['documents']+=1;counts['raw_spans']+=len(nodes)
        counts['learned_reached_spans']+=sum(bool(n.get('role_proposals')) for n in nodes)
        counts['complete_source_accounting']+=bool(d.get('accounting',{}).get('complete'))
        counts['nonblank_spans']+=sum(n['kind']!='WHITESPACE' for n in nodes)
        counts['contextual_proposals']+=sum('contextual_proposal' in n for n in nodes)
        fail.update(c['issues'])
        ref=rs.get(o['case_id'],{});frame=ref.get('frame')
        if frame is not None:
            partial=c.get('semantic_ir') or dict(propositions=d.get('partial_claims',[]),candidates=d.get('partial_candidates',[]))
            fields=call('evaluate','ir_fields',inputs[o['case_id']]['envelope']['schema'],frame,dict(semantic_ir=partial))
            for k,v in fields.items():counts['partial_'+k]+=v
        from engine import ROLES
        for b in rs.get(o['case_id'],{}).get('annotations',{}).get('source_scope_certificates',[]):
            a,z=b['body_span'];overlap=[n for n in nodes if n['kind']=='ASSERTION' and max(a,n['content_span']['start'])<min(z,n['content_span']['end'])]
            counts['reference_blocks']+=1;counts['blocks_routed_as_body']+=bool(overlap)
            counts['blocks_interpretation_attempted']+=bool(overlap and any(n.get('interpretation_attempted') for n in overlap))
            counts['blocks_roles_correct_given_reached']+=bool(overlap and all(n['role']==ROLES.get(b['scope']) for n in overlap))
            counts['blocks_all_content_typed']+=bool(overlap and all(n.get('content_status') in ('TYPED','TYPED_NONOPERATIVE') for n in overlap))
    path=root/('ROUTING-SCORED.json' if (root/'ROUTING.json').exists() else 'ROUTING.json')
    write(path,dict(counts=dict(counts),first_failures=dict(fail),conditional_accuracy_requires_reached_support=True,
        role_support='Authored body blocks, not exhaustive token or heading labels; attempted != routed as body',
        partial_typed_fields='Scored against public reference ABI even when later admission fails; not complete world correctness'))
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['v06','learned-first','reference-routing']);p.add_argument('destination');p.add_argument('--inputs',default=str(INPUTS));p.add_argument('--references',default=str(REFERENCES));p.add_argument('--limit',type=int);p.add_argument('--retain',action='store_true');a=p.parse_args()
    infer(Path(a.inputs),a.destination,a.mode,Path(a.references) if a.references else None,a.limit,a.retain)
