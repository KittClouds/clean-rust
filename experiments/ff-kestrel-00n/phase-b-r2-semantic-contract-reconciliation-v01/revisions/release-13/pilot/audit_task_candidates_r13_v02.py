"""Target-only candidate construction audit; deliberately performs no encoder call."""
from __future__ import annotations
import collections, hashlib, json
from pathlib import Path
import sys
from pilot_tasks import build_targets, tuple_candidates

ROOT=Path(__file__).resolve().parents[1]
PILOT=ROOT/"pilot"/"dataset-r13-unique-train-full-dev"
SOURCE=ROOT.parents[1]
sys.path.insert(0,str(SOURCE/"vendor"/"transformers-5.16.1"))
from transformers import GPT2TokenizerFast
SNAPSHOT=SOURCE/"tokenizer"/"models--dmis-lab--UltraBERT-150M"/"snapshots"/"f821af159246ab4ac84669d42533281366bc55ab"

def rows(path): return [json.loads(x) for x in path.read_text(encoding="utf-8").splitlines()]
def main():
    summary={"schema":"ff-kestrel-00n.r13-task-candidate-audit.v1","encoder_forward_calls":0,"splits":{},"role_vocab":[],"scope_vocab":[]}
    tok=GPT2TokenizerFast.from_pretrained(str(SNAPSHOT),local_files_only=True)
    roles=set(); scopes=set()
    for split in ("train","dev"):
        inputs=rows(PILOT/split/"input.jsonl"); targets=rows(PILOT/split/"targets.jsonl"); source=rows(PILOT/split/"source_map.jsonl")
        if not (len(inputs)==len(targets)==len(source)): raise SystemExit(f"length mismatch {split}")
        stats=collections.defaultdict(collections.Counter); max_nodes=0; max_arity=0; max_tuples=0; max_mentions=0
        for x,y,z in zip(inputs,targets,source):
            if x["document_id"]!=y["document_id"] or x["document_id"]!=z["document_id"]: raise SystemExit("document alignment mismatch")
            encoded=tok(x["text"],add_special_tokens=True,truncation=False,return_offsets_mapping=True)
            built=build_targets(x["text"],y,encoded["offset_mapping"])
            arity=max((len(r["record"]["participants"]) for rs in built["positive_records"].values() for r in rs),default=0)
            tuples=len(tuple_candidates(built["node_order"],4))
            max_nodes=max(max_nodes,len(built["node_order"])); max_arity=max(max_arity,arity); max_tuples=max(max_tuples,tuples)
            max_mentions=max(max_mentions,len(y["mentions"]))
            for r in y["semantic_records"]:
                for p in r["participants"]: roles.add(p["role"])
                scopes.add(r["temporal_scope"])
            for fam in z.get("source_families",[z.get("family_id","unknown")]):
                stats[fam]["documents"]+=1
                stats[fam]["gold_mentions"]+=len(y["mentions"])
                stats[fam]["gold_records"]+=len(y["semantic_records"])
                stats[fam]["unresolved_mentions"]+=sum(m["identity_status"]=="unresolved" for m in y["mentions"])
        summary["splits"][split]={"examples":len(inputs),"max_gold_nodes_per_document":max_nodes,"max_gold_mentions_per_document":max_mentions,
                                  "max_record_arity":max_arity,"max_gold_tuple_candidates_per_document":max_tuples,
                                  "family_counts":{k:dict(v) for k,v in stats.items()}}
    summary["role_vocab"]=sorted(roles); summary["scope_vocab"]=sorted(scopes,key=lambda x:"" if x is None else x)
    out=ROOT/"pilot"/"TASK_CANDIDATE_AUDIT_R13_V02.json"
    out.write_text(json.dumps(summary,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(summary,sort_keys=True))
if __name__=="__main__": main()
