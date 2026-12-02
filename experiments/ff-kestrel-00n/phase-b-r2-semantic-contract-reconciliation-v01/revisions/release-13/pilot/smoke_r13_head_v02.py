"""CPU-only head/loss smoke with random tensors; does not load or run UltraBERT."""
from __future__ import annotations
import hashlib,json,sys
from pathlib import Path
import numpy as np
import torch
from pilot_tasks import build_targets
from r13_model import R13Extractor,LayerMixer
from train_r13 import doc_losses

ROOT=Path(__file__).resolve().parents[1];PILOT=ROOT/"pilot";DATA=PILOT/"dataset-r13-unique-train-full-dev";SOURCE=ROOT.parents[1]
sys.path.insert(0,str(SOURCE/"vendor"/"transformers-5.16.1"))
from transformers import GPT2TokenizerFast
SNAP=SOURCE/"tokenizer"/"models--dmis-lab--UltraBERT-150M"/"snapshots"/"f821af159246ab4ac84669d42533281366bc55ab"
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def rows(p):return [json.loads(x) for x in p.read_text(encoding="utf-8").splitlines()]
def main():
    torch.manual_seed(7101);tok=GPT2TokenizerFast.from_pretrained(str(SNAP),local_files_only=True)
    inputs=rows(DATA/"train"/"input.jsonl");targets={x["document_id"]:x for x in rows(DATA/"train"/"targets.jsonl")};src=rows(DATA/"train"/"source_map.jsonl")
    selected={}
    for x,s in zip(inputs,src):
        for fam in s.get("source_families",[]):selected.setdefault(fam,(x,s))
    model=R13Extractor().eval();mixer=LayerMixer(13).eval()
    count=model.trainable_parameter_count()+sum(p.numel() for p in mixer.parameters())
    if count>=10000000:raise SystemExit(f"head budget failure {count}")
    results={}
    for fam,(x,s) in sorted(selected.items()):
        y=targets[x["document_id"]];enc=tok(x["text"],add_special_tokens=True,truncation=False,return_offsets_mapping=True)
        n=len(enc["input_ids"]);states=torch.randn(n,768)
        built=build_targets(x["text"],y,enc["offset_mapping"])
        sample={"input":x,"target":y,"source":s,"cache":{"offsets_char":enc["offset_mapping"]},"built":built}
        losses=doc_losses(model,states,sample,101)
        if set(losses)!={"mention_span_type","mention_kind_identity","coreference_pair","record_predicate","record_multiplicity","record_roles","record_attributes","attribution_pointer","evidence_span_count_and_selection"}:
            raise SystemExit(f"missing loss path for {fam}: {sorted(losses)}")
        if not all(torch.isfinite(v).all() for vals in losses.values() for v in vals):raise SystemExit(f"nonfinite loss {fam}")
        results[fam]={"random_feature_tokens":n,"losses":{k:len(v) for k,v in losses.items()},"gold_records":len(y["semantic_records"])}
    receipt={"schema":"ff-kestrel-00n.r13-head-smoke.v1","status":"engineering_smoke_pass","encoder_loaded":False,
             "encoder_forward_calls":0,"optimizer_updates":0,"dev_labels_read":False,"selected_train_families":results,
             "head_plus_layer_mixer_parameters":count,"config_sha256":sha(PILOT/"DEV_PILOT_CONFIG_R13_V05.json"),
             "note":"Random CPU token-state tensors exercised the frozen head/loss plumbing only; this is not capability evidence."}
    out=ROOT/"receipts"/"HEAD_INTERFACE_SMOKE_R13_V02.json"
    if out.exists():raise SystemExit("refusing to overwrite smoke receipt")
    out.write_text(json.dumps(receipt,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(receipt,sort_keys=True))
if __name__=="__main__":main()
