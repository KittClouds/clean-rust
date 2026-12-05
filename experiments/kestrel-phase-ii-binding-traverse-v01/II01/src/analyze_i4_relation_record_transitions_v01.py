"""Identify relation-base gold records newly matched or lost under I4.

Uses only hash-locked predictions, the accepted R13 scorer's record_base identity,
and already exposed DEV labels. No model execution occurs.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
DATA = REL / "pilot/dataset-r13-unique-train-full-dev/dev"
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
IA04 = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01/runs/IA04/inference/dev/IA04-V2")
IIHEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01/runs/II01")
I4DIR = IIHEAVY / "predictions/I4/attempt-001"
MANIFEST = I4DIR / "II01-I4-DOWNSTREAM-MANIFEST.json"
SCORE = IIHEAVY / "scores/II01-I4-DOWNSTREAM-COMPARISON-V03.json"
LOCK = II01 / "II01-I4-DOWNSTREAM-SCORING-CONTRACT-V03.json"
SCORER_PATH = REL / "pilot/score_r13_v02.py"
OUT = II01 / "II01-I4-RELATION-RECORD-TRANSITIONS-V01.json"
SEEDS = (101, 202, 303)
EXPECTED = {
    101: ("6d4185409de60d496ae3b9f1db81e84cb5dd5a926119b263e14ec5760b20e11b", "414459e5c131e9959b84ae53080b595dcea4738205ec41329d2aba8e00617918"),
    202: ("f9d4cc386501abea3ee8ac058a5c66e81dc70f4ababd2356036cfb9fe3f88bdc", "96050bfd5b315a2c96bf8a55f1c5b60e53a3448f9827e5e2dee6921ff1212e05"),
    303: ("3cef8ead11ceb5f52de1014fa6873c0f865d9ceb09da9be4b8cceea1a0262906", "50020caa8a50b56d7ceab05623f20f7b3d67d7f65b6872c62dd37a762b51d6c2"),
}

def sha(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

def rows(p: Path) -> list[dict]:
    return [json.loads(line) for line in p.read_text(encoding="utf-8").splitlines() if line]

def load_scorer():
    spec = importlib.util.spec_from_file_location("r13_scorer_i4_relation_transitions", SCORER_PATH)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load accepted R13 scorer")
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod

def base_groups(scorer, doc: dict) -> dict[tuple, list[int]]:
    out: dict[tuple, list[int]] = defaultdict(list)
    for i, rec in enumerate(doc.get("semantic_records", [])):
        out[scorer.record_base(doc, rec)].append(i)
    return out

def desc(gold: dict, rec: dict, group_ids: list[str]) -> dict:
    members = {c["entity_cluster_id"]: c.get("mention_ids", []) for c in gold.get("entity_clusters", [])}
    mention_by_id = {m["mention_id"]: m for m in gold.get("mentions", [])}
    participants = []
    for p in rec.get("participants", []):
        cid = p.get("entity_cluster_id")
        spans = []
        if cid is not None:
            for mid in members.get(cid, []):
                m = mention_by_id.get(mid)
                if m:
                    s = m["span"]
                    spans.append({"start_byte": s["start_byte"], "end_byte": s["end_byte"], "text": s["text"]})
        participants.append({"role": p.get("role"), "identity_cluster_id": cid,
                             "identity_mentions": spans, "resolution_status": p.get("resolution_status")})
    return {"gold_record_id_equivalence_class": group_ids,
            "record_kind": rec.get("record_kind"), "predicate": rec.get("predicate"),
            "directionality": rec.get("directionality"), "participants": participants,
            "ambiguous_duplicate_base": len(group_ids) > 1}

def main() -> None:
    if OUT.exists():
        raise FileExistsError(f"refusing to overwrite {OUT}")
    lock = json.loads(LOCK.read_text(encoding="utf-8"))
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    if sha(MANIFEST) != lock["i4_prediction_manifest_sha256"]:
        raise RuntimeError("I4 manifest lock mismatch")
    for path_s, expected in lock["verified_inputs"].items():
        if sha(Path(path_s)) != expected:
            raise RuntimeError(f"scoring-contract input mismatch: {path_s}")
    target_path = DATA / "targets.jsonl"
    if sha(target_path) != lock["target_sha256"]:
        raise RuntimeError("R13 target hash mismatch")
    inputs = rows(DATA / "input.jsonl")
    targets = rows(target_path)
    sources = rows(DATA / "source_map.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == 640):
        raise RuntimeError("expected 640 DEV rows")
    ids = [r["document_id"] for r in inputs]
    if ids != [r["document_id"] for r in targets] or ids != [r["document_id"] for r in sources]:
        raise RuntimeError("DEV row alignment mismatch")
    if sha(SCORE) == "":
        raise RuntimeError("unreachable score identity check")
    scorer = load_scorer()
    source_by_doc = {r["document_id"]: r for r in sources}
    target_by_doc = {r["document_id"]: r for r in targets}
    result = {"schema": "kestrel.ii01.i4-relation-record-transitions.v1",
              "status": "developmental_posthoc_diagnostic_complete", "development_only": True,
              "qualification": False, "labels_previously_exposed": True, "no_model_execution": True,
              "population": {"documents": 640, "roots": 160, "gold_records_per_seed": 1200,
                             "families": 8, "seeds": list(SEEDS), "seed_repeats": True},
              "method": "For each document, use the accepted scorer record_base signature and multiset intersection. Compare gold record IDs matched at the relation-base level by I0_NATIVE and I4_EXACT. Duplicate gold records sharing an identical base are reported as one equivalence class, not assigned an arbitrary unique repair.",
              "inputs": {"target_sha256": sha(target_path), "input_sha256": sha(DATA / "input.jsonl"),
                         "source_map_sha256": sha(DATA / "source_map.jsonl"),
                         "scorer_sha256": sha(SCORER_PATH), "score_sha256": sha(SCORE),
                         "i4_manifest_sha256": sha(MANIFEST)},
              "per_seed": {}, "gained": [], "lost": [],
              "limitations": ["DEV labels and I4 were previously exposed; this is descriptive and not confirmatory.",
                              "Relation-base matching excludes polarity, modality, attribution, temporal fields and evidence; it is not exact complete-record correctness.",
                              "Duplicate records with identical base signatures cannot be uniquely attributed; they are preserved as equivalence classes."]}
    for seed in SEEDS:
        native_path = IA04 / f"seed-{seed}/dev-predictions.jsonl"
        i4_path = I4DIR / f"seed-{seed}-i4-predictions.jsonl"
        if sha(native_path) != EXPECTED[seed][0] or sha(i4_path) != EXPECTED[seed][1]:
            raise RuntimeError(f"prediction hash mismatch seed {seed}")
        if sha(i4_path) != manifest["per_seed"][str(seed)]["i4_prediction_sha256"]:
            raise RuntimeError(f"manifest hash mismatch seed {seed}")
        native = {r["document_id"]: r["prediction"] for r in rows(native_path)}
        i4 = {r["document_id"]: r["prediction"] for r in rows(i4_path)}
        if set(native) != set(ids) or set(i4) != set(ids):
            raise RuntimeError(f"prediction document set mismatch seed {seed}")
        seed_stat = {"gained_base_matches": Counter(), "lost_base_matches": Counter(),
                     "gained_gold_record_ids": 0, "lost_gold_record_ids": 0}
        for doc in ids:
            gold = target_by_doc[doc]
            gg = base_groups(scorer, gold)
            n0 = base_groups(scorer, native[doc])
            i4g = base_groups(scorer, i4[doc])
            for sig in set(gg) | set(n0) | set(i4g):
                gold_idx = gg.get(sig, [])
                n0_count = min(len(gold_idx), len(n0.get(sig, [])))
                i4_count = min(len(gold_idx), len(i4g.get(sig, [])))
                if i4_count > n0_count:
                    newly = gold_idx[n0_count:i4_count]
                    seed_stat["gained_base_matches"][gold["semantic_records"][newly[0]]["directionality"]] += len(newly)
                    seed_stat["gained_gold_record_ids"] += len(newly)
                    group_ids = [gold["semantic_records"][gi].get("record_id") for gi in gold_idx]
                    for gi in newly:
                        result["gained"].append({"seed": seed, "document_id": doc,
                            "family": source_by_doc[doc].get("family_id"),
                            "root": source_by_doc[doc].get("counterfactual_root_id"),
                            **desc(gold, gold["semantic_records"][gi], group_ids)})
                elif n0_count > i4_count:
                    lost = gold_idx[i4_count:n0_count]
                    seed_stat["lost_base_matches"][gold["semantic_records"][lost[0]]["directionality"]] += len(lost)
                    seed_stat["lost_gold_record_ids"] += len(lost)
                    group_ids = [gold["semantic_records"][gi].get("record_id") for gi in gold_idx]
                    for gi in lost:
                        result["lost"].append({"seed": seed, "document_id": doc,
                            "family": source_by_doc[doc].get("family_id"),
                            "root": source_by_doc[doc].get("counterfactual_root_id"),
                            **desc(gold, gold["semantic_records"][gi], group_ids)})
        score = json.loads(SCORE.read_text(encoding="utf-8"))
        authoritative = score["per_seed"][str(seed)]
        result["per_seed"][str(seed)] = {
            "gained_base_matches_by_directionality": dict(seed_stat["gained_base_matches"]),
            "lost_base_matches_by_directionality": dict(seed_stat["lost_base_matches"]),
            "gained_gold_record_ids_or_duplicate_equivalence_instances": seed_stat["gained_gold_record_ids"],
            "lost_gold_record_ids_or_duplicate_equivalence_instances": seed_stat["lost_gold_record_ids"],
            "directed_tp_I0_to_I4": [authoritative["I0_NATIVE"]["relation_directed"]["tp"], authoritative["I4_EXACT"]["relation_directed"]["tp"]],
            "complete_record_tp_I0_to_I4": [authoritative["I0_NATIVE"]["complete_record"]["tp"], authoritative["I4_EXACT"]["complete_record"]["tp"]],
        }
    OUT.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "output": str(OUT), "sha256": sha(OUT),
                      "per_seed": result["per_seed"], "gained": result["gained"], "lost": result["lost"]}, sort_keys=True))

if __name__ == "__main__":
    main()
