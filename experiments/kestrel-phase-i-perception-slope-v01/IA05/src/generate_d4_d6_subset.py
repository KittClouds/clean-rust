"""Generate bounded D4-D6 anchor and field interventions on frozen 64-doc subset."""
from __future__ import annotations

import copy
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
OUT = HEAVY / "runs/IA05/oracle/D4-D6"
CONTRACT = PHASE / "IA05/IA05-EXECUTION-CONTRACT-V01.json"
GENERATOR = PHASE / "IA05/src/generate_d1_d3.py"
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")
SEED = 101
FIELDS = ("polarity", "modality", "temporal_state", "temporal_scope", "attribution", "evidence")


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def load_generator():
    spec = importlib.util.spec_from_file_location("ia05_d1_d3_helpers", GENERATOR)
    if spec is None or spec.loader is None:
        raise RuntimeError("could not load frozen IA05 upstream helpers")
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod


def node_tuple_for_gold(record: dict, nodes: dict, node_order: list[str], core) -> tuple[str, ...] | None:
    node_ids = []
    for participant in record["participants"]:
        if participant.get("resolution_status") != "resolved" or participant.get("entity_cluster_id") is None:
            return None
        node_id = f"c:{participant['entity_cluster_id']}"
        if node_id not in nodes:
            return None
        node_ids.append(node_id)
    if not node_ids or len(node_ids) > 4 or len(set(node_ids)) != len(node_ids):
        return None
    order = {node: i for i, node in enumerate(node_order)}
    return tuple(sorted(node_ids, key=lambda node: (order[node], node)))


def prediction_anchor(record: dict, order: list[str], core) -> tuple[tuple[str, ...], int] | None:
    nodes = []
    for participant in record["participants"]:
        if participant.get("resolution_status") != "resolved" or participant.get("entity_cluster_id") is None:
            return None
        node = f"c:{participant['entity_cluster_id']}"
        if node not in order:
            return None
        nodes.append(node)
    if not nodes or len(nodes) > 4 or len(set(nodes)) != len(nodes) or record["predicate"] not in core.PREDICATES:
        return None
    pos = {node: i for i, node in enumerate(order)}
    return tuple(sorted(nodes, key=lambda n: (pos[n], n))), core.PREDICATES.index(record["predicate"])


def forced_record(model, pred, core, states, text, offsets, nodes, node_order, key, pid, score, record_slot, span_cache, serial):
    node_z = {n: nodes[n]["z"] for n in node_order}
    tuple_hidden = model.tuple_hidden(states, [node_z[n] for n in key])
    cond = model.condition(tuple_hidden, pid, record_slot)
    roles = []
    for role_slot, node_id in enumerate(key):
        ri = int(model.role_logits(cond, node_z[node_id], role_slot).argmax().item())
        roles.append(core.ROLES[ri])
    at_res = int(model.attribution_resolution(cond).argmax().item())
    source_kind = core.SOURCE_KINDS[int(model.source_kind(cond).argmax().item())]
    attribution = {"source_kind": source_kind, "attribution_entity_cluster_id": None,
                   "attribution_entity_resolution": "not_applicable", "candidate_attribution_entity_cluster_ids": []}
    if at_res == 1:
        ptr = int(model.pointer_logits(cond, [node_z[n] for n in node_order]).argmax().item())
        ptr = min(ptr, len(node_order) - 1)
        node = nodes[node_order[ptr]]
        if node["kind"] == "cluster":
            attribution["attribution_entity_cluster_id"] = node["cluster_id"]
            attribution["attribution_entity_resolution"] = "resolved"
        else:
            attribution["attribution_entity_resolution"] = "unresolved"
            attribution["candidate_attribution_entity_cluster_ids"] = node["candidate_cluster_ids"]
    elif at_res == 2:
        attribution["attribution_entity_resolution"] = "unresolved"

    def cls(layer, vocab):
        return vocab[int(layer(cond).argmax().item())]

    count = int(model.evidence_count(cond).argmax().item()) + 1
    evkeys = pred.evidence_keys(offsets, text, core.CFG["model"]["evidence_candidate_span_max_width_tokens"])
    scored = []
    for start in range(0, len(evkeys), 512):
        chunk = evkeys[start:start + 512]
        feat_rows = []
        for si, ej, trim in chunk:
            span_key = (si, ej)
            if span_key not in span_cache:
                span_cache[span_key] = model.span(states, *span_key)
            z = span_cache[span_key]
            feat_rows.append(torch.cat((cond, z, z.new_tensor([float(trim)]))) )
        logits = model.evidence_score(torch.stack(feat_rows)).squeeze(-1).detach().cpu().tolist()
        scored.extend((float(v), si, ej, trim) for v, (si, ej, trim) in zip(logits, chunk, strict=True))
    scored.sort(key=lambda r: (-r[0], r[1], r[2], r[3]))
    evidence = [pred.output_span(text, offsets, pred.c2b_map(text), (si, ej), trim_left=trim, mention=False)
                for _v, si, ej, trim in scored[:count]]
    evidence = list({(s["start_byte"], s["end_byte"]): s for s in evidence}.values())
    participants = []
    for role, node_id in zip(roles, key, strict=True):
        node = nodes[node_id]
        participants.append({"role": role, "entity_cluster_id": node["cluster_id"],
                             "resolution_status": "resolved", "candidate_cluster_ids": []})
    record_kind = cls(model.record_kind, core.RECORD_KINDS)
    return {"record_id": f"ia05-d4-r{serial:05d}", "event_id": f"ia05-d4-ev{serial:05d}" if record_kind == "event" else None,
            "record_kind": record_kind, "predicate": core.PREDICATES[pid], "participants": participants,
            "directionality": cls(model.directionality, core.DIRECTIONALITIES), "polarity": cls(model.polarity, core.POLARITIES),
            "modality": cls(model.modality, core.MODALITIES), "attribution": attribution,
            "temporal_state": cls(model.temporal_state, core.TEMPORAL_STATES),
            "temporal_scope": cls(model.temporal_scope, core.TEMPORAL_SCOPES),
            "evidence_alternatives": [evidence], "confidence": float(score)}


def anchor_match(record: dict, gold: dict) -> bool:
    if record["record_kind"] != gold["record_kind"] or record["predicate"] != gold["predicate"]:
        return False
    gp = sorted((p.get("resolution_status"), p.get("entity_cluster_id"), tuple(sorted(p.get("candidate_cluster_ids", []))))
                for p in gold["participants"])
    pp = sorted((p.get("resolution_status"), p.get("entity_cluster_id"), tuple(sorted(p.get("candidate_cluster_ids", []))))
                for p in record["participants"])
    return gp == pp


def replace_roles(record: dict, gold: dict) -> None:
    by_identity = defaultdict(list)
    for p in gold["participants"]:
        ident = (p.get("resolution_status"), p.get("entity_cluster_id"), tuple(sorted(p.get("candidate_cluster_ids", []))))
        by_identity[ident].append(p["role"])
    for p in record["participants"]:
        ident = (p.get("resolution_status"), p.get("entity_cluster_id"), tuple(sorted(p.get("candidate_cluster_ids", []))))
        if not by_identity[ident]:
            raise RuntimeError("participant anchor multiplicity mismatch during role substitution")
        p["role"] = by_identity[ident].pop(0)


def apply_field(record: dict, gold: dict, field: str) -> None:
    if field == "evidence":
        if not gold["evidence_alternatives"]:
            raise RuntimeError("gold record has no acceptable evidence alternative")
        record["evidence_alternatives"] = copy.deepcopy([gold["evidence_alternatives"][0]])
    elif field == "attribution":
        record["attribution"] = copy.deepcopy(gold["attribution"])
    else:
        record[field] = copy.deepcopy(gold[field])


@torch.inference_mode()
def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite IA05 D4-D6 output: {OUT}")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract["status"] != "FROZEN_BEFORE_IA05_ORACLE_SCORING":
        raise RuntimeError("IA05 contract not frozen")
    gen = load_generator()
    pred, core, runner = gen.runtime_modules()
    model, checkpoint = gen.load_model(SEED, core, runner)
    d1d3_manifest_path = HEAVY / "runs/IA05/oracle/D1-D3/IA05-ORACLE-PREDICTION-MANIFEST.json"
    d1d3_manifest = json.loads(d1d3_manifest_path.read_text(encoding="utf-8"))
    d3u_path = HEAVY / "runs/IA05/oracle/D1-D3/D3U_gold_unresolved_candidates/seed-101/predictions.jsonl"
    if sha(d3u_path) != d1d3_manifest["systems"]["101"]["rungs"]["D3U_gold_unresolved_candidates"]["sha256"]:
        raise RuntimeError("D3U parent prediction hash mismatch")
    d3u_expected = {r["document_id"]: r["prediction"] for r in gen.read_jsonl(d3u_path)}
    inputs = gen.read_jsonl(DATA / "input.jsonl")
    targets = gen.read_jsonl(DATA / "targets.jsonl")
    source = gen.read_jsonl(DATA / "source_map.jsonl")
    lock = json.loads((PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json").read_text(encoding="utf-8"))
    roots = set(lock["roots"])
    selected = {r["document_id"] for r in source if r["counterfactual_root_id"] in roots}
    index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    all_train = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    total = sum(r["length"] for r in all_train) + sum(r["length"] for r in index)
    mmap = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    input_by = {r["document_id"]: r for r in inputs if r["document_id"] in selected}
    target_by = {r["document_id"]: r for r in targets if r["document_id"] in selected}
    index_by = {r["document_id"]: r for r in index if r["document_id"] in selected}
    if not (len(input_by) == len(target_by) == len(index_by) == 64):
        raise RuntimeError("locked continuity panel does not align across inputs/targets/features")
    OUT.mkdir(parents=True, exist_ok=True)
    conditions = ("D4_gold_unordered_record_anchor", "D5_gold_roles", *(f"D6_gold_{f}" for f in FIELDS))
    files = {name: OUT / name / "seed-101" / "predictions.jsonl" for name in conditions}
    for path in files.values():
        path.parent.mkdir(parents=True, exist_ok=True)
    diagnostics = {name: {"documents": 0, "gold_records": 0, "all_resolved_anchor_records": 0,
                          "predicate_anchors_below_native_threshold": 0, "forced_missing_anchors": 0,
                          "role_substitutions": 0, "field_substitutions": 0, "unmapped_anchors": 0}
                   for name in conditions}
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    if DEVICE.type == "cuda":
        torch.cuda.reset_peak_memory_stats()
    started = time.perf_counter()

    # Open output streams explicitly; writing is sequential and each row is committed as it is produced.
    streams = {name: path.open("w", encoding="utf-8", newline="\n") for name, path in files.items()}
    try:
        with torch.inference_mode():
            for doc_id in sorted(selected):
                x, raw, meta = input_by[doc_id], target_by[doc_id], index_by[doc_id]
                ann = {k: raw[k] for k in ("document_id", "mentions", "entity_clusters", "unresolved_references", "semantic_records")}
                a = meta["start"]
                states = torch.from_numpy(np.array(mmap[-1, a:a + meta["length"], :], copy=True)).to(DEVICE)
                text, offsets = x["text"], meta["offsets_char"]
                mentions, _ = gen.make_mentions(model, pred, core, states, text, offsets, ann, "D3U_gold_unresolved_candidates")
                nodes, order, mention_cluster, _ = gen.make_d3_nodes(model, mentions, ann, use_gold_candidates=True)
                base_mentions, base_entities, base_unresolved = gen.output_d3_mentions(mentions, ann, mention_cluster, nodes)
                span_cache = {}
                base_records, record_cap, uncapped = pred.decode_records(model, states, nodes, order, text, offsets,
                                                                           pred.c2b_map(text), span_cache)
                d3u = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": doc_id,
                       "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                       "coverage_notes": ["IA05 D3U_gold_unresolved_candidates oracle intervention; diagnostic only"], "mentions": base_mentions,
                       "entity_clusters": base_entities, "unresolved_references": base_unresolved,
                       "semantic_records": base_records}
                if json.dumps(d3u, ensure_ascii=False, sort_keys=True, separators=(",", ":")) != \
                   json.dumps(d3u_expected[doc_id], ensure_ascii=False, sort_keys=True, separators=(",", ":")):
                    raise RuntimeError(f"D4-D6 upstream D3U baseline differs from committed parent: {doc_id}")
                d4 = copy.deepcopy(d3u)
                forced_doc_count = 0
                present = {prediction_anchor(r, order, core) for r in d4["semantic_records"]}
                present.discard(None)
                gold_anchors = {}
                for gr in ann["semantic_records"]:
                    diagnostics[conditions[0]]["gold_records"] += 1
                    key = node_tuple_for_gold(gr, nodes, order, core)
                    if key is None:
                        diagnostics[conditions[0]]["unmapped_anchors"] += 1
                        continue
                    diagnostics[conditions[0]]["all_resolved_anchor_records"] += 1
                    pid = core.PREDICATES.index(gr["predicate"])
                    anchor = (key, pid)
                    gold_anchors.setdefault(anchor, []).append(gr)
                for (key, pid), gold_group in sorted(gold_anchors.items(), key=lambda item: (item[0][0], item[0][1])):
                    th = model.tuple_hidden(states, [nodes[n]["z"] for n in key])
                    pred_score = float(torch.sigmoid(model.predicate(th)[pid]).detach().cpu())
                    if pred_score < 0.5:
                        diagnostics[conditions[0]]["predicate_anchors_below_native_threshold"] += 1
                    if (key, pid) in present:
                        continue
                    count = int(model.record_count(model.record_base(th, pid)).argmax().item()) + 1
                    diagnostics[conditions[0]]["forced_missing_anchors"] += 1
                    forced_doc_count += 1
                    for slot in range(count):
                        d4["semantic_records"].append(forced_record(model, pred, core, states, text, offsets, nodes,
                            order, key, pid, pred_score, slot, span_cache, len(d4["semantic_records"])))
                # Gold roles are assigned only to one-to-one compatible record anchors.
                d5 = copy.deepcopy(d4)
                used_gold = set()
                for pr in d5["semantic_records"]:
                    hit = next((i for i, gr in enumerate(ann["semantic_records"])
                                if i not in used_gold and anchor_match(pr, gr)), None)
                    if hit is not None:
                        replace_roles(pr, ann["semantic_records"][hit])
                        used_gold.add(hit)
                        diagnostics[conditions[1]]["role_substitutions"] += 1
                variants = {conditions[0]: d4, conditions[1]: d5}
                for field in FIELDS:
                    test = copy.deepcopy(d5)
                    used = set()
                    for pr in test["semantic_records"]:
                        hit = next((i for i, gr in enumerate(ann["semantic_records"])
                                    if i not in used and anchor_match(pr, gr)), None)
                        if hit is not None:
                            apply_field(pr, ann["semantic_records"][hit], field)
                            used.add(hit)
                            diagnostics[f"D6_gold_{field}"]["field_substitutions"] += 1
                    variants[f"D6_gold_{field}"] = test
                for name, doc in variants.items():
                    row = {"document_id": doc_id, "prediction": doc,
                           "diagnostics": {"intervention": name, "oracle_record_anchor_count": len(gold_anchors),
                                           "forced_anchor_count": forced_doc_count,
                                           "record_cap_bypassed_for_forced_anchors": True}}
                    streams[name].write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")
                    diagnostics[name]["documents"] += 1
    finally:
        for stream in streams.values():
            stream.close()

    manifest = {"schema": "kestrel.ia05.d4-d6-prediction-manifest.v1", "status": "predictions_committed_before_scoring",
                "contract_sha256": sha(CONTRACT), "d1_d3_helper_sha256": sha(GENERATOR), "p2_checkpoint_sha256": sha(checkpoint),
                "feature_cache_sha256": sha(FEATURES / "features.f32.npy"),
                "phase0_subset_lock_sha256": sha(PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json"),
                "documents": 64, "roots": 16, "seed": SEED, "encoder_forwards": 0, "optimizer_updates": 0,
                "target_information_used": ["gold participant node-set plus predicate for D4", "gold roles for D5",
                    "one of polarity, modality, temporal_state, temporal_scope, attribution, evidence for each D6 variant"],
                "target_information_withheld": ["no record anchor gold kind for D4", "roles withheld at D4", "all fields not named for each D6 variant"],
                "d4_semantics": "Compound oracle over unordered resolved participant-node set and predicate; missing anchors are force-admitted and bypass native record cap. Record multiplicity, role, kind, fields and evidence remain model outputs.",
                "d5_semantics": "Gold roles substituted only for one-to-one compatible record anchors; unmatched predictions are unchanged.",
                "d6_semantics": "Each D6 file starts from D5 and substitutes exactly one declared field for compatible one-to-one record anchors.",
                "files": {name: {"path": str(path), "sha256": sha(path), "bytes": path.stat().st_size,
                                 "rows": sum(1 for _ in path.open("r", encoding="utf-8"))} for name, path in files.items()},
                "diagnostics": diagnostics, "elapsed_seconds": round(time.perf_counter() - started, 3),
                "peak_cuda_memory_bytes": int(torch.cuda.max_memory_allocated()) if DEVICE.type == "cuda" else 0}
    out_manifest = OUT / "IA05-D4-D6-PREDICTION-MANIFEST.json"
    out_manifest.write_text(json.dumps(manifest, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"manifest": str(out_manifest), "sha256": sha(out_manifest), "conditions": list(files),
                      "diagnostics": diagnostics, "elapsed_seconds": manifest["elapsed_seconds"]}, sort_keys=True))


if __name__ == "__main__":
    main()
