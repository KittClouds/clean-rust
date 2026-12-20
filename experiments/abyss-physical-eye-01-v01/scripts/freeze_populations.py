import hashlib, json, random, struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "frozen"
POPULATIONS = {
    "DEV": (128, 2026121301, 4096),
    "SELECT": (1024, 2026121302, 8192),
    "STRESS": (4096, 2026121303, 8192),
}
FAMILIES = ("contiguous", "clustered", "uniform", "strided", "task_groups", "crossed", "mixed", "drift", "read_update_conflict", "duplicates", "conditional")


def make_request(rng, n, family, i):
    k = max(1, min(n, 1 + ((i * 17 + 3) % max(2, n // 8))))
    if family == "contiguous":
        start = rng.randrange(max(1, n-k+1)); return list(range(start, start+k))
    if family == "clustered":
        start = rng.randrange(n); return sorted({(start + rng.randrange(max(2, k//4+1))) % n for _ in range(k)}) or [start]
    if family == "uniform": return sorted(rng.sample(range(n), k))
    if family == "strided":
        stride = max(2, n // max(1, k)); start = rng.randrange(min(stride, n)); return sorted({(start+j*stride) % n for j in range(k)})
    if family == "task_groups":
        width=max(1,n//16); group=(i%16)*width; return sorted({min(n-1,group+rng.randrange(width)) for _ in range(k)})
    if family == "crossed":
        parity=i%2; pool=[x for x in range(n) if (x//max(1,n//32))%2==parity]; return sorted(rng.sample(pool,min(k,len(pool))))
    if family == "mixed":
        a=make_request(rng,n,"clustered",i); b=make_request(rng,n,"uniform",i+7); return sorted(set(a[:max(1,k//2)]+b[:max(1,k//2)]))
    if family == "drift":
        half=max(1,n//2); return sorted(rng.sample(range(half,n) if i%2 else range(half),min(k,half)))
    if family == "read_update_conflict":
        base=(i%2)*max(1,n//2); width=max(1,n//2); return sorted({base+rng.randrange(width) for _ in range(k)})
    if family == "duplicates":
        values=make_request(rng,n,"uniform",i); return values + values[:max(1,len(values)//3)]
    if family == "conditional":
        root=i%max(1,n//8); return [root, (root+n//3)%n, (root+2*n//3)%n][:k]
    raise ValueError(family)


def freeze(name, spec):
    n, seed, request_count = spec; rng=random.Random(seed); rows=[]
    per_family=request_count//len(FAMILIES)
    for fam in FAMILIES:
        for j in range(per_family):
            rows.append({"request_id":f"{name}-{fam}-{j:05d}","family":fam,"task_id":f"task-{j%32:03d}","mode":"update" if fam=="read_update_conflict" and j%2 else "read","items":make_request(rng,n,fam,j)})
    blob=json.dumps({"population":name,"seed":seed,"objects":n,"requests":rows},sort_keys=True,separators=(",",":"),ensure_ascii=True).encode()
    path=OUT/f"pe-{name.lower()}-v01.json"; path.write_bytes(blob)
    return {"population":name,"seed":seed,"objects":n,"requests":len(rows),"families":list(FAMILIES),"path":str(path.relative_to(ROOT)).replace("\\","/"),"bytes":len(blob),"sha256":hashlib.sha256(blob).hexdigest()}


def main():
    OUT.mkdir(parents=True,exist_ok=True)
    frozen=[freeze(k,v) for k,v in POPULATIONS.items()]
    manifest={"schema":"abyss.physical_eye.population_manifest.v1","campaign":"abyss-physical-eye-01-v01","frozen_before_candidate_selection":True,"generator":"scripts/freeze_populations.py","generator_seed_map":{k:v[1] for k,v in POPULATIONS.items()},"families":list(FAMILIES),"populations":frozen,"training_policy":"DEV only; SELECT may select frozen policy; STRESS/drift never train or select"}
    payload=json.dumps(manifest,sort_keys=True,indent=2).encode(); (ROOT/"PE-02-POPULATION-MANIFEST-V01.json").write_bytes(payload+b"\n")
    print(json.dumps({"manifest":"PE-02-POPULATION-MANIFEST-V01.json","sha256":hashlib.sha256(payload+b"\n").hexdigest(),"populations":frozen},indent=2))

if __name__ == "__main__": main()
