"""Decode N1-R partitions with the unchanged cached-feature IA04 operator."""
from __future__ import annotations

import gzip
import hashlib
import importlib.util
import json
import sys
import time
from pathlib import Path

import numpy as np
import torch


ROOT = Path(__file__).resolve().parents[4]
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
II01_SRC = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01/src"
sys.path.insert(0, str(II01_SRC))
import extract_native_pair_scores as gen  # noqa: E402
import run_i4_downstream as i4  # noqa: E402

HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
PARENT_HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
PAIR_DIR = HEAVY / "predictions/IA04-V2/attempt-003"
PARTITION_DIR = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\partitions\n1r-attempt-001")
OUTPUT = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\predictions\n1r-attempt-001")
CONTRACT = II02 / "II02-EXECUTION-CONTRACT-V01.json"
PARTITION_MANIFEST = PARTITION_DIR / "II02-N1R-PARTITION-MANIFEST-V01.json"
POLICIES = ("singleton", "preserve_native_ineligible")
SEEDS = (101, 202, 303)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path) -> list[dict]:
    with path.open("r", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def verify_locked_sources(contract: dict) -> dict:
    if sha(Path(__file__)) != contract["scripts"]["downstream_runner_sha256"]:
        raise RuntimeError("N1-R downstream runner differs from frozen contract")
    pm = json.loads(PARTITION_MANIFEST.read_text(encoding="utf-8"))
    if pm["execution_contract_sha256"] != sha(CONTRACT):
        raise RuntimeError("partition manifest does not belong to frozen contract")
    parent_contract = gen.CONTRACT
    if sha(parent_contract) != contract["parent"]["ii01_execution_contract_sha256"]:
        raise RuntimeError("II01 execution contract changed")
    parent = json.loads(parent_contract.read_text(encoding="utf-8"))
    gen.verify_contract(parent)
    for name, key in (("input_path", "input_sha256"), ("targets_path", "targets_sha256"),
                      ("source_map_path", "source_map_sha256")):
        item = contract["locked_dev_files"]
        if sha(Path(item[name])) != item[key]:
            raise RuntimeError(f"locked DEV file changed: {name}")
    pair_manifest = PAIR_DIR / "II01-NATIVE-PAIR-SCORE-MANIFEST.json"
    if sha(pair_manifest) != contract["parent"]["pair_score_manifest_sha256"]:
        raise RuntimeError("native pair-score manifest changed")
    pair_data = json.loads(pair_manifest.read_text(encoding="utf-8"))
    for seed in SEEDS:
        pair_spec = pair_data["per_seed"][str(seed)]
        pair_path = Path(pair_spec["pair_output_path"])
        if pair_path.stat().st_size != pair_spec["pair_output_bytes"] or sha(pair_path) != pair_spec["pair_output_sha256"]:
            raise RuntimeError(f"native pair-score artifact changed for seed {seed}")
        native_path = PARENT_HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/dev-predictions.jsonl"
        if sha(native_path) != contract["parent"]["ia04_v2_native_prediction_sha256"][str(seed)]:
            raise RuntimeError(f"native IA04 predictions changed for seed {seed}")
    for seed in SEEDS:
        for policy in POLICIES:
            spec = pm["per_seed"][str(seed)]["partition_files"][policy]
            if sha(Path(spec["path"])) != spec["sha256"]:
                raise RuntimeError(f"N1-R partition changed: {seed}/{policy}")
    return pm


def main() -> None:
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract["authority"]["protected_evaluation"] or contract["authority"]["qual_contact"]:
        raise RuntimeError("authority boundary mismatch")
    pm = verify_locked_sources(contract)
    if OUTPUT.exists() and any(OUTPUT.iterdir()):
        raise FileExistsError(f"refusing to overwrite N1-R predictions: {OUTPUT}")
    OUTPUT.mkdir(parents=True, exist_ok=True)

    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    pred, core, infer = gen.runtime_modules()
    inputs = gen.read_jsonl(gen.DATA / "input.jsonl")
    index = json.loads((gen.FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    train_index = json.loads((gen.FEATURES / "train-index.json").read_text(encoding="utf-8"))
    cache = np.load(gen.FEATURES / "features.f32.npy", mmap_mode="r")
    expected_shape = (25, sum(x["length"] for x in train_index) + sum(x["length"] for x in index), 768)
    if cache.shape != expected_shape or len(inputs) != len(index) or len(inputs) != 640:
        raise RuntimeError(f"frozen input/cache shape mismatch: {cache.shape}, {len(inputs)}, {len(index)}")

    start_wall, start_cpu = time.perf_counter(), time.process_time()
    run = {"schema": "kestrel.ii02.n1r-downstream-manifest.v1", "status": "running",
           "execution_contract_sha256": sha(CONTRACT), "partition_manifest_sha256": sha(PARTITION_MANIFEST),
           "encoder_forward_passes": 0, "optimizer_updates": 0, "targets_opened": False,
           "per_seed": {}}
    for seed in SEEDS:
        model = gen.load_model(seed, core, infer)
        parent_seed = PARENT_HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}"
        locked = rows(parent_seed / "dev-predictions.jsonl")
        saved_scores = np.load(parent_seed / "candidate_scores.npz", allow_pickle=False)
        with gzip.open(PAIR_DIR / f"seed-{seed}-pairwise.jsonl.gz", "rt", encoding="utf-8") as f:
            pair_rows = [json.loads(line) for line in f]
        parts_by_policy = {policy: rows(Path(pm["per_seed"][str(seed)]["partition_files"][policy]["path"]))
                           for policy in POLICIES}
        if not (len(locked) == len(pair_rows) == 640 and all(len(v) == 640 for v in parts_by_policy.values())):
            raise RuntimeError(f"seed {seed}: expected 640 locked rows and partitions")
        outs = {policy: (OUTPUT / f"seed-{seed}-{policy}-predictions.jsonl").open("x", encoding="utf-8", newline="\n")
                for policy in POLICIES}
        parity = {"candidate_score_arrays_bit_identical": 0, "pair_logits_bit_identical": 0,
                  "native_predictions_exact": 0, "documents": 0}
        try:
            with torch.inference_mode():
                for doc_i, (source, meta, locked_row, pair_row) in enumerate(zip(inputs, index, locked, pair_rows, strict=True)):
                    doc = source["document_id"]
                    if not (doc == meta["document_id"] == locked_row["document_id"] == pair_row["document_id"]):
                        raise RuntimeError(f"document ordering mismatch seed={seed} index={doc_i}")
                    for policy in POLICIES:
                        if parts_by_policy[policy][doc_i]["document_id"] != doc:
                            raise RuntimeError(f"partition document mismatch seed={seed}/{policy}/{doc_i}")
                    a, b = int(meta["start"]), int(meta["start"] + meta["length"])
                    states = torch.from_numpy(np.array(cache[-1, a:b, :], copy=True)).to(gen.DEVICE)
                    text, offsets = source["text"], meta["offsets_char"]
                    span_cache = {}
                    decoded, scores, _keys, capped = infer.score_candidates(core, pred, model, "IA04", states, text, offsets, span_cache)
                    saved = saved_scores[f"doc_{doc_i}"]
                    if scores.shape != saved.shape or not np.array_equal(scores, saved):
                        raise RuntimeError(f"candidate scores differ from locked IA04 at {seed}/{doc}")
                    parity["candidate_score_arrays_bit_identical"] += 1

                    captured: list[list[float]] = []
                    original_pair = model.pair
                    def pair_capture(left, right):
                        logits = original_pair(left, right)
                        captured.append(logits.detach().to(device="cpu", dtype=torch.float32).tolist())
                        return logits
                    model.pair = pair_capture
                    native_nodes, native_order, native_clusters, _native_pairs = pred.form_predicted_nodes(model, decoded)
                    model.pair = original_pair
                    if len(captured) != len(pair_row["pairs"]):
                        raise RuntimeError(f"pair-logit count differs at {seed}/{doc}")
                    if any(not np.array_equal(np.asarray(x, dtype=np.float32), np.asarray(p["logits"], dtype=np.float32))
                           for x, p in zip(captured, pair_row["pairs"], strict=True)):
                        raise RuntimeError(f"pair-logit mismatch at {seed}/{doc}")
                    parity["pair_logits_bit_identical"] += 1
                    c2b = pred.c2b_map(text)
                    nmentions, nentities, nunresolved = pred.node_output_mentions(decoded, native_nodes, native_clusters, offsets, c2b)
                    nrecords, _ncap, _nraw = pred.decode_records(model, states, native_nodes, native_order, text, offsets, c2b, span_cache)
                    native_prediction = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": doc,
                        "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                        "coverage_notes": [], "mentions": nmentions, "entity_clusters": nentities,
                        "unresolved_references": nunresolved, "semantic_records": nrecords}
                    if not gen.locked_prediction_equivalent(native_prediction, locked_row["prediction"]):
                        raise RuntimeError(f"native prediction parity failure at {seed}/{doc}")
                    parity["native_predictions_exact"] += 1

                    pair_results = {(p["i"], p["j"]): {"class": p["predicted_class"], "prob": p["probabilities"]}
                                    for p in pair_row["pairs"]}
                    for policy in POLICIES:
                        part = parts_by_policy[policy][doc_i]
                        resolved_indices = part["resolved_mention_indices"]
                        labels = part["partition_labels"]
                        expected = [i for i, m in enumerate(decoded) if m["identity"] == "resolved"]
                        if resolved_indices != expected:
                            raise RuntimeError(f"partition occurrence indexes mismatch at {seed}/{policy}/{doc}")
                        nodes, order, clusters = i4.load_partition_nodes(decoded, pair_results, resolved_indices, labels)
                        mentions, entities, unresolved = pred.node_output_mentions(decoded, nodes, clusters, offsets, c2b)
                        records, record_cap, raw_records = pred.decode_records(model, states, nodes, order, text, offsets, c2b, span_cache)
                        prediction = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": doc,
                            "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                            "coverage_notes": [], "mentions": mentions, "entity_clusters": entities,
                            "unresolved_references": unresolved, "semantic_records": records}
                        outs[policy].write(json.dumps({"document_id": doc, "prediction": prediction,
                            "candidate_inventory_count": len(_keys), "candidate_cap_activated": bool(capped),
                            "uncapped_positive_record_candidates": raw_records, "candidate_record_cap_dropped": record_cap},
                            ensure_ascii=False, separators=(",", ":")) + "\n")
                    parity["documents"] += 1
        finally:
            for output in outs.values():
                output.close()
            saved_scores.close()
        seed_outputs = {}
        for policy in POLICIES:
            path = OUTPUT / f"seed-{seed}-{policy}-predictions.jsonl"
            seed_outputs[policy] = {"path": str(path), "sha256": sha(path), "bytes": path.stat().st_size}
        run["per_seed"][str(seed)] = {"parity": parity, "outputs": seed_outputs}
        model.cpu()
        del model
    run["elapsed_seconds"] = round(time.perf_counter() - start_wall, 3)
    run["process_cpu_seconds"] = round(time.process_time() - start_cpu, 3)
    try:
        import psutil
        run["process_rss_bytes_after_run"] = int(psutil.Process().memory_info().rss)
    except ImportError:
        run["process_rss_bytes_after_run"] = None
    run["status"] = "n1r_outputs_committed_with_exact_native_parity"
    manifest = OUTPUT / "II02-N1R-PREDICTION-MANIFEST-V01.json"
    manifest.write_text(json.dumps(run, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": run["status"], "manifest": str(manifest), "sha256": sha(manifest),
                      "elapsed_seconds": run["elapsed_seconds"], "process_cpu_seconds": run["process_cpu_seconds"],
                      "per_seed": run["per_seed"]}, sort_keys=True))


if __name__ == "__main__":
    main()
