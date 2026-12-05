"""Replay the pinned R4 once to measure gold observation-pair score ranks."""
import argparse
import gc
import json
from pathlib import Path
import time

import torch

from replay import INDEX, INDEX_SHA, SOURCE, load_worker, sha


def pair_rank(a,b,first,second,legal):
    # The two pointer heads score ordered positions; use the better ordering
    # for an unordered operand pair. All legal distinct pairs form the pool.
    gold=max(first[a]+second[b],first[b]+second[a])
    better=0
    count=0
    for i in legal:
        for j in legal:
            if i>=j:
                continue
            score=max(first[i]+second[j],first[j]+second[i])
            better += score > gold+1e-6
            count += 1
    return better+1,count


def run(path):
    assert sha(INDEX)==INDEX_SHA
    worker=load_worker()
    worker.setup_cpu_worker()
    start=time.perf_counter()
    splits,_,shards=worker.load_public_shards_and_splits(("DEV_B_TRAIN",))
    rows=splits["DEV_B_TRAIN"]
    stats=worker.compute_train_stats(rows,shards,depth_mode="dual")
    bt=worker.pack_rows_tensors(rows,shards,stats,include_supervision=True)
    del splits,shards,rows
    gc.collect()
    model,params=worker.fit_risc_arm("R4","dual",20261203,bt,epochs=120)
    del bt
    gc.collect()
    splits,_,shards=worker.load_public_shards_and_splits(("DEV_B_CONFIRM",))
    rows=splits["DEV_B_CONFIRM"]
    bt=worker.pack_rows_tensors(rows,shards,stats,include_supervision=True)
    with torch.no_grad():
        out=model(bt)
    recs,probs=worker.predict_risc_records("R4",model,rows,bt,shards["pub"])
    metrics=worker.summarize_metrics(rows,recs,probs,"R4_RANK_RECONSTRUCTION")
    assert metrics["corr_3cls_ba"]==0.716667
    assert metrics["swap_recall"]==0.5
    assert metrics["wrong_query_address_commits"]==13
    logits1=out["lo_a1"].tolist()
    logits2=out["lo_a2"].tolist()
    ranks=[]
    for i,row in enumerate(rows):
        if not row["observed_presence"]:
            continue
        a=int(bt["g_oa1"][i]);b=int(bt["g_oa2"][i])
        legal=[j for j,m in enumerate(bt["o_smask"][i]) if bool(m)]
        rank,total=pair_rank(a,b,logits1[i],logits2[i],legal)
        ranks.append({"id":row["prompt_id"],"slice":row["slice_kind"],
                      "cluster":row["cluster_id"],"gold_pair_rank":rank,
                      "unordered_pair_pool":total,
                      "gold_first_pointer_rank":1+sum(logits1[i][j]>logits1[i][a]+1e-6 for j in legal),
                      "gold_second_pointer_rank":1+sum(logits2[i][j]>logits2[i][b]+1e-6 for j in legal)})
    result={"identity":"FPI_BINDING_R4_GOLD_PAIR_RANK_DEV_V01",
            "classification":"opened_development_reconstruction",
            "parent_worker_sha256":sha(SOURCE),"index_sha256":sha(INDEX),
            "seed":20261203,"epochs":120,"parameters":params,
            "elapsed_s":round(time.perf_counter()-start,3),
            "memory":worker.mem_snapshot(),"metrics":metrics,"ranks":ranks}
    path.parent.mkdir(parents=True,exist_ok=True)
    with path.open("x",encoding="utf8") as f:json.dump(result,f,indent=2)
    print(json.dumps({"output":str(path),"elapsed_s":result["elapsed_s"],
                      "memory":result["memory"],"top1":sum(x["gold_pair_rank"]==1 for x in ranks),
                      "top5":sum(x["gold_pair_rank"]<=5 for x in ranks),
                      "denominator":len(ranks)},indent=2))


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("output",type=Path)
    a=p.parse_args()
    run(a.output)
