"""Generate frozen D1-D3/D3U oracle-rung predictions without scoring labels."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import sys
import time
from pathlib import Path

import numpy as np
import torch


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
FEATURES = PILOT / "features/pretrained"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
OUT = HEAVY / "runs/IA05/oracle/D1-D3"
CONTRACT = PHASE / "IA05/IA05-EXECUTION-CONTRACT-V01.json"
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")
SEEDS = (101, 202, 303)
RUNG_NAMES = ("D1_gold_boundaries", "D2_gold_typed_mentions", "D3_gold_resolved_partition", "D3U_gold_unresolved_candidates")


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load source module {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def runtime_modules():
    sys.path.insert(0, str(PILOT))
    pred = load_module("predict_r13_ia05_oracle", PILOT / "predict_r13.py")
    model_module = load_module("r13_model_ia05_oracle", PILOT / "r13_model.py")
    core = load_module("train_r13_ia05_oracle", PILOT / "train_r13.py")
    core.CFG = pred.CFG
    core.DEVICE = DEVICE
    core.R13Extractor = model_module.R13Extractor
    runner = load_module("run_ia03_inference_ia05_oracle", PHASE / "IA03/src/run_ia03_inference.py")
    return pred, core, runner


def load_model(seed: int, core, runner):
    model = runner.build_model(core, "P2").to(DEVICE).eval()
    checkpoint = HEAVY / f"runs/IA03/P2-factorized/seed-{seed}/checkpoint.pt"
    loaded = torch.load(checkpoint, map_location=DEVICE, weights_only=True)
    model.load_state_dict(loaded["extractor"], strict=True)
    return model, checkpoint


def check_ia04_shared_weights(seed: int, core, runner, model) -> dict:
    # IA04 V2 freezes the P2 parent and adds only a boundary verifier.
    ia04 = load_module(f"run_ia04_inference_ia05_shared_{seed}", PHASE / "IA04/src/run_ia04_inference_v03.py")
    m4 = ia04.build_model(core, "IA04").to(DEVICE).eval()
    p2_path = HEAVY / f"runs/IA03/P2-factorized/seed-{seed}/checkpoint.pt"
    loaded_parent = torch.load(p2_path, map_location=DEVICE, weights_only=True)
    result = m4.load_state_dict(loaded_parent["extractor"], strict=False)
    expected = {"boundary_verifier.net.0.weight", "boundary_verifier.net.0.bias",
                "boundary_verifier.net.2.weight", "boundary_verifier.net.2.bias"}
    if set(result.missing_keys) != expected or result.unexpected_keys:
        raise RuntimeError("IA04 V2 does not load the matched P2 parent as expected")
    shared = set(model.state_dict()) & set(m4.state_dict())
    mismatched = [key for key in shared if not torch.equal(model.state_dict()[key], m4.state_dict()[key])]
    if mismatched:
        raise RuntimeError(f"P2 and IA04 shared weights differ: {mismatched[:5]}")
    return {"seed": seed, "shared_tensor_count": len(shared), "mismatched_shared_tensors": 0,
            "ia04_parent_hash": sha(p2_path), "interpretation": "D1-D3 bypass mention boundary policy and use the exact shared P2 downstream parameters."}


def gold_span_to_tokens(pred, text: str, mention: dict, offsets: list[list[int]]) -> tuple[int, int]:
    char_to_byte, byte_to_char = pred.byte_maps(text)
    hit = pred.find_token_span(text, offsets, mention["span"], char_to_byte, byte_to_char, evidence=False)
    if hit is None:
        raise RuntimeError(f"gold mention cannot align to cached token offsets: {mention['mention_id']}")
    return int(hit["start"]), int(hit["end"])


def make_mentions(model, pred, core, states, text, offsets, ann, rung):
    char_to_byte, byte_to_char = pred.byte_maps(text)
    mentions = []
    z_by_id = {}
    for i, m in enumerate(ann["mentions"]):
        hit = pred.find_token_span(text, offsets, m["span"], char_to_byte, byte_to_char, evidence=False)
        if hit is None:
            raise RuntimeError(f"gold mention cannot align: {ann['document_id']}/{m['mention_id']}")
        key = (int(hit["start"]), int(hit["end"]))
        z = model.span(states, *key)
        type_logits = model.span_cond_type(z)
        predicted_type = core.ENTITY_TYPES[int(type_logits.argmax().item())]
        entity_type = m["entity_type"] if rung in ("D2_gold_typed_mentions", "D3_gold_resolved_partition", "D3U_gold_unresolved_candidates") else predicted_type
        kind = core.MENTION_KINDS[int(model.mention_kind(z).argmax().item())]
        identity = "resolved" if int(model.identity(z).argmax().item()) == 0 else "unresolved"
        if rung in ("D3_gold_resolved_partition", "D3U_gold_unresolved_candidates"):
            identity = "resolved" if m.get("entity_cluster_id") is not None else "unresolved"
        existence = model.span_exist(z).squeeze(-1)
        confidence = float(torch.sigmoid(existence).detach().cpu() * torch.softmax(type_logits, -1).max().detach().cpu())
        span = {"start_byte": int(m["span"]["start_byte"]), "end_byte": int(m["span"]["end_byte"]), "text": m["span"]["text"]}
        row = {"token_key": key, "z": z, "span": span, "type": entity_type, "kind": kind,
               "identity": identity, "margin": float(existence.detach().cpu()), "confidence": confidence}
        mentions.append(row)
        z_by_id[m["mention_id"]] = z
    return mentions, z_by_id


def make_d3_nodes(model, mentions, ann, use_gold_candidates: bool):
    mention_by_id = {m["mention_id"]: (i, m) for i, m in enumerate(ann["mentions"])}
    nodes = {}
    mention_cluster = {}
    for cluster in ann["entity_clusters"]:
        members = [mention_by_id[mid] for mid in cluster["mention_ids"]]
        members = [(i, mentions[i]) for i, _ in members]
        if not members:
            continue
        node_id = f"c:{cluster['entity_cluster_id']}"
        z = torch.stack([m["z"] for _, m in members]).mean(0)
        first = min(m["token_key"][0] for _, m in members)
        nodes[node_id] = {"kind": "cluster", "cluster_id": cluster["entity_cluster_id"],
                          "entity_type": cluster["entity_type"], "z": z, "first": first,
                          "candidate_cluster_ids": [], "mention_indices": [i for i, _ in members]}
        for i, _ in members:
            mention_cluster[i] = cluster["entity_cluster_id"]
    gold_unresolved = {r["mention_id"]: r for r in ann["unresolved_references"]}
    for i, (source_m, model_m) in enumerate(zip(ann["mentions"], mentions, strict=True)):
        if source_m.get("entity_cluster_id") is not None:
            continue
        candidate_ids = []
        if use_gold_candidates:
            candidate_ids = sorted(gold_unresolved.get(source_m["mention_id"], {}).get("candidate_cluster_ids", []))
        else:
            for j, other in enumerate(mentions):
                if j == i or ann["mentions"][j].get("entity_cluster_id") is None:
                    continue
                left, right = (mentions[i], other) if i < j else (other, mentions[i])
                if int(model.pair(left["z"], right["z"]).argmax().item()) == 2:
                    candidate_ids.append(ann["mentions"][j]["entity_cluster_id"])
            candidate_ids = sorted(set(candidate_ids))
        node_id = f"u:{model_m['span']['start_byte']}:{model_m['span']['end_byte']}"
        nodes[node_id] = {"kind": "unresolved", "cluster_id": None, "entity_type": model_m["type"],
                          "z": model_m["z"], "first": model_m["token_key"][0],
                          "candidate_cluster_ids": candidate_ids, "mention_indices": [i]}
    node_order = sorted(nodes, key=lambda n: (nodes[n]["first"], n))
    return nodes, node_order, mention_cluster, gold_unresolved


def output_d3_mentions(mentions, ann, mention_cluster, nodes):
    output_mentions = []
    for i, (m, row) in enumerate(zip(ann["mentions"], mentions, strict=True)):
        output_mentions.append({"mention_id": m["mention_id"], "span": row["span"], "mention_kind": row["kind"],
                                "entity_type": row["type"], "identity_status": row["identity"],
                                "entity_cluster_id": mention_cluster.get(i), "confidence": row["confidence"]})
    entities = [{"entity_cluster_id": c["entity_cluster_id"], "entity_type": c["entity_type"],
                 "mention_ids": list(c["mention_ids"])} for c in ann["entity_clusters"]]
    unresolved = []
    for i, m in enumerate(ann["mentions"]):
        if m.get("entity_cluster_id") is not None:
            continue
        nid = f"u:{m['span']['start_byte']}:{m['span']['end_byte']}"
        unresolved.append({"mention_id": m["mention_id"], "candidate_cluster_ids": nodes[nid]["candidate_cluster_ids"],
                           "reason": "D3/D3U diagnostic unresolved identity; not assigned a gold resolved entity." , "abstain": True})
    return output_mentions, entities, unresolved


def decode_one(model, pred, core, states, text, offsets, ann, rung):
    span_cache = {}
    mentions, _ = make_mentions(model, pred, core, states, text, offsets, ann, rung)
    if rung in ("D1_gold_boundaries", "D2_gold_typed_mentions"):
        nodes, order, mention_cluster, _pair = pred.form_predicted_nodes(model, mentions)
        output_mentions, entities, unresolved = pred.node_output_mentions(mentions, nodes, mention_cluster, offsets, pred.c2b_map(text))
    else:
        nodes, order, mention_cluster, _gold_unresolved = make_d3_nodes(model, mentions, ann, rung == "D3U_gold_unresolved_candidates")
        output_mentions, entities, unresolved = output_d3_mentions(mentions, ann, mention_cluster, nodes)
    records, cap_dropped, uncapped = pred.decode_records(model, states, nodes, order, text, offsets, pred.c2b_map(text), span_cache)
    prediction = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": ann["document_id"],
                  "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                  "coverage_notes": [f"IA05 {rung} oracle intervention; diagnostic only"],
                  "mentions": output_mentions, "entity_clusters": entities, "unresolved_references": unresolved,
                  "semantic_records": records}
    return {"document_id": ann["document_id"], "prediction": prediction,
            "diagnostics": {"rung": rung, "candidate_entity_cap_bypassed": True,
                            "gold_mention_count": len(ann["mentions"]), "predicted_cluster_count": len(entities),
                            "candidate_record_cap_dropped": cap_dropped, "uncapped_positive_record_candidates": uncapped}}


def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite IA05 oracle outputs: {OUT}")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract["status"] != "FROZEN_BEFORE_IA05_ORACLE_SCORING":
        raise RuntimeError("contract must be frozen before oracle generation")
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    pred, core, runner = runtime_modules()
    inputs = read_jsonl(DATA / "input.jsonl")
    index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    train_index = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    total = sum(r["length"] for r in train_index) + sum(r["length"] for r in index)
    mmap = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    if mmap.shape != (25, total, 768):
        raise RuntimeError(f"feature cache shape mismatch: {mmap.shape}")
    OUT.mkdir(parents=True, exist_ok=True)
    summary = {"schema": "kestrel.ia05.oracle-prediction-manifest.v1", "status": "predictions_committed_before_oracle_scoring",
               "contract_sha256": sha(CONTRACT), "feature_cache_sha256": sha(FEATURES / "features.f32.npy"),
               "input_sha256": sha(DATA / "input.jsonl"), "target_sha256": sha(DATA / "targets.jsonl"),
               "target_fields_used": ["mentions.span", "mentions.entity_type for D2/D3/D3U", "mentions.entity_cluster_id for D3/D3U", "entity_clusters", "unresolved_references for D3U"],
               "semantic_records_read_as_model_input": False, "predictions_scored_during_generation": False,
               "encoder_forward_passes": 0, "optimizer_updates": 0, "systems": {}, "shared_weight_checks": []}
    for seed in SEEDS:
        model, checkpoint = load_model(seed, core, runner)
        summary["shared_weight_checks"].append(check_ia04_shared_weights(seed, core, runner, model))
        if DEVICE.type == "cuda":
            torch.cuda.reset_peak_memory_stats()
        rung_files = {rung: (OUT / rung / f"seed-{seed}" / "predictions.jsonl") for rung in RUNG_NAMES}
        for path in rung_files.values():
            path.parent.mkdir(parents=True, exist_ok=True)
        counts = {rung: 0 for rung in RUNG_NAMES}
        started = time.perf_counter()
        with (DATA / "targets.jsonl").open("r", encoding="utf-8") as target_stream, \
             ExitStack() as stack, torch.inference_mode():
            writers = {rung: stack.enter_context(path.open("w", encoding="utf-8", newline="\n")) for rung, path in rung_files.items()}
            for x, meta in zip(inputs, index, strict=True):
                raw_line = target_stream.readline()
                if not raw_line:
                    raise RuntimeError("target/input row count mismatch")
                raw = json.loads(raw_line)
                if x["document_id"] != meta["document_id"] or x["document_id"] != raw["document_id"]:
                    raise RuntimeError("input/feature/target join mismatch")
                # Project only declared upstream fields; semantic record labels are never passed to a model function.
                ann = {key: raw[key] for key in ("document_id", "mentions", "entity_clusters", "unresolved_references")}
                del raw, raw_line
                a = meta["start"]
                b = a + meta["length"]
                states = torch.from_numpy(np.array(mmap[-1, a:b, :], copy=True)).to(DEVICE)
                text = x["text"]
                offsets = meta["offsets_char"]
                for rung in RUNG_NAMES:
                    row = decode_one(model, pred, core, states, text, offsets, ann, rung)
                    writers[rung].write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")
                    counts[rung] += 1
            if target_stream.readline():
                raise RuntimeError("target/input row count mismatch")
        seed_rows = {}
        for rung, path in rung_files.items():
            seed_rows[rung] = {"path": str(path), "rows": counts[rung], "sha256": sha(path),
                               "bytes": path.stat().st_size}
        summary["systems"][str(seed)] = {"p2_checkpoint_sha256": sha(checkpoint), "documents_per_rung": counts,
            "rungs": seed_rows, "elapsed_seconds": round(time.perf_counter() - started, 3),
            "peak_cuda_memory_bytes": int(torch.cuda.max_memory_allocated()) if DEVICE.type == "cuda" else 0}
    output = OUT / "IA05-ORACLE-PREDICTION-MANIFEST.json"
    output.write_text(json.dumps(summary, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"manifest": str(output), "sha256": sha(output),
                      "documents_per_seed_per_rung": 640, "encoder_forward_passes": 0,
                      "elapsed_seconds": {seed: v["elapsed_seconds"] for seed, v in summary["systems"].items()}}, sort_keys=True))


from contextlib import ExitStack

if __name__ == "__main__":
    main()
