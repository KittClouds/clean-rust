"""Development reconstruction of the archived R4 mechanism and oracle rows."""
import argparse
from collections import Counter, defaultdict
import gc
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import time

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

ROOT = Path(__file__).resolve().parent
PARENT = ROOT.parent / "fpi-00-frozen-plastic-interface-v04"
RUN = Path("D:/codex-runs/fpi-00-frozen-plastic-interface-v04")
SOURCE = PARENT / "scripts/fpi_v04_risc_worker.py"
INDEX = RUN / "stage0a2r_token_shards/public_token_index.json"
INDEX_SHA = "d4de9cd182ba59f5642c6e195ef5b96c1f319c13e00ce1978279adf7a7b5ac96"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_worker():
    spec = importlib.util.spec_from_file_location("fpi_v04_worker", SOURCE)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def class_of(row, predicted, pub, obs_candidates):
    if not row["observed_presence"]:
        return "no_observation"
    wanted = {tuple(row["gold_obs_ctx_span"]), tuple(row["gold_obs_ent_span"])}
    available = {tuple(x) for x in pub[row["cache_idx"]]["obs_spans"]}
    if not wanted <= available:
        return "operand_absent_from_candidate_pool"
    if predicted["observed_context"] is None:
        return "unresolved_observation"
    got = set(obs_candidates)
    if wanted != got:
        return "candidate_present_but_outranked"
    if (predicted["observed_context"], predicted["observed_entity"]) != (
        row["obs_ctx_str"], row["obs_ent_str"]
    ):
        return "correct_unordered_spans_wrong_roles"
    if predicted["correspondence"] != row["role_variant"]:
        return "correct_address_wrong_correspondence"
    return "correct"


def summarize(rows, records):
    by_family = defaultdict(Counter)
    counts = Counter()
    core = [i for i, row in enumerate(rows) if row["slice_kind"] == "CORE_CF"]
    swap = [i for i in core if rows[i]["role_variant"] == "SWAP"]
    visible = [i for i, row in enumerate(rows) if row["observed_presence"]]
    stream = [i for i, row in enumerate(rows) if row["slice_kind"] == "STREAM_CONFIRM_SLICE"]
    outcomes = {}
    for mode, recs in records.items():
        statuses = Counter()
        transitions = Counter()
        entries = []
        for i, (row, rec) in enumerate(zip(rows, recs, strict=True)):
            group = row.get("cluster_id") or row.get("world_id") or "other"
            actual_match = bool(row["observed_presence"]) and row["role_variant"] == "MATCH"
            attempt = bool(rec["safe_to_write_to_query"])
            wrong = attempt and not actual_match
            if row["slice_kind"] != "ROLE_DELETION_CTRL":
                statuses["eligible_observations"] += bool(row["observed_presence"])
                statuses["attempted_query"] += attempt
                statuses["correct_query"] += attempt and actual_match
                statuses["wrong_query"] += wrong
                statuses["eligible_match"] += actual_match
                statuses["unsafe_observation_destination"] += (
                    bool(rec["safe_to_write_observed"])
                    and bool(row["observed_presence"])
                    and (rec["observed_context"], rec["observed_entity"]) !=
                        (row["obs_ctx_str"], row["obs_ent_str"])
                )
            if i in stream:
                statuses["stream_steps"] += 1
                statuses["stream_observation_steps"] += bool(row["observed_presence"])
                statuses["stream_wrong_query"] += wrong
                statuses["stream_wrong_observed_destination"] += (
                    bool(rec["safe_to_write_observed"])
                    and bool(row["observed_presence"])
                    and (rec["observed_context"], rec["observed_entity"]) !=
                        (row["obs_ctx_str"], row["obs_ent_str"])
                )
            if row["slice_kind"] == "CORE_CF":
                by_family[(mode, group)]["rows"] += 1
                by_family[(mode, group)]["wrong_query"] += wrong
            entries.append({"id":row["prompt_id"],"slice":row["slice_kind"],"family":group,
                            "gold_correspondence":row.get("role_variant"),
                            "predicted":rec,"wrong_query":wrong})
        outcomes[mode] = {
            "counts": dict(statuses),
            "swap_recall": sum(recs[i]["correspondence"] == "SWAP" for i in swap) / len(swap),
            "exact_unordered_obs_spans": sum(
                {tuple(rows[i]["gold_obs_ctx_span"]), tuple(rows[i]["gold_obs_ent_span"])}
                == {tuple(s) for s in entries[i]["predicted"].get("unordered_observation_spans", [])}
                for i in visible
            ),
            "rows":entries,
        }
    paired = Counter()
    for native, gold in zip(outcomes["D0"]["rows"], outcomes["D1_GOLD_OBS"]["rows"], strict=True):
        paired[(native["wrong_query"],gold["wrong_query"])] += 1
    return outcomes, {str(key):value for key,value in paired.items()}, {
        f"{mode}/{family}":dict(value) for (mode,family),value in by_family.items()
    }


def run(out, seed, epochs):
    if sha(INDEX) != INDEX_SHA:
        raise ValueError("public feature index changed")
    import torch
    worker = load_worker()
    worker.setup_cpu_worker()
    t0 = time.perf_counter()
    splits, _, shards = worker.load_public_shards_and_splits(("DEV_B_TRAIN",))
    tr = splits["DEV_B_TRAIN"]
    stats = worker.compute_train_stats(tr, shards, depth_mode="dual")
    packed = worker.pack_rows_tensors(tr, shards, stats, include_supervision=True)
    del splits, shards, tr
    gc.collect()
    model, params = worker.fit_risc_arm("R4","dual",seed,packed,epochs=epochs)
    del packed
    gc.collect()
    splits, _, shards = worker.load_public_shards_and_splits(("DEV_B_CONFIRM",))
    rows = splits["DEV_B_CONFIRM"]
    bt = worker.pack_rows_tensors(rows, shards, stats, include_supervision=True)
    pub = shards["pub"]
    del shards["vecs"]
    gc.collect()
    records = {}
    for mode in ("D0","D1_GOLD_OBS","D4_GOLD_ROLES"):
        recs, _ = worker.predict_risc_records("R4",model,rows,bt,pub,oracle=mode)
        with torch.no_grad():
            output = model(bt,oracle=mode)
        i1 = output["po_1"].argmax(dim=-1).tolist()
        i2 = output["po_2"].argmax(dim=-1).tolist()
        for i, rec in enumerate(recs):
            rec["unordered_observation_spans"] = [
                bt["o_pairs"][i1[i]], bt["o_pairs"][i2[i]]
            ] if rows[i]["observed_presence"] else []
            rec["first_failure"] = class_of(rows[i],rec,pub,rec["unordered_observation_spans"])
            rec["observed_candidate_count"] = len(pub[rows[i]["cache_idx"]]["obs_spans"])
        records[mode] = recs
    metrics = {mode:worker.summarize_metrics(rows,recs,
        worker.predict_risc_records("R4",model,rows,bt,pub,oracle=mode)[1],
        f"development_reconstruction::{mode}") for mode,recs in records.items()}
    outcome, paired, families = summarize(rows, records)
    result={"identity":f"FPI_BINDING_DEV_REPLAY_{seed}","classification":"development_reconstruction",
            "parent_source_sha256":sha(SOURCE),"public_index_sha256":sha(INDEX),
            "seed":seed,"epochs":epochs,"parameters":params,
            "elapsed_s":round(time.perf_counter()-t0,3),"memory":worker.mem_snapshot(),
            "metrics":metrics,"paired_wrong_query":paired,"family_counts":families,
            "modes":outcome}
    out.parent.mkdir(parents=True,exist_ok=True)
    with out.open("x",encoding="utf8") as handle:
        json.dump(result,handle,indent=2)
    print(json.dumps({"output":str(out),"elapsed_s":result["elapsed_s"],
                      "memory":result["memory"],"D0":metrics["D0"],
                      "D1_wrong":outcome["D1_GOLD_OBS"]["counts"]["wrong_query"]},indent=2))


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("output",type=Path)
    parser.add_argument("--seed",type=int,default=20261203)
    parser.add_argument("--epochs",type=int,default=120)
    args=parser.parse_args()
    run(args.output,args.seed,args.epochs)
