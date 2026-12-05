"""FPI second-pass shortlist and matched ordered-record readers.

All sources are the opened v04 TRAIN, TUNE and CONFIRM material. Menu gold
fields are loaded only for accounting/labels. Inference features contain only
the pinned L14/L15 observation token vectors.
"""
import argparse
from collections import Counter, defaultdict
import gc
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import time

os.environ["CUDA_VISIBLE_DEVICES"]="-1"
os.environ["OMP_NUM_THREADS"]="2"
os.environ["MKL_NUM_THREADS"]="2"

import numpy as np
import torch
from torch import nn
import torch.nn.functional as F

ROOT=Path(__file__).resolve().parent
PARENT=ROOT.parent/"fpi-00-frozen-plastic-interface-v04"
RUN=Path("D:/codex-runs/fpi-00-frozen-plastic-interface-v04")
OUT=Path("D:/codex-runs/fpi-binding-transfer-dev-v02")
SOURCE=PARENT/"scripts/fpi_v04_risc_worker.py"
INDEX=RUN/"stage0a2r_token_shards/public_token_index.json"
INDEX_SHA="d4de9cd182ba59f5642c6e195ef5b96c1f319c13e00ce1978279adf7a7b5ac96"
SEEDS=(20261202,20261203)
K=5

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def worker_module():
    spec=importlib.util.spec_from_file_location("fpi_v04_secondpass_worker",SOURCE)
    module=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

def candidate_menu(first,second,legal,pairs,k=K):
    """Unique nonoverlapping unordered pairs, ties broken by span offsets."""
    choices=[]
    legal_set=set(legal)
    for i,(a,b) in enumerate(pairs):
        if i not in legal_set:
            continue
        for j in range(i+1,len(pairs)):
            if j not in legal_set:
                continue
            c,d=pairs[j]
            if not (b<c or d<a):
                continue
            ab=float(first[i]+second[j])
            ba=float(first[j]+second[i])
            score=max(ab,ba)
            orientation=0 if ab>=ba else 1
            choices.append((score,(a,b),(c,d),orientation,ab,ba))
    choices.sort(key=lambda x:(-x[0],x[1],x[2]))
    unique=[]
    seen=set()
    for x in choices:
        key=tuple(sorted((x[1],x[2])))
        if key in seen:
            continue
        seen.add(key)
        unique.append(x)
        if len(unique)==k:
            break
    return unique

def spans_features(words, spans):
    """Extract context-safe pooled operand and three-region features."""
    n,d=words.shape
    (a,b),(c,e)=spans
    if c<a:
        (a,b),(c,e)=(c,e),(a,b)
    left=words[a:b+1].mean(axis=0)
    right=words[c:e+1].mean(axis=0)
    pre=words[:a].mean(axis=0) if a else np.zeros(d,dtype=np.float32)
    mid=words[b+1:c].mean(axis=0) if c>b+1 else np.zeros(d,dtype=np.float32)
    post=words[e+1:].mean(axis=0) if e+1<n else np.zeros(d,dtype=np.float32)
    return np.stack((left,right,pre,mid,post)).astype(np.float16)

def split_rows(worker,split,stats):
    splits,_,shards=worker.load_public_shards_and_splits((split,))
    rows=splits[split]
    packed=worker.pack_rows_tensors(rows,shards,stats,include_supervision=True)
    return rows,packed,shards

def make_split(worker,model,rows,bt,shards):
    with torch.no_grad():
        pred=model(bt)
    l1=pred["lo_a1"].cpu().numpy()
    l2=pred["lo_a2"].cpu().numpy()
    records=[]
    feature_rows=[]
    top1=Counter()
    gold_ranks=Counter()
    family=defaultdict(Counter)
    for ix,row in enumerate(rows):
        item=shards["pub"][row["cache_idx"]]
        legal=[j for j,ok in enumerate(bt["o_smask"][ix].tolist()) if ok]
        if not row["observed_presence"]:
            records.append({"id":row["prompt_id"],"slice":row["slice_kind"],"family":row["cluster_id"],
                "observed":False,"candidates":[],"gold_member_rank":None,
                "gold_ordered_label":None,"role_scorable":False})
            feature_rows.append(np.zeros((K,5,4096),dtype=np.float16))
            continue
        menu=candidate_menu(l1[ix],l2[ix],legal,bt["o_pairs"],K)
        gold={tuple(row["gold_obs_ctx_span"]),tuple(row["gold_obs_ent_span"])}
        out=[]
        frow=np.zeros((K,5,4096),dtype=np.float16)
        for rank,(score,s1,s2,orientation,ab,ba) in enumerate(menu,1):
            isgold=set((s1,s2))==gold
            if isgold:
                gold_ranks[rank]+=1
                family[row["cluster_id"]][f"gold_at_{rank}"]+=1
            if rank==1:
                top1["total"]+=1
                top1["gold"]+=isgold
            out.append({"rank":rank,"score":score,"span_1":s1,"span_2":s2,
                        "forward_score":ab,"reverse_score":ba,
                        "initial_orientation":"span_1_context" if orientation==0 else "span_2_context",
                        "gold_in_menu":isgold})
            frow[rank-1]=spans_features(bt["o_words"][ix].numpy(),(s1,s2))
        if not any(x["gold_in_menu"] for x in out):
            family[row["cluster_id"]]["gold_missing"]+=1
        records.append({"id":row["prompt_id"],"slice":row["slice_kind"],"family":row["cluster_id"],
                        "observed":True,"candidate_pool":len(legal),"candidates":out,
                        "gold_member_rank":next((x["rank"] for x in out if x["gold_in_menu"]),None)})
        feature_rows.append(frow)
        records[-1]["gold_ordered_label"]=None
        if row["observed_presence"]:
            gold_ctx=tuple(row["gold_obs_ctx_span"]);gold_ent=tuple(row["gold_obs_ent_span"])
            match=next((c for c in out if c["gold_in_menu"]),None)
            if match is not None:
                direction=0 if (tuple(match["span_1"]),tuple(match["span_2"]))==(gold_ctx,gold_ent) else 1
                records[-1]["gold_ordered_label"]=(match["rank"]-1)*2+direction
        records[-1]["role_scorable"]=bool(row["observed_presence"] and row["slice_kind"]!="ROLE_DELETION_CTRL")
    return records,np.stack(feature_rows),dict(top1),dict(gold_ranks),{k:dict(v) for k,v in family.items()}

class PairScorer(nn.Module):
    """Low-rank shared scorer for an ordered pair plus predicate context."""
    def __init__(self,d=4096,rank=16,interaction=True):
        super().__init__()
        self.ctx=nn.Linear(d,rank,bias=False)
        self.ent=nn.Linear(d,rank,bias=False)
        self.pre=nn.Linear(d,rank,bias=False)
        self.mid=nn.Linear(d,rank,bias=False)
        self.post=nn.Linear(d,rank,bias=False)
        self.interaction=interaction
        width=rank*5 if interaction else rank*3
        self.out=nn.Sequential(nn.Linear(width,32),nn.GELU(),nn.Linear(32,1))
    def forward(self,x):
        # [batch, candidates, fields, dimensions]
        c=self.ctx(x[:,:,0])
        e=self.ent(x[:,:,1])
        pre=self.pre(x[:,:,2]); mid=self.mid(x[:,:,3]); post=self.post(x[:,:,4])
        if self.interaction:
            z=torch.cat((c,e,pre+post,mid,c*mid-e*mid),dim=-1)
        else:
            z=torch.cat((c,e,pre+mid+post),dim=-1)
        return self.out(z).squeeze(-1)

def arm_logits(model,features):
    # score both participant assignments with shared parameters
    f=features.float()
    forward=model(f)
    swapped=f.clone()
    swapped[:,:,0],swapped[:,:,1]=f[:,:,1],f[:,:,0]
    reverse=model(swapped)
    return torch.stack((forward,reverse),dim=-1).flatten(1)

def fit_arm(train_x,train_y,seed,interaction,steps=512):
    torch.manual_seed(seed)
    model=PairScorer(interaction=interaction)
    opt=torch.optim.AdamW(model.parameters(),lr=3e-4,weight_decay=.01)
    # fixed optimizer budget, deterministic full-batch cycles over candidate rows
    x=torch.from_numpy(train_x.astype(np.float16))
    y=torch.from_numpy(train_y.astype(np.int64))
    rng=np.random.default_rng(seed)
    model.train()
    for step in range(steps):
        idx=rng.integers(0,len(y),size=32)
        xb=x[idx].float()
        logits=arm_logits(model,xb)
        opt.zero_grad(set_to_none=True)
        loss=F.cross_entropy(logits,y[idx])
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(),1.0)
        opt.step()
    model.eval()
    return model,sum(p.numel() for p in model.parameters())

def main(path):
    assert sha(INDEX)==INDEX_SHA
    worker=worker_module()
    worker.setup_cpu_worker()
    t0=time.perf_counter()
    splits,_,shards=worker.load_public_shards_and_splits(("DEV_B_TRAIN",))
    train_rows=splits["DEV_B_TRAIN"]
    stats=worker.compute_train_stats(train_rows,shards,depth_mode="dual")
    train_bt=worker.pack_rows_tensors(train_rows,shards,stats,include_supervision=True)
    model,params=worker.fit_risc_arm("R4","dual",20261203,train_bt,epochs=120)
    del train_bt,splits,shards
    gc.collect()
    split_meta={}
    for split in ("DEV_B_TRAIN","DEV_B_TUNE","DEV_B_CONFIRM"):
        rows,bt,shards=split_rows(worker,split,stats)
        recs,features,top1,ranks,families=make_split(worker,model,rows,bt,shards)
        split_key=split.lower()
        feature_path=OUT/f"{split_key}-features.f16"
        feature_path.parent.mkdir(parents=True,exist_ok=True)
        features.tofile(feature_path)
        menu_path=OUT/f"{split_key}-menu.json"
        with menu_path.open("x",encoding="utf8") as f:
            json.dump(recs,f,separators=(",",":"))
        labels=[r["gold_ordered_label"] for r in recs]
        menu_ordered=Counter()
        for r in recs:
            if not r["role_scorable"]:continue
            if r["gold_ordered_label"] is None:menu_ordered["gold_missing"]+=1
            elif r["gold_ordered_label"]<2:
                menu_ordered["top1_eligible"]+=1
                menu_ordered["top1_ordered_correct"]+=r["gold_ordered_label"]==0
        split_meta[split]={"feature_path":str(feature_path),"menu_path":str(menu_path),
                           "feature_rows":len(recs),"feature_shape":list(features.shape),
                           "top1":top1,"gold_rank_counts":ranks,"family":families,
                           "menu_ordered":dict(menu_ordered)}
        del bt,shards
        del rows,recs,features
        gc.collect()
    train_meta=split_meta["DEV_B_TRAIN"]
    train_features=np.fromfile(train_meta["feature_path"],dtype=np.float16).reshape(train_meta["feature_shape"])
    train_menu=json.loads(Path(train_meta["menu_path"]).read_text(encoding="utf8"))
    train_indices=[i for i,r in enumerate(train_menu) if r["role_scorable"] and r["gold_ordered_label"] is not None]
    tx=train_features[train_indices]
    ty=np.asarray([train_menu[i]["gold_ordered_label"] for i in train_indices],dtype=np.int64)
    del train_features,train_menu
    gc.collect()
    arms={}
    for seed in SEEDS:
        for name,interaction in (("independent",False),("joint",True)):
            arm,active=fit_arm(tx,ty,seed,interaction)
            ev={}
            for split in ("DEV_B_TUNE","DEV_B_CONFIRM"):
                block=split_meta[split]
                x=np.fromfile(block["feature_path"],dtype=np.float16).reshape(block["feature_shape"])
                eval_menu=json.loads(Path(block["menu_path"]).read_text(encoding="utf8"))
                outputs=[]
                with torch.no_grad():
                    for lo in range(0,len(x),32):
                        logits=arm_logits(arm,torch.from_numpy(x[lo:lo+32]).float())
                        outputs.extend(logits.argmax(dim=-1).cpu().tolist())
                row_predictions=[]
                exact=0; eligible=0; correct_abstain=0; missing=0
                # scores correspond to five unordered candidates x two orientations
                paired=Counter()
                for i,(record,pred) in enumerate(zip(eval_menu,outputs,strict=True)):
                    if not record["role_scorable"]:
                        continue
                    eligible+=1
                    rank=pred//2+1;reverse=pred%2
                    selected=next((c for c in record["candidates"] if c["rank"]==rank),None)
                    if selected is None:
                        missing+=1;continue
                    prediction=(rank-1)*2+reverse
                    want=record["gold_ordered_label"]
                    ok=want is not None and prediction==want
                    exact+=ok
                    paired[f"{int(want is not None)}->{int(ok)}"]+=1
                    row_predictions.append({"id":record["id"],"selected_rank":rank,
                        "orientation":reverse,"exact_ordered_address":ok})
                ev[split]={"exact_ordered_address":exact,"eligible":eligible,
                           "correct_rate":exact/max(1,eligible),"missing_candidates":missing,
                           "paired":dict(paired),"predictions":row_predictions}
                del x,eval_menu
                gc.collect()
            arms[f"{name}_seed{seed}"]={"parameters":active,"evaluation":ev}
    result={"identity":"FPI_BINDING_SECOND_PASS_DEV_V01",
            "classification":"opened_development_comparison",
            "parent_worker_sha256":sha(SOURCE),"public_index_sha256":sha(INDEX),
            "seed_for_candidate_generator":20261203,"candidate_fit_epochs":120,
            "candidate_pair_budget":K,"scorer_train_steps":512,
            "scorer_parameters":{k:v["parameters"] for k,v in arms.items()},
            "elapsed_s":round(time.perf_counter()-t0,3),"memory":worker.mem_snapshot(),
            "split_reports":split_meta,
            "arms":arms}
    path.parent.mkdir(parents=True,exist_ok=True)
    with path.open("x",encoding="utf8") as f:json.dump(result,f,indent=2)
    print(json.dumps({"output":str(path),"elapsed_s":result["elapsed_s"],
        "memory":result["memory"],"candidate_fit_parameters":params,
        "train_menu_targets":len(ty),"scorers":arms},indent=2))

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("output",type=Path);a=p.parse_args();main(a.output)
