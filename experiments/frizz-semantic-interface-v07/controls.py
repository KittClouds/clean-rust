"""Specified punctuation/line-layout controls on already opened meanings."""
from util import *
from bridge import call
from engine import integrate
def run(dest='routing-controls-selected-v05'):
    root=PACKAGE/dest;root.mkdir(parents=True,exist_ok=False)
    rs={r['case_id']:r for r in lines(REFERENCES)};ins=[];refs=[];counts={}
    for i in lines(INPUTS):
        r=rs[i['case_id']];lane=r['lane']
        if r.get('frame') is None or counts.get(lane,0)>=6:continue
        b=r['annotations']['source_scope_certificates'][0];t=i['envelope']['text'];a,z=b['body_span']
        title=b['title'];pos=t.find(title)
        if pos<0 or pos+len(title)>a:continue
        counts[lane]=counts.get(lane,0)+1
        rest=t[a:];prefix=t[:pos];heading=title.rstrip(':')
        for v,separator in [('colon-line',':\n'),('bare-line','\n'),('colon-inline',': ')]:
            cid=i['case_id']+'-'+v;env=dict(schema=i['envelope']['schema'],text=prefix+heading+separator+rest)
            ins.append(dict(case_id=cid,envelope=env));refs.append(dict(case_id=cid,frame=r['frame'],status=r['status'],lane=lane,family=r['family']))
    jsonl(root/'INPUTS.jsonl',ins);jsonl(root/'REFERENCES.jsonl',refs)
    work=root/'integration';work.mkdir();got=integrate([i['envelope'] for i in ins],work,retain_successes=False)
    jsonl(root/'RESULTS.jsonl',(dict(case_id=i['case_id'],**g) for i,g in zip(ins,got)))
    call('evaluate','score',root/'INPUTS.jsonl',root/'REFERENCES.jsonl',root)
    triples=[]
    for j in range(0,len(got),3):
        gs=got[j:j+3]
        roles=[]
        for g in gs:
            ns=g['compiler']['routing']['nodes']
            roles.append([(n.get('role'),n.get('knowledge')) for n in ns if n['kind']=='ASSERTION'])
        triples.append(dict(case_id=ins[j]['case_id'],role_sequence_equal=roles[0]==roles[1]==roles[2],
            all_source_accounted=all(g['compiler']['routing']['accounting']['complete'] for g in gs),
            all_spans_proposed=all(all(n['role_proposals'] for n in g['compiler']['routing']['nodes'] if n['kind']!='WHITESPACE') for g in gs),
            frame_equal=gs[0]['compiler']['typed_frame']==gs[1]['compiler']['typed_frame']==gs[2]['compiler']['typed_frame']))
    write(root/'CONTROLS.json',dict(worlds=len(triples),variants=len(ins),per_lane=counts,triples=triples,
        unchanged_null_frames_are_not_operational_success=True,training_preceded_by_contract_unit_tests=True))
    print(read(root/'CONTROLS.json'),flush=True)
if __name__=='__main__':run()
