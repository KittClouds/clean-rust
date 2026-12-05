from core import *
from torch import nn

class Grounding(nn.Module):
 def __init__(self,kind,layers=1):
  super().__init__();self.kind=kind;self.layers=layers
  v=torch.as_tensor(np.load(OUT/'lfm-symbols.npy'),dtype=torch.float32)
  self.register_buffer('symbols',v);self.register_buffer('identity',torch.eye(len(SYMBOL)))
  self.sym=nn.Linear(v.shape[1],24);self.pred=nn.Embedding(len(PRED),16,padding_idx=0)
  size=3*(24+len(SYMBOL))+16+1
  self.encode=nn.Linear(size,128)
  self.attn=nn.ModuleList([nn.MultiheadAttention(128,2,batch_first=True) for _ in range(layers if kind=='attention' else 0)])
  self.norm=nn.ModuleList([nn.LayerNorm(128) for _ in range(layers if kind=='attention' else 0)])
  self.ff=nn.ModuleList([nn.Sequential(nn.Linear(128,256),nn.GELU(),nn.Linear(256,128)) for _ in range(layers if kind=='attention' else 0)])
  self.pool=nn.Linear(256,128) if kind=='pooled' else nn.Identity()
  self.head=nn.Linear(128,3) if kind=='linear' else nn.Sequential(nn.Linear(128,128),nn.GELU(),nn.Linear(128,3))
 def encode_tokens(self,t):
  ids=t[:,:,1:4]
  s=torch.cat((self.sym(self.symbols[ids]),self.identity[ids]),-1).flatten(2)
  return self.encode(torch.cat((s,self.pred(t[:,:,0]),t[:,:,4:5].float()),-1))
 def forward(self,f,q):
  x=self.encode_tokens(q)
  if self.kind in ('pooled','attention'):
   memory=self.encode_tokens(f);mask=f[:,:,0]==0
   if self.kind=='pooled':
    mean=(memory*(~mask)[:,:,None]).sum(1)/(~mask).sum(1)[:,None]
    x=self.pool(torch.cat((x,mean[:,None].expand_as(x)),-1))
   else:
    for attn,norm,ff in zip(self.attn,self.norm,self.ff):
     update=attn(x,memory,memory,key_padding_mask=mask,need_weights=False)[0]
     x=norm(x+update);x=x+ff(x)
  return self.head(x)

def objective(logits,y,q,weights):
 valid=y>=0;safe=y.clamp_min(0);factor=q[:,:,0]*2+q[:,:,4]
 w=weights[factor,safe];loss=torch.nn.functional.cross_entropy(logits.transpose(1,2),y,ignore_index=-100,reduction='none')*w
 # Source-family-normalized within root: predicates/signs get one unit,
 # aliases/large candidate menus cannot multiply a world's contribution.
 totals=torch.zeros((len(y),len(PRED)*2),device=y.device);counts=torch.zeros_like(totals)
 totals.scatter_add_(1,factor,loss*valid);counts.scatter_add_(1,factor,valid.float())
 active=counts>0
 return ((totals/counts.clamp_min(1)).sum(1)/active.sum(1).clamp_min(1)).mean()
