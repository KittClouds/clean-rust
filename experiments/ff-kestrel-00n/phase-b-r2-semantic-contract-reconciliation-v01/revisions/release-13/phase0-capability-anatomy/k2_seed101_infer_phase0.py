"""Phase 0, step 1: bounded K2_PRETRAINED seed-101 inference on a family-balanced 16-root subset (64 DEV documents).

Uses the frozen K2 seed-101 checkpoint and the cached pretrained features. No encoder forward pass.
The decoder below is a line-for-line instrumented copy of pilot/predict_r13.py::decode_records; it only adds
recording of the pre-cap candidate set and predicate probabilities. Equality with the original is verified.

Two modes, both committed to disk with hashes BEFORE any scoring step:
  native        : end-to-end (mentions and identity predicted).
  gold_upstream : DEV gold mentions, entity clusters and unresolved references supplied (diagnostic only).
Gold semantic_records are projected away before any model input is built.

Nothing under pilot/ is written. Writes to phase0-capability-anatomy/diagnostics/.
"""
import hashlib, json, random, sys, time
from pathlib import Path

import numpy as np
import torch

HERE = Path(__file__).resolve().parent
REL = HERE.parent
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev" / "dev"
OUT = HERE / "diagnostics" / "K2_PRETRAINED_seed101_subset16"
sys.path.insert(0, str(PILOT))

import predict_r13 as P  # noqa: E402  (reuses encoder-free head functions)
from r13_model import R13Extractor  # noqa: E402
from pilot_tasks import (PREDICATES, ROLES, RECORD_KINDS, DIRECTIONALITIES, POLARITIES,  # noqa: E402
                         MODALITIES, TEMPORAL_STATES, TEMPORAL_SCOPES, SOURCE_KINDS)

LANE, SEED = "K2_PRETRAINED", 101
CKPT = PILOT / "checkpoints" / LANE / f"seed-{SEED}" / "checkpoint.pt"
FEAT = PILOT / "features" / "pretrained"
LOCKED = PILOT / "predictions" / LANE / f"seed-{SEED}" / "dev-predictions.jsonl"
CFG = P.CFG
DEVICE = P.DEVICE


def sha_file(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def jl(p):
    return [json.loads(x) for x in Path(p).read_text(encoding="utf-8").splitlines() if x]


def decode_instr(model, states, nodes, node_order, text, offsets, c2b, span_cache):
    """Instrumented copy of predict_r13.decode_records. Returns records, capped, uncapped, instrumentation."""
    inst = {"node_order": list(node_order), "probs": None, "count_by": [], "emitted": []}
    if not node_order:
        return [], 0, 0, inst
    all_tuples = P.tuple_candidates(node_order, CFG["evaluation"]["record_max_arity"])
    node_z = {n: nodes[n]["z"] for n in node_order}
    doc = model.doc_proj(states.mean(dim=0))
    tuple_inputs = []
    for key in all_tuples:
        slots = [node_z[n] for n in key] + [states.new_zeros(256)] * (4 - len(key))
        tuple_inputs.append(torch.cat((*slots, doc), dim=-1))
    tuple_hidden = model.tuple_proj(torch.stack(tuple_inputs))
    probs_t = torch.sigmoid(model.predicate(tuple_hidden))
    inst["probs"] = probs_t.detach().cpu().numpy().astype(np.float32)
    inst["tuple_keys"] = [list(k) for k in all_tuples]
    candidate_rows = []
    for i, key in enumerate(all_tuples):
        for pid in range(len(PREDICATES)):
            p = float(probs_t[i, pid].detach().cpu())
            if p >= 0.5:
                candidate_rows.append((p, key, pid, tuple_hidden[i]))
    candidate_rows.sort(key=lambda r: (-r[0], r[1], r[2]))
    expanded = []
    for score, key, pid, th in candidate_rows:
        base = model.record_base(th, pid)
        count = int(model.record_count(base).argmax().item()) + 1
        inst["count_by"].append([list(key), pid, count])
        for slot in range(count):
            expanded.append((score, key, pid, th, slot))
    expanded.sort(key=lambda r: (-r[0], r[1], r[2], r[4]))
    uncapped = len(expanded)
    cap = CFG["evaluation"]["candidate_record_cap_end_to_end"]
    capped = max(0, uncapped - cap)
    candidate_rows = expanded[:cap]
    evkeys = P.evidence_keys(offsets, text, CFG["model"]["evidence_candidate_span_max_width_tokens"])
    recs = []
    for ridx, (score, key, pid, th, slot0) in enumerate(candidate_rows):
        inst["emitted"].append([list(key), pid, slot0, score])
        cond = model.condition(th, pid, slot0)
        roles = []
        for slot, node_id in enumerate(key):
            ri = int(model.role_logits(cond, node_z[node_id], slot).argmax().item())
            roles.append(ROLES[ri])
        at_res = int(model.attribution_resolution(cond).argmax().item())
        source_kind = SOURCE_KINDS[int(model.source_kind(cond).argmax().item())]
        attribution = {"source_kind": source_kind, "attribution_entity_cluster_id": None,
                       "attribution_entity_resolution": "not_applicable", "candidate_attribution_entity_cluster_ids": []}
        if at_res == 1:
            ptr = model.pointer_logits(cond, [node_z[n] for n in node_order]).argmax().item()
            ptr = min(int(ptr), len(node_order) - 1)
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
        span_zs = []
        for si, ej, trim in evkeys:
            span_zs.append((si, ej, trim, P.span_repr(model, states, (si, ej), span_cache)))
        score_rows = []
        for start in range(0, len(span_zs), 512):
            chunk = span_zs[start:start + 512]
            feat = torch.stack([torch.cat((cond, z, z.new_tensor([float(trim)]))) for _, _, trim, z in chunk])
            logits = model.evidence_score(feat).squeeze(-1)
            score_rows.extend((float(v), si, ej, trim) for v, (si, ej, trim, _) in zip(logits.detach().cpu().tolist(), chunk))
        score_rows.sort(key=lambda r: (-r[0], r[1], r[2], r[3]))
        evspans = [P.output_span(text, offsets, c2b, (si, ej), trim_left=trim, mention=False) for _, si, ej, trim in score_rows[:count]]
        evspans = list({(s["start_byte"], s["end_byte"]): s for s in evspans}.values())
        participants = []
        for role, node_id in zip(roles, key):
            node = nodes[node_id]
            if node["kind"] == "cluster":
                participants.append({"role": role, "entity_cluster_id": node["cluster_id"], "resolution_status": "resolved", "candidate_cluster_ids": []})
            else:
                participants.append({"role": role, "entity_cluster_id": None, "resolution_status": "unresolved", "candidate_cluster_ids": node["candidate_cluster_ids"]})
        recs.append({"record_id": f"r{ridx:04d}", "event_id": f"ev{ridx:04d}" if cls(model.record_kind, RECORD_KINDS) == "event" else None,
                     "record_kind": cls(model.record_kind, RECORD_KINDS), "predicate": PREDICATES[pid], "participants": participants,
                     "directionality": cls(model.directionality, DIRECTIONALITIES), "polarity": cls(model.polarity, POLARITIES),
                     "modality": cls(model.modality, MODALITIES), "attribution": attribution,
                     "temporal_state": cls(model.temporal_state, TEMPORAL_STATES), "temporal_scope": cls(model.temporal_scope, TEMPORAL_SCOPES),
                     "evidence_alternatives": [evspans], "confidence": score})
    return recs, capped, uncapped, inst


def descriptors(nodes, node_order, mentions_spans):
    out = []
    for nid in node_order:
        n = nodes[nid]
        members = [mentions_spans[i] for i in n["mention_indices"]]
        out.append({"node_id": nid, "kind": n["kind"], "cluster_id": n["cluster_id"], "entity_type": n["entity_type"],
                    "members": [[m["start_byte"], m["end_byte"]] for m in members], "candidate_cluster_ids": n.get("candidate_cluster_ids", [])})
    return out


def select_roots():
    srcmap = jl(DATA / "source_map.jsonl")
    fams = sorted({r["family_id"] for r in srcmap})
    rng = random.Random(20261130)
    chosen = {}
    for f in fams:
        roots = sorted({r["counterfactual_root_id"] for r in srcmap if r["family_id"] == f})
        chosen[f] = sorted(rng.sample(roots, 2))
    roots = [r for f in fams for r in chosen[f]]
    idx = [i for i, r in enumerate(srcmap) if r["counterfactual_root_id"] in set(roots)]
    for r in roots:
        assert sum(1 for i in idx if srcmap[i]["counterfactual_root_id"] == r) == 4, r
    return chosen, roots, idx, srcmap


def main():
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    if OUT.exists():
        raise SystemExit(f"refusing to overwrite {OUT}")
    OUT.mkdir(parents=True)

    chosen, roots, idx, srcmap = select_roots()
    inputs = jl(DATA / "input.jsonl")
    cache_rec = json.loads((FEAT / "FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"))
    index = json.loads((FEAT / "dev-index.json").read_text(encoding="utf-8"))
    train_index = json.loads((FEAT / "train-index.json").read_text(encoding="utf-8"))
    total = sum(r["length"] for r in train_index) + sum(r["length"] for r in index)
    mmap = np.load(FEAT / "features.f32.npy", mmap_mode="r")
    if mmap.shape != (cache_rec["layers_saved"], total, 768):
        raise RuntimeError("feature cache shape mismatch")
    model = R13Extractor().to(DEVICE).eval()
    ck = torch.load(CKPT, map_location=DEVICE, weights_only=True)
    model.load_state_dict(ck["extractor"])

    locked_rows = {r["document_id"]: r["prediction"] for r in jl(LOCKED)}
    targets_lines = (DATA / "targets.jsonl").read_text(encoding="utf-8").splitlines()

    result = {"native": {"rows": [], "meta": [], "probs": {}}, "gold_upstream": {"rows": [], "meta": [], "probs": {}}}
    timing = {"native": [], "gold_upstream": []}
    torch.cuda.reset_peak_memory_stats() if torch.cuda.is_available() else None
    t_all = time.perf_counter()
    for d in idx:
        x = inputs[d]
        meta_ix = index[d]
        a, b = meta_ix["start"], meta_ix["start"] + meta_ix["length"]
        feature = torch.from_numpy(np.array(mmap[:, a:b, :], copy=True)).to(DEVICE)
        states = feature[-1]  # K2: final hidden state only
        text = x["text"]
        offsets = meta_ix["offsets_char"]
        c2b = P.c2b_map(text)

        # ----- native (end-to-end) -----
        t0 = time.perf_counter()
        span_cache = {}
        with torch.inference_mode():
            mentions, entity_cap = P.predict_mentions(model, states, text, offsets, c2b, span_cache)
            nodes, order, mention_cluster, _ = P.form_predicted_nodes(model, mentions)
            out_mentions, entities, unresolved = P.node_output_mentions(mentions, nodes, mention_cluster, offsets, c2b)
            recs, cap, uncapped, inst = decode_instr(model, states, nodes, order, text, offsets, c2b, span_cache)
        pred = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": x["document_id"],
                "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                "coverage_notes": [], "mentions": out_mentions, "entity_clusters": entities,
                "unresolved_references": unresolved, "semantic_records": recs}
        spans = [m["span"] for m in mentions]
        result["native"]["rows"].append({"document_id": x["document_id"], "prediction": pred,
                                         "diagnostics": {"candidate_entity_cap_activated": entity_cap, "candidate_record_cap_dropped": cap,
                                                         "uncapped_positive_record_candidates": uncapped, "predicted_mentions": len(mentions),
                                                         "predicted_clusters": len(entities)}})
        result["native"]["meta"].append({"document_index": d, "document_id": x["document_id"], "root": srcmap[d]["counterfactual_root_id"],
                                         "family": srcmap[d]["family_id"], "node_order": order, "nodes": descriptors(nodes, order, spans),
                                         "count_by": inst["count_by"], "emitted": inst["emitted"], "tuple_keys": inst.get("tuple_keys", []),
                                         "entity_cap": entity_cap, "record_cap_dropped": cap, "uncapped": uncapped, "n_nodes": len(order)})
        result["native"]["probs"][d] = inst["probs"]
        timing["native"].append((time.perf_counter() - t0) * 1000)

        # ----- gold upstream (diagnostic): gold mentions/identity only, semantic_records projected away -----
        t0 = time.perf_counter()
        raw = json.loads(targets_lines[d])
        if raw["document_id"] != x["document_id"]:
            raise RuntimeError("target join mismatch")
        ann = {k: raw[k] for k in ("document_id", "annotation_completeness", "coverage_notes", "mentions", "entity_clusters", "unresolved_references")}
        del raw
        span_cache = {}
        with torch.inference_mode():
            gnodes, gorder = P.gold_upstream_nodes(model, states, text, ann, offsets, span_cache)
            grecs, gcap, guncapped, ginst = decode_instr(model, states, gnodes, gorder, text, offsets, c2b, span_cache)
        gpred = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": x["document_id"],
                 "document_utf8_bytes": len(text.encode("utf-8")), "annotation_completeness": "complete_within_ontology",
                 "coverage_notes": [], "mentions": ann["mentions"], "entity_clusters": ann["entity_clusters"],
                 "unresolved_references": ann["unresolved_references"], "semantic_records": grecs}
        gspans = [m["span"] for m in ann["mentions"]]
        result["gold_upstream"]["rows"].append({"document_id": x["document_id"], "prediction": gpred,
                                                "diagnostics": {"record_cap_dropped": gcap, "uncapped_positive_record_candidates": guncapped}})
        result["gold_upstream"]["meta"].append({"document_index": d, "document_id": x["document_id"], "root": srcmap[d]["counterfactual_root_id"],
                                                "family": srcmap[d]["family_id"], "node_order": gorder,
                                                "nodes": descriptors(gnodes, gorder, gspans), "count_by": ginst["count_by"],
                                                "emitted": ginst["emitted"], "tuple_keys": ginst.get("tuple_keys", []),
                                                "record_cap_dropped": gcap, "uncapped": guncapped, "n_nodes": len(gorder)})
        result["gold_upstream"]["probs"][d] = ginst["probs"]
        timing["gold_upstream"].append((time.perf_counter() - t0) * 1000)

    elapsed = round(time.perf_counter() - t_all, 3)

    # ----- reproduction check: native rows must equal the locked K2 seed-101 full-DEV predictions for these documents -----
    matches = sum(1 for r in result["native"]["rows"] if locked_rows[r["document_id"]] == r["prediction"])
    if matches != len(result["native"]["rows"]):
        raise SystemExit(f"native reproduction failed: {matches}/{len(result['native']['rows'])} identical to locked predictions")

    # ----- commit to disk (predictions, probabilities, descriptors) before any scoring -----
    lock = {"schema": "ff-kestrel-00n.r13-phase0-diagnostic-prediction-lock.v1", "lane": LANE, "seed": SEED,
            "run_scope": "phase0 capability anatomy, bounded 16-root family-balanced subset (64 DEV documents)",
            "documents": len(idx), "roots": roots, "root_selection": {f: chosen[f] for f in chosen},
            "root_selection_rule": "random.Random(20261130).sample of 2 roots per family from sorted root ids; family order B1..B8",
            "checkpoint_sha256": sha_file(CKPT), "feature_cache_sha256": cache_rec["feature_file_sha256"],
            "encoder_forward_passes": 0, "feature_source": "cached pretrained features (no encoder forward)",
            "native_reproduces_locked_full_dev_predictions": True, "native_identical_documents": matches,
            "gold_upstream_input_fields": ["mentions", "entity_clusters", "unresolved_references"],
            "semantic_record_targets_read_as_model_inputs": False,
            "dev_targets_read_for_gold_upstream_inputs_only": True, "elapsed_seconds": elapsed,
            "latency_ms_native_median": float(np.median(timing["native"])), "latency_ms_gold_upstream_median": float(np.median(timing["gold_upstream"])),
            "peak_vram_bytes": int(torch.cuda.max_memory_allocated()) if torch.cuda.is_available() else None,
            "decoder": "instrumented copy of predict_r13.decode_records; equality of native output with locked predictions verified",
            "dev_inputs_sha256": sha_file(DATA / "input.jsonl")}
    for mode in ("native", "gold_upstream"):
        mdir = OUT / mode
        mdir.mkdir()
        with (mdir / "predictions.jsonl").open("w", encoding="utf-8", newline="\n") as f:
            for row in result[mode]["rows"]:
                f.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")
        np.savez_compressed(mdir / "tuple_probabilities.npz",
                            **{f"doc_{d}": (v if v is not None else np.zeros((0, len(PREDICATES)), np.float32)) for d, v in result[mode]["probs"].items()})
        (mdir / "descriptors.json").write_text(json.dumps(result[mode]["meta"], ensure_ascii=False), encoding="utf-8")
        lock[f"{mode}_predictions_sha256"] = sha_file(mdir / "predictions.jsonl")
        lock[f"{mode}_tuple_probabilities_sha256"] = sha_file(mdir / "tuple_probabilities.npz")
        lock[f"{mode}_descriptors_sha256"] = sha_file(mdir / "descriptors.json")
        lock[f"{mode}_latency_ms"] = {"median": float(np.median(timing[mode])), "p95": float(np.quantile(timing[mode], 0.95))}
    (OUT / "PHASE0_DIAGNOSTIC_LOCK.json").write_text(json.dumps(lock, indent=1, sort_keys=True), encoding="utf-8")
    print(json.dumps({k: lock[k] for k in ("documents", "native_identical_documents", "elapsed_seconds", "peak_vram_bytes")}))
    print("committed", OUT)


if __name__ == "__main__":
    main()
