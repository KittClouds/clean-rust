"""Run the frozen IA04 decoder with native and score-only I4 partitions."""
from __future__ import annotations

import gzip
import hashlib
import json
import time
from collections import defaultdict
from pathlib import Path

import numpy as np
import torch

import extract_native_pair_scores as gen


ROOT = Path(__file__).resolve().parents[4]
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
PAIR_DIR = HEAVY / "predictions/IA04-V2/attempt-003"
PARTITION_DIR = HEAVY / "predictions/IA04-V2/partition-i4/attempt-001"
CONTRACT = II01 / "II01-I4-DOWNSTREAM-CONTRACT-V01.json"
OUTPUT = HEAVY / "predictions/I4/attempt-001"
SEEDS = (101, 202, 303)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def load_partition_nodes(mentions: list[dict], pair_results: dict, resolved_indices: list[int], labels: list[int | str]):
    if len(resolved_indices) != len(labels):
        raise RuntimeError("I4 label count differs from resolved occurrence list")
    groups: dict[str, list[int]] = defaultdict(list)
    for occ, label in zip(resolved_indices, labels, strict=True):
        if mentions[occ]["identity"] != "resolved":
            raise RuntimeError("I4 partition references a nonresolved prediction")
        groups[str(label)].append(occ)
    sorted_groups = sorted(groups.values(), key=lambda ids: min(
        (mentions[i]["span"]["start_byte"], mentions[i]["span"]["end_byte"]) for i in ids))
    nodes: dict[str, dict] = {}
    mention_cluster: dict[int, str] = {}
    for ci, ids in enumerate(sorted_groups):
        cid = f"p{ci:04d}"
        z = torch.stack([mentions[i]["z"] for i in ids]).mean(dim=0)
        types = [mentions[i]["type"] for i in ids]
        typ = max(sorted(set(types)), key=lambda t: (types.count(t), t))
        first = min(mentions[i]["token_key"][0] for i in ids)
        node_id = f"c:{cid}"
        nodes[node_id] = {"kind": "cluster", "cluster_id": cid, "entity_type": typ, "z": z,
                          "first": first, "candidate_cluster_ids": [], "mention_indices": ids}
        for i in ids:
            mention_cluster[i] = cid
    for i, mention in enumerate(mentions):
        if mention["identity"] != "unresolved":
            continue
        candidates = set()
        for j, other in enumerate(mentions):
            if j == i or other["identity"] != "resolved":
                continue
            pair = pair_results.get(tuple(sorted((i, j))))
            if pair and pair["class"] == 2:
                cid = mention_cluster.get(j)
                if cid is not None:
                    candidates.add(cid)
        node_id = f"u:{mention['span']['start_byte']}:{mention['span']['end_byte']}"
        nodes[node_id] = {"kind": "unresolved", "cluster_id": None, "entity_type": mention["type"],
                          "z": mention["z"], "first": mention["token_key"][0],
                          "candidate_cluster_ids": sorted(candidates), "mention_indices": [i]}
    order = sorted(nodes, key=lambda key: (nodes[key]["first"], key))
    return nodes, order, mention_cluster


def main() -> None:
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if sha(Path(__file__)) != contract["script_sha256"]:
        raise RuntimeError("downstream script differs from frozen contract")
    if sha(gen.CONTRACT) != contract["parent_execution_contract_sha256"]:
        raise RuntimeError("parent execution contract changed")
    parent = json.loads(gen.CONTRACT.read_text(encoding="utf-8"))
    gen.verify_contract(parent)
    for path, expected in contract["verified_inputs"].items():
        if sha(Path(path)) != expected:
            raise RuntimeError(f"input artifact changed: {path}")
    partition_manifest = PARTITION_DIR / "II01-I4-PARTITION-MANIFEST.json"
    if sha(partition_manifest) != contract["partition_manifest_sha256"]:
        raise RuntimeError("I4 partition manifest changed")
    pmanifest = json.loads(partition_manifest.read_text(encoding="utf-8"))
    for seed in SEEDS:
        item = pmanifest["per_seed"][str(seed)]
        path = Path(item["path"])
        if sha(path) != item["sha256"]:
            raise RuntimeError(f"partition file changed for seed {seed}")
    if OUTPUT.exists() and any(OUTPUT.iterdir()):
        raise FileExistsError(f"refusing to overwrite {OUTPUT}")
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

    started_all, cpu_start = time.perf_counter(), time.process_time()
    result = {"schema": "kestrel.ii01.i4-downstream-manifest.v1", "status": "running",
              "contract_sha256": sha(CONTRACT), "parent_execution_contract_sha256": sha(gen.CONTRACT),
              "encoder_forward_passes": 0, "optimizer_updates": 0, "per_seed": {}}
    for seed in SEEDS:
        model = gen.load_model(seed, core, infer)
        base = gen.PARENT_HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}"
        locked = gen.read_jsonl(base / "dev-predictions.jsonl")
        saved_scores = np.load(base / "candidate_scores.npz", allow_pickle=False)
        pair_path = PAIR_DIR / f"seed-{seed}-pairwise.jsonl.gz"
        with gzip.open(pair_path, "rt", encoding="utf-8") as f:
            pair_rows = [json.loads(line) for line in f]
        partition_path = PARTITION_DIR / f"seed-{seed}-i4-partitions.jsonl"
        partitions = gen.read_jsonl(partition_path)
        if not (len(locked) == len(pair_rows) == len(partitions) == 640):
            raise RuntimeError(f"seed {seed} input row count mismatch")
        out_path = OUTPUT / f"seed-{seed}-i4-predictions.jsonl"
        candidate_exact = native_parity = pair_exact = 0
        with out_path.open("x", encoding="utf-8", newline="\n") as out, torch.inference_mode():
            for doc_i, (source, meta, locked_row, pair_row, part) in enumerate(zip(inputs, index, locked, pair_rows, partitions, strict=True)):
                doc = source["document_id"]
                if not (doc == meta["document_id"] == locked_row["document_id"] == pair_row["document_id"] == part["document_id"]):
                    raise RuntimeError(f"document ordering mismatch at {seed}/{doc_i}")
                a, b = int(meta["start"]), int(meta["start"] + meta["length"])
                states = torch.from_numpy(np.array(cache[-1, a:b, :], copy=True)).to(gen.DEVICE)
                text, offsets = source["text"], meta["offsets_char"]
                span_cache = {}
                decoded, scores, _keys, _capped = infer.score_candidates(core, pred, model, "IA04", states, text, offsets, span_cache)
                saved = saved_scores[f"doc_{doc_i}"]
                if scores.shape != saved.shape or not np.array_equal(scores, saved):
                    raise RuntimeError(f"candidate score mismatch at {seed}/{doc_i}")
                candidate_exact += 1

                captured: list[list[float]] = []
                original_pair = model.pair
                def pair_capture(left, right):
                    logits = original_pair(left, right)
                    captured.append(logits.detach().to(device="cpu", dtype=torch.float32).tolist())
                    return logits
                model.pair = pair_capture
                native_nodes, native_order, native_clusters, native_pairs = pred.form_predicted_nodes(model, decoded)
                model.pair = original_pair
                if len(captured) != len(pair_row["pairs"]):
                    raise RuntimeError(f"pair count mismatch at {seed}/{doc_i}")
                if any(not np.array_equal(np.asarray(x, dtype=np.float32), np.asarray(p["logits"], dtype=np.float32))
                       for x, p in zip(captured, pair_row["pairs"], strict=True)):
                    raise RuntimeError(f"pair logits changed at {seed}/{doc_i}")
                pair_exact += 1
                c2b = pred.c2b_map(text)
                native_mentions, native_entities, native_unresolved = pred.node_output_mentions(
                    decoded, native_nodes, native_clusters, offsets, c2b)
                native_records, _native_cap, _native_raw = pred.decode_records(
                    model, states, native_nodes, native_order, text, offsets, c2b, span_cache)
                native_prediction = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": doc,
                    "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                    "coverage_notes": [], "mentions": native_mentions, "entity_clusters": native_entities,
                    "unresolved_references": native_unresolved, "semantic_records": native_records}
                if not gen.locked_prediction_equivalent(native_prediction, locked_row["prediction"]):
                    raise RuntimeError(f"native decoder parity failure at {seed}/{doc_i}")
                native_parity += 1

                resolved_indices = part["resolved_mention_indices"]
                labels = part["partition_labels"]
                expected_indices = [i for i, m in enumerate(decoded) if m["identity"] == "resolved"]
                if resolved_indices != expected_indices:
                    raise RuntimeError(f"partition occurrence index mismatch at {seed}/{doc_i}")
                pair_results = {(p["i"], p["j"]): {"class": p["predicted_class"], "prob": p["probabilities"]}
                                for p in pair_row["pairs"]}
                nodes, order, clusters = load_partition_nodes(decoded, pair_results, resolved_indices, labels)
                output_mentions, entities, unresolved = pred.node_output_mentions(decoded, nodes, clusters, offsets, c2b)
                records, record_cap, raw_records = pred.decode_records(model, states, nodes, order, text, offsets, c2b, span_cache)
                prediction = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": doc,
                    "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                    "coverage_notes": [], "mentions": output_mentions, "entity_clusters": entities,
                    "unresolved_references": unresolved, "semantic_records": records}
                out.write(json.dumps({"document_id": doc, "prediction": prediction,
                                      "candidate_inventory_count": len(_keys), "candidate_cap_activated": bool(_capped),
                                      "uncapped_positive_record_candidates": raw_records,
                                      "candidate_record_cap_dropped": record_cap},
                                     ensure_ascii=False, separators=(",", ":")) + "\n")
        saved_scores.close()
        result["per_seed"][str(seed)] = {"documents": 640, "candidate_score_arrays_bit_identical": candidate_exact,
            "pair_logits_bit_identical": pair_exact, "native_full_predictions_exact": native_parity,
            "i4_prediction_path": str(out_path), "i4_prediction_sha256": sha(out_path), "i4_prediction_bytes": out_path.stat().st_size}
        model.cpu()
        del model
    result["elapsed_seconds"] = round(time.perf_counter() - started_all, 3)
    result["process_cpu_seconds"] = round(time.process_time() - cpu_start, 3)
    try:
        import psutil
        result["process_rss_bytes_after_run"] = int(psutil.Process().memory_info().rss)
    except ImportError:
        result["process_rss_bytes_after_run"] = None
    result["status"] = "native_parity_pass_i4_outputs_committed"
    manifest_path = OUTPUT / "II01-I4-DOWNSTREAM-MANIFEST.json"
    manifest_path.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "manifest": str(manifest_path),
                      "manifest_sha256": sha(manifest_path), "elapsed_seconds": result["elapsed_seconds"],
                      "process_cpu_seconds": result["process_cpu_seconds"], "per_seed": result["per_seed"]}, sort_keys=True))


if __name__ == "__main__":
    main()
