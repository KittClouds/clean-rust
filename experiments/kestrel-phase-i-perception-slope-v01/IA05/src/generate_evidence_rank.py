"""Score evidence candidates under an explicit D4E gold-anchor diagnostic."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import sys
import time
from collections import defaultdict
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
OUT = HEAVY / "runs/IA05/oracle/EVIDENCE-RANK"
CONTRACT = PHASE / "IA05/IA05-EXECUTION-CONTRACT-V01.json"
LOCK = PHASE / "IA05/IA05-EVIDENCE-RANK-LOCK-V01.json"
GENERATOR = PHASE / "IA05/src/generate_d1_d3.py"
D4_MANIFEST = HEAVY / "runs/IA05/oracle/D4-D6/IA05-D4-D6-PREDICTION-MANIFEST.json"
D3U_MANIFEST = HEAVY / "runs/IA05/oracle/D1-D3/IA05-ORACLE-PREDICTION-MANIFEST.json"
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")
SEED = 101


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
        raise RuntimeError(f"could not load module {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


@torch.inference_mode()
def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite evidence-rank outputs: {OUT}")
    lock = json.loads(LOCK.read_text(encoding="utf-8"))
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if lock["status"] != "FROZEN_BEFORE_EVIDENCE_RANK_PROBE":
        raise RuntimeError("evidence-rank lock is not frozen")
    if contract["status"] != "FROZEN_BEFORE_IA05_ORACLE_SCORING":
        raise RuntimeError("IA05 contract is not frozen")
    d4 = json.loads(D4_MANIFEST.read_text(encoding="utf-8"))
    d3u = json.loads(D3U_MANIFEST.read_text(encoding="utf-8"))
    if d4["status"] != "predictions_committed_before_scoring":
        raise RuntimeError("D4-D6 parent predictions are not committed")
    d3u_rec = d3u["systems"][str(SEED)]["rungs"]["D3U_gold_unresolved_candidates"]
    d3u_path = Path(d3u_rec["path"])
    if sha(d3u_path) != d3u_rec["sha256"]:
        raise RuntimeError("D3U parent hash mismatch")

    gen = load_module("ia05_evidence_rank_helpers", GENERATOR)
    pred, core, runner = gen.runtime_modules()
    model, checkpoint = gen.load_model(SEED, core, runner)
    inputs = read_jsonl(DATA / "input.jsonl")
    targets = read_jsonl(DATA / "targets.jsonl")
    source = read_jsonl(DATA / "source_map.jsonl")
    source_by_doc = {r["document_id"]: r for r in source}
    roots = set(json.loads((PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json").read_text(encoding="utf-8"))["roots"])
    selected = {r["document_id"] for r in source if r["counterfactual_root_id"] in roots}
    if len(selected) != 64:
        raise RuntimeError("continuity subset is not 64 documents")
    input_by_doc = {r["document_id"]: r for r in inputs if r["document_id"] in selected}
    target_by_doc = {r["document_id"]: r for r in targets if r["document_id"] in selected}
    index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    train_index = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    index_by_doc = {r["document_id"]: r for r in index if r["document_id"] in selected}
    total = sum(r["length"] for r in train_index) + sum(r["length"] for r in index)
    mmap = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    if mmap.shape != (25, total, 768):
        raise RuntimeError("feature cache shape mismatch")
    if not (len(input_by_doc) == len(target_by_doc) == len(index_by_doc) == 64):
        raise RuntimeError("continuity subset input/target/feature join mismatch")

    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    if DEVICE.type == "cuda":
        torch.cuda.reset_peak_memory_stats()
    OUT.mkdir(parents=True, exist_ok=True)
    output_path = OUT / "IA05-EVIDENCE-CANDIDATE-SCORES.jsonl"
    counters = {"documents": 0, "gold_records": 0, "resolved_anchorable_records": 0,
                "unmapped_unresolved_records": 0, "slot_overflow_records": 0,
                "records_without_gold_evidence": 0, "candidate_rows": 0}
    started = time.perf_counter()
    with output_path.open("w", encoding="utf-8", newline="\n") as out:
        for doc_id in sorted(selected):
            x, raw, meta = input_by_doc[doc_id], target_by_doc[doc_id], index_by_doc[doc_id]
            ann = {k: raw[k] for k in ("document_id", "mentions", "entity_clusters", "unresolved_references")}
            start = meta["start"]
            states = torch.from_numpy(np.array(mmap[-1, start:start + meta["length"], :], copy=True)).to(DEVICE)
            text, offsets = x["text"], meta["offsets_char"]
            mentions, _ = gen.make_mentions(model, pred, core, states, text, offsets, ann, "D3U_gold_unresolved_candidates")
            nodes, node_order, _, _ = gen.make_d3_nodes(model, mentions, ann, use_gold_candidates=True)
            node_pos = {n: i for i, n in enumerate(node_order)}
            grouped: dict[tuple[tuple[str, ...], int], list[tuple[int, dict]]] = defaultdict(list)
            counters["gold_records"] += len(raw["semantic_records"])
            for gi, record in enumerate(raw["semantic_records"]):
                participants = record.get("participants", [])
                if not participants or any(p.get("resolution_status") != "resolved" or p.get("entity_cluster_id") is None
                                           for p in participants):
                    counters["unmapped_unresolved_records"] += 1
                    continue
                ids = [f"c:{p['entity_cluster_id']}" for p in participants]
                if any(n not in nodes for n in ids) or len(set(ids)) != len(ids):
                    counters["unmapped_unresolved_records"] += 1
                    continue
                if record["predicate"] not in core.PREDICATES:
                    counters["unmapped_unresolved_records"] += 1
                    continue
                key = tuple(sorted(ids, key=lambda n: (node_pos[n], n)))
                pid = core.PREDICATES.index(record["predicate"])
                ev = [s for alt in record.get("evidence_alternatives", []) for s in alt]
                if not ev:
                    counters["records_without_gold_evidence"] += 1
                    continue
                slot_order = min(s["start_byte"] for s in ev)
                grouped[(key, pid)].append((slot_order, (gi, record)))

            span_cache: dict[tuple[int, int], torch.Tensor] = {}
            evidence_keys = pred.evidence_keys(offsets, text, core.CFG["model"]["evidence_candidate_span_max_width_tokens"])
            byte_map = pred.c2b_map(text)
            doc_rows = []
            for (key, pid), group in sorted(grouped.items(), key=lambda kv: (kv[0][0], kv[0][1])):
                group.sort(key=lambda v: (v[0], v[1][0]))
                tuple_hidden = model.tuple_hidden(states, [nodes[n]["z"] for n in key])
                for slot, (_slot_order, (gold_index, record)) in enumerate(group):
                    if slot >= 2:
                        counters["slot_overflow_records"] += 1
                        continue
                    condition = model.condition(tuple_hidden, pid, slot)
                    predicted_count = int(model.evidence_count(condition).argmax().item()) + 1
                    scored = []
                    for offset in range(0, len(evidence_keys), 512):
                        chunk = evidence_keys[offset:offset + 512]
                        feat_rows = []
                        for si, ej, trim in chunk:
                            key_span = (si, ej)
                            if key_span not in span_cache:
                                span_cache[key_span] = model.span(states, *key_span)
                            z = span_cache[key_span]
                            feat_rows.append(torch.cat((condition, z, z.new_tensor([float(trim)]))))
                        logits = model.evidence_score(torch.stack(feat_rows)).squeeze(-1).detach().cpu().tolist()
                        scored.extend((float(value), si, ej, trim) for value, (si, ej, trim) in zip(logits, chunk, strict=True))
                    scored.sort(key=lambda r: (-r[0], r[1], r[2], r[3]))
                    best_by_signature = {}
                    for rank, (value, si, ej, trim) in enumerate(scored, start=1):
                        span = pred.output_span(text, offsets, byte_map, (si, ej), trim_left=trim, mention=False)
                        sig = (span["start_byte"], span["end_byte"], span["text"])
                        if sig not in best_by_signature:
                            best_by_signature[sig] = {"rank": rank, "score": value, "start_byte": sig[0],
                                                      "end_byte": sig[1], "text": sig[2], "start_token": si,
                                                      "end_token": ej, "trim_left": trim}
                    distinct = sorted(best_by_signature.values(), key=lambda r: (r["rank"], r["start_byte"], r["end_byte"]))
                    doc_rows.append({"document_id": doc_id, "family": source_by_doc[doc_id]["family_id"],
                                     "root": source_by_doc[doc_id]["counterfactual_root_id"],
                                     "gold_record_index": gold_index, "anchor_node_ids": list(key),
                                     "predicate": record["predicate"], "record_slot": slot,
                                     "predicted_evidence_count": predicted_count,
                                     "candidate_inventory_size_raw": len(evidence_keys),
                                     "candidate_inventory_size_distinct": len(distinct),
                                     "ranked_candidates": distinct})
                    counters["resolved_anchorable_records"] += 1
                    counters["candidate_rows"] += len(distinct)
            out.write(json.dumps({"document_id": doc_id, "records": doc_rows}, ensure_ascii=False,
                                 separators=(",", ":")) + "\n")
            counters["documents"] += 1

    manifest = {"schema": "kestrel.ia05.evidence-candidate-manifest.v1",
                "status": "candidate_scores_committed_before_evidence_scoring", "lock_sha256": sha(LOCK),
                "contract_sha256": sha(CONTRACT), "d4_d6_manifest_sha256": sha(D4_MANIFEST),
                "d3u_manifest_sha256": sha(D3U_MANIFEST), "p2_checkpoint_sha256": sha(checkpoint),
                "feature_cache_sha256": sha(FEATURES / "features.f32.npy"),
                "input_sha256": sha(DATA / "input.jsonl"), "target_sha256": sha(DATA / "targets.jsonl"),
                "target_fields_used_for_anchor_only": ["semantic_records.participants", "semantic_records.predicate",
                                                         "semantic_records.evidence_alternatives start_byte for slot order"],
                "gold_evidence_coordinates_used_for_candidate_scoring": False,
                "encoder_forwards": 0, "optimizer_updates": 0, "seed": SEED, "population": {"documents": 64, "roots": 16},
                "candidate_score_file": {"path": str(output_path), "sha256": sha(output_path),
                                          "bytes": output_path.stat().st_size},
                "counters": counters, "elapsed_seconds": round(time.perf_counter() - started, 3),
                "peak_cuda_memory_bytes": int(torch.cuda.max_memory_allocated()) if DEVICE.type == "cuda" else 0}
    manifest_path = OUT / "IA05-EVIDENCE-CANDIDATE-MANIFEST.json"
    manifest_path.write_text(json.dumps(manifest, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"manifest": str(manifest_path), "sha256": sha(manifest_path),
                      "counters": counters, "elapsed_seconds": manifest["elapsed_seconds"]}, sort_keys=True))


if __name__ == "__main__":
    main()
