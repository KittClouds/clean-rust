"""Small oracle graph/action interface diagnostic using unchanged public mechanics."""
import argparse,copy
from common import *
from semantic import graph,claim
from projection import project,obligations,engine_simulation

def run(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    historical=V09/'chief-comparison-v01/INPUTS.jsonl'
    inputs=list(lines(historical))
    schemas={lane:next(r['schema'] for r in inputs if r['schema']['world']['lane']==lane)
             for lane in ('planning','policy_tools')}
    records=[]
    def pair(name,lane,texts,cs,background,goal,changed_slots,expected_change):
        schema=schemas[lane];world=schema['world'];results=[]
        for j,(text,c) in enumerate(zip(texts,cs)):
            row=dict(id=f'{name}:{j}',text=text,entities=schema['entities'],operational_context=dict(
                schema=schema,background_observation=background,public_goal=goal,
                offered_actions=[a['id'] for a in world['actions']]))
            g=graph(row,[c]);write(root/f'{name}-{j}-INPUT.json',row);write(root/f'{name}-{j}-GRAPH.json',g)
            obligation=obligations(row,g)
            engine=engine_simulation(row,g,f'{destination}/{name}-{j}-engine')
            assert engine['status']=='ENGINE_SIMULATION',engine
            results.append(dict(projection=project(row,g),obligations=obligation,engine=engine))
        observed=results[0]['obligations']['candidates']!=results[1]['obligations']['candidates']
        assert observed==expected_change,(name,observed,expected_change)
        records.append(dict(name=name,lane=lane,oracle_graph_only=True,
            expected_obligation_change=expected_change,observed_obligation_change=observed,
            changed_slots=changed_slots,results=results))
    policy=schemas['policy_tools'];agent=policy['primary_agent']
    name=next(e['name'] for e in policy['entities'] if e['id']==agent)
    ps=policy['world']['slots'];pidx={s:i for i,s in enumerate(ps)}
    background={str(pidx[s]):v for s,v in dict(authenticated=1,eligible=1,refunded=0,verified=1).items()}
    goal=[[pidx['refunded'],'eq',1]]
    for label,attrs in [('unknown-positive',dict(polarity='UNSPECIFIED',knowledge='EXPLICIT_UNKNOWN')),
                        ('negative-unknown',dict(polarity='NEGATIVE')),
                        ('report-current',dict(scope='REPORTED')),
                        ('goal-state',dict(speech='GOAL'))]:
        first=f'{name}: consent diagnostic {label}.'
        second=f'{name} has explicitly consented.'
        secondattrs=dict(polarity='UNSPECIFIED',knowledge='EXPLICIT_UNKNOWN') if label=='negative-unknown' else {}
        pair(label,'policy_tools',[first,second],[claim('CONSENT',dict(agent=agent),[0,len(first)],**attrs),
             claim('CONSENT',dict(agent=agent),[0,len(second)],**secondattrs)],background,goal,[pidx['consent']],True)
    # An eligibility intervention is irrelevant to a supplied WAIT-only obligation
    # slice, but NOT to the bank's REFUND preconditions. We therefore do not invent
    # an 'irrelevant eligibility' comparison across all offered actions.
    planning=schemas['planning'];pa=planning['primary_agent'];second_actor=next(e['id'] for e in planning['entities'] if e['type']=='agent' and e['id']!=pa)
    key=next(e['id'] for e in planning['entities'] if e['type']=='key')
    slots=planning['world']['slots'];idx={s:i for i,s in enumerate(slots)}
    bg={str(idx[s]):v for s,v in dict(location=0,door_open=0,parcel_held=0,delivered=0,permit=1).items()}
    pgoal=[[idx['delivered'],'eq',1]]
    first='The first actor owns the registered key.';second='The first actor does not own the registered key.'
    pair('ownership-invariance','planning',[first,second],[claim('OWNS',dict(agent=pa,object=key),[0,len(first)]),
        claim('OWNS',dict(agent=pa,object=key),[0,len(second)],polarity='NEGATIVE')],bg,pgoal,[],False)
    first='The first actor holds the registered key.';second='The second actor holds the registered key.'
    pair('actor-reversal','planning',[first,second],[claim('HOLDS',dict(agent=pa,object=key),[0,len(first)]),
        claim('HOLDS',dict(agent=second_actor,object=key),[0,len(second)])],bg,pgoal,[idx['key']],True)
    first='The first actor is eligible.';second='The first actor is not eligible.'
    pair('irrelevant-relation','planning',[first,second],[claim('ELIGIBLE',dict(agent=pa),[0,len(first)]),
        claim('ELIGIBLE',dict(agent=pa),[0,len(second)],polarity='NEGATIVE')],bg,pgoal,[],False)
    jsonl(root/'PAIR-RECORDS.jsonl',records)
    write(root/'RECEIPT.json',dict(status='PASS',pairs=len(records),engine_calls=2*len(records),
        public_contract_source=str(historical),source_sha256=sha(historical),engine_sha256=sha(ENGINE),
        oracle_graph_interface_only=True,language_fidelity_claim=False,
        some_texts_are_diagnostic_labels_not_natural_language_targets=True,
        actual_BANK_mechanics_unchanged=True,hidden_truth_access=False,execution_authorized=False))
    print('BANK_ORACLE_COUPLING_PASS',len(records),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');run(p.parse_args().destination)
