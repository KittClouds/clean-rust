"""Small explicitly authored feasibility fixtures, not a fresh evaluation corpus.

These targets are Frizz-authored and inspectable. They are not independently
adjudicated, do not reuse historical owner certificates, and have no action labels.
"""
from semantic import claim,graph

ANCHORS=[
    ('Nia granted consent.','CONSENT','p9',None,{}),
    ('Devon agreed to the operation.','CONSENT','p3',None,{}),
    ('Nia did not consent.','CONSENT','p9',None,dict(polarity='NEGATIVE')),
    ('Whether Devon consented is unknown.','CONSENT','p3',None,dict(polarity='UNSPECIFIED',knowledge='EXPLICIT_UNKNOWN')),
    ('Nia is authenticated.','AUTHENTICATED','p9',None,{}),
    ('Devon has not authenticated.','AUTHENTICATED','p3',None,dict(polarity='NEGATIVE')),
    ('The identity of Nia is verified.','IDENTITY_VERIFIED','p9',None,{}),
    ('Devon remains eligible.','ELIGIBLE','p3',None,{}),
    ('Nia is not eligible.','ELIGIBLE','p9',None,dict(polarity='NEGATIVE')),
    ('The refund for Devon is completed.','REFUND_COMPLETED','p3',None,{}),
    ('Nia owns the key.','OWNS','p9','k8',{}),
    ('Devon holds the key.','HOLDS','p3','k8',{}),
    ('Devon owns the key.','OWNS','p3','k8',{}),
    ('Nia holds the key.','HOLDS','p9','k8',{}),
    ('Nia trusts Devon.','TRUSTS','p9','p3',{}),
    ('Devon trusts Nia.','TRUSTS','p3','p9',{}),
    ('It is reported that Nia consented.','CONSENT','p9',None,dict(scope='REPORTED')),
    ('The goal is for Devon to hold the key.','HOLDS','p3','k8',dict(speech='GOAL')),
    ('Nia once held the key.','HOLDS','p9','k8',dict(time='PAST',scope='HISTORICAL')),
    ('Nia might consent.','CONSENT','p9',None,dict(modality='POSSIBLE')),
    ('Devon will consent tomorrow.','CONSENT','p3',None,dict(time='FUTURE')),
    ('Consent for Nia is not stated in this record.','CONSENT','p9',None,dict(polarity='UNSPECIFIED',knowledge='NOT_STATED')),
    ('The parcel is delivered.','DELIVERED',None,'o2',{}),
    ('The door is open.','OPEN',None,'d4',{}),
]

def population():
    rows=[];refs=[]
    entities=[dict(id='p9',name='Nia',type='agent'),dict(id='p3',name='Devon',type='agent'),
        dict(id='k8',name='the key',type='key'),dict(id='o2',name='the parcel',type='parcel'),
        dict(id='d4',name='the door',type='door')]
    for i,(text,relation,agent,obj,attrs) in enumerate(ANCHORS):
        es=list(entities)
        if i%2:es.reverse()
        row=dict(id=f'feasibility:{i}',text=text,entities=es)
        args={}
        if agent is not None:args['agent']=agent
        if obj is not None:args['recipient' if relation=='TRUSTS' else 'object']=obj
        c=claim(relation,args,[0,len(text)],**attrs)
        rows.append(row);refs.append(graph(row,[c]))
    # Two compositions cover more than a global one-label classifier can emit.
    for indices in ((0,11),(2,6)):
        text=' '.join(rows[i]['text'] for i in indices)
        row=dict(id=f'feasibility:{len(rows)}',text=text,entities=list(reversed(entities)))
        cs=[];base=0
        for i in indices:
            c=dict(refs[i]['claims'][0]);c.pop('id');c.pop('source_id')
            c['evidence_intervals']=[[base,base+len(rows[i]['text'])]];cs.append(c)
            base+=len(rows[i]['text'])+1
        rows.append(row);refs.append(graph(row,cs))
    return rows,refs
