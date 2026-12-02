#!/usr/bin/env python3
"""Materialize ONLY the pre-registered VALIDATION partition (buckets 60..79) for single-shot evaluation.
Strictly matches experiments/phoenix-contextual-retrieval-00/build_proposals_and_partitions.py.
NEVER stores, prints, scores, or inspects HELD_OUT (buckets 80..99) queries or qrels."""
from __future__ import annotations

import hashlib
import json
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
IT0_ARTIFACTS = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts"
IT2_DIR = Path(__file__).resolve().parent
PREREG_PATH = IT2_DIR / "VALIDATION_PREREGISTRATION.json"
PREREG_SHA_PATH = IT2_DIR / "VALIDATION_PREREGISTRATION.sha256"
OUT_PATH = IT2_DIR / "cache" / "validation_queries_and_qrels.json"

PARTITION_SALT = "PHOENIX-CTX-RET-00"
SELECTED_CORPORA = ("arguana", "quora", "trec-covid", "scidocs")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(4 * 1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def normalize_query_text(text: str) -> str:
    return " ".join(text.lower().split())


def assign_partition(dataset: str, norm_query_text: str) -> str:
    raw = f"{PARTITION_SALT}|Q|{dataset}|{norm_query_text}".encode("utf-8")
    bucket = int.from_bytes(hashlib.sha256(raw).digest()[:8], "big") % 100
    if bucket < 60:
        return "DEVELOPMENT"
    if bucket < 80:
        return "VALIDATION"
    return "HELD_OUT"


def main() -> int:
    # 1. Verify pre-registration record exists and matches sealed hash BEFORE touching VALIDATION
    if not PREREG_PATH.is_file() or not PREREG_SHA_PATH.is_file():
        raise RuntimeError("Missing VALIDATION_PREREGISTRATION.json or .sha256; cannot open VALIDATION.")
    expected_prereg_sha = PREREG_SHA_PATH.read_text(encoding="utf-8").strip().split()[0]
    actual_prereg_sha = sha256_file(PREREG_PATH)
    if actual_prereg_sha != expected_prereg_sha:
        raise RuntimeError(f"Pre-registration SHA mismatch: {actual_prereg_sha} != {expected_prereg_sha}")

    manifest = json.loads((IT0_ARTIFACTS / "partition_manifest.json").read_text(encoding="utf-8"))
    dev_cohort = json.loads((IT0_ARTIFACTS / "dev_queries_and_qrels.json").read_text(encoding="utf-8"))

    val_datasets: dict[str, dict] = {}
    total_val_queries = 0
    total_val_judged = 0

    for ds_name in SELECTED_CORPORA:
        meta = manifest["selected_corpora"][ds_name]
        corpus_path = Path(meta["corpus_path"])
        queries_path = Path(meta["queries_path"])

        # Verify source SHA-256 integrity against frozen partition_manifest.json
        if sha256_file(corpus_path) != meta["corpus_sha256"]:
            raise RuntimeError(f"{ds_name}: corpus SHA-256 mismatch")
        if sha256_file(queries_path) != meta["queries_sha256"]:
            raise RuntimeError(f"{ds_name}: queries SHA-256 mismatch")
        for qf in meta["qrels_files"]:
            if sha256_file(Path(qf["path"])) != qf["sha256"]:
                raise RuntimeError(f"{ds_name}: qrels SHA-256 mismatch on {qf['path']}")

        dev_qids = {q["query_id"] for q in dev_cohort["datasets"][ds_name]["queries"]}
        dev_norms = {normalize_query_text(q["text"]) for q in dev_cohort["datasets"][ds_name]["queries"]}

        val_queries_raw: list[dict] = []
        val_qids: set[str] = set()
        val_norms: set[str] = set()

        with queries_path.open("r", encoding="utf-8") as f:
            for line in f:
                if not line.strip():
                    continue
                row = json.loads(line)
                qid = str(row["_id"])
                qtext = str(row.get("text", ""))
                norm = normalize_query_text(qtext)
                split = assign_partition(ds_name, norm)
                if split == "VALIDATION":
                    val_queries_raw.append({"query_id": qid, "text": qtext})
                    val_qids.add(qid)
                    val_norms.add(norm)
                # DEVELOPMENT and HELD_OUT rows are immediately discarded without storing or reading qrels

        expected_val_cnt = meta["partition_query_counts"]["VALIDATION"]
        if len(val_queries_raw) != expected_val_cnt:
            raise RuntimeError(
                f"{ds_name}: expected {expected_val_cnt} VALIDATION queries, got {len(val_queries_raw)}"
            )
        if val_qids & dev_qids:
            raise RuntimeError(f"{ds_name}: query_id overlap between DEVELOPMENT and VALIDATION")
        if val_norms & dev_norms:
            raise RuntimeError(f"{ds_name}: normalized text overlap between DEVELOPMENT and VALIDATION")

        # Read qrels ONLY for VALIDATION query IDs; HELD_OUT and DEVELOPMENT qrels are skipped
        val_qrels_map: dict[str, dict[str, int]] = defaultdict(dict)
        for qf in meta["qrels_files"]:
            qp = Path(qf["path"])
            with qp.open("r", encoding="utf-8-sig") as f:
                header = f.readline().rstrip("\r\n").split("\t")
                if header[:3] != ["query-id", "corpus-id", "score"]:
                    raise RuntimeError(f"Unexpected qrels header in {qp}: {header}")
                for line in f:
                    if not line.strip():
                        continue
                    parts = line.rstrip("\r\n").split("\t")
                    qid, doc_id, score_str = parts[0], parts[1], parts[2]
                    if qid not in val_qids:
                        continue
                    score = int(float(score_str))
                    if score > 0:
                        prev = val_qrels_map[qid].get(doc_id, 0)
                        if score > prev:
                            val_qrels_map[qid][doc_id] = score

        judged_queries = []
        for q in val_queries_raw:
            rel_docs = val_qrels_map.get(q["query_id"])
            if rel_docs:
                judged_queries.append(
                    {
                        "query_id": q["query_id"],
                        "text": q["text"],
                        "relevant_docs": rel_docs,
                    }
                )

        total_val_queries += len(val_queries_raw)
        total_val_judged += len(judged_queries)
        val_datasets[ds_name] = {
            "corpus_path": str(corpus_path),
            "corpus_records": meta["corpus_records"],
            "validation_total_queries_in_partition": len(val_queries_raw),
            "validation_judged_positive_queries": len(judged_queries),
            "validation_positive_qrel_pairs": sum(len(q["relevant_docs"]) for q in judged_queries),
            "queries": judged_queries,
        }
        print(
            f"  VALIDATION {ds_name:10s}: partition_queries={len(val_queries_raw):4d}, "
            f"judged_positive={len(judged_queries):4d}, pos_qrel_pairs={val_datasets[ds_name]['validation_positive_qrel_pairs']:5d}"
        )

    out_doc = {
        "schema": "phoenix.contextual_retrieval_02.validation_cohort/v1",
        "materialized_at_utc": datetime.now(timezone.utc).isoformat(),
        "preregistration_sha256": actual_prereg_sha,
        "held_out_opened": False,
        "total_validation_partition_queries": total_val_queries,
        "total_validation_judged_positive_queries": total_val_judged,
        "datasets": val_datasets,
    }
    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUT_PATH.write_text(json.dumps(out_doc), encoding="utf-8")
    print(f"Wrote {OUT_PATH} (total_judged_validation_queries={total_val_judged}; HELD_OUT untouched).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
