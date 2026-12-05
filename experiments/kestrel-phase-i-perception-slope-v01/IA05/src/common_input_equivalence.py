"""Compare P2 and IA04 downstream computation under identical gold upstream inputs."""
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
PHASE0 = REL / "phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_subset16"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
OUT = HEAVY / "runs/IA05/oracle/COMMON-INPUT"
SEED = 101
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load source module: {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def digest_tensor(value: torch.Tensor) -> tuple[list[int], str, str]:
    value = value.detach().contiguous().cpu()
    raw = value.view(torch.uint8).numpy().tobytes()
    return list(value.shape), str(value.dtype), hashlib.sha256(raw).hexdigest()


def tensor_hash(value: torch.Tensor) -> str:
    return digest_tensor(value)[2]


def recursive_output_digest(value) -> list:
    if isinstance(value, torch.Tensor):
        shape, dtype, digest = digest_tensor(value)
        return ["tensor", shape, dtype, digest]
    if isinstance(value, (tuple, list)):
        return [type(value).__name__, [recursive_output_digest(x) for x in value]]
    if isinstance(value, dict):
        return ["dict", [[str(k), recursive_output_digest(v)] for k, v in sorted(value.items())]]
    return [type(value).__name__, repr(value)]


def load_models():
    sys.path.insert(0, str(PILOT))
    pred = load_module("predict_r13_ia05_common", PILOT / "predict_r13.py")
    model_module = load_module("r13_model_ia05_common", PILOT / "r13_model.py")
    core = load_module("train_r13_ia05_common", PILOT / "train_r13.py")
    core.CFG = pred.CFG
    core.DEVICE = DEVICE
    core.R13Extractor = model_module.R13Extractor
    runner2 = load_module("run_ia03_inference_ia05_common", PHASE / "IA03/src/run_ia03_inference.py")
    ia04 = load_module("run_ia04_inference_ia05_common", PHASE / "IA04/src/run_ia04_inference_v03.py")
    gen = load_module("generate_d1_d3_ia05_common", PHASE / "IA05/src/generate_d1_d3.py")
    p2 = runner2.build_model(core, "P2").to(DEVICE).eval()
    p2_path = HEAVY / f"runs/IA03/P2-factorized/seed-{SEED}/checkpoint.pt"
    p2_loaded = torch.load(p2_path, map_location=DEVICE, weights_only=True)
    p2.load_state_dict(p2_loaded["extractor"], strict=True)
    ia = ia04.build_model(core, "IA04").to(DEVICE).eval()
    parent = ia.load_state_dict(p2_loaded["extractor"], strict=False)
    expected_missing = {"boundary_verifier.net.0.weight", "boundary_verifier.net.0.bias",
                        "boundary_verifier.net.2.weight", "boundary_verifier.net.2.bias"}
    if set(parent.missing_keys) != expected_missing or parent.unexpected_keys:
        raise RuntimeError("IA04 parent state did not load at the expected seam")
    verifier_path = HEAVY / f"runs/IA04/V2/seed-{SEED}/verifier.pt"
    verifier_loaded = torch.load(verifier_path, map_location=DEVICE, weights_only=True)
    ia.load_state_dict({"boundary_verifier." + k: v for k, v in verifier_loaded["state_dict"].items()}, strict=False)
    # Load the exact checkpoint keys explicitly after validating the V2 contract.
    ia.boundary_verifier.load_state_dict(verifier_loaded["state_dict"], strict=True)
    ia.eval()
    shared = set(p2.state_dict()) & set(ia.state_dict())
    mismatch = [k for k in sorted(shared) if not torch.equal(p2.state_dict()[k], ia.state_dict()[k])]
    if mismatch:
        raise RuntimeError(f"P2 and IA04 shared checkpoint tensors differ: {mismatch[:5]}")
    return pred, core, gen, p2, ia, p2_path, verifier_path


def attach_trace(model):
    names = ("span_proj", "mention_kind", "identity", "coref", "doc_proj", "tuple_proj", "predicate",
             "record_count", "record_condition", "role", "record_kind", "directionality", "polarity",
             "modality", "temporal_state", "temporal_scope", "source_kind", "attribution_resolution",
             "pointer_query", "evidence_count", "evidence_score")
    trace: list[tuple[str, list]] = []
    handles = []
    for name in names:
        module = getattr(model, name, None)
        if isinstance(module, torch.nn.Module):
            handles.append(module.register_forward_hook(
                lambda _module, _args, output, module_name=name:
                    trace.append((module_name, recursive_output_digest(output)))))
    return trace, handles


def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite common-input output: {OUT}")
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    pred, core, gen, p2, ia, p2_path, verifier_path = load_models()
    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    train_index = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    total = sum(x["length"] for x in train_index) + sum(x["length"] for x in index)
    mmap = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    if mmap.shape != (25, total, 768):
        raise RuntimeError("frozen feature cache shape mismatch")
    lock = json.loads((PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json").read_text(encoding="utf-8"))
    selected_roots = set(lock["roots"])
    source = rows(DATA / "source_map.jsonl")
    source_by_doc = {r["document_id"]: r for r in source}
    selected_ids = {r["document_id"] for r in source if r["counterfactual_root_id"] in selected_roots}
    if len(selected_ids) != 64:
        raise RuntimeError("locked continuity subset is not 64 documents")
    if not (len(inputs) == len(targets) == len(index) == len(source) == 640):
        raise RuntimeError("DEV input, target, index, and source-map counts differ")
    input_by_doc = {r["document_id"]: r for r in inputs}
    target_by_doc = {r["document_id"]: r for r in targets}
    index_by_doc = {r["document_id"]: r for r in index}
    elapsed_start = time.perf_counter()
    doc_rows = []
    max_cuda = 0
    with torch.inference_mode():
        for doc_id in sorted(selected_ids):
            x = input_by_doc[doc_id]
            raw_target = target_by_doc[doc_id]
            # Explicitly do not carry or inspect target semantic records.
            ann = {k: raw_target[k] for k in ("document_id", "mentions", "entity_clusters", "unresolved_references")}
            meta = index_by_doc[doc_id]
            start = int(meta["start"])
            end = start + int(meta["length"])
            states = torch.from_numpy(np.array(mmap[-1, start:end, :], copy=True)).to(DEVICE)
            text, offsets = x["text"], meta["offsets_char"]
            p2_mentions, _ = gen.make_mentions(p2, pred, core, states, text, offsets, ann,
                                               "D3U_gold_unresolved_candidates")
            ia_mentions, _ = gen.make_mentions(ia, pred, core, states, text, offsets, ann,
                                               "D3U_gold_unresolved_candidates")
            mention_equal = len(p2_mentions) == len(ia_mentions)
            if mention_equal:
                for left, right in zip(p2_mentions, ia_mentions, strict=True):
                    if (left["span"] != right["span"] or left["type"] != right["type"]
                            or left["kind"] != right["kind"] or left["identity"] != right["identity"]
                            or left["token_key"] != right["token_key"] or not torch.equal(left["z"], right["z"])):
                        mention_equal = False
                        break
            p2_nodes, p2_order, _mc, _unres = gen.make_d3_nodes(p2, p2_mentions, ann, True)
            ia_nodes, ia_order, _mc2, _unres2 = gen.make_d3_nodes(ia, ia_mentions, ann, True)
            node_equal = p2_order == ia_order and p2_nodes.keys() == ia_nodes.keys()
            if node_equal:
                for nid in p2_order:
                    a, b = p2_nodes[nid], ia_nodes[nid]
                    if (a["kind"] != b["kind"] or a["cluster_id"] != b["cluster_id"]
                            or a["entity_type"] != b["entity_type"] or a["candidate_cluster_ids"] != b["candidate_cluster_ids"]
                            or a["first"] != b["first"] or not torch.equal(a["z"], b["z"])):
                        node_equal = False
                        break
            p2_trace, p2_hooks = attach_trace(p2)
            ia_trace, ia_hooks = attach_trace(ia)
            span_cache_p2, span_cache_ia = {}, {}
            p2_records, p2_dropped, p2_uncapped = pred.decode_records(
                p2, states, p2_nodes, p2_order, text, offsets, pred.c2b_map(text), span_cache_p2)
            ia_records, ia_dropped, ia_uncapped = pred.decode_records(
                ia, states, ia_nodes, ia_order, text, offsets, pred.c2b_map(text), span_cache_ia)
            for handle in p2_hooks + ia_hooks:
                handle.remove()
            traces_equal = p2_trace == ia_trace
            records_equal = json.dumps(p2_records, sort_keys=True, separators=(",", ":")) == json.dumps(
                ia_records, sort_keys=True, separators=(",", ":"))
            if DEVICE.type == "cuda":
                torch.cuda.synchronize()
                max_cuda = max(max_cuda, int(torch.cuda.max_memory_allocated()))
            doc_rows.append({"document_id": doc_id, "root": source_by_doc[doc_id]["counterfactual_root_id"],
                "family": source_by_doc[doc_id]["family_id"], "gold_mentions": len(ann["mentions"]),
                "gold_resolved_entities": len(ann["entity_clusters"]), "unresolved_mentions": len(ann["unresolved_references"]),
                "mention_representation_exact": mention_equal, "node_representation_exact": node_equal,
                "downstream_module_trace_exact": traces_equal, "semantic_records_exact": records_equal,
                "P2_record_candidates_uncapped": p2_uncapped, "IA04_record_candidates_uncapped": ia_uncapped,
                "P2_record_cap_dropped": p2_dropped, "IA04_record_cap_dropped": ia_dropped,
                "trace_calls": len(p2_trace), "trace_digest_sha256": hashlib.sha256(
                    json.dumps(p2_trace, separators=(",", ":")).encode()).hexdigest()} )
    result = {"schema": "kestrel.ia05.common-input-downstream-equivalence.v1", "development_only": True,
        "status": "complete", "population": {"documents": len(doc_rows), "roots": len(selected_roots), "seed": SEED,
        "continuity_panel": True, "input_targets_semantic_records_used": False},
        "contract_sha256": sha(PHASE / "IA05/IA05-EXECUTION-CONTRACT-V01.json"),
        "source_hashes": {"P2_checkpoint": sha(p2_path), "IA04_verifier_checkpoint": sha(verifier_path),
            "feature_cache": sha(FEATURES / "features.f32.npy"), "input": sha(DATA / "input.jsonl"),
            "dev_index": sha(FEATURES / "dev-index.json"), "source_map": sha(DATA / "source_map.jsonl"),
            "IA03_model_source": sha(PILOT / "r13_model.py"), "IA03_decoder_source": sha(PILOT / "predict_r13.py"),
            "IA04_inference_source": sha(PHASE / "IA04/src/run_ia04_inference_v03.py")},
        "shared_state": {"shared_tensor_count": len(set(p2.state_dict()) & set(ia.state_dict())), "mismatched_shared_tensors": 0,
            "nonshared_parameters": ["IA04 boundary_verifier only; excluded from common downstream decoder"],
            "interpretation": "P2 and IA04 V2 have an identical matched P2 parent; the only added module is the mention boundary verifier."},
        "comparisons": {field: sum(bool(r[field]) for r in doc_rows) for field in
            ("mention_representation_exact", "node_representation_exact", "downstream_module_trace_exact", "semantic_records_exact")},
        "downstream_module_trace": "Per-call ordered hash and shape traces for doc/tuple projection, predicate, count, condition, role, field, attribution, pointer, and evidence modules.",
        "runtime": {"device": str(DEVICE), "encoder_forward_passes": 0, "optimizer_updates": 0,
            "elapsed_seconds": round(time.perf_counter()-elapsed_start, 3), "peak_cuda_memory_bytes": max_cuda},
        "documents": doc_rows}
    OUT.mkdir(parents=True, exist_ok=True)
    output = OUT / "IA05-COMMON-INPUT-EQUIVALENCE.json"
    output.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(output), "sha256": sha(output), "comparisons": result["comparisons"],
                      "runtime": result["runtime"]}, sort_keys=True))


if __name__ == "__main__":
    main()
