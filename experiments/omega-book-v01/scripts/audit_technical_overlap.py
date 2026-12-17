"""Trace every exact technical/procedural dev-confirm 8-gram to source spans.

The ledger contains source item IDs and token positions, not copied source
phrases. Equality is established with exact token tuples; SHA-256 is only a
stable external identifier for a tuple, never the equality test.
"""
from __future__ import annotations

import gzip
import hashlib
import json
import re
import bisect
import time
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent.parent
MANIFEST = HERE / "SOURCE-MANIFEST-V01.json.gz"
NGRAM = 8
TOKEN_RE = re.compile(r"[^\W_]+", re.UNICODE)
EXPECTED_MANIFEST_SHA256 = "1546e97798a6f9b9b9588458e47ff0f648c495a715834a49f43266e24b211027"
EXPECTED_SHARED_UNIQUE = 4834


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def classify(item: dict[str, Any]) -> str:
    return "python_stdlib" if item["item_id"].startswith("python-stdlib-") else "rfc"


def rfc_section_labels(text: str, token_matches: list[re.Match[str]]) -> list[str]:
    """Map tokens to column-zero RFC headings, with the table of contents excluded."""
    lines = text.splitlines(keepends=True)
    starts: list[int] = []
    offset = 0
    for line in lines:
        starts.append(offset)
        offset += len(line)
    body_start = next((
        i for i, line in enumerate(lines)
        if re.match(r"^\d+\.\s+(?:introduction|overview|purpose and scope)\s*$", line.strip())
        and line == line.lstrip()
    ), 0)
    headings: list[tuple[int, str]] = []
    for i, line in enumerate(lines):
        if i < body_start:
            continue
        clean = line.rstrip("\r\n")
        if re.match(r"^\d+(?:\.\d+)*\.\s+\S", clean) and len(clean) < 140 and not re.search(r"\.{2,}", clean):
            headings.append((starts[i], clean.strip()))
        elif re.match(r"^(?:Appendix\s+[A-Z]|Authors?' Addresses|References|IANA Considerations)\b", clean):
            headings.append((starts[i], clean.strip()))
    heading_offsets = [entry[0] for entry in headings]
    labels: list[str] = []
    for match in token_matches:
        line_idx = max(0, bisect.bisect_right(starts, match.start()) - 1)
        if line_idx < body_start:
            labels.append("FRONT_MATTER")
            continue
        heading_idx = bisect.bisect_right(heading_offsets, match.start()) - 1
        labels.append(headings[heading_idx][1] if heading_idx >= 0 else "BODY_UNSECTIONED")
    return labels


def main() -> None:
    start_wall = time.perf_counter()
    start_cpu = time.process_time()
    manifest_bytes = gzip.decompress(MANIFEST.read_bytes())
    manifest_digest = sha256(manifest_bytes)
    if manifest_digest != EXPECTED_MANIFEST_SHA256:
        raise SystemExit("source manifest logical hash mismatch")
    manifest = json.loads(manifest_bytes)

    corpus_cache: dict[str, bytes] = {}
    occurrences: dict[str, dict[tuple[str, ...], list[dict[str, Any]]]] = {
        "dev": defaultdict(list),
        "confirm": defaultdict(list),
    }
    item_counts = Counter()
    for item in manifest["items"]:
        if item.get("register") != "technical_procedural":
            continue
        split = item["split"]
        if split not in occurrences:
            raise SystemExit(f"invalid split on {item.get('item_id')}")
        path = item["corpus_path"]
        if path not in corpus_cache:
            corpus_cache[path] = (HERE / path).read_bytes()
        start, end = int(item["byte_start"]), int(item["byte_end"])
        raw = corpus_cache[path][start:end]
        if len(raw) != int(item["text_bytes"]) or sha256(raw) != item["text_sha256"]:
            raise SystemExit(f"source byte/hash mismatch: {item['item_id']}")
        text = unicodedata.normalize("NFKC", raw.decode("utf-8")).casefold()
        token_matches = list(TOKEN_RE.finditer(text))
        words = [match.group(0) for match in token_matches]
        source_type = classify(item)
        item_counts[(split, source_type)] += 1
        sections = rfc_section_labels(text, token_matches) if source_type == "rfc" else ["PYTHON_STDLIB_TEXT"] * len(words)
        for token_start in range(max(0, len(words) - NGRAM + 1)):
            key = tuple(words[token_start:token_start + NGRAM])
            occurrences[split][key].append({
                "item_id": item["item_id"],
                "split_group": item["split_group"],
                "source_type": source_type,
                "source_sha256": item["source_sha256"],
                "text_sha256": item["text_sha256"],
                "token_start": token_start,
                "section": sections[token_start],
            })

    dev_keys = set(occurrences["dev"])
    confirm_keys = set(occurrences["confirm"])
    shared = dev_keys & confirm_keys
    if len(shared) != EXPECTED_SHARED_UNIQUE:
        raise SystemExit(f"expected {EXPECTED_SHARED_UNIQUE} shared unique 8-grams, found {len(shared)}")

    type_pairs: Counter[str] = Counter()
    type_pair_occurrences: Counter[str] = Counter()
    type_pair_dev_items: dict[str, set[str]] = defaultdict(set)
    type_pair_confirm_items: dict[str, set[str]] = defaultdict(set)
    shared_by_source_family: Counter[str] = Counter()
    rfc_document_pairs: dict[tuple[str, str], set[str]] = defaultdict(set)
    rfc_section_pairs: dict[tuple[str, str, str, str], set[str]] = defaultdict(set)
    dev_items: set[str] = set()
    confirm_items: set[str] = set()
    entry_rows: list[dict[str, Any]] = []
    for key in sorted(shared):
        dev_refs = occurrences["dev"][key]
        confirm_refs = occurrences["confirm"][key]
        dev_types = sorted({ref["source_type"] for ref in dev_refs})
        confirm_types = sorted({ref["source_type"] for ref in confirm_refs})
        pair_class = f"{'_'.join(dev_types)}_TO_{'_'.join(confirm_types)}"
        type_pairs[pair_class] += 1
        type_pair_occurrences[pair_class] += len(dev_refs) + len(confirm_refs)
        type_pair_dev_items[pair_class].update(ref["item_id"] for ref in dev_refs)
        type_pair_confirm_items[pair_class].update(ref["item_id"] for ref in confirm_refs)
        shared_by_source_family.update(dev_types + confirm_types)
        dev_items.update(ref["item_id"] for ref in dev_refs)
        confirm_items.update(ref["item_id"] for ref in confirm_refs)
        tuple_id = sha256("\0".join(key).encode("utf-8"))
        for dev_ref in dev_refs:
            if dev_ref["source_type"] != "rfc":
                continue
            for confirm_ref in confirm_refs:
                if confirm_ref["source_type"] != "rfc":
                    continue
                doc_pair = (dev_ref["item_id"], confirm_ref["item_id"])
                rfc_document_pairs[doc_pair].add(tuple_id)
                section_pair = (*doc_pair, dev_ref["section"], confirm_ref["section"])
                rfc_section_pairs[section_pair].add(tuple_id)
        entry_rows.append({
            "ngram_id_sha256": tuple_id,
            "classification": pair_class,
            "dev_occurrence_count": len(dev_refs),
            "confirm_occurrence_count": len(confirm_refs),
            "dev_references": dev_refs,
            "confirm_references": confirm_refs,
        })

    repeated = sorted(
        entry_rows,
        key=lambda row: (row["dev_occurrence_count"] * row["confirm_occurrence_count"],
                         row["dev_occurrence_count"] + row["confirm_occurrence_count"]),
        reverse=True,
    )[:25]
    summary = {
        "schema_version": "OMEGA-BOOK-15A-TECHNICAL-OVERLAP-DIAGNOSIS-v1",
        "campaign": "OMEGA-BOOK-V01",
        "status": "PASS_EXACT_SPAN_TRACE",
        "scientific_qualification": "HOLD",
        "source_manifest": {
            "path": MANIFEST.name,
            "logical_sha256": manifest_digest,
            "compressed_sha256": sha256(MANIFEST.read_bytes()),
        },
        "method": "Per-item Unicode NFKC+casefold alphanumeric-token 8-grams. Each shared key is compared as an exact tuple; no source text is copied to the ledger. Token positions and RFC column-zero section labels are bound to each exact item text by its manifest text_sha256.",
        "source_item_counts_by_split_and_family": {
            f"{split}:{family}": count
            for (split, family), count in sorted(item_counts.items())
        },
        "shared_unique_8gram_count": len(shared),
        "shared_unique_8grams_by_source_family_pair": dict(sorted(type_pairs.items())),
        "occurrences_and_source_items_by_source_family_pair": {
            pair: {
                "dev_plus_confirm_occurrences": type_pair_occurrences[pair],
                "dev_distinct_items": len(type_pair_dev_items[pair]),
                "confirm_distinct_items": len(type_pair_confirm_items[pair]),
            }
            for pair in sorted(type_pairs)
        },
        "shared_unique_8grams_by_rfc_document_pair": [
            {"dev_rfc": pair[0], "confirm_rfc": pair[1], "shared_unique_8grams": len(keys)}
            for pair, keys in sorted(rfc_document_pairs.items(), key=lambda row: (-len(row[1]), row[0]))
        ],
        "top_rfc_section_pair_incidences": [
            {"dev_rfc": pair[0], "confirm_rfc": pair[1], "dev_section": pair[2], "confirm_section": pair[3], "unique_8grams": len(keys)}
            for pair, keys in sorted(rfc_section_pairs.items(), key=lambda row: (-len(row[1]), row[0]))[:60]
        ],
        "shared_key_source_item_counts": {
            "dev_distinct_items": len(dev_items),
            "confirm_distinct_items": len(confirm_items),
        },
        "occurrence_census": {
            "dev_occurrences_for_shared_keys": sum(len(occurrences["dev"][key]) for key in shared),
            "confirm_occurrences_for_shared_keys": sum(len(occurrences["confirm"][key]) for key in shared),
        },
        "most_repeated_keys": [
            {
                "ngram_id_sha256": row["ngram_id_sha256"],
                "classification": row["classification"],
                "dev_occurrence_count": row["dev_occurrence_count"],
                "confirm_occurrence_count": row["confirm_occurrence_count"],
            }
            for row in repeated
        ],
        "interpretation": "This is source-bound lexical tracing, not a judgment that each overlap is harmless or leaked. Source-family counts and exact token positions support adjudication. Do not authorize confirmation evaluation until the technical/procedural rows are reviewed.",
        "ledger_path": "results/TECHNICAL-OVERLAP-LEDGER-V01.json.gz",
    }
    ledger = {
        "schema_version": "OMEGA-BOOK-15A-TECHNICAL-OVERLAP-LEDGER-v1",
        "campaign": "OMEGA-BOOK-V01",
        "source_manifest_logical_sha256": manifest_digest,
        "tokenizer": "Unicode NFKC then casefold; Unicode alphanumeric runs; underscore excluded",
        "ngram_tokens": NGRAM,
        "equality": "exact tuple of normalized token strings; ngram_id_sha256 is a stable label only",
        "section_labels": "RFC occurrences include nearest column-zero section heading after the RFC body begins; Python docstrings use PYTHON_STDLIB_TEXT",
        "entries": entry_rows,
    }
    ledger_raw = (json.dumps(ledger, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")
    ledger_path = HERE / "results" / "TECHNICAL-OVERLAP-LEDGER-V01.json.gz"
    ledger_path.write_bytes(gzip.compress(ledger_raw, compresslevel=9, mtime=0))
    summary["audit_cpu_seconds"] = round(time.process_time() - start_cpu, 6)
    summary["audit_wall_seconds"] = round(time.perf_counter() - start_wall, 6)
    summary_path = HERE / "results" / "TECHNICAL-OVERLAP-DIAGNOSIS-V01.json"
    summary_path.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "status": summary["status"],
        "shared_unique_8grams": len(shared),
        "source_family_pairs": summary["shared_unique_8grams_by_source_family_pair"],
        "top_rfc_document_pair": summary["shared_unique_8grams_by_rfc_document_pair"][:5],
        "source_item_counts_by_split_and_family": summary["source_item_counts_by_split_and_family"],
        "dev_confirm_distinct_items": summary["shared_key_source_item_counts"],
        "occurrences": summary["occurrence_census"],
        "audit_cpu_seconds": summary["audit_cpu_seconds"],
        "audit_wall_seconds": summary["audit_wall_seconds"],
        "ledger_compressed_bytes": ledger_path.stat().st_size,
        "summary": str(summary_path),
    }, indent=2))


if __name__ == "__main__":
    main()
