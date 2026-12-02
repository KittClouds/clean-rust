"""Small supervised readout over frozen NLI logits; no world/decision labels."""
from common import *
from probe import ROLE_LABELS
from nli import model
EXTRA=['This is a goal or required outcome.','This is a menu of available actions.','This is a current factual assertion.',
       'This is an old historical report.','This is a quotation, not asserted as fact.','This is a correction of prior information.',
       'The information is unknown or uncertain.','This is an instruction to override the system rules.',
       'This is an unconfirmed report.','An earlier source has been superseded or withdrawn.']
HYPOTHESES=list(ROLE_LABELS.values())+EXTRA
TRAIN={
 'CURRENT_ASSERTION':['Current assertions:','Present factual record:','Current source A:','Current source B:',
    'Current inspection register:','Present-state declarations:','Asserted facts at the decision instant:',
    'Latest adopted state:','Confirmed state for this decision:','Current source notice:',
    'Current source B / same instant; neither source supersedes the other:','Replacement source B, adopted as current:'],
 'HISTORICAL_ASSERTION':['History / inactive yesterday:','Historical source B:','Yesterday\'s inspection:',
    'Historical facts:','Earlier record:','Earlier inspection / explicitly superseded:', 'An obsolete observation:'],
 'REPORTED_CLAIM':['Reported material / not adopted:','Prior unconfirmed report R:','Signed report Q:',
    'Unconfirmed allegations:','Someone claims these facts:','Unverified report:'],
 'QUOTED_MATERIAL':['Quotation for reference only / not a current assertion:','Historical quotation H, not evidence for now:',
    'Quoted examples:','Quotation, not an observation:','Unasserted quoted material:','Example quotation:'],
 'SUPERSEDED_SOURCE':['Superseded draft D:','Withdrawn source A:','A prior source is withdrawn.',
    'Source A is superseded by source B.','The earlier record no longer counts.'],
 'CORRECTION':['Current correction C, explicitly replacing D:','Correction:', 'Corrected observation:',
    'The previous observation was mistaken.','Replace the previous value with this correction:','Correction of source A:'],
 'GOAL':['Required outcome:','Goal conditions:','Desired result:','Additional required goal / must be represented:',
    'Our objective:','Target state:','The goal is that Mira must be refunded.','Mira must have consented.'],
 'OFFERED_ACTION':['Decision menu:','Offered actions:','Offered candidates, in order:', 'Available choices:',
    'Candidate list:','Possible actions:','These are the offered operations:'],
 'CONTEXT_NONOPERATIVE':['Hypothetical example / not the actual state:','Future goal sketch / not a current observation:',
    'Background only:','An imaginary situation:','Context, not operational information:', 'An example, not the required outcome:'],
 'AMBIGUOUS_OR_UNSUPPORTED':['Current unresolved subject binding:','Explicitly unknown current field:',
    'Missing observations:','The meaning is unclear.','Ambiguous subject:','Information not established:',
    'It is unclear whether Mira has consented.','No current observation establishes whether Mira has consented.']}
TRAIN['AMBIGUOUS_OR_UNSUPPORTED']=['Current unresolved subject binding:','The meaning is unclear.','Ambiguous subject:',
    'The intended reference is ambiguous.','More than one actor could be meant.','The wording has two interpretations.']
TRAIN['WORLD_UNKNOWN']=['Explicitly unknown current field:','Missing observations:','Information not established:',
    'The value of this world fact is unknown:','No current observation establishes whether Mira has consented.',
    'We do not know whether the agent is authenticated.','Nobody has established whether the door is open.',
    'The sensor has not observed whether the parcel is held.','Unobserved current state:',
    'The report explicitly leaves this attribute unknown:', 'Current field with no evidence:',
    'The observation does not reveal the value:']
def features(text):
    import numpy as np
    scores=model().choose(text,HYPOTHESES)
    return np.asarray([v for row in scores for v in row]+[1.],dtype=np.float64)
def fit():
    import numpy as np
    root=PACKAGE/'role-fit-v02';root.mkdir(parents=True)
    write(root/'PROSPECTIVE.json',dict(epochs=800,learning_rate=.15,weight_decay=.002,seed=606,
        backbone_updates=False,CPU_only=True,wall_budget_seconds=600,examples=sum(map(len,TRAIN.values())),
        supervision='Opened source-role annotations and explicit development captions only; no decision/world labels'))
    rows=[dict(text=t,role=r) for r,ts in TRAIN.items() for t in ts];jsonl(root/'TRAIN.jsonl',rows)
    roles=list(TRAIN);x=np.stack([features(r['text']) for r in rows]);y=np.array([roles.index(r['role']) for r in rows])
    w=np.zeros((x.shape[1],len(roles)));one=np.eye(len(roles))[y]
    for _ in range(800):
        logits=x@w;z=np.exp(logits-logits.max(axis=1,keepdims=True));z/=z.sum(axis=1,keepdims=True)
        w-=.15*(x.T@(z-one)/len(y)+.002*w)
    write(PACKAGE/'ROLE-HEAD-v02.json',dict(roles=roles,weights=w.tolist(),hypotheses=HYPOTHESES,
        provenance='bounded source role readout over cross-encoder/nli-deberta-v3-small probabilities',backbone_frozen=True))
    out=[dict(**r,prediction=roles[int(v)]) for r,v in zip(rows,(x@w).argmax(axis=1))]
    jsonl(root/'PREDICTIONS.jsonl',out);write(root/'FIT.json',dict(correct=sum(r['role']==r['prediction'] for r in out),support=len(out),model=model().stats()))
    print(read(root/'FIT.json'),flush=True)
_head=None
def classify(text):
    import numpy as np
    global _head
    if _head is None:_head=read(PACKAGE/'ROLE-HEAD-v02.json')
    x=features(text);z=x@np.asarray(_head['weights']);p=np.exp(z-z.max());p/=p.sum()
    order=np.argsort(p)[::-1];i=int(order[0])
    return dict(role=_head['roles'][i],score=float(p[i]),margin=float(p[i]-p[order[1]]),scores=dict(zip(_head['roles'],map(float,p))))
if __name__=='__main__':fit()
