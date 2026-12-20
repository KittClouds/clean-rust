"""Token boundaries, local semantic coordinates and registry-conditioned role pointers.

No operational context or action labels are accepted by this module. Backbone
loading is isolated by the caller; the head architecture is shared by A1/A2.
"""
import re
import torch
from torch import nn
from semantic import RELATIONS,POLARITIES,KNOWLEDGE,SCOPES,TIMES,SPEECH,MODALITIES,ROLES,claim,graph,input_view
from constituents import REASONS

LABELS=dict(relation=(*RELATIONS,'UNRESOLVED'),polarity=POLARITIES,knowledge=KNOWLEDGE,
    scope=SCOPES,time=TIMES,speech=SPEECH,modality=MODALITIES,value=(None,'movement','refund'),
    resolution=(None,*REASONS))

def token_record(tokenizer,row,reference=None):
    v=input_view(row)
    encoded=tokenizer(v['text'],return_offsets_mapping=True,add_special_tokens=True,truncation=False)
    if len(encoded['input_ids'])>192:raise ValueError('OVERLENGTH_NO_TRUNCATION')
    offsets=encoded.pop('offset_mapping');base=row.get('source_span',[0,len(v['text'])])[0]
    mentions=[];all_intervals=[]
    for e in v['entities']:
        intervals=[]
        for name in (e['name'],*e.get('aliases',[])):
            for m in re.finditer(r'(?<!\w)'+re.escape(name)+r'(?!\w)',v['text'],re.IGNORECASE):
                intervals.append((m.start(),m.end()))
        all_intervals.append(intervals)
    for owner,intervals in enumerate(all_intervals):
        unique=[(a,z) for a,z in intervals if not any(a<y and x<z for other,spans in enumerate(all_intervals) if other!=owner for x,y in spans)]
        indexes=[i for i,(a,z) in enumerate(offsets) if a<z and any(a<y and x<z for x,y in unique)]
        mentions.append(sorted(set(indexes)))
    out=dict(encoded=encoded,offsets=offsets,mentions=mentions,row=row)
    if reference is not None:
        bio=[0]*len(offsets);spans=[];targets=[];roles=[]
        candidates=[]
        for c in reference['claims']:
            for interval in c['evidence_intervals']:candidates.append((interval,c))
        for u in reference['constituents']:
            if u['status']=='UNRESOLVED':candidates.append((u['span'],{'relation':'UNRESOLVED','resolution':u['reason'],'arguments':{}}))
        for (a,z),c in candidates:
            a-=base;z-=base
            indexes=[i for i,(x,y) in enumerate(offsets) if x<y and x<z and a<y]
            if not indexes or any(bio[i] for i in indexes):raise ValueError('EMPTY_OR_OVERLAPPING_TRAIN_SPAN')
            bio[indexes[0]]=1
            for i in indexes[1:]:bio[i]=2
            spans.append(indexes)
            targets.append({k:vs.index(c.get(k)) if k in c or k=='resolution' else -100 for k,vs in LABELS.items()})
            rs=[]
            for role in ROLES:
                entity=c['arguments'].get(role)
                rs.append(next((i for i,e in enumerate(v['entities']) if e['id']==entity),len(mentions)))
            roles.append(rs)
        out.update(bio=bio,spans=spans,targets=targets,roles=roles)
    return out

class GraphHead(nn.Module):
    def __init__(self,hidden=1024,width=192):
        super().__init__()
        self.local=nn.Sequential(nn.Linear(hidden,width),nn.GELU(),nn.LayerNorm(width))
        self.boundary=nn.Linear(width,3)
        self.coordinates=nn.ModuleDict({k:nn.Linear(width,len(v)) for k,v in LABELS.items()})
        self.entity_key=nn.Linear(width,width,bias=False)
        self.role_query=nn.ModuleList(nn.Linear(width,width,bias=False) for _ in ROLES)
        self.none=nn.Parameter(torch.zeros(len(ROLES),width))
        self.width=width
    def forward(self,hidden,record,spans=None):
        local=self.local(hidden);boundary=self.boundary(local)
        spans=record.get('spans',[]) if spans is None else spans
        if not spans:return dict(boundary=boundary,coordinates={},roles=None,spans=[])
        pooled=torch.stack([local[indexes].mean(0) for indexes in spans])
        entities=torch.stack([local[indexes].mean(0) if indexes else local.new_zeros(self.width) for indexes in record['mentions']])
        keys=self.entity_key(entities)
        role_logits=[]
        for i,query in enumerate(self.role_query):
            q=query(pooled);scores=q@keys.T/self.width**.5
            # A registry entry without a supported mention is not an argument.
            absent=torch.tensor([not x for x in record['mentions']],device=local.device)
            role=ROLES[i]
            types=torch.tensor([not (e['type']=='agent' if role in ('agent','recipient') else e['type']=='location' if role=='location' else e['type'] in ('object','key','parcel','door')) for e in record['row']['entities']],device=local.device)
            scores=scores.masked_fill((absent|types)[None,:],-1e4)
            role_logits.append(torch.cat((scores,(q*self.none[i]).sum(-1,keepdim=True)/self.width**.5),-1))
        return dict(boundary=boundary,coordinates={k:m(pooled) for k,m in self.coordinates.items()},
            roles=torch.stack(role_logits,1),spans=spans)

def loss(output,record):
    device=output['boundary'].device
    ce=nn.functional.cross_entropy
    terms={'composition':ce(output['boundary'],torch.tensor(record['bio'],device=device))}
    if record['targets']:
        for k,logits in output['coordinates'].items():
            target=torch.tensor([t[k] for t in record['targets']],device=device)
            if (target!=-100).any():terms[k]=ce(logits,target)
        terms['roles']=ce(output['roles'].flatten(0,1),torch.tensor(record['roles'],device=device).flatten())
    # Each task contributes one mean CE. No action supervision is present.
    return sum(terms.values()),terms

def predicted_spans(logits,offsets):
    spans=[];current=[]
    for i,(label,(a,z)) in enumerate(zip(logits.argmax(-1).tolist(),offsets)):
        if a==z:label=0
        if label==1 or label==0:
            if current:spans.append(current);current=[]
        if label in (1,2):current.append(i)
    if current:spans.append(current)
    return spans[:16]

def decode(head,hidden,record):
    initial=head(hidden,record,spans=[])
    spans=predicted_spans(initial['boundary'],record['offsets'])
    out=head(hidden,record,spans=spans);cs=[];unresolved=[];row=record['row']
    base=row.get('source_span',[0,len(row['text'])])[0]
    for j,span in enumerate(spans):
        extent=[base+record['offsets'][span[0]][0],base+record['offsets'][span[-1]][1]]
        coordinates={k:LABELS[k][int(v[j].argmax())] for k,v in out['coordinates'].items()}
        reason=coordinates.pop('resolution')
        if coordinates['relation']=='UNRESOLVED':
            unresolved.append(dict(span=extent,reason=reason or 'NOT_ACQUIRED'));continue
        arguments={};failed=False
        for role in RELATIONS[coordinates['relation']]:
            index=int(out['roles'][j,ROLES.index(role)].argmax())
            if index==len(row['entities']):failed=True;break
            entity=row['entities'][index];t=entity['type']
            valid=t=='agent' if role in ('agent','recipient') else t=='location' if role=='location' else t in ('object','key','parcel','door')
            if not valid:failed=True;break
            arguments[role]=entity['id']
        if failed:
            unresolved.append(dict(span=extent,reason='UNRESOLVED_REFERENCE'));continue
        c=claim(arguments=arguments,span=extent,**coordinates)
        # Inconsistent coordinates are not repaired to fit the target contract.
        try:graph(row,[c])
        except ValueError:
            unresolved.append(dict(span=extent,reason='AMBIGUOUS_MEANING'));continue
        cs.append(c)
    return graph(row,cs,unresolved)

class LowRank(nn.Module):
    def __init__(self,base,rank=8):
        super().__init__();self.base=base;self.base.requires_grad_(False)
        self.down=nn.Linear(base.in_features,rank,bias=False,device=base.weight.device,dtype=base.weight.dtype)
        self.up=nn.Linear(rank,base.out_features,bias=False,device=base.weight.device,dtype=base.weight.dtype)
        nn.init.normal_(self.down.weight,std=.02);nn.init.zeros_(self.up.weight)
    def forward(self,x):return self.base(x)+self.up(self.down(x))

def add_adapter(backbone):
    backbone.requires_grad_(False)
    names=[n for n,m in backbone.named_modules() if isinstance(m,nn.Linear) and n.endswith('self_attn.q_proj')][-2:]
    if len(names)!=2:raise ValueError('ATTENTION_MODULE_CONTRACT')
    replaced=[]
    for name in names:
        for n in (name,name.replace('q_proj','v_proj')):
            parent,key=n.rsplit('.',1);module=backbone.get_submodule(parent)
            setattr(module,key,LowRank(getattr(module,key)));replaced.append(n)
    return replaced
