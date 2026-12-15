"""Run frozen, record-conditioned member-mention views on the locked Phase 0 subset."""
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
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
FEATURES = PILOT / "features/pretrained"
PHASE0 = REL / "phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_subset16"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
OUT = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\role_views\attempt-001")
PARENT_D3 = HEAVY / "runs/IA05/oracle/D1-D3"
CONTRACT = II02 / "II02-RECORD-CONDITIONED-VIEWS-CONTRACT-V01.json"
SEEDS = (101, 202, 303)
STRATEGIES = ("mean_baseline", "first_member", "hash_member", "max_role_confidence")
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


def runtime_modules():
    ia05src = PHASE / "IA05/src"
    sys.path.insert(0, str(REL / "pilot"))
    gen = load_module("ia05_generate_d1_d3_ii02_views", ia05src / "generate_d1_d3.py")
    pred, core, runner = gen.runtime_modules()
    return gen, pred, core, runner


def load_model(seed: int, core, runner):
    model = runner.build_model(core, "P2").to(DEVICE).eval()
    checkpoint = HEAVY / f"runs/IA03/P2-factorized/seed-{seed}/checkpoint.pt"
    state = torch.load(checkpoint, map_location=DEVICE, weights_only=True)
    model.load_state_dict(state["extractor"], strict=True)
    return model, checkpoint


def member_rows(nodes: dict, mentions: list[dict], annotations: list[dict]) -> dict[int, list[tuple[str, torch.Tensor, int, int]]]:
    """Index member vectors by the exact mean-node tensor passed to role_logits."""
    out = {}
    for node in nodes.values():
        entries = []
        for index in node["mention_indices"]:
            source = annotations[index]
            mention = mentions[index]
            entries.append((source["mention_id"], mention["z"],
                            int(source["span"]["start_byte"]), int(source["span"]["end_byte"])))
        entries.sort(key=lambda item: (item[2], item[3], item[0]))
        out[id(node["z"])] = entries
    return out


def stable_member_index(document_id: str, node_id: str, slot: int, count: int) -> int:
    raw = f"{document_id}\0{node_id}\0{slot}".encode("utf-8")
    return int.from_bytes(hashlib.sha256(raw).digest()[:8], "big") % count


def install_role_view(model, strategy: str, document_id: str, nodes: dict,
                      mentions: list[dict], annotations: list[dict], trace: list[dict]):
    original = model.role_logits
    by_tensor = member_rows(nodes, mentions, annotations)
    node_id_by_tensor = {id(node["z"]): node_id for node_id, node in nodes.items()}

    def role_view(condition: torch.Tensor, node: torch.Tensor, slot: int) -> torch.Tensor:
        members = by_tensor.get(id(node))
        if not members:
            logits = original(condition, node, slot)
            trace.append({"document_id": document_id, "node_id": node_id_by_tensor.get(id(node)),
                          "slot": int(slot), "strategy": strategy, "selected_member": None,
                          "role_logits": logits.detach().float().cpu().tolist()})
            return logits
        member_logits = [(entry, original(condition, entry[1], slot)) for entry in members]
        if strategy == "mean_baseline":
            selected = None
            logits = original(condition, node, slot)
        elif strategy == "first_member":
            selected, logits = member_logits[0]
        elif strategy == "hash_member":
            selected, logits = member_logits[stable_member_index(document_id, node_id_by_tensor[id(node)], slot, len(members))]
        elif strategy == "max_role_confidence":
            # Label-blind: choose the member with the largest maximum role softmax.
            # Python max preserves the first (offset/id sorted) member on ties.
            selected, logits = max(member_logits,
                key=lambda pair: float(torch.softmax(pair[1].float(), dim=-1).max().detach().cpu()))
        else:
            raise ValueError(f"unknown strategy: {strategy}")
        confidences = [float(torch.softmax(score.float(), dim=-1).max().detach().cpu())
                       for _entry, score in member_logits]
        trace.append({"document_id": document_id, "node_id": node_id_by_tensor[id(node)],
                      "slot": int(slot), "strategy": strategy,
                      "selected_member": selected[0] if selected else "MEAN_CLUSTER",
                      "member_ids": [entry[0] for entry in members],
                      "member_max_role_confidence": confidences,
                      "role_logits": logits.detach().float().cpu().tolist()})
        return logits

    model.role_logits = role_view


def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite role-view outputs: {OUT}")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract.get("status") != "FROZEN_BEFORE_ROLE_VIEW_INFERENCE":
        raise RuntimeError("role-view contract is not frozen")
    expected = contract["hashes"]
    locked_paths = {
        "inputs": DATA / "input.jsonl",
        "source_map": DATA / "source_map.jsonl", "feature_cache": FEATURES / "features.f32.npy",
        "dev_index": FEATURES / "dev-index.json",
        "phase0_lock": PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json",
        "d3_manifest": PARENT_D3 / "IA05-ORACLE-PREDICTION-MANIFEST.json",
    }
    for name, path in locked_paths.items():
        if sha(path) != expected[name]:
            raise RuntimeError(f"locked {name} hash mismatch")
    code_paths = {"runner": Path(__file__),
        "d3_builder": PHASE / "IA05/src/generate_d1_d3.py",
        "predictor": REL / "pilot/predict_r13.py", "model": REL / "pilot/r13_model.py"}
    for name, path in code_paths.items():
        if sha(path) != contract["code_hashes"][name]:
            raise RuntimeError(f"locked code changed: {name}")
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")

    inputs = rows(DATA / "input.jsonl")
    source = rows(DATA / "source_map.jsonl")
    index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    phase0 = json.loads((PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json").read_text(encoding="utf-8"))
    selected_roots = set(phase0["roots"])
    source_by_doc = {row["document_id"]: row for row in source}
    chosen_ids = [row["document_id"] for row in inputs
                  if source_by_doc[row["document_id"]]["counterfactual_root_id"] in selected_roots]
    if len(chosen_ids) != 64 or len(selected_roots) != 16:
        raise RuntimeError("locked Phase 0 subset did not resolve to 64 docs / 16 roots")
    input_by_doc = {row["document_id"]: row for row in inputs}
    index_by_doc = {row["document_id"]: row for row in index}
    cache = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    if cache.shape[0] != 25 or cache.shape[2] != 768:
        raise RuntimeError(f"feature cache shape mismatch: {cache.shape}")
    d3_manifest = json.loads((PARENT_D3 / "IA05-ORACLE-PREDICTION-MANIFEST.json").read_text(encoding="utf-8"))
    if d3_manifest.get("encoder_forward_passes") != 0 or d3_manifest.get("semantic_records_read_as_model_input") is not False:
        raise RuntimeError("parent D3 provenance violates the intended feature-only boundary")
    parent_d3 = {}
    for seed in SEEDS:
        path = PARENT_D3 / f"D3_gold_resolved_partition/seed-{seed}/predictions.jsonl"
        if (sha(path) != d3_manifest["systems"][str(seed)]["rungs"]["D3_gold_resolved_partition"]["sha256"] or
                sha(path) != expected[f"d3_predictions_seed_{seed}"]):
            raise RuntimeError(f"D3 parent prediction hash mismatch for seed {seed}")
        parent_d3[seed] = {row["document_id"]: row for row in rows(path)}

    gen, pred, core, runner = runtime_modules()
    OUT.mkdir(parents=True, exist_ok=False)
    manifest = {"schema": "kestrel.ii02.record-conditioned-view-predictions.v1",
        "status": "predictions_committed_before_semantic_scoring", "development_only": True,
        "contract_sha256": sha(CONTRACT), "runner_sha256": sha(Path(__file__)),
        "source_map_sha256": sha(DATA / "source_map.jsonl"), "feature_cache_sha256": sha(FEATURES / "features.f32.npy"),
        "encoder_forward_passes": 0, "optimizer_updates": 0, "semantic_record_targets_read_as_input": False,
        "gold_upstream_inputs": ["previously committed D3 mention spans, entity types and resolved partition"],
        "population": {"documents": 64, "roots": 16, "root_ids": sorted(selected_roots),
                       "document_ids": chosen_ids, "seeds": list(SEEDS)}, "files": {}}
    for seed in SEEDS:
        model, checkpoint = load_model(seed, core, runner)
        if (sha(checkpoint) != d3_manifest["systems"][str(seed)]["p2_checkpoint_sha256"] or
                sha(checkpoint) != expected[f"p2_checkpoint_seed_{seed}"]):
            raise RuntimeError(f"P2 checkpoint mismatch for seed {seed}")
        per_strategy = {s: [] for s in STRATEGIES}
        traces = {s: [] for s in STRATEGIES}
        elapsed = {s: 0.0 for s in STRATEGIES}
        with torch.inference_mode():
            for document_id in chosen_ids:
                x = input_by_doc[document_id]
                # Reuse the previously committed D3 prediction as the approved gold-upstream
                # packet. It is hash-locked; no semantic-record target file is opened here.
                full_packet = parent_d3[seed][document_id]["prediction"]
                ann = {key: full_packet[key] for key in
                       ("document_id", "mentions", "entity_clusters", "unresolved_references")}
                meta = index_by_doc[document_id]
                begin = int(meta["start"])
                end = begin + int(meta["length"])
                states = torch.from_numpy(np.array(cache[-1, begin:end, :], copy=True)).to(DEVICE)
                text, offsets = x["text"], meta["offsets_char"]
                for strategy in STRATEGIES:
                    trace = traces[strategy]
                    started = time.perf_counter()
                    mentions, _ = gen.make_mentions(model, pred, core, states, text, offsets, ann,
                                                     "D3_gold_resolved_partition")
                    nodes, order, mention_cluster, _ = gen.make_d3_nodes(model, mentions, ann, False)
                    install_role_view(model, strategy, document_id, nodes, mentions, ann["mentions"], trace)
                    try:
                        records, cap_dropped, uncapped = pred.decode_records(
                            model, states, nodes, order, text, offsets, pred.c2b_map(text), {})
                    finally:
                        delattr(model, "role_logits")
                    out_mentions, entities, unresolved = gen.output_d3_mentions(mentions, ann, mention_cluster, nodes)
                    result = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": document_id,
                        "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                        "coverage_notes": ["IA05 D3_gold_resolved_partition oracle intervention; diagnostic only"],
                        "mentions": out_mentions, "entity_clusters": entities,
                        "unresolved_references": unresolved, "semantic_records": records}
                    row = {"document_id": document_id, "prediction": result,
                           "diagnostics": {"rung": "D3_gold_resolved_partition", "strategy": strategy,
                             "candidate_entity_cap_bypassed": True, "gold_mention_count": len(ann["mentions"]),
                             "predicted_cluster_count": len(entities), "candidate_record_cap_dropped": cap_dropped,
                             "uncapped_positive_record_candidates": uncapped}}
                    per_strategy[strategy].append(row)
                    elapsed[strategy] += time.perf_counter() - started
                    if strategy == "mean_baseline" and row["prediction"] != parent_d3[seed][document_id]["prediction"]:
                        raise RuntimeError(f"mean baseline prediction differs from locked D3 parent: {seed}/{document_id}")
        for strategy in STRATEGIES:
            stem = f"{strategy}-seed-{seed}"
            pred_path = OUT / f"{stem}-predictions.jsonl"
            trace_path = OUT / f"{stem}-role-trace.jsonl"
            pred_path.write_text("".join(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n" for r in per_strategy[strategy]), encoding="utf-8")
            trace_path.write_text("".join(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n" for r in traces[strategy]), encoding="utf-8")
            manifest["files"][stem] = {"predictions_path": str(pred_path), "predictions_sha256": sha(pred_path),
                "predictions_bytes": pred_path.stat().st_size, "rows": len(per_strategy[strategy]),
                "trace_path": str(trace_path), "trace_sha256": sha(trace_path), "trace_bytes": trace_path.stat().st_size,
                "elapsed_seconds": round(elapsed[strategy], 3), "p2_checkpoint_sha256": sha(checkpoint)}
    manifest_path = OUT / "II02-ROLE-VIEW-PREDICTION-MANIFEST.json"
    manifest_path.write_text(json.dumps(manifest, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"manifest": str(manifest_path), "sha256": sha(manifest_path),
                      "predictions": len(SEEDS) * len(STRATEGIES) * 64,
                      "encoder_forward_passes": 0, "optimizer_updates": 0}, sort_keys=True))


if __name__ == "__main__":
    main()
