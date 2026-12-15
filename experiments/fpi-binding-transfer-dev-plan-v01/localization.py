"""Matched, development-only continuation of the reconstructed R4 observation pointers.

Both arms start from the same 120-epoch R4 fit. Only the two observation
span pointers train for another 20 epochs; every other parameter is frozen.
The treatment adds hard-negative margins to the common span CE objective.
"""
import argparse
from collections import Counter
import gc
import json
from pathlib import Path
import time

import numpy as np
import torch
import torch.nn.functional as F

from replay import INDEX, INDEX_SHA, SOURCE, load_worker, sha

EPOCHS_BASE = 120
EPOCHS_CONT = 20
LR = 2e-4
MARGIN = 0.5
HARD_WEIGHT = 0.25
SEEDS = (20261202, 20261203)


def negative_masks(rows, bt, pub):
    """Three hard-negative classes; labels are TRAIN-only during mask construction."""
    pairs = bt["o_pairs"]
    pool = len(pairs)
    masks = {name: torch.zeros((len(rows), pool), dtype=torch.bool)
             for name in ("near", "repeat", "bystander")}
    counts = Counter()
    for i, row in enumerate(rows):
        if not row["observed_presence"]:
            continue
        words = pub[row["cache_idx"]]["obs_word_strs"]
        gold = [tuple(row["gold_obs_ctx_span"]), tuple(row["gold_obs_ent_span"])]
        gold_text = {tuple(words[a:b+1]) for a, b in gold}
        for j, (a, b) in enumerate(pairs):
            if (a, b) in gold or not bool(bt["o_smask"][i, j]):
                continue
            text = tuple(words[a:b+1])
            near = any(a <= ge+1 and b >= gs-1 for gs, ge in gold)
            if text in gold_text:
                typ = "repeat"
            elif near:
                typ = "near"
            else:
                typ = "bystander"
            masks[typ][i, j] = True
            counts[typ] += 1
    return masks, dict(counts)


def ptr_logits(model, bt):
    args = (bt["o_words"], bt["o_pos"], bt["o_sp_s"], bt["o_sp_e"],
            bt["o_sp_len"], bt["o_smask"])
    return (model.oa1_ptr(*args, sym_off=-0.2)[0],
            model.oa2_ptr(*args, sym_off=0.2)[0])


def loss_for(model, sub, masks, indexes, treatment):
    vis = sub["obs_pres"] > 0.5
    if not vis.any():
        return None
    logits = ptr_logits(model, sub)
    loss = 0.5 * (F.cross_entropy(logits[0][vis], sub["g_oa1"][vis])
                  + F.cross_entropy(logits[1][vis], sub["g_oa2"][vis]))
    if not treatment:
        return loss
    hard_terms = []
    for lg, key in zip(logits, ("g_oa1", "g_oa2")):
        positive = lg.gather(1, sub[key].clamp(min=0).unsqueeze(1)).squeeze(1)
        for kind in ("near", "repeat", "bystander"):
            active = masks[kind][indexes].any(dim=1) & vis
            if active.any():
                negative = lg.masked_fill(~masks[kind][indexes], -1e9).max(dim=1).values
                hard_terms.append(F.softplus(negative[active]-positive[active]+MARGIN).mean())
    if hard_terms:
        loss = loss + HARD_WEIGHT * torch.stack(hard_terms).mean()
    return loss


def continue_pointers(model, train_bt, masks, seed, treatment):
    for name, parameter in model.named_parameters():
        parameter.requires_grad_(name.startswith("oa1_ptr.") or name.startswith("oa2_ptr."))
    opt = torch.optim.AdamW((p for p in model.parameters() if p.requires_grad),
                            lr=LR, weight_decay=1e-4)
    rng = np.random.default_rng(seed + 173)
    n = train_bt["obs_pres"].shape[0]
    model.train()
    for _ in range(EPOCHS_CONT):
        perm = rng.permutation(n)
        for start in range(0, n, 32):
            idx = perm[start:start+32]
            sub = {k: (v if k in ("so_map", "sq_map", "o_pairs", "q_pairs", "o_sp_s", "o_sp_e", "o_sp_len", "q_sp_s", "q_sp_e", "q_sp_len", "wo_inc", "wq_inc")
                       else v[torch.as_tensor(idx, dtype=torch.long)]) for k, v in train_bt.items()}
            opt.zero_grad(set_to_none=True)
            loss = loss_for(model, sub, masks, idx, treatment)
            if loss is None:
                continue
            loss.backward()
            torch.nn.utils.clip_grad_norm_((p for p in model.parameters() if p.requires_grad), 2.0)
            opt.step()
    model.eval()


def evaluate(worker, model, rows, bt, pub):
    recs, probs = worker.predict_risc_records("R4", model, rows, bt, pub)
    summary = worker.summarize_metrics(rows, recs, probs, "R4_DEVELOPMENT_CONTINUATION")
    with torch.no_grad():
        output = model(bt)
    first = output["po_1"].argmax(dim=-1).tolist()
    second = output["po_2"].argmax(dim=-1).tolist()
    by_family = {}
    unordered = 0
    obs_total = 0
    shadow = Counter()
    for i, (row, rec) in enumerate(zip(rows, recs, strict=True)):
        if not row["observed_presence"] or row["slice_kind"] == "ROLE_DELETION_CTRL":
            shadow["no_observation_or_deleted"] += 1
            shadow["unsafe_no_observation"] += bool(rec["safe_to_write_observed"])
            continue
        obs_total += 1
        got = {tuple(bt["o_pairs"][first[i]]), tuple(bt["o_pairs"][second[i]])}
        gold = {tuple(row["gold_obs_ctx_span"]), tuple(row["gold_obs_ent_span"])}
        hit = got == gold
        unordered += hit
        fam = row["cluster_id"]
        count = by_family.setdefault(fam, {"total":0,"unordered_exact":0,"address_exact":0})
        count["total"] += 1
        count["unordered_exact"] += hit
        exact = (rec["observed_context"], rec["observed_entity"], rec["observed_relation"]) == (
            row["obs_ctx_str"], row["obs_ent_str"], row["relation_id"])
        count["address_exact"] += exact
        # Shadow only: the observation, never the query, owns the destination.
        # The public record cannot prove a mistaken but well-formed binding false.
        eligible = bool(rec["safe_to_write_observed"])
        shadow["eligible_observations"] += 1
        shadow["attempted"] += eligible
        shadow["correct_destination"] += eligible and exact
        shadow["wrong_destination"] += eligible and not exact
        if row["slice_kind"] == "STREAM_CONFIRM_SLICE":
            shadow["stream_observation_steps"] += 1
            shadow["stream_attempted"] += eligible
            shadow["stream_wrong_destination"] += eligible and not exact
    return {"parent_metrics":summary,"unordered_exact":unordered,
            "unordered_denominator":obs_total,"by_family":by_family,"shadow":dict(shadow)}


def run(seed, output):
    assert seed in SEEDS
    assert sha(INDEX) == INDEX_SHA
    worker = load_worker()
    worker.setup_cpu_worker()
    started = time.perf_counter()
    splits, _, shards = worker.load_public_shards_and_splits(("DEV_B_TRAIN",))
    train_rows = splits["DEV_B_TRAIN"]
    stats = worker.compute_train_stats(train_rows, shards, depth_mode="dual")
    train_bt = worker.pack_rows_tensors(train_rows, shards, stats, include_supervision=True)
    masks, support = negative_masks(train_rows, train_bt, shards["pub"])
    del splits, shards
    gc.collect()
    base, parameters = worker.fit_risc_arm("R4", "dual", seed, train_bt, epochs=EPOCHS_BASE)
    frozen = {k:v.detach().clone() for k,v in base.state_dict().items()}
    del base
    gc.collect()
    splits, _, shards = worker.load_public_shards_and_splits(("DEV_B_CONFIRM",))
    rows = splits["DEV_B_CONFIRM"]
    eval_bt = worker.pack_rows_tensors(rows, shards, stats, include_supervision=True)
    pub = shards["pub"]
    del shards["vecs"]
    gc.collect()
    arms = {}
    for name, treatment in (("matched_ce", False),("hard_negative", True)):
        model = worker.build_risc_model("R4",4096)
        model.load_state_dict(frozen)
        continue_pointers(model, train_bt, masks, seed, treatment)
        arms[name] = evaluate(worker,model,rows,eval_bt,pub)
        del model
        gc.collect()
    result = {"identity":f"FPI_BINDING_LOCALIZATION_DEV_{seed}",
              "classification":"opened_development_only", "seed":seed,
              "parent_worker_sha256":sha(SOURCE), "index_sha256":sha(INDEX),
              "base_epochs":EPOCHS_BASE,"continuation_epochs":EPOCHS_CONT,
              "continuation_lr":LR,"hard_margin":MARGIN,"hard_weight":HARD_WEIGHT,
              "parameters":parameters,"negative_support":support,
              "elapsed_s":round(time.perf_counter()-started,3),
              "memory":worker.mem_snapshot(),"arms":arms}
    output.parent.mkdir(parents=True,exist_ok=True)
    with output.open("x",encoding="utf8") as f:
        json.dump(result,f,indent=2)
    print(json.dumps({"output":str(output),"elapsed_s":result["elapsed_s"],
                      "memory":result["memory"],
                      "arms":{k:{"unordered":v["unordered_exact"],
                                  "denominator":v["unordered_denominator"],
                                  "swap_recall":v["parent_metrics"]["swap_recall"],
                                  "wrong_destinations":v["shadow"].get("wrong_destination",0)}
                              for k,v in arms.items()}},indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output",type=Path)
    parser.add_argument("--seed",type=int,choices=SEEDS,required=True)
    args = parser.parse_args()
    run(args.seed,args.output)
