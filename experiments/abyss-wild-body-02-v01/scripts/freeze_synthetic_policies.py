"""Freeze synthetic finite-model policy tasks before policy execution."""
import hashlib,json,pathlib,random
ROOT=pathlib.Path(__file__).resolve().parents[1]
OUT=ROOT/"data"/"task-manifests"/"WBII-SYNTHETIC-POLICY-POPULATIONS-V01.json"
SEED="wbii-coupled-eye-synthetic-control-2026-12-13-v1"
families={"narrow_sparse":(.25,.005),"narrow_dense":(.80,.005),"wide_sparse":(.25,.15),"wide_dense":(.80,.15)}
tasks=[]
for family,(eligibility_rate,radius) in families.items():
    for j in range(256):
        split="DEV" if j<128 else ("SELECT" if j<192 else "STRESS")
        task_id=f"SYN-{family.upper()}-{j:03d}"
        seed=int.from_bytes(hashlib.sha256((SEED+"|"+task_id).encode()).digest()[:8],"big")
        rng=random.Random(seed)
        scores=[round(rng.uniform(-1.0,1.0),9) for _ in range(32)]
        eligible=[rng.random()<eligibility_rate for _ in range(32)]
        ids=[f"synthetic::candidate-{i:02d}" for i in range(32)]
        intervals=[[max(-2.0,s-radius),min(2.0,s+radius)] for s in scores]
        tasks.append({"task_id":task_id,"family":family,"split":split,"k":3,"ids":ids,"score_intervals":intervals,"truth_scores":scores,"truth_eligible":eligible})
doc={"schema":"abyss.wild_body_ii.synthetic_policy_population.v1","classification":"fresh synthetic control only; does not replace or augment actual-source denominators","seed":SEED,"task_count":len(tasks),"family_counts":{f:sum(t["family"]==f for t in tasks) for f in families},"split_counts":{s:sum(t["split"]==s for t in tasks) for s in ("DEV","SELECT","STRESS")},"generated_before_policy_execution":True,"tasks":tasks}
OUT.parent.mkdir(parents=True,exist_ok=True);OUT.write_text(json.dumps(doc,sort_keys=True,separators=(",",":"))+"\n",encoding="utf-8")
print(json.dumps({"path":str(OUT),"tasks":len(tasks),"sha256":hashlib.sha256(OUT.read_bytes()).hexdigest(),"splits":doc["split_counts"]},sort_keys=True))
