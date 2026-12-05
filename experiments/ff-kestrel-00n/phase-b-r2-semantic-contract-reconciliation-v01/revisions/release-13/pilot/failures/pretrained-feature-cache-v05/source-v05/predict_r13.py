"""Inference worker: reads English and frozen features only; never reads gold labels or family metadata."""
from __future__ import annotations
import argparse,hashlib,itertools,json,time
from pathlib import Path
import numpy as np
import torch
from runtime_metrics import process_memory_stats
from r13_model import R13Extractor,LayerMixer
from pilot_tasks import (ENTITY_TYPES,MENTION_KINDS,PREDICATES,ROLES,RECORD_KINDS,DIRECTIONALITIES,
                         POLARITIES,MODALITIES,TEMPORAL_STATES,TEMPORAL_SCOPES,SOURCE_KINDS,
                         tuple_candidates,find_token_span,byte_maps)

ROOT=Path(__file__).resolve().parents[1]; PILOT=ROOT/"pilot"; DATA=PILOT/"dataset-r13-unique-train-full-dev"
CFG=json.loads((PILOT/"DEV_PILOT_CONFIG_R13_V05.json").read_text(encoding="utf-8"))
DEVICE=torch.device("cuda" if torch.cuda.is_available() else "cpu")

def sha(p:Path):return hashlib.sha256(p.read_bytes()).hexdigest()
def jsonl(p:Path):return [json.loads(x) for x in p.read_text(encoding="utf-8").splitlines()]
def c2b_map(text):
    x=[0]
    for ch in text:x.append(x[-1]+len(ch.encode("utf-8")))
    return x
def span_repr(model,states,key,cache):
    if key not in cache:cache[key]=model.span(states,*key)
    return cache[key]
def all_span_keys(offsets,max_width):
    valid=[i for i,(a,b) in enumerate(offsets) if b>a]
    return [(i,j+1) for p,i in enumerate(valid) for j in valid[p:p+max_width] if j-i+1<=max_width]
def evidence_keys(offsets,text,max_width):
    out=[]
    for i,j in all_span_keys(offsets,max_width):
        out.append((i,j,0))
        if offsets[i][0]<len(text) and text[offsets[i][0]].isspace():out.append((i,j,1))
    return out
def output_span(text,offsets,c2b,key,trim_left=0,mention=False):
    a,b=offsets[key[0]][0]+trim_left,offsets[key[1]-1][1]
    if mention:
        while a<b and text[a].isspace():a+=1
        while b>a and text[b-1].isspace():b-=1
    start,end=c2b[a],c2b[b]
    return {"start_byte":start,"end_byte":end,"text":text.encode("utf-8")[start:end].decode("utf-8")}

def predict_mentions(model,states,text,offsets,c2b,span_cache):
    keys=all_span_keys(offsets,CFG["model"]["candidate_span_max_width_tokens"])
    raw=torch.stack([model.span_raw(states,*k) for k in keys])
    z=model.span_proj(raw); logits=model.span_type(z); top=logits.argmax(-1)
    out=[]
    for n,key in enumerate(keys):
        cls=int(top[n].item())
        if cls==0:continue
        margin=float((logits[n,cls]-logits[n,0]).detach().cpu())
        kind=int(model.mention_kind(z[n]).argmax().item())
        identity=int(model.identity(z[n]).argmax().item())
        confidence=float(torch.softmax(logits[n],dim=-1)[cls].detach().cpu())
        span=output_span(text,offsets,c2b,key,mention=True)
        if span["start_byte"]>=span["end_byte"]:continue
        row={"token_key":key,"z":z[n],"span":span,"type":ENTITY_TYPES[cls-1],"kind":MENTION_KINDS[kind],
             "identity":"resolved" if identity==0 else "unresolved","margin":margin,"confidence":confidence}
        out.append(row);span_cache[key]=z[n]
    dedup={}
    for row in out:
        k=(row["span"]["start_byte"],row["span"]["end_byte"])
        if k not in dedup or row["margin"]>dedup[k]["margin"]:dedup[k]=row
    out=list(dedup.values())
    cap=CFG["evaluation"]["candidate_entity_cap_end_to_end"]
    capped=len(out)>cap
    out.sort(key=lambda r:(-r["margin"],r["span"]["start_byte"],r["span"]["end_byte"]))
    out=out[:cap]
    out.sort(key=lambda r:(r["span"]["start_byte"],r["span"]["end_byte"]))
    return out,capped

def form_predicted_nodes(model,mentions):
    parent=list(range(len(mentions)))
    def find(x):
        while parent[x]!=x:parent[x]=parent[parent[x]];x=parent[x]
        return x
    def union(a,b):
        a,b=find(a),find(b)
        if a!=b:parent[max(a,b)]=min(a,b)
    pair_results={}
    for i,j in itertools.combinations(range(len(mentions)),2):
        logits=model.pair(mentions[i]["z"],mentions[j]["z"])
        cls=int(logits.argmax().item()); probs=torch.softmax(logits,dim=-1)
        pair_results[(i,j)]={"class":cls,"prob":probs.detach().cpu().tolist()}
        if mentions[i]["identity"]==mentions[j]["identity"]=="resolved" and cls==1:union(i,j)
    groups={}
    for i,m in enumerate(mentions):
        if m["identity"]=="resolved":groups.setdefault(find(i),[]).append(i)
    sorted_groups=sorted(groups.values(),key=lambda ids:min((mentions[i]["span"]["start_byte"],mentions[i]["span"]["end_byte"]) for i in ids))
    nodes={}; mention_cluster={};
    for ci,ids in enumerate(sorted_groups):
        cid=f"p{ci:04d}"; z=torch.stack([mentions[i]["z"] for i in ids]).mean(dim=0)
        types=[mentions[i]["type"] for i in ids]; typ=max(sorted(set(types)),key=lambda t:(types.count(t),t))
        first=min(mentions[i]["token_key"][0] for i in ids)
        node_id=f"c:{cid}"
        nodes[node_id]={"kind":"cluster","cluster_id":cid,"entity_type":typ,"z":z,"first":first,"candidate_cluster_ids":[],"mention_indices":ids}
        for i in ids:mention_cluster[i]=cid
    for i,m in enumerate(mentions):
        if m["identity"]!="unresolved":continue
        candidates=set()
        for j in range(len(mentions)):
            if j==i or mentions[j]["identity"]!="resolved":continue
            key=tuple(sorted((i,j))); r=pair_results.get(key)
            if r and r["class"]==2:candidates.add(mention_cluster.get(j))
        candidates.discard(None)
        node_id=f"u:{m['span']['start_byte']}:{m['span']['end_byte']}"
        nodes[node_id]={"kind":"unresolved","cluster_id":None,"entity_type":m["type"],"z":m["z"],
                        "first":m["token_key"][0],"candidate_cluster_ids":sorted(candidates),"mention_indices":[i]}
    order=sorted(nodes,key=lambda n:(nodes[n]["first"],n))
    return nodes,order,mention_cluster,pair_results

def node_output_mentions(mentions,nodes,mention_cluster,offsets,c2b):
    output=[]
    for i,m in enumerate(mentions):
        span=m["span"]; cid=mention_cluster.get(i) if m["identity"]=="resolved" else None
        output.append({"mention_id":f"m{i:04d}","span":span,"mention_kind":m["kind"],"entity_type":m["type"],
                       "identity_status":m["identity"],"entity_cluster_id":cid,"confidence":m["confidence"]})
    entities=[]
    for ni,node in enumerate(nodes.values()):
        if node["kind"]!="cluster":continue
        ms=[f"m{i:04d}" for i,cid in mention_cluster.items() if cid==node["cluster_id"]]
        entities.append({"entity_cluster_id":node["cluster_id"],"entity_type":node["entity_type"],"mention_ids":ms})
    unresolved=[]
    for i,m in enumerate(mentions):
        if m["identity"]!="unresolved":continue
        nid=f"u:{m['span']['start_byte']}:{m['span']['end_byte']}"
        unresolved.append({"mention_id":f"m{i:04d}","candidate_cluster_ids":nodes[nid]["candidate_cluster_ids"],
                           "reason":"The learned mention head marked this reference unresolved.","abstain":True})
    return output,entities,unresolved

def gold_upstream_nodes(model,states,text,ann,offsets,span_cache):
    """Build diagnostic nodes from gold mentions/identity only; relation labels never enter the scorer."""
    char_to_byte,byte_to_char=byte_maps(text)
    mention_z=[]; mention_hits=[]
    for m in ann["mentions"]:
        hit=find_token_span(text,offsets,m["span"],char_to_byte,byte_to_char,evidence=False)
        if hit is None: raise RuntimeError(f"gold-upstream mention alignment failed: {ann['document_id']}")
        key=(hit["start"],hit["end"]); mention_hits.append(hit)
        mention_z.append(span_repr(model,states,key,span_cache))
    nodes={}
    for c in ann["entity_clusters"]:
        ids=[i for i,m in enumerate(ann["mentions"]) if m["entity_cluster_id"]==c["entity_cluster_id"]]
        if not ids: raise RuntimeError("gold-upstream empty entity cluster")
        first=min(mention_hits[i]["start"] for i in ids); nid=f"c:{c['entity_cluster_id']}"
        nodes[nid]={"kind":"cluster","cluster_id":c["entity_cluster_id"],"entity_type":c["entity_type"],
                    "z":torch.stack([mention_z[i] for i in ids]).mean(0),"first":first,"mention_indices":ids,
                    "candidate_cluster_ids":[]}
    unresolved_by_id={u["mention_id"]:u for u in ann["unresolved_references"]}
    for i,m in enumerate(ann["mentions"]):
        if m["identity_status"]!="unresolved":continue
        hit=mention_hits[i]; nid=f"u:{hit['start_byte']}:{hit['end_byte']}"; u=unresolved_by_id.get(m["mention_id"],{})
        nodes[nid]={"kind":"unresolved","cluster_id":None,"entity_type":m["entity_type"],"z":mention_z[i],
                    "first":hit["start"],"mention_indices":[i],"candidate_cluster_ids":sorted(u.get("candidate_cluster_ids",[]))}
    order=sorted(nodes,key=lambda n:(nodes[n]["first"],n))
    return nodes,order

def decode_records(model,states,nodes,node_order,text,offsets,c2b,span_cache):
    if not node_order:return [],0,0
    all_tuples=tuple_candidates(node_order,CFG["evaluation"]["record_max_arity"])
    node_z={n:nodes[n]["z"] for n in node_order}
    doc=model.doc_proj(states.mean(dim=0))
    tuple_inputs=[]
    for key in all_tuples:
        slots=[node_z[n] for n in key]+[states.new_zeros(256)]*(4-len(key))
        tuple_inputs.append(torch.cat((*slots,doc),dim=-1))
    tuple_hidden=model.tuple_proj(torch.stack(tuple_inputs))
    probs=torch.sigmoid(model.predicate(tuple_hidden))
    candidate_rows=[]
    for i,key in enumerate(all_tuples):
        for pid in range(len(PREDICATES)):
            p=float(probs[i,pid].detach().cpu())
            if p>=0.5:candidate_rows.append((p,key,pid,tuple_hidden[i]))
    candidate_rows.sort(key=lambda r:(-r[0],r[1],r[2]))
    expanded=[]
    for score,key,pid,th in candidate_rows:
        base=model.record_base(th,pid)
        count=int(model.record_count(base).argmax().item())+1
        for slot in range(count):expanded.append((score,key,pid,th,slot))
    expanded.sort(key=lambda r:(-r[0],r[1],r[2],r[4]))
    uncapped=len(expanded); cap=CFG["evaluation"]["candidate_record_cap_end_to_end"]
    capped=max(0,uncapped-cap); candidate_rows=expanded[:cap]
    evkeys=evidence_keys(offsets,text,CFG["model"]["evidence_candidate_span_max_width_tokens"])
    recs=[]; max_candidate_nodes=len(node_order)
    for ridx,(score,key,pid,th,slot) in enumerate(candidate_rows):
        cond=model.condition(th,pid,slot)
        roles=[]
        for slot,node_id in enumerate(key):
            ri=int(model.role_logits(cond,node_z[node_id],slot).argmax().item());roles.append(ROLES[ri])
        at_res=int(model.attribution_resolution(cond).argmax().item())
        source_kind=SOURCE_KINDS[int(model.source_kind(cond).argmax().item())]
        attribution={"source_kind":source_kind,"attribution_entity_cluster_id":None,"attribution_entity_resolution":"not_applicable","candidate_attribution_entity_cluster_ids":[]}
        if at_res==1:
            ptr=model.pointer_logits(cond,[node_z[n] for n in node_order]).argmax().item()
            ptr=min(int(ptr),len(node_order)-1)
            node=nodes[node_order[ptr]]
            if node["kind"]=="cluster":
                attribution["attribution_entity_cluster_id"]=node["cluster_id"];attribution["attribution_entity_resolution"]="resolved"
            else:
                attribution["attribution_entity_resolution"]="unresolved";attribution["candidate_attribution_entity_cluster_ids"]=node["candidate_cluster_ids"]
        elif at_res==2:
            attribution["attribution_entity_resolution"]="unresolved"
        def cls(layer,vocab):return vocab[int(layer(cond).argmax().item())]
        count=int(model.evidence_count(cond).argmax().item())+1
        span_zs=[]
        for si,ej,trim in evkeys:
            span_zs.append((si,ej,trim,span_repr(model,states,(si,ej),span_cache)))
        score_rows=[]
        # Keep one evidence scoring chunk bounded even for longer documents.
        for start in range(0,len(span_zs),512):
            chunk=span_zs[start:start+512]
            feat=torch.stack([torch.cat((cond,z,z.new_tensor([float(trim)]))) for _,_,trim,z in chunk])
            logits=model.evidence_score(feat).squeeze(-1)
            score_rows.extend((float(v),si,ej,trim) for v,(si,ej,trim,_) in zip(logits.detach().cpu().tolist(),chunk))
        score_rows.sort(key=lambda r:(-r[0],r[1],r[2],r[3]))
        evspans=[output_span(text,offsets,c2b,(si,ej),trim_left=trim,mention=False) for _,si,ej,trim in score_rows[:count]]
        # The predicted evidence set is deduplicated by exact byte interval.
        evspans=list({(s["start_byte"],s["end_byte"]):s for s in evspans}.values())
        participants=[]
        for role,node_id in zip(roles,key):
            node=nodes[node_id]
            if node["kind"]=="cluster":
                participants.append({"role":role,"entity_cluster_id":node["cluster_id"],"resolution_status":"resolved","candidate_cluster_ids":[]})
            else:
                participants.append({"role":role,"entity_cluster_id":None,"resolution_status":"unresolved","candidate_cluster_ids":node["candidate_cluster_ids"]})
        recs.append({"record_id":f"r{ridx:04d}","event_id":f"ev{ridx:04d}" if cls(model.record_kind,RECORD_KINDS)=="event" else None,
                     "record_kind":cls(model.record_kind,RECORD_KINDS),"predicate":PREDICATES[pid],"participants":participants,
                     "directionality":cls(model.directionality,DIRECTIONALITIES),"polarity":cls(model.polarity,POLARITIES),
                     "modality":cls(model.modality,MODALITIES),"attribution":attribution,
                     "temporal_state":cls(model.temporal_state,TEMPORAL_STATES),"temporal_scope":cls(model.temporal_scope,TEMPORAL_SCOPES),
                     "evidence_alternatives":[evspans],"confidence":score})
    return recs,capped,uncapped

def run_prediction(lane:str,seed:int,gold_upstream:bool=False):
    torch.set_num_threads(4);torch.use_deterministic_algorithms(True);torch.backends.cuda.matmul.allow_tf32=False;torch.set_float32_matmul_precision("highest")
    lane_dir=PILOT/"features"/("k0-static" if lane=="K0_LEX" else f"random-seed-{seed}" if lane=="K1_RANDOM" else "pretrained")
    checkpoint=PILOT/"checkpoints"/lane/f"seed-{seed}"/"checkpoint.pt"
    if not checkpoint.exists():raise SystemExit(f"missing frozen checkpoint {checkpoint}")
    model=R13Extractor().to(DEVICE).eval(); ck=torch.load(checkpoint,map_location=DEVICE,weights_only=True);model.load_state_dict(ck["extractor"])
    cache_rec=json.loads((lane_dir/"FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"));mixer=None
    if lane=="K3_LAYER_MIX":
        mixer=LayerMixer(cache_rec["layers_saved"]).to(DEVICE).eval();mixer.load_state_dict(ck["layer_mixer"])
    cfgsha=sha(PILOT/"DEV_PILOT_CONFIG_R13_V05.json")
    inputs=jsonl(DATA/"dev"/"input.jsonl");idx=json.loads((lane_dir/"dev-index.json").read_text(encoding="utf-8"))
    trainidx=json.loads((lane_dir/"train-index.json").read_text(encoding="utf-8")); total=sum(r["length"] for r in trainidx)+sum(r["length"] for r in idx)
    mmap=np.load(lane_dir/"features.f32.npy",mmap_mode="r")
    if mmap.shape!=(cache_rec["layers_saved"],total,768):raise RuntimeError("feature cache shape mismatch")
    if not(len(inputs)==len(idx)):raise RuntimeError("input/cache row count mismatch")
    outdir=PILOT/"predictions"/lane/f"seed-{seed}"
    if gold_upstream:
        # The end-to-end prediction lock must exist for every condition before this diagnostic may read DEV labels.
        for check_lane in ["K0_PRIOR","K0_LEX","K1_RANDOM","K2_PRETRAINED","K3_LAYER_MIX"]:
            for check_seed in ([101] if check_lane=="K0_PRIOR" else CFG["seeds"]):
                lock=PILOT/"predictions"/check_lane/f"seed-{check_seed}"/"PREDICTION_LOCK.json"
                if not lock.exists():raise RuntimeError(f"gold-upstream diagnostic blocked until primary prediction lock exists: {lock}")
        if lane=="K0_PRIOR":raise RuntimeError("K0_PRIOR has no learned record scorer; its empty output is already the gold-upstream floor")
        outdir=outdir/"gold-upstream"
    if outdir.exists():raise SystemExit(f"refusing to overwrite predictions {outdir}")
    outdir.mkdir(parents=True)
    started=time.perf_counter();torch.cuda.reset_peak_memory_stats();encodes=0;packet_latency_ms=[]
    path=outdir/("gold-upstream-predictions.jsonl" if gold_upstream else "dev-predictions.jsonl")
    target_stream=(DATA/"dev"/"targets.jsonl").open("r",encoding="utf-8") if gold_upstream else None
    with path.open("w",encoding="utf-8",newline="\n") as f,torch.inference_mode():
        for n,(x,meta) in enumerate(zip(inputs,idx)):
            packet_started=time.perf_counter()
            a,b=meta["start"],meta["start"]+meta["length"]
            feature=torch.from_numpy(np.array(mmap[:,a:b,:],copy=True)).to(DEVICE)
            states=mixer(feature) if mixer is not None else feature[-1]
            text=x["text"]; offsets=meta["offsets_char"]; c2b=c2b_map(text); span_cache={}
            if gold_upstream:
                raw_line=target_stream.readline()
                if not raw_line:raise RuntimeError("gold-upstream target/input row count mismatch")
                raw=json.loads(raw_line)
                if raw["document_id"]!=x["document_id"]:raise RuntimeError("gold-upstream target join mismatch")
                # Deliberately project away semantic_records before constructing any scorer inputs.
                ann={k:raw[k] for k in ("document_id","annotation_completeness","coverage_notes","mentions","entity_clusters","unresolved_references")}
                del raw,raw_line
                nodes,order=gold_upstream_nodes(model,states,text,ann,offsets,span_cache)
                mentions=[];entity_cap=False
                output_mentions=ann["mentions"];entities=ann["entity_clusters"];unresolved=ann["unresolved_references"]
            else:
                mentions,entity_cap=predict_mentions(model,states,text,offsets,c2b,span_cache)
                nodes,order,mention_cluster,pairresults=form_predicted_nodes(model,mentions)
                output_mentions,entities,unresolved=node_output_mentions(mentions,nodes,mention_cluster,offsets,c2b)
            records,record_cap,raw_records=decode_records(model,states,nodes,order,text,offsets,c2b,span_cache)
            pred={"schema_version":"ff-kestrel-00n.semantic-output.v6","document_id":x["document_id"],"document_utf8_bytes":len(text.encode("utf-8")),
                  "annotation_completeness":"complete_within_ontology","coverage_notes":[],"mentions":output_mentions,"entity_clusters":entities,
                  "unresolved_references":unresolved,"semantic_records":records}
            row={"document_id":x["document_id"],"prediction":pred,"diagnostics":{"candidate_entity_cap_activated":entity_cap,
                  "candidate_record_cap_dropped":record_cap,"uncapped_positive_record_candidates":raw_records,"predicted_mentions":len(mentions),"predicted_clusters":len(entities)}}
            f.write(json.dumps(row,ensure_ascii=False,separators=(",",":"))+"\n");encodes+=1
            torch.cuda.synchronize();packet_latency_ms.append((time.perf_counter()-packet_started)*1000.0)
            if (n+1)%100==0:print(json.dumps({"lane":lane,"seed":seed,"dev_packets_committed":n+1}),flush=True)
        if target_stream is not None:
            if target_stream.readline():raise RuntimeError("gold-upstream target/input row count mismatch")
            target_stream.close()
    q=lambda v,p:float(np.quantile(np.asarray(v,dtype=np.float64),p)) if v else None
    memory=process_memory_stats()
    receipt={"schema":"ff-kestrel-00n.r13-prediction-lock.v1","run_id":CFG["run_id"],"lane":lane,"seed":seed,
             "examples":len(inputs),"encoder_forward_passes":0,"frozen_feature_packets_read":encodes,
             "checkpoint_sha256":sha(checkpoint),"feature_cache_sha256":cache_rec["feature_file_sha256"],
             "config_sha256":cfgsha,"prediction_file_sha256":sha(path),"prediction_file_bytes":path.stat().st_size,
             "elapsed_seconds":round(time.perf_counter()-started,3),"peak_vram_bytes":int(torch.cuda.max_memory_allocated()),
             "head_inference_latency_ms":{"median":q(packet_latency_ms,.5),"p95":q(packet_latency_ms,.95),"count":len(packet_latency_ms)},
             "process_memory_after_inference":memory,
             "dev_targets_read":bool(gold_upstream),"gold_upstream_input_fields":["mentions","entity_clusters","unresolved_references"] if gold_upstream else [],
             "semantic_record_targets_read_as_model_inputs":False,"family_or_renderer_metadata_read":False,
             "diagnostic_only":bool(gold_upstream),"prediction_committed_before_scoring":True}
    lock_name="GOLD_UPSTREAM_LOCK.json" if gold_upstream else "PREDICTION_LOCK.json"
    (outdir/lock_name).write_text(json.dumps(receipt,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(receipt,sort_keys=True))

def main():
    ap=argparse.ArgumentParser();ap.add_argument("lane",choices=["K0_LEX","K1_RANDOM","K2_PRETRAINED","K3_LAYER_MIX"]);ap.add_argument("--seed",type=int,required=True)
    ap.add_argument("--gold-upstream",action="store_true",help="separate diagnostic using DEV gold mention and identity inputs")
    a=ap.parse_args();
    if a.seed not in CFG["seeds"]:raise SystemExit("seed not frozen")
    run_prediction(a.lane,a.seed,a.gold_upstream)
if __name__=="__main__":main()
