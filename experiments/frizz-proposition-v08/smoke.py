"""Canonical language integration controls; not unfamiliar-language evidence."""
from common import *
def sentence(s,i,v,goal=False):
    slot=s['world']['slots'][i];by={e['id']:e['name'] for e in s['entities']};a=by[s['primary_agent']]
    def resource(t):return next(e['name'] for e in s['entities'] if e['type']==t)
    if slot=='location':text=f'{a} is in {by[s["locations"][str(v)]]}'
    elif slot=='key':text=f'{a} '+('has ' if v else 'does not have ')+resource('key')
    elif slot=='door_open':text=resource('door')+(' is open' if v else ' is closed')
    elif slot=='parcel_held':text=f'{a} '+('holds ' if v else 'does not hold ')+resource('parcel')
    elif slot=='delivered':text=resource('parcel')+(' has been delivered' if v else ' has not been delivered')
    elif slot=='permit':text=f'{a} '+('is authorized to move' if v else 'is not authorized to move')
    elif slot=='consent':text=f'{a} '+('has consented to the operation' if v else 'has not consented to the operation')
    elif slot=='refunded':text=f'{a} '+('has been refunded' if v else 'has not been refunded')
    else:text=f'{a} '+('is ' if v else 'is not ')+slot
    return ('The goal is that '+text if goal else text)+'.'
def build():
    inputs=list(lines(PACKAGE/'corpus/FRAME-INPUTS.jsonl'));refs={r['id']:r for r in lines(PACKAGE/'corpus/FRAME-REFERENCES.jsonl')};out=[];targets=[]
    for lane in ('planning','policy_tools'):
        r=next(r for r in inputs if r['lane']==lane and len(refs[r['id']]['frame']['observation'])==len(r['schema']['world']['slots']))
        f=refs[r['id']]['frame'];s=r['schema'];lookup={c['id']:c['label'] for c in s['candidates']}
        triples=[('current',' '.join(sentence(s,int(i),v) for i,v in f['observation'].items())),
            ('goal',' '.join(sentence(s,i,v,True) for i,op,v in f['goal'])),
            ('offered-actions','; '.join(lookup[c] for c in f['offered_actions']))]
        blocks=[dict(text=t,source_status=status,source_id=str(i),source_span=dict(start=0,end=len(t),quote=t)) for i,(status,t) in enumerate(triples)]
        ident='smoke:'+lane
        out.append(dict(id=ident,schema=s,blocks=blocks,family=ident,partition='fit',lane=lane,unsupported_source_selection=[],canonical_smoke=True))
        targets.append(dict(id=ident,frame=f,expected_status=refs[r['id']]['expected_status'],canonical_smoke=True))
    jsonl(PACKAGE/'corpus/SMOKE-FRAME-INPUTS.jsonl',out);jsonl(PACKAGE/'corpus/SMOKE-FRAME-REFERENCES.jsonl',targets)
if __name__=='__main__':build()
