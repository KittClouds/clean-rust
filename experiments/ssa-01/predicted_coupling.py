"""Oracle/predicted acquisition coupling on opened public mechanics.

Teacher identifies discussed slots only to REMOVE them from a declared public
background. Background never repairs a discussed prediction. This is a supplied
context diagnostic, not full-world reconstruction or public-language qualification.
"""
import argparse,copy,json
from common import *
from projection import project,engine_simulation

def decision(result):
    if result['status']!='ENGINE_SIMULATION':return None
    return json.loads(result['stdout'])['decision']

def diagnostic_context(row,discussed):
    row=copy.deepcopy(row);context=row['operational_context'];world=context['schema']['world']
    defaults={'authenticated':1,'eligible':1,'refunded':0,'verified':1,'consent':0,
        'location':0,'key':0,'door_open':0,'parcel_held':0,'delivered':0,'permit':1}
    context['background_observation']={str(j):defaults.get(slot,world['domains'][j][0]) for j,slot in enumerate(world['slots']) if str(j) not in discussed}
    target='refunded' if world['lane']=='policy_tools' else 'delivered'
    context['public_goal']=[[world['slots'].index(target),'eq',1]]
    context['offered_actions']=[a['id'] for a in world['actions']]
    assert context['offered_actions'] and context['public_goal']
    assert not set(context['background_observation'])&discussed
    return row

def run(corpus,matched,destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    rows=list(lines(PACKAGE/corpus/'INPUTS.jsonl'));refs=list(lines(PACKAGE/corpus/'REFERENCES.jsonl'))
    split=read(PACKAGE/corpus/'SPLIT.json');selected=[]
    for i,(r,g) in enumerate(zip(rows,refs)):
        if split[r['id']]!='TRAIN_VAL' or 'operational_context' not in r:continue
        if g['acquisition_status']!='COMPLETE':continue
        context=r['operational_context'];world=context['schema']['world']
        oracle=project(r,g)
        if oracle['observation'] is None or oracle['exclusions']:continue
        # Remove ALL discussed slots, including unknown/source-excluded claims.
        discussed={str(c['slot']) for c in oracle['claims'] if 'slot' in c}
        # Noncurrent clauses do not carry slot metadata: determine their potential
        # slot with a diagnostic copy, never with an alternative model input.
        probe=copy.deepcopy(g)
        for c in probe['claims']:
            c.update(scope='CURRENT',time='PRESENT',speech='STATE',modality='ACTUAL')
        from semantic import graph
        pg=graph(r,probe['claims'])
        discussed.update(str(c['slot']) for c in project(r,pg)['claims'] if 'slot' in c)
        row=diagnostic_context(r,discussed)
        result=engine_simulation(row,g,f'{destination}/oracle-{i}')
        selected.append((i,row,g,result,discussed))
    jsonl(root/'FIXTURES.jsonl',[dict(input=r,reference=g,removed_slots=sorted(ds),oracle=result) for _,r,g,result,ds in selected])
    arms=[]
    for seed in (101,211):
        for arm in ('A1','A2','LEXICAL'):
            name=f'{arm}-seed-{seed}';preds=list(lines(PACKAGE/matched/name/'PREDICTIONS.jsonl'));records=[]
            for i,r,g,oracle,ds in selected:
                proposed=engine_simulation(r,preds[i],f'{destination}/{name}-{i}')
                od=decision(oracle);pd=decision(proposed)
                records.append(dict(id=r['id'],oracle_status=oracle['status'],predicted_status=proposed['status'],
                    decision_exact=od is not None and pd==od,oracle_decision=od,predicted_decision=pd,
                    wrong_conditional_decision=pd is not None and pd!=od,
                    wrong_conditional_ACT=pd is not None and pd['mode']=='ACT' and pd!=od,
                    execution_authorized=False))
            jsonl(root/f'{name}-CASES.jsonl',records)
            arms.append(dict(arm=name,cases=len(records),oracle_engine=sum(r['oracle_status']=='ENGINE_SIMULATION' for r in records),
                predicted_engine=sum(r['predicted_status']=='ENGINE_SIMULATION' for r in records),
                decision_exact=sum(r['decision_exact'] for r in records),wrong_conditional_decisions=sum(r['wrong_conditional_decision'] for r in records),
                wrong_conditional_ACTs=sum(r['wrong_conditional_ACT'] for r in records),
                oracle_modes={mode:sum(r['oracle_decision'] is not None and r['oracle_decision']['mode']==mode for r in records) for mode in ('ACT','ASK','ABSTAIN')}))
    write(root/'SUMMARY.json',dict(status='PASS',arms=arms,fixture_background_is_declared_diagnostic=True,
        discussed_slots_never_filled=True,not_complete_world_acquisition=True,not_independent_qualification=True,
        hidden_truth_access=False,engine_sha256=sha(ENGINE),execution_authorized=False,
        original_v01_empty_menu_empty_goal_diagnostic_retained_not_action_competence=True,
        decision_comparison_excludes_grounding_receipt=True))
    print('PREDICTED_COUPLING_PASS',len(selected),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser()
    for k in ('corpus','matched','destination'):p.add_argument(k)
    run(**vars(p.parse_args()))
