"""Build the frozen N1-R identity oracle from aligned mention identity fields only."""
from __future__ import annotations

import gzip
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
DATA = REL / "pilot/dataset-r13-unique-train-full-dev/dev"
PAIR_DIR = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\predictions\IA04-V2\attempt-003")
NATIVE_ROOT = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\runs\IA04\inference\dev\IA04-V2")
OUTPUT = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\partitions\n1r-attempt-001")
CONTRACT = II02 / "II02-EXECUTION-CONTRACT-V01.json"
PAIR_MANIFEST = PAIR_DIR / "II01-NATIVE-PAIR-SCORE-MANIFEST.json"
SEEDS = (101, 202, 303)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path):
    with path.open("r", encoding="utf-8") as f:
        for line in f:
            if line.strip():
                yield json.loads(line)


def target_identity_mentions(row: dict) -> list[dict]:
    """Project only the target mention fields allowed by the frozen contract."""
    out = []
    for mention in row["mentions"]:
        span = mention["span"]
        out.append({
            "start_byte": int(span["start_byte"]),
            "end_byte": int(span["end_byte"]),
            "identity_status": mention["identity_status"],
            "entity_cluster_id": mention.get("entity_cluster_id"),
        })
    return out


def assert_contract(contract: dict) -> None:
    if sha(Path(__file__)) != contract["scripts"]["partition_builder_sha256"]:
        raise RuntimeError("partition builder differs from frozen II02 contract")
    for name, key in (("input_path", "input_sha256"), ("targets_path", "targets_sha256"),
                      ("source_map_path", "source_map_sha256")):
        item = contract["locked_dev_files"]
        if sha(Path(item[name])) != item[key]:
            raise RuntimeError(f"locked DEV file changed: {name}")
    if sha(PAIR_MANIFEST) != contract["parent"]["pair_score_manifest_sha256"]:
        raise RuntimeError("locked pair-score manifest changed")
    manifest = json.loads(PAIR_MANIFEST.read_text(encoding="utf-8"))
    for seed in SEEDS:
        spec = manifest["per_seed"][str(seed)]
        path = Path(spec["pair_output_path"])
        if path.stat().st_size != spec["pair_output_bytes"] or sha(path) != spec["pair_output_sha256"]:
            raise RuntimeError(f"locked pair-score file changed: seed {seed}")
        native = NATIVE_ROOT / f"seed-{seed}" / "dev-predictions.jsonl"
        if sha(native) != contract["parent"]["ia04_v2_native_prediction_sha256"][str(seed)]:
            raise RuntimeError(f"locked native prediction changed: seed {seed}")


def span_key(span: dict) -> tuple[int, int]:
    return int(span["start_byte"]), int(span["end_byte"])


def build_document(input_row: dict, gold_row: dict, native_row: dict, pair_row: dict, seed: int) -> tuple[dict, dict]:
    doc = input_row["document_id"]
    if not (doc == gold_row["document_id"] == native_row["document_id"] == pair_row["document_id"]):
        raise RuntimeError(f"document ordering mismatch seed={seed} doc={doc}")
    native = native_row["prediction"]["mentions"]
    pair_mentions = pair_row["mentions"]
    if len(native) != len(pair_mentions) or len(pair_mentions) != pair_row["mention_count"]:
        raise RuntimeError(f"native/pair occurrence count mismatch seed={seed} doc={doc}")
    for i, (m, p) in enumerate(zip(native, pair_mentions, strict=True)):
        if (m["mention_id"] != p["mention_id"] or span_key(m["span"]) != span_key(p["span"])
                or m["identity_status"] != p["identity_status"]
                or m.get("entity_cluster_id") != p.get("cluster_id")
                or m["entity_type"] != p["type"]):
            raise RuntimeError(f"native/pair occurrence mismatch seed={seed} doc={doc} idx={i}")

    gold_mentions = target_identity_mentions(gold_row)
    gold_by_span: dict[tuple[int, int], list[dict]] = defaultdict(list)
    for mention in gold_mentions:
        gold_by_span[(mention["start_byte"], mention["end_byte"])].append(mention)
    native_by_span: dict[tuple[int, int], list[int]] = defaultdict(list)
    for i, mention in enumerate(native):
        native_by_span[span_key(mention["span"])].append(i)

    resolved = [i for i, m in enumerate(native) if m["identity_status"] == "resolved"]
    eligibility: dict[int, str] = {}
    reason: Counter = Counter()
    for i in resolved:
        span = span_key(native[i]["span"])
        gmatches = gold_by_span.get(span, [])
        nmatches = native_by_span.get(span, [])
        if len(gmatches) != 1 or len(nmatches) != 1:
            reason["ambiguous_alignment"] += 1
        elif gmatches[0]["identity_status"] != "resolved" or not gmatches[0]["entity_cluster_id"]:
            reason["aligned_gold_unresolved"] += 1
        else:
            eligibility[i] = str(gmatches[0]["entity_cluster_id"])
            reason["eligible_resolved"] += 1
    unmatched = len(resolved) - len(eligibility) - reason["ambiguous_alignment"] - reason["aligned_gold_unresolved"]
    reason["unmatched_native_resolved"] = unmatched
    all_gold_resolved = sum(1 for g in gold_mentions if g["identity_status"] == "resolved" and g["entity_cluster_id"])
    gold_resolved_aligned = sum(1 for i, g in enumerate(gold_mentions)
                                if g["identity_status"] == "resolved" and g["entity_cluster_id"]
                                and len(gold_by_span[(g["start_byte"], g["end_byte"])]) == 1
                                and len(native_by_span.get((g["start_byte"], g["end_byte"]), [])) == 1
                                and native[native_by_span[(g["start_byte"], g["end_byte"])][0]]["identity_status"] == "resolved")
    parts = {}
    for policy in ("singleton", "preserve_native_ineligible"):
        labels = []
        native_unmatched_label: dict[str, str] = {}
        for i in resolved:
            if i in eligibility:
                label = "gold:" + eligibility[i]
            elif policy == "singleton":
                label = f"ineligible-singleton:{i}"
            else:
                old = str(pair_mentions[i].get("cluster_id") or f"missing-cluster:{i}")
                label = native_unmatched_label.setdefault(old, "ineligible-native:" + old)
            labels.append(label)
        parts[policy] = {"document_id": doc, "seed": seed,
                         "resolved_mention_indices": resolved, "partition_labels": labels}
    audit = {"document_id": doc, "seed": seed, "native_mentions": len(native),
             "gold_mentions": len(gold_mentions), "native_resolved": len(resolved),
             "gold_resolved_mentions": all_gold_resolved,
             "gold_resolved_occurrences_aligned": gold_resolved_aligned,
             "eligible_resolved_occurrences": len(eligibility),
             "eligibility_reasons": dict(sorted(reason.items())),
             "eligible_gold_cluster_count": len(set(eligibility.values()))}
    return parts, audit


def main() -> None:
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    assert_contract(contract)
    if OUTPUT.exists() and any(OUTPUT.iterdir()):
        raise FileExistsError(f"refusing to overwrite existing N1-R attempt: {OUTPUT}")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    pair_manifest = json.loads(PAIR_MANIFEST.read_text(encoding="utf-8"))
    all_stats = {}
    for seed in SEEDS:
        pair_path = PAIR_DIR / f"seed-{seed}-pairwise.jsonl.gz"
        native_path = NATIVE_ROOT / f"seed-{seed}" / "dev-predictions.jsonl"
        paths = {
            "singleton": OUTPUT / f"seed-{seed}-n1r-singleton.jsonl",
            "preserve_native_ineligible": OUTPUT / f"seed-{seed}-n1r-preserve.jsonl",
        }
        writers = {key: path.open("x", encoding="utf-8", newline="\n") for key, path in paths.items()}
        totals: Counter = Counter()
        audit_path = OUTPUT / f"seed-{seed}-alignment-audit.jsonl"
        try:
            with gzip.open(pair_path, "rt", encoding="utf-8") as pf, native_path.open("r", encoding="utf-8") as nf, \
                    (DATA / "input.jsonl").open("r", encoding="utf-8") as inf, \
                    (DATA / "targets.jsonl").open("r", encoding="utf-8") as gf, \
                    audit_path.open("x", encoding="utf-8", newline="\n") as af:
                count = 0
                for lines in zip(inf, gf, nf, pf, strict=True):
                    x, g, n, p = (json.loads(line) for line in lines)
                    parts, audit = build_document(x, g, n, p, seed)
                    for policy, part in parts.items():
                        writers[policy].write(json.dumps(part, separators=(",", ":")) + "\n")
                    af.write(json.dumps(audit, separators=(",", ":")) + "\n")
                    count += 1
                    totals.update({"documents": 1, "native_mentions": audit["native_mentions"],
                                   "gold_mentions": audit["gold_mentions"], "native_resolved": audit["native_resolved"],
                                   "gold_resolved_mentions": audit["gold_resolved_mentions"],
                                   "gold_resolved_occurrences_aligned": audit["gold_resolved_occurrences_aligned"],
                                   "eligible_resolved_occurrences": audit["eligible_resolved_occurrences"]})
                    for key, value in audit["eligibility_reasons"].items():
                        totals["reason_" + key] += value
                if count != 640:
                    raise RuntimeError(f"seed {seed}: expected 640 documents, found {count}")
        finally:
            for writer in writers.values():
                writer.close()
        all_stats[str(seed)] = {
            "documents": count,
            "totals": dict(sorted(totals.items())),
            "audit_path": str(audit_path), "audit_sha256": sha(audit_path), "audit_bytes": audit_path.stat().st_size,
            "partition_files": {key: {"path": str(path), "sha256": sha(path), "bytes": path.stat().st_size}
                                for key, path in paths.items()},
        }
    result = {
        "schema": "kestrel.ii02.n1r-partition-manifest.v1", "status": "oracle_partitions_committed",
        "execution_contract_sha256": sha(CONTRACT), "partition_builder_sha256": sha(Path(__file__)),
        "pair_score_manifest_sha256": sha(PAIR_MANIFEST), "target_file_sha256": contract["locked_dev_files"]["targets_sha256"],
        "target_fields_consumed": ["mentions[].span.start_byte", "mentions[].span.end_byte",
                                    "mentions[].identity_status", "mentions[].entity_cluster_id"],
        "semantic_records_accessed": False, "gold_record_fields_accessed": False,
        "threshold_or_model_changes": False, "optimizer_updates": 0, "encoder_forwards": 0,
        "policies": ["singleton", "preserve_native_ineligible"], "per_seed": all_stats,
    }
    manifest = OUTPUT / "II02-N1R-PARTITION-MANIFEST-V01.json"
    manifest.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "manifest": str(manifest), "sha256": sha(manifest),
                      "per_seed": all_stats}, sort_keys=True))


if __name__ == "__main__":
    main()
