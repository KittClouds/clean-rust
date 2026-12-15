"""TRAIN-only task-prior census; v3 verifies tokenizer provenance."""
from __future__ import annotations
import collections,hashlib,json,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];PILOT=ROOT/"pilot";DATA=PILOT/"dataset-r13-unique-train-full-dev"
SOURCE=ROOT.parents[1];sys.path.insert(0,str(SOURCE/"vendor"/"transformers-5.16.1"))
from transformers import GPT2TokenizerFast
from pilot_tasks import ENTITY_TYPES,PREDICATES,build_targets,tuple_candidates
SNAPSHOT=Path(r"C:\Users\shuga\.cache\huggingface\hub\models--dmis-lab--UltraBERT-150M\snapshots\f821af159246ab4ac84669d42533281366bc55ab")
TOKENIZER_HASHES={"tokenizer.json":"38734bb17ef19f84c67b5eb5692bea19801ffd02cb5c5ffc11429e76b0242e08",
                  "tokenizer_config.json":"3a612a73deb56eb875a917534a2436ee1934e0c6b9458e28b326cb3bfb4661a9"}
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    for name,expected in TOKENIZER_HASHES.items():
        if sha(SNAPSHOT/name)!=expected:raise SystemExit(f"pinned tokenizer hash mismatch: {name}")
    tokenizer=GPT2TokenizerFast.from_pretrained(str(SNAPSHOT),local_files_only=True)
    inputs=[json.loads(x) for x in (DATA/"train"/"input.jsonl").read_text(encoding="utf-8").splitlines()]
    targets=[json.loads(x) for x in (DATA/"train"/"targets.jsonl").read_text(encoding="utf-8").splitlines()]
    if len(inputs)!=len(targets):raise SystemExit("TRAIN input/target count mismatch")
    span_counts=collections.Counter();coref_counts=collections.Counter();predicate_counts=collections.Counter();docs=[]
    for x,y in zip(inputs,targets):
        if x["document_id"]!=y["document_id"]:raise SystemExit("TRAIN join mismatch")
        enc=tokenizer(x["text"],add_special_tokens=True,truncation=False,return_offsets_mapping=True)
        built=build_targets(x["text"],y,enc["offset_mapping"],max_mention_width=32,max_evidence_width=48)
        positive=built["mentions"]
        for key in built["all_mention_candidates"]:
            ann=built["mentions"].get(key)
            span_counts["none" if ann is None else ann["mention"]["entity_type"]]+=1
        resolved=[i for i,m in enumerate(y["mentions"]) if m["entity_cluster_id"] is not None]
        unresolved=[i for i,m in enumerate(y["mentions"]) if m["identity_status"]=="unresolved"]
        refs={u["mention_id"]:set(u["candidate_cluster_ids"]) for u in y["unresolved_references"]}
        for ix,i in enumerate(resolved):
            for j in resolved[ix+1:]:coref_counts["same_identity" if y["mentions"][i]["entity_cluster_id"]==y["mentions"][j]["entity_cluster_id"] else "different"]+=1
        for i in unresolved:
            cands=refs.get(y["mentions"][i]["mention_id"],set())
            for j in resolved:coref_counts["unresolved_candidate_antecedent" if y["mentions"][j]["entity_cluster_id"] in cands else "different"]+=1
        tuples=tuple_candidates(built["node_order"],4);positive_pairs=set()
        for key,recs in built["positive_records"].items():
            for rec in recs:positive_pairs.add((key,rec["record"]["predicate"]))
        total=len(tuples)*len(PREDICATES);pos=sum((t,p) in positive_pairs for t in tuples for p in PREDICATES)
        predicate_counts["positive"]+=pos;predicate_counts["none"]+=total-pos
        docs.append({"document_id":x["document_id"],"candidate_spans":len(built["all_mention_candidates"]),"positive_span_mentions":len(positive),
                     "candidate_tuples":len(tuples),"positive_tuple_predicates":len(positive_pairs)})
    out={"schema":"ff-kestrel-00n.r13-task-prior-census.v1","train_only":True,"dev_targets_read":False,"encoder_forward_calls":0,
         "train_input_sha256":sha(DATA/"train"/"input.jsonl"),"train_target_sha256":sha(DATA/"train"/"targets.jsonl"),
         "documents":len(inputs),"tokenizer_hashes":TOKENIZER_HASHES,"span_candidate_classes":dict(sorted(span_counts.items())),"coreference_pair_classes":dict(sorted(coref_counts.items())),
         "tuple_predicate_classes":dict(sorted(predicate_counts.items())),"null_is_majority":{
             "mention_span":span_counts["none"]>max((v for k,v in span_counts.items() if k!="none"),default=0),
             "tuple_predicate":predicate_counts["none"]>predicate_counts["positive"],
             "coreference":coref_counts["different"]>max((v for k,v in coref_counts.items() if k!="different"),default=0)},
         "prior_action":"The null-only output is the TRAIN-majority action for mention-span and tuple-predicate candidates; it is a lower-bound baseline and emits no records, attributes, or entities.",
         "document_rows_sha256":hashlib.sha256(json.dumps(docs,sort_keys=True,separators=(",",":" )).encode()).hexdigest()}
    path=ROOT/"receipts"/"TASK_PRIOR_CENSUS_R13_V03.json"
    if path.exists():raise SystemExit("refusing to overwrite task prior census")
    path.write_text(json.dumps(out,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(out,sort_keys=True))
if __name__=="__main__":main()

