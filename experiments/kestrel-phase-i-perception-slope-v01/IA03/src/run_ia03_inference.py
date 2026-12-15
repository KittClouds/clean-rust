"""Score frozen R13 heads over cached features; commit predictions before scoring labels."""
from __future__ import annotations

import argparse
import hashlib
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
PACK = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\partitions\IA01-TRAIN-DATA-V02_COMPONENT_ALLOCATION")
FEATURES = PILOT / "features/pretrained"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
CONTRACT = PHASE / "IA03/IA03_EXECUTION_CONTRACT_V01.json"
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def verify_pinned_sources(contract: dict) -> int:
    count = 0
    for row in contract["source_bindings"]:
        path = Path(row["path"]) if Path(row["path"]).is_absolute() else ROOT / row["path"]
        if sha256(path) != row["sha256"]:
            raise RuntimeError(f"pinned IA03 source hash mismatch: {path}")
        count += 1
    for rel, expected in contract["data"]["train_split_file_hashes"].items():
        path = PACK / rel
        if sha256(path) != expected:
            raise RuntimeError(f"pinned IA03 TRAIN split hash mismatch: {path}")
        count += 1
    return count


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def checkpoint_path(mode: str, seed: int, weight: float | None) -> Path:
    if mode == "P0":
        return HEAVY / f"runs/IA01/uniform_control/seed-{seed}/checkpoint.pt"
    label = f"P1-lambda-{weight:g}" if mode == "P1" else "P2-factorized"
    return HEAVY / f"runs/IA03/{label}/seed-{seed}/checkpoint.pt"


def load_examples(split: str):
    if split == "dev":
        data = PILOT / "dataset-r13-unique-train-full-dev/dev"
        inputs = read_jsonl(data / "input.jsonl")
        index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    else:
        folder = PACK / split
        inputs = read_jsonl(folder / "input.jsonl")
        index = read_jsonl(folder / "feature_index.jsonl")
    if len(inputs) != len(index) or any(x["document_id"] != m["document_id"] for x, m in zip(inputs, index, strict=True)):
        raise RuntimeError(f"input/index mismatch for {split}")
    return inputs, index


def output_span(pred, text: str, offsets: list[list[int]], key: tuple[int, int]):
    a, b = offsets[key[0]][0], offsets[key[1] - 1][1]
    while a < b and text[a].isspace():
        a += 1
    while b > a and text[b - 1].isspace():
        b -= 1
    c2b, _ = pred.byte_maps(text)
    start, end = c2b[a], c2b[b]
    data = text.encode("utf-8")
    return {"start_byte": start, "end_byte": end, "text": data[start:end].decode("utf-8")}


def build_model(core, mode: str):
    model = core.R13Extractor().to(DEVICE)
    if mode == "P2":
        model.span_exist = torch.nn.Linear(256, 1).to(DEVICE)
        model.span_cond_type = torch.nn.Linear(256, len(core.ENTITY_TYPES)).to(DEVICE)
    return model


def score_candidates(core, pred, model, mode: str, states: torch.Tensor, text: str,
                     offsets: list[list[int]], span_cache: dict):
    keys = pred.all_span_keys(offsets, core.CFG["model"]["candidate_span_max_width_tokens"])
    if not keys:
        empty = np.zeros((0, len(core.ENTITY_TYPES) + 1), dtype=np.float32)
        return [], empty, keys, False
    raw = torch.stack([model.span_raw(states, *key) for key in keys])
    z = model.span_proj(raw)
    if mode == "P2":
        existence = model.span_exist(z).squeeze(-1)
        type_logits = model.span_cond_type(z)
        logits = torch.cat((existence.unsqueeze(-1), type_logits), dim=-1)
        accepted = existence >= 0
        type_index = type_logits.argmax(-1)
        margins = existence
        conditional = torch.softmax(type_logits, dim=-1)
        confidence = torch.sigmoid(existence) * conditional.max(-1).values
    else:
        logits = model.span_type(z)
        selected = logits.argmax(-1)
        accepted = selected > 0
        type_index = (logits[:, 1:]).argmax(-1)
        margins = logits.gather(1, selected.unsqueeze(-1)).squeeze(-1) - logits[:, 0]
        confidence = torch.softmax(logits, dim=-1).gather(1, selected.unsqueeze(-1)).squeeze(-1)
    rows = []
    for i, key in enumerate(keys):
        if not bool(accepted[i].item()):
            continue
        cls = int(type_index[i].item())
        span = output_span(pred, text, offsets, key)
        if span["start_byte"] >= span["end_byte"]:
            continue
        kind = int(model.mention_kind(z[i]).argmax().item())
        identity = int(model.identity(z[i]).argmax().item())
        row = {"token_key": key, "z": z[i], "span": span,
               "type": core.ENTITY_TYPES[cls], "kind": core.MENTION_KINDS[kind],
               "identity": "resolved" if identity == 0 else "unresolved",
               "margin": float(margins[i].detach().cpu()),
               "confidence": float(confidence[i].detach().cpu())}
        rows.append(row)
        span_cache[key] = z[i]
    dedup = {}
    for row in rows:
        k = (row["span"]["start_byte"], row["span"]["end_byte"])
        if k not in dedup or row["margin"] > dedup[k]["margin"]:
            dedup[k] = row
    rows = list(dedup.values())
    cap = core.CFG["evaluation"]["candidate_entity_cap_end_to_end"]
    capped = len(rows) > cap
    rows.sort(key=lambda r: (-r["margin"], r["span"]["start_byte"], r["span"]["end_byte"]))
    rows = rows[:cap]
    rows.sort(key=lambda r: (r["span"]["start_byte"], r["span"]["end_byte"]))
    return rows, logits.detach().cpu().numpy().astype(np.float32), keys, capped


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=("P0", "P1", "P2"))
    ap.add_argument("--seed", type=int, choices=(101, 202, 303), required=True)
    ap.add_argument("--split", choices=("train_validation", "train_calibration", "dev"), required=True)
    ap.add_argument("--lambda-exist", type=float, choices=(1.5, 2.0, 3.0))
    args = ap.parse_args()
    if args.mode == "P1" and args.lambda_exist is None:
        ap.error("P1 requires --lambda-exist")
    if args.mode != "P1" and args.lambda_exist is not None:
        ap.error("--lambda-exist applies only to P1")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract.get("status") != "FROZEN_BEFORE_IA03_FITTING":
        raise RuntimeError("IA03 contract is not frozen")
    verified_source_count = verify_pinned_sources(contract)
    sys.path.insert(0, str(PILOT))
    import predict_r13 as pred
    from r13_model import R13Extractor
    import train_r13 as core
    core.CFG = pred.CFG
    core.DEVICE = DEVICE
    core.R13Extractor = R13Extractor
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    checkpoint = checkpoint_path(args.mode, args.seed, args.lambda_exist)
    if not checkpoint.is_file():
        raise FileNotFoundError(checkpoint)
    if args.mode == "P0":
        expected = contract["architectures"]["P0"]["checkpoints"][str(args.seed)]["sha256"]
        if sha256(checkpoint) != expected:
            raise RuntimeError("P0 checkpoint identity differs from the frozen IA03 contract")
        checkpoint_receipt_sha256 = contract["architectures"]["P0"]["checkpoints"][str(args.seed)]["receipt_sha256"]
        baseline_receipt = HEAVY / f"runs/IA01/uniform_control/seed-{args.seed}/TRAINING_RECEIPT.json"
        if sha256(baseline_receipt) != checkpoint_receipt_sha256:
            raise RuntimeError("P0 training receipt identity differs from IA03 contract")
        training_receipt_hash = checkpoint_receipt_sha256
    else:
        training_receipt = checkpoint.parent / "TRAINING_RECEIPT.json"
        fit_receipt = json.loads(training_receipt.read_text(encoding="utf-8"))
        if fit_receipt.get("status") != "completed" or fit_receipt.get("checkpoint_sha256") != sha256(checkpoint):
            raise RuntimeError("fitted head receipt does not bind the requested checkpoint")
        if fit_receipt.get("contract_sha256") != sha256(CONTRACT):
            raise RuntimeError("fitted head used a different IA03 contract")
        training_receipt_hash = sha256(training_receipt)
    model = build_model(core, args.mode).eval()
    loaded = torch.load(checkpoint, map_location=DEVICE, weights_only=True)
    model.load_state_dict(loaded["extractor"], strict=True)
    cache_receipt = json.loads((FEATURES / "FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"))
    identity_path = PHASE / "IA03/receipts/IA03_CACHE_IDENTITY_RECEIPT.json"
    identity = json.loads(identity_path.read_text(encoding="utf-8"))
    sub = contract["substrate"]
    if sha256(identity_path) != sub["cache_identity_receipt_sha256"]:
        raise RuntimeError("frozen feature-cache identity receipt hash mismatch")
    if (identity["feature_sha256"] != sub["cache_feature_sha256"]
            or identity["feature_cache_receipt_sha256"] != sub["cache_receipt_sha256"]
            or identity["feature_bytes"] != sub["cache_feature_file_bytes"]
            or (FEATURES / "features.f32.npy").stat().st_size != sub["cache_feature_file_bytes"]):
        raise RuntimeError("frozen feature-cache identity receipt disagrees with contract or file")
    if cache_receipt["feature_file_sha256"] != sub["cache_feature_sha256"]:
        raise RuntimeError("frozen feature-cache hash mismatch")
    inputs, index = load_examples(args.split)
    all_train = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    all_dev = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    total_tokens = sum(x["length"] for x in all_train) + sum(x["length"] for x in all_dev)
    mmap = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    if mmap.shape != (cache_receipt["layers_saved"], total_tokens, 768):
        raise RuntimeError("cached feature array shape differs from receipt")
    label = f"P1-lambda-{args.lambda_exist:g}" if args.mode == "P1" else args.mode
    out = HEAVY / f"runs/IA03/inference/{args.split}/{label}/seed-{args.seed}"
    if out.exists():
        raise FileExistsError(f"refusing to overwrite inference attempt: {out}")
    out.mkdir(parents=True)
    candidate_arrays = {}
    manifest_rows = []
    score_seconds = []
    predictions_path = out / "dev-predictions.jsonl" if args.split == "dev" else None
    started = time.perf_counter()
    torch.cuda.reset_peak_memory_stats() if DEVICE.type == "cuda" else None
    with torch.inference_mode():
        prediction_stream = predictions_path.open("w", encoding="utf-8", newline="\n") if predictions_path else None
        try:
            for doc_i, (x, meta) in enumerate(zip(inputs, index, strict=True)):
                packet_start = time.perf_counter()
                a, b = meta["start"], meta["start"] + meta["length"]
                states = torch.from_numpy(np.array(mmap[-1, a:b, :], copy=True)).to(DEVICE)
                text = x["text"]
                offsets = meta["offsets_char"]
                span_cache = {}
                decoded, scores, keys, capped = score_candidates(core, pred, model, args.mode, states, text, offsets, span_cache)
                candidate_arrays[f"doc_{doc_i}"] = scores
                manifest_rows.append({"document_id": x["document_id"], "document_index": doc_i,
                                      "text_sha256": hashlib.sha256(text.encode("utf-8")).hexdigest(),
                                      "candidate_token_keys": [list(k) for k in keys], "candidate_count": len(keys)})
                if args.split == "dev":
                    nodes, order, mention_cluster, _pair_results = pred.form_predicted_nodes(model, decoded)
                    output_mentions, entities, unresolved = pred.node_output_mentions(decoded, nodes, mention_cluster, offsets, pred.c2b_map(text))
                    records, record_cap, raw_records = pred.decode_records(model, states, nodes, order, text, offsets, pred.c2b_map(text), span_cache)
                    pred_obj = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": x["document_id"],
                                "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                                "coverage_notes": [], "mentions": output_mentions, "entity_clusters": entities,
                                "unresolved_references": unresolved, "semantic_records": records}
                    row = {"document_id": x["document_id"], "prediction": pred_obj,
                           "diagnostics": {"candidate_entity_cap_activated": capped, "candidate_record_cap_dropped": record_cap,
                                           "uncapped_positive_record_candidates": raw_records, "predicted_mentions": len(decoded),
                                           "predicted_clusters": len(entities)}}
                    prediction_stream.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")
                if DEVICE.type == "cuda":
                    torch.cuda.synchronize()
                score_seconds.append((time.perf_counter() - packet_start) * 1000)
                if (doc_i + 1) % 100 == 0:
                    print(json.dumps({"mode": args.mode, "seed": args.seed, "split": args.split,
                                      "committed_documents": doc_i + 1}), flush=True)
        finally:
            if prediction_stream is not None:
                prediction_stream.close()
    logits_path = out / "candidate_scores.npz"
    np.savez_compressed(logits_path, **candidate_arrays)
    manifest_path = out / "candidate_manifest.jsonl"
    manifest_path.write_text("".join(json.dumps(r, sort_keys=True, separators=(",", ":")) + "\n" for r in manifest_rows), encoding="utf-8")
    q = lambda a, p: float(np.quantile(np.asarray(a, dtype=np.float64), p)) if a else None
    ckpt_hash = sha256(checkpoint)
    receipt = {"schema": "kestrel.ia03.inference-receipt.v1", "status": "predictions_committed_before_label_scoring",
               "mode": args.mode, "lambda_exist": args.lambda_exist, "seed": args.seed, "split": args.split,
               "documents": len(inputs), "candidate_count": sum(len(v) for v in candidate_arrays.values()),
               "candidate_score_columns": ["z_NONE", *core.ENTITY_TYPES] if args.mode != "P2" else ["existence_logit", *core.ENTITY_TYPES],
               "checkpoint_sha256": ckpt_hash, "contract_sha256": sha256(CONTRACT),
               "checkpoint_training_receipt_sha256": training_receipt_hash,
               "verified_frozen_source_count": verified_source_count,
               "source_script_sha256": sha256(Path(__file__)), "frozen_feature_cache_sha256": cache_receipt["feature_file_sha256"],
               "encoder_forward_passes": 0, "gold_targets_read": False, "source_map_read": False,
               "candidate_scores_sha256": sha256(logits_path), "candidate_manifest_sha256": sha256(manifest_path),
               "prediction_file_sha256": sha256(predictions_path) if predictions_path else None,
               "elapsed_seconds": round(time.perf_counter() - started, 3),
               "per_document_ms": {"median": q(score_seconds, .5), "p95": q(score_seconds, .95)},
               "peak_vram_bytes": int(torch.cuda.max_memory_allocated()) if DEVICE.type == "cuda" else 0,
               "parameter_updates": 0, "predictions_committed_before_scoring": True}
    receipt_path = out / "INFERENCE_RECEIPT.json"
    receipt_path.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(receipt, sort_keys=True))


if __name__ == "__main__":
    main()
