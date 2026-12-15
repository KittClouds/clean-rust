"""Predeclared, input-only singleton/batched and repeatability diagnostic."""
from __future__ import annotations
import hashlib,json,sys,time
from pathlib import Path
import numpy as np
import torch

ROOT=Path(__file__).resolve().parents[1];PILOT=ROOT/"pilot";DATA=PILOT/"dataset-r13-unique-train-full-dev"
SOURCE=ROOT.parents[1];sys.path.insert(0,str(SOURCE/"vendor"/"transformers-5.16.1"))
from transformers import AutoConfig,AutoModel,GPT2Tokenizer
from r13_model import R13Extractor,LayerMixer
from runtime_metrics import process_memory_stats
from predict_r13 import (CFG,DEVICE,sha,jsonl,predict_mentions,form_predicted_nodes,node_output_mentions,
                         decode_records,c2b_map)
SELECT_PREFIX="R13-BATCH-DRIFT-v1:"
MODEL_DIR=Path(r"C:\Users\shuga\.cache\huggingface\hub\models--dmis-lab--UltraBERT-150M\snapshots\f821af159246ab4ac84669d42533281366bc55ab")
EXPECTED_PROBE="9a8b6906a9690bd539b43d6059e4ef9ea75074893f31f5b10b29475a104c52c1"

def digest_text(s:str)->str:return hashlib.sha256(s.encode("utf-8")).hexdigest()
def committed_predictions(lane,seed):
    base=PILOT/"predictions"/lane/f"seed-{seed}";lock=json.loads((base/"PREDICTION_LOCK.json").read_text(encoding="utf-8"));p=base/"dev-predictions.jsonl"
    if sha(p)!=lock.get("prediction_file_sha256"):raise RuntimeError(f"primary prediction hash mismatch {lane}/{seed}")
    return {r["document_id"]:r["prediction"] for r in jsonl(p)},sha(base/"PREDICTION_LOCK.json")
def setup():
    if not torch.cuda.is_available():raise RuntimeError("CUDA required by frozen numerical diagnostic")
    torch.set_num_threads(4);torch.use_deterministic_algorithms(True);torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.benchmark=False;torch.set_float32_matmul_precision("highest")
def canonical(pred):
    members={}
    for m in pred["mentions"]:
        if m["entity_cluster_id"] is not None:members.setdefault(m["entity_cluster_id"],[]).append((m["span"]["start_byte"],m["span"]["end_byte"],m["span"]["text"]))
    members={k:tuple(sorted(v)) for k,v in members.items()}
    def ent(cid):return members.get(cid,("missing",cid))
    def part(p):
        if p["resolution_status"]=="resolved":return ("resolved",ent(p["entity_cluster_id"]),p["role"])
        return ("unresolved",tuple(sorted(ent(c) for c in p.get("candidate_cluster_ids",[]))),p["role"])
    mentions=tuple(sorted((m["span"]["start_byte"],m["span"]["end_byte"],m["span"]["text"],m["entity_type"],m["mention_kind"],m["identity_status"],
                           ent(m["entity_cluster_id"]) if m["entity_cluster_id"] is not None else None) for m in pred["mentions"]))
    unresolved=tuple(sorted((next(m["span"]["start_byte"] for m in pred["mentions"] if m["mention_id"]==u["mention_id"]),
                            tuple(sorted(ent(c) for c in u.get("candidate_cluster_ids",[])))) for u in pred["unresolved_references"]))
    records=[]
    for r in pred["semantic_records"]:
        a=r["attribution"]; aid=ent(a["attribution_entity_cluster_id"]) if a.get("attribution_entity_cluster_id") is not None else tuple(sorted(ent(c) for c in a.get("candidate_attribution_entity_cluster_ids",[])))
        records.append((r["record_kind"],r["predicate"],r["directionality"],tuple(sorted(part(p) for p in r["participants"])),r["polarity"],r["modality"],
                        (a["source_kind"],a["attribution_entity_resolution"],aid),r["temporal_state"],r["temporal_scope"],
                        tuple(sorted(tuple(sorted((s["start_byte"],s["end_byte"],s["text"]) for s in alt)) for alt in r["evidence_alternatives"]))))
    return mentions,unresolved,tuple(sorted(records,key=repr))
def first_difference(left,right):
    if left[0]!=right[0]:return "mentions_or_identity_partition"
    if left[1]!=right[1]:return "unresolved_reference_abstention"
    if left[2]==right[2]:return None
    if len(left[2])!=len(right[2]):return "semantic_record_count"
    fields=["record_kind","predicate","directionality","participant_roles_or_identity","polarity","modality","attribution","temporal_state","temporal_scope","evidence"]
    for a,b in zip(left[2],right[2]):
        for i,(x,y) in enumerate(zip(a,b)):
            if x!=y:return "semantic_record_"+fields[i]
    return "semantic_record_order_or_assignment"
def predict_one(model,states,x,meta,mixer=None):
    if mixer is not None:states=mixer(states)
    text=x["text"];offsets=meta["offsets_char"];c2b=c2b_map(text);cache={}
    mentions,cap=predict_mentions(model,states,text,offsets,c2b,cache)
    nodes,order,mc,_=form_predicted_nodes(model,mentions)
    out_mentions,entities,unresolved=node_output_mentions(mentions,nodes,mc,offsets,c2b)
    records,record_cap,raw=decode_records(model,states,nodes,order,text,offsets,c2b,cache)
    pred={"schema_version":"ff-kestrel-00n.semantic-output.v6","document_id":x["document_id"],"document_utf8_bytes":len(text.encode("utf-8")),
          "annotation_completeness":"complete_within_ontology","coverage_notes":[],"mentions":out_mentions,"entity_clusters":entities,
          "unresolved_references":unresolved,"semantic_records":records}
    diag={"candidate_entity_cap_activated":cap,"candidate_record_cap_dropped":record_cap,"uncapped_positive_record_candidates":raw}
    return {"document_id":x["document_id"],"prediction":pred,"diagnostics":diag}
def cache_state(mmap,meta,layers):
    a=meta["start"];b=a+meta["length"]
    return torch.from_numpy(np.array(mmap[:,a:b,:],copy=True)).to(DEVICE)
def make_encoder(lane,seed):
    cfg=AutoConfig.from_pretrained(str(MODEL_DIR),trust_remote_code=True,local_files_only=True)
    if lane=="K1_RANDOM":torch.manual_seed(seed);torch.cuda.manual_seed_all(seed);enc=AutoModel.from_config(cfg,trust_remote_code=True)
    else:enc=AutoModel.from_pretrained(str(MODEL_DIR),trust_remote_code=True,local_files_only=True,output_hidden_states=True,torch_dtype=torch.float32)
    enc=enc.float().eval().to(DEVICE)
    for p in enc.parameters():p.requires_grad_(False)
    if sum(p.numel() for p in enc.parameters())!=151032576:raise RuntimeError("encoder parameter count changed")
    return enc
def main():
    setup()
    # Gate all primary model decisions before any diagnostic re-encoding or DEV target access.
    for lane in ["K0_PRIOR","K0_LEX","K1_RANDOM","K2_PRETRAINED","K3_LAYER_MIX"]:
        for seed in ([101] if lane=="K0_PRIOR" else CFG["seeds"]):
            lock=PILOT/"predictions"/lane/f"seed-{seed}"/"PREDICTION_LOCK.json"
            if not lock.exists():raise RuntimeError(f"primary prediction lock missing: {lane}/{seed}")
    inputs=jsonl(DATA/"dev"/"input.jsonl")
    selected=sorted(inputs,key=lambda x:(digest_text(SELECT_PREFIX+x["document_id"]),x["document_id"]))[:16]
    input_sha=hashlib.sha256("\n".join(x["document_id"] for x in selected).encode()).hexdigest()
    tokenizer=GPT2Tokenizer.from_pretrained(str(MODEL_DIR),local_files_only=True)
    pad_id=tokenizer.eos_token_id
    result={"schema":"ff-kestrel-00n.r13-numerical-stability.v1","run_id":CFG["run_id"],"development_only":True,
            "sample_rule":SELECT_PREFIX+" + document_id; ascending SHA256; first 16","sample_ids_sha256":input_sha,"sample_count":len(selected),
            "sample_document_ids":[x["document_id"] for x in selected],"plan_sha256":sha(PILOT/"NUMERICAL_STABILITY_PLAN_R13_V01.md"),
            "script_sha256":sha(Path(__file__)),"dev_targets_read":False,"family_metadata_read":False,"conditions":{}}
    lane_defs=[("K1_RANDOM",s) for s in CFG["seeds"]]+[("K2_PRETRAINED",s) for s in CFG["seeds"]]+[("K3_LAYER_MIX",s) for s in CFG["seeds"]]
    for lane,seed in lane_defs:
        cache_dir=PILOT/"features"/(f"random-seed-{seed}" if lane=="K1_RANDOM" else "pretrained")
        cache=json.loads((cache_dir/"FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"));idx=json.loads((cache_dir/"dev-index.json").read_text(encoding="utf-8"))
        if lane in ("K2_PRETRAINED","K3_LAYER_MIX") and cache.get("phase_a_first_probe_hash")!=EXPECTED_PROBE:raise RuntimeError("pretrained cache reference probe mismatch")
        committed,primary_lock_sha=committed_predictions(lane,seed)
        byid={m["document_id"]:m for m in idx};mmap=np.load(cache_dir/"features.f32.npy",mmap_mode="r")
        enc=make_encoder(lane,seed);model=R13Extractor().to(DEVICE).eval()
        ckpath=PILOT/"checkpoints"/lane/f"seed-{seed}"/"checkpoint.pt";ck=torch.load(ckpath,map_location=DEVICE,weights_only=True);model.load_state_dict(ck["extractor"])
        mixer=LayerMixer(cache["layers_saved"]).to(DEVICE).eval() if lane=="K3_LAYER_MIX" else None
        if mixer is not None:mixer.load_state_dict(ck["layer_mixer"])
        feat_abs=[];repeat_exact=0;batch_changed=0;doc_results=[];start_all=time.perf_counter();torch.cuda.reset_peak_memory_stats()
        for gstart in range(0,16,8):
            group=selected[gstart:gstart+8];metas=[byid[x["document_id"]] for x in group]
            seqs=[m["input_ids"] for m in metas];maxlen=max(map(len,seqs))
            ids=torch.full((len(seqs),maxlen),int(pad_id),dtype=torch.long,device=DEVICE);mask=torch.zeros_like(ids)
            for i,seq in enumerate(seqs):ids[i,:len(seq)]=torch.tensor(seq,dtype=torch.long,device=DEVICE);mask[i,:len(seq)]=1
            with torch.inference_mode():
                batch_out=enc(input_ids=ids,attention_mask=mask,output_hidden_states=(lane!="K1_RANDOM"),return_dict=True)
                batch_layers=batch_out.hidden_states if lane!="K1_RANDOM" else (batch_out.last_hidden_state,)
            for i,(x,meta) in enumerate(zip(group,metas)):
                length=meta["length"]
                batch_np=np.stack([layer[i,:length].detach().cpu().numpy().astype(np.float32,copy=False) for layer in batch_layers],axis=0)
                base_state=cache_state(mmap,meta,cache["layers_saved"])
                # Recompute the singleton feature packet and demand exact reproduction of the sealed cache.
                oneids=torch.tensor([meta["input_ids"]],dtype=torch.long,device=DEVICE);onemask=torch.ones_like(oneids)
                with torch.inference_mode():one_out=enc(input_ids=oneids,attention_mask=onemask,output_hidden_states=(lane!="K1_RANDOM"),return_dict=True)
                one_layers=one_out.hidden_states if lane!="K1_RANDOM" else (one_out.last_hidden_state,)
                one_np=np.stack([layer[0].detach().cpu().numpy().astype(np.float32,copy=False) for layer in one_layers],axis=0)
                if one_np.shape!=base_state.shape or not np.array_equal(one_np,base_state.detach().cpu().numpy()):raise RuntimeError(f"singleton cache reproduction failed {lane}/{seed}/{x['document_id']}")
                delta=np.abs(batch_np-base_state.detach().cpu().numpy());feat_abs.extend(delta.ravel()[::max(1,delta.size//8192)].tolist())
                batch_state=torch.from_numpy(batch_np.copy()).to(DEVICE)
                primary=predict_one(model,base_state,x,meta,mixer);again=predict_one(model,base_state,x,meta,mixer)
                repeat_equal=primary==again;repeat_exact+=int(repeat_equal)
                primary_matches_commit=canonical(primary["prediction"])==canonical(committed[x["document_id"]])
                if not primary_matches_commit:raise RuntimeError(f"singleton recomputation differs from primary decision: {lane}/{seed}/{x['document_id']}")
                batched=predict_one(model,batch_state,x,meta,mixer);left_sig=canonical(primary["prediction"]);right_sig=canonical(batched)
                diff_category=first_difference(left_sig,right_sig);changed_sig=diff_category is not None
                batch_changed+=int(changed_sig)
                doc_results.append({"document_id":x["document_id"],"feature_max_abs":float(delta.max()),"feature_mean_abs":float(delta.mean()),
                                    "decision_changed":changed_sig,"first_difference":diff_category,"repeat_exact":repeat_equal,
                                    "primary_matches_commit":primary_matches_commit})
        torch.cuda.synchronize()
        result["conditions"].setdefault(lane,{})[str(seed)]={"singleton_cache_sha256":cache["feature_file_sha256"],"checkpoint_sha256":sha(ckpath),
            "reencoded_singletons_exact":len(doc_results),"batch_group_size":8,"max_feature_abs_drift":max(feat_abs,default=0.),
            "sampled_feature_abs_drift_mean":float(np.mean(feat_abs)) if feat_abs else 0.,"decision_changed_documents":batch_changed,
            "decision_change_denominator":len(doc_results),"exact_repeat_documents":repeat_exact,"exact_repeat_denominator":len(doc_results),
            "primary_lock_sha256":primary_lock_sha,"elapsed_seconds":round(time.perf_counter()-start_all,3),
            "peak_vram_bytes":int(torch.cuda.max_memory_allocated()),"process_memory_after_diagnostic":process_memory_stats(),"documents":doc_results}
        result["conditions"][lane][str(seed)]["decision_change_categories"]={}
        for d in doc_results:
            if d["first_difference"] is not None:
                c=d["first_difference"];result["conditions"][lane][str(seed)]["decision_change_categories"][c]=result["conditions"][lane][str(seed)]["decision_change_categories"].get(c,0)+1
        del enc,model,mixer,mmap;torch.cuda.empty_cache()
    result["conditions"]["K0_LEX"]={}
    lane="K0_LEX";seed=101;cache_dir=PILOT/"features"/"k0-static";cache=json.loads((cache_dir/"FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"))
    idx=json.loads((cache_dir/"dev-index.json").read_text(encoding="utf-8"));byid={m["document_id"]:m for m in idx};mmap=np.load(cache_dir/"features.f32.npy",mmap_mode="r")
    committed,primary_lock_sha=committed_predictions(lane,seed)
    model=R13Extractor().to(DEVICE).eval();ckpath=PILOT/"checkpoints"/lane/f"seed-{seed}"/"checkpoint.pt";ck=torch.load(ckpath,map_location=DEVICE,weights_only=True);model.load_state_dict(ck["extractor"])
    repeats=[]
    for x in selected:
        meta=byid[x["document_id"]];state=cache_state(mmap,meta,1)[0]
        a=predict_one(model,state,x,meta);b=predict_one(model,state,x,meta);repeats.append(a==b)
        if canonical(a["prediction"])!=canonical(committed[x["document_id"]]):raise RuntimeError(f"K0 singleton recomputation differs from primary decision: {x['document_id']}")
    result["conditions"][lane][str(seed)]={"feature_cache_sha256":cache["feature_file_sha256"],"batch_drift":"not_applicable_fixed_pointwise_lookup",
        "exact_repeat_documents":sum(repeats),"exact_repeat_denominator":len(repeats),"checkpoint_sha256":sha(ckpath),"primary_lock_sha256":primary_lock_sha,
        "process_memory_after_diagnostic":process_memory_stats()}
    out=PILOT/"receipts"/"NUMERICAL_STABILITY_R13_V01.json"
    if out.exists():raise RuntimeError("refusing to overwrite numerical stability receipt")
    out.write_text(json.dumps(result,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({"receipt":str(out),"sample_sha256":input_sha,"conditions":{k:{s:{q:v.get(q) for q in ("max_feature_abs_drift","decision_changed_documents","decision_change_denominator","exact_repeat_documents","exact_repeat_denominator")} for s,v in d.items()} for k,d in result["conditions"].items()}},sort_keys=True))
if __name__=="__main__":main()
