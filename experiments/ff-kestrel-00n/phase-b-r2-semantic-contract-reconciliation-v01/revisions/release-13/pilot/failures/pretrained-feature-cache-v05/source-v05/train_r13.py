"""Train one declared R13 frozen-feature lane and seed for exactly its fixed budget."""
from __future__ import annotations
import argparse, collections, hashlib, itertools, json, math, random, time
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F
from runtime_metrics import process_memory_stats

from pilot_tasks import (ENTITY_TYPES, MENTION_KINDS, PREDICATES, ROLES, RECORD_KINDS,
                         DIRECTIONALITIES, POLARITIES, MODALITIES, TEMPORAL_STATES,
                         TEMPORAL_SCOPES, SOURCE_KINDS, build_targets, sample_candidates,
                         tuple_candidates, stable_rank)
from r13_model import R13Extractor, LayerMixer

ROOT=Path(__file__).resolve().parents[1]
PILOT=ROOT/"pilot"
DATA=PILOT/"dataset-r13-unique-train-full-dev"
CFG=json.loads((PILOT/"DEV_PILOT_CONFIG_R13_V05.json").read_text(encoding="utf-8"))
DEVICE=torch.device("cuda" if torch.cuda.is_available() else "cpu")

def sha(path:Path)->str: return hashlib.sha256(path.read_bytes()).hexdigest()
def jsonl(path:Path): return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]
def byte_maps(text:str):
    c2b=[0]
    for ch in text: c2b.append(c2b[-1]+len(ch.encode("utf-8")))
    return c2b

def evidence_candidates(offsets:list[list[int]], text:str, max_width:int):
    valid=[i for i,(a,b) in enumerate(offsets) if b>a]
    out=[]
    for pos,i in enumerate(valid):
        for j in valid[pos:pos+max_width]:
            if j-i+1>max_width: break
            start=offsets[i][0]
            out.append((i,j+1,0))
            if start<len(text) and text[start].isspace(): out.append((i,j+1,1))
    return out

def pair_candidates(items):
    return list(itertools.combinations(items,2))

def load_examples(split:str,lane_dir:Path):
    inputs=jsonl(DATA/split/"input.jsonl"); targets=jsonl(DATA/split/"targets.jsonl"); src=jsonl(DATA/split/"source_map.jsonl")
    idx=json.loads((lane_dir/f"{split}-index.json").read_text(encoding="utf-8"))
    if not(len(inputs)==len(targets)==len(src)==len(idx)): raise RuntimeError(f"unaligned data/cache rows {split}")
    out=[]
    for x,y,s,m in zip(inputs,targets,src,idx):
        if x["document_id"]!=y["document_id"] or x["document_id"]!=s["document_id"] or x["document_id"]!=m["document_id"]:
            raise RuntimeError("row identity mismatch")
        built=build_targets(x["text"],y,m["offsets_char"],max_mention_width=CFG["model"]["candidate_span_max_width_tokens"],max_evidence_width=CFG["model"]["evidence_candidate_span_max_width_tokens"])
        out.append({"input":x,"target":y,"source":s,"cache":m,"built":built})
    return out

def safe_mean(values:list[torch.Tensor]):
    return torch.stack(values).mean() if values else None

def categorical_loss(logits:torch.Tensor,label:int):
    return F.cross_entropy(logits.unsqueeze(0),torch.tensor([label],device=logits.device))

def _span_chars(sample,offsets,token_key,trim=0):
    a=offsets[token_key[0]][0]+trim; b=offsets[token_key[1]-1][1]
    c2b=byte_maps(sample["input"]["text"])
    return c2b[a],c2b[b]

def _node_features(model,states,sample,span_cache):
    built=sample["built"]; ann=sample["target"]
    mention_z=[]
    for i,m in enumerate(ann["mentions"]):
        hit=next(v["hit"] for v in built["mentions"].values() if v["mention_index"]==i)
        key=(hit["start"],hit["end"])
        if key not in span_cache: span_cache[key]=model.span(states,*key)
        mention_z.append(span_cache[key])
    node_z={}
    for node_id,node in built["nodes"].items():
        node_z[node_id]=torch.stack([mention_z[i] for i in node["mention_indices"]]).mean(dim=0)
    return mention_z,node_z

def doc_losses(model:R13Extractor,states:torch.Tensor,sample:dict,seed:int)->dict[str,torch.Tensor]:
    text=sample["input"]["text"]; text_hash=hashlib.sha256(text.encode("utf-8")).hexdigest()
    ann=sample["target"]; built=sample["built"]; offsets=sample["cache"]["offsets_char"]
    losses=collections.defaultdict(list); span_cache={}
    # Exact mention classification over all positives and a stable sample of nonmentions.
    positives=set(built["mentions"])
    all_spans=[]
    valid=[i for i,(a,b) in enumerate(offsets) if b>a]
    maxw=CFG["model"]["candidate_span_max_width_tokens"]
    for pi,i in enumerate(valid):
        for j in valid[pi:pi+maxw]:
            if j-i+1>maxw: break
            all_spans.append((i,j+1))
    selected=sample_candidates(all_spans,positives,CFG["training"]["negative_sampling"]["span_negatives_per_document"],seed,"span",text_hash)
    span_z=[]; span_labels=[]
    for key in selected:
        z=model.span(states,*key); span_cache[key]=z; span_z.append(z)
        mention=built["mentions"].get(key)
        span_labels.append(0 if mention is None else ENTITY_TYPES.index(mention["mention"]["entity_type"])+1)
    span_logits=model.span_type(torch.stack(span_z))
    losses["mention_span_type"].append(F.cross_entropy(span_logits,torch.tensor(span_labels,device=states.device)))
    for key,annrow in built["mentions"].items():
        z=span_cache.get(key)
        if z is None: z=model.span(states,*key); span_cache[key]=z
        mention=annrow["mention"]
        losses["mention_kind_identity"].append(categorical_loss(model.mention_kind(z),MENTION_KINDS.index(mention["mention_kind"])))
        losses["mention_kind_identity"].append(categorical_loss(model.identity(z),0 if mention["identity_status"]=="resolved" else 1))

    mention_z,node_z=_node_features(model,states,sample,span_cache)
    # Coreference candidates are gold mention pairs during fitting. End-to-end
    # evaluation replaces them with predicted mentions and clusters.
    resolved=[i for i,m in enumerate(ann["mentions"]) if m["entity_cluster_id"] is not None]
    unresolved=[i for i,m in enumerate(ann["mentions"]) if m["identity_status"]=="unresolved"]
    refs={u["mention_id"]:set(u["candidate_cluster_ids"]) for u in ann["unresolved_references"]}
    pair_labels={}
    for i,j in pair_candidates(resolved):
        pair_labels[(i,j)]=1 if ann["mentions"][i]["entity_cluster_id"]==ann["mentions"][j]["entity_cluster_id"] else 0
    for i in unresolved:
        cands=refs.get(ann["mentions"][i]["mention_id"],set())
        for j in resolved:
            key=tuple(sorted((i,j)))
            pair_labels[key]=2 if ann["mentions"][j]["entity_cluster_id"] in cands else 0
    all_pairs=list(pair_labels)
    pos_pairs={p for p,l in pair_labels.items() if l in (1,2)}
    neg_pairs=[p for p,l in pair_labels.items() if l==0]
    neg_pairs.sort(key=lambda p:stable_rank(seed,"coref",text_hash,p))
    chosen=sorted(pos_pairs|set(neg_pairs[:CFG["training"]["negative_sampling"]["coreference_negatives_per_document"]]))
    if chosen:
        pred=[]; labs=[]
        for i,j in chosen:
            zi,zj=mention_z[i],mention_z[j]
            pred.append(model.pair(zi,zj)); labs.append(pair_labels[(i,j)])
        losses["coreference_pair"].append(F.cross_entropy(torch.stack(pred),torch.tensor(labs,device=states.device)))

    # Gold-upstream tuples: the candidate enumerator sees the gold mention
    # clusters only for this training task. End-to-end inference uses predictions.
    all_tuples=tuple_candidates(built["node_order"],CFG["evaluation"]["record_max_arity"])
    pos_tuples=set(built["positive_records"])
    neg_tuples=[t for t in all_tuples if t not in pos_tuples]
    neg_tuples.sort(key=lambda t:stable_rank(seed,"record",text_hash,t))
    chosen_tuples=sorted(pos_tuples|set(neg_tuples[:CFG["training"]["negative_sampling"]["record_negative_tuples_per_document"]]))
    tuple_h={}
    pred_rows=[]; pred_targets=[]
    for key in chosen_tuples:
        z=model.tuple_hidden(states,[node_z[n] for n in key]); tuple_h[key]=z
        target=torch.zeros(len(PREDICATES),device=states.device)
        for rec in built["positive_records"].get(key,[]): target[PREDICATES.index(rec["record"]["predicate"])]=1.0
        pred_rows.append(model.predicate(z)); pred_targets.append(target)
    if pred_rows:
        logits=torch.stack(pred_rows); targets=torch.stack(pred_targets)
        pw=torch.full((len(PREDICATES),),CFG["training"].get("binary_positive_weight",8.0),device=states.device)
        per=F.binary_cross_entropy_with_logits(logits,targets,reduction="none",pos_weight=pw)
        losses["record_predicate"].append(per.mean())

    evidence_all=evidence_candidates(offsets,text,CFG["model"]["evidence_candidate_span_max_width_tokens"])
    gold_evidence_by_rec=collections.defaultdict(set)
    for key,rows in built["evidence"].items():
        for row in rows: gold_evidence_by_rec[row["record_index"]].add(key)
    for key,rec_rows in built["positive_records"].items():
        ztuple=tuple_h.get(key)
        if ztuple is None: ztuple=model.tuple_hidden(states,[node_z[n] for n in key]); tuple_h[key]=ztuple
        nodes=[node_z[n] for n in key]
        by_predicate=collections.defaultdict(list)
        for item in rec_rows:by_predicate[item["record"]["predicate"]].append(item)
        for predicate,instances in by_predicate.items():
            if len(instances)>2:raise ValueError("record multiplicity exceeds frozen two-slot contract")
            pid=PREDICATES.index(predicate)
            base=model.record_base(ztuple,pid)
            losses["record_multiplicity"].append(categorical_loss(model.record_count(base),len(instances)-1))
            instances.sort(key=lambda item:(min(s["start_byte"] for alt in item["record"]["evidence_alternatives"] for s in alt),item["record_index"]))
            for slot,positive in enumerate(instances):
                rec=positive["record"]; cond=model.condition(ztuple,pid,slot)
                roles=[]
                for slot,node_id in enumerate(key):
                    label=ROLES.index(positive["role_by_node"][node_id])
                    roles.append(categorical_loss(model.role_logits(cond,node_z[node_id],slot),label))
                if roles: losses["record_roles"].append(torch.stack(roles).mean())
                for task,layer,vocab,value in (
                    ("record_attributes",model.record_kind,RECORD_KINDS,rec["record_kind"]),
                    ("record_attributes",model.directionality,DIRECTIONALITIES,rec["directionality"]),
                    ("record_attributes",model.polarity,POLARITIES,rec["polarity"]),
                    ("record_attributes",model.modality,MODALITIES,rec["modality"]),
                    ("record_attributes",model.temporal_state,TEMPORAL_STATES,rec["temporal_state"]),
                    ("record_attributes",model.temporal_scope,TEMPORAL_SCOPES,rec["temporal_scope"]),
                    ("record_attributes",model.source_kind,SOURCE_KINDS,rec["attribution"]["source_kind"]),
                ):
                    losses[task].append(categorical_loss(layer(cond),vocab.index(value)))
                resolution=rec["attribution"]["attribution_entity_resolution"]
                resolution_id={"not_applicable":0,"resolved":1,"unresolved":2}[resolution]
                losses["attribution_pointer"].append(categorical_loss(model.attribution_resolution(cond),resolution_id))
                if resolution=="resolved":
                    node_id=f"c:{rec['attribution']['attribution_entity_cluster_id']}"
                    if node_id not in built["nodes"]: raise ValueError("attribution target not in node pool")
                    pointer_target=built["node_order"].index(node_id)
                elif resolution=="not_applicable": pointer_target=len(built["node_order"])
                else: pointer_target=len(built["node_order"])+1
                pointer_nodes=[node_z[n] for n in built["node_order"]]
                losses["attribution_pointer"].append(categorical_loss(model.pointer_logits(cond,pointer_nodes),pointer_target))
                evkeys=sorted(gold_evidence_by_rec[positive["record_index"]])
                if not evkeys or len(rec["evidence_alternatives"])!=1: raise ValueError("unsupported evidence alternative shape")
                count=len(evkeys)
                if count not in (1,2): raise ValueError(f"evidence span count unsupported: {count}")
                losses["evidence_span_count_and_selection"].append(categorical_loss(model.evidence_count(cond),count-1))
                evpos=set(evkeys)
                evneg=[c for c in evidence_all if c not in evpos]
                evneg.sort(key=lambda c:stable_rank(seed,"evidence",text_hash,[positive["record_index"],c]))
                selected_ev=sorted(evpos|set(evneg[:CFG["training"]["negative_sampling"]["evidence_negative_spans_per_positive_record"]]))
                evlog=[]; evlab=[]
                for (si,ej,trim) in selected_ev:
                    sz=span_cache.get((si,ej))
                    if sz is None: sz=model.span(states,si,ej); span_cache[(si,ej)]=sz
                    evlog.append(model.evidence_logits(cond,sz,trim)); evlab.append(1.0 if (si,ej,trim) in evpos else 0.0)
                if evlog:
                    elog=torch.stack(evlog); elab=torch.tensor(evlab,device=states.device)
                    loss=F.binary_cross_entropy_with_logits(elog,elab,reduction="none",pos_weight=torch.tensor(CFG["training"].get("binary_positive_weight",8.0),device=states.device))
                    losses["evidence_span_count_and_selection"].append(loss.mean())
    return {k:v for k,v in losses.items() if v}

def train_lane(lane:str,seed:int,updates:int|None=None):
    if DEVICE.type!="cuda": raise RuntimeError("frozen pilot requires declared RTX 3080 CUDA execution")
    if updates is not None and updates!=CFG["training"]["optimizer_updates_per_seed_condition"]:
        raise RuntimeError("partial budgets are not part of the frozen run contract")
    if lane=="K0_LEX": lane_dir=PILOT/"features"/"k0-static"
    elif lane=="K1_RANDOM": lane_dir=PILOT/"features"/f"random-seed-{seed}"
    elif lane in ("K2_PRETRAINED","K3_LAYER_MIX"): lane_dir=PILOT/"features"/"pretrained"
    else: raise ValueError(lane)
    cache_receipt=json.loads((lane_dir/"FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"))
    if lane=="K0_LEX" and cache_receipt.get("lane")!="k0-static": raise RuntimeError("K0 feature cache mismatch")
    if lane=="K1_RANDOM" and cache_receipt.get("random_seed")!=seed: raise RuntimeError("K1 random seed mismatch")
    if lane in ("K2_PRETRAINED","K3_LAYER_MIX") and cache_receipt.get("phase_a_first_probe_hash")!="9a8b6906a9690bd539b43d6059e4ef9ea75074893f31f5b10b29475a104c52c1":
        raise RuntimeError("pretrained cache did not reproduce Phase A reference probe")
    # The training worker must not read DEV targets. It needs only TRAIN
    # supervision plus the feature-cache index lengths for the shared mmap.
    train=load_examples("train",lane_dir)
    idx_path=lane_dir/"train-index.json"; train_idx=json.loads(idx_path.read_text(encoding="utf-8"))
    dev_idx=json.loads((lane_dir/"dev-index.json").read_text(encoding="utf-8"))
    total_tokens=sum(x["length"] for x in train_idx)+sum(x["length"] for x in dev_idx)
    layers=cache_receipt["layers_saved"]
    mmap=np.load(lane_dir/"features.f32.npy",mmap_mode="r")
    if mmap.shape!=(layers,total_tokens,768): raise RuntimeError(f"feature array shape mismatch {mmap.shape}")
    torch.manual_seed(seed); torch.cuda.manual_seed_all(seed); random.seed(seed); np.random.seed(seed)
    model=R13Extractor().to(DEVICE)
    mixer=LayerMixer(layers).to(DEVICE) if lane=="K3_LAYER_MIX" else None
    parameters=list(model.parameters())+(list(mixer.parameters()) if mixer is not None else [])
    trainable=sum(p.numel() for p in parameters)
    if trainable>=10000000: raise RuntimeError(f"added parameter ceiling exceeded: {trainable}")
    opt=torch.optim.AdamW(parameters,lr=CFG["training"]["learning_rate"],weight_decay=CFG["training"]["weight_decay"])
    loss_weights=CFG["training"]["task_loss_weights"]
    rng=random.Random(seed); order=list(range(len(train))); rng.shuffle(order); cursor=0
    n_updates=CFG["training"]["optimizer_updates_per_seed_condition"]
    torch.cuda.reset_peak_memory_stats(); started=time.perf_counter(); running=collections.defaultdict(list)
    model.train();
    for step in range(1,n_updates+1):
        if cursor+8>len(order): rng.shuffle(order); cursor=0
        batch_ids=order[cursor:cursor+8]; cursor+=8
        task_batch=collections.defaultdict(list); opt.zero_grad(set_to_none=True)
        for ix in batch_ids:
            sample=train[ix]; meta=train_idx[ix]; a,b=meta["start"],meta["start"]+meta["length"]
            feature=torch.from_numpy(np.array(mmap[:,a:b,:],copy=True)).to(DEVICE)
            states=mixer(feature) if mixer is not None else feature[-1]
            per=doc_losses(model,states,sample,seed)
            for task,vals in per.items(): task_batch[task].extend(vals)
        parts=[]
        for task,vals in task_batch.items():
            if task not in loss_weights: raise RuntimeError(f"unregistered loss task {task}")
            task_loss=torch.stack(vals).mean(); parts.append(loss_weights[task]*task_loss); running[task].append(float(task_loss.detach().cpu()))
        if not parts: raise RuntimeError("empty training batch")
        loss=torch.stack(parts).sum()
        if not torch.isfinite(loss): raise RuntimeError(f"nonfinite loss at step {step}")
        loss.backward(); torch.nn.utils.clip_grad_norm_(parameters,CFG["training"]["gradient_clip_norm"]); opt.step()
        if step%100==0: print(json.dumps({"lane":lane,"seed":seed,"step":step,"loss":float(loss.detach().cpu())}),flush=True)
    elapsed=time.perf_counter()-started
    model.eval();
    out=PILOT/"checkpoints"/lane/f"seed-{seed}"
    if out.exists(): raise RuntimeError(f"refusing to overwrite candidate checkpoint {out}")
    out.mkdir(parents=True)
    state={"extractor":model.state_dict()}
    if mixer is not None: state["layer_mixer"]=mixer.state_dict()
    torch.save(state,out/"checkpoint.pt")
    receipt={"schema":"ff-kestrel-00n.r13-trained-head.v1","run_id":CFG["run_id"],"lane":lane,"seed":seed,
             "updates":n_updates,"training_examples":len(train),"trainable_parameters":trainable,"encoder_parameters":151032576 if lane!="K0_LEX" else 0,
             "feature_cache_sha256":cache_receipt["feature_file_sha256"],"checkpoint_sha256":sha(out/"checkpoint.pt"),
             "elapsed_seconds":round(elapsed,3),"updates_per_second":round(n_updates/elapsed,4),
             "peak_vram_bytes":int(torch.cuda.max_memory_allocated()),"final_batch_loss":float(loss.detach().cpu()),
             "process_memory_after_training":process_memory_stats(),
             "mean_loss_by_task":{k:round(float(np.mean(v)),6) for k,v in running.items()},
             "config_sha256":sha(PILOT/"DEV_PILOT_CONFIG_R13_V05.json"),"dev_targets_read":False,"dev_used_for_selection":False}
    (out/"TRAINING_RECEIPT.json").write_text(json.dumps(receipt,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(receipt,sort_keys=True))

def main():
    ap=argparse.ArgumentParser(); ap.add_argument("lane",choices=["K0_LEX","K1_RANDOM","K2_PRETRAINED","K3_LAYER_MIX"]); ap.add_argument("--seed",type=int,required=True)
    a=ap.parse_args()
    if a.seed not in CFG["seeds"]: raise SystemExit("seed not in frozen config")
    train_lane(a.lane,a.seed)
if __name__=="__main__": main()
