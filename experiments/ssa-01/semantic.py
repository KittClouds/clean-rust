"""Semantic graph v0.1: language meanings independent of operational slots."""
from common import digest
from constituents import build as build_constituents,validate as validate_constituents

VERSION='SSA_SEMANTIC_GRAPH_0_1'
RELATIONS={
    'CONSENT':('agent',),'IDENTITY_VERIFIED':('agent',),'AUTHENTICATED':('agent',),
    'ELIGIBLE':('agent',),'REFUND_COMPLETED':('agent',),'HOLDS':('agent','object'),
    'OWNS':('agent','object'),'AT':('agent','location'),'OPEN':('object',),
    'DELIVERED':('object',),'PERMITTED':('agent',),'REQUESTED':('agent',),
    'TRANSFERRED':('agent','object','recipient'),'TRUSTS':('agent','recipient'),
}
POLARITIES=('POSITIVE','NEGATIVE','UNSPECIFIED')
KNOWLEDGE=('KNOWN','EXPLICIT_UNKNOWN','NOT_STATED')
SCOPES=('CURRENT','REPORTED','QUOTED','HISTORICAL','HYPOTHETICAL')
TIMES=('PRESENT','PAST','FUTURE','UNSPECIFIED')
SPEECH=('STATE','GOAL')
MODALITIES=('ACTUAL','DESIRED','POSSIBLE','REQUIRED','UNSPECIFIED')
ROLES=('agent','object','location','recipient')
CLAIM_FIELDS={'id','relation','arguments','polarity','knowledge','scope','time','speech',
    'value','source_id','evidence_intervals','modality'}

class InvalidGraph(ValueError):pass
def require(condition,reason):
    if not condition:raise InvalidGraph(reason)

def input_view(row):
    """No mechanics, primary actor, candidate names, family/target IDs enter model text."""
    return dict(text=row['text'],entities=row['entities'])

def validate_input(row):
    require(set(row)<= {'id','text','entities','source_span','source_status','operational_context','completeness','family','kind'},'INPUT_EXTRA_FIELDS')
    require(all(k in row for k in ('id','text','entities')),'INPUT_MISSING_FIELDS')
    require(isinstance(row['id'],str) and row['id'],'INVALID_INPUT_ID')
    require(isinstance(row['text'],str) and len(row['text'])>0,'EMPTY_TEXT')
    require(isinstance(row['entities'],list) and 0<len(row['entities'])<=64,'ENTITY_REGISTRY_CAP')
    require(isinstance(row.get('completeness',{}),dict),'PUBLIC_COMPLETENESS_TYPE')
    require(row.get('source_status','SOURCE_SELECTED')=='SOURCE_SELECTED','GOLD_SCOPE_NOT_PUBLIC_INPUT')
    ids=set()
    for e in row['entities']:
        require(set(e)<={'id','type','name','aliases'},'ENTITY_EXTRA_FIELDS')
        require(all(isinstance(e.get(k),str) and e[k] for k in ('id','type','name')),'INVALID_ENTITY')
        require(e['id'] not in ids,'DUPLICATE_ENTITY');ids.add(e['id'])
        require(e['type'] in ('agent','object','key','parcel','door','location'),'INVALID_ENTITY_TYPE')
        require(all(isinstance(x,str) and x for x in e.get('aliases',[])),'INVALID_ALIAS')
    if 'source_span' in row:
        require(isinstance(row['source_span'],list) and len(row['source_span'])==2,'SOURCE_SPAN_FIELDS')
        a,z=row['source_span'];require(type(a) is int and type(z) is int and a>=0 and z-a==len(row['text']),'SOURCE_EXTENT')
    return row

def meaning(claim):
    return digest({k:claim[k] for k in ('relation','arguments','polarity','knowledge','scope','time','speech','modality','value')})

def graph(row,claims,unresolved=None):
    validate_input(row)
    sources=[];nodes=[];edges=[];copied=[]
    base=row.get('source_span',[0,len(row['text'])])[0]
    normalized=[];bymeaning={}
    for c in claims:
        key=meaning(c)
        if key in bymeaning:
            old=bymeaning[key]
            old['evidence_intervals']=sorted({tuple(x) for x in old['evidence_intervals']+c['evidence_intervals']})
            old['evidence_intervals']=[list(x) for x in old['evidence_intervals']]
        else:
            c={**c,'evidence_intervals':[list(x) for x in c['evidence_intervals']]}
            normalized.append(c);bymeaning[key]=c
    for i,c in enumerate(normalized):
        c={**c,'id':f'claim:{i}','source_id':f'source:{i}'}
        copied.append(c);sources.append(dict(id=c['source_id'],origin='SOURCE_TEXT',scope=c['scope']))
        edges.append(dict(from_id=c['source_id'],to_id=c['id'],type='REPORTS' if c['scope']=='REPORTED' else 'QUOTES' if c['scope']=='QUOTED' else 'EXPRESSES'))
        for role,entity in c['arguments'].items():edges.append(dict(from_id=c['id'],to_id=entity,type=role.upper()))
        if c['speech']=='GOAL':
            goal=f'goal:{i}';nodes.append(dict(id=goal,type='GOAL'));edges.append(dict(from_id=goal,to_id=c['id'],type='REQUIRES'))
        for j,(a,z) in enumerate(c['evidence_intervals']):
            evidence=f'span:{i}:{j}'
            nodes.append(dict(id=evidence,type='EVIDENCE',span=[a,z],quote=row['text'][a-base:z-base],
                support_kind='TEXT_EXPRESSES_PROPOSED_MEANING_NOT_WORLD_CERTIFICATE'))
            edges.append(dict(from_id=evidence,to_id=c['id'],type='TEXT_SUPPORTS'))
    out=dict(version=VERSION,input_id=row['id'],interpretation='MODEL_OR_REFERENCE_PROPOSAL',
        entities=row['entities'],claims=copied,sources=sources,auxiliary_nodes=nodes,edges=edges,
        authority=dict(world_truth_certified=False,execution_authorized=False),
        completeness=row.get('completeness',{}))
    try:out['constituents']=build_constituents(row,copied,unresolved)
    except ValueError as e:raise InvalidGraph(str(e)) from e
    out['acquisition_status']='UNRESOLVED' if any(r['status']=='UNRESOLVED' for r in out['constituents']) else 'COMPLETE'
    validate_graph(row,out);return out

def validate_graph(row,g):
    validate_input(row);require(g.get('version')==VERSION,'VERSION')
    require(set(g)=={'version','input_id','interpretation','entities','claims','sources','auxiliary_nodes','edges','authority','completeness','constituents','acquisition_status'},'GRAPH_FIELDS')
    require(g['interpretation']=='MODEL_OR_REFERENCE_PROPOSAL','INTERPRETATION_AUTHORITY')
    require(g['completeness']==row.get('completeness',{}),'ALTERED_PUBLIC_COMPLETENESS')
    require(g.get('input_id')==row['id'],'INPUT_ID')
    require(g['entities']==row['entities'],'INVENTED_ENTITY')
    require(g['authority']==dict(world_truth_certified=False,execution_authorized=False),'AUTHORITY')
    ids={e['id']:e for e in row['entities']};allids=set(ids)
    require(len(g['claims'])<=16,'CLAIM_CAP')
    base,end=row.get('source_span',[0,len(row['text'])])
    for group in (g['claims'],g['sources'],g['auxiliary_nodes']):
        for n in group:require(n['id'] not in allids,'DUPLICATE_NODE');allids.add(n['id'])
    sources={s['id']:s for s in g['sources']}
    for s in g['sources']:require(set(s)=={'id','origin','scope'},'SOURCE_FIELDS')
    for c in g['claims']:
        require(set(c)==CLAIM_FIELDS,'CLAIM_FIELDS');require(c['relation'] in RELATIONS,'RELATION')
        require(set(c['arguments'])==set(RELATIONS[c['relation']]),'ROLE_CONTRACT')
        for role,entity in c['arguments'].items():
            require(entity in ids,'UNREGISTERED_ARGUMENT')
            t=ids[entity]['type'];require(t=='agent' if role in ('agent','recipient') else t=='location' if role=='location' else t in ('object','key','parcel','door'),'ARGUMENT_TYPE')
        if c['relation'] in ('OPEN','DELIVERED'):
            require(ids[c['arguments']['object']]['type']==('door' if c['relation']=='OPEN' else 'parcel'),'RELATION_OBJECT_TYPE')
        require(c['polarity'] in POLARITIES and c['knowledge'] in KNOWLEDGE,'KNOWLEDGE_OR_POLARITY')
        require(c['knowledge']!='KNOWN' or c['polarity'] in ('POSITIVE','NEGATIVE'),'KNOWN_REQUIRES_TRUTH_POLARITY')
        require(c['scope'] in SCOPES and c['time'] in TIMES and c['speech'] in SPEECH,'SCOPE_TIME_SPEECH')
        require(c['modality'] in MODALITIES,'MODALITY')
        require(c['source_id'] in sources and sources[c['source_id']]['scope']==c['scope'],'SOURCE_SCOPE')
        require(c['value'] is None or type(c['value']) in (int,str,bool),'LITERAL')
        require(c['value'] in ('movement','refund') if c['relation'] in ('PERMITTED','REQUESTED') else c['value'] is None,'RELATION_PAYLOAD')
        if c['knowledge']!='KNOWN':
            require(c['polarity']=='UNSPECIFIED','UNKNOWN_IS_NOT_FALSE')
            # The request/permission TOPIC is known even when its truth is not.
            # It is a semantic payload, never the proposition's truth value.
            require(c['value'] in ('movement','refund') if c['relation'] in ('PERMITTED','REQUESTED') else c['value'] is None,'UNKNOWN_PAYLOAD')
        require(c['evidence_intervals'] and len(c['evidence_intervals'])<=8,'NO_EVIDENCE')
        for a,z in c['evidence_intervals']:require(type(a) is int and type(z) is int and base<=a<z<=end,'EVIDENCE_EXTENT')
    expected_edges=[];expected_aux=[]
    for i,c in enumerate(g['claims']):
        expected_edges.append(dict(from_id=c['source_id'],to_id=c['id'],type='REPORTS' if c['scope']=='REPORTED' else 'QUOTES' if c['scope']=='QUOTED' else 'EXPRESSES'))
        for role,entity in c['arguments'].items():expected_edges.append(dict(from_id=c['id'],to_id=entity,type=role.upper()))
        if c['speech']=='GOAL':
            goal=f'goal:{i}';expected_aux.append(dict(id=goal,type='GOAL'));expected_edges.append(dict(from_id=goal,to_id=c['id'],type='REQUIRES'))
        for j,(a,z) in enumerate(c['evidence_intervals']):
            evidence=f'span:{i}:{j}'
            expected_aux.append(dict(id=evidence,type='EVIDENCE',span=[a,z],quote=row['text'][a-base:z-base],
                support_kind='TEXT_EXPRESSES_PROPOSED_MEANING_NOT_WORLD_CERTIFICATE'))
            expected_edges.append(dict(from_id=evidence,to_id=c['id'],type='TEXT_SUPPORTS'))
    require(g['auxiliary_nodes']==expected_aux,'EVIDENCE_OR_GOAL_TOPOLOGY')
    require(len(g['edges'])==len(expected_edges) and sorted(map(digest,g['edges']))==sorted(map(digest,expected_edges)),'EDGE_TOPOLOGY')
    require(len(g['sources'])==len(g['claims']) and all(s['origin']=='SOURCE_TEXT' for s in g['sources']),'SOURCE_TOPOLOGY')
    # A confidence value, a source quotation, or schema validity never grants truth.
    require(not any(e['type'] in ('CERTIFIES','EXECUTES') for e in g['edges']),'AUTHORITY_EDGE')
    validate_constituents(row,g['claims'],g['constituents'],require)
    require(g['acquisition_status']==('UNRESOLVED' if any(r['status']=='UNRESOLVED' for r in g['constituents']) else 'COMPLETE'),'ACQUISITION_STATUS')
    return g

def evidence_states(g):
    """Proposed-current consistency only, not trusted-world evidence aggregation."""
    states={}
    for c in g['claims']:
        if c['scope']!='CURRENT' or c['speech']!='STATE' or c['knowledge']!='KNOWN' or c['modality']!='ACTUAL' or c['polarity'] not in ('POSITIVE','NEGATIVE'):continue
        key=digest(dict(relation=c['relation'],arguments=c['arguments'],value=c['value'],scope=c['scope'],time=c['time']))
        flags=states.setdefault(key,set());flags.add(c['polarity'])
    return {k:'CONFLICTED' if {'POSITIVE','NEGATIVE'}<=v else 'SUPPORTED' if 'POSITIVE' in v else 'REFUTED' for k,v in states.items()}

def claim(relation,arguments,span,polarity='POSITIVE',knowledge='KNOWN',scope='CURRENT',
          time='PRESENT',speech='STATE',value=None,modality=None):
    return dict(relation=relation,arguments=arguments,polarity=polarity,knowledge=knowledge,
        scope=scope,time=time,speech=speech,value=value,modality=modality or ('DESIRED' if speech=='GOAL' else 'ACTUAL'),evidence_intervals=[list(span)])
