import hashlib,json,random
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'data'/'frozen'
FAMILIES=('contiguous','clustered','uniform','strided','task_groups','crossed','mixed','drift','read_update_conflict','duplicates','conditional')

def request(rng,n,family,i,max_k=None):
    upper=max(2,n//8) if max_k is None else max_k
    k=max(1,min(n,1+((i*17+3)%upper)))
    if family=='contiguous':
        a=rng.randrange(max(1,n-k+1));return list(range(a,a+k))
    if family=='clustered':
        a=rng.randrange(n);return sorted({(a+rng.randrange(max(2,k//4+1)))%n for _ in range(k)}) or [a]
    if family=='uniform':return sorted(rng.sample(range(n),k))
    if family=='strided':
        stride=max(2,n//max(1,k));a=rng.randrange(min(stride,n));return sorted({(a+j*stride)%n for j in range(k)})
    if family=='task_groups':
        width=max(1,n//16);a=(i%16)*width;return sorted({min(n-1,a+rng.randrange(width)) for _ in range(k)})
    if family=='crossed':
        parity=i%2;pool=[x for x in range(n) if (x//max(1,n//32))%2==parity];return sorted(rng.sample(pool,min(k,len(pool))))
    if family=='mixed':
        a=request(rng,n,'clustered',i,max_k);b=request(rng,n,'uniform',i+9,max_k);return sorted(set(a[:max(1,k//2)]+b[:max(1,k//2)]))
    if family=='drift':
        half=max(1,n//2);pool=range(half,n) if i%2 else range(half);return sorted(rng.sample(pool,min(k,half)))
    if family=='read_update_conflict':
        half=max(1,n//2);base=(i%2)*half;return sorted({base+rng.randrange(half) for _ in range(k)})
    if family=='duplicates':
        a=request(rng,n,'uniform',i,max_k);return a+a[:max(1,len(a)//3)]
    if family=='conditional':
        a=i%max(1,n//8);return [a,(a+n//3)%n,(a+2*n//3)%n][:k]
    raise ValueError(family)

def make(name,n,seed,per_family,max_k=None):
    rng=random.Random(seed);rows=[]
    for fam in FAMILIES:
        for j in range(per_family):
            rows.append({'request_id':f'{name}-{fam}-{j:04d}','family':fam,'task_id':f'task-{j%32:03d}','mode':'update' if fam=='read_update_conflict' and j%2 else 'read','items':request(rng,n,fam,j,max_k)})
    b=json.dumps({'population':name,'seed':seed,'objects':n,'requests':rows},sort_keys=True,separators=(',',':')).encode()
    path=OUT/(name.lower().replace('_','-')+'-v01.json');path.write_bytes(b)
    return {'population':name,'objects':n,'requests':len(rows),'seed':seed,'families':list(FAMILIES),'path':str(path.relative_to(ROOT)).replace('\\','/'),'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest()}

def main():
    OUT.mkdir(parents=True,exist_ok=True)
    parent=(ROOT/'PE-02-POPULATION-MANIFEST-V01.json').read_bytes()
    cohort=[make('DEV_MATCHED',4096,20261213111,128),make('SELECT_MATCHED',4096,20261213112,128),make('STRESS_MATCHED',4096,20261213113,128)]
    scales=[make(f'SCALE_{n}',n,20261213200+n,16,64) for n in (128,1024,4096,16384)]
    doc={'schema':'abyss.physical_eye.population_manifest.v2','campaign':'abyss-physical-eye-01-v01','parent_manifest_sha256':hashlib.sha256(parent).hexdigest(),'frozen_before_candidate_evaluation':True,'matched_holdout_cohort':{'objects':4096,'dev_only_training':True,'select_may_choose_frozen_policy':True,'stress_never_trains_or_selects':True},'families':list(FAMILIES),'populations':cohort+scales}
    data=json.dumps(doc,sort_keys=True,indent=2).encode()+b'\n';(ROOT/'PE-02-POPULATION-MANIFEST-V02.json').write_bytes(data)
    print(json.dumps({'manifest':'PE-02-POPULATION-MANIFEST-V02.json','sha256':hashlib.sha256(data).hexdigest(),'populations':cohort+scales},indent=2))
if __name__=='__main__':main()
