"""Fresh expanded-bank acquisition; portable loader only, pinned create-only artifacts."""
import sys,json,gzip,hashlib,time,copy,importlib.util
from pathlib import Path
import torch
HERE=Path(__file__).resolve().parent
BANK=Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
OUT=Path('C:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
CACHE=Path('D:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
MODEL=Path('D:/codex-runs/s15-lepori-qwen-0.8b-base-v01/models/Qwen3.5-0.8B-Base')
REVISION='dc7cdfe2ee4154fa7e30f5b51ca41bfa40174e68'
sys.path.insert(0,str(BANK/'source'))
from runtime_loader import batches
from bank2 import sim,facts,refsim
from teacher import observable_clause,compose
def sha(p):
    with Path(p).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def canonical(x):return json.dumps(x,sort_keys=True,separators=(',',':'),ensure_ascii=False)
def digest(x):return hashlib.sha256(canonical(x).encode()).hexdigest()
def read(p):return json.loads(Path(p).read_text(encoding='utf-8-sig'))
def receipt(p,v):
    p=Path(p);p.parent.mkdir(parents=True,exist_ok=True)
    with p.open('x',encoding='utf-8') as f:json.dump(v,f,indent=2,sort_keys=True,allow_nan=False)
def save(p,v):
    if p.exists():raise ValueError('preserve completed tensor '+str(p))
    torch.save(v,p);receipt(p.with_suffix('.json'),{'sha256':sha(p)})
def load(p):
    if sha(p)!=read(p.with_suffix('.json'))['sha256']:raise ValueError('cache drift '+str(p))
    return torch.load(p,mmap=True,weights_only=False)
def bind():
    seal=read(BANK/'RELEASE-SEAL-v03.json');replay=read(BANK/'SEAL-REPLAY-v03.json')
    if replay['status']!='PASS' or replay['seal_sha256']!=sha(BANK/'RELEASE-SEAL-v03.json'):raise ValueError('v03 seal replay binding')
    if digest(seal['files'])!=seal['file_map_sha256']:raise ValueError('release file-map identity')
    for p,h in seal['files'].items():
        if sha(BANK/p)!=h:raise ValueError('v03 artifact drift '+p)
    h=read(BANK/'FRIZZ-HANDOFF-v03.json')
    if h['final_release_seal']!='RELEASE-SEAL-v03.json':raise ValueError('wrong handoff')
    return {'seal_sha256':sha(BANK/'RELEASE-SEAL-v03.json'),'replay_sha256':sha(BANK/'SEAL-REPLAY-v03.json'),
        'release_identity':seal['release_identity'],'corpus_identity':seal['corpus_identity'],'files_verified':len(seal['files'])}
def lock():
    spec=read(OUT/'PREPARATION-SPECIFICATION.json')
    for p,h in spec['sources'].items():
        if sha(HERE/p)!=h:raise ValueError('source drift '+p)
    for p,h in spec['inputs'].items():
        if sha(p)!=h:raise ValueError('input drift '+p)
    return spec
def operator(a,v):
    gates={}
    for g in v['gates']:gates.setdefault(tuple(g['edge']),[]).append(tuple(g['cond']))
    return sim.Act(a,gates)
def observable_status(a,v):
    op=operator(a,v)
    return compose([observable_clause(k,False,v) for k in op.pre]+[observable_clause(k,True,v) for k in op.neg])
def effect_universe(v):
    # Only observable questions, operators, records, goal and schedules; NO teacher union.
    keys={tuple([x['predicate'],*x['args']]) for x in v['observed_relations']+v['fact_queries']}
    keys.update(tuple(s['key']) for s in v['scheduled_observations'])
    keys.add(tuple([v['goal']['predicate'],*v['goal']['args']]))
    for a in v['transition_actions']:
        op=operator(a,v);keys.update(op.add);keys.update(op.rm)
    return sorted(keys)
