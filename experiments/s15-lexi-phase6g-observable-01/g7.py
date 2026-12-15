"""Frozen interface and candidate-to-observable-fact grounding organ."""
import sys,time,json,hashlib
from pathlib import Path
import numpy as np
import torch
from functools import lru_cache
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'s15-lexi-phase6f-factorized-01'))
import f6
from g7_obs import *
e6,d6=f6.e6,f6.d6
read,write,sha=f6.read,f6.write,f6.sha
OUT=Path('C:/phoenix-target-overgraph/lexi-phase6g-observable-20261003-v01')
SEED=20261003
TOKEN_DIM=2065

def public_material(split):
    d=d6.load(split);wanted={m['id']:i for i,m in enumerate(d['meta'])};items=[None]*len(wanted)
    for p in d6.observable_rows(split):
        if p['world_id'] in wanted:items[wanted[p['world_id']]]=p
    if any(p is None for p in items):raise ValueError('Public population mismatch')
    return d,items

def token_features(d,i,p,parsed):
    ids,_=d6.bindings(p);ordinal={v:j+1 for j,v in enumerate(ids)};out=[]
    for r in parsed['records']:
        key=r['key'];a=key[1];b=None if key[0]=='STATE' else key[2]
        subject=np.array(d['local'][i,ordinal.get(a,0)]);object_=np.array(d['local'][i,ordinal.get(b,0)])
        code=np.zeros(17,np.float32);code[PREDS.index(key[0])]=1
        if key[0]=='STATE':code[6+('openness','activation').index(key[2])]=1;code[8+('open','closed','active','inactive').index(key[3])]=1
        code[12]=1 # Assertions are positive; BLOCKED is itself a positive predicate.
        code[13+int(not r['direct'])]=1;code[15]=r['confidence']/100;code[16]=r['active']
        out.append(np.r_[subject,object_,code].astype(np.float32))
    # Public empty-memory sentinel; never an invented fact or target.
    return np.stack(out) if out else np.zeros((1,TOKEN_DIM),np.float32)

def prepare():
    if (OUT/'SPEC.json').exists():raise ValueError('Completed/prepared identity exists; replay only')
    OUT.mkdir(parents=True,exist_ok=True)
    if read(f6.OUT/'FINAL-STATUS.json')['status']!='SEALED_AND_FRESH_PROCESS_REPLAYED':raise ValueError('Unsealed6F')
    for root in [f6.OUT,e6.OUT]:
        for n,h in read(root/'MANIFEST.json')['files'].items():
            if sha(root/n)!=h:raise ValueError('Parent changed '+n)
    names=read(f6.OUT/'SPEC.json')['factor_names'];Act=sys.modules['bank2.sim'].Act
    receipts={};census={};material={}
    for split in ('TRAIN','DEV'):
        d,ps=public_material(split);X,_,off=e6.packed(split)
        y=np.full((len(X),len(names)),NA,np.int8);tokens=[];tokenoff=[0];audits=[]
        for i,p in enumerate(ps):
            parsed=parse(p);rows=clause_rows(p,parsed,Act)
            for j,row in enumerate(rows):
                for n,v in row.items():
                    if n not in names:raise ValueError('Outside fixed clause ABI')
                    y[off[i]+j,names.index(n)]=v
            tokens.append(token_features(d,i,p,parsed));tokenoff.append(tokenoff[-1]+len(tokens[-1]))
            audits.append({'world_id':p['world_id'],'parsed':parsed,'clause_statuses':rows})
        composed=compose(y);canonical=d['y'][d['mask']]>=.5
        if ((composed==LEGAL)&~canonical).any() or ((composed==ILLEGAL)&canonical).any():raise ValueError('Unsound observable certainty')
        # Independent permitted-observation replay: exact visible/rendered operational records, never hidden targets.
        adapter=d6.c6.parent.adapter;h=read(adapter.ROOT/'PHASE5-HANDOFF-v02.json');want={p['world_id']:i for i,p in enumerate(ps)};checked=0
        for p,t in adapter.pairs(split,h):
            if p['world_id'] not in want:continue
            i=want[p['world_id']];parsed=audits[i]['parsed'];fk=d6.c6.parent.algebra.fact_key_map(t)
            scheduled={s['fact']['id']:s for s in t['WORLD_TRUTH']['scheduled']};expected=[]
            for fid in t['OBSERVATION']['visible_facts']:
                key=fk[fid]
                if key[0] not in PREDS:continue
                s=scheduled.get(fid);expected.append((key,'direct',100,s['valid_from'] if s else 0,s['valid_to'] if s else None))
            for r in t['OBSERVATION']['reports']:
                key=fk[r['fact_id']]
                if key[0] in PREDS:expected.append((key,r['channel'].casefold(),r['confidence_pct'],0,None))
            actual=[(tuple(r['key']),r['source'],r['confidence'],r['valid_from'],r['valid_to']) for r in parsed['records']]
            if Counter(expected)!=Counter(actual):raise ValueError('Observation parser replay '+p['world_id'])
            if parsed['gates']!=t['WORLD_TRUTH']['transition_system']['gates']:raise ValueError('Observable gate replay')
            checked+=1
        folder=OUT/'data'/split;folder.mkdir(parents=True,exist_ok=True)
        for name,a in [('clauses',y),('status',composed),('tokens',np.concatenate(tokens)),('token_offsets',np.array(tokenoff,np.int64))]:np.save(folder/(name+'.npy'),a)
        with (folder/'observable-derivations.jsonl').open('w',encoding='utf-8') as f:
            for r in audits:f.write(json.dumps(r)+'\n')
        census[split]={n:np.bincount(y[:,k],minlength=4).tolist() for k,n in enumerate(names)}
        receipts[split]={'rows':len(ps),'roots':len(ps)//2,'candidates':len(X),'status_support':np.bincount(composed,minlength=3).tolist(),'parser_replay_rows':checked,'certain_sound_against_canonical':True,'max_tokens':max(map(len,tokens))}
        # Paired renderings must yield identical candidate meanings, despite different text.
        for i in range(0,len(ps),2):
            if not np.array_equal(y[off[i]:off[i+1]],y[off[i+1]:off[i+2]]):raise ValueError('Renderer target drift')
        material[split]=(y,tokens)
    tr=np.concatenate(material['TRAIN'][1]).astype(np.float64);mean=tr.mean(0).astype(np.float32);std=np.maximum(tr.std(0),1e-4).astype(np.float32)
    np.savez(OUT/'token-normalization.npz',mean=mean,std=std)
    yy=material['TRAIN'][0];pi=[]
    for k in range(len(names)):
        counts=np.bincount(yy[yy[:,k]!=NA,k],minlength=3).astype(float);pi.append((counts/max(1,counts.sum())).tolist())
    sources={p.name:sha(p) for p in HERE.glob('*.py')}
    spec={'question':'Candidate-to-observable-relation grounding, not canonical hidden-fact estimation','names':names,'class_prevalence_TRAIN':pi,
      'observation_contract':'Only public input_text/bindings/actions. Direct confidence100 active tick0 records certify facts. Reports retain source/confidence but do not certify. Exclusive object-location slot across AT/HOLDS/CONTAINS and exclusive STATE(entity,attribute) follow BANK conflict algebra; contradictory direct slots UNKNOWN. Absent facts UNKNOWN; no truth-side closed-slot markers imported. Public gate syntax determines MOVE clause applicability. No truth IDs, hidden locations, support/hidden counters or labels in token/query inputs.',
      'status_ABI':{'clause':['SATISFIED','VIOLATED','UNKNOWN','NOT_APPLICABLE'],'candidate':['CERTAIN_LEGAL','CERTAIN_ILLEGAL','UNRESOLVED']},
      'composition':'Any VIOLATED ->CERTAIN_ILLEGAL; else any UNKNOWN ->UNRESOLVED; else CERTAIN_LEGAL. NA neutral, schema-derived from public action/gates only.',
      'fact_tokens':'subject1024 + object1024 frozen exact entity-local vectors + predicate6 + attribute2 + value4 + positive assertion1 + direct/report2 + confidence1 + activeTick0 1; no hidden relational IDs. One zero empty-memory sentinel if needed.',
      'query':'unchanged normalized raw5394+T0e64; action identity/four role-indexed argument vectors retained; learned four role embeddings weighted by standardized observable presence',
      'architecture':'d128,2heads,one cross-attention over observable fact tokens; residual candidate path; FFN128->128 GELU->128; separate factor3-class heads; no candidate self-attention, recurrence or adaptation',
      'training':'one fixed20epochs AdamW lr.001 wd.0001 CPU4threads paired8roots seed20261003 finalepoch only; equally averaged clause-source balanced CE; applicable only, absent TRAIN classes weight0; argmax inference, no DEV thresholds',
      'survival':'Exact same-type observable-status set gain>=.10 over strongest frozen6D/6E/6F baseline and paired-root bootstrap95 lower>0; AT/location improvement and no false-certainty increase separately recorded',
      'baseline':'Frozen binary outputs map to certain statuses; no invented unresolved probabilities. Report identifiable scopes plus unresolved false certainty; executable observation derivation is instrument/B0, not model learnability.',
      'receipts':receipts,'sources':sources,'parents':{str(r/'MANIFEST.json'):sha(r/'MANIFEST.json') for r in [f6.OUT,e6.OUT,d6.OUT]},
      'pinned_observation_sources':{str(p):sha(p) for p in [HERE.parent/'ff-s15-bank-02/src/bank2/render.py',HERE.parent/'ff-s15-bank-02/src/bank2/sim.py',HERE.parent/'ff-s15-bank-02/src/bank2/algebra.py',HERE.parent/'ff-s15-bank-03/core-v04/generation.py']},'protected_evaluation_opened':False}
    write(OUT/'CENSUS.json',census);write(OUT/'SPEC.json',spec)
    print('OBSERVATION_INSTRUMENT_PASS',receipts,flush=True);return spec

def arrays(split):
    if split not in ('TRAIN','DEV'):raise ValueError('Protected boundary')
    folder=OUT/'data'/split
    return [np.load(folder/(n+'.npy'),mmap_mode='r') for n in ['clauses','status','tokens','token_offsets']]

class Grounder(torch.nn.Module):
    def __init__(self,k):
        super().__init__();self.query=torch.nn.Linear(5458,128);self.fact=torch.nn.Linear(TOKEN_DIM,128)
        self.roles=torch.nn.Parameter(torch.zeros(4,128));self.attn=torch.nn.MultiheadAttention(128,2,batch_first=True)
        self.qnorm=torch.nn.LayerNorm(128);self.knorm=torch.nn.LayerNorm(128);self.ff=torch.nn.Sequential(torch.nn.LayerNorm(128),torch.nn.Linear(128,128),torch.nn.GELU(),torch.nn.Linear(128,128))
        self.head=torch.nn.Linear(128,k*3);self.k=k
    def forward(self,x,mask,tokens,tokenmask):
        q=self.query(x);q=q+torch.einsum('bmc,cd->bmd',x[:,:,5120:5124],self.roles)
        memory=self.knorm(self.fact(tokens));u,_=self.attn(self.qnorm(q),memory,memory,key_padding_mask=~tokenmask,need_weights=False)
        h=q+u;h=h+self.ff(h);return self.head(h).view(*mask.shape,self.k,3)[mask]

@lru_cache(maxsize=2)
def cached(split):return (*e6.packed(split),*arrays(split))

@lru_cache(maxsize=1)
def token_norm():
    a=np.load(OUT/'token-normalization.npz');return a['mean'],a['std']

def batch(split,rows):
    X,_,off,y,_,tokens,toff=cached(split)
    counts=np.diff(off)[rows];tc=np.diff(toff)[rows];n=len(rows);m=int(max(counts));q=np.zeros((n,m,5458),np.float32);mask=np.arange(m)[None,:]<counts[:,None]
    memory=np.zeros((n,int(max(tc)),TOKEN_DIM),np.float32);tm=np.arange(memory.shape[1])[None,:]<tc[:,None];targets=[];mean,std=token_norm()
    for j,r in enumerate(rows):
        q[j,:counts[j]]=X[off[r]:off[r+1]];memory[j,:tc[j]]=(tokens[toff[r]:toff[r+1]]-mean)/std;targets.append(y[off[r]:off[r+1]])
    return [torch.from_numpy(a) for a in [q,mask,memory,tm,np.concatenate(targets).astype(np.int64)]]

def factor_loss(z,y,pi):
    active=y!=NA;target=y.clamp(max=2);logp=torch.log_softmax(z,-1)
    weights=torch.where(pi>0,1/pi.clamp(min=1e-12),0);weights=weights/((pi>0).sum(-1).clamp(min=1))[:,None]
    chosen=weights[torch.arange(y.shape[1])[None,:],target]
    ce=-logp.gather(-1,target[:,:,None]).squeeze(-1)*chosen*active
    counts=active.sum(0);live=counts>0
    return (ce.sum(0)[live]/counts[live]).mean()

@torch.no_grad()
def infer(model,split):
    X,_,off=e6.packed(split);out=[];model.eval()
    for at in range(0,len(off)-1,32):
        args=batch(split,np.arange(at,min(at+32,len(off)-1)));out.append(model(*args[:4]).numpy())
    return np.concatenate(out)

def predicted(logits,truth_schema):
    # Only NOT_APPLICABLE mask from public deterministic action/gate compilation is used.
    p=logits.argmax(-1).astype(np.int8);p[truth_schema==NA]=NA
    return p,compose(p)
