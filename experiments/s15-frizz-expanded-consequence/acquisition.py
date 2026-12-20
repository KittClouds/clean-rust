"""Typed, candidate-preserving consequence acquisition without pairwise inference."""
from torch import nn
import torch
from model import ConsequenceState

class Acquisition(nn.Module):
    def __init__(self,vocab,family='main'):
        super().__init__();self.family=family;self.width=64 if family=='unary' else 128
        self.entity=nn.Sequential(nn.LayerNorm(1024),nn.Linear(1024,32))
        self.arg_role=nn.Embedding(len(vocab['argument_roles'])+1,32)
        self.action=nn.Embedding(len(vocab['action_types'])+1,self.width)
        self.argument=nn.Linear(128,self.width)
        self.predicate=nn.Embedding(len(vocab['predicates'])+1,128)
        self.fact=nn.Linear(128,128)
        self.candidate=nn.Linear(1024,128)
        if family in ('cross','main'):
            self.state=ConsequenceState(layers=1 if family=='cross' else 2)
        else:
            layers=[nn.Linear(3072,128)]
            if family!='linear':layers += [nn.GELU(),nn.Linear(128,128)]
            if family=='unary':layers=[nn.Linear(3072,128),nn.GELU(),nn.Linear(128,64)]
            self.state=nn.Sequential(*layers)
        self.goal_head=nn.Linear(self.width,3);self.reach_head=nn.Linear(self.width,3)
        self.regression=nn.Linear(self.width,3)
        # TRAIN census: distance 0..8, each cost 0..24. Null has its own reach
        # status, not a fictitious numeric class or a zero regression label.
        self.distance=nn.Linear(self.width,9)
        self.environment_cost=nn.Linear(self.width,25);self.policy_cost=nn.Linear(self.width,25)
        self.effect_candidate=nn.Linear(self.width,4*32);self.effect_fact=nn.Linear(128,32)
        self.effect_bias=nn.Linear(self.width,4)
        self.utility=nn.Linear(self.width,1)

    def forward(self,x):
        c=x['candidate'].float();g=x['goal'].float();world=x['world'].float()
        arg=(self.entity(x['argument'].float())+self.arg_role(x['argument_role']))*x['argument_presence'][...,None]
        typed=self.argument(arg.flatten(-2))+self.action(x['action_type'])
        if self.family in ('cross','main'):
            z=self.state(c[None],world[None],x['world_kind'][None],
                torch.ones(1,len(world),device=world.device,dtype=torch.bool),g[None],typed[None])[0]
        else:
            z=self.state(torch.cat([c,g.expand_as(c),x['global'].float().expand_as(c)],-1))
        if self.family=='unary':z=z+typed
        fact_args=self.entity(x['fact_entity'].float())*x['fact_presence'][...,None]
        facts=self.fact(fact_args.flatten(-2))+self.predicate(x['fact_predicate'])
        effect=self.effect_candidate(z).reshape(len(z),4,32)
        effect=torch.einsum('nhr,fr->nfh',effect,self.effect_fact(facts))/32**.5+self.effect_bias(z)[:,None,:]
        return {'state':z,'effects':effect,'goal':self.goal_head(z),'reach':self.reach_head(z),
            'numeric':self.regression(z),'distance':self.distance(z),
            'environment_cost':self.environment_cost(z),'policy_cost':self.policy_cost(z),
            'utility':self.utility(z).squeeze(-1)}
