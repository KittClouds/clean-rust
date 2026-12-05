"""Independent metric worker, invoked only after all primary prediction locks exist."""
from __future__ import annotations
import collections,hashlib,json,math
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1];PILOT=ROOT/"pilot";DATA=PILOT/"dataset-r13-unique-train-full-dev"
LANES=["K0_PRIOR","K0_LEX","K1_RANDOM","K2_PRETRAINED","K3_LAYER_MIX"]
SEEDS=[101,202,303]

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def rows(p):return [json.loads(x) for x in p.read_text(encoding="utf-8").splitlines()]
def prf(tp,fp,fn):
    p=tp/(tp+fp) if tp+fp else 0.0;r=tp/(tp+fn) if tp+fn else 0.0
    return {"precision":p,"recall":r,"f1":2*p*r/(p+r) if p+r else 0.0,"tp":tp,"fp":fp,"fn":fn}
def counter(seq):return collections.Counter(seq)
def spans_key(sp):return (sp["start_byte"],sp["end_byte"],sp["text"])
def cluster_keys(ann_or_pred):
    mentions=ann_or_pred["mentions"]
    cl=collections.defaultdict(list)
    for m in mentions:
        if m["entity_cluster_id"] is not None:cl[m["entity_cluster_id"]].append(spans_key(m["span"]))
    return {k:tuple(sorted(v)) for k,v in cl.items()}
def canonical_participants(record,ckey):
    ps=[]
    for p in record["participants"]:
        if p["resolution_status"]=="resolved" and p["entity_cluster_id"] is not None:
            ident=("resolved",ckey.get(p["entity_cluster_id"],("missing-cluster",p["entity_cluster_id"])))
        else:
            cands=tuple(sorted(ckey.get(c,("missing-cluster",c)) for c in p.get("candidate_cluster_ids",[])))
            ident=("unresolved",cands)
        role=p["role"]
        if record["directionality"] in ("symmetric","reciprocal") and role in ("participant","participant_a","participant_b"):
            role="participant"
        ps.append((role,ident))
    return tuple(sorted(ps))
def evidence_options(record):
    return {tuple(sorted(spans_key(s) for s in alt)) for alt in record["evidence_alternatives"]}
def pred_evidence(record):return tuple(sorted(spans_key(s) for s in record.get("evidence_alternatives",[[]])[0]))
def record_base(record,ckey):
    return (record["record_kind"],record["predicate"],canonical_participants(record,ckey),record["directionality"])
def record_full_options(record,ckey):
    base=record_base(record,ckey);at=record["attribution"]
    if at.get("attribution_entity_cluster_id") is None:attr=(at["source_kind"],at["attribution_entity_resolution"],())
    else:attr=(at["source_kind"],at["attribution_entity_resolution"],ckey.get(at["attribution_entity_cluster_id"],("missing",)))
    fields=(record["polarity"],record["modality"],attr,record["temporal_state"],record["temporal_scope"])
    evs=evidence_options(record) if "evidence_alternatives" in record else {pred_evidence(record)}
    return {base+fields+(ev,) for ev in evs}
def exact_record_counters(gold,pred):
    gck=cluster_keys(gold);pck=cluster_keys(pred)
    g=collections.Counter(sig for r in gold["semantic_records"] for sig in record_full_options(r,gck))
    p=collections.Counter(record_full_options(r,pck).pop() for r in pred["semantic_records"])
    # Gold alternatives are candidate acceptable witnesses: one record is one unit.
    g=collections.Counter()
    for r in gold["semantic_records"]:
        opts=record_full_options(r,gck)
        # Current R13 has one accepted alternative per record; retain the general set form.
        g.update([min(opts,key=repr)])
    return g,p
def normalize_relations(doc):
    ckey=cluster_keys(doc)
    return collections.Counter(record_base(r,ckey) for r in doc["semantic_records"])
def metric_doc(gold,pred):
    gm={(m["span"]["start_byte"],m["span"]["end_byte"],m["entity_type"]):m for m in gold["mentions"]}
    pm={(m["span"]["start_byte"],m["span"]["end_byte"],m["entity_type"]):m for m in pred["mentions"]}
    span=prf(len(gm.keys()&pm.keys()),len(pm.keys()-gm.keys()),len(gm.keys()-pm.keys()))
    gspan={(m["span"]["start_byte"],m["span"]["end_byte"]):m for m in gold["mentions"]}
    pspan={(m["span"]["start_byte"],m["span"]["end_byte"]):m for m in pred["mentions"]}
    matched=set(gspan)&set(pspan)
    kind_ok=sum(gspan[s]["mention_kind"]==pspan[s]["mention_kind"] for s in matched)
    identity_ok=sum(gspan[s]["identity_status"]==pspan[s]["identity_status"] for s in matched)
    resolved_matches=[s for s in matched if gspan[s]["entity_cluster_id"] is not None and pspan[s]["entity_cluster_id"] is not None]
    tpf=fpfn=0
    tp=fp=fn=0; total_different=0
    for i,a in enumerate(resolved_matches):
        for b in resolved_matches[i+1:]:
            gs=gspan[a]["entity_cluster_id"]==gspan[b]["entity_cluster_id"]
            ps=pspan[a]["entity_cluster_id"]==pspan[b]["entity_cluster_id"]
            if gs and ps:tp+=1
            elif ps and not gs:fp+=1
            elif gs and not ps:fn+=1
            if not gs:total_different+=1
    cfn=0;cden=0
    gold_unresolved={m["mention_id"]:m for m in gold["mentions"] if m["identity_status"]=="unresolved"}
    pred_unresolved={(m["span"]["start_byte"],m["span"]["end_byte"]):m for m in pred["mentions"] if m["identity_status"]=="unresolved"}
    candidate_recall=[]
    for m in gold_unresolved.values():
        sp=(m["span"]["start_byte"],m["span"]["end_byte"]);p=pred_unresolved.get(sp)
        if p is None:continue
        gr=next((u for u in gold["unresolved_references"] if u["mention_id"]==m["mention_id"]),None)
        if not gr:continue
        gkeys=set(cluster_keys(gold).get(c,()) for c in gr["candidate_cluster_ids"])
        pkeys=set(cluster_keys(pred).get(c,()) for c in next((u["candidate_cluster_ids"] for u in pred["unresolved_references"] if u["mention_id"]==p["mention_id"]),[]))
        candidate_recall.append(len(gkeys&pkeys)/len(gkeys) if gkeys else 1.0)
    grels=normalize_relations(gold);prels=normalize_relations(pred)
    relation=prf(sum((grels&prels).values()),sum((prels-grels).values()),sum((grels-prels).values()))
    gf,pf=exact_record_counters(gold,pred)
    full=prf(sum((gf&pf).values()),sum((pf-gf).values()),sum((gf-pf).values()))
    all_entities_exact=set(gm)==set(pm)
    all_records_exact=gf==pf
    return {"mention":span,"mention_kind_accuracy":{"correct":kind_ok,"denominator":len(matched),"accuracy":kind_ok/len(matched) if matched else 0.0},
            "identity_status_accuracy":{"correct":identity_ok,"denominator":len(matched),"accuracy":identity_ok/len(matched) if matched else 0.0},
            "coref_pairwise":prf(tp,fp,fn),"coref_false_merge_rate":fp/total_different if total_different else 0.0,
            "coref_resolved_mentions_compared":len(resolved_matches),"unresolved_candidate_recall":sum(candidate_recall)/len(candidate_recall) if candidate_recall else None,
            "unresolved_candidate_mentions_compared":len(candidate_recall),"relation":relation,"complete_record":full,
            "all_entity_mentions_exact":all_entities_exact,"all_semantic_records_exact":all_records_exact,
            "complete_document_exact":all_entities_exact and all_records_exact}

def aggregate_docs(rows):
    metric_names=["mention","coref_pairwise","relation","complete_record"]
    out={"documents":len(rows),"complete_document_exact":sum(r["metrics"]["complete_document_exact"] for r in rows)}
    for key in metric_names:
        vals=[r["metrics"][key] for r in rows]
        if key in ("mention","relation","complete_record"):
            out[key]=prf(sum(x["tp"] for x in vals),sum(x["fp"] for x in vals),sum(x["fn"] for x in vals))
        else:
            out[key]=prf(sum(x["tp"] for x in vals),sum(x["fp"] for x in vals),sum(x["fn"] for x in vals))
    kind=[r["metrics"]["mention_kind_accuracy"] for r in rows];ident=[r["metrics"]["identity_status_accuracy"] for r in rows]
    out["mention_kind_accuracy"]={"correct":sum(x["correct"] for x in kind),"denominator":sum(x["denominator"] for x in kind)}
    out["mention_kind_accuracy"]["accuracy"]=out["mention_kind_accuracy"]["correct"]/out["mention_kind_accuracy"]["denominator"] if out["mention_kind_accuracy"]["denominator"] else 0
    out["identity_status_accuracy"]={"correct":sum(x["correct"] for x in ident),"denominator":sum(x["denominator"] for x in ident)}
    out["identity_status_accuracy"]["accuracy"]=out["identity_status_accuracy"]["correct"]/out["identity_status_accuracy"]["denominator"] if out["identity_status_accuracy"]["denominator"] else 0
    un=[r["metrics"]["unresolved_candidate_recall"] for r in rows if r["metrics"]["unresolved_candidate_recall"] is not None]
    out["unresolved_candidate_recall"]={"mean":sum(un)/len(un) if un else None,"documents_with_unresolved":len(un)}
    out["false_merge_rate"]=sum(r["metrics"]["coref_false_merge_rate"] for r in rows)/len(rows) if rows else 0
    return out

def main():
    # Require all model predictions to be committed before any gold targets are read.
    lock_rows=[]
    for lane in LANES:
        for seed in ([101] if lane=="K0_PRIOR" else SEEDS):
            p=PILOT/"predictions"/lane/f"seed-{seed}"/"PREDICTION_LOCK.json"
            if not p.exists():raise SystemExit(f"missing prediction lock: {p}")
            lock=json.loads(p.read_text(encoding="utf-8"));predpath=p.parent/"dev-predictions.jsonl"
            if sha(predpath)!=lock["prediction_file_sha256"]:raise SystemExit("prediction commit hash mismatch")
            lock_rows.append({"lane":lane,"seed":seed,"lock_sha256":sha(p),"prediction_sha256":lock["prediction_file_sha256"]})
    inputs=rows(DATA/"dev"/"input.jsonl");targets=rows(DATA/"dev"/"targets.jsonl");source=rows(DATA/"dev"/"source_map.jsonl")
    if not(len(inputs)==len(targets)==len(source)):raise SystemExit("DEV data alignment failure")
    result={"schema":"ff-kestrel-00n.r13-development-score.v1","run_id":"FF-KESTREL-00N-R13-DEV-PILOT-20261129-05",
            "development_only":True,"qual_access":False,"protected_access":False,"prediction_locks":lock_rows,"conditions":{}}
    for lane in LANES:
        seeds=[101] if lane=="K0_PRIOR" else SEEDS
        result["conditions"][lane]={}
        for seed in seeds:
            p=PILOT/"predictions"/lane/f"seed-{seed}"/"dev-predictions.jsonl"
            preds=rows(p)
            if len(preds)!=len(inputs):raise SystemExit(f"prediction count mismatch {lane}/{seed}")
            scored=[]
            for x,y,s,pred in zip(inputs,targets,source,preds):
                if x["document_id"]!=y["document_id"] or x["document_id"]!=pred["document_id"]:raise SystemExit("scoring row join mismatch")
                met=metric_doc(y,pred["prediction"])
                scored.append({"family":s.get("family_id"),"root":s.get("counterfactual_root_id"),"sibling":s.get("sibling_index"),
                               "variant":s.get("variant_index"),"metrics":met,"cap":pred.get("diagnostics",{})})
            family={}
            for fam in sorted({r["family"] for r in scored}): family[fam]=aggregate_docs([r for r in scored if r["family"]==fam])
            roots={}
            for root in sorted({r["root"] for r in scored}):
                docs=[r for r in scored if r["root"]==root]
                roots[root]={"docs":len(docs),"both_siblings_and_variants_exact":len(docs)==4 and all(r["metrics"]["complete_document_exact"] for r in docs)}
            cap_activated=sum(bool(r["cap"].get("candidate_entity_cap_activated")) for r in scored)
            cap_drop=sum(int(r["cap"].get("candidate_record_cap_dropped",0)) for r in scored)
            result["conditions"][lane][str(seed)]={"overall":aggregate_docs(scored),"families":family,
                "counterfactual_roots":{"count":len(roots),"all_four_documents_exact":sum(v["both_siblings_and_variants_exact"] for v in roots.values()),"family_vector":[int(roots[k]["both_siblings_and_variants_exact"]) for k in sorted(roots)]},
                "candidate_entity_cap_activated_documents":cap_activated,"candidate_record_cap_dropped":cap_drop,
                "scored_prediction_sha256":sha(p)}
    out=PILOT/"receipts"/"DEVELOPMENT_METRICS_R13.json"
    if out.exists():raise SystemExit("refusing to overwrite scoring receipt")
    out.write_text(json.dumps(result,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({"receipt":str(out),"conditions":{k:{s:v["overall"] for s,v in rows.items()} for k,rows in result["conditions"].items()}},sort_keys=True))
if __name__=="__main__":main()
