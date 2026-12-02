import sys,json,hashlib,time
from pathlib import Path
import numpy as np
import torch
HERE=Path(__file__).resolve().parent
REPO=HERE.parents[1]
BANK=Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
OUT=Path('C:/phoenix-target-overgraph/lexi-expanded-acquisition-20261003-v01')
MODEL=Path('C:/phoenix-target-overgraph/lexi-h2-rebuild-20260930/inputs/lfm2.5-230m-base-9d2be55')
sys.path.insert(0,str(REPO/'experiments/ff-s15-bank-expanded-01'))
from campaign import rows,digest
from bank2 import sim
PRED=['PAD','AT','HOLDS','CONTAINS','STATE','CONNECTED','BLOCKED','REL','COMP_LOCATION','COMP_STATE','COMP_EDGE','EMPTY']
SYMBOL=['PAD']+[f'e{i}' for i in range(64)]+['open','closed','active','inactive','openness','activation']
STATUS=['SATISFIED','VIOLATED','UNKNOWN']
DEVICE='cuda' if torch.cuda.is_available() else 'cpu'
SEED=20261003
def sha(p):
 with Path(p).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def read(p):return json.loads(Path(p).read_text())
def write(p,x):
 p=Path(p);p.parent.mkdir(parents=True,exist_ok=True)
 with p.open('x') as f:json.dump(x,f,indent=2,sort_keys=True,allow_nan=False)
def symbol(x):return SYMBOL.index(x) if x else 0
def token(k,negative=False):
 args=list(k[1:]);args+=['PAD']*(3-len(args))
 return [PRED.index(k[0]),*[symbol(v) for v in args[:3]],int(negative)]
def memory(o):
 keys=[(r['predicate'],*r['args']) for r in o['observed_relations'] if r['polarity']]
 keys += [tuple(s['key']) for s in o['scheduled_observations'] if s['valid_from']<=o['tick'] and (s['valid_to'] is None or o['tick']<s['valid_to'])]
 for s in o['complete_slots']:
  if s[0]=='location':keys.append(('COMP_LOCATION',s[1]))
  elif s[0]=='state':keys.append(('COMP_STATE',s[1],s[2]))
  else:keys.append(('COMP_EDGE',s[2],*s[3:]))
 return [token(k) for k in sorted(set(keys))] or [token(('EMPTY',))]
def queries(o):
 sm=sim.Sim([],[],o['gates'],o['actions'],None);q=[];candidate=[];factor=[]
 for j,a in enumerate(sm.actions):
  for neg,ks in ((False,a.pre),(True,a.neg)):
   for k in ks:q.append(token(k,neg));candidate.append(j);factor.append((k[0],int(neg)))
 for f in o['fact_queries']:q.append(token((f['predicate'],*f['args'])));candidate.append(-1);factor.append((f['predicate'],0))
 return q,candidate,factor
def load(split):
 folder=OUT/'data'/split
 return {'facts':np.load(folder/'facts.npy',mmap_mode='r'),'queries':np.load(folder/'queries.npy',mmap_mode='r'),
   'labels':np.load(folder/'labels.npy',mmap_mode='r'),'candidate':np.load(folder/'candidate.npy',mmap_mode='r'),
   'fact_offsets':np.load(folder/'fact_offsets.npy'),'query_offsets':np.load(folder/'query_offsets.npy'),
   'meta':[json.loads(l) for l in (folder/'meta.jsonl').read_text().splitlines()]}
def batch(d,ids):
 fo,qo=d['fact_offsets'],d['query_offsets'];nf=max(int(fo[i+1]-fo[i]) for i in ids);nq=max(int(qo[i+1]-qo[i]) for i in ids)
 f=np.zeros((len(ids),nf,5),np.int64);q=np.zeros((len(ids),nq,5),np.int64);y=np.full((len(ids),nq),-100,np.int64)
 for j,i in enumerate(ids):
  a,b=fo[i:i+2];c,e=qo[i:i+2];f[j,:b-a]=d['facts'][a:b];q[j,:e-c]=d['queries'][c:e];y[j,:e-c]=d['labels'][c:e]
 return tuple(torch.as_tensor(x,device=DEVICE) for x in (f,q,y))
