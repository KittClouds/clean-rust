"""Independent, create-only frozen-z/public-binding diagnostic infrastructure."""
import hashlib
import json
from pathlib import Path
import numpy as np
import torch

SRC = Path(__file__).resolve().parent
LEGACY = SRC.parent
OLD = Path('C:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
REDUCED = OLD/'reduced-campaign-v01'
PACKAGE = REDUCED/'acquisition-package-v01'
AUTO = Path('C:/phoenix-target-overgraph/frizz-effect-decoder-autopsy-20261008-v01')
CACHE = Path('D:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
OUT = Path('C:/phoenix-target-overgraph/frizz-z-binding-increment-20261008-v01')
PARTS = ('TRAIN_fit_probe', 'TRAIN_val_select', 'TRAIN_val_audit')
ACTIONS = ('ACTIVATE','CLOSE','DEACTIVATE','DROP','MOVE','OPEN','TAKE','TRANSFER','WAIT')
ROLES = ('agent','at','dst','from','obj','source','src','target','to')
PREDS = ('AT','BLOCKED','CONNECTED','CONTAINS','HOLDS','STATE')
LITERALS = ('activation','openness','active','inactive','open','closed')
ARMS = ('no_z', 'plus_z')


def read(p): return json.loads(Path(p).read_text(encoding='utf-8-sig'))


def sha(p):
    with Path(p).open('rb') as s: return hashlib.file_digest(s,'sha256').hexdigest()


def digest(x):
    return hashlib.sha256(json.dumps(x,sort_keys=True,separators=(',',':'),allow_nan=False).encode()).hexdigest()


def receipt(p,x):
    p=Path(p);p.parent.mkdir(parents=True,exist_ok=True)
    with p.open('x',encoding='utf-8') as f: json.dump(x,f,sort_keys=True,indent=2,allow_nan=False)


def save(p,x):
    p=Path(p);p.parent.mkdir(parents=True,exist_ok=True)
    if p.exists(): raise ValueError('preserve completed artifact '+str(p))
    torch.save(x,p)
    receipt(p.with_suffix('.sha.json'),{'sha256':sha(p)})


def load(p):
    if sha(p)!=read(Path(p).with_suffix('.sha.json'))['sha256']: raise ValueError('tensor drift '+str(p))
    return torch.load(p,mmap=True,weights_only=False)


def guard():
    spec=read(OUT/'CONTRACT.json')
    for group in ('inputs','sources','dependencies'):
        for p,h in spec[group].items():
            if sha(p)!=h: raise ValueError('frozen input drift '+p)
    return spec


def old_rows():
    for name,h in read(AUTO/'TRAIN-PREDICTIONS.json')['chunks'].items():
        p=AUTO/'predictions'/name
        if sha(p)!=h: raise ValueError('sealed autopsy chunk drift')
        yield name,torch.load(p,mmap=True,weights_only=False)


def rows():
    for name,h in read(OUT/'DATA.json')['chunks'].items():
        p=OUT/'data'/name
        if sha(p)!=h: raise ValueError('new data drift')
        yield from torch.load(p,mmap=True,weights_only=False)


def slot(k):
    if k[0]=='AT': return ('location',k[1])
    if k[0] in ('HOLDS','CONTAINS'): return ('location',k[2])
    if k[0]=='STATE': return ('state',k[1],k[2])
    return ('edge',*k)


def active(s,t): return s['valid_from']<=t and (s['valid_to'] is None or t<s['valid_to'])


def feature_names():
    names=['action/'+a for a in ACTIONS]+['predicate/'+p for p in PREDS]
    names += ['role_present/'+r for r in ROLES]
    names += ['role_equal/'+a+'/'+b for i,a in enumerate(ROLES) for b in ROLES[i+1:]]
    for i in range(4):
        names += [f'arg{i}/present',f'arg{i}/entity']
        names += [f'arg{i}/equals_role/'+r for r in ROLES]
        names += [f'arg{i}/literal/'+v for v in LITERALS]
    names += ['observation/positive','observation/negative','observation/complete_slot',
              'observation/known_true','observation/known_false','observation/unknown',
              'observation/conflict','schedule/key','schedule/current','schedule/next',
              'schedule/any','tick/scaled']
    return names


def public_features(view,keys):
    """Generic bindings and current observations; NO operator/effect construction."""
    ids={e['id'] for e in view['bindings']}
    signs={}
    for r in view['observed_relations']:
        signs.setdefault((r['predicate'],*r['args']),set()).add(bool(r['polarity']))
    complete=set(map(tuple,view['complete_slots']))
    scheduled={}
    for s in view['scheduled_observations']: scheduled.setdefault(tuple(s['key']),[]).append(s)
    n,f,d=len(view['actions']),len(keys),len(feature_names())
    x=np.zeros((n,f,d),np.float32)
    for i,a in enumerate(view['actions']):
        args=a['args'];base=[]
        base += [float(a['type']==v) for v in ACTIONS]
        # Predicate follows the action one-hot, inserted per fact below.
        role=[float(r in args) for r in ROLES]
        equality=[float(a in args and b in args and args[a]==args[b])
                  for j,a in enumerate(ROLES) for b in ROLES[j+1:]]
        for j,k in enumerate(keys):
            v=base+[float(k[0]==p) for p in PREDS]+role+equality
            for b in range(4):
                value=k[b+1] if len(k)>b+1 else None
                v += [float(value is not None),float(value in ids)]
                v += [float(value is not None and r in args and value==args[r]) for r in ROLES]
                if value is not None and value not in ids and value not in LITERALS:
                    raise ValueError('unqualified literal '+str(value))
                v += [float(value==lit) for lit in LITERALS]
            ss=scheduled.get(k,[]);current=any(active(s,view['tick']) for s in ss)
            nxt=any(active(s,view['tick']+1) for s in ss)
            obs=signs.get(k,set());pos=True in obs;neg=False in obs
            closed=slot(k) in complete;conflict=(pos or current) and neg
            true=(pos or current) and not conflict
            false=(neg or (closed and not(pos or current))) and not conflict
            v += list(map(float,(pos,neg,closed,true,false,not(true or false or conflict),
                                 conflict,bool(ss),current,nxt,bool(scheduled))))
            v += [float(view['tick'])/32]
            x[i,j]=v
    if not np.isfinite(x).all(): raise ValueError('nonfinite public features')
    return torch.from_numpy(x)


def categories(y):
    """0 UNCHANGED, 1 ADD, 2 REMOVE, independently actual/operator."""
    y=y.bool().reshape(*y.shape[:-1],2,2)
    if (y[...,0]&y[...,1]).any(): raise ValueError('contradictory gold effect')
    return (y[...,0].long()+2*y[...,1].long()).to(torch.uint8)


def binary(c):
    return np.stack((c[...,0]==1,c[...,0]==2,c[...,1]==1,c[...,1]==2),-1)


class Readout(torch.nn.Module):
    def __init__(self):
        super().__init__()
        self.net=torch.nn.Sequential(torch.nn.Linear(len(feature_names())+128,96),
                  torch.nn.ReLU(),torch.nn.Linear(96,96),torch.nn.ReLU(),torch.nn.Linear(96,6))

    def forward(self,x,z): return self.net(torch.cat((x,z),-1)).reshape(-1,2,3)


def setup():
    torch.set_num_threads(4);torch.manual_seed(271828)
    torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False
    torch.use_deterministic_algorithms(True)
