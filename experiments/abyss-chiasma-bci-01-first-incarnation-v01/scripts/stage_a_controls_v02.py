from __future__ import annotations
import hashlib, itertools, json, random
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
SEED_ROOT=20261216
OPS={
    "a":{"next":[1,0,2,3],"receipt":[0,0,0,1]},
    "b":{"next":[2,3,2,2],"receipt":[1,1,0,1]},
}
VERDICT=[0,0,0,1]
NAMES=["A","B","C","D"]
ALL_STATES=[frozenset(i for i in range(4) if mask&(1<<i)) for mask in range(16)]

def step(cell,op,r):
    spec=OPS[op]
    return frozenset(spec["next"][x] for x in cell if spec["receipt"][x]==r)

def label(cell): return tuple(sorted({VERDICT[x] for x in cell}))
def fmt(cell): return "".join(NAMES[x] for x in sorted(cell)) or "EMPTY"
def partition_refinement(states):
    labels={s:label(s) for s in states}
    values={v:i for i,v in enumerate(sorted(set(labels.values())))}
    part={s:values[labels[s]] for s in states}
    while True:
        sigs={s:(labels[s],tuple(part[step(s,a,r)] for a in OPS for r in (0,1))) for s in states}
        keys={v:i for i,v in enumerate(sorted(set(sigs.values()),key=repr))}
        new={s:keys[sigs[s]] for s in states}
        if all(new[s]==part[s] for s in states): return new
        # Part IDs may be renamed while classes stay equal; compare equivalence relations.
        if all((part[x]==part[y])==(new[x]==new[y]) for x in states for y in states): return new
        part=new

def incompatibility():
    bad={(x,y) for x in range(4) for y in range(x+1,4) if VERDICT[x]!=VERDICT[y]}
    changed=True
    while changed:
        changed=False
        for x in range(4):
            for y in range(x+1,4):
                if (x,y) in bad: continue
                for a,spec in OPS.items():
                    if spec["receipt"][x]==spec["receipt"][y]:
                        u,v=spec["next"][x],spec["next"][y]
                        pair=(min(u,v),max(u,v))
                        if u!=v and pair in bad:
                            bad.add((x,y)); changed=True; break
    return bad

def color_number(edges,n):
    for k in range(1,n+1):
        for colors in itertools.product(range(k),repeat=n):
            if all(colors[x]!=colors[y] for x,y in edges): return k
    return n

def set_partitions(items):
    if not items:
        yield []
        return
    first=items[0]
    for rest in set_partitions(items[1:]):
        yield [{first},*map(set,rest)]
        for i in range(len(rest)):
            nxt=[set(x) for x in rest]; nxt[i].add(first); yield nxt

def partition_is_closed(blocks,bad):
    for block in blocks:
        if any((min(x,y),max(x,y)) in bad for x,y in itertools.combinations(block,2)): return False
        for a in OPS:
            for r in (0,1):
                succ=step(frozenset(block),a,r)
                if succ and not any(succ<=target for target in blocks): return False
    return True

def reachable_initial():
    initials=[frozenset({0,2}),frozenset({1,2}),frozenset({3})]
    seen=set(initials); queue=list(initials)
    while queue:
        h=queue.pop(0)
        for a in OPS:
            for r in (0,1):
                s=step(h,a,r)
                if s not in seen: seen.add(s); queue.append(s)
    return initials,seen

def rng_for(label):
    seed=int.from_bytes(hashlib.sha256(f"{SEED_ROOT}:{label}".encode()).digest()[:8],"big")
    return random.Random(seed)

def structured(i):
    rng=rng_for(f"explicit-structured-{i}")
    n=8; typ=i%8
    ident=list(range(n)); cycle=ident[1:]+ident[:1]
    if typ==0: an,bn=cycle,ident
    elif typ==1: an,bn=[x//2*2 for x in ident],cycle
    elif typ==2: an,bn=[7-x for x in ident],[(x+4)%n for x in ident]
    elif typ==3: an,bn=[0]*n,cycle
    elif typ==4: an,bn=[(x+2)%n for x in ident],[x^1 for x in ident]
    elif typ==5: an,bn=[x%4 for x in ident],[x//2*2 for x in ident]
    elif typ==6: an,bn=[(x*3)%n for x in ident],[(x*5)%n for x in ident]
    else: an,bn=cycle,[(x+3)%n for x in ident]
    # Fix the deliberately compact permutation template above into total maps.
    if len(an)!=n: an=[(x*3)%n for x in ident]
    if len(bn)!=n: bn=[(x*5)%n for x in ident]
    return {"id":f"explicit-structured-{i:02d}","stratum":"structured","world_count":n,"verdict":[rng.randrange(2) for _ in ident],"operations":{"a":{"next":an,"receipt":[(x%2) for x in ident]},"b":{"next":bn,"receipt":[((x//2+i)%2) for x in ident]}}}

def random_model(i):
    rng=rng_for(f"explicit-random-{i}"); n=8
    return {"id":f"explicit-random-{i:02d}","stratum":"random","world_count":n,"verdict":[rng.randrange(2) for _ in range(n)],"operations":{a:{"next":[rng.randrange(n) for _ in range(n)],"receipt":[rng.randrange(2) for _ in range(n)]} for a in ("a","b")}}

def rotating_controls():
    rows=[]
    for n in range(2,9):
        traces=[tuple(1 if (i+t)%n==0 else 0 for t in range(n)) for i in range(n)]
        signatures=set()
        for mask in range(1<<n):
            language=tuple(sorted(traces[i] for i in range(n) if mask&(1<<i)))
            signatures.add(language)
        rows.append({"world_count":n,"feasible_cells":1<<n,"distinct_receipt_languages":len(signatures),"all_subsets_distinguished":len(signatures)==(1<<n),"periodic_traces":[list(x) for x in traces]})
    return rows

def write_new(path,obj):
    path.parent.mkdir(parents=True,exist_ok=True)
    with path.open("x",encoding="utf-8",newline="\n") as f: json.dump(obj,f,indent=2); f.write("\n")

def main():
    bad=incompatibility()
    chromatic=color_number(bad,4)
    partitions=[p for p in set_partitions(list(range(4))) if partition_is_closed(p,bad)]
    min_blocks=min(map(len,partitions))
    cover=[{0,2},{1,2},{3}]
    assert chromatic==3
    assert min_blocks==4
    assert all(not any((min(x,y),max(x,y)) in bad for x,y in itertools.combinations(k,2)) for k in cover)
    assert partition_is_closed(cover,bad)
    initials,reachable=reachable_initial()
    assert {fmt(s) for s in reachable}=={"AC","BC","D","C","EMPTY"}
    expected={"AC":["BC","EMPTY","C","C"],"BC":["AC","EMPTY","C","D"],"D":["EMPTY","D","EMPTY","C"],"C":["C","EMPTY","C","EMPTY"],"EMPTY":["EMPTY","EMPTY","EMPTY","EMPTY"]}
    order=["a0","a1","b0","b1"]
    transitions={fmt(s):[fmt(step(s,a,int(r))) for a,r in (("a",0),("a",1),("b",0),("b",1))] for s in reachable}
    assert transitions==expected
    exact=step(step(frozenset({0,2}),"b",1),"b",1)
    assert not exact
    for region in cover:
        if 2 in region: assert step(frozenset(region),"b",1)
    q=partition_refinement(ALL_STATES)
    full_quotient=len(set(q.values()))
    assert full_quotient==16
    four={"schema":"CHIASMA-BCI01-FOUR-WORLD-INHERITANCE-RECEIPT-V01","conflict_edges":[[NAMES[x],NAMES[y]] for x,y in sorted(bad)],"conflict_graph_chromatic_number":chromatic,"minimum_closed_disjoint_world_partition_blocks":min_blocks,"compatible_cover":[fmt(frozenset(x)) for x in cover],"restricted_initializations":[fmt(x) for x in initials],"reachable_feasible_cells":[fmt(s) for s in sorted(reachable,key=lambda x:(len(x),tuple(x)))],"reachable_transition_order":order,"reachable_transitions":transitions,"full_powerset_quotient_classes":full_quotient,"cover_legality_control":{"exact_after_AC_b1":"C","exact_after_next_b1":"EMPTY","cover_extensions_after_first_b1":[fmt(frozenset(x)) for x in cover if 2 in x],"each_cover_extension_accepts_next_b1":True}}
    models=[structured(i) for i in range(32)]+[random_model(i) for i in range(32)]
    for m in models:
        assert m["world_count"]==8 and len(m["verdict"])==8
        for op in m["operations"].values(): assert len(op["next"])==8 and len(op["receipt"])==8 and all(0<=x<8 for x in op["next"]) and all(x in (0,1) for x in op["receipt"])
    rotations=rotating_controls()
    assert all(x["all_subsets_distinguished"] for x in rotations)
    data={"schema":"CHIASMA-BCI01-EXPLICIT-POPULATION-V01","seed_root":SEED_ROOT,"generation":"sha256-derived independent per-model seeds; frozen before candidate evaluation","models":models}
    rot={"schema":"CHIASMA-BCI01-ROTATING-EYE-CONTROLS-V01","seed_root":SEED_ROOT,"task":"constant verdict 0","receipt":"1 iff current world index is 0","operation":"cyclic successor","families":rotations}
    write_new(ROOT/"results"/"FOUR-WORLD-INHERITANCE-RECEIPT-V01.json",four)
    write_new(ROOT/"data"/"FROZEN-EXPLICIT-MODELS-V01.json",data)
    write_new(ROOT/"data"/"ROTATING-EYE-CONTROLS-V01.json",rot)
    pop={"schema":"CHIASMA-BCI01-FROZEN-POPULATION-MANIFEST-V01","seed_root":SEED_ROOT,"candidate_evaluation_started":False,"explicit":{"file":"data/FROZEN-EXPLICIT-MODELS-V01.json","models":64,"worlds_per_model":8,"feasible_cells_per_model":256,"strata":{"structured":32,"random":32}},"rotating_eye":{"file":"data/ROTATING-EYE-CONTROLS-V01.json","world_counts":[2,3,4,5,6,7,8],"feasible_cells_total":sum(1<<n for n in range(2,9)),"all_subset_languages_distinguished":True},"optional_arms":{"symbolic":"not frozen: exact alternative-body executable references unavailable; optional arm remains isolated","geometric":"not frozen: exact alternative-body executable references unavailable; optional arm remains isolated"}}
    write_new(ROOT/"results"/"FROZEN-POPULATION-MANIFEST-V01.json",pop)
    print(json.dumps({"four_world":four,"explicit_models":64,"feasible_cells":64*256,"rotating_families":rotations,"candidate_evaluation_started":False},indent=2))
if __name__=="__main__": main()

