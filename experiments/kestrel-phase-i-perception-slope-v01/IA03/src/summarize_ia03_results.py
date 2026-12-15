"""Create reproducible IA03 summaries from committed score and inference receipts."""
from __future__ import annotations
import hashlib, json
from pathlib import Path
from statistics import mean

ROOT=Path(__file__).resolve().parents[4]
IA03=ROOT/"experiments/kestrel-phase-i-perception-slope-v01/IA03"
HEAVY=Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
RESULTS=IA03/"results/dev"
MODELS={"P0":"P0","P1":"P1-lambda-1.5","P2":"P2"}
SEEDS=(101,202,303)
FAMILIES=tuple(f"B{i}" for i in range(1,9))
PIPE_KEYS=("mention_span_type","coreference_b_cubed","coreference_pairwise","relation_directed",
           "relation_symmetric","relation_reciprocal","event_detection","complete_record")

def sha(path):
    h=hashlib.sha256()
    with Path(path).open("rb") as f:
        for b in iter(lambda:f.read(1<<20),b""): h.update(b)
    return h.hexdigest()

def read(path): return json.loads(Path(path).read_text(encoding="utf-8"))
def write_json(name,obj):
    p=IA03/name
    payload=json.dumps(obj,indent=2,sort_keys=True)+"\n"
    if p.exists():
        if p.read_text(encoding="utf-8") != payload:
            raise FileExistsError(f"existing artifact differs; refusing to overwrite {p}")
        return p
    p.write_text(payload,encoding="utf-8")
    return p
def fmt(x,n=3): return "n/a" if x is None else f"{x:.{n}f}"

def main():
    agg={"schema":"kestrel.ia03.aggregate-metrics.v1","developmental_only":True,
         "contract_sha256":sha(IA03/"IA03_EXECUTION_CONTRACT_V01.json"),
         "population":"640 DEV documents, 160 roots, eight families, repeated across three seeds",
         "models":{},"evidence_hashes":{},"limitations":[
          "DEV is developmental and repeated across model seeds; seed runs are not independent populations.",
          "No protected or QUAL access, no new encoder forward, no backbone update, and no gold-upstream scoring."]}
    for model,folder in MODELS.items():
        seed_rows=[]; cand_rows=[]; pipe_rows=[]
        for seed in SEEDS:
            cp=RESULTS/folder/f"seed-{seed}-SCORED.json"
            pp=RESULTS/"pipeline"/folder/f"seed-{seed}-SCORED.json"
            inf=HEAVY/f"runs/IA03/inference/dev/{folder}/seed-{seed}"
            c,p=read(cp),read(pp); r=read(inf/"INFERENCE_RECEIPT.json"); o=p["overall"]
            pred=inf/"dev-predictions.jsonl"
            if r["documents"]!=640 or r["gold_targets_read"] or r["source_map_read"] or r["encoder_forward_passes"]!=0:
                raise RuntimeError(f"inference receipt violates blind lock contract: {inf}")
            if sha(pred)!=r["prediction_file_sha256"]: raise RuntimeError(f"prediction lock hash mismatch: {pred}")
            if model=="P0" and not p["historical_p0_exact_prediction_replay"]:
                raise RuntimeError(f"P0 did not reproduce historical predictions: {pp}")
            row={"seed":seed,"typed_f1":c["exact_typed_span"]["f1"],
                 "typed_precision":c["exact_typed_span"]["precision"],"typed_recall":c["exact_typed_span"]["recall"],
                 "existence_ap":c["primary_existence_ap"],
                 "gold_boundary_type_accuracy":c["conditional_type_accuracy_at_gold_boundary"],
                 "top10_coverage":c["candidate_top_k_gold_coverage"]["10"]["recall"],
                 "local_boundary_rank1":c["candidate_local_boundary_rank1"]["rate"],
                 "nested_recall":c["nested_mentions"]["recall"],"elapsed_seconds":r["elapsed_seconds"],
                 "peak_vram_bytes":r["peak_vram_bytes"],"complete_document_exact":o["complete_document_exact"],
                 "complete_root_exact":p["counterfactual_roots"]["complete_root_exact"],
                 "false_merges":o["false_merge_count"],"candidate_score_sha256":r["candidate_scores_sha256"],
                 "prediction_sha256":r["prediction_file_sha256"],"historical_p0_exact_replay":p.get("historical_p0_exact_prediction_replay",False)}
            for k in PIPE_KEYS: row[k]=o[k]
            row["unresolved_mention"]=o["unresolved/unresolved_mention"]
            row["unresolved_participant"]=o["unresolved_participant"]
            row["attributes"]={k.split("/",1)[1]:o[k] for k in o if k.startswith("record_attribute_accuracy/")}
            seed_rows.append(row);cand_rows.append(c);pipe_rows.append(p)
            agg["evidence_hashes"][f"{model}-seed-{seed}"]={"candidate_score":sha(cp),"pipeline_score":sha(pp),
                "prediction":r["prediction_file_sha256"],"inference_receipt":sha(inf/"INFERENCE_RECEIPT.json")}
        stats={}
        for k in ("typed_f1","existence_ap","gold_boundary_type_accuracy","top10_coverage","local_boundary_rank1","nested_recall","elapsed_seconds"):
            vals=[x[k] for x in seed_rows]
            stats[k]={"mean":mean(vals),"min":min(vals),"max":max(vals)}
        for k in PIPE_KEYS:
            vals=[x[k]["f1"] for x in seed_rows]
            stats[k]={"mean":mean(vals),"min":min(vals),"max":max(vals)}
        stats["complete_documents_exact_total"]=sum(x["complete_document_exact"] for x in seed_rows)
        stats["complete_roots_exact_total"]=sum(x["complete_root_exact"] for x in seed_rows)
        attrs={}
        for key in ("attribution_entity","attribution_kind","directionality","event_role","modality","polarity","temporal_scope","temporal_state","role"):
            good=sum(x["attributes"].get(key,{}).get("correct",0) or 0 for x in seed_rows)
            den=sum(x["attributes"].get(key,{}).get("denominator",0) or 0 for x in seed_rows)
            attrs[key]={"correct":good,"denominator":den,"accuracy":good/den if den else None}
        fam={}
        for f in FAMILIES:
            vals=[]
            for seed,p in zip(SEEDS,pipe_rows,strict=True):
                x=p["family_results"][f]
                vals.append({"seed":seed,"documents":x["documents"],
                    "mention_f1":x["mention_span_type"]["f1"],"coref_b3_f1":x["coreference_b_cubed"]["f1"],
                    "directed_f1":x["relation_directed"]["f1"],"symmetric_f1":x["relation_symmetric"]["f1"],
                    "reciprocal_f1":x["relation_reciprocal"]["f1"],"event_f1":x["event_detection"]["f1"],
                    "record_f1":x["complete_record"]["f1"],"complete_docs":x["complete_document_exact"]})
            fam[f]={"seed_results":vals,"seed_mean":{k:mean(x[k] for x in vals) for k in vals[0] if k not in ("seed","documents")}}
        agg["models"][model]={"label":folder,"documents_per_seed":640,"seed_results":seed_rows,
            "seed_mean_range":stats,"pooled_attribute_accuracy":attrs,"family_results":fam,
            "strict_root_exact_vector":{str(seed):p["counterfactual_roots"]["complete_root_exact_vector"] for seed,p in zip(SEEDS,pipe_rows,strict=True)},
            "all_prediction_documents_structurally_valid":all(p["overall"]["invalid_prediction_documents"]==0 for p in pipe_rows),
            "gold_upstream_inputs_used":False}
    agg_path=write_json("IA03-AGGREGATE-METRICS.json",agg)
    contract=read(IA03/"IA03_EXECUTION_CONTRACT_V01.json")
    registry={"schema":"kestrel.ia03.architecture-registry.v1","developmental_only":True,
        "contract_sha256":sha(IA03/"IA03_EXECUTION_CONTRACT_V01.json"),
        "candidates":[
         {"id":"P0","name":"Uniform-trained multiclass incumbent","origin":"IA01 checkpoint reused unchanged",
          "new_ia03_fits":False,"parameters":1609082,"decision":"Original eight-class argmax",
          "dev":agg["models"]["P0"]["seed_mean_range"]},
         {"id":"P1","name":"Weighted marginal-existence objective","origin":"IA03 head-only training",
          "new_ia03_fits":True,"selected_lambda_exist":1.5,"selection_population":"TRAIN validation only",
          "train_validation_exact_typed_f1":{"1.5":0.9442647898040708,"2.0":0.9429167456855679,"3.0":0.8722436122},
          "parameters":1609082,"dev":agg["models"]["P1"]["seed_mean_range"]},
         {"id":"P2","name":"Factorized existence and conditional-type heads","origin":"IA03 head-only training",
          "new_ia03_fits":True,"parameters":1609082,"existence_head_parameters":257,"conditional_type_head_parameters":1799,
          "decision":"existence logit >= 0; conditional type argmax","dev":agg["models"]["P2"]["seed_mean_range"]}],
        "P3":"Not run; layer mixing not part of this frozen comparison.",
        "selection_disposition":"No universal winner. P1/P2 did not improve mean exact typed-span F1 over P0; P2 raised mean existence AP and local boundary rank, with seed variability.",
        "substrate_attribution":"Not tested against matched random-weight or from-scratch baselines."}
    write_json("IA03-ARCHITECTURE-REGISTRY.json",registry)
    train=[]
    for rp in sorted(HEAVY.glob("runs/IA03/*/seed-*/TRAINING_RECEIPT.json")):
        t=read(rp)
        if t.get("mode") not in ("P1","P2"): continue
        d=rp.parent
        train.append({"run":str(d.relative_to(HEAVY)).replace("\\","/"),"mode":t["mode"],"seed":t["seed"],
          "lambda_exist":t.get("lambda_exist"),"updates":t["optimizer_updates"],"elapsed_seconds":t["elapsed_seconds"],
          "parameters":t["trainable_parameters"],"peak_vram_bytes":t["peak_vram_bytes"],"encoder_forwards":t["frozen_encoder_forward_passes"],
          "dev_targets_read":t["dev_targets_read"],"checkpoint_sha256":sha(d/"checkpoint.pt"),
          "receipt_sha256":sha(rp),"trace_sha256":sha(d/"TRAINING_TRACE.jsonl"),"device":t["device"]})
    interrupted=HEAVY/"runs/IA03/attempt-archive/P1-lambda-3-seed101-attempt-01-interrupted/INTERRUPTED_ATTEMPT.json"
    it=read(interrupted); total=sum(x["updates"] for x in train)+it["optimizer_updates_completed"]
    sec=sum(x["elapsed_seconds"] for x in train)
    ledger={"schema":"kestrel.ia03.training-exposure-ledger.v1","developmental_only":True,
      "train_fit_documents":1957,"train_validation_documents":417,"train_calibration_documents":419,
      "dev_targets_read_for_fitting_or_selection":False,"encoder_forwards":0,"successful_fits":len(train),
      "successful_fit_updates":sum(x["updates"] for x in train),"interrupted_updates":it["optimizer_updates_completed"],
      "actual_total_optimizer_updates":total,"owner_update_ceiling":7200,"remaining_updates":7200-total,
      "successful_fit_elapsed_seconds":round(sec,3),"successful_fit_gpu_hours":round(sec/3600,3),
      "max_peak_vram_bytes":max(x["peak_vram_bytes"] for x in train),"training_receipts":train,
      "interrupted_attempt":{"path":str(interrupted),"sha256":sha(interrupted),"updates":it["optimizer_updates_completed"],
          "checkpoint_written":it["checkpoint_written"],"reason":it["reason"]},
      "preserved_failures":["P1 lambda-3 seed-101 attempt 1 interrupted after 100 flushed updates for GPU serialization; full retry kept.",
          "One P1 selector invocation failed before selection; versioned path correction preserved.",
          "One pipeline-scoring command failed on malformed shell arguments; failed log retained and corrected scorer result committed."]}
    write_json("IA03-TRAINING-EXPOSURE-LEDGER.json",ledger)
    pareto={"schema":"kestrel.ia03.pareto-candidates.v1","developmental_only":True,"no_scalar_winner":True,"candidates":[]}
    for m in MODELS:
        s=agg["models"][m]["seed_mean_range"]
        pareto["candidates"].append({"id":m,"parameters":1609082,"new_ia03_fits":m!="P0",
          "mean_typed_f1":s["typed_f1"],"mean_existence_ap":s["existence_ap"],
          "mean_coref_b3_f1":s["coreference_b_cubed"],"mean_directed_f1":s["relation_directed"],
          "mean_event_f1":s["event_detection"],"mean_complete_record_f1":s["complete_record"],
          "complete_document_exact_total_repeated":s["complete_documents_exact_total"],
          "mean_inference_seconds_640_docs":s["elapsed_seconds"]})
    write_json("IA03-PARETO-CANDIDATES.json",pareto)
    checks=[]
    for m,folder in MODELS.items():
        for seed in SEEDS:
            inf=HEAVY/f"runs/IA03/inference/dev/{folder}/seed-{seed}"
            cp=HEAVY/(f"runs/IA01/uniform_control/seed-{seed}/checkpoint.pt" if m=="P0" else f"runs/IA03/{'P1-lambda-1.5' if m=='P1' else 'P2-factorized'}/seed-{seed}/checkpoint.pt")
            tr=cp.parent/"TRAINING_RECEIPT.json"
            r=read(inf/"INFERENCE_RECEIPT.json")
            checks.append({"candidate":m,"seed":seed,"checkpoint":str(cp),"checkpoint_sha256":sha(cp),
              "training_receipt":str(tr),"training_receipt_sha256":sha(tr),
              "inference_receipt":str(inf/"INFERENCE_RECEIPT.json"),"inference_receipt_sha256":sha(inf/"INFERENCE_RECEIPT.json"),
              "candidate_scores_sha256":r["candidate_scores_sha256"],"prediction_sha256":r["prediction_file_sha256"]})
    write_json("IA03-CHECKPOINT-MANIFEST.json",{"schema":"kestrel.ia03.checkpoint-manifest.v1",
      "contract_sha256":sha(IA03/"IA03_EXECUTION_CONTRACT_V01.json"),"backbone_modified":False,"protected_access":False,
      "qual_access":False,"checkpoints":checks})
    interface={
      "$schema":"https://json-schema.org/draft/2020-12/schema","$id":"kestrel.semantic-perception.candidate-interface.v1",
      "title":"KESTREL Developmental Semantic Perception Candidate Interface","type":"object",
      "required":["schema_version","document_id","document_utf8_bytes","candidate_generation","candidates","selection"],
      "properties":{"schema_version":{"const":"kestrel.semantic-perception.candidate-interface.v1"},
       "document_id":{"type":"string"},"document_utf8_bytes":{"type":"integer","minimum":0},
       "candidate_generation":{"type":"object","required":["tokenizer_hash","max_width_tokens","policy"],
        "properties":{"tokenizer_hash":{"type":"string"},"max_width_tokens":{"const":32},"policy":{"type":"string"}}},
       "candidates":{"type":"array","items":{"type":"object","required":["occurrence_id","token_span","source_span_utf8","surface_text","existence_score","conditional_type_scores","admission","competing_hypotheses"],
        "properties":{"occurrence_id":{"type":"string","description":"Document-local candidate occurrence, distinct from entity/event identity."},
         "token_span":{"type":"array","minItems":2,"maxItems":2,"items":{"type":"integer"}},
         "source_span_utf8":{"type":"object","required":["start_byte","end_byte"],"properties":{"start_byte":{"type":"integer","minimum":0},"end_byte":{"type":"integer","minimum":0}}},
         "surface_text":{"type":"string"},"existence_score":{"type":"object","required":["value","score_type","calibrated"],"properties":{"value":{"type":"number"},"score_type":{"type":"string"},"calibrated":{"const":False}}},
         "conditional_type_scores":{"type":"object","additionalProperties":{"type":"number"}},
         "conditional_type_prediction":{"type":["string","null"]},
         "admission":{"type":"object","required":["accepted","rule"],"properties":{"accepted":{"type":"boolean"},"rule":{"type":"string"}}},
         "competing_hypotheses":{"type":"array","items":{"type":"string"},"description":"Label-blind overlapping or adjacent candidate occurrence IDs."}}}},
       "selection":{"type":"object","required":["policy","cap","tie_break"],"properties":{"policy":{"type":"string"},"cap":{"type":"integer","minimum":0},"tie_break":{"type":"string"}}},
       "provenance":{"type":"object","properties":{"checkpoint_sha256":{"type":"string"},"feature_cache_sha256":{"type":"string"},"scorer_version":{"type":"string"}}}},
      "additionalProperties":False,
      "semantic_constraints":["UTF-8 source spans use half-open byte offsets.","Overlapping and nested occurrences remain distinct.",
        "Raw existence and type scores are not calibrated probabilities.","Admission is a policy decision, not semantic truth.",
        "Entity identity cluster IDs are separate from occurrence IDs and source coordinates."]}
    write_json("KESTREL-SEMANTIC-PERCEPTION-CANDIDATE-INTERFACE-V01.json",interface)
    print(json.dumps({"models":{m:agg["models"][m]["seed_mean_range"]["typed_f1"] for m in MODELS},
      "successful_fits":len(train),"total_updates":total,"remaining_updates":7200-total,
      "aggregate_sha256":sha(IA03/"IA03-AGGREGATE-METRICS.json")},sort_keys=True))

if __name__=="__main__": main()

