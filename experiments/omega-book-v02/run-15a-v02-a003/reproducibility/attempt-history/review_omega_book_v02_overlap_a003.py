"""Content-free review index for v02 exact cross-split 8-gram spans."""
from __future__ import annotations

import gzip
import hashlib
import json
import re
import time
import unicodedata
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
RUN = HERE / "run-15a-v02-a003"
MANIFEST = RUN / "SOURCE-MANIFEST-V01.json.gz"
LEDGER = RUN / "results" / "EXACT-8GRAM-SOURCE-SPAN-LEDGER-V01.jsonl.gz"


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def normalized_texts() -> tuple[dict[str, dict], dict[str, str]]:
    manifest = json.load(gzip.open(MANIFEST, "rt", encoding="utf-8"))
    texts: dict[str, str] = {}
    for item in manifest["source_items"]:
        raw = (RUN / item["corpus_path"]).read_bytes()[item["byte_start"]:item["byte_end"]]
        texts[item["item_id"]] = unicodedata.normalize("NFKC", raw.decode("utf-8")).casefold()
    return manifest, texts


def zone_at(text: str, offset: int) -> tuple[str, str | None]:
    prefix = text[:offset]
    section = None
    for match in re.finditer(r"(?m)^\s*(\d+(?:\.\d+)*\.?)\s+([^\r\n]{1,120})\s*$", prefix):
        number, title = match.group(1).rstrip("."), match.group(2).strip()
        if not re.fullmatch(r"\d{4}(?:[-/]\d{1,2}){0,2}", number):
            section = (number, title)
    if section:
        number, title = section
        low = title.casefold()
        if "reference" in low:
            return "REFERENCE_LIST", number
        if any(term in low for term in ("terminology", "conventions", "requirements language", "requirements notation")):
            return "RFC_REQUIREMENTS_OR_CONVENTIONS", number
        if low.startswith("appendix"):
            return "APPENDIX", number
        return "NUMBERED_BODY", number
    markers = list(re.finditer(r"(?mi)^\s*(abstract|status of this memo|copyright notice)\s*$", prefix))
    if markers:
        marker = markers[-1].group(1).casefold()
        if marker == "copyright notice":
            return "LEGAL_STATUS_FRONT_MATTER", None
        if marker == "status of this memo":
            return "LEGAL_STATUS_FRONT_MATTER", None
        return "ABSTRACT", None
    return "UNSECTIONED_FRONT_MATTER", None


def main() -> None:
    started = time.process_time()
    manifest, texts = normalized_texts()
    rows = [json.loads(line) for line in gzip.open(LEDGER, "rt", encoding="utf-8")]
    metadata = {x["item_id"]: x for x in manifest["source_items"]}
    records = []
    classes: Counter[str] = Counter()
    doc_pairs: Counter[tuple[str, str]] = Counter()
    unresolved: list[str] = []
    for row in rows:
        occurrences = []
        for ref in row["occurrences"]:
            item_id = ref["item_id"]
            zone, section = zone_at(texts[item_id], int(ref["char_start_nfkc_casefold"]))
            occurrences.append({
                "item_id": item_id,
                "split": ref["split"],
                "split_group": metadata[item_id]["split_group"],
                "token_start": ref["token_start"],
                "char_start_nfkc_casefold": ref["char_start_nfkc_casefold"],
                "char_end_nfkc_casefold": ref["char_end_nfkc_casefold"],
                "zone": zone,
                "section_number": section,
            })
        zones = {x["zone"] for x in occurrences}
        all_rfc = all(x["item_id"].startswith("rfc-") for x in occurrences)
        if all_rfc and zones <= {"LEGAL_STATUS_FRONT_MATTER"}:
            category = "AUDITED_RFC_LEGAL_STATUS_BOILERPLATE"
        elif all_rfc and zones <= {"REFERENCE_LIST"}:
            category = "AUDITED_RFC_REFERENCE_LIST_TEXT"
        elif all_rfc and zones <= {"RFC_REQUIREMENTS_OR_CONVENTIONS"}:
            category = "AUDITED_RFC_REQUIREMENTS_CONVENTION_TEXT"
        else:
            category = "REVIEW_REQUIRED_NONSTANDARD_OR_MIXED_LOCATION"
            unresolved.append(row["exact_key_sha256"])
        classes[category] += 1
        dev = sorted({x["item_id"] for x in occurrences if x["split"] == "dev"})
        confirm = sorted({x["item_id"] for x in occurrences if x["split"] == "confirm"})
        for d in dev:
            for c in confirm:
                doc_pairs[(d, c)] += 1
        records.append({"exact_key_sha256": row["exact_key_sha256"], "category": category, "occurrences": occurrences})

    out_dir = RUN / "results"
    audit_path = out_dir / "OVERLAP-CLASSIFICATION-LEDGER-V01.jsonl.gz"
    with audit_path.open("wb") as raw, gzip.GzipFile(fileobj=raw, mode="wb", compresslevel=9, mtime=0) as gz:
        for record in records:
            gz.write((json.dumps(record, separators=(",", ":"), ensure_ascii=False) + "\n").encode("utf-8"))
    report = {
        "schema_version": "OMEGA-BOOK-V02-OVERLAP-REVIEW-v1",
        "attempt": "15A-v02-a003",
        "reviewed_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "input_ledger_sha256": sha(LEDGER.read_bytes()),
        "method": "Every exact key was mapped to all token and normalized-character spans. Classification uses only RFC structural zones; no source phrase is copied into this ledger.",
        "unique_cross_split_8grams": len(records),
        "cross_split_document_pairs": len(doc_pairs),
        "classification_counts": dict(sorted(classes.items())),
        "unresolved_key_count": len(unresolved),
        "unresolved_key_sha256": unresolved,
        "conclusion": "HOLD_OVERLAP_REVIEW_REQUIRED" if unresolved else "RESIDUALS_CLASSIFIED_AS_STRUCTURAL_RFC_TEXT",
        "sealable": not unresolved,
        "limitations": ["Structural-zone classification does not prove every RFC-body overlap is boilerplate.", "Any key outside the explicitly recognized legal, reference-list, and requirements/conventions sections remains unresolved."],
        "classification_ledger": {"path": audit_path.relative_to(RUN).as_posix(), "bytes": audit_path.stat().st_size, "sha256": sha(audit_path.read_bytes())},
        "review_cpu_seconds": round(time.process_time() - started, 6),
    }
    report_path = out_dir / "OVERLAP-REVIEW-ADDENDUM-V01.json"
    report_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({k: report[k] for k in ("unique_cross_split_8grams", "cross_split_document_pairs", "classification_counts", "unresolved_key_count", "conclusion", "review_cpu_seconds")}, indent=2))


if __name__ == "__main__":
    main()
