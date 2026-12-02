"""Input-only majority-none prior baseline for the R13 candidate space."""
import hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];PILOT=ROOT/"pilot";DATA=PILOT/"dataset-r13-unique-train-full-dev"
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    census_path=ROOT/"receipts"/"TASK_PRIOR_CENSUS_R13_V03.json"
    if not census_path.exists():raise SystemExit("TRAIN-only task prior census missing")
    census=json.loads(census_path.read_text(encoding="utf-8"))
    priors=census.get("null_is_majority",{})
    if not all(priors.get(k) for k in ("mention_span","tuple_predicate","coreference")):
        raise SystemExit("all-null task prior is not the TRAIN-majority action for the audited candidate tasks")
    out=PILOT/"predictions"/"K0_PRIOR"/"seed-101"
    if out.exists():raise SystemExit("refusing to overwrite prior predictions")
    out.mkdir(parents=True)
    inputs=[json.loads(x) for x in (DATA/"dev"/"input.jsonl").read_text(encoding="utf-8").splitlines()]
    p=out/"dev-predictions.jsonl"
    with p.open("w",encoding="utf-8",newline="\n") as f:
        for x in inputs:
            text=x["text"]
            pred={"schema_version":"ff-kestrel-00n.semantic-output.v6","document_id":x["document_id"],
                  "document_utf8_bytes":len(text.encode()),"annotation_completeness":"complete_within_ontology","coverage_notes":[],
                  "mentions":[],"entity_clusters":[],"unresolved_references":[],"semantic_records":[]}
            f.write(json.dumps({"document_id":x["document_id"],"prediction":pred,"diagnostics":{"candidate_entity_cap_activated":False,"candidate_record_cap_dropped":0,"uncapped_positive_record_candidates":0,"predicted_mentions":0,"predicted_clusters":0}},ensure_ascii=False,separators=(",",":"))+"\n")
    cfg=Path(__file__).with_name("DEV_PILOT_CONFIG_R13_V06.json")
    receipt={"schema":"ff-kestrel-00n.r13-prediction-lock.v1","run_id":"FF-KESTREL-00N-R13-DEV-PILOT-20261129-06","lane":"K0_PRIOR","seed":101,
             "baseline":"TRAIN-majority null prior for mention-span and tuple-predicate candidates; emits no mentions or records",
             "train_prior_census_sha256":sha(census_path),"examples":len(inputs),"encoder_forward_passes":0,
             "prediction_file_sha256":sha(p),"prediction_file_bytes":p.stat().st_size,"config_sha256":sha(cfg),
             "dev_targets_read":False,"family_or_renderer_metadata_read":False,"prediction_committed_before_scoring":True}
    (out/"PREDICTION_LOCK.json").write_text(json.dumps(receipt,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(receipt,sort_keys=True))
if __name__=="__main__":main()
