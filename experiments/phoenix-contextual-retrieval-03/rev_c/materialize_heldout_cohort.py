#!/usr/bin/env python3
"""Materialize ONLY the preregistered HELD_OUT partition (buckets 80..99) for single-shot
confirmation of frozen It3_RevC. Verifies HELDOUT_PREREGISTRATION.sha256, all BEIR source
SHA-256 hashes, and zero overlap against BOTH DEVELOPMENT and VALIDATION before writing."""
from __future__ import annotations

import hashlib
import json
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
IT0_ARTIFACTS = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts"
IT2_DIR = ROOT / "experiments" / "phoenix-contextual-retrieval-02"
REVC_DIR = Path(__file__).resolve().parent
PREREG_PATH = REVC_DIR / "HELDOUT_PREREGISTRATION.json"
PREREG_SHA_PATH = REVC_DIR / "HELDOUT_PREREGISTRATION.sha256"
OUT_PATH = REVC_DIR / "cache" / "heldout_queries_and_qrels.json"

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
    # 1. Verify immutable preregistration seal BEFORE touching HELD_OUT
    if not PREREG_PATH.is_file() or not PREREG_SHA_PATH.is_file():
        raise RuntimeError("Missing HELDOUT_PREREGISTRATION.json or .sha256; cannot open HELD_OUT.")
    expected_prereg_sha = PREREG_SHA_PATH.read_text(encoding="utf-8").strip().split()[0]
    actual_prereg_sha = sha256_file(PREREG_PATH)
    if actual_prereg_sha != expected_prereg_sha:
        raise RuntimeError(f"Preregistration SHA mismatch: {actual_prereg_sha} != {expected_prereg_sha}")

    manifest = json.loads((IT0_ARTIFACTS / "partition_manifest.json").read_text(encoding="utf-8"))
    dev_cohort = json.loads((IT0_ARTIFACTS / "dev_queries_and_qrels.json").read_text(encoding="utf-8"))
    val_cohort = json.loads((IT2_DIR / "cache" / "validation_queries_and_qrels.json").read_text(encoding="utf-8"))

    ho_datasets: dict[str, dict] = {}
    total_ho_queries = 0
    total_ho_judged = 0

    for ds_name in SELECTED_CORPORA:
        meta = manifest["selected_corpora"][ds_name]
        corpus_path = Path(meta["corpus_path"])
        queries_path = Path(meta["queries_path"])

        if sha256_file(corpus_path) != meta["corpus_sha256"]:
            raise RuntimeError(f"{ds_name}: corpus SHA-256 mismatch")
        if sha256_file(queries_path) != meta["queries_sha256"]:
            raise RuntimeError(f"{ds_name}: queries SHA-256 mismatch")
        for qf in meta["qrels_files"]:
            if sha256_file(Path(qf["path"])) != qf["sha256"]:
                raise RuntimeError(f"{ds_name}: qrels SHA-256 mismatch on {qf['path']}")

        dev_qids = {q["query_id"] for q in dev_cohort["datasets"][ds_name]["queries"]}
        dev_norms = {normalize_query_text(q["text"]) for q in dev_cohort["datasets"][ds_name]["queries"]}
        val_qids = {q["query_id"] for q in val_cohort["datasets"][ds_name]["queries"]}
        val_norms = {normalize_query_text(q["text"]) for q in val_cohort["datasets"][ds_name]["queries"]}

        ho_queries_raw: list[dict] = []
        ho_qids: set[str] = set()
        ho_norms: set[str] = set()

        with queries_path.open("r", encoding="utf-8") as f:
            for line in f:
                if not line.strip():
                    continue
                row = json.loads(line)
                qid = str(row["_id"])
                qtext = str(row.get("text", ""))
                norm = normalize_query_text(qtext)
                split = assign_partition(ds_name, norm)
                if split == "HELD_OUT":
                    ho_queries_raw.append({"query_id": qid, "text": qtext})
                    ho_qids.add(qid)
                    ho_norms.add(norm)

        expected_ho_cnt = meta["partition_query_counts"]["HELD_OUT"]
        if len(ho_queries_raw) != expected_ho_cnt:
            raise RuntimeError(f"{ds_name}: expected {expected_ho_cnt} HELD_OUT queries, got {len(ho_queries_raw)}")
        if ho_qids & dev_qids or ho_norms & dev_norms:
            raise RuntimeError(f"{ds_name}: leakage between DEVELOPMENT and HELD_OUT!")
        if ho_qids & val_qids or ho_norms & val_norms:
            raise RuntimeError(f"{ds_name}: leakage between VALIDATION and HELD_OUT!")

        ho_qrels_map: dict[str, dict[str, int]] = defaultdict(dict)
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
                    if qid not in ho_qids:
                        continue
                    score = int(float(score_str))
                    if score > 0:
                        prev = ho_qrels_map[qid].get(doc_id, 0)
                        if score > prev:
                            ho_qrels_map[qid][doc_id] = score

        judged_queries = []
        for q in ho_queries_raw:
            rel_docs = ho_qrels_map.get(q["query_id"])
            if rel_docs:
                judged_queries.append(
                    {
                        "query_id": q["query_id"],
                        "text": q["text"],
                        "relevant_docs": rel_docs,
                    }
                )

        total_ho_queries += len(ho_queries_raw)
        total_ho_judged += len(judged_queries)
        ho_datasets[ds_name] = {
            "corpus_path": str(corpus_path),
            "corpus_records": meta["corpus_records"],
            "held_out_total_queries_in_partition": len(ho_queries_raw),
            "held_out_judged_positive_queries": len(judged_queries),
            "held_out_positive_qrel_pairs": sum(len(q["relevant_docs"]) for q in judged_queries),
            "queries": judged_queries,
        }
        print(
            f"  HELD_OUT {ds_name:10s}: partition_queries={len(ho_queries_raw):4d}, "
            f"judged_positive={len(judged_queries):4d}, pos_qrel_pairs={ho_datasets[ds_name]['held_out_positive_qrel_pairs']:5d}"
        )

    out_doc = {
        "schema": "phoenix.contextual_retrieval_03.heldout_cohort/v1",
        "materialized_at_utc": datetime.now(timezone.utc).isoformat(),
        "preregistration_sha256": actual_prereg_sha,
        "zero_overlap_verified_vs_dev_and_validation": True,
        "total_heldout_partition_queries": total_ho_queries,
        "total_heldout_judged_positive_queries": total_ho_judged,
        "datasets": ho_datasets,
    }
    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUT_PATH.write_text(json.dumps(out_doc), encoding="utf-8")
    print(f"Wrote {OUT_PATH} (total_judged_heldout_queries={total_ho_judged}).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
