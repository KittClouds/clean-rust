"""Bounded consequence-state families, no candidate-candidate comparison."""
from torch import nn
import torch
class CrossBlock(nn.Module):
    def __init__(self,width=128):
        super().__init__();self.attention=nn.MultiheadAttention(width,4,batch_first=True)
        self.norm=nn.LayerNorm(width);self.ff=nn.Sequential(nn.Linear(width,256),nn.GELU(),nn.Linear(256,width));self.outnorm=nn.LayerNorm(width)
    def forward(self,q,w,mask):
        attended,_=self.attention(q,w,w,key_padding_mask=~mask,need_weights=False)
        z=self.norm(q+attended);return self.outnorm(z+self.ff(z))
class ConsequenceState(nn.Module):
    def __init__(self,layers=2):
        super().__init__();self.world=nn.Sequential(nn.LayerNorm(1024),nn.Linear(1024,128))
        self.kind=nn.Embedding(9,128);self.candidate=nn.Sequential(nn.LayerNorm(1024),nn.Linear(1024,128))
        self.goal=nn.Sequential(nn.LayerNorm(1024),nn.Linear(1024,128));self.goal_gate=nn.Linear(256,128)
        self.blocks=nn.ModuleList(CrossBlock() for _ in range(layers))
    def forward(self,candidate,world,world_kind,world_mask,goal,query_offset=None):
        w=self.world(world)+self.kind(world_kind);q=self.candidate(candidate)
        if query_offset is not None:q=q+query_offset
        g=self.goal(goal)[:,None].expand_as(q)
        # Goal influences the candidate query, not the stored world tokens.
        q=q+torch.sigmoid(self.goal_gate(torch.cat([q,g],-1)))*g
        for block in self.blocks:q=block(q,w,world_mask)
        return q
class ConsequenceHeads(nn.Module):
    def __init__(self,distance_classes,cost_classes):
        super().__init__();self.goal=nn.Linear(128,3);self.reach=nn.Linear(128,3)
        self.regression=nn.Linear(128,3);self.distance=nn.Linear(128,distance_classes)
        self.env_cost=nn.Linear(128,cost_classes);self.policy_cost=nn.Linear(128,cost_classes)
        self.effect_query=nn.Linear(128,64);self.effect_fact=nn.Linear(128,64);self.effect_bias=nn.Linear(128,2)
        self.remove_query=nn.Linear(128,64)
    def forward(self,z,fact_features):
        facts=self.effect_fact(fact_features);add=self.effect_query(z)@facts.transpose(1,2)/8
        remove=self.remove_query(z)@facts.transpose(1,2)/8;bias=self.effect_bias(z)
        return {'add':add+bias[...,0,None],'remove':remove+bias[...,1,None],
            'goal':self.goal(z),'reach':self.reach(z),'regression':self.regression(z),
            'distance':self.distance(z),'environment_cost':self.env_cost(z),'policy_cost':self.policy_cost(z)}
