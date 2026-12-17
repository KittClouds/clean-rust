"""Independent typed-graph census and candidate selectivity ledger."""
from __future__ import annotations
import collections, hashlib, json, pathlib

ROOT=pathlib.Path(__file__).resolve().parents[1];DATA=ROOT/"data"/"admission-bundle-v01"
def jl(p):return [json.loads(x) for x in p.read_text(encoding="utf-8").splitlines() if x.strip()]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
objects=jl(DATA/"objects.jsonl");relations=jl(DATA/"relationships.jsonl");byid={o["resource_id"]:o for o in objects}
all_counts=collections.Counter();cur=collections.defaultdict(list);stale=0;outside=0;cross_split=0
for e in relations:
    all_counts[e["relation_kind"]]+=1
    a=byid.get(e["from"]["resource_id"]);b=byid.get(e["to"]["resource_id"])
    if not a or not b:outside+=1;continue
    if a["split"]!=b["split"]:cross_split+=1
    if a["revision_id"]!=e["from"]["revision_id"] or b["revision_id"]!=e["to"]["revision_id"]:stale+=1;continue
    if a["access_tier"]==b["access_tier"]=="domain_shared" and a["split"]==b["split"]:
        cur[a["split"]].append(e)

split_report={};eligible_groups={}
for split in ("DEV","SELECT","STRESS"):
    edges=cur[split];adj=collections.defaultdict(list)
    for e in edges:adj[e["from"]["resource_id"]].append(e)
    one=collections.Counter();two=collections.Counter();two_groups=collections.defaultdict(set);twosig=collections.Counter()
    for root,out in adj.items():
        for e in out:
            one[(root,e["relation_kind"])]+=1
            for e2 in adj.get(e["to"]["resource_id"],[]):
                target=e2["to"]["resource_id"]
                if target==root:continue
                sig=(root,e["relation_kind"],e2["relation_kind"])
                two_groups[sig].add(target);twosig[(e["relation_kind"],e2["relation_kind"])]+=1
    one_comp=[len(v) for v in collections.defaultdict(set).values()]
    one_group_map=collections.defaultdict(set)
    for root,out in adj.items():
        for e in out:one_group_map[(root,e["relation_kind"])].add(e["to"]["resource_id"])
    one_sizes=collections.Counter(len(v) for v in one_group_map.values())
    two_sizes=collections.Counter(len(v) for v in two_groups.values())
    indeg=collections.Counter(e["to"]["resource_id"] for e in edges)
    outdeg=collections.Counter(e["from"]["resource_id"] for e in edges)
    def pct(values,p):
        if not values:return 0
        a=sorted(values);return a[min(len(a)-1,int((len(a)-1)*p))]
    split_report[split]={"same_split_current_edges":len(edges),"relation_kind_counts":dict(collections.Counter(e["relation_kind"] for e in edges)),"objects_with_outdegree":len(outdeg),"outdegree_mean":sum(outdeg.values())/max(len(byid),1),"outdegree_p50_nonzero":pct(list(outdeg.values()),.5),"outdegree_p90_nonzero":pct(list(outdeg.values()),.9),"outdegree_max":max(outdeg.values(),default=0),"objects_with_indegree":len(indeg),"indegree_max":max(indeg.values(),default=0),"one_hop_group_size_histogram":dict(sorted(one_sizes.items())),"one_hop_groups_with_multiple_endpoints":sum(n>=2 for n in one_sizes.values()),"two_hop_root_kindpair_size_histogram":dict(sorted(two_sizes.items())),"two_hop_groups_with_multiple_distinct_endpoints":sum(n>=2 for n in two_sizes.values()),"two_hop_candidate_endpoint_total_in_multicandidate_groups":sum(n for n in two_sizes if n>=2),"two_hop_kindpair_path_count":dict((f"{a}->{b}",n) for (a,b),n in sorted(twosig.items()))}
    eligible_groups[split]=[{"root":root,"kind_pair":[k1,k2],"candidate_count":len(targets),"candidate_ids":sorted(targets)} for (root,k1,k2),targets in sorted(two_groups.items()) if len(targets)>1]

frozen=json.loads((ROOT/"data"/"task-manifests"/"WBII-03-W2-TASK-PARTITION-V01.json").read_text(encoding="utf-8"))
report={"schema":"abyss.wild_body_ii.structural_anatomy.v1","campaign":"abyss-wild-body-02-v01","input_sha256":{"objects.jsonl":sha(DATA/"objects.jsonl"),"relationships.jsonl":sha(DATA/"relationships.jsonl")},"census":{"objects":len(objects),"typed_relations":len(relations),"relation_kind_counts":dict(all_counts),"unknown_relation_endpoints":outside,"cross_split_relations":cross_split,"stale_endpoint_revision_relations":stale,"edge_domain":"Only relation endpoints matching admitted current object revisions in the same pre-frozen split enter the graph used for W2 tasks."},"per_split":split_report,"multi_candidate_two_hop_groups":eligible_groups,"frozen_task_ids":[t["task_id"] for t in frozen["tasks"]],"typed_path_semantics":"Recorded connectivity and relation-kind composition only; not entailment, authority, or an unrestricted path claim."}
out=ROOT/"results"/"WBII-PE-D05-STRUCTURAL-ANATOMY-ATLAS-V01.json";out.write_text(json.dumps(report,sort_keys=True,indent=2)+"\n",encoding="utf-8")
print(json.dumps({"output":str(out),"objects":len(objects),"relations":len(relations),"split_groups":{s:len(x) for s,x in eligible_groups.items()},"unmatched_endpoints":outside,"stale":stale},sort_keys=True))
