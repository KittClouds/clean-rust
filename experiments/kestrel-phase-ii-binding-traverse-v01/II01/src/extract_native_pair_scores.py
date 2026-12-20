"""Reconstruct locked IA04 V2 predictions and preserve pairwise identity scores.

This generator reads only public DEV text, frozen cached encoder states, locked
IA04 V2 candidate scores, and the already committed native predictions. It never
opens DEV targets or changes model parameters.
"""
from __future__ import annotations

import gzip
import hashlib
import importlib.util
import json
import os
import sys
import time
import traceback
from pathlib import Path

import numpy as np
import torch


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
FEATURES = PILOT / "features/pretrained"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
PARENT_HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
CONTRACT = II01 / "II01-EXECUTION-CONTRACT-V03.json"
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")
SEEDS = (101, 202, 303)


def sha256(path: Path) -> str:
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
        raise RuntimeError(f"cannot import pinned module: {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def runtime_modules():
    sys.path.insert(0, str(PILOT))
    pred = load_module("predict_r13_ii01_native", PILOT / "predict_r13.py")
    model_module = load_module("r13_model_ii01_native", PILOT / "r13_model.py")
    core = load_module("train_r13_ii01_native", PILOT / "train_r13.py")
    core.CFG = pred.CFG
    core.DEVICE = DEVICE
    core.R13Extractor = model_module.R13Extractor
    infer = load_module("run_ia04_v03_ii01_native", PHASE / "IA04/src/run_ia04_inference_v03.py")
    return pred, core, infer


def load_model(seed: int, core, infer):
    model = infer.build_model(core, "IA04").to(DEVICE).eval()
    parent_path = PARENT_HEAVY / f"runs/IA03/P2-factorized/seed-{seed}/checkpoint.pt"
    parent = torch.load(parent_path, map_location=DEVICE, weights_only=True)
    result = model.load_state_dict(parent["extractor"], strict=False)
    expected_missing = {
        "boundary_verifier.net.0.weight", "boundary_verifier.net.0.bias",
        "boundary_verifier.net.2.weight", "boundary_verifier.net.2.bias",
    }
    if set(result.missing_keys) != expected_missing or result.unexpected_keys:
        raise RuntimeError(f"matched P2 parent load mismatch, seed={seed}")
    verifier_path = PARENT_HEAVY / f"runs/IA04/V2/seed-{seed}/verifier.pt"
    verifier = torch.load(verifier_path, map_location=DEVICE, weights_only=True)
    model.boundary_verifier.load_state_dict(verifier["state_dict"], strict=True)
    return model


def verify_contract(contract: dict) -> None:
    if contract.get("status") != "FROZEN_BEFORE_II01_NATIVE_PAIR_SCORE_GENERATION":
        raise RuntimeError("II01 contract is not frozen for native pair scoring")
    if sha256(Path(__file__)) != contract["generation_script_sha256"]:
        raise RuntimeError("pair-score generation source hash mismatch")
    for row in contract["verified_sources"]:
        path = Path(row["path"])
        if sha256(path) != row["sha256"]:
            raise RuntimeError(f"pinned source changed after freeze: {path}")
    feature_path = FEATURES / "features.f32.npy"
    if feature_path.stat().st_size != contract["substrate"]["feature_cache_bytes"]:
        raise RuntimeError("feature cache byte size changed after freeze")
    if sha256(feature_path) != contract["substrate"]["feature_cache_sha256"]:
        raise RuntimeError("feature cache content changed after freeze")
    for seed in SEEDS:
        key = str(seed)
        refs = [
            contract["candidate_identity"]["parent_checkpoints"][key],
            contract["candidate_identity"]["candidate_score_references"][key],
            contract["candidate_identity"]["candidate_score_references"][key]["verifier_checkpoint"],
            contract["candidate_identity"]["locked_native_predictions"][key],
        ]
        refs.append({
            "path": contract["candidate_identity"]["candidate_score_references"][key]["manifest_path"],
            "sha256": contract["candidate_identity"]["candidate_score_references"][key]["manifest_sha256"],
        })
        for ref in refs:
            path = Path(ref["path"])
            if sha256(path) != ref["sha256"]:
                raise RuntimeError(f"locked model artifact changed after freeze: {path}")


def locked_prediction_equivalent(actual: dict, locked: dict) -> bool:
    return actual == locked


def main() -> None:
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    verify_contract(contract)
    output_root = HEAVY / "predictions/IA04-V2" / contract["prediction_attempt"]
    if output_root.exists() and any(output_root.iterdir()):
        raise FileExistsError(f"refusing to overwrite II01 attempt: {output_root}")
    output_root.mkdir(parents=True, exist_ok=True)

    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    pred, core, infer = runtime_modules()
    inputs = read_jsonl(DATA / "input.jsonl")
    index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    train_index = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    cache = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    expected_shape = (25, sum(x["length"] for x in train_index) + sum(x["length"] for x in index), 768)
    if cache.shape != expected_shape or len(inputs) != len(index) or len(inputs) != 640:
        raise RuntimeError(f"frozen input/cache shape mismatch: {cache.shape}, {len(inputs)}, {len(index)}")

    result = {
        "schema": "kestrel.ii01.native-pair-score-manifest.v1",
        "status": "predictions_committed_before_identity_label_scoring",
        "execution_contract_sha256": sha256(CONTRACT),
        "generation_script_sha256": sha256(Path(__file__)),
        "feature_cache_sha256": contract["substrate"]["feature_cache_sha256"],
        "encoder_forward_passes": 0,
        "optimizer_updates": 0,
        "target_files_opened": False,
        "per_seed": {},
        "source_lock_checks": [],
    }
    process_start = time.perf_counter()
    cpu_start = time.process_time()
    try:
        for seed in SEEDS:
            model = load_model(seed, core, infer)
            base = PARENT_HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}"
            locked_rows = read_jsonl(base / "dev-predictions.jsonl")
            candidate_path = base / "candidate_scores.npz"
            saved_scores = np.load(candidate_path, allow_pickle=False)
            output_path = output_root / f"seed-{seed}-pairwise.jsonl.gz"
            parity_docs = 0
            exact_candidate_arrays = 0
            pair_count = 0
            docs = []
            started = time.perf_counter()
            with gzip.open(output_path, "wt", encoding="utf-8", newline="\n", compresslevel=6) as writer, torch.inference_mode():
                for doc_i, (source, meta, locked_row) in enumerate(zip(inputs, index, locked_rows, strict=True)):
                    if source["document_id"] != meta["document_id"] or source["document_id"] != locked_row["document_id"]:
                        raise RuntimeError(f"document order mismatch at row {doc_i}, seed={seed}")
                    a, b = int(meta["start"]), int(meta["start"] + meta["length"])
                    states = torch.from_numpy(np.array(cache[-1, a:b, :], copy=True)).to(DEVICE)
                    text, offsets = source["text"], meta["offsets_char"]
                    span_cache = {}
                    decoded, scores, keys, capped = infer.score_candidates(core, pred, model, "IA04", states, text, offsets, span_cache)
                    saved = saved_scores[f"doc_{doc_i}"]
                    if scores.shape != saved.shape or not np.array_equal(scores, saved):
                        max_diff = float(np.max(np.abs(scores - saved))) if scores.shape == saved.shape and scores.size else None
                        raise RuntimeError(f"candidate-score replay mismatch seed={seed} doc={doc_i} max_abs={max_diff}")
                    exact_candidate_arrays += 1

                    captured_logits: list[list[float]] = []
                    original_pair = model.pair
                    def pair_capture(left, right):
                        logits = original_pair(left, right)
                        captured_logits.append(logits.detach().to(device="cpu", dtype=torch.float32).tolist())
                        return logits
                    model.pair = pair_capture
                    nodes, order, mention_cluster, pair_results = pred.form_predicted_nodes(model, decoded)
                    model.pair = original_pair
                    output_mentions, entities, unresolved = pred.node_output_mentions(
                        decoded, nodes, mention_cluster, offsets, pred.c2b_map(text))
                    records, record_cap, raw_records = pred.decode_records(
                        model, states, nodes, order, text, offsets, pred.c2b_map(text), span_cache)
                    reproduced = {
                        "schema_version": "ff-kestrel-00n.semantic-output.v6",
                        "document_id": source["document_id"],
                        "document_utf8_bytes": len(text.encode("utf-8")),
                        "annotation_completeness": "complete_within_ontology",
                        "coverage_notes": [], "mentions": output_mentions,
                        "entity_clusters": entities, "unresolved_references": unresolved,
                        "semantic_records": records,
                    }
                    if not locked_prediction_equivalent(reproduced, locked_row["prediction"]):
                        raise RuntimeError(f"native full-prediction parity failure seed={seed} doc={doc_i}")
                    parity_docs += 1

                    pair_rows = []
                    for (i, j), values in pair_results.items():
                        logits = captured_logits[len(pair_rows)]
                        if int(np.argmax(np.asarray(logits, dtype=np.float32))) != int(values["class"]):
                            raise RuntimeError("captured pair logits disagree with native argmax")
                        pair_rows.append({"i": i, "j": j, "logits": logits,
                                          "probabilities": values["prob"], "predicted_class": values["class"]})
                    if len(pair_rows) != len(captured_logits):
                        raise RuntimeError("pair-logit capture count mismatch")
                    pair_count += len(pair_rows)
                    locked_mentions = locked_row["prediction"]["mentions"]
                    row = {
                        "document_id": source["document_id"],
                        "native_prediction_sha256": hashlib.sha256(json.dumps(reproduced, ensure_ascii=False, separators=(",", ":")).encode("utf-8")).hexdigest(),
                        "candidate_inventory_count": len(keys),
                        "candidate_cap_activated": bool(capped),
                        "mention_count": len(decoded),
                        "mentions": [{"mention_id": locked_mentions[i]["mention_id"],
                                      "span": locked_mentions[i]["span"],
                                      "identity_status": locked_mentions[i]["identity_status"],
                                      "cluster_id": locked_mentions[i]["entity_cluster_id"],
                                      "type": locked_mentions[i]["entity_type"],
                                      "kind": locked_mentions[i]["mention_kind"],
                                      "token_key": list(decoded[i]["token_key"])}
                                     for i in range(len(decoded))],
                        "pair_count": len(pair_rows), "pairs": pair_rows,
                    }
                    writer.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")
                    if (doc_i + 1) % 100 == 0:
                        print(json.dumps({"seed": seed, "documents": doc_i + 1,
                                          "native_parity": parity_docs, "pair_scores": pair_count}), flush=True)
            result["per_seed"][str(seed)] = {
                "locked_prediction_sha256": sha256(base / "dev-predictions.jsonl"),
                "candidate_score_sha256": sha256(candidate_path),
                "replayed_documents": len(inputs), "full_prediction_exact_documents": parity_docs,
                "candidate_score_arrays_bit_identical": exact_candidate_arrays,
                "pair_count": pair_count, "pair_output_path": str(output_path),
                "pair_output_sha256": sha256(output_path), "pair_output_bytes": output_path.stat().st_size,
                "elapsed_seconds": round(time.perf_counter() - started, 3),
            }
            saved_scores.close()
            del model
        result["status"] = "native_parity_pass_predictions_locked"
    except Exception as exc:
        result["status"] = "failed_before_label_scoring"
        result["failure"] = {"type": type(exc).__name__, "message": str(exc), "traceback": traceback.format_exc()}
        result["elapsed_seconds"] = round(time.perf_counter() - process_start, 3)
        result["process_cpu_seconds"] = round(time.process_time() - cpu_start, 3)
        (output_root / "FAILED-ATTEMPT-R01.json").write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        raise
    result["elapsed_seconds"] = round(time.perf_counter() - process_start, 3)
    result["process_cpu_seconds"] = round(time.process_time() - cpu_start, 3)
    try:
        import psutil
        result["peak_process_rss_bytes"] = int(psutil.Process(os.getpid()).memory_info().rss)
    except ImportError:
        result["peak_process_rss_bytes"] = None
    result["peak_cuda_memory_bytes"] = int(torch.cuda.max_memory_allocated()) if DEVICE.type == "cuda" else 0
    result_path = output_root / "II01-NATIVE-PAIR-SCORE-MANIFEST.json"
    result_path.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "seed_docs": {s: result["per_seed"][str(s)]["full_prediction_exact_documents"] for s in SEEDS},
                      "candidate_score_arrays_exact": {s: result["per_seed"][str(s)]["candidate_score_arrays_bit_identical"] for s in SEEDS},
                      "pair_counts": {s: result["per_seed"][str(s)]["pair_count"] for s in SEEDS},
                      "elapsed_seconds": result["elapsed_seconds"], "process_cpu_seconds": result["process_cpu_seconds"],
                      "manifest_sha256": sha256(result_path)}, sort_keys=True))


if __name__ == "__main__":
    main()
