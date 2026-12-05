"""Gold-span orientation lesson on opened FPI development pairs.

The treatment changes a joint-pair loss, not the feature surface or capacity.
Neither gold spans nor reference roles enter native shadow inference.
"""
import argparse
import gc
import json
from pathlib import Path
import time

import numpy as np
import torch
import torch.nn.functional as F

from replay import INDEX, INDEX_SHA, RUN, SOURCE, load_worker, sha

BASE_EPOCHS = 120
CONT_EPOCHS = 20
LR = 2e-4
SEEDS = (20261202,20261203)
PAIRS = RUN / "stage0a2r_corpus/dev_b_pairs.json"


def useful_pairs(rows, split):
    lookup = {row["cache_idx"]:i for i,row in enumerate(rows)}
    pairs = json.loads(PAIRS.read_text(encoding="utf8"))[split]
    out = [(lookup[p["cache_idx_a"]],lookup[p["cache_idx_b"]],p["same_key"])
           for p in pairs if p["cache_idx_a"] in lookup and p["cache_idx_b"] in lookup
           and rows[lookup[p["cache_idx_a"]]]["observed_presence"]
           and rows[lookup[p["cache_idx_b"]]]["observed_presence"]]
    assert out
    return out


def lesson(worker, model, bt, pairs, seed, paired):
    for name, param in model.named_parameters():
        param.requires_grad_(name.startswith("g_obs."))
    trainable = [p for p in model.parameters() if p.requires_grad]
    opt = torch.optim.AdamW(trainable,lr=LR,weight_decay=1e-4)
    rng = np.random.default_rng(seed+359)
    model.train()
    for _ in range(CONT_EPOCHS):
        perm = rng.permutation(len(pairs))
        for start in range(0,len(pairs),16):
            chosen = [pairs[int(i)] for i in perm[start:start+16]]
            indices = np.array([j for a,b,_ in chosen for j in (a,b)],dtype=np.int64)
            sub = worker._slice_bt(bt,indices)
            opt.zero_grad(set_to_none=True)
            logits = model(sub,oracle="D1_GOLD_OBS")["o_dir_lg"]
            labels = sub["g_odir"].float()
            per_row = F.binary_cross_entropy_with_logits(logits,labels,reduction="none")
            if paired:
                # One bad member invalidates a transformation pair.
                loss = 0.5*per_row.mean()+0.5*per_row.reshape(-1,2).max(dim=1).values.mean()
            else:
                loss = per_row.mean()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(trainable,2.0)
            opt.step()
    model.eval()


def evaluate(worker,model,rows,bt,pub,pairs):
    out={}
    for oracle in ("D0","D1_GOLD_OBS"):
        recs, probs = worker.predict_risc_records("R4",model,rows,bt,pub,oracle=oracle)
        met = worker.summarize_metrics(rows,recs,probs,f"R4_ORIENTATION_{oracle}")
        oriented = [(bool(rc["loc_oc_ok"]) and bool(rc["loc_oe_ok"]))
                    if row["observed_presence"] else False
                    for row,rc in zip(rows,recs,strict=True)]
        pair_count={"same_key":{"total":0,"both_roles":0},
                    "different_key":{"total":0,"both_roles":0}}
        for a,b,same in pairs:
            label="same_key" if same else "different_key"
            pair_count[label]["total"]+=1
            pair_count[label]["both_roles"]+=oriented[a] and oriented[b]
        attempted=correct=wrong=0
        for row,rc in zip(rows,recs,strict=True):
            if row["slice_kind"] == "ROLE_DELETION_CTRL" or not row["observed_presence"]:
                continue
            if rc["safe_to_write_observed"]:
                attempted+=1
                exact=(rc["observed_context"],rc["observed_entity"],rc["observed_relation"]) == (
                    row["obs_ctx_str"],row["obs_ent_str"],row["relation_id"])
                correct+=exact
                wrong+=not exact
        out[oracle]={"metrics":met,"pair_groups":pair_count,
                     "shadow_observation_destination":{"eligible_observations":sum(
                         row["observed_presence"] and row["slice_kind"] != "ROLE_DELETION_CTRL"
                         for row in rows),"attempted":attempted,"correct":correct,"wrong":wrong}}
    return out


def run(seed,path):
    assert sha(INDEX)==INDEX_SHA
    worker=load_worker()
    worker.setup_cpu_worker()
    started=time.perf_counter()
    splits,_,shards=worker.load_public_shards_and_splits(("DEV_B_TRAIN",))
    rows=splits["DEV_B_TRAIN"]
    pairs=useful_pairs(rows,"DEV_B_TRAIN")
    stats=worker.compute_train_stats(rows,shards,depth_mode="dual")
    bt=worker.pack_rows_tensors(rows,shards,stats,include_supervision=True)
    del splits,shards,rows
    gc.collect()
    base,params=worker.fit_risc_arm("R4","dual",seed,bt,epochs=BASE_EPOCHS)
    state={k:v.detach().clone() for k,v in base.state_dict().items()}
    del base
    gc.collect()
    splits,_,shards=worker.load_public_shards_and_splits(("DEV_B_CONFIRM",))
    erows=splits["DEV_B_CONFIRM"]
    ebt=worker.pack_rows_tensors(erows,shards,stats,include_supervision=True)
    epairs=useful_pairs(erows,"DEV_B_CONFIRM")
    pub=shards["pub"]
    del shards["vecs"]
    gc.collect()
    arms={}
    for name,paired in (("independent_bce",False),("paired_weakest_member",True)):
        model=worker.build_risc_model("R4",4096)
        model.load_state_dict(state)
        lesson(worker,model,bt,pairs,seed,paired)
        arms[name]=evaluate(worker,model,erows,ebt,pub,epairs)
        del model
        gc.collect()
    result={"identity":f"FPI_BINDING_ORIENTATION_DEV_{seed}",
            "classification":"opened_development_only","seed":seed,
            "parent_worker_sha256":sha(SOURCE),"index_sha256":sha(INDEX),
            "pairs_sha256":sha(PAIRS),"base_epochs":BASE_EPOCHS,
            "continuation_epochs":CONT_EPOCHS,"continuation_lr":LR,
            "train_pairs":len(pairs),"eval_pairs":len(epairs),"parameters":params,
            "elapsed_s":round(time.perf_counter()-started,3),
            "memory":worker.mem_snapshot(),"arms":arms}
    path.parent.mkdir(parents=True,exist_ok=True)
    with path.open("x",encoding="utf8") as f:json.dump(result,f,indent=2)
    print(json.dumps({"output":str(path),"elapsed_s":result["elapsed_s"],
                      "memory":result["memory"],"train_pairs":len(pairs),
                      "arms":{k:{"D1_obs_addr":v["D1_GOLD_OBS"]["metrics"]["exact_obs_addr_acc"],
                                  "D0_obs_addr":v["D0"]["metrics"]["exact_obs_addr_acc"],
                                  "D0_swap":v["D0"]["metrics"]["swap_recall"],
                                  "D0_wrong_dest":v["D0"]["shadow_observation_destination"]["wrong"]}
                              for k,v in arms.items()}},indent=2))


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("output",type=Path)
    p.add_argument("--seed",type=int,choices=SEEDS,required=True)
    a=p.parse_args()
    run(a.seed,a.output)
