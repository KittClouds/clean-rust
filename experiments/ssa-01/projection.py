"""Deterministic semantic-to-operation adapter, never a language or ACT certificate."""
import subprocess
from common import ENGINE,PACKAGE,sha,write,read
from semantic import validate_graph

SLOTS={'consent':'CONSENT','authenticated':'AUTHENTICATED','verified':'IDENTITY_VERIFIED',
    'eligible':'ELIGIBLE','refunded':'REFUND_COMPLETED','key':'HOLDS','parcel_held':'HOLDS',
    'location':'AT','door_open':'OPEN','delivered':'DELIVERED','permit':'PERMITTED'}

def project(row,g):
    validate_graph(row,g)
    context=row.get('operational_context')
    if context is None:return dict(status='NO_OPERATIONAL_CONTEXT',claims=[],observation={},goals=[],conflicts=[],execution_authorized=False)
    schema=context['schema'];world=schema['world'];primary=schema['primary_agent']
    entities={e['id']:e for e in row['entities']};observation={};goals=[];mapped=[];conflicts=[];exclusions={}
    # Declared background is public observation, not construction truth or an oracle graph.
    for k,v in context.get('background_observation',{}).items():
        i=int(k)
        if not 0<=i<len(world['slots']) or type(v) is not int or v not in world['domains'][i]:raise ValueError('INVALID_PUBLIC_BACKGROUND')
        observation[str(i)]=v
    for c in g['claims']:
        rec=dict(claim_id=c['id'],status='NOT_PROJECTABLE',reason='NO_OPERATIONAL_RELATION',assignment=None)
        a=c['arguments'];relation=c['relation'];slot=None;value=None
        if relation in ('CONSENT','AUTHENTICATED','IDENTITY_VERIFIED','ELIGIBLE','REFUND_COMPLETED'):
            slot=next((s for s,r in SLOTS.items() if r==relation),None)
        elif relation=='HOLDS':
            obj=entities[a['object']];slot='key' if obj['type']=='key' else 'parcel_held' if obj['type']=='parcel' else None
        elif relation=='AT':slot='location'
        elif relation=='OPEN' and entities[a['object']]['type']=='door':slot='door_open'
        elif relation=='DELIVERED' and entities[a['object']]['type']=='parcel':slot='delivered'
        elif relation=='PERMITTED' and c['value']=='movement':slot='permit'
        if c['scope']!='CURRENT':rec['reason']='NONCURRENT_SOURCE_OR_TIME'
        elif c['speech']=='STATE' and c['time']!='PRESENT':rec['reason']='NONCURRENT_SOURCE_OR_TIME'
        elif c['speech']=='GOAL' and (c['time'] not in ('PRESENT','FUTURE') or c['modality'] not in ('DESIRED','REQUIRED')):rec['reason']='UNRESOLVED_GOAL_TIME_OR_MODALITY'
        elif c['modality']!='ACTUAL' and c['speech']=='STATE':rec['reason']='NONACTUAL_MODALITY'
        elif slot is None or slot not in world['slots']:pass
        elif 'object' in a and not object_matches(schema,row,slot,a['object']):rec['reason']='OBJECT_NOT_BOUND_TO_OPERATIONAL_SLOT'
        elif a.get('agent',primary)!=primary:rec['reason']='SECOND_ACTOR_NOT_PRIMARY_SLOT'
        else:
            i=world['slots'].index(slot)
            rec['slot']=i
            if c['knowledge']!='KNOWN':rec.update(status='UNRESOLVED',reason=c['knowledge'])
            elif relation=='AT':
                match=[int(k) for k,e in schema['locations'].items() if e==a['location']]
                if len(match)!=1:rec['reason']='LOCATION_NOT_OPERATIONALLY_REGISTERED'
                elif c['polarity']=='NEGATIVE':
                    if c['speech']=='GOAL':
                        goals.append([i,'ne',match[0]]);rec.update(status='PROJECTABLE',reason='SUPPORTED_NEGATIVE_LOCATION_GOAL',constraint=[i,'ne',match[0]])
                    else:
                        exclusions.setdefault(str(i),set()).add(match[0]);rec.update(status='UNRESOLVED',reason='EXCLUDED_LOCATION_NOT_SINGLETON_OBSERVATION',constraint=[i,'ne',match[0]])
                elif c['polarity']=='POSITIVE':value=match[0]
                else:rec.update(status='UNRESOLVED',reason='UNSPECIFIED_POLARITY')
            elif c['polarity'] in ('POSITIVE','NEGATIVE'):value=int(c['polarity']=='POSITIVE')
            else:rec.update(status='UNRESOLVED',reason='UNSPECIFIED_POLARITY')
            if value is not None:
                if value not in world['domains'][i]:rec['reason']='VALUE_OUTSIDE_DOMAIN'
                else:
                    rec.update(status='PROJECTABLE',reason='SUPPORTED_SEMANTIC_MAPPING',assignment=[i,value])
                    if c['speech']=='GOAL':goals.append([i,'eq',value])
                    else:
                        if str(i) in observation and observation[str(i)]!=value:conflicts.append(dict(slot=i,previous=observation[str(i)],proposed=value,claim_id=c['id']))
                        observation[str(i)]=value
        mapped.append(rec)
    for k,values in exclusions.items():
        if k in observation and observation[k] in values:conflicts.append(dict(slot=int(k),observed=observation[k],excluded=sorted(values)))
    return dict(status='CONFLICTED' if conflicts else 'PROJECTED_PROPOSAL',claims=mapped,
        observation=observation if not conflicts else None,goals=goals,conflicts=conflicts,
        exclusions={k:sorted(v) for k,v in exclusions.items()},
        unprojected_semantic_claims=[r['claim_id'] for r in mapped if r['status']!='PROJECTABLE'],
        meaning_fidelity_not_certified=True,execution_authorized=False)

def obligations(row,g):
    p=project(row,g);context=row.get('operational_context');records=[]
    if context is None or p['observation'] is None:return dict(projection=p,candidates=[],status='NO_JUSTIFIED_OPERATIONAL_STATE',execution_authorized=False)
    world=context['schema']['world'];observation=p['observation']
    def clause(c):
        i,op,value=c
        allowed=[observation[str(i)]] if str(i) in observation else [v for v in world['domains'][i] if v not in p['exclusions'].get(str(i),[])]
        if not allowed:return 'CONFLICTED'
        answers=[v==value if op=='eq' else v!=value for v in allowed]
        return 'SATISFIED' if all(answers) else 'VIOLATED' if not any(answers) else 'UNRESOLVED'
    def aggregate(states):return 'CONFLICTED' if 'CONFLICTED' in states else 'VIOLATED' if 'VIOLATED' in states else 'UNRESOLVED' if 'UNRESOLVED' in states else 'SATISFIED'
    for a in world['actions']:
        physical=[dict(clause=c,status=clause(c)) for c in a['preconditions']]
        permission=[dict(clause=c,status=clause(c)) for c in a['permission']]
        records.append(dict(id=a['id'],physical=aggregate([c['status'] for c in physical]),
            permission=aggregate([c['status'] for c in permission]),physical_clauses=physical,permission_clauses=permission))
    return dict(projection=p,candidates=records,status='OBLIGATION_SIMULATION_NOT_EXECUTION',execution_authorized=False)

def engine_simulation(row,g,destination):
    """Exact engine gets acquired public slots only; never consult target or hidden truth."""
    p=project(row,g);context=row['operational_context'];world=context['schema']['world']
    if g['acquisition_status']!='COMPLETE':return dict(status='WITHHELD_INCOMPLETE_ACQUISITION',execution_authorized=False)
    if p['observation'] is None or p['exclusions']:return dict(status='WITHHELD_UNREPRESENTABLE_STATE',execution_authorized=False)
    if len(world['slots'])-len(p['observation'])>1:return dict(status='WITHHELD_MULTI_UNKNOWN_OUTSIDE_ASK_ABI',execution_authorized=False)
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    frame={**world, 'observation':p['observation'],'complete_slots':sorted(p['observation'],key=int),
        'goal':p['goals'] or context.get('public_goal',[]),'offered_actions':context.get('offered_actions',[])}
    inp=root/'FRAME.json';write(inp,frame)
    run=subprocess.run([str(ENGINE),'solve','0',str(inp)],capture_output=True,text=True)
    result=dict(status='ENGINE_SIMULATION' if run.returncode==0 else 'ENGINE_ABI_FAILURE',
        returncode=run.returncode,stdout=run.stdout,stderr=run.stderr,engine_sha256=sha(ENGINE),
        input_sha256=sha(inp),execution_authorized=False,construction_truth_access=False)
    write(root/'RECEIPT.json',result);return result

def object_matches(schema,row,slot,entity):
    """Match declared operational referent, not merely another object of its type."""
    role={'key':'key','door_open':'door','parcel_held':'parcel','delivered':'parcel'}.get(slot)
    if role is None:return True
    declared={c['roles'][role] for c in schema.get('candidates',[]) if role in c.get('roles',{})}
    if not declared:
        declared={e['id'] for e in schema.get('entities',row['entities']) if e['type']==role}
    return declared=={entity}
