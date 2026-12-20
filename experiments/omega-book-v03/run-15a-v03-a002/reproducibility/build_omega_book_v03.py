"""Build a fresh family-split Omega Book v03 candidate from pinned v02 source bytes.

The source release is copied read-only; legacy split assignments are ignored. The
new partition is assigned by a fixed family hash after deterministic canonicalization.
This builder never fits or scores the protected 15B Omega evaluation.
"""
from __future__ import annotations

import gzip
import hashlib
import importlib.util
import json
import re
import shutil
import sys
import time
import unicodedata
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parents[1]
SOURCE_RUN = ROOT / "experiments" / "omega-book-v02" / "run-15a-v02-a003"
ATTEMPT = "15A-v03-a002"
RUN = HERE / "run-15a-v03-a002"
SOURCE_MANIFEST = SOURCE_RUN / "SOURCE-MANIFEST-V01.json.gz"
EXPECTED_SOURCE_SHA = "b03aa82cb8fa5e85798cecd8d3a2a4bff09a4ff32a85b668ad6cb5de4e45be2f"
NGRAM = 8
TOKEN_RE = re.compile(r"[^\W_]+", re.UNICODE)
SECTION_RE = re.compile(r"^\s*(\d+(?:\.\d+)*\.?)[ \t]+(.{2,120}?)\s*$")
REFERENCES_RE = re.compile(r"^\s*(?:\d+(?:\.\d+)*\.?\s+)?(?:normative references|informative references|references)\s*$", re.I)
PAGE_RE = re.compile(r"^\s*(?:\[?page\s+\d+\]?|\d{1,4})\s*$", re.I)
HEADER_RE = re.compile(r"^\s*(?:RFC\s+\d+\s+.{0,120}|Internet-Draft\s+.{0,120})\s*$", re.I)
FOOTER_RE = re.compile(r"^\s*.{0,120}\[Page\s+\d+\]\s*$", re.I)
WIRE_TERMS = ("header format", "header section format", "question section format", "resource record format", "layout and byte order", "data transmission order", "uuid version", "specific option definitions", "master files")
DIAGRAM_RE = re.compile(r"^[\s0-9a-fA-FxX+|:;,./<>\\_\-\[\]{}()=]+$")
TEMPLATE_RE = re.compile(r"(?:registration template|registry template|iana registration|iana considerations|iana registry)", re.I)


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def tokenize(text: str) -> list[str]:
    normalized = unicodedata.normalize("NFKC", text).casefold()
    return [m.group(0) for m in TOKEN_RE.finditer(normalized)]


def strip_numbered_section(lines: list[str], start: int) -> tuple[list[str], int]:
    match = SECTION_RE.match(lines[start])
    if not match:
        return lines, 0
    level = len(match.group(1).rstrip(".").split("."))
    end = start + 1
    while end < len(lines):
        next_match = SECTION_RE.match(lines[end])
        if next_match and len(next_match.group(1).rstrip(".").split(".")) <= level:
            break
        if REFERENCES_RE.match(lines[end]):
            break
        end += 1
    return lines[:start] + lines[end:], end - start


def canonicalize_rfc(text: str) -> tuple[str, dict[str, int]]:
    text = text.replace("\r\n", "\n").replace("\r", "\n").replace("\f", "\n")
    lines = text.split("\n")
    stats = Counter()

    # Keep the abstract and body, dropping author/status cover material.
    abstract_at = next((i for i, line in enumerate(lines) if re.fullmatch(r"\s*(?:\d+(?:\.\d+)*\.?\s+)?abstract\s*\.?\s*", line, re.I)), None)
    if abstract_at is None:
        toc_at = next((i for i, line in enumerate(lines) if line.strip().casefold() == "table of contents"), len(lines))
        abstract_at = next((i for i, line in enumerate(lines[:toc_at]) if SECTION_RE.match(line)), None)
    if abstract_at is None:
        raise RuntimeError("RFC canonicalizer could not find Abstract or a pre-contents body section")
    stats["front_matter_lines"] += abstract_at
    lines = lines[abstract_at:]

    # References are bibliography, not prose evidence for the retrieval test.
    refs_at = next((i for i, line in enumerate(lines) if REFERENCES_RE.match(line)), None)
    if refs_at is not None:
        stats["reference_lines"] += len(lines) - refs_at
        lines = lines[:refs_at]

    toc_at = next((i for i, line in enumerate(lines) if line.strip().casefold() == "table of contents"), None)
    if toc_at is not None:
        actual = next((i for i in range(toc_at + 1, len(lines)) if SECTION_RE.match(lines[i]) and not re.search(r"\s\d{1,4}\s*$", lines[i])), None)
        if actual is not None:
            stats["table_of_contents_lines"] += actual - toc_at
            lines = lines[:toc_at] + lines[actual:]

    # Remove the standardized BCP 14 requirements-language section as a unit.
    i = 0
    while i < len(lines):
        m = SECTION_RE.match(lines[i])
        title = m.group(2).casefold() if m else ""
        if any(term in title for term in ("requirements language", "key words for use", "bcp 14", "status of this memo")):
            lines, removed = strip_numbered_section(lines, i)
            stats["bcp14_section_lines"] += removed
            continue
        i += 1

    # Drop repeated RFC running heads/feet and page counters.
    kept = []
    for line in lines:
        if HEADER_RE.match(line) or FOOTER_RE.match(line) or PAGE_RE.match(line):
            stats["running_matter_lines"] += 1
        else:
            kept.append(line)
    lines = kept

    # Remove wire diagrams and bit rulers only in declared layout sections.
    section_title = ""
    filtered = []
    in_template = False
    for line in lines:
        m = SECTION_RE.match(line)
        if m:
            section_title = m.group(2).casefold()
            in_template = bool(TEMPLATE_RE.search(section_title))
        elif re.match(r"^\s*(?:appendix\s+[a-z]\.?\s+)?iana\s+(?:considerations|registry|registration)", line, re.I):
            section_title = line.strip().casefold()
            in_template = True
        if in_template and line.strip() and ("<" in line and ">" in line or re.search(r"(?i)template|registry name|registration procedure|iana", line)):
            stats["iana_template_lines"] += 1
            continue
        alpha = sum(ch.isalpha() for ch in line)
        digits = sum(ch.isdigit() for ch in line)
        punctuation = sum(not ch.isalnum() and not ch.isspace() for ch in line)
        low = line.casefold()
        wire = any(term in section_title for term in WIRE_TERMS)
        ruler = bool(re.search(r"\b0\s+1\s+2(?:\s+3)?\b", line))
        diagram_line = (wire and (digits >= 2 or ruler) and alpha <= 12) or (len(line.strip()) >= 12 and DIAGRAM_RE.fullmatch(line) and punctuation >= 6 and alpha == 0)
        if diagram_line:
            stats["wire_or_ruler_lines"] += 1
            continue
        filtered.append(line)
    # Normalize whitespace but retain paragraph and sentence boundaries.
    normalized = []
    blank = False
    for line in filtered:
        value = re.sub(r"[ \t]+", " ", line).strip()
        if not value:
            if not blank:
                normalized.append("")
            blank = True
        else:
            normalized.append(value)
            blank = False
    return "\n".join(normalized).strip() + "\n", dict(stats)


def read_locked_source_manifest() -> tuple[dict, bytes]:
    data = SOURCE_MANIFEST.read_bytes()
    if sha(data) != EXPECTED_SOURCE_SHA:
        raise RuntimeError("pinned v02 source-manifest digest mismatch")
    manifest = json.loads(gzip.decompress(data).decode("utf-8"))
    return manifest, data


def prior_overlap_categories(manifest: dict) -> dict[tuple[str, ...], set[str]]:
    """Carry forward only source-span classifications for identical normalized 8-grams."""
    old_tokens: dict[str, list[str]] = {}
    for item in manifest["source_items"]:
        corpus = (SOURCE_RUN / item["corpus_path"]).read_bytes()
        body = corpus[int(item["byte_start"]):int(item["byte_end"])]
        if len(body) != int(item["text_bytes"]) or sha(body) != item["text_sha256"]:
            raise RuntimeError(f"prior classification source binding mismatch: {item['item_id']}")
        old_tokens[item["item_id"]] = tokenize(body.decode("utf-8", errors="strict"))
    sources = [
        SOURCE_RUN / "results" / "OVERLAP-CLASSIFICATION-LEDGER-V01.jsonl.gz",
        ROOT / "experiments" / "omega-book-v02-diag" / "results" / "15A-V02-DIAG-CLASSIFICATION-V01.jsonl.gz",
    ]
    result: dict[tuple[str, ...], set[str]] = defaultdict(set)
    for path in sources:
        if not path.is_file():
            raise RuntimeError(f"required bounded overlap diagnosis missing: {path}")
        with gzip.open(path, "rt", encoding="utf-8") as stream:
            for line in stream:
                row = json.loads(line)
                category = row.get("category", row.get("classification"))
                for occurrence in row.get("occurrences", row.get("source_occurrences", [])):
                    item_id = occurrence["item_id"]
                    start = int(occurrence["token_start"])
                    key = tuple(old_tokens[item_id][start:start + NGRAM])
                    if len(key) == NGRAM:
                        result[key].add(category)
    return result


def classify_remaining_overlap(prior: dict[tuple[str, ...], set[str]], texts: dict[str, str]) -> dict:
    tokens = {key: tokenize(value) for key, value in texts.items()}
    counts = Counter()
    unresolved_keys = []
    boilerplate_categories = {
        "AUDITED_RFC_LEGAL_STATUS_BOILERPLATE",
        "AUDITED_RFC_REFERENCE_LIST_TEXT",
        "AUDITED_RFC_REQUIREMENTS_CONVENTION_TEXT",
        "ASCII_WIRE_DIAGRAM_OR_BIT_RULER",
        "IANA_OR_SECURITY_STANDARD_TEMPLATE",
    }
    ledger = RUN / "results" / "EXACT-8GRAM-SOURCE-SPAN-LEDGER-V01.jsonl.gz"
    with gzip.open(ledger, "rt", encoding="utf-8") as stream:
        for line in stream:
            row = json.loads(line)
            occurrence = row["occurrences"][0]
            start = int(occurrence["token_start"])
            key = tuple(tokens[occurrence["item_id"]][start:start + NGRAM])
            categories = prior.get(key, set())
            if categories == {"INCIDENTAL_NORMATIVE_PROSE_IDIOM"}:
                counts["incidental_normative_idiom"] += 1
            elif categories and categories <= boilerplate_categories:
                counts["unstripped_boilerplate_or_diagram"] += 1
                unresolved_keys.append(row["exact_key_sha256"])
            else:
                counts["unclassified_or_mixed"] += 1
                unresolved_keys.append(row["exact_key_sha256"])
    return {"counts": dict(counts), "unclassified_key_count": len(unresolved_keys), "unclassified_key_hashes": unresolved_keys}


def load_old_items(manifest: dict) -> tuple[list[dict], dict[str, str]]:
    items = []
    texts = {}
    for source in manifest["source_snapshots"]:
        if not source.get("path"):
            continue
        path = SOURCE_RUN / source["path"]
        data = path.read_bytes()
        if len(data) != int(source["bytes"]) or sha(data) != source["sha256"]:
            raise RuntimeError(f"pinned source snapshot mismatch: {source['path']}")
    for old in manifest["source_items"]:
        corpus = (SOURCE_RUN / old["corpus_path"]).read_bytes()
        body = corpus[int(old["byte_start"]):int(old["byte_end"])]
        if len(body) != int(old["text_bytes"]) or sha(body) != old["text_sha256"]:
            raise RuntimeError(f"source-span binding mismatch: {old['item_id']}")
        text = body.decode("utf-8", errors="strict")
        stats = {}
        if old["item_id"].startswith("rfc-"):
            text, stats = canonicalize_rfc(text)
        item = {k: v for k, v in old.items() if k not in {"split", "corpus_path", "byte_start", "byte_end", "text_bytes", "text_sha256"}}
        item["split"] = "dev" if hashlib.sha256(("omega-book-v03:family:" + old["split_group"]).encode()).digest()[0] % 2 == 0 else "confirm"
        item["canonicalization"] = "RFC-PRESPLIT-CANONICALIZER-V01" if old["item_id"].startswith("rfc-") else "none"
        item["canonicalization_removals"] = stats
        item["text"] = text
        item["text_bytes"] = len(text.encode("utf-8"))
        item["text_sha256"] = sha(text.encode("utf-8"))
        items.append(item)
        texts[item["item_id"]] = text
    if len(items) != 100 or len({x["item_id"] for x in items}) != len(items):
        raise RuntimeError("unexpected item count or duplicate source identity")
    return items, texts


def write_split_lock(items: list[dict]) -> dict:
    groups: dict[str, dict] = {}
    for item in items:
        record = groups.setdefault(item["split_group"], {"split": item["split"], "members": []})
        if record["split"] != item["split"]:
            raise RuntimeError("family hash produced an internal split crossing")
        record["members"].append(item["item_id"])
    lock = {
        "schema_version": "OMEGA-BOOK-V03-SPLIT-LOCK-v1",
        "scope": "Fresh v03 split from the pinned source-byte pool after deterministic RFC canonicalization; v02 files are read-only and never scored.",
        "assignment": "SHA256(UTF8('omega-book-v03:family:' + split_group)); first digest byte even=dev, odd=confirm.",
        "canonicalization_precedes_split": True,
        "grouping_unit": "RFC derivation family; Python subsystem; OpenStax book; Wikipedia topic; Gutenberg author; Tatoeba contributor.",
        "families": [{"family_id": group, **record, "members": sorted(record["members"])} for group, record in sorted(groups.items())],
        "protected": ["omega-book-v01", "omega-book-v02", "15B-omega"],
    }
    path = RUN / "SPLIT-LOCK-V03.json"
    path.write_text(json.dumps(lock, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return {"path": path.relative_to(RUN).as_posix(), "bytes": path.stat().st_size, "sha256": sha(path.read_bytes()), "families": len(groups)}


def write_raw(items: list[dict]) -> dict:
    grouped: dict[tuple[str, str], list[dict]] = defaultdict(list)
    for item in items:
        grouped[(item["split"], item["register"])].append(item)
    outputs = {}
    for (split, register), rows in sorted(grouped.items()):
        rows.sort(key=lambda x: x["item_id"])
        path = RUN / "raw" / split / f"{register}.txt"
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("wb") as stream:
            for row in rows:
                data = row["text"].encode("utf-8")
                row["corpus_path"] = path.relative_to(RUN).as_posix()
                row["byte_start"] = stream.tell()
                stream.write(data)
                row["byte_end"] = stream.tell()
                stream.write(b"\n\n")
        outputs[path.relative_to(RUN).as_posix()] = {"bytes": path.stat().st_size, "sha256": sha(path.read_bytes()), "items": len(rows)}
    return outputs


def run_overlap(items: list[dict]) -> dict:
    legacy_builder = SOURCE_RUN.parents[0] / "scripts" / "build_omega_book_v02.py"
    spec = importlib.util.spec_from_file_location("omega_v02_overlap_reference", legacy_builder)
    if spec is None or spec.loader is None:
        raise RuntimeError("exact overlap reference unavailable")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    module.RUN = RUN
    return module.exact_overlap(items)


def locate_long_runs(items: list[dict], texts: dict[str, str]) -> dict:
    ledger = RUN / "results" / "EXACT-8GRAM-SOURCE-SPAN-LEDGER-V01.jsonl.gz"
    toks = {item["item_id"]: tokenize(texts[item["item_id"]]) for item in items}
    runs: set[tuple[str, int, str, int, int]] = set()
    maximum = 0
    with gzip.open(ledger, "rt", encoding="utf-8") as stream:
        for line in stream:
            row = json.loads(line)
            by = defaultdict(list)
            for occurrence in row["occurrences"]:
                by[occurrence["split"]].append(occurrence)
            for left in by.get("dev", []):
                for right in by.get("confirm", []):
                    a = toks[left["item_id"]]
                    b = toks[right["item_id"]]
                    i, j = int(left["token_start"]), int(right["token_start"])
                    if a[i:i + NGRAM] != b[j:j + NGRAM]:
                        continue
                    lo = 0
                    while i - lo - 1 >= 0 and j - lo - 1 >= 0 and a[i - lo - 1] == b[j - lo - 1]:
                        lo += 1
                    hi = NGRAM
                    while i + hi < len(a) and j + hi < len(b) and a[i + hi] == b[j + hi]:
                        hi += 1
                    length = lo + hi
                    maximum = max(maximum, length)
                    if length >= 16:
                        runs.add((left["item_id"], i - lo, right["item_id"], j - lo, length))
    return {"max_shared_consecutive_words": maximum, "shared_runs_ge_16_words": len(runs), "run_witnesses": [{"dev_item": a, "dev_token_start": b, "confirm_item": c, "confirm_token_start": d, "word_count": n} for a, b, c, d, n in sorted(runs)]}


def build_lexical(items: list[dict]) -> dict:
    c14 = ROOT / "experiments" / "lg-c01-intervention-observatory-v01"
    implementation = c14 / "substrates" / "vesper" / "v5_contact" / "voice_echo00.py"
    sys.path.insert(0, str(c14))
    from substrates.vesper.v5_contact.voice_echo00 import LexicalStore8MiB
    docs = [x["text"] for x in items if x["split"] == "dev"]
    store = LexicalStore8MiB(max_vocab=6500, dim_ri=128, top_ppmi_cols=96, seed=26500)
    fit = store.fit_corpus(docs)
    output = RUN / "index" / "OMEGA-LEXICAL-STORE-V03.json"
    output.parent.mkdir(parents=True, exist_ok=True)
    saved = store.save_metered(output)
    return {"implementation": "Vesper LexicalStore8MiB", "implementation_sha256": sha(implementation.read_bytes()), "dev_documents": len(docs), "fit": fit, "output": {"path": output.relative_to(RUN).as_posix(), **saved}, "ceiling_bytes": 8 * 1024 * 1024}


def main() -> None:
    if RUN.exists():
        raise SystemExit(f"preserve existing attempt; output exists: {RUN}")
    start_cpu, start_wall = time.process_time(), time.perf_counter()
    RUN.mkdir(parents=True)
    try:
        manifest, manifest_bytes = read_locked_source_manifest()
        shutil.copytree(SOURCE_RUN / "sources", RUN / "sources")
        (RUN / "reproducibility").mkdir(parents=True, exist_ok=True)
        items, texts = load_old_items(manifest)
        prior_categories = prior_overlap_categories(manifest)
        split_ref = write_split_lock(items)
        raw_outputs = write_raw(items)
        # Copy the known-good overlap reference code into the new, independent workspace.
        reference = SOURCE_RUN.parent / "scripts" / "build_omega_book_v02.py"
        shutil.copy2(reference, RUN / "reproducibility" / "exact_overlap_reference_v02.py")
        shutil.copy2(Path(__file__), RUN / "reproducibility" / "build_omega_book_v03.py")
        overlap = run_overlap(items)
        long_runs = locate_long_runs(items, texts)
        overlap_classes = classify_remaining_overlap(prior_categories, texts)
        duplicates = defaultdict(list)
        for item in items:
            duplicates[item["text_sha256"]].append(item["item_id"])
        duplicate_groups = [v for v in duplicates.values() if len(v) > 1]
        dev_count = sum(x["split"] == "dev" for x in items)
        confirm_count = len(items) - dev_count
        lexical = build_lexical(items)
        families = defaultdict(set)
        for item in items:
            families[item["split_group"]].add(item["split"])
        crossed = [g for g, s in sorted(families.items()) if len(s) != 1]
        # Residual keys inherit a class only when their normalized eight-word sequence
        # was source-span reviewed in v02 and every reviewed context agreed.
        positions = sum(max(0, len(tokenize(x["text"])) - 7) for x in items)
        incidental_count = overlap_classes["counts"].get("incidental_normative_idiom", 0)
        incidental_rate = incidental_count / max(1, positions)
        gates = {
            "family_crossings_zero": len(crossed) == 0,
            "exact_duplicate_documents_zero": len(duplicate_groups) == 0,
            "unstripped_boilerplate_or_bit_rulers_zero": overlap_classes["counts"].get("unstripped_boilerplate_or_diagram", 0) == 0,
            "non_boilerplate_shared_runs_ge_16_words_zero": long_runs["shared_runs_ge_16_words"] == 0,
            "incidental_8gram_residual_within_cap": incidental_count <= 25 or incidental_rate <= 0.0005,
            "dev_lexical_image_le_8mib": int(lexical["output"]["bytes_on_disk"]) <= 8 * 1024 * 1024,
        }
        gates["residual_overlap_unclassified_zero"] = overlap_classes["unclassified_key_count"] == 0
        status = "PASS_15A_V03_PRESEAL" if all(gates.values()) else "HOLD_15A_V03_PRESEAL_GATE"
        item_rows = [{k: v for k, v in x.items() if k != "text"} for x in items]
        source_manifest = {
            "schema_version": "OMEGA-BOOK-V03-SOURCE-MANIFEST-v1",
            "campaign": "OMEGA-BOOK-V03",
            "attempt": ATTEMPT,
            "status": status,
            "scientific_qualification": "HOLD",
            "derived_from": {"v02_source_manifest_sha256": sha(manifest_bytes), "v02_diag_result": "DIAG_COMPLETE_NO_MISSED_DERIVATION_FAMILY", "note": "v02 remains immutable; old split labels discarded before new hash assignment."},
            "canonicalizer": {"name": "RFC-PRESPLIT-CANONICALIZER-V01", "description": "RFC front matter, page heads/feet, references, BCP 14 section, IANA template lines, and recognized wire bit-ruler lines removed before family assignment."},
            "split_lock": split_ref,
            "item_count": len(item_rows),
            "split_counts": {"dev": dev_count, "confirm": confirm_count},
            "source_items": item_rows,
            "source_snapshots": manifest["source_snapshots"],
            "raw_outputs": raw_outputs,
            "limitations": ["Source bytes derive from the existing v02 acquisition; this is a new canonicalized split, not a new source acquisition.", "No 15B Omega scoring or confirmation-set access occurred.", "Residual overlap is not certified unless the exact pre-seal gate passes."],
        }
        mbytes = json.dumps(source_manifest, ensure_ascii=False, separators=(",", ":")).encode() + b"\n"
        zipped = gzip.compress(mbytes, compresslevel=9, mtime=0)
        (RUN / "SOURCE-MANIFEST-V01.json.gz").write_bytes(zipped)
        receipt = {
            "schema_version": "OMEGA-BOOK-V03-PRESEAL-RECEIPT-v1",
            "campaign": "OMEGA-BOOK-V03", "attempt": ATTEMPT, "created_at_utc": utc_now(),
            "status": status, "scientific_qualification": "HOLD", "input_manifest_sha256": sha(manifest_bytes),
            "new_manifest": {"path": "SOURCE-MANIFEST-V01.json.gz", "bytes": len(zipped), "sha256": sha(zipped), "uncompressed_sha256": sha(mbytes)},
            "split_lock": split_ref, "split_counts": {"dev": dev_count, "confirm": confirm_count},
            "family_crossings": crossed, "duplicate_document_groups": duplicate_groups,
            "canonicalization_removal_counts": dict(sum((Counter(x["canonicalization_removals"]) for x in items), Counter())),
            "overlap": overlap, "long_shared_runs": long_runs,
            "overlap_classification": overlap_classes,
            "incidental_overlap_denominator": {"definition": "all document-bounded 8-gram positions in both splits", "positions": positions, "incidental_unique_8gram_count": incidental_count, "fraction": incidental_rate, "cap": "<=0.05% or <=25; legacy class inherited only for an identical normalized key with unanimous prior source-span classification"},
            "lexical_image": lexical, "gates": gates,
            "disposition": "HOLD_NO_RESHUFFLE" if status.startswith("HOLD") else "PRESEAL_CANDIDATE_ONLY",
            "authority": {"15B_omega": "CLOSED", "15C_15E": "CLOSED", "qualification": "HOLD"},
            "resource": {"cpu_seconds": round(time.process_time() - start_cpu, 6), "wall_seconds": round(time.perf_counter() - start_wall, 6), "cpu_cap_seconds": 108.0},
            "script_sha256": sha(Path(__file__).read_bytes()),
        }
        (RUN / "15A-V03-PRESEAL-RECEIPT-V01.json").write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        manifest_rows = []
        for path in sorted(p for p in RUN.rglob("*") if p.is_file() and p.name != "SHA256-MANIFEST-V01.json"):
            data = path.read_bytes()
            manifest_rows.append({"path": path.relative_to(RUN).as_posix(), "bytes": len(data), "sha256": sha(data)})
        (RUN / "SHA256-MANIFEST-V01.json").write_text(json.dumps({"schema_version": "OMEGA-BOOK-V03-SHA256-MANIFEST-v1", "files": manifest_rows}, indent=2) + "\n", encoding="utf-8")
        print(json.dumps({"status": status, "cpu_seconds": receipt["resource"]["cpu_seconds"], "items": len(items), "dev": dev_count, "confirm": confirm_count, "cross_split_8grams": overlap["unique_cross_split_8grams"], "long_runs_ge16": long_runs["shared_runs_ge_16_words"], "lexical_bytes": lexical["output"]["bytes_on_disk"], "gates": gates, "run": str(RUN)}, indent=2))
    except Exception as exc:
        failure = {"campaign": "OMEGA-BOOK-V03", "attempt": ATTEMPT, "status": "FAILED_OR_PARTIAL", "error_type": type(exc).__name__, "error": str(exc), "cpu_seconds": round(time.process_time() - start_cpu, 6), "wall_seconds": round(time.perf_counter() - start_wall, 6), "time_utc": utc_now()}
        (RUN / "BUILD-FAILURE-RECEIPT-V01.json").write_text(json.dumps(failure, indent=2) + "\n", encoding="utf-8")
        raise


if __name__ == "__main__":
    main()
