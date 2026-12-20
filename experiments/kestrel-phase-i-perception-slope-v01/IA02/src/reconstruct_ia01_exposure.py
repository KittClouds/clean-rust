"""Reconstruct IA01 span-sampler exposure from frozen TRAIN inputs and source."""
from __future__ import annotations

import hashlib
import json
import random
from collections import Counter, defaultdict
from pathlib import Path

from analyze_ia02 import sha256, read_jsonl, write_json


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
IA02 = PHASE / "IA02"
CONTRACT = IA02 / "IA02_EXPOSURE_RECONSTRUCTION_CONTRACT_V01.json"
PILOT = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13/pilot"
PACK = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\partitions\IA01-TRAIN-DATA-V02_COMPONENT_ALLOCATION\train_fit")
RECEIPTS = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\runs\IA01")
OUT = IA02 / "results/IA02-TEACHING-EXPOSURE-COMPARISON.json"
SEEDS = (101, 202, 303)
UPDATES = 600
BATCH = 8
NEGATIVE_QUOTA = 128
HARD_QUOTA = 64
MAX_WIDTH = 32


def rank_bytes(seed: int, text_hash: str, signature: tuple[int,int]) -> bytes:
    raw = json.dumps([seed, "span", text_hash, signature], sort_keys=True,
                     separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    return hashlib.sha256(raw).digest()


def span_keys(offsets: list[list[int]], max_width: int) -> list[tuple[int,int]]:
    valid=[i for i,(a,b) in enumerate(offsets) if b>a]
    return [(i,j+1) for pos,i in enumerate(valid)
            for j in valid[pos:pos+max_width] if j-i+1<=max_width]


def width_bin(width: int) -> str:
    if width==1: return "1"
    if width<=4: return "2-4"
    if width<=8: return "5-8"
    if width<=16: return "9-16"
    return "17-32"


def family_key(source_row: dict) -> str:
    return "+".join(sorted(source_row["source_families"]))


def root_key(source_row: dict) -> str:
    return "+".join(sorted(source_row["source_roots"]))


def verify(contract: dict) -> list[dict]:
    rows=[]
    for item in contract["sources"]:
        path=Path(item["path"])
        if not path.is_absolute(): path=ROOT/path
        actual=sha256(path)
        if actual.lower()!=item["sha256"].lower():
            raise RuntimeError(f"source identity mismatch: {path}")
        rows.append({"path":item["path"],"sha256":actual,"verified":True})
    return rows


def main() -> None:
    contract=json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract["status"]!="FROZEN_BEFORE_EXPOSURE_RECOMPUTATION":
        raise RuntimeError("exposure contract is not frozen")
    verified=verify(contract)
    sys_path=str(PILOT)
    import sys
    sys.path.insert(0,sys_path)
    from pilot_tasks import ENTITY_TYPES, byte_maps, find_token_span

    inputs=read_jsonl(PACK/"input.jsonl")
    targets=read_jsonl(PACK/"target.jsonl")
    source=read_jsonl(PACK/"source_map.jsonl")
    index=read_jsonl(PACK/"feature_index.jsonl")
    n=len(inputs)
    if not (n==len(targets)==len(source)==len(index)==1957):
        raise RuntimeError("IA01 fit pack is not the frozen 1,957-document pack")

    samples=[]
    for ix,(inp,tgt,src,feat) in enumerate(zip(inputs,targets,source,index,strict=True)):
        did=inp["document_id"]
        if any(x["document_id"]!=did for x in (tgt,src,feat)):
            raise RuntimeError(f"TRAIN identity alignment failure at row {ix}")
        offsets=feat["offsets_char"]
        c2b,b2c=byte_maps(inp["text"])
        pos_type={}
        for m in tgt["mentions"]:
            hit=find_token_span(inp["text"],offsets,m["span"],c2b,b2c,evidence=False)
            if hit is None or hit["end"]-hit["start"]>MAX_WIDTH:
                raise RuntimeError(f"TRAIN mention failed frozen candidate alignment: {did} {m['mention_id']}")
            key=(hit["start"],hit["end"])
            if key in pos_type:
                raise RuntimeError(f"two labels share a candidate span: {did} {key}")
            pos_type[key]=m["entity_type"]
        candidates=span_keys(offsets,MAX_WIDTH)
        neg=[key for key in candidates if key not in pos_type]
        tags_by_key={}
        hard=[]; easy=[]
        pos_keys=list(pos_type)
        for key in neg:
            a,b=key; tags=set()
            for pa,pb in pos_keys:
                if a<pb and pa<b:
                    if pa<=a and b<=pb: tags.add("contained_by_gold")
                    elif a<=pa and pb<=b: tags.add("contains_gold")
                    else: tags.add("crosses_gold_boundary")
            tags_by_key[key]=tags
            (hard if tags else easy).append(key)
        samples.append({"input":inp,"target":tgt,"source":src,"offsets":offsets,
                        "positives":pos_type,"candidates":candidates,"negatives":neg,
                        "hard":hard,"easy":easy,"tags":tags_by_key,
                        "text_hash":hashlib.sha256(inp["text"].encode("utf-8")).hexdigest()})

    data={}
    for seed in SEEDS:
        rng=random.Random(seed)
        order=list(range(n)); rng.shuffle(order); cursor=0; presentations=Counter()
        for _ in range(UPDATES):
            if cursor+BATCH>len(order):
                rng.shuffle(order); cursor=0
            for ix in order[cursor:cursor+BATCH]: presentations[ix]+=1
            cursor+=BATCH
        if sum(presentations.values())!=UPDATES*BATCH:
            raise RuntimeError("document presentation reconstruction count mismatch")
        data[seed]=presentations

    run_rows={}; overlap_comparisons={}
    for seed in SEEDS:
        per_seed_sets={}
        for arm in ("uniform_control","overlap_curriculum"):
            pos_total=Counter(); neg_total=Counter(); width_pos=Counter(); width_neg=Counter()
            family=defaultdict(Counter); documents=Counter(); pair_sets={}
            unique_exposure=defaultdict(Counter); hard_selected=Counter(); hard_available=Counter()
            per_doc_selection={}
            for ix,s in enumerate(samples):
                reps=data[seed][ix]
                if not reps: continue
                documents["unique_seen_docs"]+=1
                documents["document_presentations"]+=reps
                fam=family_key(s["source"])
                family[fam]["unique_train_documents"]+=1
                family[fam]["document_presentations"]+=reps
                ranked=sorted(s["negatives"],key=lambda c:rank_bytes(seed,s["text_hash"],c))
                initial_hard_n=0
                if arm=="uniform_control":
                    selected=ranked[:NEGATIVE_QUOTA]
                else:
                    hard_ranked=sorted(s["hard"],key=lambda c:rank_bytes(seed,s["text_hash"],c))
                    easy_ranked=sorted(s["easy"],key=lambda c:rank_bytes(seed,s["text_hash"],c))
                    initial_hard_n=min(HARD_QUOTA,len(hard_ranked),NEGATIVE_QUOTA)
                    selected=hard_ranked[:initial_hard_n]
                    remaining=NEGATIVE_QUOTA-len(selected)
                    selected.extend(easy_ranked[:remaining]); remaining=NEGATIVE_QUOTA-len(selected)
                    if remaining: selected.extend(hard_ranked[initial_hard_n:initial_hard_n+remaining])
                    hard_available["documents_with_any_hard"]+=int(bool(hard_ranked))
                    hard_available["available_hard_candidates"]+=len(hard_ranked)
                if len(selected)!=min(NEGATIVE_QUOTA,len(s["negatives"])):
                    raise RuntimeError(f"sampler failed to fill quota at {s['input']['document_id']}")
                selected_hard_n=sum(bool(s["tags"][key]) for key in selected)
                if arm=="overlap_curriculum":
                    hard_selected["selected_any_overlap_candidates"]+=selected_hard_n*reps
                    hard_selected["selected_any_overlap_unweighted_per_unique_doc"]+=selected_hard_n
                    hard_selected["initial_hard_quota_candidates"]+=initial_hard_n*reps
                    hard_selected["backfilled_hard_after_easy_exhaustion"]+=max(0,selected_hard_n-initial_hard_n)*reps
                selected_set=set(selected); pair_sets[ix]=selected_set
                per_doc_selection[ix]=selected_set
                family[fam]["positive_span_presentations"]+=len(s["positives"])*reps
                family[fam]["negative_span_presentations"]+=len(selected)*reps
                for key,typ in s["positives"].items():
                    pos_total[typ]+=reps; width_pos[width_bin(key[1]-key[0])]+=reps
                    unique_exposure[("positive",ix,key)]["exposures"]+=reps
                for key in selected:
                    neg_total["all"]+=reps; width_neg[width_bin(key[1]-key[0])]+=reps
                    tags=s["tags"][key]
                    neg_total["overlap_hard" if tags else "disjoint_easy"]+=reps
                    if tags:
                        for tag in tags: neg_total[tag]+=reps
                    unique_exposure[("negative",ix,key)]["exposures"]+=reps
            # Count unique roots and family presence from source-map identities.
            for fam in sorted({family_key(s["source"]) for s in samples}):
                roots={root_key(samples[ix]["source"]) for ix in range(n)
                       if family_key(samples[ix]["source"])==fam and data[seed][ix]>0}
                family[fam]["unique_roots_seen"]=len(roots)
            exposures=[v["exposures"] for v in unique_exposure.values()]
            hist=Counter("1" if e==1 else "2-5" if e<=5 else "6-10" if e<=10 else ">10" for e in exposures)
            unique_total=len(exposures)
            receipt_path=RECEIPTS/arm/f"seed-{seed}"/"TRAINING_RECEIPT.json"
            receipt=json.loads(receipt_path.read_text(encoding="utf-8"))
            run_rows[f"{arm}/seed-{seed}"]={
                "status":"RECONSTRUCTED_FROM_FROZEN_SAMPLER_AND_TRAIN_INPUTS",
                "documents":{"fit_documents":n,"unique_documents_seen":documents["unique_seen_docs"],
                             "document_presentations":documents["document_presentations"],
                             "presentation_count_distribution":dict(Counter(map(str,data[seed].values())))},
                "candidate_presentations":{"positive_total":sum(pos_total.values()),"positive_by_entity_type":dict(pos_total),
                    "negative_total":neg_total["all"],"negative_by_overlap_classification":dict(neg_total),
                    "positive_by_token_width":dict(width_pos),"negative_by_token_width":dict(width_neg),
                    "unique_doc_candidate_instances":unique_total,"repeated_doc_candidate_instances":sum(e>1 for e in exposures),
                    "candidate_exposure_histogram":dict(hist),"mean_repetitions_per_unique_candidate":float(sum(exposures)/unique_total) if unique_total else None},
                "overlap_sampler_diagnostics":({"hard_quota":HARD_QUOTA,"hard_available_candidates_in_seen_docs":hard_available["available_hard_candidates"],
                                                "unique_docs_with_any_hard":hard_available["documents_with_any_hard"],
                                                "initial_hard_quota_negative_presentations":hard_selected["initial_hard_quota_candidates"],
                                                "selected_any_overlap_negative_presentations":hard_selected["selected_any_overlap_candidates"],
                                                "backfilled_overlap_negative_presentations_after_easy_exhaustion":hard_selected["backfilled_hard_after_easy_exhaustion"],
                                                "hard_selection_is_any_interval_overlap":True} if arm=="overlap_curriculum" else None),
                "per_family":{"%s"%fam:dict(c) for fam,c in sorted(family.items())},
                "logged_training_receipt":{"receipt_sha256":sha256(receipt_path),"updates":receipt.get("updates"),
                    "mean_loss_by_task":receipt.get("mean_loss_by_task"),"missing_telemetry_reason":receipt.get("missing_telemetry_reason"),
                    "execution_exception":receipt.get("execution_exception"),"elapsed_seconds":receipt.get("elapsed_seconds"),
                    "peak_vram_bytes":receipt.get("peak_vram_bytes")}}
            per_seed_sets[arm]=pair_sets
        for ix in range(n):
            u=per_seed_sets["uniform_control"].get(ix,set()); o=per_seed_sets["overlap_curriculum"].get(ix,set())
            inter=len(u&o); union=len(u|o)
            overlap_comparisons.setdefault(str(seed),[]).append({"document_id":samples[ix]["input"]["document_id"],
                "family":family_key(samples[ix]["source"]),"root":root_key(samples[ix]["source"]),
                "uniform_negative_count":len(u),"overlap_negative_count":len(o),"intersection":inter,
                "jaccard":inter/union if union else 1.0,"same_selection":u==o})

    comparisons={}
    for seed,rows in overlap_comparisons.items():
        seen=[r for r in rows if r["uniform_negative_count"] or r["overlap_negative_count"]]
        comparisons[seed]={"documents_with_any_presentations":len(seen),
                           "same_128_negative_set_documents":sum(r["same_selection"] for r in seen),
                           "changed_negative_set_documents":sum(not r["same_selection"] for r in seen),
                           "mean_negative_set_jaccard":sum(r["jaccard"] for r in seen)/len(seen) if seen else None,
                           "jaccard_distribution":dict(Counter("1.0" if r["jaccard"]==1 else "0.75-<1" if r["jaccard"]>=.75 else "0.5-<.75" if r["jaccard"]>=.5 else "<.5" for r in seen))}

    output={"schema":"kestrel.ia02.teaching-exposure-comparison.v1",
            "implementation":{"version":"v02_corrected_overlap_selection_count",
                              "script_sha256":sha256(Path(__file__)),
                              "supersedes":"results/archive/IA02-TEACHING-EXPOSURE-COMPARISON_ATTEMPT01.json",
                              "superseded_attempt_sha256":"99715e184f04c9693a83322e2d685c800645c0d8cb6f7c194c83c53219794c61",
                              "correction":"The first receipt counted only the initial 64 hard candidates, omitting hard candidates appended after the easy pool was exhausted. This version counts actual selected candidates by the frozen any-overlap predicate."},
            "developmental_only":True,"analysis_contract_sha256":sha256(CONTRACT),"source_verification":verified,
            "population":{"fit_documents":n,"fit_roots":len({root for r in source for root in r["source_roots"]}),
                          "fit_components":494,"documents_per_family":dict(Counter(fam for r in source for fam in r["source_families"])),
                          "training_presentation_count_per_run":UPDATES*BATCH,"same_document_order_across_arms_per_seed":True},
            "sampling":{"negative_quota_per_document":NEGATIVE_QUOTA,"overlap_hard_quota":HARD_QUOTA,
                        "uniform":"deterministic SHA256-rank sample over all span negatives",
                        "overlap":"all positives + up to 64 any-overlap negatives, fill from disjoint candidates then remaining overlap candidates",
                        "overlap_categories_nonexclusive":["contained_by_gold","contains_gold","crosses_gold_boundary"],
                        "candidate_width_max_tokens":MAX_WIDTH},
            "run_exposure":run_rows,"paired_sampler_change":comparisons,
            "limitations":["Candidate presentation counts are reconstructed from exact deterministic source code, fit inputs and seed/order rules; candidate-level exposure was not logged at training time.",
                           "Per-candidate loss, gradients, or causal task-loss contribution cannot be recovered. Mean task losses are reported only when present in the immutable receipts.",
                           "Uniform seed 101 lacks per-task mean-loss telemetry; its retained receipt records a post-checkpoint logging exception. The missing values are not imputed.",
                           "The sampler's 'hard' condition is any strict interval overlap, not crossing-only partial overlap; nested containment and containing spans are included.",
                           "This is a reconstructed exposure audit, not a rerun of training and not a new evaluation sample."]}
    write_json(OUT,output)
    print(json.dumps({"contract_sha256":sha256(CONTRACT),"output_sha256":sha256(OUT),
        "runs":{k:{"positive":v["candidate_presentations"]["positive_total"],"negative":v["candidate_presentations"]["negative_total"],
                   "family_docs":v["documents"]["unique_documents_seen"]} for k,v in run_rows.items()},
        "paired_sampler_change":comparisons},indent=2))


if __name__=="__main__":
    main()
