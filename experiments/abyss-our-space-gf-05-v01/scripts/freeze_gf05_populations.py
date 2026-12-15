from pathlib import Path
import json, random, hashlib, sys

ROOT=Path(__file__).resolve().parents[1]
VERSION=sys.argv[1] if len(sys.argv)>1 else "V01"
if VERSION not in {"V01","V02","V03"}: raise SystemExit("version must be V01, V02 or V03")
OUT=ROOT/({"V01":"data/gf05-frozen","V02":"data/gf05-frozen-v02","V03":"data/gf05-frozen-v03"}[VERSION])
MANIFEST=ROOT/f"POPULATION-MANIFEST-GF05-{VERSION}.json"
BASE_SEED=0xAB550500+({"V01":0,"V02":0x200000,"V03":0x400000}[VERSION])
REVISION_NOTE={
    "V01":"initial freeze; later refused because some decrease records were no-ops at zero weight",
    "V02":"corrected zero-weight no-op decreases; storage locality labels were later found not to yield the required hotset contrast",
    "V03":"new seed freeze with strict edge decreases and an eight-page hotset paired against dispersed random-page updates",
}[VERSION]
MAX_FILE=8*1024*1024
MAX_TOTAL=64*1024*1024
def stable_write(name,obj):
    data=(json.dumps(obj,sort_keys=True,separators=(",",":"),ensure_ascii=True)+"\n").encode()
    if len(data)>MAX_FILE: raise ValueError(f"per-file resource gate: {name}: {len(data)}")
    (OUT/name).write_bytes(data)
def edges_for(kind,n,rng):
    es={}
    def put(u,v,w): es[(u,v)]=w
    if kind=="chain":
        for u in range(n-1): put(u,u+1,1)
    elif kind=="star":
        for v in range(1,n): put(0,v,1)
    elif kind=="sparse_dag":
        for u in range(n):
            for v in range(u+1,n):
                if rng.random()<0.025: put(u,v,rng.randint(1,9))
        for u in range(n-1): put(u,u+1,rng.randint(1,4))
    elif kind=="diamond_chain":
        u=0
        while u+3<n:
            put(u,u+1,1);put(u,u+2,1);put(u+1,u+3,1);put(u+2,u+3,1);u+=3
        for x in range(u,n-1): put(x,x+1,1)
    elif kind=="zero_scc_disconnected":
        for start in range(0,n-8,16):
            for u in range(start,start+8): put(u,start+(u-start+1)%8,0)
            if start+8<n: put(start+7,start+8,1)
        for u in range(1,n-1,31): put(u,u+1,1)
    elif kind=="cyclic_sparse":
        for u in range(n): put(u,(u+1)%n,rng.randint(0,4))
        for _ in range(n//2):
            u=rng.randrange(n);v=rng.randrange(n)
            if u!=v: put(u,v,rng.randint(0,9))
    else: raise ValueError(kind)
    return es
def graph_mutations(kind,n,seed,initial):
    rng=random.Random(seed^0x5A17)
    es=dict(initial); rows=[]
    for step in range(16):
        options=[]
        if len(es)<n*n-n: options.append("insert")
        if es: options.extend(["delete","increase"])
        if any(w>0 for w in es.values()): options.append("decrease")
        op=options[rng.randrange(len(options))]
        if op=="insert":
            for _ in range(1000):
                u=rng.randrange(n);v=rng.randrange(n)
                if u!=v and (u,v) not in es: break
            w=rng.randint(0,12); es[(u,v)]=w
            before=None;after=w
        else:
            choices=list(es) if op!="decrease" else [edge for edge,w in es.items() if w>0]
            u,v=rng.choice(choices);before=es[(u,v)]
            if op=="delete": after=None;del es[(u,v)]
            elif op=="increase": after=before+rng.randint(1,5);es[(u,v)]=after
            else:
                after=before-rng.randint(1,min(5,before));es[(u,v)]=after
        rows.append({"step":step,"kind":op,"u":u,"v":v,"before":before,"after":after,"complete":True})
    return rows
def main():
    OUT.mkdir(parents=True,exist_ok=True)
    if any(OUT.iterdir()): raise RuntimeError("refusing to overwrite frozen GF05 population data")
    roles=[("DEV",32,128),("SELECT",128,1024),("STRESS",256,16384)]
    graph_families=["chain","star","sparse_dag","diamond_chain","zero_scc_disconnected","cyclic_sparse"]
    manifest={"schema":"abyss.gf05.population-manifest.v1","campaign":"abyss-our-space-gf-05-v01","population_revision":VERSION,"revision_note":REVISION_NOTE,"freeze_stage":"before evaluation of this population revision and before terminal candidate selection","generator":"scripts/freeze_gf05_populations.py","seed_rule":f"base 0x{BASE_SEED:08X} + role_index*4096 + family_index*128 + modality_index","fixtures":[],"contracts":{"graph":"directed weighted graph with one edge per ordered pair; weights 0..2^32-1; reachability uses adjacency independent of weight; shortest path uses nonnegative weights; ties by vertex ID","ranking":"exact i128 dot over i8 coordinates; score descending then stable identity ascending; changed candidate set and queries explicit","storage":"immutable byte payload partitioned into fixed-size pages; V03 pairs an eight-page hotset with dispersed random-page edits; accounting modeled and actual bytes/timings reported separately","generation":"content, computational and authority identities are separate; mutation receipts bind parent and complete ordered delta"}}
    total=0
    for ri,(role,gn,rn) in enumerate(roles):
        for fi,kind in enumerate(graph_families):
            seed=BASE_SEED+ri*4096+fi*128
            rng=random.Random(seed)
            es=edges_for(kind,gn,rng)
            fname=f"graph-{role.lower()}-{kind}.json"
            obj={"schema":"gf05.graph.fixture.v1","role":role,"family":kind,"seed":seed,"vertex_count":gn,"mapping":[f"{role}:v{i:05d}" for i in range(gn)],"edges":[[u,v,w] for (u,v),w in sorted(es.items())],"mutation_trace":graph_mutations(kind,gn,seed,es),"expected_contract":{"direction":"directed","weight_domain":"nonnegative u32","reachability":"exact boolean","distance":"exact checked u64 with infinity","mapping_mutations":"fixed-universe arms refuse or reconstruct"}}
            stable_write(fname,obj);total+=(OUT/fname).stat().st_size
            manifest["fixtures"].append({"path":fname,"role":role,"family":kind,"seed":seed,"vertices":gn,"edges":len(es),"bytes":(OUT/fname).stat().st_size,"sha256":hashlib.sha256((OUT/fname).read_bytes()).hexdigest()})
        seed=BASE_SEED+ri*4096+0x700
        rng=random.Random(seed)
        d=64
        vectors=[[rng.randint(-127,127) for _ in range(d)] for _ in range(rn)]
        queries=[[rng.randint(-127,127) for _ in range(d)] for _ in range(2)]
        if role=="DEV":
            vectors[1]=vectors[0].copy()
        if role=="STRESS":
            for i in range(min(64,rn)): vectors[i]=[127]*d
        edits=[]
        count=16 if role=="DEV" else 64
        for step in range(count):
            idx=(step if role=="DEV" else (step%32 if role=="SELECT" else step%128))
            qidx=step%len(queries)
            if role=="STRESS" and step<48:
                vv=[127]*d
            elif role=="STRESS" and step<56:
                vv=[-127]*d
            else:
                vv=[rng.randint(-127,127) for _ in range(d)]
            edits.append({"step":step,"candidate_id":idx,"query_id":qidx,"new_vector":vv,"complete":True})
        fname=f"ranking-{role.lower()}.json"
        obj={"schema":"gf05.ranking.fixture.v1","role":role,"family":["ordinary","localized_ties","adversarial_drift"][ri],"seed":seed,"dimension":d,"candidate_ids":[f"c{i:05d}" for i in range(rn)],"vectors":vectors,"queries":queries,"mutation_trace":edits,"topk":10,"reserve":16,"expected_contract":{"arithmetic":"exact mathematical integer dot","ordering":"score descending then canonical candidate ID ascending","membership_order_score_evidence":"distinct requested outputs","changed_identity_set":"cumulative distinct IDs since anchor"}}
        stable_write(fname,obj);total+=(OUT/fname).stat().st_size
        manifest["fixtures"].append({"path":fname,"role":role,"family":obj["family"],"seed":seed,"objects":rn,"dimension":d,"mutations":count,"bytes":(OUT/fname).stat().st_size,"sha256":hashlib.sha256((OUT/fname).read_bytes()).hexdigest()})
        seed=BASE_SEED+ri*4096+0x900
        rng=random.Random(seed)
        size=[128*1024,512*1024,1024*1024][ri]
        blob=bytes(rng.randrange(256) for _ in range(size))
        edits=[]
        for step in range(256):
            page_count=size//4096
            if step%2:
                page=rng.randrange(page_count);start=page*4096+rng.randrange(4096);length=min(rng.randint(1,64),size-start)
            else:
                hotset=min(8,page_count);page=(step//2)%hotset;start=page*4096+rng.randrange(4096);length=min(rng.randint(1,64),size-start)
            edits.append({"step":step,"offset":start,"length":length,"pattern":"clustered" if step%2==0 else "dispersed"})
        fname=f"storage-{role.lower()}.bin"
        (OUT/fname).write_bytes(blob);total+=size
        manifest["fixtures"].append({"path":fname,"role":role,"family":"paired_clustered_dispersed","seed":seed,"payload_bytes":size,"mutations":len(edits),"edits":edits,"bytes":size,"sha256":hashlib.sha256(blob).hexdigest()})
    dep={"schema":"gf05.dependency.fixture.v1","records":[{"case":"identical source different config","source":"a1","config_before":"f1","config_after":"f2"},{"case":"dependency resolution changed","source":"a1","dependency_before":"sym@r1=missing","dependency_after":"sym@r2=present:0","output_equal":True},{"case":"dependency value changed","source":"a1","dependency_before":"sym@r1=present:2","dependency_after":"sym@r2=present:3","output_equal":False},{"case":"evidence changed output equal","source":"a1","evidence_before":"e1","evidence_after":"e2","output_equal":True},{"case":"permission revoked","permission_before":"granted","permission_after":"denied"},{"case":"witness replaced equal distance","old_witness":"s-a-t","new_witness":"s-b-t","distance_equal":True}]}
    stable_write("dependency-controls.json",dep);total+=(OUT/"dependency-controls.json").stat().st_size
    manifest["fixtures"].append({"path":"dependency-controls.json","role":"ALL","family":"branch_and_evidence_controls","bytes":(OUT/"dependency-controls.json").stat().st_size,"sha256":hashlib.sha256((OUT/"dependency-controls.json").read_bytes()).hexdigest()})
    if total>MAX_TOTAL: raise ValueError(f"aggregate resource gate: {total} > {MAX_TOTAL}")
    manifest["total_frozen_bytes"]=total
    manifest["fixture_count"]=len(manifest["fixtures"])
    MANIFEST.write_text(json.dumps(manifest,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({"fixtures":len(manifest["fixtures"]),"frozen_bytes":total,"manifest":str(MANIFEST)}))
if __name__=="__main__": main()

