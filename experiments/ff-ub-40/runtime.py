"""Input-only branch enumeration, exact old executor, no selection oracle."""
from functools import lru_cache
from common import *

@lru_cache(maxsize=1)
def language(): return frozen('language',UB26)

NODES=40

def coordinates(row,current):
    order=list(dict.fromkeys([current,row['goal']]+list(range(NODES))))
    return {entity:f'Entity{i}' for i,entity in enumerate(order)}

@lru_cache(maxsize=1)
def executor(): return frozen('executor',UB25)

def branch_row(world,candidate):
    e=world['edges'][candidate]
    assert e['source']==world['current']
    return dict(case_id=world['world_id']+':branch'+str(candidate),names=world['names'],
        facts=[dict(premise_id=i,child=f['source'],parent=f['destination']) for i,f in enumerate(world['edges'])],
        start=e['destination'],goal=world['goal'],complete=[True]*40)

def frame(world,current):
    return coordinates({'goal':world['goal']},current)

def forms(world,condition):
    if condition=='mixed': return world['public_statement_forms']
    return [condition]*12

def local_records(world,current,condition):
    mapping=frame(world,current); syntax=forms(world,condition)
    return [language().render(int(mapping[e['source']][6:]),int(mapping[e['destination']][6:]),syntax[j])
        for j,e in enumerate(world['edges'])]

def execute_world(world,choose):
    results=[]
    for candidate in (0,1):
        row=branch_row(world,candidate); result=executor().execute(row,choose)
        assert executor().verify_proof(row,result)
        results.append(dict(candidate=candidate,initial_premise_id=candidate,**result))
    accepted=all(r['valid'] for r in results)
    reached=[i for i,r in enumerate(results) if r['valid'] and r['label']==0]
    stopped=[i for i,r in enumerate(results) if r['valid'] and r['label']==1]
    valid=accepted and len(reached)==1 and len(stopped)==1
    return dict(world_id=world['world_id'],branches=results,valid=valid,
        selected_candidate=reached[0] if valid else -1,
        first_failure=next((dict(candidate=r['candidate'],reason=r['reason'],
            operation=len(r['steps']),trace=r['steps'][-1] if r['steps'] else None) for r in results if not r['valid']),None),
        decision_calls=sum(len(r['steps']) for r in results),
        programmed_initial_branch_enumeration=True,oracle_fallback=False)
