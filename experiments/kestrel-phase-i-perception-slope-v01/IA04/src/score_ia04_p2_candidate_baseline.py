"""Score matched P2 candidate menus with the IA04 V01 candidate definitions."""
from __future__ import annotations
import hashlib,json
from pathlib import Path
import sys
import numpy as np
ROOT=Path(__file__).resolve().parents[4]
PHASE=ROOT/"experiments/kestrel-phase-i-perception-slope-v01"
IA04=PHASE/"IA04"
IA03=PHASE/"IA03"
REL=ROOT/"experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT=REL/"pilot"
HEAVY=Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
def sha(p):
 h=hashlib.sha256()
 with Path(p).open("rb") as f:
  for b in iter(lambda:f.read(1<<20),b""):h.update(b)
 return h.hexdigest()
def jl(p):return [json.loads(x) for x in Path(p).read_text(encoding="utf-8").splitlines() if x]
def ap(scores,labels):
 n=int(labels.sum())
 if not n:return None
 order=np.argsort(-scores,kind="stable"); y=labels[order].astype(np.int64,copy=False)
 return float(np.sum((np.cumsum(y)/np.arange(1,len(y)+1))*y)/n)
def main():
 sys.path.insert(0,str(PILOT))
 from pilot_tasks import ENTITY_TYPES as types
 data=PILOT/"dataset-r13-unique-train-full-dev/dev"; inputs=jl(data/"input.jsonl"); targets=jl(data/"targets.jsonl"); sources=jl(data/"source_map.jsonl")
 indices=json.loads((PILOT/"features/pretrained/dev-index.json").read_text(encoding="utf-8"))
 outputs=[]
 for seed in (101,202,303):
  folder=HEAVY/f"runs/IA03/inference/dev/P2/seed-{seed}"; rp=folder/"INFERENCE_RECEIPT.json"; rec=json.loads(rp.read_text(encoding="utf-8")); pred=folder/"dev-predictions.jsonl"
  if rec.get("mode")!="P2" or rec.get("split")!="dev" or rec.get("gold_targets_read") or not rec.get("predictions_committed_before_scoring") or sha(pred)!=rec.get("prediction_file_sha256"):
   raise RuntimeError(f"P2 seed {seed} inference lock invalid")
  manifests=jl(folder/"candidate_manifest.jsonl"); arrays=np.load(folder/"candidate_scores.npz",allow_pickle=False)
  ia4m=jl(HEAVY/f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/candidate_manifest.jsonl")
  all_s=[];all_y=[];tp=fp=fn=gold_n=enum=top1=top10=local1=0; per_f={}
  for di,(x,t,src,ix,m) in enumerate(zip(inputs,targets,sources,indices,manifests,strict=True)):
   if m["document_id"]!=x["document_id"] or m["candidate_count"]!=len(m["candidate_token_keys"]):raise RuntimeError("P2 candidate manifest mismatch")
   scores=arrays[f"doc_{di}"].astype(np.float32,copy=False); keys=[tuple(k) for k in m["candidate_token_keys"]]
   if scores.shape!=(len(keys),8):raise RuntimeError("P2 score layout mismatch")
   # Require identical candidate inventory and order to IA04 for this paired comparison.
   if m["document_id"]!=ia4m[di]["document_id"] or m["candidate_token_keys"]!=ia4m[di]["candidate_token_keys"]:
    raise RuntimeError(f"candidate inventory differs from IA04 at document {di}, seed {seed}")
   text=x["text"]; off=ix["offsets_char"]; c2b=[0]
   for ch in text:c2b.append(c2b[-1]+len(ch.encode("utf-8")))
   gold={(z["span"]["start_byte"],z["span"]["end_byte"],z["entity_type"]) for z in t["mentions"]}; gb={(a,b) for a,b,_ in gold}
   spans=[]; y=np.zeros(len(keys),dtype=np.uint8); yt=np.zeros(len(keys),dtype=np.uint8)
   for i,(a,b) in enumerate(keys):
    ca,cb=off[a][0],off[b-1][1]
    while ca<cb and text[ca].isspace():ca+=1
    while cb>ca and text[cb-1].isspace():cb-=1
    ba,bb=c2b[ca],c2b[cb];sp=(ba,bb);spans.append(sp)
    if sp in gb:y[i]=1
    if (ba,bb,types[int(np.argmax(scores[i,1:]))]) in gold:yt[i]=1
   docs_gold=[]
   for ba,bb,typ in sorted(gold):
    gold_n+=1; found=[i for i,z in enumerate(spans) if z==(ba,bb)]
    if found:enum+=1;docs_gold.append(found[0])
   accepted=scores[:,0]>=0; hit=int(yt[accepted].sum());tp+=hit;fp+=int(accepted.sum())-hit;fn+=int(yt.sum())-hit
   order=np.lexsort((np.asarray([b for a,b in keys]),np.asarray([a for a,b in keys]),-scores[:,0]))
   for gi in docs_gold:
    if gi in order[:1]:top1+=1
    if gi in order[:10]:top10+=1
    a,b=keys[gi]; local=[j for j,(u,v) in enumerate(keys) if j!=gi and (u==a or v==b)]
    if not local or all((scores[gi,0],-a,-b)>=(scores[j,0],-keys[j][0],-keys[j][1]) for j in local):local1+=1
   all_s.append(scores[:,0]);all_y.append(y)
   per_f.setdefault(src["family_id"],[]).append((scores[:,0],y))
  s=np.concatenate(all_s);y=np.concatenate(all_y);pr=tp/(tp+fp) if tp+fp else 0;rr=tp/(tp+fn) if tp+fn else 0
  result={"schema":"kestrel.ia04.p2-candidate-baseline.v1","candidate":"matched frozen P2 parent","seed":seed,"developmental_only":True,
   "contract_sha256":sha(IA03/"IA03_EXECUTION_CONTRACT_V01.json"),"p2_inference_receipt_sha256":sha(rp),"candidate_scores_sha256":rec["candidate_scores_sha256"],
   "target_sha256":sha(data/"targets.jsonl"),"documents":640,"candidate_count":int(len(s)),"gold_mentions":gold_n,"gold_boundary_enumeration_coverage":enum/gold_n if gold_n else None,
   "existence_average_precision":ap(s,y),"typed_candidate_at_threshold_zero":{"threshold":"p2 existence_logit >= 0","tp":tp,"fp":fp,"fn":fn,"precision":pr,"recall":rr,"f1":2*pr*rr/(pr+rr) if pr+rr else 0},
   "gold_candidate_top1_coverage":top1/gold_n if gold_n else None,"gold_candidate_top10_coverage":top10/gold_n if gold_n else None,
   "local_boundary_rank1":local1/gold_n if gold_n else None,"local_boundary_definition":"same-start OR same-end neighborhood; ties ascending start then end.","family_results":{}}
  for f,vals in per_f.items():
   fs=np.concatenate([v[0] for v in vals]);fy=np.concatenate([v[1] for v in vals]);result["family_results"][f]={"candidate_count":int(len(fs)),"existence_ap":ap(fs,fy),"gold_mentions":int(fy.sum())}
  out=IA04/f"results/IA04-V2/seed-{seed}-P2-CANDIDATE-BASELINE.json"
  if out.exists():raise FileExistsError(out)
  out.write_text(json.dumps(result,indent=2,sort_keys=True)+"\n",encoding="utf-8")
  outputs.append({"seed":seed,"ap":result["existence_average_precision"],"top10":result["gold_candidate_top10_coverage"],"local1":result["local_boundary_rank1"],"typed_f1":result["typed_candidate_at_threshold_zero"]["f1"],"sha256":sha(out)})
 print(json.dumps(outputs,sort_keys=True))
if __name__=="__main__":main()
