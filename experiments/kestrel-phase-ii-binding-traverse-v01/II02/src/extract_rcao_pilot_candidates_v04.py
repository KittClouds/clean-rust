from __future__ import annotations

import argparse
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
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
PACK = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\partitions\IA01-TRAIN-DATA-V02_COMPONENT_ALLOCATION")
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\rcao_pilot\attempt-002")
FEATURES = PILOT / "features/pretrained"
CONTRACT_PATH = II02 / "II02-RCAO-PILOT-CONTRACT-V04.json"
SELECTION_PATH = II02 / "II02-RCAO-PILOT-SELECTION-V01.json"
PHASE0_LOCK = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13/phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_subset16/PHASE0_DIAGNOSTIC_LOCK.json"
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")
SEED = 101


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load pinned module: {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def runtime_modules():
    sys.path.insert(0, str(PILOT))
    import predict_r13 as pred
    import train_r13 as core
    runner = load_module("ia03_inference_rcao_pilot", PHASE / "IA03/src/run_ia03_inference.py")
    from r13_model import R13Extractor

    core.CFG = pred.CFG
    core.DEVICE = DEVICE
    core.R13Extractor = R13Extractor
    if len(core.PREDICATES) != 12 or len(core.ROLES) != 9:
        raise RuntimeError("frozen RCAO pilot feature dimensions no longer match the contract")
    return pred, core, runner


def selected_inputs(split: str, selection: dict, runner) -> tuple[list[dict], list[dict], dict[str, dict]]:
    if split in ("train_validation", "train_calibration"):
        inputs, index = runner.load_examples(split)
        picked = selection["splits"][split]
        doc_ids = {d for component in picked["components"] for d in component["document_ids"]}
        src = {row["document_id"]: row for row in read_jsonl(PACK / split / "source_map.jsonl")}
        kept = [(x, m) for x, m in zip(inputs, index, strict=True) if x["document_id"] in doc_ids]
        if len(kept) != picked["selected_documents"]:
            raise RuntimeError(f"selected document count mismatch for {split}")
        return [x for x, _ in kept], [m for _, m in kept], src

    if split != "dev_continuity":
        raise ValueError(split)
    inputs = runner.read_jsonl(PILOT / "dataset-r13-unique-train-full-dev/dev/input.jsonl")
    index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    wanted = set(selection["dev_continuity"]["source_root_ids"])
    dev_rows = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev/dev/source_map.jsonl")
    src = {row["document_id"]: {"source_roots": [row["counterfactual_root_id"]],
                                 "source_families": [row["family_id"]]} for row in dev_rows}
    keep_ids = {doc for doc, row in src.items() if row["source_roots"][0] in wanted}
    if len(keep_ids) != selection["dev_continuity"]["documents"]:
        raise RuntimeError("Phase0 root lock does not select the expected DEV document count")
    kept = [(x, m) for x, m in zip(inputs, index, strict=True) if x["document_id"] in keep_ids]
    if len(kept) != selection["dev_continuity"]["documents"]:
        raise RuntimeError("DEV continuity input/index selection mismatch")
    return [x for x, _ in kept], [m for _, m in kept], src


def feature_rows(model, core, nodes: dict, order: list[str], states: torch.Tensor,
                 records: list[dict]) -> np.ndarray:
    if not order:
        if records:
            raise RuntimeError("decoder emitted records with no entity nodes")
        return np.zeros((0, 351), dtype=np.float32)

    all_tuples = core.tuple_candidates(order, core.CFG["evaluation"]["record_max_arity"])
    node_z = {node_id: nodes[node_id]["z"] for node_id in order}
    doc = model.doc_proj(states.mean(dim=0))
    tuple_inputs = []
    for key in all_tuples:
        slots = [node_z[node_id] for node_id in key] + [states.new_zeros(256)] * (4 - len(key))
        tuple_inputs.append(torch.cat((*slots, doc), dim=-1))
    if not tuple_inputs:
        if records:
            raise RuntimeError("decoder emitted records with no tuple candidates")
        return np.zeros((0, 351), dtype=np.float32)

    tuple_hidden = model.tuple_proj(torch.stack(tuple_inputs))
    predicate_logits = model.predicate(tuple_hidden)
    candidate_rows = []
    for ti, key in enumerate(all_tuples):
        for pid in range(len(core.PREDICATES)):
            logit = float(predicate_logits[ti, pid].detach().cpu())
            score = float(torch.sigmoid(predicate_logits[ti, pid]).detach().cpu())
            if score >= 0.5:
                candidate_rows.append((score, key, pid, tuple_hidden[ti], ti, logit))
    candidate_rows.sort(key=lambda row: (-row[0], row[1], row[2]))

    expanded = []
    for score, key, pid, hidden, ti, logit in candidate_rows:
        base = model.record_base(hidden, pid)
        count_logits = model.record_count(base)
        count = int(count_logits.argmax().item()) + 1
        for slot in range(count):
            expanded.append((score, key, pid, hidden, ti, logit, count_logits, slot))
    expanded.sort(key=lambda row: (-row[0], row[1], row[2], row[7]))
    cap = core.CFG["evaluation"]["candidate_record_cap_end_to_end"]
    expanded = expanded[:cap]

    if len(expanded) != len(records):
        raise RuntimeError(f"instrumented candidate count {len(expanded)} != native decoder {len(records)}")
    rows: list[np.ndarray] = []
    predicate_count = len(core.PREDICATES)
    role_count = len(core.ROLES)
    for rank, (row, emitted) in enumerate(zip(expanded, records, strict=True)):
        score, key, pid, hidden, ti, logit, count_logits, slot = row
        if emitted["predicate"] != core.PREDICATES[pid]:
            raise RuntimeError("instrumented predicate order differs from native record")
        cond = model.condition(hidden, pid, slot)
        role_logits = []
        role_margins = []
        for slot_idx, node_id in enumerate(key):
            logits = model.role_logits(cond, node_z[node_id], slot_idx)
            vals = torch.topk(logits, k=2).values
            role_logits.extend(logits.detach().cpu().tolist())
            role_margins.append(float((vals[0] - vals[1]).detach().cpu()))
        role_logits.extend([0.0] * (4 - len(key)) * role_count)
        role_margins.extend([0.0] * (4 - len(key)))
        if [p["role"] for p in emitted["participants"]] != [core.ROLES[int(model.role_logits(cond, node_z[nid], i).argmax().item())] for i, nid in enumerate(key)]:
            raise RuntimeError("instrumented role order differs from native decoder")
        competitors = predicate_logits[ti].clone()
        competitors[pid] = -torch.inf
        predicate_margin = logit - float(competitors.max().detach().cpu())
        rank_pct = rank / max(1, len(expanded) - 1)
        pred_onehot = [1.0 if i == pid else 0.0 for i in range(predicate_count)]
        arity_onehot = [1.0 if i == len(key) - 1 else 0.0 for i in range(4)]
        slot_onehot = [1.0 if i == slot else 0.0 for i in range(2)]
        vector = np.asarray(
            hidden.detach().cpu().tolist()
            + model.predicate_embed.weight[pid].detach().cpu().tolist()
            + role_logits
            + role_margins
            + [logit, predicate_margin, rank_pct]
            + count_logits.detach().cpu().tolist()
            + pred_onehot + arity_onehot + slot_onehot,
            dtype=np.float32,
        )
        if vector.shape != (351,):
            raise RuntimeError(f"RCAO feature width {vector.shape} != 351")
        rows.append(vector)
    return np.stack(rows) if rows else np.zeros((0, 351), dtype=np.float32)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("split", choices=("train_validation", "train_calibration", "dev_continuity"))
    ap.add_argument("--smoke", action="store_true")
    args = ap.parse_args()
    contract = json.loads(CONTRACT_PATH.read_text(encoding="utf-8"))
    selection = json.loads(SELECTION_PATH.read_text(encoding="utf-8"))
    if contract["status"] != "FROZEN_BEFORE_RCAO_PILOT_MODEL_CONTACT":
        raise RuntimeError("RCAO pilot contract is not frozen")
    if sha(SELECTION_PATH) != contract["inputs"]["selection_sha256"]:
        raise RuntimeError("selection manifest differs from frozen contract")
    source_paths = {
        "ia03_contract": PHASE / "IA03/IA03_EXECUTION_CONTRACT_V01.json",
        "ia03_inference": PHASE / "IA03/src/run_ia03_inference.py",
        "predict_r13": PILOT / "predict_r13.py",
        "r13_model": PILOT / "r13_model.py",
        "pilot_tasks": PILOT / "pilot_tasks.py",
        "feature_cache_receipt": FEATURES / "FEATURE_CACHE_RECEIPT.json",
        "train_index": FEATURES / "train-index.json",
        "dev_index": FEATURES / "dev-index.json",
        "phase0_lock": PHASE0_LOCK,
        "selection": SELECTION_PATH,
        "dev_source_map": PILOT / "dataset-r13-unique-train-full-dev/dev/source_map.jsonl",
    }
    for key, path in source_paths.items():
        if sha(path) != contract["inputs"]["source_hashes"][key]:
            raise RuntimeError(f"pinned source mismatch: {key}")
    if sha(FEATURES / "features.f32.npy") != contract["inputs"]["feature_cache_sha256"]:
        raise RuntimeError("feature cache hash differs from frozen contract")
    ckpt = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\runs\IA03\P2-factorized\seed-101\checkpoint.pt")
    if sha(ckpt) != contract["inputs"]["parent_p2_checkpoint_sha256"]["101"]:
        raise RuntimeError("P2 checkpoint hash differs from frozen contract")
    pred, core, runner = runtime_modules()
    model = runner.build_model(core, "P2").to(DEVICE).eval()
    loaded = torch.load(ckpt, map_location=DEVICE, weights_only=True)
    model.load_state_dict(loaded["extractor"], strict=True)

    inputs, index, source_map = selected_inputs(args.split, selection, runner)
    if args.smoke:
        inputs, index = inputs[:1], index[:1]
    if len(inputs) != len(index):
        raise RuntimeError("input/index mismatch")
    all_train = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    all_dev = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    total = sum(row["length"] for row in all_train) + sum(row["length"] for row in all_dev)
    cache = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    if cache.shape != (25, total, 768):
        raise RuntimeError("feature cache shape differs from pinned receipt")

    label = f"smoke-{args.split}" if args.smoke else args.split
    out = HEAVY / label / "seed-101"
    if out.exists():
        raise FileExistsError(f"refusing to overwrite RCAO attempt: {out}")
    out.mkdir(parents=True)
    feature_parts: list[np.ndarray] = []
    meta_rows: list[dict] = []
    prediction_path = out / "predictions.jsonl"
    started = time.perf_counter()
    with prediction_path.open("w", encoding="utf-8", newline="\n") as prediction_stream, torch.inference_mode():
        for doc_i, (x, meta) in enumerate(zip(inputs, index, strict=True)):
            if x["document_id"] != meta["document_id"]:
                raise RuntimeError("input/cache document identity mismatch")
            src = source_map[x["document_id"]]
            start, end = meta["start"], meta["start"] + meta["length"]
            states = torch.from_numpy(np.array(cache[-1, start:end, :], copy=True)).to(DEVICE)
            text = x["text"]
            offsets = meta["offsets_char"]
            span_cache: dict = {}
            mentions, _, _, capped = runner.score_candidates(core, pred, model, "P2", states, text, offsets, span_cache)
            nodes, order, mention_cluster, _pair = pred.form_predicted_nodes(model, mentions)
            out_mentions, entities, unresolved = pred.node_output_mentions(mentions, nodes, mention_cluster, offsets, pred.c2b_map(text))
            records, record_cap, raw_records = pred.decode_records(model, states, nodes, order, text, offsets, pred.c2b_map(text), span_cache)
            vectors = feature_rows(model, core, nodes, order, states, records)
            if len(vectors) != len(records):
                raise RuntimeError("candidate feature/output row alignment failure")
            feature_parts.append(vectors)
            for candidate_i, record in enumerate(records):
                participant_members = []
                for participant in record["participants"]:
                    node_id = (f"c:{participant['entity_cluster_id']}" if participant["entity_cluster_id"] is not None
                               else next((n for n in order if nodes[n]["kind"] == "unresolved" and
                                          nodes[n]["candidate_cluster_ids"] == participant["candidate_cluster_ids"]), None))
                    node = nodes.get(node_id) if node_id else None
                    participant_members.append([f"m{i:04d}" for i in node["mention_indices"]] if node else [])
                meta_rows.append({"row": len(meta_rows), "document_id": x["document_id"],
                                  "source_roots": src["source_roots"], "source_families": src["source_families"],
                                  "candidate_index": candidate_i, "record": record,
                                  "participant_member_mention_ids": participant_members})
            packet = {"document_id": x["document_id"], "prediction": {
                "schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": x["document_id"],
                "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                "coverage_notes": [], "mentions": out_mentions, "entity_clusters": entities,
                "unresolved_references": unresolved, "semantic_records": records},
                "diagnostics": {"candidate_entity_cap_activated": capped, "candidate_record_cap_dropped": record_cap,
                                "uncapped_positive_record_candidates": raw_records, "predicted_mentions": len(mentions),
                                "predicted_clusters": len(entities)}}
            prediction_stream.write(json.dumps(packet, ensure_ascii=False, separators=(",", ":")) + "\n")
            if DEVICE.type == "cuda":
                torch.cuda.synchronize()
            if (doc_i + 1) % 16 == 0:
                print(json.dumps({"split": args.split, "documents_committed": doc_i + 1, "candidate_rows": len(meta_rows)}), flush=True)

    features = np.concatenate(feature_parts, axis=0) if feature_parts else np.zeros((0, 351), dtype=np.float32)
    np.save(out / "candidate_features.f32.npy", features, allow_pickle=False)
    with (out / "candidate_meta.jsonl").open("w", encoding="utf-8", newline="\n") as stream:
        for row in meta_rows:
            stream.write(json.dumps(row, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n")
    manifest = {"schema": "kestrel.ii02.rcao-candidate-prediction-manifest.v1",
                "status": "CANDIDATES_COMMITTED_BEFORE_TARGET_LABEL_READ",
                "contract_sha256": sha(CONTRACT_PATH), "selection_sha256": sha(SELECTION_PATH),
                "extractor_sha256": sha(Path(__file__)), "parent_p2_checkpoint_sha256": sha(ckpt),
                "feature_cache_sha256": sha(FEATURES / "features.f32.npy"), "split": args.split,
                "smoke_only": args.smoke, "documents": len(inputs), "candidate_rows": int(features.shape[0]),
                "feature_shape": list(features.shape), "target_files_opened": False,
                "gold_semantic_fields_used_as_input": False, "encoder_forward_passes": 0,
                "optimizer_updates": 0, "elapsed_seconds": round(time.perf_counter() - started, 3),
                "files": {name: {"path": str(out / name), "sha256": sha(out / name), "bytes": (out / name).stat().st_size}
                          for name in ("predictions.jsonl", "candidate_features.f32.npy", "candidate_meta.jsonl")}}
    (out / "PREDICTION-MANIFEST.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(manifest, sort_keys=True))


if __name__ == "__main__":
    main()
