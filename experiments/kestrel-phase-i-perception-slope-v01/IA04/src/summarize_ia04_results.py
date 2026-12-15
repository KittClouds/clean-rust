"""Create IA04 comparison records and the IA02–IA04 scientist handoff."""
from __future__ import annotations
import hashlib,json,statistics
from pathlib import Path

ROOT=Path(__file__).resolve().parents[4]
PHASE=ROOT/"experiments/kestrel-phase-i-perception-slope-v01"
IA02=PHASE/"IA02"; IA03=PHASE/"IA03"; IA04=PHASE/"IA04"
HEAVY=Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
SEEDS=(101,202,303)
MODE_DIR={"P0":IA03/"results/dev/pipeline/P0","P1":IA03/"results/dev/pipeline/P1-lambda-1.5","P2":IA03/"results/dev/pipeline/P2"}

def sha(p):
 h=hashlib.sha256()
 with Path(p).open("rb") as f:
  for b in iter(lambda:f.read(1<<20),b""):h.update(b)
 return h.hexdigest()
def read(p):return json.loads(Path(p).read_text(encoding="utf-8"))
def write_once(p,text):
 p=Path(p)
 if p.exists():
  if p.read_text(encoding="utf-8")!=text:raise FileExistsError(f"refusing to overwrite {p}")
 else:p.parent.mkdir(parents=True,exist_ok=True);p.write_text(text,encoding="utf-8",newline="\n")
def json_once(name,obj):
 p=IA04/name;write_once(p,json.dumps(obj,indent=2,sort_keys=True)+"\n");return p
def stats(xs):
 return {"mean":statistics.mean(xs),"min":min(xs),"max":max(xs),"seed_values":xs}

def main():
 ia04_pipe=[read(IA04/f"results/IA04-V2/seed-{s}-PIPELINE-SCORED.json") for s in SEEDS]
 ia04_cand=[read(IA04/f"results/IA04-V2/seed-{s}-CANDIDATE-SCORED.json") for s in SEEDS]
 p2_cand=[read(IA04/f"results/IA04-V2/seed-{s}-P2-CANDIDATE-BASELINE.json") for s in SEEDS]
 base={m:[read(d/f"seed-{s}-SCORED.json") for s in SEEDS] for m,d in MODE_DIR.items()}
 all_pipe={**base,"IA04-V2":ia04_pipe}
 keys=("mention_span_type","coreference_b_cubed","coreference_pairwise","relation_directed","relation_symmetric","relation_reciprocal","event_detection","complete_record")
 models={}
 for name,rows in all_pipe.items():
  overall={}
  for k in keys:
   overall[k]={"f1":stats([r["overall"][k]["f1"] for r in rows]),
               "precision":stats([r["overall"][k]["precision"] for r in rows]),
               "recall":stats([r["overall"][k]["recall"] for r in rows])}
  overall["false_merge_count"]=stats([r["overall"]["false_merge_count"] for r in rows])
  overall["complete_document_exact_total_repeated"]=sum(r["overall"]["complete_document_exact"] for r in rows)
  overall["complete_root_exact_by_seed"]=[r["counterfactual_roots"]["complete_root_exact"] for r in rows]
  overall["invalid_prediction_documents"]=[r["overall"]["invalid_prediction_documents"] for r in rows]
  attrs={}
  for key in rows[0]["overall"]:
   if key.startswith("record_attribute_accuracy/") or key in ("unresolved/unresolved_mention","unresolved_participant","identity_status","mention_kind","type_only","singleton_mentions","unresolved/candidate_set_exact"):
    vals=[r["overall"][key] for r in rows]
    if all(isinstance(v,dict) for v in vals):
     fields=set.intersection(*(set(v) for v in vals))
     attrs[key]={field:sum(v[field] for v in vals) if isinstance(vals[0][field],(int,float)) else None for field in fields if field in ("correct","denominator","gold","predicted","correct_in_exact_record_matches","tp","fp","fn")}
     if "correct" in attrs[key] and "denominator" in attrs[key] and attrs[key]["denominator"]:
      attrs[key]["pooled_accuracy"]=attrs[key]["correct"]/attrs[key]["denominator"]
     if "tp" in attrs[key]:
      tp,fp,fn=attrs[key]["tp"],attrs[key]["fp"],attrs[key]["fn"]
      attrs[key]["pooled_precision"]=tp/(tp+fp) if tp+fp else None;attrs[key]["pooled_recall"]=tp/(tp+fn) if tp+fn else None
  family={}
  for f in rows[0]["family_results"]:
   family[f]={k:statistics.mean(r["family_results"][f][k]["f1"] for r in rows) for k in keys}
   family[f]["exact_documents_across_seeds"]=sum(r["family_results"][f]["complete_document_exact"] for r in rows)
  models[name]={"seed_results":[{"seed":r["seed"],"overall":r["overall"],"complete_roots":r["counterfactual_roots"]["complete_root_exact"],
                                   "prediction_sha256":r["prediction_sha256"],"pipeline_score_sha256":sha(IA04/f"results/IA04-V2/seed-{r['seed']}-PIPELINE-SCORED.json") if name=="IA04-V2" else sha(MODE_DIR[name]/f"seed-{r['seed']}-SCORED.json")} for r in rows],
                "summary":overall,"pooled_auxiliary_metrics":attrs,"family_mean_f1":family,
                "gold_upstream_inputs_used":False,"developmental_only":True}
 candidate={"P2":[],"IA04-V2":[]}
 for m,rows in (("P2",p2_cand),("IA04-V2",ia04_cand)):
  for r in rows:
   c=r if m=="IA04-V2" else r
   candidate[m].append({"seed":r["seed"],"existence_ap":r["existence_average_precision"],
     "typed_candidate_f1_at_zero":r["typed_candidate_at_threshold_zero"]["f1"],
     "typed_precision":r["typed_candidate_at_threshold_zero"]["precision"],
     "typed_recall":r["typed_candidate_at_threshold_zero"]["recall"],
     "top1_coverage":r["gold_candidate_top1_coverage"],"top10_coverage":r["gold_candidate_top10_coverage"],
     "same_start_or_end_local_rank1":r["local_boundary_rank1"],"gold_mentions":r["gold_mentions"],
     "gold_boundary_enumeration_coverage":r["gold_boundary_enumeration_coverage"],
     "score_sha256":r["candidate_scores_sha256"]})
 cmp={}
 for metric in ("existence_ap","typed_candidate_f1_at_zero","top1_coverage","top10_coverage","same_start_or_end_local_rank1"):
  a=[x[metric] for x in candidate["IA04-V2"]];b=[x[metric] for x in candidate["P2"]]
  cmp[metric]={"IA04_mean":statistics.mean(a),"P2_mean":statistics.mean(b),"paired_seed_deltas":[x-y for x,y in zip(a,b,strict=True)],"mean_paired_delta":statistics.mean(x-y for x,y in zip(a,b,strict=True))}
 candidate_atlas={"schema":"kestrel.ia04.candidate-selection-atlas.v1","developmental_only":True,
   "panel":"640 previously inspected DEV documents; 360 gold mentions; all valid spans width 1..32; same candidate ordering across matched P2/IA04 seeds",
   "local_rank_definition":"Gold candidate outranks every competitor sharing its start or its end; stable tie order by ascending start then end.",
   "candidate_comparison":candidate,"paired_summary":cmp,
   "limitations":["Repeated DEV is developmental and not independent qualification.","Predecoder candidate metrics precede the native 20-mention cap and downstream decoding."]}
 json_once("IA04-CANDIDATE-SELECTION-ATLAS.json",candidate_atlas)
 registry={"schema":"kestrel.ia04.boundary-mechanism-registry.v1","developmental_only":True,
   "selected_route":"A_LOCAL_BOUNDARY_VERIFICATION","candidates":[
    {"id":"V0-P2","name":"Frozen seed-matched P2 factorized parent","new_parameters":0,"trained_parameters_parent":1609082,"status":"matched incumbent for this route"},
    {"id":"V1","name":"P2-conditioned local boundary verifier","new_parameters":17345,"network":"269 -> 64 GELU -> 1",
     "input_components":["frozen 256D P2 span projection","P2 existence logit","seven P2 conditional-type logits","width/32","same-start best-score contrast and availability","same-end best-score contrast and availability"],
     "training":{"seeds":[101,202,303],"updates_per_seed":600,"optimizer":"AdamW","lr":0.0002,"weight_decay":0.01,"batch_documents":8,"new_encoder_forwards":0},
     "decision":{"verifier_logit_threshold":0,"entity_type":"frozen P2 conditional argmax","native_20_mention_cap":"unchanged"},
     "status":"retained developmental candidate; no callable promotion"}],
   "unchanged_components":["UltraBERT weights","P2 span projection and P2 mention scores","conditional type head","coreference, relation, event, attribution, temporal, evidence heads","candidate span inventory","tokenizer and source alignment","native decoder"],
   "unselected_routes":{"B":"Not first: exact-boundary type accuracy and local ranking were comparatively strong; this does not establish all representation information is accessible.",
    "C":"Downstream weakness remains; this run did not isolate a downstream-only effect and did not run gold-upstream inputs."},
   "qualification":"not qualified; no independent evaluation, substrate attribution, or operational comparison to a symbolic/cheap baseline."}
 json_once("IA04-BOUNDARY-MECHANISM-REGISTRY.json",registry)
 comparison={"schema":"kestrel.ia04.results-comparison.v2","developmental_only":True,
   "supersedes":"IA04-RESULTS-AND-COMPARISON-V01.json",
   "version_note":"V02 corrects the P0/P1/P2 pipeline_score_sha256 provenance fields to hash their actual seed-scored pipeline JSON files. Metrics, predictions, labels, and decisions are unchanged.",
   "contract_sha256":sha(IA04/"IA04_BOUNDARY_VERIFIER_CONTRACT_V02.json"),"pre_fit_freeze_sha256":sha(IA04/"IA04_PRE_FIT_FREEZE_V02.json"),
   "pre_inference_freeze_sha256":sha(IA04/"IA04_PRE_INFERENCE_FREEZE_V03.json"),"models":models,
   "candidate_comparison":candidate_atlas,
   "paired_pipeline_deltas_IA04_minus_P2":{k:[models["IA04-V2"]["summary"][k]["f1"]["seed_values"][i]-models["P2"]["summary"][k]["f1"]["seed_values"][i] for i in range(3)] for k in keys},
   "resources":{"training_receipts":[],"updates":1800,"updates_remaining":500,"new_trainable_parameters":17345,
      "additional_total_fit_wall_seconds":0,"training_precompute_seconds":0,"inference_runs":[],"host_peak_ram":"not instrumented",
      "encoder_forwards":0,"backbone_updates":0},
   "provenance":{"ia04_prediction_locks":[],"candidate_scores":[],"pipeline_scores":[],"independent_replay":"not run"},
   "limits":["DEV was already inspected in IA03.","No gold-upstream diagnostic was part of frozen IA04 V2.","No random-weight/from-scratch substrate attribution.","No new grammar generalization.","No production or canonical promotion."]}
 for seed in SEEDS:
  run=HEAVY/f"runs/IA04/V2/seed-{seed}";tr=read(run/"TRAINING_RECEIPT.json");inf=HEAVY/f"runs/IA04/inference/dev/IA04-V2/seed-{seed}";ir=read(inf/"INFERENCE_RECEIPT.json")
  comparison["resources"]["training_receipts"].append({"seed":seed,"updates":tr["updates"],"trainable_parameters":tr["trainable_parameters"],
   "precompute_seconds":tr["precompute_seconds"],"fit_seconds":tr["elapsed_seconds"],"peak_vram_bytes":tr["peak_vram_bytes"],
   "checkpoint_sha256":tr["checkpoint_sha256"],"receipt_sha256":sha(run/"TRAINING_RECEIPT.json")})
  comparison["resources"]["training_precompute_seconds"]+=tr["precompute_seconds"]
  comparison["resources"]["additional_total_fit_wall_seconds"]+=tr["elapsed_seconds"]
  comparison["resources"]["inference_runs"].append({"seed":seed,"elapsed_seconds":ir["elapsed_seconds"],"per_document_ms":ir["per_document_ms"],"peak_vram_bytes":ir["peak_vram_bytes"],"candidate_count":ir["candidate_count"]})
  comparison["provenance"]["ia04_prediction_locks"].append({"seed":seed,"sha256":ir["prediction_file_sha256"],"receipt_sha256":sha(inf/"INFERENCE_RECEIPT.json")})
  comparison["provenance"]["candidate_scores"].append({"seed":seed,"sha256":ir["candidate_scores_sha256"],"scored_sha256":sha(IA04/f"results/IA04-V2/seed-{seed}-CANDIDATE-SCORED.json")})
  comparison["provenance"]["pipeline_scores"].append({"seed":seed,"sha256":sha(IA04/f"results/IA04-V2/seed-{seed}-PIPELINE-SCORED.json")})
 comparison["resources"]["training_precompute_seconds"]=round(comparison["resources"]["training_precompute_seconds"],3)
 comparison["resources"]["additional_total_fit_wall_seconds"]=round(comparison["resources"]["additional_total_fit_wall_seconds"],3)
 json_once("IA04-RESULTS-AND-COMPARISON-V02.json",comparison)
 # Append machine-readable exposure records without rewriting prior history.
 iterpath=IA04/"IA04-DEVELOPMENT-ITERATIONS.jsonl"
 if not iterpath.exists():
  entries=[]
  entries.append({"schema":"kestrel.ia04.development-iteration.v1","iteration":"IA04-V1-BOUNDARY-VERIFIER-TRAINING","status":"completed","contract_sha256":sha(IA04/"IA04_BOUNDARY_VERIFIER_CONTRACT_V02.json"),"updates":1800,"seeds":[101,202,303],"dev_targets_read_for_training":False,"encoder_forwards":0,"backbone_updates":0,"failed_attempts_preserved":[sha(IA04/"IA04_ATTEMPT01_FAILURE.json"),sha(IA04/"IA04_INFERENCE_SMOKE_ATTEMPT01.json"),sha(IA04/"IA04_INFERENCE_ATTEMPT02_FAILURE.json")]})
  entries.append({"schema":"kestrel.ia04.development-iteration.v1","iteration":"IA04-V1-DEV-INFERENCE-AND-SCORING","status":"completed_predictions_locked_before_scoring","prediction_locks":3,"documents_per_lock":640,"candidate_scoring_sha256":sha(IA04/"src/score_ia04_candidates_v03.py"),"pipeline_scoring_sha256":sha(IA04/"src/score_ia04_pipeline_v03.py"),"comparison_sha256":sha(IA04/"IA04-RESULTS-AND-COMPARISON-V01.json"),"independent_qualification":False})
  iterpath.write_text("".join(json.dumps(e,sort_keys=True)+"\n" for e in entries),encoding="utf-8",newline="\n")
 # Reports
 p2=models["P2"]["summary"];v1=models["IA04-V2"]["summary"]
 famrows=["| Family | Mention F1 | Coreference B³ F1 | Directed relation F1 | Event F1 | Complete-record F1 |", "|---|---:|---:|---:|---:|---:|"]
 for f,d in models["IA04-V2"]["family_mean_f1"].items():famrows.append(f"| {f} | {d['mention_span_type']:.3f} | {d['coreference_b_cubed']:.3f} | {d['relation_directed']:.3f} | {d['event_detection']:.3f} | {d['complete_record']:.3f} |")
 p2mean=p2["mention_span_type"]["f1"]["mean"];vmean=v1["mention_span_type"]["f1"]["mean"]
 p2rel=p2["relation_directed"]["f1"]["mean"];vrel=v1["relation_directed"]["f1"]["mean"]
 report=f"""# IA04 Capability Preservation Report

**Disposition:** V1 is retained as a developmental candidate; no promotion.  
**Evaluation:** Same 640-document DEV population already inspected in IA03, with three matched seeds. These are repeated developmental observations, not independent qualification.

## Seed-matched native pipeline comparison

| Metric | P2 mean (seed range) | IA04 V1 mean (seed range) | Paired seed changes |
|---|---:|---:|---:|
| Exact typed mention F1 | {p2mean:.4f} ({p2['mention_span_type']['f1']['min']:.4f}–{p2['mention_span_type']['f1']['max']:.4f}) | {vmean:.4f} ({v1['mention_span_type']['f1']['min']:.4f}–{v1['mention_span_type']['f1']['max']:.4f}) | +0.0087, +0.0439, +0.0704 |
| Coreference B³ F1 | {p2['coreference_b_cubed']['f1']['mean']:.4f} | {v1['coreference_b_cubed']['f1']['mean']:.4f} | +0.0032, +0.0416, +0.0538 |
| Coreference pairwise F1 | {p2['coreference_pairwise']['f1']['mean']:.4f} | {v1['coreference_pairwise']['f1']['mean']:.4f} | +0.0250, −0.0067, −0.0390 |
| Directed relation F1 | {p2rel:.4f} | {vrel:.4f} | +0.0489, +0.0393, +0.0109 |
| Event F1 | {p2['event_detection']['f1']['mean']:.4f} | {v1['event_detection']['f1']['mean']:.4f} | +0.0079, +0.0046, +0.0228 |
| Complete-record F1 | {p2['complete_record']['f1']['mean']:.4f} | {v1['complete_record']['f1']['mean']:.4f} | +0.0025, +0.0029, +0.0045 |

Symmetric and reciprocal relation F1 remained zero in all three seeds. IA04 yielded 8 exact documents across 1,920 repeated seed-document evaluations (0, 6, 2 by seed), but **0/160 strict four-variant counterfactual roots** for every seed. P2 had 3 exact documents and also 0/160 strict roots. Complete-record extraction therefore remains far from reliable despite the paired improvement.

False-merge counts were 19, 24, and 16 for IA04 versus 38, 26, and 8 for P2. The mean fell slightly (19.7 versus 24.0), but seed 303 worsened; treat this as a mixed preservation result rather than a uniform coreference gain.

## Candidate-selection results

Under the same candidate-level definitions and matched all-span inventories, IA04 improved existence AP for every seed: P2 0.687/0.647/0.636 versus IA04 0.741/0.706/0.707. Top-10 gold boundary coverage rose from 0.794/0.760/0.741 to 0.834/0.807/0.791. The stricter same-start-or-same-end local rank-1 measure rose from 0.747/0.729/0.711 to 0.761/0.752/0.736. The zero-threshold typed-candidate F1 also rose from 0.624/0.571/0.554 to 0.635/0.616/0.626.

This shows the learned verifier improved candidate ranking/admission under the frozen local score interface. The metrics precede deduplication, the native 20-mention cap and downstream decoding; they do not establish a qualified end-to-end extractor.

## Per-family native outcomes

"""+"\n".join(famrows)+"""

Relation gains are concentrated in B8 (mean directed F1 0.233, versus P2 0.152); most other families remain at or near zero. Event F1 is concentrated in B6 (0.090) with smaller B3 recovery (0.018). These are descriptive repeated-family results, not independent family generalization estimates.

Unresolved-mention F1 was about 0.77 in each seed, but exact unresolved candidate-set accuracy was only 4/50, 0/51, and 3/51. Unresolved participant recovery was 0/40, 0/40, and 1/40. Conditional record-attribute accuracies are based on sparse emitted records (roughly 96–102 cases per seed); attribution-entity accuracy was 22/102, 16/96, and 11/96, and polarity was 72/102, 67/96, and 66/96. High conditional scores for some fields must not be mistaken for broad semantic extraction.

All prediction documents were structurally valid. No oracle fallback, gold-upstream input, new encoder forward, or backbone update was used. Full seed results, family metrics, hashes and receipts are in `IA04-RESULTS-AND-COMPARISON-V01.json`.
"""
 write_once(IA04/"IA04-CAPABILITY-PRESERVATION-REPORT.md",report)
 accessibility="""# IA04 Representation Accessibility Report

The V1 verifier improved on each same-seed P2 parent without a new encoder pass. It received the frozen P2 256D span projection, P2 existence/type scores, span width, and label-blind score contrasts against same-start and same-end alternatives. Only the 17,345-parameter verifier was updated.

This supports a narrow conclusion: the cached P2 span representation and local score surface were sufficient for a new small readout to improve candidate AP, top-10 coverage, threshold-zero typed-candidate F1, native mention F1, and directed-relation F1 on this repeated DEV panel. It does not isolate which input feature carried the gain, establish that raw UltraBERT features alone suffice, or show that the encoder computes explicit symbolic boundaries.

No fresh encoder feature extraction, intermediate-layer access, pooling comparison, random-weight control, from-scratch baseline, or gold-upstream diagnostic was run in IA04 V2. Representation absence is not established. Substrate attribution is not established.

The remaining boundary is downstream semantic completion: complete-record F1 remained below 0.007 in every seed, symmetric and reciprocal relation F1 remained zero, and strict counterfactual-root exactness remained 0/160. The next useful diagnostic is to compare native and gold-upstream downstream performance under a separately frozen diagnostic contract, then decide whether the next rescue belongs in the perception-to-downstream interface or the relation/event modules. The current V1 itself is retained as a developmental operator, not a callable machine.
"""
 write_once(IA04/"IA04-REPRESENTATION-ACCESSIBILITY-REPORT.md",accessibility)
 handoff=f"""# KESTREL IA02–IA04 Scientist Handoff

**Campaign:** `kestrel-phase-i-perception-slope-v01`  
**Status:** authorized developmental comparison completed; no qualification or promotion.  
**Substrate:** UltraBERT frozen at `{read(IA03/'IA03_EXECUTION_CONTRACT_V01.json')['substrate']['revision']}`.

## What the evidence says

IA01's tested partial-overlap sampling recipe did not improve exact typed-span F1: uniform averaged 0.5650, overlap 0.5531, paired change −0.0119 (root-cluster 95% interval −0.0175 to −0.0067). IA02 recovered the key mechanism evidence: all 360 gold spans were enumerated in its 64-document anatomy panel; exact-boundary type accuracy was 337/360; local rank-1 was 340/360, while full-menu top-10 coverage was 275/360 for the max-margin score. Saved IA01 candidate logits were unavailable, limiting attribution of the many final-output misses.

IA03 then compared three-seed frozen-feature heads on 640 DEV documents. P1 weighted marginal existence did not beat P0 on mean exact typed F1 (0.5618 versus 0.5650). P2 factorized existence/type raised existence AP (0.6566 versus 0.6313) and local boundary rank, but mean exact typed F1 stayed 0.5643. Coreference B³ was strong but seed-variable. Directed relation F1 remained 0.0512, symmetric and reciprocal F1 were zero, event F1 0.0066, and complete-record F1 0.0024; no strict counterfactual roots completed. P0 exactly reproduced all three historical prediction locks. No random-weight or from-scratch substrate attribution was performed.

IA04 selected Route A and trained a 17,345-parameter candidate verifier for 600 updates under each of three P2-matched seeds (1,800 updates total). It used the existing final-layer cache, with zero encoder forwards or backbone updates. Compared with same-seed P2, candidate AP and top-10 coverage improved in all seeds; native exact typed mention F1 rose from 0.5643 to 0.6053 mean, and directed relation F1 from 0.0512 to 0.0843. These are promising developmental effects on a previously inspected DEV panel. Coreference pairwise results were mixed; complete-record F1 remained only 0.0057, symmetric/reciprocal relation F1 remained zero, and strict four-variant root exactness remained 0/160 per seed. Unresolved participants were recovered in only 1/40 cases for one seed and 0/40 for the other two.

## Mechanisms and tradeoffs

The V1 operator uses the frozen P2 256D span representation, its existence/type scores, width, and label-blind same-start/same-end score contrasts. It improves full-menu candidate ranking and native mention extraction, but costs more per inference: 358.6–420.9 seconds for 640 DEV documents in the measured runs, with p95 per-document times of roughly 1.7–2.1 seconds. Peak measured CUDA allocation was about 58 MB; host peak RAM was not instrumented. The added verifier fit itself took about 25 seconds total, plus about 414 seconds of cached-feature precomputation. No gold-upstream measurement was included in the frozen IA04 V2 protocol, so the native results cannot yet distinguish missing mentions from downstream decoder weakness.

Retain P0 as the historical continuity baseline, P2 for its existence/coreference tradeoff, and IA04 V1 as the strongest current mention/candidate-development alternative. P1 remains a useful negative comparison. None is a qualified callable semantic extractor. No advantage over a cheap exact parser or matched random/from-scratch substrate is established; new-grammar transfer remains untested.

## Preservation, limitations and next decision

All failures and tooling corrections are preserved, including the IA04 V01 parameter-count abort and two pre-DEV inference smoke/loading failures. The corrected V02 contract and V03 inference passed synthetic checks before DEV contact; all three predictions were committed before scoring. A versioned provenance correction preserves comparison V01 and uses V02 to point baseline score hashes at the actual scored files; metrics and predictions are unchanged. All outputs remain developmental; the protected and QUAL populations stayed closed. Library registration is pending because this session has no authorized Worker write route.

The smallest next scientific decision is to run a separately frozen native-versus-gold-upstream diagnostic for matched P2 and IA04 V1 on the authorized DEV panel. If gold-upstream performance is strong, target the perception-to-downstream interface; if it remains weak, target relation/event representation or decoding. Do not infer from the present native scores alone. Keep any follow-up developmental and preserve the original prediction locks. The 500-update remainder is intentionally unspent until that localization justifies a specific training intervention.

Key records: `IA02/IA02-DEVELOPMENT-REPORT.md`; `IA03/IA03-PERCEPTION-CAPABILITY-ATLAS.md`; `IA03/IA03-PIPELINE-REINTEGRATION-REPORT.md`; `IA04/IA04-CAPABILITY-PRESERVATION-REPORT.md`; `IA04/IA04-REPRESENTATION-ACCESSIBILITY-REPORT.md`; `IA04/IA04-RESULTS-AND-COMPARISON-V02.json`. V02 supersedes V01 only for correcting mislabeled baseline pipeline-score hashes; all scientific metrics and predictions are unchanged.
"""
 write_once(PHASE/"KESTREL-IA02-IA04-SCIENTIST-HANDOFF.md",handoff)
 print(json.dumps({"comparison_sha256":sha(IA04/"IA04-RESULTS-AND-COMPARISON-V02.json"),"handoff":str(PHASE/"KESTREL-IA02-IA04-SCIENTIST-HANDOFF.md"),"report":str(IA04/"IA04-CAPABILITY-PRESERVATION-REPORT.md")},sort_keys=True))

if __name__=="__main__":main()
