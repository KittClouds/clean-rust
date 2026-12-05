"""IA05 read-only native parity replay on the locked 16-root/64-document subset."""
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
IA05_HEAVY = HEAVY / "runs/IA05/native-parity"
PHASE0 = REL / "phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_subset16"
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")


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


def load_runtime():
    sys.path.insert(0, str(PILOT))
    pred = load_module("predict_r13_ia05", PILOT / "predict_r13.py")
    model_module = load_module("r13_model_ia05", PILOT / "r13_model.py")
    core = load_module("train_r13_ia05", PILOT / "train_r13.py")
    core.CFG = pred.CFG
    core.DEVICE = DEVICE
    core.R13Extractor = model_module.R13Extractor
    ia03 = load_module("run_ia03_inference_ia05", PHASE / "IA03/src/run_ia03_inference.py")
    ia04 = load_module("run_ia04_inference_ia05", PHASE / "IA04/src/run_ia04_inference_v03.py")
    return pred, model_module, core, ia03, ia04


def canonical(value) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def choose_doc_ids() -> tuple[set[str], dict]:
    lock_path = PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json"
    lock = json.loads(lock_path.read_text(encoding="utf-8"))
    roots = set(lock["roots"])
    # Source metadata is used only to select the already locked continuity panel.
    source_map = read_jsonl(DATA / "source_map.jsonl")
    ids = {r["document_id"] for r in source_map if r["counterfactual_root_id"] in roots}
    if len(ids) != 64:
        raise RuntimeError(f"locked Phase 0 root set yielded {len(ids)} documents, expected 64")
    return ids, {"lock_path": str(lock_path), "lock_sha256": sha(lock_path), "roots": lock["roots"],
                 "source_map_sha256": sha(DATA / "source_map.jsonl"), "documents": 64}


def make_model(candidate: str, seed: int, runtime):
    pred, model_module, core, ia03, ia04 = runtime
    if candidate == "P2":
        model = ia03.build_model(core, "P2").to(DEVICE).eval()
        checkpoint = HEAVY / f"runs/IA03/P2-factorized/seed-{seed}/checkpoint.pt"
        loaded = torch.load(checkpoint, map_location=DEVICE, weights_only=True)
        model.load_state_dict(loaded["extractor"], strict=True)
        score = ia03.score_candidates
        checkpoint_hashes = {"p2": sha(checkpoint)}
    elif candidate == "IA04_V2":
        model = ia04.build_model(core, "IA04").to(DEVICE).eval()
        parent = HEAVY / f"runs/IA03/P2-factorized/seed-{seed}/checkpoint.pt"
        loaded_parent = torch.load(parent, map_location=DEVICE, weights_only=True)
        missing = model.load_state_dict(loaded_parent["extractor"], strict=False)
        expected_missing = {"boundary_verifier.net.0.weight", "boundary_verifier.net.0.bias",
                            "boundary_verifier.net.2.weight", "boundary_verifier.net.2.bias"}
        if set(missing.missing_keys) != expected_missing or missing.unexpected_keys:
            raise RuntimeError(f"IA04 parent state mismatch: {missing}")
        checkpoint = HEAVY / f"runs/IA04/V2/seed-{seed}/verifier.pt"
        verifier = torch.load(checkpoint, map_location=DEVICE, weights_only=True)
        model.boundary_verifier.load_state_dict(verifier["state_dict"], strict=True)
        score = ia04.score_candidates
        checkpoint_hashes = {"p2_parent": sha(parent), "verifier": sha(checkpoint)}
    else:
        raise ValueError(candidate)
    return model, score, checkpoint_hashes


def run_one(candidate: str, seed: int, selected_ids: set[str], runtime, mmap, total_tokens: int,
            inputs: list[dict], index: list[dict], locked: dict[str, dict]) -> dict:
    pred, _model_module, core, _ia03, _ia04 = runtime
    model, score_candidates, checkpoint_hashes = make_model(candidate, seed, runtime)
    by_id = {x["document_id"]: (x, meta) for x, meta in zip(inputs, index, strict=True)}
    output_path = IA05_HEAVY / candidate / f"seed-{seed}" / "replayed-predictions.jsonl"
    output_path.parent.mkdir(parents=True, exist_ok=True)
    ids_in_lock_order = [r["document_id"] for r in read_jsonl(
        HEAVY / (f"runs/IA03/inference/dev/P2/seed-{seed}/dev-predictions.jsonl" if candidate == "P2"
                 else f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/dev-predictions.jsonl"))
        if r["document_id"] in selected_ids]
    if set(ids_in_lock_order) != selected_ids or len(ids_in_lock_order) != 64:
        raise RuntimeError("selected subset and locked prediction IDs do not align")
    errors = []
    timings = []
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    if DEVICE.type == "cuda":
        torch.cuda.reset_peak_memory_stats()
    started = time.perf_counter()
    with output_path.open("w", encoding="utf-8", newline="\n") as out, torch.inference_mode():
        for doc_id in ids_in_lock_order:
            x, meta = by_id[doc_id]
            packet_start = time.perf_counter()
            a = meta["start"]
            b = a + meta["length"]
            states = torch.from_numpy(np.array(mmap[-1, a:b, :], copy=True)).to(DEVICE)
            text = x["text"]
            offsets = meta["offsets_char"]
            span_cache = {}
            decoded, _scores, _keys, entity_cap = score_candidates(core, pred, model, "P2" if candidate == "P2" else "IA04",
                                                                    states, text, offsets, span_cache)
            nodes, order, mention_cluster, _pair = pred.form_predicted_nodes(model, decoded)
            output_mentions, entities, unresolved = pred.node_output_mentions(decoded, nodes, mention_cluster,
                                                                                offsets, pred.c2b_map(text))
            records, record_cap, raw_records = pred.decode_records(model, states, nodes, order, text, offsets,
                                                                   pred.c2b_map(text), span_cache)
            prediction = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": doc_id,
                          "document_utf8_bytes": len(text.encode("utf-8")),
                          "annotation_completeness": "complete_within_ontology", "coverage_notes": [],
                          "mentions": output_mentions, "entity_clusters": entities,
                          "unresolved_references": unresolved, "semantic_records": records}
            row = {"document_id": doc_id, "prediction": prediction,
                   "diagnostics": {"candidate_entity_cap_activated": entity_cap,
                                   "candidate_record_cap_dropped": record_cap,
                                   "uncapped_positive_record_candidates": raw_records,
                                   "predicted_mentions": len(decoded), "predicted_clusters": len(entities)}}
            out.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")
            expected = locked[doc_id]
            if canonical(row) != canonical(expected):
                errors.append({"document_id": doc_id, "expected_prediction_sha256": hashlib.sha256(canonical(expected).encode()).hexdigest(),
                               "replayed_prediction_sha256": hashlib.sha256(canonical(row).encode()).hexdigest()})
            if DEVICE.type == "cuda":
                torch.cuda.synchronize()
            timings.append((time.perf_counter() - packet_start) * 1000.0)
    elapsed = time.perf_counter() - started
    return {"candidate": candidate, "seed": seed, "documents": 64, "exact_row_parity": 64 - len(errors),
            "mismatch_count": len(errors), "mismatches": errors, "encoder_forward_passes": 0,
            "cached_feature_packets_read": 64, "parameter_updates": 0,
            "checkpoint_hashes": checkpoint_hashes, "locked_prediction_sha256": sha(
                HEAVY / (f"runs/IA03/inference/dev/P2/seed-{seed}/dev-predictions.jsonl" if candidate == "P2"
                         else f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/dev-predictions.jsonl")),
            "replay_prediction_sha256": sha(output_path), "output_path": str(output_path),
            "elapsed_seconds": round(elapsed, 3),
            "latency_ms_median": float(np.quantile(np.asarray(timings), .5)),
            "latency_ms_p95": float(np.quantile(np.asarray(timings), .95)),
            "peak_cuda_memory_bytes": int(torch.cuda.max_memory_allocated()) if DEVICE.type == "cuda" else 0}


def main() -> None:
    if IA05_HEAVY.exists() and any(IA05_HEAVY.iterdir()):
        raise SystemExit(f"refusing to overwrite IA05 parity artifacts: {IA05_HEAVY}")
    IA05_HEAVY.mkdir(parents=True, exist_ok=True)
    runtime = load_runtime()
    selected_ids, subset = choose_doc_ids()
    inputs = read_jsonl(DATA / "input.jsonl")
    index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    train_index = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    total_tokens = sum(r["length"] for r in train_index) + sum(r["length"] for r in index)
    cache_path = FEATURES / "features.f32.npy"
    mmap = np.load(cache_path, mmap_mode="r")
    if mmap.shape != (25, total_tokens, 768):
        raise RuntimeError(f"unexpected cached feature shape: {mmap.shape}")
    results = []
    for candidate in ("P2", "IA04_V2"):
        for seed in (101, 202, 303):
            lock_path = HEAVY / (f"runs/IA03/inference/dev/P2/seed-{seed}/dev-predictions.jsonl" if candidate == "P2"
                                 else f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/dev-predictions.jsonl")
            lock_rows = read_jsonl(lock_path)
            locked = {r["document_id"]: r for r in lock_rows if r["document_id"] in selected_ids}
            results.append(run_one(candidate, seed, selected_ids, runtime, mmap, total_tokens, inputs, index, locked))
    receipt = {"schema": "kestrel.ia05.native-parity-receipt.v1", "contract_sha256": sha(PHASE / "IA05/IA05-EXECUTION-CONTRACT-V01.json"),
               "status": "completed", "population": subset, "input_sha256": sha(DATA / "input.jsonl"),
               "feature_cache_sha256": sha(cache_path), "feature_cache_index_sha256": sha(FEATURES / "dev-index.json"),
               "device": str(DEVICE), "precision": "FP32; TF32 disabled; deterministic algorithms enabled",
               "runs": results, "all_six_runs_exact": all(r["exact_row_parity"] == 64 for r in results)}
    receipt_path = IA05_HEAVY / "IA05-NATIVE-PARITY-RECEIPT.json"
    receipt_path.write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"receipt": str(receipt_path), "all_six_runs_exact": receipt["all_six_runs_exact"],
                      "results": [{k: r[k] for k in ("candidate", "seed", "exact_row_parity", "mismatch_count", "elapsed_seconds")}
                                  for r in results]}, sort_keys=True))
    if not receipt["all_six_runs_exact"]:
        raise SystemExit(2)


if __name__ == "__main__":
    main()
