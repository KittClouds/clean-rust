import collections, json, pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1] / "data" / "admission-bundle-v01"
def rows(name):
    with (ROOT / name).open(encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]

objects = rows("objects.jsonl")
rels = rows("relationships.jsonl")
revisions = rows("revisions.jsonl")
transitions = rows("revision_transitions.jsonl")
print("objects", len(objects), "relations", len(rels), "revisions", len(revisions), "transitions", len(transitions))
print("object fields", sorted(objects[0]))
for k in sorted(objects[0]):
    v=objects[0][k]
    if isinstance(v,(dict,list)): print("object sample",k,json.dumps(v,ensure_ascii=False)[:800])
    else: print("object sample",k,repr(v))
print("split counts", collections.Counter(o.get("split") for o in objects))
print("rel kinds", collections.Counter(r["relation_kind"] for r in rels))
print("relation sample", json.dumps(rels[0],ensure_ascii=False))
print("revision fields", sorted(revisions[0]))
print("revision sample",json.dumps(revisions[0],ensure_ascii=False)[:1200])
print("transition fields", sorted(transitions[0]))
print("transition sample",json.dumps(transitions[0],ensure_ascii=False)[:1200])
for name in ["vectors_manifest.jsonl", "w1_query_vectors_manifest.json"]:
    p=ROOT/"vectors"/name
    if p.suffix==".jsonl":
        x=[json.loads(z) for z in p.read_text(encoding="utf-8").splitlines() if z.strip()]
        print(name,len(x),sorted(x[0]),json.dumps(x[0])[:700])
    else:
        x=json.loads(p.read_text(encoding="utf-8"));print(name,json.dumps(x,ensure_ascii=False)[:3000])

vec={o["resource_id"]:o for o in objects}
for split in ["DEV","SELECT","STRESS"]:
    es=[]
    for r in rels:
        a=vec.get(r["from"]["resource_id"]); b=vec.get(r["to"]["resource_id"])
        if a and b and a.get("split")==split and b.get("split")==split and a.get("revision_id")==r["from"]["revision_id"] and b.get("revision_id")==r["to"]["revision_id"]:
            es.append(r)
    adj=collections.defaultdict(list)
    for e in es: adj[e["from"]["resource_id"]].append(e)
    paths=collections.Counter()
    path_examples={}
    for a, out in adj.items():
        for e1 in out:
            for e2 in adj.get(e1["to"]["resource_id"],[]):
                if e2["to"]["resource_id"]!=a:
                    sig=(e1["relation_kind"],e2["relation_kind"])
                    paths[sig]+=1
                    path_examples.setdefault(sig,[]).append((a,e1["to"]["resource_id"],e2["to"]["resource_id"]))
    print(split,"current same-split edges",len(es),"2hop signatures",len(paths),">=2 paths",sum(n>=2 for n in paths.values()),"max paths",max(paths.values(),default=0))
    print("largest",[(x,n) for x,n in paths.most_common(10)])
