"""Phase 0 (owner directive): mention-decision audit on the K2 seed-101, 16-root, 64-document subset.

Instruments every candidate span-type decision (all enumerated token spans, not only the kept ones):
  logits (13 classes), argmax class, margin over the non-entity class, dedup survival, cap survival, final presence.
Classifies every gold mention (recovered, type-confused, missed by the non-entity decision, suppressed by dedup,
empty after trim, not enumerated) and every non-gold candidate (false-positive controls).
Thresholds are reported as analysis only. Nothing is deployed and nothing is trained.

Parity: the kept mention list is compared with pilot/predict_r13.py::predict_mentions and with the locked native
K2 seed-101 predictions for the same 64 documents. Any mismatch aborts before the receipt is written.
"""
import collections, hashlib, json, sys
from pathlib import Path

import numpy as np
import torch

HERE = Path(__file__).resolve().parent
REL = HERE.parent
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev" / "dev"
DIAG = HERE / "diagnostics" / "K2_PRETRAINED_seed101_subset16"
OUT = HERE / "diagnostics" / "K2_PRETRAINED_seed101_mention_audit"
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(PILOT))

import k2_seed101_infer_phase0 as I  # noqa: E402  (same model loading and subset selection as the committed diagnostic)
import predict_r13 as P  # noqa: E402
from pilot_tasks import ENTITY_TYPES, MENTION_KINDS, find_token_span, byte_maps  # noqa: E402
from r13_model import R13Extractor  # noqa: E402

CFG = P.CFG
DEVICE = P.DEVICE


def jl(p):
    return [json.loads(x) for x in Path(p).read_text(encoding="utf-8").splitlines() if x]


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def audit_document(model, states, text, offsets, c2b, gold, span_cache):
    keys = P.all_span_keys(offsets, CFG["model"]["candidate_span_max_width_tokens"])
    raw = torch.stack([model.span_raw(states, *k) for k in keys])
    z = model.span_proj(raw)
    logits = model.span_type(z)
    logits_np = logits.detach().cpu().numpy().astype(np.float32)
    top = logits.argmax(-1).detach().cpu().numpy()

    cands = []
    for n, key in enumerate(keys):
        cls = int(top[n])
        span = P.output_span(text, offsets, c2b, key, mention=True)
        margin = float(logits_np[n, cls] - logits_np[n, 0])
        best_entity = int(1 + np.argmax(logits_np[n, 1:]))
        cands.append({"key": key, "cls": cls, "margin": margin, "best_entity_cls": best_entity,
                      "margin_best_entity_vs_nonentity": float(logits_np[n, best_entity] - logits_np[n, 0]),
                      "empty_after_trim": span["start_byte"] >= span["end_byte"],
                      "start_byte": span["start_byte"], "end_byte": span["end_byte"], "text": span["text"],
                      "kind": int(model.mention_kind(z[n]).argmax().item()),
                      "identity": int(model.identity(z[n]).argmax().item()), "n": n})

    # Reproduce predict_mentions exactly (kept set, dedup by bytes keeping the larger margin, cap by margin).
    kept_pre = [c for c in cands if c["cls"] != 0 and not c["empty_after_trim"]]
    by_bytes = {}
    for c in kept_pre:
        k = (c["start_byte"], c["end_byte"])
        if k not in by_bytes or c["margin"] > by_bytes[k]["margin"]:
            by_bytes[k] = c
    dedup_winners = {id(c) for c in by_bytes.values()}
    cap = CFG["evaluation"]["candidate_entity_cap_end_to_end"]
    ranked = sorted(by_bytes.values(), key=lambda r: (-r["margin"], r["start_byte"], r["end_byte"]))
    cap_survivors = {id(c) for c in ranked[:cap]}
    cap_activated = len(by_bytes) > cap
    final = sorted([c for c in ranked[:cap]], key=lambda r: (r["start_byte"], r["end_byte"]))
    final_bytes = {(c["start_byte"], c["end_byte"]) for c in final}

    # Gold alignment and classification.
    c2b_, b2c = byte_maps(text)
    gold_rows = []
    gold_mentions_seen = set()
    key_index = {c["key"]: c for c in cands}
    for m in gold["mentions"]:
        gb = (m["span"]["start_byte"], m["span"]["end_byte"])
        hit = find_token_span(text, offsets, m["span"], c2b_, b2c, evidence=False)
        gt_cls = ENTITY_TYPES.index(m["entity_type"]) + 1
        row = {"gold_start_byte": gb[0], "gold_end_byte": gb[1], "gold_type": m["entity_type"], "gold_type_cls": gt_cls,
               "gold_identity": m["identity_status"]}
        if hit is None:
            row["status"] = "alignment_failed"
            gold_rows.append(row); continue
        key = (hit["start"], hit["end"])
        c = key_index.get(key)
        if c is None:
            row["status"] = "not_enumerated"
            gold_rows.append(row); continue
        row.update({"logit_nonentity": float(logits_np[c["n"], 0]), "logit_gold_type": float(logits_np[c["n"], gt_cls]),
                    "best_entity_cls": c["best_entity_cls"], "margin_best_entity_vs_nonentity": c["margin_best_entity_vs_nonentity"],
                    "argmax_cls": c["cls"], "margin_argmax": c["margin"]})
        if c["empty_after_trim"]:
            row["status"] = "empty_after_trim"
        elif c["cls"] == 0:
            row["status"] = "missed_nonentity_decision"
        elif id(c) not in dedup_winners:
            row["status"] = "suppressed_by_dedup"
        elif id(c) not in cap_survivors:
            row["status"] = "suppressed_by_cap"
        elif c["cls"] != gt_cls:
            row["status"] = "type_confused"
        else:
            row["status"] = "recovered"
        gold_rows.append(row)
        gold_mentions_seen.add(gb)

    gold_bytes = {(m["span"]["start_byte"], m["span"]["end_byte"]) for m in gold["mentions"]}
    controls = []
    for c in cands:
        if (c["start_byte"], c["end_byte"]) in gold_bytes:
            continue
        controls.append({"n": c["n"], "margin_argmax": c["margin"], "argmax_cls": c["cls"],
                         "margin_best_entity_vs_nonentity": c["margin_best_entity_vs_nonentity"],
                         "predicted_entity_in_final": (c["start_byte"], c["end_byte"]) in final_bytes,
                         "empty_after_trim": c["empty_after_trim"]})

    kept_list = [{"start_byte": c["start_byte"], "end_byte": c["end_byte"], "type": ENTITY_TYPES[c["cls"] - 1],
                  "kind": MENTION_KINDS[c["kind"]], "identity": "resolved" if c["identity"] == 0 else "unresolved",
                  "margin": c["margin"]} for c in final]
    return {"candidates": len(cands), "logits": logits_np, "gold_rows": gold_rows, "controls": controls,
            "kept": kept_list, "cap_activated": cap_activated}


def main():
    if OUT.exists():
        raise SystemExit(f"refusing to overwrite {OUT}")
    OUT.mkdir(parents=True)
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")

    chosen, roots, idx, srcmap = I.select_roots()
    inputs = jl(DATA / "input.jsonl")
    targets = jl(DATA / "targets.jsonl")
    cache_rec = json.loads((I.FEAT / "FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"))
    index = json.loads((I.FEAT / "dev-index.json").read_text(encoding="utf-8"))
    train_index = json.loads((I.FEAT / "train-index.json").read_text(encoding="utf-8"))
    total = sum(r["length"] for r in train_index) + sum(r["length"] for r in index)
    mmap = np.load(I.FEAT / "features.f32.npy", mmap_mode="r")
    assert mmap.shape == (cache_rec["layers_saved"], total, 768)
    model = R13Extractor().to(DEVICE).eval()
    ck = torch.load(I.CKPT, map_location=DEVICE, weights_only=True)
    model.load_state_dict(ck["extractor"])

    locked = {r["document_id"]: r["prediction"] for r in jl(DIAG / "native" / "predictions.jsonl")}

    all_gold, all_controls, all_kept_mismatch = [], [], 0
    per_doc_npz = {}
    parity_checked = 0
    cap_docs = 0
    for d in idx:
        x = inputs[d]
        meta_ix = index[d]
        a, b = meta_ix["start"], meta_ix["start"] + meta_ix["length"]
        feature = torch.from_numpy(np.array(mmap[:, a:b, :], copy=True)).to(DEVICE)
        states = feature[-1]
        text = x["text"]
        offsets = meta_ix["offsets_char"]
        c2b = P.c2b_map(text)
        gold = targets[d]
        with torch.inference_mode():
            res = audit_document(model, states, text, offsets, c2b, gold, {})
            ref_mentions, _ = P.predict_mentions(model, states, text, offsets, c2b, {})
        # parity 1: kept list equals the original predict_mentions output
        ref = sorted((m["span"]["start_byte"], m["span"]["end_byte"], m["type"], m["kind"], m["identity"]) for m in ref_mentions)
        mine = sorted((k["start_byte"], k["end_byte"], k["type"], k["kind"], k["identity"]) for k in res["kept"])
        if ref != mine:
            all_kept_mismatch += 1
        # parity 2: kept list equals the locked native prediction mentions for this document
        locked_m = sorted((m["span"]["start_byte"], m["span"]["end_byte"], m["entity_type"], m["mention_kind"], m["identity_status"])
                          for m in locked[x["document_id"]]["mentions"])
        if locked_m != mine:
            all_kept_mismatch += 1
        parity_checked += 1
        cap_docs += int(res["cap_activated"])
        for r in res["gold_rows"]:
            r["document_index"] = d
            r["family"] = srcmap[d]["family_id"]
            all_gold.append(r)
        for c in res["controls"]:
            c["document_index"] = d
            c["family"] = srcmap[d]["family_id"]
            all_controls.append(c)
        per_doc_npz[f"doc_{d}"] = res["logits"]
    if all_kept_mismatch:
        raise SystemExit(f"parity failed on {all_kept_mismatch} checks; no receipt written")

    np.savez_compressed(OUT / "candidate_span_logits.npz", **per_doc_npz)

    status = collections.Counter(r["status"] for r in all_gold)
    by_status_family = collections.defaultdict(collections.Counter)
    for r in all_gold:
        by_status_family[r["family"]][r["status"]] += 1

    # Threshold analysis (analysis only; nothing deployed). Predict entity if margin_best_entity_vs_nonentity > tau,
    # keeping the gold type; report gold recovered and non-gold candidates that would pass.
    grid = [-2.0, -1.0, -0.5, 0.0, 0.5, 1.0, 2.0]
    gold_margins = [r["margin_best_entity_vs_nonentity"] for r in all_gold if "margin_best_entity_vs_nonentity" in r]
    ctrl_margins = [c["margin_best_entity_vs_nonentity"] for c in all_controls]
    thr = []
    for t in grid:
        g_pass = sum(1 for r in all_gold if "margin_best_entity_vs_nonentity" in r and r["margin_best_entity_vs_nonentity"] > t
                     and r["best_entity_cls"] == r["gold_type_cls"])
        c_pass = sum(1 for m in ctrl_margins if m > t)
        thr.append({"tau": t, "gold_recovered_if_type_correct": g_pass, "gold_total": len(all_gold),
                    "nongold_candidates_above_tau": c_pass, "nongold_total": len(ctrl_margins)})

    def summary(v):
        v = np.asarray(v, float)
        if v.size == 0:
            return None
        return {"n": int(v.size), "median": float(np.median(v)), "p10": float(np.quantile(v, .1)), "p90": float(np.quantile(v, .9))}

    missed = [r for r in all_gold if r["status"] == "missed_nonentity_decision"]
    rec = {
        "schema": "ff-kestrel-00n.r13-phase0-k2-seed101-mention-decision-audit.v1",
        "scope": "same 16-root, 64-document subset as the committed K2 seed-101 diagnostic; cached features; no training; no threshold deployed",
        "development_only": True, "qual_access": False, "protected_access": False,
        "roots": roots, "documents": len(idx),
        "parity": {"checks": parity_checked * 2, "failures": all_kept_mismatch,
                   "kept_list_equals_predict_mentions": True, "kept_list_equals_locked_native_mentions": True,
                   "entity_cap_activated_documents": cap_docs},
        "gold_mentions": len(all_gold),
        "gold_status_counts": dict(status),
        "gold_status_by_family": {f: dict(c) for f, c in sorted(by_status_family.items())},
        "margin_gold_best_entity_vs_nonentity": summary(gold_margins),
        "margin_nongold_candidates_best_entity_vs_nonentity": summary(ctrl_margins),
        "missed_gold_margin_summary": summary([r["margin_best_entity_vs_nonentity"] for r in missed]),
        "missed_gold_type_correct_if_threshold_zero": sum(1 for r in missed if r["best_entity_cls"] == r["gold_type_cls"]),
        "threshold_analysis_not_deployed": thr,
        "nongold_control_predicted_entities_in_final": sum(1 for c in all_controls if c["predicted_entity_in_final"]),
        "nongold_control_candidates_total": len(all_controls),
        "logits_file": {"path": "diagnostics/K2_PRETRAINED_seed101_mention_audit/candidate_span_logits.npz",
                        "sha256": sha(OUT / "candidate_span_logits.npz")},
        "instrumented_by": "k2_mention_decision_audit_phase0.py (reuses predict_r13 functions; parity-checked)",
    }
    (OUT / "gold_rows.json").write_text(json.dumps(all_gold, ensure_ascii=False), encoding="utf-8")
    (OUT / "control_rows.json").write_text(json.dumps(all_controls), encoding="utf-8")
    rec["gold_rows_sha256"] = sha(OUT / "gold_rows.json")
    rec["control_rows_sha256"] = sha(OUT / "control_rows.json")
    dst = HERE / "receipts" / "K2_SEED101_MENTION_DECISION_AUDIT_PHASE0_R13_V01.json"
    if dst.exists():
        raise SystemExit("refusing to overwrite receipt")
    dst.write_text(json.dumps(rec, indent=1, sort_keys=True), encoding="utf-8")
    print(json.dumps({k: rec[k] for k in ("gold_mentions", "gold_status_counts", "parity")}, indent=1))
    print("wrote", dst)


if __name__ == "__main__":
    main()
