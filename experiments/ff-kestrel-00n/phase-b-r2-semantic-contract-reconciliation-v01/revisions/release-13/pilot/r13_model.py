"""Small trainable extraction heads shared by K0-Lex, K1, K2 and K3."""
from __future__ import annotations
import torch
from torch import nn
import torch.nn.functional as F
from pilot_tasks import (ENTITY_TYPES, MENTION_KINDS, PREDICATES, ROLES, RECORD_KINDS,
                         DIRECTIONALITIES, POLARITIES, MODALITIES, TEMPORAL_STATES,
                         TEMPORAL_SCOPES, SOURCE_KINDS)

class R13Extractor(nn.Module):
    def __init__(self):
        super().__init__()
        self.span_proj=nn.Sequential(nn.Linear(768*3,256),nn.GELU())
        self.span_type=nn.Linear(256,len(ENTITY_TYPES)+1) # class 0 is not an entity
        self.mention_kind=nn.Linear(256,len(MENTION_KINDS))
        self.identity=nn.Linear(256,2) # resolved, unresolved
        self.coref=nn.Sequential(nn.Linear(256*4,256),nn.GELU(),nn.Linear(256,3)) # different, same, plausible antecedent
        self.doc_proj=nn.Linear(768,256)
        self.tuple_proj=nn.Sequential(nn.Linear(256*5,256),nn.GELU())
        self.predicate=nn.Linear(256,len(PREDICATES))
        self.predicate_embed=nn.Embedding(len(PREDICATES),32)
        self.record_slot=nn.Embedding(2,16)
        self.record_count=nn.Linear(288,2) # one or two semantic records for this tuple-predicate
        self.record_condition=nn.Sequential(nn.Linear(304,256),nn.GELU())
        self.role_slot=nn.Embedding(4,16)
        self.role=nn.Linear(256+256+16,len(ROLES))
        self.record_kind=nn.Linear(256,len(RECORD_KINDS))
        self.directionality=nn.Linear(256,len(DIRECTIONALITIES))
        self.polarity=nn.Linear(256,len(POLARITIES))
        self.modality=nn.Linear(256,len(MODALITIES))
        self.temporal_state=nn.Linear(256,len(TEMPORAL_STATES))
        self.temporal_scope=nn.Linear(256,len(TEMPORAL_SCOPES))
        self.source_kind=nn.Linear(256,len(SOURCE_KINDS))
        self.attribution_resolution=nn.Linear(256,3) # not applicable, resolved, unresolved
        self.pointer_query=nn.Linear(256,256,bias=False)
        self.pointer_none=nn.Parameter(torch.zeros(256))
        self.pointer_unresolved=nn.Parameter(torch.zeros(256))
        self.evidence_count=nn.Linear(256,2) # one or two spans
        self.evidence_score=nn.Sequential(nn.Linear(256+256+1,128),nn.GELU(),nn.Linear(128,1))

    @staticmethod
    def span_raw(states:torch.Tensor,start:int,end:int)->torch.Tensor:
        return torch.cat((states[start],states[end-1],states[start:end].mean(dim=0)),dim=-1)

    def span(self,states:torch.Tensor,start:int,end:int)->torch.Tensor:
        return self.span_proj(self.span_raw(states,start,end))

    def pair(self,left:torch.Tensor,right:torch.Tensor)->torch.Tensor:
        return self.coref(torch.cat((left,right,left*right,torch.abs(left-right)),dim=-1))

    def tuple_hidden(self,states:torch.Tensor,nodes:list[torch.Tensor])->torch.Tensor:
        if not 1<=len(nodes)<=4: raise ValueError("tuple arity outside frozen range")
        slots=nodes+[states.new_zeros(256)]*(4-len(nodes))
        doc=self.doc_proj(states.mean(dim=0))
        return self.tuple_proj(torch.cat((*slots,doc),dim=-1))

    def record_base(self,tuple_hidden:torch.Tensor,predicate_id:int)->torch.Tensor:
        p=self.predicate_embed.weight[predicate_id]
        return torch.cat((tuple_hidden,p),dim=-1)

    def condition(self,tuple_hidden:torch.Tensor,predicate_id:int,slot:int=0)->torch.Tensor:
        if not 0<=slot<2: raise ValueError("record slot outside frozen range")
        base=self.record_base(tuple_hidden,predicate_id)
        return self.record_condition(torch.cat((base,self.record_slot.weight[slot]),dim=-1))

    def role_logits(self,condition:torch.Tensor,node:torch.Tensor,slot:int)->torch.Tensor:
        return self.role(torch.cat((condition,node,self.role_slot.weight[slot]),dim=-1))

    def pointer_logits(self,condition:torch.Tensor,nodes:list[torch.Tensor])->torch.Tensor:
        q=self.pointer_query(condition)
        values=nodes+[self.pointer_none,self.pointer_unresolved]
        return torch.stack([(q*v).sum()/16.0 for v in values])

    def evidence_logits(self,condition:torch.Tensor,span:torch.Tensor,trim_left:int)->torch.Tensor:
        flag=span.new_tensor([float(trim_left)])
        return self.evidence_score(torch.cat((condition,span,flag),dim=-1)).squeeze(-1)

    def trainable_parameter_count(self)->int:
        return sum(p.numel() for p in self.parameters() if p.requires_grad)

class LayerMixer(nn.Module):
    def __init__(self,layers:int=25):
        super().__init__()
        self.logits=nn.Parameter(torch.zeros(layers))
    def forward(self,states:torch.Tensor)->torch.Tensor:
        # states: [layer, token, hidden].
        weights=F.softmax(self.logits,dim=0)
        return torch.einsum("l,lth->th",weights,states)
