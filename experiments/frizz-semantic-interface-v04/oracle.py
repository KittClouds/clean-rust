"""Reference-only public completion oracle. Never imported by production."""
import copy,itertools
from common import *
from engine_io import compute

def completions(frame):
    missing=[i for i in range(len(frame['slots'])) if str(i) not in frame['observation']]
    n=1
    for i in missing:n*=len(frame['domains'][i])
    if n>1000000:raise ValueError('COMBINATION_CAP')
    for values in itertools.product(*(frame['domains'][i] for i in missing)):
        f=copy.deepcopy(frame);f['observation'].update({str(i):v for i,v in zip(missing,values)})
        state=[f['observation'][str(i)] for i in range(len(f['slots']))]
        if f.get('validity')=='distinct' and state[0]==state[1]:continue
        if f.get('validity') not in (None,'distinct'):raise ValueError('UNKNOWN_VALIDITY')
        f['complete_slots']=[str(i) for i in range(len(state))];yield f

def core(d):
    return {k:d[k] for k in ('mode','optimal_actions','selected_action')} if d is not None else None

def reference(frames,root):
    root.mkdir();out={};single=[];multi=[];full=[];ranges={}
    for key,f in frames.items():
        if len(f['slots'])-len(f['observation'])<=1:single.append((key,f))
        else:
            variants=list(completions(f));assert variants
            ranges[key]=(len(full),len(variants));full.extend(variants);multi.append(key)
    if single:
        d=root/'single';d.mkdir()
        for (key,f),r in zip(single,compute([f for key,f in single],d)):out[key]=dict(status='READY',decision=r['decision'],full_result=r)
    if full:
        d=root/'complete';d.mkdir();rs=compute(full,d)
        for key in multi:
            begin,count=ranges[key];parts=rs[begin:begin+count];sets=[set(r['decision']['optimal_actions']) for r in parts]
            common=set.intersection(*sets);conflict=any(s!=sets[0] for s in sets)
            if not common and conflict:out[key]=dict(status='NEEDS_WORLD_CLARIFICATION',decision=None,completion_count=count)
            else:
                ids=sorted(common);out[key]=dict(status='READY',decision=dict(mode='ACT' if ids else 'ABSTAIN',optimal_actions=ids,selected_action=ids[0] if len(ids)==1 else None),completion_count=count)
        jsonl(root/'RANGES.jsonl',(dict(case_id=k,begin=b,count=c) for k,(b,c) in ranges.items()))
    jsonl(root/'REFERENCE.jsonl',(dict(case_id=k,**v) for k,v in out.items()));return out
