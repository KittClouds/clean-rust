"""Finite policy simulator. Candidate code sees observations; an oracle reveals only counted probes."""
from __future__ import annotations
import hashlib,json,pathlib,statistics

ROOT=pathlib.Path(__file__).resolve().parents[1]
POP=ROOT/"data"/"task-manifests"/"WBII-SYNTHETIC-POLICY-POPULATIONS-V01.json"
OUT=ROOT/"results"/"WBII-SYNTHETIC-POLICY-RESULTS-V01.json"
doc=json.loads(POP.read_text(encoding="utf-8"));tasks=doc["tasks"]
def key(score,i):return (score,-i)
def reference(task):
    live=[i for i,x in enumerate(task["truth_eligible"]) if x]
    live.sort(key=lambda i:(-task["truth_scores"][i],task["ids"][i]))
    return live[:task["k"]]
def certificate(states,lo,hi,k):
    definite=[i for i,s in enumerate(states) if s==1]
    possible=[i for i,s in enumerate(states) if s!=0]
    if len(definite)<k:return None
    winners=sorted(definite,key=lambda i:key(lo[i],i),reverse=True)[:k]
    boundary=min(key(lo[i],i) for i in winners)
    if all(boundary>key(hi[j],j) for j in possible if j not in winners):return winners
    return None
def provisional(states,lo,k):
    definite=[i for i,s in enumerate(states) if s==1]
    if len(definite)<k:return []
    return sorted(definite,key=lambda i:key(lo[i],i),reverse=True)[:k]

class ObservationOracle:
    """Only these two methods expose hidden fixture values to policy execution."""
    def __init__(self,task):
        self.__eligible=task["truth_eligible"];self.__scores=task["truth_scores"]
    def eligibility(self,i):return self.__eligible[i]
    def exact_score(self,i):return self.__scores[i]

def execute(task,policy,cp,cs):
    n=len(task["ids"]);k=task["k"];oracle=ObservationOracle(task)
    lo=[a for a,b in task["score_intervals"]];hi=[b for a,b in task["score_intervals"]]
    # -2 unknown, 0 excluded, 1 definitely eligible.
    states=[-2]*n;exact=[None]*n;structural_reads=score_reads=0
    def probe_e(i):
        nonlocal structural_reads
        if states[i]==-2:
            states[i]=1 if oracle.eligibility(i) else 0;structural_reads+=1
    def probe_s(i):
        nonlocal score_reads
        if exact[i] is None:
            x=oracle.exact_score(i);exact[i]=x;lo[i]=x;hi[i]=x;score_reads+=1

    if policy=="C0_eager_complete":
        for i in range(n):probe_e(i)
        for i in range(n):probe_s(i)
    elif policy=="C1_structural_direct":
        for i in range(n):probe_e(i)
        for i in range(n):
            if states[i]==1:probe_s(i)
    elif policy=="C2_numerical_first":
        for i in range(n):probe_s(i)
        # Scores are now observed; acquire E only until k exact winners dominate the remainder.
        for i in sorted(range(n),key=lambda j:key(exact[j],j),reverse=True):
            probe_e(i)
            if sum(s==1 for s in states)>=k:break
    elif policy=="C3_structural_progressive":
        for i in range(n):probe_e(i)
        live=[i for i,s in enumerate(states) if s==1]
        if len(live)<k:
            for i in live:probe_s(i)
        else:
            while certificate(states,lo,hi,k) is None:
                winners=provisional(states,lo,k)
                outsiders=[i for i in live if i not in winners]
                if not outsiders:
                    for i in live:
                        if exact[i] is None:probe_s(i)
                    break
                probe_s(max(outsiders,key=lambda j:key(hi[j],j)))
    elif policy=="C4_interleaved":
        for _step in range(2*n+1):
            if certificate(states,lo,hi,k) is not None:break
            if all(s!=-2 for s in states):
                for i,s in enumerate(states):
                    if s==1 and exact[i] is None:probe_s(i)
                break
            winners=provisional(states,lo,k)
            possible=[i for i,s in enumerate(states) if s!=0]
            outsiders=[i for i in possible if i not in winners and (states[i]==-2 or exact[i] is None)] if winners else [i for i in possible if states[i]==-2 or exact[i] is None]
            if not outsiders:
                for i,s in enumerate(states):
                    if s==1 and exact[i] is None:probe_s(i)
                break
            i=max(outsiders,key=lambda j:key(hi[j],j))
            if states[i]==-2 and (cp<=cs or exact[i] is not None):probe_e(i)
            elif states[i]==-2:probe_s(i)
            elif states[i]==1:probe_s(i)
            else:continue
        else:raise RuntimeError(f"interleaved selector exhausted budget for {task['task_id']}: states={states}, exact={sum(x is not None for x in exact)}, provisional={provisional(states,lo,k)}, certificate={certificate(states,lo,hi,k)}")
    else:raise ValueError(policy)

    winners=certificate(states,lo,hi,k)
    if winners is not None:
        output=winners
    elif all(s!=-2 for s in states):
        live=[i for i,s in enumerate(states) if s==1]
        # Complete eligible-population output requires exact scores if fewer than k.
        output=sorted(live,key=lambda i:key(exact[i] if exact[i] is not None else lo[i],i),reverse=True)[:k]
    else:output=[]
    return {"output":output,"eligibility_observations":structural_reads,"exact_score_observations":score_reads,"modeled_cost":cp*structural_reads+cs*score_reads}

def evaluate(task,policy,cp,cs):
    result=execute(task,policy,cp,cs)
    truth=reference(task)
    result["truth"]=truth;result["parity"]=set(result["output"])==set(truth)
    return result

policies=["C0_eager_complete","C1_structural_direct","C2_numerical_first","C3_structural_progressive","C4_interleaved"]
regimes={"equal_cost":{"cP":1,"cS":1},"structural_expensive":{"cP":8,"cS":1}}
results={};all_mismatches=0
for regime,costs in regimes.items():
    cp,cs=costs["cP"],costs["cS"]
    per_policy={p:{s:[] for s in ("DEV","SELECT","STRESS")} for p in policies}
    for task in tasks:
        for policy in policies:
            r=evaluate(task,policy,cp,cs);per_policy[policy][task["split"]].append(r);all_mismatches+=not r["parity"]
        if task["task_id"].endswith("127"):
            print(json.dumps({"regime":regime,"family":task["family"],"split":task["split"],"progress":"frozen task batch complete"}),flush=True)
    means={p:statistics.mean(r["modeled_cost"] for r in per_policy[p]["DEV"]) for p in policies}
    selected=min(policies,key=lambda p:(means[p],p))
    results[regime]={"costs":{"structural":cp,"score":cs},"C5_frozen_policy_selected_on_DEV":selected,"C5_training_mean_costs_DEV_only":means,"policies":{p:{s:{"n":len(rs),"parity_mismatches":sum(not r["parity"] for r in rs),"mean_structural_observations":statistics.mean(r["eligibility_observations"] for r in rs),"mean_exact_score_observations":statistics.mean(r["exact_score_observations"] for r in rs),"mean_modeled_cost":statistics.mean(r["modeled_cost"] for r in rs)} for s,rs in per_policy[p].items()} for p in policies}}
    for split in ("DEV","SELECT","STRESS"):
        rs=[evaluate(t,selected,cp,cs) for t in tasks if t["split"]==split]
        all_mismatches+=sum(not r["parity"] for r in rs)
        results[regime].setdefault("C5_results",{})[split]={"n":len(rs),"parity_mismatches":sum(not r["parity"] for r in rs),"mean_structural_observations":statistics.mean(r["eligibility_observations"] for r in rs),"mean_exact_score_observations":statistics.mean(r["exact_score_observations"] for r in rs),"mean_modeled_cost":statistics.mean(r["modeled_cost"] for r in rs)}
report={"schema":"abyss.wild_body_ii.synthetic_policy_results.v1","classification":"fresh synthetic observer control; not actual-source evidence and not historical replay","population_sha256":hashlib.sha256(POP.read_bytes()).hexdigest(),"task_count":len(tasks),"split_counts":doc["split_counts"],"policy_output_contract":"exact top-k membership; incomplete or contradictory observation state refuses certification","cost_model":"explicit scalar cost ratios applied to observed action counts; planning, acquisition bytes, memory traffic, authentication and delivery excluded","global_mismatch_count":all_mismatches,"regimes":results}
OUT.write_text(json.dumps(report,sort_keys=True,indent=2)+"\n",encoding="utf-8")
print(json.dumps({"output":str(OUT),"tasks":len(tasks),"mismatches":all_mismatches,"C5":{"equal_cost":results["equal_cost"]["C5_frozen_policy_selected_on_DEV"],"structural_expensive":results["structural_expensive"]["C5_frozen_policy_selected_on_DEV"]}},sort_keys=True))
if all_mismatches:raise SystemExit("synthetic policy parity failure; preserve receipt and stop affected arm")
