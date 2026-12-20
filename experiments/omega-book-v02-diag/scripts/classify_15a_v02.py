"""Read-only classification of the 137 residual v02 overlap keys."""
from __future__ import annotations

import gzip
import hashlib
import json
import re
import unicodedata
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
V02 = HERE.parent / "omega-book-v02" / "run-15a-v02-a003"
OUT = HERE / "results"
MANIFEST = V02 / "SOURCE-MANIFEST-V01.json.gz"
CLASS_LEDGER = V02 / "results" / "OVERLAP-CLASSIFICATION-LEDGER-V01.jsonl.gz"
EXACT_LEDGER = V02 / "results" / "EXACT-8GRAM-SOURCE-SPAN-LEDGER-V01.jsonl.gz"

SECTION_RE = re.compile(r"(?m)^\s*(\d+(?:\.\d+)*\.)\s+([a-z][^\r\n]{1,120})\s*$")
APPENDIX_RE = re.compile(r"(?m)^\s*(appendix\s+[a-z])\s+([a-z][^\r\n]{1,120})\s*$")
TOKEN_RE = re.compile(r"[^\W_]+", re.UNICODE)
WIRE_SECTION_TERMS = (
    "header format", "header section format", "question section format",
    "resource record format", "layout and byte order", "data transmission order",
    "uuid version", "specific option definitions", "master files",
)


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def read_jsonl_gz(path: Path) -> list[dict]:
    with gzip.open(path, "rt", encoding="utf-8") as stream:
        return [json.loads(line) for line in stream]


def source_views(manifest: dict) -> tuple[dict[str, dict], dict[str, str], dict[str, list[re.Match[str]]]]:
    meta: dict[str, dict] = {}
    texts: dict[str, str] = {}
    tokens: dict[str, list[re.Match[str]]] = {}
    for item in manifest["source_items"]:
        item_id = item["item_id"]
        raw = (V02 / item["corpus_path"]).read_bytes()[item["byte_start"]:item["byte_end"]]
        if len(raw) != item["text_bytes"] or sha(raw) != item["text_sha256"]:
            raise RuntimeError(f"source byte binding failed for {item_id}")
        text = unicodedata.normalize("NFKC", raw.decode("utf-8")).casefold()
        meta[item_id] = item
        texts[item_id] = text
        tokens[item_id] = list(TOKEN_RE.finditer(text))
    return meta, texts, tokens


def section_at(text: str, offset: int) -> tuple[str | None, str]:
    prefix = text[:offset]
    matches = list(SECTION_RE.finditer(prefix))
    app = list(APPENDIX_RE.finditer(prefix))
    last_section = matches[-1] if matches else None
    last_appendix = app[-1] if app else None
    if last_appendix and (last_section is None or last_appendix.start() > last_section.start()):
        return last_appendix.group(1), re.sub(r"\s+", " ", last_appendix.group(2)).strip()
    if last_section:
        return last_section.group(1).rstrip("."), re.sub(r"\s+", " ", last_section.group(2)).strip()
    return None, "front matter"


def occurrence_record(ref: dict, meta: dict, texts: dict, tokens: dict) -> tuple[dict, bool, bool]:
    item_id = ref["item_id"]
    stream = tokens[item_id]
    start = int(ref["token_start"])
    window = stream[start:start + 8]
    if len(window) != 8:
        raise RuntimeError(f"token window truncated for {item_id}:{start}")
    text = texts[item_id]
    section, title = section_at(text, window[0].start())
    lower_title = title.casefold()
    values = [match.group(0) for match in window]
    digit_count = sum(token.isdigit() for token in values)
    line_start = text.rfind("\n", 0, window[0].start()) + 1
    line_end = text.find("\n", window[-1].end())
    line = text[line_start:line_end if line_end >= 0 else len(text)]
    ruler_on_line = bool(re.search(r"\b0\s+1\s+2(?:\s+3)?\b", line))
    wire_section = any(term in lower_title for term in WIRE_SECTION_TERMS)
    is_wire = wire_section and (digit_count >= 2 or ruler_on_line)
    is_iasec = any(term in lower_title for term in ("iana", "security considerations", "code registry", "registration template"))
    return ({
        "item_id": item_id,
        "register": meta[item_id]["register"],
        "split": ref["split"],
        "split_group": meta[item_id]["split_group"],
        "token_start": start,
        "char_start_nfkc_casefold": int(ref["char_start_nfkc_casefold"]),
        "char_end_nfkc_casefold": int(ref["char_end_nfkc_casefold"]),
        "section": section,
        "section_title": title,
        "rfc_wire_layout_evidence": is_wire,
        "iana_security_template_evidence": is_iasec,
        "token_window_digit_count": digit_count,
    }, is_wire, is_iasec)


def relation_edges(manifest: dict) -> list[dict]:
    """Read only explicit RFC Updates/Obsoletes headers, not body citations."""
    edges = []
    ids = {int(x["item_id"].split("-")[1]): x for x in manifest["source_items"] if x["item_id"].startswith("rfc-")}
    for number, item in ids.items():
        path = V02 / item["source_path"]
        source = path.read_bytes().decode("utf-8", errors="replace")[:12000]
        for field in ("Updates", "Obsoletes"):
            match = re.search(rf"(?mi)^{field}:\s*([0-9, ]+)", source)
            if not match:
                continue
            for ancestor in map(int, re.findall(r"\d+", match.group(1))):
                if ancestor in ids:
                    edges.append({"older": ids[ancestor]["item_id"], "newer": item["item_id"], "field": field,
                                  "older_split": ids[ancestor]["split"], "newer_split": item["split"]})
    return edges


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    manifest_bytes = MANIFEST.read_bytes()
    manifest = json.loads(gzip.decompress(manifest_bytes).decode("utf-8"))
    meta, texts, tokens = source_views(manifest)
    unresolved = [row for row in read_jsonl_gz(CLASS_LEDGER) if row["category"] == "REVIEW_REQUIRED_NONSTANDARD_OR_MIXED_LOCATION"]
    if len(unresolved) != 137:
        raise RuntimeError(f"expected 137 locked v02 residual keys, observed {len(unresolved)}")

    edges = relation_edges(manifest)
    crossings = [edge for edge in edges if edge["older_split"] != edge["newer_split"]]
    class_counts: Counter[str] = Counter()
    audit_rows = []
    for row in unresolved:
        occurrences = [occurrence_record(ref, meta, texts, tokens) for ref in row["occurrences"]]
        docs = {o[0]["item_id"] for o in occurrences}
        groups = {o[0]["split_group"] for o in occurrences}
        if any(d not in meta for d in docs):
            raise RuntimeError("overlap key references an item absent from the pinned manifest")
        lineage_crossing = any(edge["older"] in docs and edge["newer"] in docs and edge["older_split"] != edge["newer_split"] for edge in crossings)
        if lineage_crossing:
            category = "MISSED_DERIVATION_FAMILY"
            reason = "explicit Updates/Obsoletes edge joins source documents across locked splits"
        elif any(x[1] for x in occurrences):
            category = "ASCII_WIRE_DIAGRAM_OR_BIT_RULER"
            reason = "matched token window is anchored in a wire/layout section and includes bit-ruler evidence"
        elif any(x[2] for x in occurrences):
            category = "IANA_OR_SECURITY_STANDARD_TEMPLATE"
            reason = "matched token window is anchored in an IANA, security, code-registry, or registration-template section"
        else:
            category = "INCIDENTAL_NORMATIVE_PROSE_IDIOM"
            reason = "no explicit source-lineage edge or layout-template anchor; spans are standards/reference idiom or isolated generic cross-register wording"
        class_counts[category] += 1
        audit_rows.append({"exact_key_sha256": row["exact_key_sha256"], "classification": category,
                           "reason_code": reason, "source_occurrences": [x[0] for x in occurrences],
                           "distinct_split_groups": sorted(groups)})

    out_path = OUT / "15A-V02-DIAG-CLASSIFICATION-V01.jsonl.gz"
    with out_path.open("wb") as raw, gzip.GzipFile(fileobj=raw, mode="wb", compresslevel=9, mtime=0) as zipped:
        for row in audit_rows:
            zipped.write((json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8"))

    crossing_groups = defaultdict(set)
    for item in manifest["source_items"]:
        crossing_groups[item["split_group"]].add(item["split"])
    split_crossings = [{"split_group": group, "splits": sorted(splits)} for group, splits in sorted(crossing_groups.items()) if len(splits) > 1]
    result = {
        "schema_version": "OMEGA-BOOK-V02-DIAG-RESULT-v1",
        "campaign": "OMEGA-BOOK-V02",
        "track": "15A-v02-diag",
        "created_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "mode": "read_only_retired_population_diagnosis",
        "v02_mutated": False,
        "source_manifest_sha256": sha(manifest_bytes),
        "source_classification_ledger_sha256": sha(CLASS_LEDGER.read_bytes()),
        "source_exact_span_ledger_sha256": sha(EXACT_LEDGER.read_bytes()),
        "residual_key_count": len(unresolved),
        "classification_counts": dict(sorted(class_counts.items())),
        "explicit_updates_obsoletes_edges_within_selected_sources": edges,
        "explicit_lineage_crossings": crossings,
        "split_group_crossings": split_crossings,
        "result": "DIAG_COMPLETE_NO_MISSED_DERIVATION_FAMILY" if not crossings and not split_crossings else "DIAG_FOUND_LINEAGE_CROSSING",
        "classification_ledger": {"path": out_path.relative_to(HERE).as_posix(), "bytes": out_path.stat().st_size,
                                  "sha256": sha(out_path.read_bytes()), "source_phrases_copied": False},
        "limitations": ["Single-reviewer source-span classification; not human adjudication.",
                        "The classification diagnoses the retired v02 overlap only and does not qualify a new split."],
    }
    report_path = OUT / "15A-V02-DIAG-RECEIPT-V01.json"
    report_path.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"result": result["result"], "residual_key_count": result["residual_key_count"],
                      "classification_counts": result["classification_counts"], "lineage_edges": len(edges),
                      "crossings": len(crossings), "split_group_crossings": len(split_crossings),
                      "output": str(report_path), "classification_sha256": result["classification_ledger"]["sha256"]}, indent=2))


if __name__ == "__main__":
    main()
