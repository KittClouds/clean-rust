"""Exact, document-bounded 8-token overlap and source-integrity audit."""
from __future__ import annotations

import hashlib
import gzip
import json
import re
import sqlite3
import struct
import tempfile
import time
import unicodedata
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent.parent
MANIFEST_PATH = HERE / "SOURCE-MANIFEST-V01.json.gz"
NGRAM = 8
BATCH = 8192
TOKEN_RE = re.compile(r"[^\W_]+", re.UNICODE)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def tokens(text: str) -> list[str]:
    text = unicodedata.normalize("NFKC", text).casefold()
    return TOKEN_RE.findall(text)


def groups_and_integrity(manifest: dict[str, Any]) -> tuple[dict[str, set[str]], list[dict[str, Any]], dict[str, Any]]:
    lineage: dict[str, set[str]] = defaultdict(set)
    errors: list[dict[str, Any]] = []
    per_register: dict[str, dict[str, int]] = defaultdict(lambda: {"items": 0, "dev_bytes": 0, "confirm_bytes": 0})
    corpus_cache: dict[Path, bytes] = {}
    for item in manifest["items"]:
        split = item.get("split")
        group = item.get("split_group")
        if split not in {"dev", "confirm"} or not group:
            errors.append({"item_id": item.get("item_id"), "error": "MISSING_OR_INVALID_SPLIT_BINDING"})
            continue
        lineage[group].add(split)
        register = item["register"]
        per_register[register]["items"] += 1
        per_register[register][f"{split}_bytes"] += int(item.get("text_bytes", 0))
        path = HERE / Path(item["corpus_path"])
        if not path.is_file():
            errors.append({"item_id": item["item_id"], "error": "CORPUS_FILE_MISSING", "path": item["corpus_path"]})
            continue
        if path not in corpus_cache:
            corpus_cache[path] = path.read_bytes()
        data = corpus_cache[path]
        start, end = int(item["byte_start"]), int(item["byte_end"])
        segment = data[start:end]
        if end < start or len(segment) != int(item["text_bytes"]):
            errors.append({"item_id": item["item_id"], "error": "ITEM_BYTE_RANGE_MISMATCH"})
        if sha256(segment) != item.get("text_sha256"):
            errors.append({"item_id": item["item_id"], "error": "ITEM_TEXT_HASH_MISMATCH"})
        required = ("source_url", "source_revision", "source_sha256", "license", "author")
        missing = [field for field in required if not item.get(field)]
        if missing:
            errors.append({"item_id": item["item_id"], "error": "ATTRIBUTION_FIELDS_MISSING", "fields": missing})
    crossed = [{"split_group": group, "splits": sorted(splits)} for group, splits in sorted(lineage.items()) if len(splits) != 1]
    return lineage, errors, {"registers": dict(sorted(per_register.items())), "cross_split_source_groups": crossed, "unique_source_groups": len(lineage)}


def audit_ngrams(manifest: dict[str, Any]) -> dict[str, Any]:
    # Token IDs are assigned by exact token string, then each 8-gram is encoded
    # as eight unsigned 32-bit IDs. This is a bijective representation, not a
    # probabilistic hash, so SQLite equality is an exact overlap test.
    token_ids: dict[str, int] = {}
    next_id = 1
    token_total = {"dev": 0, "confirm": 0}
    window_total = {"dev": 0, "confirm": 0}
    start_cpu = time.process_time()
    start_wall = time.perf_counter()
    corpus_cache: dict[Path, bytes] = {}

    with tempfile.TemporaryDirectory(prefix="omega-8gram-") as temp_dir:
        db = sqlite3.connect(str(Path(temp_dir) / "exact-overlap.sqlite"))
        db.execute("PRAGMA journal_mode=OFF")
        db.execute("PRAGMA synchronous=OFF")
        db.execute("PRAGMA temp_store=MEMORY")
        db.execute("PRAGMA cache_size=-65536")
        db.execute("CREATE TABLE grams (split TEXT NOT NULL, register TEXT NOT NULL, gram BLOB NOT NULL, PRIMARY KEY(split,register,gram)) WITHOUT ROWID")
        inserts: dict[str, list[tuple[str, str, bytes]]] = {"dev": [], "confirm": []}

        def flush_exact(split: str) -> None:
            batch = inserts[split]
            if batch:
                cursor = db.executemany("INSERT OR IGNORE INTO grams(split,register,gram) VALUES(?,?,?)", batch)
                db.commit()
                batch.clear()

        split_progress = {"dev": 0, "confirm": 0}
        for item in manifest["items"]:
            split = item["split"]
            path = HERE / Path(item["corpus_path"])
            if path not in corpus_cache:
                corpus_cache[path] = path.read_bytes()
            corpus = corpus_cache[path]
            text = corpus[int(item["byte_start"]):int(item["byte_end"])].decode("utf-8", errors="strict")
            words = tokens(text)
            token_total[split] += len(words)
            if len(words) < NGRAM:
                continue
            register = item["register"]
            word_ids: list[int] = []
            for word in words:
                value = token_ids.get(word)
                if value is None:
                    value = next_id
                    next_id += 1
                    if value >= 2**32:
                        raise RuntimeError("token ID space exceeds exact 32-bit encoding")
                    token_ids[word] = value
                word_ids.append(value)
            pack = struct.Struct("!8I").pack
            for offset in range(len(word_ids) - NGRAM + 1):
                inserts[split].append((split, register, pack(*word_ids[offset:offset + NGRAM])))
                window_total[split] += 1
                if len(inserts[split]) >= BATCH:
                    flush_exact(split)
            split_progress[split] += 1
            if split_progress[split] % 10000 == 0:
                print(f"{split}: {split_progress[split]} documents tokenized", flush=True)
        flush_exact("dev")
        flush_exact("confirm")

        # Explicit lookup indexes keep the overlap joins bounded by the number
        # of grams instead of allowing a nested scan over the two populations.
        db.execute("CREATE INDEX grams_by_exact_key ON grams(gram,split,register)")
        db.execute("CREATE INDEX grams_by_split_key ON grams(split,gram,register)")
        db.commit()

        counts = {
            split: int(db.execute("SELECT COUNT(DISTINCT gram) FROM grams WHERE split=?", (split,)).fetchone()[0])
            for split in ("dev", "confirm")
        }
        overlap = int(db.execute(
            "SELECT COUNT(DISTINCT d.gram) FROM grams AS d INDEXED BY grams_by_exact_key "
            "JOIN grams AS c INDEXED BY grams_by_exact_key ON d.gram=c.gram "
            "WHERE d.split='dev' AND c.split='confirm'"
        ).fetchone()[0])
        pairwise = db.execute(
            "SELECT d.register,c.register,COUNT(*) FROM grams AS d INDEXED BY grams_by_exact_key "
            "JOIN grams AS c INDEXED BY grams_by_exact_key ON d.gram=c.gram "
            "WHERE d.split='dev' AND c.split='confirm' GROUP BY d.register,c.register ORDER BY d.register,c.register"
        ).fetchall()
        exact_cpu_seconds = time.process_time() - start_cpu
        exact_wall_seconds = time.perf_counter() - start_wall
        db.close()

    return {
        "algorithm": "exact document-bounded Unicode NFKC+casefold word 8-grams; words are Unicode alphanumeric runs with underscore excluded",
        "exactness": "Each token string receives a unique integer ID. Each 8-gram is an 8 x uint32 BLOB primary key; no probabilistic digest is used for equality.",
        "documents_are_tokenized_independently": True,
        "token_count": token_total,
        "8gram_window_occurrences": window_total,
        "unique_8grams_by_split": counts,
        "unique_exact_8gram_overlap": overlap,
        "overlap_fraction_of_confirmation_unique_8grams": round(overlap / counts["confirm"], 8) if counts["confirm"] else None,
        "audit_cpu_seconds": round(exact_cpu_seconds, 6),
        "audit_wall_seconds": round(exact_wall_seconds, 6),
        "pairwise_register_overlap_unique_8grams": [
            {"dev_register": row[0], "confirm_register": row[1], "shared_unique_8grams": int(row[2])}
            for row in pairwise
        ],
        "split_source_group_disjointness": "evaluated separately from n-gram overlap; common language does not rewrite source lineage",
    }


def main() -> None:
    compressed_manifest_bytes = MANIFEST_PATH.read_bytes()
    manifest_bytes = gzip.decompress(compressed_manifest_bytes)
    manifest = json.loads(manifest_bytes)
    start_cpu = time.process_time()
    _, integrity_errors, census = groups_and_integrity(manifest)
    ngram = audit_ngrams(manifest)
    source_groups_disjoint = not census["cross_split_source_groups"]
    result = {
        "schema_version": "OMEGA-BOOK-EXACT-OVERLAP-AUDIT-v1",
        "campaign": "OMEGA-BOOK-V01",
        "attempt": "exact-8gram-a002",
        "created_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "status": "PASS_SOURCE_AND_BYTE_INTEGRITY" if not integrity_errors and source_groups_disjoint else "FAIL_SOURCE_OR_BYTE_INTEGRITY",
        "scientific_qualification": "HOLD",
        "source_manifest": {
            "path": MANIFEST_PATH.name,
            "sha256": sha256(manifest_bytes),
            "compressed_bytes": len(compressed_manifest_bytes),
            "compressed_sha256": sha256(compressed_manifest_bytes),
        },
        "item_count": len(manifest["items"]),
        "integrity_errors": integrity_errors,
        "source_split_census": census,
        "source_group_disjointness_pass": source_groups_disjoint,
        "ngram_audit": ngram,
        "integrity_and_audit_cpu_seconds": round(time.process_time() - start_cpu, 6),
        "interpretation": "An exact overlap is reported, not silently removed. The disjoint-source check is the split construction gate; any nonzero phrase overlap remains visible for scientist review.",
    }
    out = HERE / "SPLIT-OVERLAP-AUDIT-V01.json"
    out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "items": result["item_count"], "integrity_errors": len(integrity_errors), "source_groups_disjoint": source_groups_disjoint, "dev_unique_8grams": ngram["unique_8grams_by_split"]["dev"], "confirm_unique_8grams": ngram["unique_8grams_by_split"]["confirm"], "exact_overlap": ngram["unique_exact_8gram_overlap"], "overlap_fraction": ngram["overlap_fraction_of_confirmation_unique_8grams"], "audit_cpu_seconds": ngram["audit_cpu_seconds"], "output": str(out)}, indent=2))


if __name__ == "__main__":
    main()
