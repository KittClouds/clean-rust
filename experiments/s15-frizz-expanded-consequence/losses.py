"""Root-normalized masked losses. No selected-ID or hidden-label imputation."""
import torch
from torch.nn import functional as F
SCALE=torch.tensor([8.,24.,24.])

def consequence_loss(out,t,active):
    legal=t['legal_successor_mask'];zero=out['state'].sum()*0;parts={}
    if not legal.any():return zero,parts
    if 'effects' in active:
        y=t['effects'][legal];p=out['effects'][legal]
        # Each root and field gets equal weight; positive and negative examples
        # are averaged separately so large fact universes cannot erase effects.
        bce=F.binary_cross_entropy_with_logits(p,y,reduction='none')
        fields=[]
        for k in range(4):
            positive=y[...,k].bool();terms=[]
            for mask in (positive,~positive):
                if mask.any():terms.append(bce[...,k][mask].mean())
            fields.append(torch.stack(terms).mean())
        parts['effects']=torch.stack(fields).mean()
    if 'goal' in active:parts['goal']=F.binary_cross_entropy_with_logits(out['goal'][legal],t['goal'][legal])
    if 'numeric' in active:
        parts['reach']=F.binary_cross_entropy_with_logits(out['reach'][legal],t['reach'][legal])
        mask=t['numeric_mask']&legal[:,None];scale=SCALE.to(out['state'].device)
        terms=[];class_terms=[];ordinal=[]
        for k,name in enumerate(('distance','environment_cost','policy_cost')):
            m=mask[:,k]
            if not m.any():continue
            y=t['numeric'][m,k];logits=out[name][m]
            terms.append(F.smooth_l1_loss(out['numeric'][m,k],y/scale[k]))
            class_terms.append(F.cross_entropy(logits,y.long()))
            # Ordered cumulative probabilities supply ordinal teaching alongside
            # classification; regression remains separately reported.
            cdf=logits.softmax(-1).cumsum(-1)[:,:-1]
            target=torch.arange(logits.shape[-1]-1,device=y.device)[None]>=y[:,None]
            ordinal.append(F.mse_loss(cdf,target.float()))
        if terms:
            parts['regression']=torch.stack(terms).mean()
            parts['classification']=torch.stack(class_terms).mean()
            parts['ordinal']=torch.stack(ordinal).mean()
    if 'ordering' in active:
        # Unary inference scorer, pair differences only TRAIN ordering loss.
        m=legal&t['numeric_mask'][:,0]
        ids=m.nonzero().flatten()
        if len(ids)>1:
            cost=t['numeric'][ids,0]
            delta=cost[:,None]-cost[None,:];pairs=delta<0
            if pairs.any():
                u=out['utility'][ids];parts['ordering']=F.softplus(-(u[:,None]-u[None,:])[pairs]).mean()
    return sum(parts.values(),zero),parts
