"""Independent Python parity and source-custody verifier for WB-II."""
from __future__ import annotations

import hashlib, json, math, mmap, os, pathlib, struct, time
from collections import Counter, defaultdict
import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "admission-bundle-v01"
RESULT = ROOT / "results" / "WBII-RUST-EXECUTION-V01.json"
OUT = ROOT / "results" / "WBII-INDEPENDENT-PARITY-V01.json"

def readj(path): return json.loads(path.read_text(encoding="utf-8"))
def jsonl(path): return [json.loads(x) for x in path.read_text(encoding="utf-8").splitlines() if x.strip()]
def sha(path):
    h=hashlib.sha256()
    with path.open("rb") as f:
        for b in iter(lambda:f.read(1<<20),b""): h.update(b)
    return h.hexdigest()
def f32s(path):
    raw=path.read_bytes()
    if len(raw)%4: raise ValueError("unaligned f32 file")
    return struct.unpack("<"+"f"*(len(raw)//4),raw)

t0=time.perf_counter_ns()
bundle=readj(DATA/"SHA256-MANIFEST.json")
expected=bundle["files"]
actual={str(p.relative_to(DATA)).replace("\\","/"):p for p in DATA.rglob("*") if p.is_file() and p.name!="SHA256-MANIFEST.json"}
hash_errors=[]
for rel,info in expected.items():
    p=actual.get(rel)
    if p is None: hash_errors.append({"path":rel,"error":"missing"}); continue
    if p.stat().st_size!=info["bytes"] or sha(p)!=info["sha256"]:
        hash_errors.append({"path":rel,"error":"length_or_sha256_mismatch"})
extra=sorted(set(actual)-set(expected))

objs=jsonl(DATA/"objects.jsonl"); rels=jsonl(DATA/"relationships.jsonl")
revisions=jsonl(DATA/"revisions.jsonl"); transitions=jsonl(DATA/"revision_transitions.jsonl")
byid={o["resource_id"]:o for o in objs}
split_counts=Counter(o["split"] for o in objs)
edge_counts=Counter(); adj=defaultdict(list); current_edges=[]
for e in rels:
    a=byid.get(e["from"]["resource_id"]); b=byid.get(e["to"]["resource_id"])
    if a and b and a["access_tier"]==b["access_tier"]=="domain_shared" and a["split"]==b["split"] and a["revision_id"]==e["from"]["revision_id"] and b["revision_id"]==e["to"]["revision_id"]:
        current_edges.append(e); edge_counts[e["relation_kind"]]+=1; adj[a["resource_id"]].append(e)

vector_manifest=jsonl(DATA/"vectors"/"vectors_manifest.jsonl")
if len(vector_manifest)!=len(objs): raise ValueError("vector manifest row count")
for i,(v,o) in enumerate(zip(vector_manifest,objs)):
    if (v["row_index"],v["domain_id"],v["local_id"],v["revision_id"],v["payload_sha256"]) != (i,o["domain_id"],o["local_id"],o["revision_id"],o["payload_sha256"]):
        raise ValueError(f"vector identity/source mismatch at row {i}")
vectors=f32s(DATA/"vectors"/"vectors_f32.bin")
dim=768; n=len(objs)
if len(vectors)!=n*dim: raise ValueError("vector slab shape")
vectors_np=np.fromfile(DATA/"vectors"/"vectors_f32.bin",dtype="<f4").reshape(n,dim)
qmeta=readj(DATA/"vectors"/"w1_query_vectors_manifest.json")
queries=f32s(DATA/"vectors"/"w1_query_vectors_f32.bin")
queries_np=np.fromfile(DATA/"vectors"/"w1_query_vectors_f32.bin",dtype="<f4").reshape(len(qmeta),dim)
if len(qmeta)!=12 or len(queries)!=len(qmeta)*dim: raise ValueError("query slab shape")

def dot(row,q):
    off=row*dim
    # Products of binary32 operands are exactly representable in binary64;
    # fsum provides the independently rounded sum of those exact products.
    return math.fsum(float(vectors[off+j])*float(q[j]) for j in range(dim))
def rank(q,rows): return sorted(((dot(i,q),objs[i]["resource_id"],i) for i in rows),key=lambda x:(-x[0],x[1]))

allrows=list(range(n)); exact={}; query_stats=[]; first_breath_reference={}
for qrow in qmeta:
    q=queries[qrow["query_index"]*dim:(qrow["query_index"]+1)*dim]
    r=rank(q,allrows); exact[qrow["task_id"]]=r
    gap=(r[0][0]-r[1][0]) if len(r)>1 else None
    query_stats.append({"task_id":qrow["task_id"],"top1_top2_gap_f64":gap,"top10_ids":[x[1] for x in r[:10]],"top10_scores_f64":[x[0] for x in r[:10]]})
    # Independent AVX2 finite-arithmetic reference: binary32 product, eight
    # independent binary32 accumulators, then sequential binary32 lane sum.
    q32=queries_np[qrow["query_index"]]
    acc=np.zeros((n,8),dtype=np.float32)
    for offset in range(0,dim,8):
        product=np.multiply(vectors_np[:,offset:offset+8],q32[offset:offset+8],dtype=np.float32)
        np.add(acc,product,out=acc)
    score=np.zeros(n,dtype=np.float32)
    for lane in range(8):np.add(score,acc[:,lane],out=score)
    order=sorted(range(n),key=lambda i:(-float(score[i]),i+1))
    first_breath_reference[qrow["task_id"]]=[(i,float(score[i])) for i in order[:10]]

# Revision replay: hash every available old/current payload named by revision metadata,
# then independently recompute source and target prefix/delta facts for changed transitions.
payload_by_sha={r["payload_sha256"]:DATA/r["payload_path"] for r in revisions if r.get("payload_path")}
transition_checks=[]
for tr in transitions:
    if not tr.get("payload_changed"): continue
    pa=payload_by_sha.get(tr["from_payload_sha256"]); pb=payload_by_sha.get(tr["to_payload_sha256"])
    if not pa or not pb or not pa.exists() or not pb.exists():
        transition_checks.append({"transition_id":tr["transition_id"],"available":False,"reason":"historical payload unavailable"}); continue
    a=pa.read_bytes(); b=pb.read_bytes()
    prefix=0
    for x,y in zip(a,b):
        if x!=y: break
        prefix+=1
    transition_checks.append({"transition_id":tr["transition_id"],"available":True,"from_bytes":len(a),"to_bytes":len(b),"common_prefix_bytes":prefix,"reported_prefix_bytes":tr["unchanged_prefix_bytes"],"prefix_matches":prefix==tr["unchanged_prefix_bytes"],"sha_from_matches":sha(pa)==tr["from_payload_sha256"],"sha_to_matches":sha(pb)==tr["to_payload_sha256"],"reported_delta_bytes":tr["delta_bytes"],"actual_length_delta_bytes":len(b)-len(a)})

task_manifest=readj(ROOT/"data"/"task-manifests"/"WBII-03-W2-TASK-PARTITION-V01.json")
task_closure_checks=[]
for task in task_manifest["tasks"]:
    root_id=task["root_resource_id"]; kinds=task["path_kinds"]
    targets=set(); path_map=defaultdict(list)
    for e1 in adj.get(root_id,[]):
        if e1["relation_kind"]!=kinds[0]: continue
        middle=e1["to"]["resource_id"]
        for e2 in adj.get(middle,[]):
            if e2["relation_kind"]==kinds[1] and e2["to"]["resource_id"]!=root_id:
                target=e2["to"]["resource_id"];targets.add(target);path_map[target].append((e1,e2))
    candidate_ids={c["resource_id"] for c in task["candidates"]}
    witness_ok=True
    for candidate in task["candidates"]:
        pairs=path_map.get(candidate["resource_id"],[])
        ids=tuple(x["relation_id"] for x in candidate["path"])
        if not any(ids==tuple(x["relation_id"] for x in pair) for pair in pairs):witness_ok=False
    task_closure_checks.append({"task_id":task["task_id"],"expected_candidates":len(targets),"recorded_candidates":len(candidate_ids),"candidate_set_match":targets==candidate_ids,"all_witnesses_valid":witness_ok})
rust=readj(RESULT)
parity=[]
for nrec in rust["numerical"]:
    task=nrec["task_id"]; ref=exact[task][:10]
    ids=[x["resource_id"] for x in nrec["exact_top10"]]
    scores=[x["score_f64"] for x in nrec["exact_top10"]]
    score_match=len(scores)==10 and all(math.isclose(x,r[0],rel_tol=0.0,abs_tol=1e-11) for x,r in zip(scores,ref))
    parity.append({"check":"full_population_exact_top10","task_id":task,"reference_count":10,"candidate_count":len(ids),"id_order_match":ids==[x[1] for x in ref],"score_match_1e-11":score_match})
    fb_ref=first_breath_reference[task]
    fb=nrec["first_breath_exact_top10"]
    parity.append({"check":"independent_first_breath_f32_avx2_top10","task_id":task,"kernel":rust["first_breath_kernel"],"id_order_match":[h["row"] for h in fb]==[x[0] for x in fb_ref],"score_match_1e-7":len(fb)==len(fb_ref) and all(math.isclose(h["score"],x[1],rel_tol=0.0,abs_tol=1e-7) for h,x in zip(fb,fb_ref))})
    tqrows=nrec.get("tq4_top64_rows",[])
    recall=len(set(tqrows)&{x[2] for x in ref})
    parity.append({"check":"tq4_candidate_recall_recomputed","task_id":task,"candidate_count":len(tqrows),"reported_recall":nrec["tq4_top64_recall_at10"],"reference_recall":recall,"match":recall==nrec["tq4_top64_recall_at10"]})
    fb_recall=len(set(tqrows)&{x[0] for x in fb_ref})
    parity.append({"check":"tq4_candidate_recall_vs_first_breath_f32","task_id":task,"reported_recall":nrec["first_breath_tq4_top64_recall_at10"],"reference_recall":fb_recall,"match":fb_recall==nrec["first_breath_tq4_top64_recall_at10"]})
    red=nrec["tq4_reranked_top10"]
    rr=rank(queries[qmeta[int(task[-2:])-1]["query_index"]*dim:(qmeta[int(task[-2:])-1]["query_index"]+1)*dim],tqrows)[:10]
    parity.append({"check":"tq4_top64_exact_rerank","task_id":task,"id_order_match":[x["resource_id"] for x in red]==[x[1] for x in rr],"score_match_1e-11":len(red)==len(rr) and all(math.isclose(h["score_f64"],r[0],rel_tol=0.0,abs_tol=1e-11) for h,r in zip(red,rr))})
    fb_red=nrec["first_breath_tq4_reranked_top10"]
    q32=queries_np[int(task[-2:])-1];idx=np.asarray(tqrows,dtype=np.int64)
    acc=np.zeros((len(tqrows),8),dtype=np.float32)
    for offset in range(0,dim,8):
        product=np.multiply(vectors_np[idx,offset:offset+8],q32[offset:offset+8],dtype=np.float32)
        np.add(acc,product,out=acc)
    candidate_scores=np.zeros(len(tqrows),dtype=np.float32)
    for lane in range(8):np.add(candidate_scores,acc[:,lane],out=candidate_scores)
    candidate_order=sorted(range(len(tqrows)),key=lambda j:(-float(candidate_scores[j]),tqrows[j]+1))[:10]
    parity.append({"check":"independent_first_breath_f32_tq4_rerank","task_id":task,"id_order_match":[h["row"] for h in fb_red]==[tqrows[j] for j in candidate_order],"score_match_1e-7":len(fb_red)==len(candidate_order) and all(math.isclose(h["score"],float(candidate_scores[j]),rel_tol=0.0,abs_tol=1e-7) for h,j in zip(fb_red,candidate_order))})

for crec,task in zip(rust["cooperative"],task_manifest["tasks"]):
    q=queries[task["query_index"]*dim:(task["query_index"]+1)*dim]
    rows=[next(i for i,o in enumerate(objs) if o["resource_id"]==x["resource_id"]) for x in task["candidates"]]
    ref=rank(q,rows)[0]
    direct=next(x for x in exact[task["query_task_id"]] if x[2] in set(rows))
    parity.append({"check":"typed_path_top1","task_id":task["task_id"],"candidate_count":len(rows),"candidate_winner":crec["joint_top1"]["resource_id"],"reference_winner":ref[1],"direct_filter_winner":crec["direct_after_filter_top1"]["resource_id"],"independent_full_scan_filter_winner":direct[1],"all_match":crec["joint_top1"]["resource_id"]==ref[1]==direct[1]==crec["direct_after_filter_top1"]["resource_id"]})

norms=[]
for i in range(n):
    v=vectors[i*dim:(i+1)*dim]
    norms.append(math.sqrt(math.fsum(float(x)*float(x) for x in v)))
header=DATA/"vectors"/"vectors_tq4.bin"
with header.open("rb") as f: hdr=f.read(64)
tq4_header={"magic":hdr[:8].decode("ascii"),"version":struct.unpack_from("<I",hdr,8)[0],"header_bytes":struct.unpack_from("<I",hdr,12)[0],"flags":struct.unpack_from("<I",hdr,16)[0],"bits":struct.unpack_from("<I",hdr,20)[0],"dimension":struct.unpack_from("<I",hdr,24)[0],"block_vectors":struct.unpack_from("<I",hdr,28)[0],"rows":struct.unpack_from("<Q",hdr,32)[0],"padded_rows":struct.unpack_from("<Q",hdr,40)[0],"bytes":header.stat().st_size,"sha256":sha(header)}
if tq4_header["magic"]!="PHXTQ001" or tq4_header["header_bytes"]!=512 or tq4_header["flags"]!=1 or tq4_header["bits"]!=4 or tq4_header["dimension"]!=dim or tq4_header["block_vectors"]!=8 or tq4_header["rows"]!=n or tq4_header["padded_rows"]<n:
    raise ValueError("independent PHXTQ001 header contract")
with header.open("rb") as f: f.seek(512); source_ids=struct.unpack("<"+"Q"*n,f.read(8*n))
if source_ids!=tuple(range(1,n+1)):raise ValueError("TQ4 one-based subject ID binding")

result={
 "schema":"abyss.wild_body_ii.independent_parity.v1","campaign":"abyss-wild-body-02-v01",
 "source_custody":{"manifest_file_count":bundle["file_count"],"actual_content_file_count":len(actual),"missing_or_mismatched_count":len(hash_errors),"missing_or_mismatched":hash_errors,"unmanifested_files":extra,"bundle_manifest_sha256":sha(DATA/"SHA256-MANIFEST.json"),"authority_manifest_sha256":sha(DATA/"AUTHORITY-AND-COMPLETENESS-MANIFEST.json")},
 "population":{"objects":n,"splits":dict(split_counts),"all_relations":len(rels),"same_split_current_revision_edges":len(current_edges),"edge_kinds":dict(edge_counts),"revisions":len(revisions),"payload_changing_transitions":len(transition_checks)},
 "vectors":{"rows":n,"dimension":dim,"payload_bytes":len(vectors)*4,"norm_min":min(norms),"norm_max":max(norms),"norm_mean":math.fsum(norms)/len(norms),"queries":len(qmeta),"query_vectors_exposed":True,"tq4":tq4_header},
 "frozen_tasks":{"task_count":task_manifest["task_count"],"split_counts":{s:sum(t["split"]==s for t in task_manifest["tasks"]) for s in ("DEV","SELECT","STRESS")},"closure_checks":task_closure_checks,"closure_mismatches":sum(not x["candidate_set_match"] or not x["all_witnesses_valid"] for x in task_closure_checks),"tasks":[{"task_id":t["task_id"],"split":t["split"],"candidate_count":t["candidate_count"],"path_kinds":t["path_kinds"]} for t in task_manifest["tasks"]]},
 "parity":{"checks":parity,"checks_total":len(parity),"mismatches":sum(not x.get("all_match",x.get("match",x.get("id_order_match",False) and x.get("score_match_1e-11",True))) for x in parity)},
 "revision_transitions":{"checked_payload_changed":len(transition_checks),"available":sum(bool(x.get("available")) for x in transition_checks),"missing":sum(not x.get("available",False) for x in transition_checks),"prefix_mismatches":sum(x.get("available") and not x.get("prefix_matches") for x in transition_checks),"details":transition_checks},
 "exact_numerical_query_gaps":query_stats,
 "measurement":{"python_elapsed_ms":(time.perf_counter_ns()-t0)/1e6,"host_dependent_timing":True,"numpy_version":np.__version__},
 "limitations":["W1 query vectors and W1 observations were already exposed; they are diagnostics, not unseen-query evaluation.","The admitted 865-object shared bundle is a bounded cross-bound substrate, not a complete ORRAENIX archive census.","The exact historical mathematical source archive was unavailable; this is a fresh independent reference, not historical replay.","Snapshot SHA-256 checks establish internal consistency against its supplied manifest, not external authenticity or source authority.","The copied snapshot has no admitted original physical layout or trusted authentication root; device I/O, selected-record authentication, whole-payload integrity and actual source locality remain unavailable.","Current embeddings exist for the current generation only; embedding/ranking survival across historical revisions is unavailable."]
}
OUT.write_text(json.dumps(result,sort_keys=True,indent=2)+"\n",encoding="utf-8")
print(json.dumps({"output":str(OUT),"hash_errors":len(hash_errors),"extra_files":extra,"objects":n,"current_edges":len(current_edges),"transition_available":result["revision_transitions"]["available"],"transition_missing":result["revision_transitions"]["missing"],"parity_mismatches":result["parity"]["mismatches"],"tq4_header":tq4_header,"elapsed_ms":result["measurement"]["python_elapsed_ms"]},sort_keys=True))
if hash_errors or extra or result["parity"]["mismatches"] or result["frozen_tasks"]["closure_mismatches"] or result["revision_transitions"]["prefix_mismatches"]:
    raise SystemExit("independent reference rejected a mismatch; see the complete receipt")
