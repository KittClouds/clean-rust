"""Reference ABI role/literal audit, independent of parser rule matching."""
from collections import Counter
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
    return counts
