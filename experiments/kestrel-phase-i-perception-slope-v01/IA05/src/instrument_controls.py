"""IA05 scorer and transformation controls on the locked continuity subset."""
from __future__ import annotations

import copy
import hashlib
import importlib.util
import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
PHASE0 = REL / "phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_subset16"
OUT = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\runs\IA05\controls")
CONTRACT = PHASE / "IA05/IA05-EXECUTION-CONTRACT-V01.json"
SCORER_PATH = REL / "phase0-capability-anatomy/score_r13_v04_phase0.py"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_scorer():
    spec = importlib.util.spec_from_file_location("r13_scorer_control_ia05", SCORER_PATH)
    if spec is None or spec.loader is None:
        raise RuntimeError("could not load accepted R13 scorer")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def canonical(value) -> str:
    return json.dumps(value, sort_keys=True, ensure_ascii=False, separators=(",", ":"))


def mention_clusters(doc: dict) -> dict[str, list[dict]]:
    out: dict[str, list[dict]] = {}
    for m in doc["mentions"]:
        cid = m.get("entity_cluster_id")
        if cid is not None:
            out.setdefault(cid, []).append(m)
    return out


def rename_ids(doc: dict) -> dict:
    out = copy.deepcopy(doc)
    ids = [c["entity_cluster_id"] for c in out["entity_clusters"]]
    mapping = {old: f"renamed-{len(ids)-i:04d}" for i, old in enumerate(ids)}
    for m in out["mentions"]:
        if m.get("entity_cluster_id") is not None:
            m["entity_cluster_id"] = mapping[m["entity_cluster_id"]]
    for c in out["entity_clusters"]:
        c["entity_cluster_id"] = mapping[c["entity_cluster_id"]]
    for u in out.get("unresolved_references", []):
        u["candidate_cluster_ids"] = [mapping[x] for x in u.get("candidate_cluster_ids", [])]
    for r in out["semantic_records"]:
        for p in r["participants"]:
            if p.get("entity_cluster_id") is not None:
                p["entity_cluster_id"] = mapping[p["entity_cluster_id"]]
            p["candidate_cluster_ids"] = [mapping[x] for x in p.get("candidate_cluster_ids", [])]
        a = r["attribution"]
        if a.get("attribution_entity_cluster_id") is not None:
            a["attribution_entity_cluster_id"] = mapping[a["attribution_entity_cluster_id"]]
        a["candidate_attribution_entity_cluster_ids"] = [mapping[x] for x in a.get("candidate_attribution_entity_cluster_ids", [])]
    return out


def merge_two_clusters(doc: dict) -> dict:
    out = copy.deepcopy(doc)
    clusters = list(mention_clusters(out))
    keep, drop = clusters[:2]
    for m in out["mentions"]:
        if m.get("entity_cluster_id") == drop:
            m["entity_cluster_id"] = keep
    for r in out["semantic_records"]:
        for p in r["participants"]:
            if p.get("entity_cluster_id") == drop:
                p["entity_cluster_id"] = keep
            p["candidate_cluster_ids"] = [keep if x == drop else x for x in p.get("candidate_cluster_ids", [])]
        a = r["attribution"]
        if a.get("attribution_entity_cluster_id") == drop:
            a["attribution_entity_cluster_id"] = keep
        a["candidate_attribution_entity_cluster_ids"] = [keep if x == drop else x for x in a.get("candidate_attribution_entity_cluster_ids", [])]
    for u in out.get("unresolved_references", []):
        u["candidate_cluster_ids"] = [keep if x == drop else x for x in u.get("candidate_cluster_ids", [])]
    by_id = {c["entity_cluster_id"]: c for c in out["entity_clusters"]}
    by_id[keep]["mention_ids"] = sorted(set(by_id[keep]["mention_ids"] + by_id[drop]["mention_ids"]))
    out["entity_clusters"] = [c for c in out["entity_clusters"] if c["entity_cluster_id"] != drop]
    return out


def split_one_mention(doc: dict) -> dict:
    out = copy.deepcopy(doc)
    groups = mention_clusters(out)
    old = next(k for k, v in groups.items() if len(v) >= 2)
    mention = groups[old][-1]
    new_id = "ia05-split-control"
    mention["entity_cluster_id"] = new_id
    mention_id = mention["mention_id"]
    for cluster in out["entity_clusters"]:
        if cluster["entity_cluster_id"] == old:
            cluster["mention_ids"] = [m for m in cluster["mention_ids"] if m != mention_id]
    out["entity_clusters"].append({"entity_cluster_id": new_id, "entity_type": mention["entity_type"],
                                    "mention_ids": [mention_id]})
    return out


def swap_directed_roles(doc: dict) -> dict:
    out = copy.deepcopy(doc)
    rec = next(r for r in out["semantic_records"] if r["directionality"] == "directed" and len(r["participants"]) == 2
               and r["participants"][0]["role"] != r["participants"][1]["role"])
    rec["participants"][0]["role"], rec["participants"][1]["role"] = rec["participants"][1]["role"], rec["participants"][0]["role"]
    return out


def add_extra_mention(doc: dict, text: str) -> dict:
    out = copy.deepcopy(doc)
    occupied = {(m["span"]["start_byte"], m["span"]["end_byte"]) for m in out["mentions"]}
    data = text.encode("utf-8")
    for match in re.finditer(r"\b[A-Za-z]{3,}\b", text):
        a = len(text[:match.start()].encode("utf-8"))
        b = a + len(match.group(0).encode("utf-8"))
        if (a, b) not in occupied:
            out["mentions"].append({"mention_id": "ia05-extra-control", "span": {"start_byte": a, "end_byte": b,
                "text": data[a:b].decode("utf-8")}, "mention_kind": "nominal", "entity_type": "person",
                "identity_status": "unresolved", "entity_cluster_id": None, "confidence": 1.0})
            return out
    raise RuntimeError("could not construct unmatched extra mention")


def replace_evidence(doc: dict, text: str) -> dict:
    out = copy.deepcopy(doc)
    rec = out["semantic_records"][0]
    accepted = {(s["start_byte"], s["end_byte"]) for alt in rec["evidence_alternatives"] for s in alt}
    data = text.encode("utf-8")
    for match in re.finditer(r"\b[A-Za-z]{3,}\b", text):
        a = len(text[:match.start()].encode("utf-8"))
        b = a + len(match.group(0).encode("utf-8"))
        if (a, b) not in accepted:
            rec["evidence_alternatives"] = [[{"start_byte": a, "end_byte": b, "text": data[a:b].decode("utf-8")}]]
            return out
    raise RuntimeError("could not construct incorrect evidence span")


def find_rows(inputs, targets, source, selected_ids):
    return [(x, y, s) for x, y, s in zip(inputs, targets, source, strict=True) if x["document_id"] in selected_ids]


def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite IA05 control artifacts: {OUT}")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract["status"] != "FROZEN_BEFORE_IA05_ORACLE_SCORING":
        raise RuntimeError("contract not frozen")
    scorer = load_scorer()
    inputs = read_jsonl(DATA / "input.jsonl")
    targets = read_jsonl(DATA / "targets.jsonl")
    source = read_jsonl(DATA / "source_map.jsonl")
    lock = json.loads((PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json").read_text(encoding="utf-8"))
    roots = set(lock["roots"])
    source_by_doc = {r["document_id"]: r for r in source}
    selected_ids = {d for d, m in source_by_doc.items() if m["counterfactual_root_id"] in roots}
    panel = find_rows(inputs, targets, source, selected_ids)
    if len(panel) != 64:
        raise RuntimeError(f"continuity panel has {len(panel)} documents, expected 64")

    all_gold_rows = []
    for x, y, s in panel:
        metric = scorer.metric_doc(x["text"], y, y)
        all_gold_rows.append({"document_id": x["document_id"], "family": s["family_id"],
                              "root": s["counterfactual_root_id"], "metrics": metric})
    ceiling = scorer.aggregate(all_gold_rows)
    if ceiling["mention_span_type"]["f1"] != 1.0 or ceiling["complete_record"]["f1"] != 1.0 or ceiling["complete_document_exact"] != 64:
        raise RuntimeError("all-gold ceiling did not reach exact scorer identity")

    def score_control(label, x, gold, pred):
        metrics = scorer.metric_doc(x["text"], gold, pred)
        return {"name": label, "document_id": x["document_id"], "schema_errors": metrics["schema_errors"],
                "mention_span_type": metrics["mention_span_type"], "coreference_pairwise": metrics["coreference_pairwise"],
                "complete_record": metrics["complete_record"], "complete_document_exact": metrics["complete_document_exact"],
                "false_merge_count": metrics["false_merge_count"], "role_reversal": metrics["role_reversal"],
                "evidence_set": metrics["evidence_set"]}

    by_doc = {x["document_id"]: (x, y, s) for x, y, s in panel}
    chosen = {}
    for x, y, s in panel:
        clusters = mention_clusters(y)
        if "rename" not in chosen and y["entity_clusters"]:
            chosen["rename"] = (x, y, s)
        if "merge" not in chosen and len(clusters) >= 2:
            chosen["merge"] = (x, y, s)
        if "split" not in chosen and any(len(v) >= 2 for v in clusters.values()):
            chosen["split"] = (x, y, s)
        if "role" not in chosen and any(r["directionality"] == "directed" and len(r["participants"]) == 2
                                         and r["participants"][0]["role"] != r["participants"][1]["role"]
                                         for r in y["semantic_records"]):
            chosen["role"] = (x, y, s)
        if "evidence" not in chosen and y["semantic_records"]:
            chosen["evidence"] = (x, y, s)
    required = {"rename", "merge", "split", "role", "evidence"}
    if not required.issubset(chosen):
        raise RuntimeError(f"continuity subset missing control fixtures: {required - set(chosen)}")

    outcomes = []
    x, y, _ = chosen["rename"]
    renamed = rename_ids(y)
    original_metric = scorer.metric_doc(x["text"], y, y)
    renamed_metric = scorer.metric_doc(x["text"], y, renamed)
    outcomes.append({"name": "consistent_entity_id_renaming", "document_id": x["document_id"],
                     "exact_metric_invariance": original_metric == renamed_metric,
                     "schema_errors": renamed_metric["schema_errors"],
                     "complete_record_exact": renamed_metric["complete_record"]["tp"] == len(y["semantic_records"]) and
                                              renamed_metric["complete_record"]["fp"] == 0 and renamed_metric["complete_record"]["fn"] == 0})

    for label, transform in (("incorrect_entity_merge", merge_two_clusters), ("incorrect_entity_split", split_one_mention),
                             ("incorrect_directed_role_reassignment", swap_directed_roles)):
        x, y, _ = chosen["merge" if label == "incorrect_entity_merge" else "split" if label == "incorrect_entity_split" else "role"]
        altered = transform(y)
        outcomes.append(score_control(label, x, y, altered))

    x, y, _ = chosen["extra"] if "extra" in chosen else panel[0]
    extra = add_extra_mention(y, x["text"])
    outcomes.append(score_control("unmatched_extra_mention", x, y, extra))
    x, y, _ = chosen["evidence"]
    wrong_evidence = replace_evidence(y, x["text"])
    outcomes.append(score_control("incorrect_evidence_selection", x, y, wrong_evidence))

    x, y, _ = panel[0]
    no_op = copy.deepcopy(y)
    unchanged = canonical(no_op) == canonical(y)
    no_op_scores_equal = scorer.metric_doc(x["text"], y, no_op) == scorer.metric_doc(x["text"], y, y)
    outcomes.append({"name": "no_op_oracle_hook", "document_id": x["document_id"],
                     "prediction_identical": unchanged, "score_identical": no_op_scores_equal})
    if not outcomes[0]["exact_metric_invariance"] or not all(outcomes[-1][k] for k in ("prediction_identical", "score_identical")):
        raise RuntimeError("identity renaming or no-op control failed")

    result = {"schema": "kestrel.ia05.instrument-controls.v1", "development_only": True,
              "contract_sha256": sha(CONTRACT), "scorer_sha256": sha(SCORER_PATH),
              "continuity_panel": {"documents": 64, "source_roots": 16, "gold_mentions": sum(len(y["mentions"]) for _, y, _ in panel),
                                   "lock_sha256": sha(PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json")},
              "all_gold_ceiling": ceiling, "controls": outcomes,
              "interpretation": "All-gold verifies scorer and assembly ceiling only; perturbations verify scorer sensitivity. No result is model capability evidence."}
    OUT.mkdir(parents=True, exist_ok=True)
    output = OUT / "IA05-INSTRUMENT-CONTROLS.json"
    output.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(output), "sha256": sha(output), "ceiling_complete_documents": ceiling["complete_document_exact"],
                      "controls": [{"name": c["name"], "schema_errors": c.get("schema_errors", []),
                                    "complete_document_exact": c.get("complete_document_exact"),
                                    "invariant": c.get("exact_metric_invariance", c.get("score_identical"))} for c in outcomes]}, sort_keys=True))


if __name__ == "__main__":
    main()
