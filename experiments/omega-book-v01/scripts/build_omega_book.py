"""Build the Omega Book v01 acquisition pack from pinned, attributed sources.

All network acquisition uses curl.exe with normal Windows certificate checking.
The script writes only inside this campaign directory and temporary source cache.
"""
from __future__ import annotations

import ast
import bz2
import csv
import gzip
import hashlib
import html
import json
import os
import re
import subprocess
import sys
import sysconfig
import tempfile
import time
import tokenize
import unicodedata
import xml.etree.ElementTree as ET
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from urllib.parse import urlencode

HERE = Path(__file__).resolve().parent.parent
REPO = HERE.parents[1]
C14 = REPO / "experiments" / "lg-c01-intervention-observatory-v01"
C14_MANIFEST = C14 / "results" / "commission14" / "C14-CORPUS-MANIFEST.json"
UA = "OmegaBookCorpus/0.1 (source acquisition and research evaluation)"
OPENSTAX_SHA = "db44eb99e9aa1d918fd8cf182f82ccdece9c7b11"
OPENSTAX_BASE = f"https://raw.githubusercontent.com/openstax/osbooks-university-physics-bundle/{OPENSTAX_SHA}/"
TATOEBA_URL = "https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences_detailed.tsv.bz2"
TATOEBA_RATE = 5  # Keep records whose stable sentence-id digest is in 5/100 buckets.
WIKI_PAGES_PER_CATEGORY = 16
BYTE_MIN = 10 * 1024 * 1024
BYTE_MAX = 25 * 1024 * 1024
LEXICAL_MAX = 8 * 1024 * 1024
DROP_CNXML = {"figure", "media", "table", "note", "exercise", "solution", "answer", "footnote"}
WIKI_GROUPS = {
    "dev": ["Science", "Physics", "Technology"],
    "confirm": ["Everyday_life", "Society", "Language"],
}
PHYSICS_MODULES = [
    ("m58269", "The Scope and Scale of Physics"),
    ("m58270", "Units and Standards"),
    ("m58272", "Dimensional Analysis"),
    ("m58277", "Scalars and Vectors"),
    ("m58282", "Position, Displacement, and Average Velocity"),
    ("m58284", "Average and Instantaneous Acceleration"),
    ("m58285", "Motion with Constant Acceleration"),
    ("m58295", "Forces"),
    ("m58297", "Newton's Second Law"),
    ("m58304", "Friction"),
    ("m58306", "Drag Force and Terminal Speed"),
    ("m58312", "Potential Energy of a System"),
    ("m58314", "Conservation of Energy"),
]
PHYSICS_DEV_MODULES = {"m58269", "m58270", "m58272", "m58277"}
RFC_SPLITS = {
    "dev": ["rfc9110", "rfc9111", "rfc9112", "rfc9113"],
    "confirm": ["rfc9114", "rfc8446", "rfc9000", "rfc9293"],
}
GUTENBERG = [
    {"ebook": 21, "title": "Three Hundred Aesop's Fables", "author": "Aesop", "translator": "George Fyler Townsend", "split": "dev"},
    {"ebook": 1342, "title": "Pride and Prejudice", "author": "Jane Austen", "translator": None, "split": "dev"},
    {"ebook": 1661, "title": "The Adventures of Sherlock Holmes", "author": "Arthur Conan Doyle", "translator": None, "split": "confirm"},
    {"ebook": 84, "title": "Frankenstein; or, The Modern Prometheus", "author": "Mary Shelley", "translator": None, "split": "confirm"},
]


def now_utc() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def curl_bytes(url: str) -> bytes:
    result = subprocess.run(
        ["curl.exe", "-fsSL", "--retry", "3", "--retry-all-errors", "--max-time", "120", "-A", UA, url],
        capture_output=True,
    )
    if result.returncode:
        message = result.stderr.decode("utf-8", errors="replace")[-800:]
        raise RuntimeError(f"source fetch failed ({result.returncode}) for {url}: {message}")
    return result.stdout


def curl_to_file(url: str, path: Path) -> dict[str, Any]:
    headers = path.with_suffix(path.suffix + ".headers")
    subprocess.run(
        ["curl.exe", "-fsSL", "--retry", "3", "--retry-all-errors", "--max-time", "300", "-A", UA, "-D", str(headers), "-o", str(path), url],
        check=True,
        capture_output=True,
    )
    header_text = headers.read_text(encoding="latin-1", errors="replace")
    headers.unlink(missing_ok=True)
    blocks = re.split(r"\r?\n\r?\n", header_text.strip())
    final = blocks[-1] if blocks else ""
    fields: dict[str, str] = {}
    for line in final.splitlines()[1:]:
        if ":" in line:
            key, value = line.split(":", 1)
            fields[key.lower().strip()] = value.strip()
    body = path.read_bytes()
    return {"url": url, "bytes": len(body), "sha256": sha256(body), "etag": fields.get("etag"), "last_modified": fields.get("last-modified")}


def api_json(url: str) -> dict[str, Any]:
    return json.loads(curl_bytes(url).decode("utf-8"))


def add_item(items: list[dict[str, Any]], **item: Any) -> None:
    item.setdefault("acquired_at_utc", now_utc())
    preserve_text = item.pop("preserve_text", False)
    if not preserve_text:
        item["text"] = item["text"].strip()
    if item["text"]:
        items.append(item)


def normalized_paragraphs(text: str) -> str:
    text = text.replace("\r\n", "\n").replace("\r", "\n").replace("\x0c", "\n")
    lines = [re.sub(r"\s+", " ", line).strip() for line in text.split("\n")]
    paragraphs: list[str] = []
    current: list[str] = []
    for line in lines:
        if not line:
            if current:
                paragraphs.append(" ".join(current))
                current = []
        else:
            current.append(line)
    if current:
        paragraphs.append(" ".join(current))
    return "\n\n".join(paragraphs).strip()


def remove_balanced(source: str, opening: str, closing: str) -> str:
    out: list[str] = []
    i = 0
    while i < len(source):
        if source.startswith(opening, i):
            depth = 1
            i += len(opening)
            while i < len(source) and depth:
                if source.startswith(opening, i):
                    depth += 1
                    i += len(opening)
                elif source.startswith(closing, i):
                    depth -= 1
                    i += len(closing)
                else:
                    i += 1
            out.append(" ")
        else:
            out.append(source[i])
            i += 1
    return "".join(out)


def wiki_plaintext(wikitext: str) -> str:
    text = re.sub(r"<!--.*?-->", " ", wikitext, flags=re.S)
    text = re.sub(r"<ref\b[^>]*>.*?</ref\s*>", " ", text, flags=re.I | re.S)
    text = re.sub(r"<ref\b[^>]*/\s*>", " ", text, flags=re.I)
    kept: list[str] = []
    in_table = 0
    for line in text.splitlines():
        if line.lstrip().startswith("{|"):
            in_table += 1
        if not in_table:
            kept.append(line)
        if line.lstrip().startswith("|}") and in_table:
            in_table -= 1
    text = remove_balanced("\n".join(kept), "{{", "}}")
    text = re.sub(r"\[\[(?:File|Image|Category):[^\]]*\]\]", " ", text, flags=re.I)
    text = re.sub(r"\[\[([^\]|]+)\|([^\]]+)\]\]", r"\2", text)
    text = re.sub(r"\[\[([^\]]+)\]\]", r"\1", text)
    text = re.sub(r"\[(?:https?://\S+\s+)([^\]]+)\]", r"\1", text)
    text = re.sub(r"\[https?://[^\]]+\]", " ", text)
    text = re.sub(r"<[^>]+>", " ", text)
    text = re.sub(r"'{2,5}", "", text)
    text = re.sub(r"^\s*=+.*?=+\s*$", "", text, flags=re.M)
    text = re.sub(r"^\s*[*#;:]+\s*", "", text, flags=re.M)
    text = re.sub(r"\[\[[^:\]]+:[^\]]+\]\]", " ", text)
    return normalized_paragraphs(html.unescape(text))


def clean_gutenberg(data: bytes) -> str:
    raw = data.decode("utf-8-sig", errors="replace")
    start = re.search(r"^\*{3}\s*START OF (?:THE|THIS) PROJECT GUTENBERG EBOOK[^\n]*\n", raw, re.I | re.M)
    end = re.search(r"^\*{3}\s*END OF (?:THE|THIS) PROJECT GUTENBERG EBOOK[^\n]*", raw, re.I | re.M)
    if not start or not end or end.start() <= start.end():
        raise ValueError("Project Gutenberg start/end markers were not found")
    return normalized_paragraphs(raw[start.end():end.start()])


def cnxml_extract(data: bytes) -> str:
    root = ET.fromstring(data)
    chunks: list[str] = []
    titles: list[str] = []

    def walk(element: ET.Element, blocked: bool = False) -> None:
        tag = element.tag.rsplit("}", 1)[-1].lower()
        blocked = blocked or tag in DROP_CNXML
        if blocked:
            return
        if tag == "title" and element.text:
            titles.append(element.text)
        if element.text:
            chunks.append(element.text)
        for child in list(element):
            walk(child)
            if child.tail:
                chunks.append(child.tail)
        if tag in {"title", "para", "section", "definition", "example", "item"}:
            chunks.append("\n\n")

    walk(root)
    text = normalized_paragraphs("".join(chunks))
    title = titles[0] if titles else ""
    if title and text.lower().startswith(title.lower()):
        text = text[len(title):].strip()
    return text


def python_stdlib_items(items: list[dict[str, Any]], python_meta: dict[str, Any]) -> None:
    manifest = json.loads(C14_MANIFEST.read_text(encoding="utf-8"))
    split_data = manifest["partition_a_stdlib"]
    stdlib = Path(sysconfig.get_path("stdlib"))
    version = sys.version.split()[0]
    if version != "3.13.15":
        raise RuntimeError(f"C14 source split is pinned to Python 3.13.15, found {version}")
    mismatches: list[str] = []
    for entry in split_data["files"]:
        source = stdlib / entry["relpath"]
        original = source.read_bytes()
        source_hash = sha256(original)
        if source_hash != entry["sha256"]:
            mismatches.append(entry["relpath"])
            continue
        with tokenize.open(source) as handle:
            tree = ast.parse(handle.read(), filename=entry["relpath"])
        docs = [ast.get_docstring(node) for node in ast.walk(tree) if isinstance(node, (ast.Module, ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef))]
        docs = [doc for doc in docs if doc]
        text = normalized_paragraphs("\n\n".join(docs))
        if not text:
            continue
        add_item(
            items,
            item_id=f"python-stdlib-{entry['relpath'].replace('/', '_').replace('\\\\', '_')}",
            register="technical_procedural",
            split="confirm" if entry["split"] in {"held_out", "confirm"} else "dev",
            title=entry["relpath"],
            author="Python Software Foundation and Python contributors",
            contributor=None,
            source_url=f"https://github.com/python/cpython/tree/v{version}",
            source_revision=f"local CPython {version}; source path {source}",
            source_sha256=source_hash,
            license="PSF-2.0",
            license_url="https://docs.python.org/3/license.html",
            extraction="Python AST docstrings in ast.walk order; paragraph whitespace normalized",
            text=text,
            doc_count=len(docs),
            split_group=f"python-file:{entry['relpath']}",
        )
    if mismatches:
        raise RuntimeError(f"C14 Python source hashes changed: {mismatches[:5]}; no source was admitted")
    python_meta.update({"runtime": version, "stdlib_root": str(stdlib), "source_manifest": str(C14_MANIFEST), "source_manifest_sha256": sha256(C14_MANIFEST.read_bytes()), "files_expected": len(split_data["files"]), "docstrings_expected": split_data["total_docstrings"], "file_split_policy": "inherit exact C14 per-file dev/held_out assignment; held_out mapped to confirm"})


def openstax_items(items: list[dict[str, Any]], snapshot: dict[str, Any]) -> None:
    license_data = curl_bytes(OPENSTAX_BASE + "LICENSE")
    license_text = license_data.decode("utf-8", errors="replace")
    if "Attribution 4.0 International" not in license_text:
        raise RuntimeError("Pinned OpenStax repository LICENSE does not state CC BY 4.0")
    license_hash = sha256(license_data)
    for module, expected_title in PHYSICS_MODULES:
        url = OPENSTAX_BASE + f"modules/{module}/index.cnxml"
        data = curl_bytes(url)
        root = ET.fromstring(data)
        titles = [node.text for node in root.iter() if node.tag.rsplit("}", 1)[-1].lower() == "title" and node.text]
        actual_title = titles[0] if titles else expected_title
        if actual_title.casefold() != expected_title.casefold():
            raise RuntimeError(f"Pinned CNXML title mismatch for {module}: {actual_title!r}")
        text = cnxml_extract(data)
        add_item(
            items,
            item_id=f"openstax-university-physics-{module}",
            register="physical_science",
            split="dev" if module in PHYSICS_DEV_MODULES else "confirm",
            title=actual_title,
            author="Samuel J. Ling, Jeff Sanny, William Moebs; module contributors credited in the source edition",
            contributor="OpenStax CNXML module",
            source_url=url,
            source_revision=f"git commit {OPENSTAX_SHA}; module {module}",
            source_sha256=sha256(data),
            license="CC BY 4.0",
            license_url=OPENSTAX_BASE + "LICENSE",
            license_evidence_sha256=license_hash,
            book_attribution="OpenStax, University Physics, Volume 1, Samuel J. Ling, Jeff Sanny, and William Moebs, https://openstax.org/details/books/university-physics-volume-1; exact pinned repository source revision.",
            extraction="CNXML prose; figures, media, tables, notes, exercises, solutions, answers, and footnotes excluded; paragraph whitespace normalized",
            text=text,
            split_group=f"openstax-chapter:{'1' if module in {'m58269', 'm58270', 'm58272'} else '2' if module == 'm58277' else '3' if module in {'m58282', 'm58284', 'm58285'} else '4' if module in {'m58295', 'm58297', 'm58304', 'm58306'} else '5'}",
        )
    snapshot.update({"repository": "openstax/osbooks-university-physics-bundle", "revision": OPENSTAX_SHA, "license": "CC BY 4.0 at pinned revision", "license_url": OPENSTAX_BASE + "LICENSE", "license_evidence_sha256": license_hash, "module_count": len(PHYSICS_MODULES), "module_ids": [mid for mid, _ in PHYSICS_MODULES], "policy": "Only the exact pinned commit is admitted; later OpenStax editions with different terms are excluded. Non-prose/attributed visual and callout material is excluded."})


def gutenberg_items(items: list[dict[str, Any]], temp: Path, snapshot: list[dict[str, Any]]) -> None:
    for info in GUTENBERG:
        ebook = info["ebook"]
        url = f"https://www.gutenberg.org/cache/epub/{ebook}/pg{ebook}.txt"
        path = temp / f"pg{ebook}.txt"
        fetched = curl_to_file(url, path)
        text = clean_gutenberg(path.read_bytes())
        author_group = info["author"]
        add_item(
            items,
            item_id=f"gutenberg-{ebook}",
            register="historical_literary",
            split=info["split"],
            title=info["title"],
            author=info["author"],
            translator=info["translator"],
            contributor=None,
            source_url=f"https://www.gutenberg.org/ebooks/{ebook}",
            source_revision=f"Project Gutenberg ebook {ebook}; retrieved {now_utc()}",
            source_sha256=fetched["sha256"],
            source_bytes=fetched["bytes"],
            license="Public domain in the United States per item record",
            license_url=f"https://www.gutenberg.org/ebooks/{ebook}",
            extraction="Plain-text body between Project Gutenberg start/end markers; boilerplate excluded; paragraphs normalized",
            text=text,
            split_group=f"gutenberg-author:{author_group}",
            register_label="HISTORICAL_LITERARY",
        )
        snapshot.append({"source_id": f"PG-{ebook}", **fetched, "item_url": f"https://www.gutenberg.org/ebooks/{ebook}", "split": info["split"], "author_group": author_group})


def rfc_items(items: list[dict[str, Any]], snapshot: list[dict[str, Any]]) -> None:
    for split, names in RFC_SPLITS.items():
        for name in names:
            url = f"https://www.rfc-editor.org/rfc/{name}.txt"
            data = curl_bytes(url)
            text = data.decode("utf-8", errors="replace")
            rfc_num = name.removeprefix("rfc")
            title_match = re.search(r"^\s*([A-Z][^\n]{5,120})\s*$", text, re.M)
            title = title_match.group(1).strip() if title_match else f"RFC {rfc_num}"
            copyright_lines = [line.strip() for line in text.splitlines() if "Copyright" in line or "IETF Trust" in line][:5]
            add_item(
                items,
                item_id=name,
                register="technical_procedural",
                split=split,
                title=title,
                author="IETF contributors; attribution recorded in the RFC itself",
                contributor=None,
                source_url=url,
                source_revision=f"RFC {rfc_num} immutable numbered publication; retrieved {now_utc()}",
                source_sha256=sha256(data),
                license="IETF Trust Legal Provisions 5.0; item copyright notice retained",
                license_url="https://trustee.ietf.org/documents/trust-legal-provisions/",
                extraction="Exact RFC Editor plaintext bytes; no content edits",
                text=text,
                raw_bytes=data,
                preserve_text=True,
                exact_source_text_sha256=sha256(data),
                copyright_notice=copyright_lines,
                split_group=f"rfc:{rfc_num}",
            )
            snapshot.append({"source_id": f"RFC-{rfc_num}", "url": url, "bytes": len(data), "sha256": sha256(data), "split": split, "copyright_notice": copyright_lines})


def wiki_category_members(lang: str, category: str) -> list[str]:
    query = urlencode({"action": "query", "list": "categorymembers", "cmtitle": f"Category:{category}", "cmtype": "page", "cmlimit": "500", "cmprop": "title|ids", "format": "json", "formatversion": "2"})
    data = api_json(f"https://{lang}.wikipedia.org/w/api.php?{query}")
    return [row["title"] for row in data.get("query", {}).get("categorymembers", []) if row.get("ns", 0) == 0]


def wiki_candidates(snapshot: list[dict[str, Any]]) -> list[tuple[str, str, str, str]]:
    grouped: dict[tuple[str, str, str], list[str]] = {}
    split_by_title: dict[str, set[str]] = defaultdict(set)
    for lang in ("simple", "en"):
        for split, categories in WIKI_GROUPS.items():
            for category in categories:
                titles = wiki_category_members(lang, category)
                grouped[(lang, split, category)] = titles
                for title in titles:
                    split_by_title[title.casefold()].add(split)
                snapshot.append({"wiki": lang, "category": category, "split": split, "candidate_count": len(titles), "category_url": f"https://{lang}.wikipedia.org/wiki/Category:{category}", "acquisition_at_utc": now_utc()})
    conflicts = {title for title, splits in split_by_title.items() if len(splits) > 1}
    selected: list[tuple[str, str, str, str]] = []
    seen: set[tuple[str, str]] = set()
    for (lang, split, category), titles in sorted(grouped.items()):
        eligible = [t for t in titles if t.casefold() not in conflicts]
        eligible.sort(key=lambda t: hashlib.sha256(f"omega-book-v01:{lang}:{split}:{category}:{t}".encode()).digest())
        count = 0
        for title in eligible:
            key = (lang, title.casefold())
            if key in seen:
                continue
            seen.add(key)
            selected.append((lang, split, category, title))
            count += 1
            if count >= WIKI_PAGES_PER_CATEGORY:
                break
    return selected


def wiki_plaintext_items(items: list[dict[str, Any]], snapshot: list[dict[str, Any]]) -> None:
    candidates = wiki_candidates(snapshot)
    for lang in ("simple", "en"):
        lang_rows = [row for row in candidates if row[0] == lang]
        for offset in range(0, len(lang_rows), 20):
            batch = lang_rows[offset:offset + 20]
            titles = "|".join(row[3] for row in batch)
            query = urlencode({"action": "query", "prop": "pageprops|revisions", "ppprop": "disambiguation", "rvslots": "main", "rvprop": "ids|timestamp|user|content", "titles": titles, "format": "json", "formatversion": "2"})
            data = api_json(f"https://{lang}.wikipedia.org/w/api.php?{query}")
            for page in data.get("query", {}).get("pages", []):
                if page.get("missing") is not None or "disambiguation" in page.get("pageprops", {}):
                    continue
                revisions = page.get("revisions", [])
                if not revisions:
                    continue
                rev = revisions[0]
                wikitext = rev.get("slots", {}).get("main", {}).get("content", "")
                text = wiki_plaintext(wikitext)
                if len(text) < 300:
                    continue
                match = next((row for row in batch if row[3].casefold() == page["title"].casefold()), None)
                if not match:
                    continue
                _, split, category, _ = match
                revid = int(rev["revid"])
                revision_url = f"https://{lang}.wikipedia.org/w/index.php?oldid={revid}"
                add_item(
                    items,
                    item_id=f"wikipedia-{lang}-{revid}",
                    register="encyclopedia_reference",
                    split=split,
                    title=page["title"],
                    author="Wikipedia contributors",
                    contributor=rev.get("user"),
                    source_url=revision_url,
                    source_revision=f"pageid {page['pageid']}; revision {revid}; timestamp {rev.get('timestamp')}",
                    source_sha256=sha256(wikitext.encode("utf-8")),
                    license="CC BY-SA 4.0; article revision attribution retained",
                    license_url="https://en.wikipedia.org/wiki/Wikipedia:Copyrights",
                    extraction="Pinned revision wikitext; templates, tables, refs, file/media links, and markup removed; plaintext paragraphs retained",
                    text=text,
                    split_group=f"wiki-category:{lang}:{category}",
                    revision_id=revid,
                    page_id=page["pageid"],
                    revision_timestamp=rev.get("timestamp"),
                    revision_user=rev.get("user"),
                    selected_category=category,
                )


def tatoeba_items(items: list[dict[str, Any]], temp: Path, snapshot: list[dict[str, Any]]) -> None:
    archive = temp / "eng_sentences_detailed.tsv.bz2"
    fetched = curl_to_file(TATOEBA_URL, archive)
    total_english = 0
    admitted = 0
    with bz2.open(archive, "rt", encoding="utf-8", errors="replace", newline="") as handle:
        reader = csv.reader(handle, delimiter="\t", quotechar='"')
        for row in reader:
            if len(row) < 6 or row[1] != "eng":
                continue
            total_english += 1
            sentence_id, _, sentence, username, date_added, date_modified = row[:6]
            username = username.strip()
            sentence = re.sub(r"\s+", " ", sentence).strip()
            if not username or len(sentence) < 20:
                continue
            sample = int.from_bytes(hashlib.sha256(f"omega-book-v01:sentence:{sentence_id}".encode()).digest()[:4], "big") % 100
            if sample >= TATOEBA_RATE:
                continue
            author_bucket = int.from_bytes(hashlib.sha256(f"omega-book-v01:author:{username}".encode()).digest()[:4], "big") % 5
            split = "confirm" if author_bucket == 0 else "dev"
            add_item(
                items,
                item_id=f"tatoeba-{sentence_id}",
                register="contemporary_sentence_fragments",
                split=split,
                title=f"Tatoeba sentence {sentence_id}",
                author=username,
                contributor=username,
                source_url=f"https://tatoeba.org/en/sentences/show/{sentence_id}",
                source_revision=f"English detailed export; sentence {sentence_id}; added {date_added}; modified {date_modified}",
                source_sha256=fetched["sha256"],
                license="CC BY 2.0 France; sentence-level contributor attribution required",
                license_url="https://tatoeba.org/en/downloads",
                extraction="English field from detailed TSV; sentence whitespace normalized; sentence ID and contributor preserved",
                text=sentence,
                split_group=f"tatoeba-contributor:{username}",
                sentence_id=sentence_id,
                date_added=date_added,
                date_modified=date_modified,
            )
            admitted += 1
    snapshot.append({"source_id": "Tatoeba-English-detailed-export", **fetched, "source_url": TATOEBA_URL, "license": "CC BY 2.0 France", "english_rows_seen": total_english, "selected_rows": admitted, "selection": f"sentence-id digest modulo 100 < {TATOEBA_RATE}; contributor digest modulo 5 assigns one fifth to confirm; rows without username excluded", "last_modified": fetched.get("last_modified")})


def write_corpora(items: list[dict[str, Any]]) -> tuple[dict[str, Any], int]:
    raw_root = HERE / "raw"
    raw_root.mkdir(parents=True, exist_ok=True)
    by_split_register: dict[tuple[str, str], list[dict[str, Any]]] = defaultdict(list)
    for item in items:
        by_split_register[(item["split"], item["register"])].append(item)
    outputs: dict[str, Any] = {}
    total_bytes = 0
    for (split, register), rows in sorted(by_split_register.items()):
        rows.sort(key=lambda x: x["item_id"])
        path = raw_root / split / f"{register}.txt"
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("wb") as handle:
            for item in rows:
                body = item.get("raw_bytes", item["text"].encode("utf-8"))
                item["corpus_path"] = path.relative_to(HERE).as_posix()
                item["byte_start"] = handle.tell()
                handle.write(body)
                item["byte_end"] = handle.tell()
                item["text_bytes"] = len(body)
                item["text_sha256"] = sha256(body)
                handle.write(b"\n\n")
        data = path.read_bytes()
        total_bytes += len(data)
        outputs[path.relative_to(HERE).as_posix()] = {"bytes": len(data), "sha256": sha256(data), "item_count": len(rows)}
    return outputs, total_bytes


def build_lexical_store(items: list[dict[str, Any]]) -> dict[str, Any]:
    sys.path.insert(0, str(C14))
    from substrates.vesper.v5_contact.voice_echo00 import LexicalStore8MiB

    train_texts = [row["text"] for row in items if row["split"] == "dev"]
    source_file = C14 / "substrates" / "vesper" / "v5_contact" / "voice_echo00.py"
    source_hash = sha256(source_file.read_bytes())
    before = time.process_time()
    wall = time.perf_counter()
    store = LexicalStore8MiB(max_vocab=6500, dim_ri=128, top_ppmi_cols=96, seed=26500)
    fit = store.fit_corpus(train_texts)
    index_path = HERE / "index" / "OMEGA-LEXICAL-STORE-V01.json"
    result = store.save_metered(index_path)
    elapsed_cpu = time.process_time() - before
    elapsed_wall = time.perf_counter() - wall
    if result["bytes_on_disk"] > LEXICAL_MAX:
        raise RuntimeError(f"lexical image {result['bytes_on_disk']} exceeds {LEXICAL_MAX}")
    return {
        "status": "BUILT_WITHIN_8MIB",
        "implementation": "C14 LexicalStore8MiB from v5_contact/voice_echo00.py",
        "implementation_sha256": source_hash,
        "config": {"max_vocab": 6500, "dim_ri": 128, "top_ppmi_cols": 96, "seed": 26500},
        "fit": fit,
        "source_documents": len(train_texts),
        "cpu_seconds": round(elapsed_cpu, 6),
        "wall_seconds": round(elapsed_wall, 6),
        "output": {"path": index_path.relative_to(HERE).as_posix(), **result},
    }


def main() -> None:
    if (HERE / "raw").exists():
        raise SystemExit("raw/ already exists; preserve this attempt and use a new Omega version for a rebuild")
    started = now_utc()
    items: list[dict[str, Any]] = []
    source_snapshots: dict[str, Any] = {"acquired_at_utc": started, "wiki_category_snapshots": [], "gutenberg_files": [], "rfcs": []}
    python_meta: dict[str, Any] = {}
    openstax_meta: dict[str, Any] = {}
    python_stdlib_items(items, python_meta)
    openstax_items(items, openstax_meta)
    rfc_items(items, source_snapshots["rfcs"])
    wiki_plaintext_items(items, source_snapshots["wiki_category_snapshots"])
    with tempfile.TemporaryDirectory(prefix="omega-book-v01-") as temp_name:
        temp = Path(temp_name)
        gutenberg_items(items, temp, source_snapshots["gutenberg_files"])
        tatoeba_items(items, temp, source_snapshots.setdefault("tatoeba", []))
    outputs, total_bytes = write_corpora(items)
    if not BYTE_MIN <= total_bytes <= BYTE_MAX:
        raise RuntimeError(f"staged plaintext is {total_bytes} bytes, outside {BYTE_MIN}..{BYTE_MAX}; do not index this run")
    lexical = build_lexical_store(items)
    if lexical["status"] != "BUILT_WITHIN_8MIB":
        raise RuntimeError("lexical image failed the size gate")
    registers = defaultdict(lambda: {"dev_items": 0, "confirm_items": 0, "dev_bytes": 0, "confirm_bytes": 0})
    for item in items:
        row = registers[item["register"]]
        row[f"{item['split']}_items"] += 1
        row[f"{item['split']}_bytes"] += item["text_bytes"]
    manifest = {
        "schema_version": "OMEGA-BOOK-SOURCE-MANIFEST-v1",
        "campaign": "OMEGA-BOOK-V01",
        "created_at_utc": started,
        "status": "BUILD_COMPLETE_QUALIFICATION_HOLD",
        "scientific_qualification": "HOLD",
        "split_names": {"dev": "development only; lexical store fit population", "confirm": "sealed confirmation; never used to fit the lexical store"},
        "resource_gates": {"plaintext_min_bytes": BYTE_MIN, "plaintext_max_bytes": BYTE_MAX, "plaintext_bytes": total_bytes, "lexical_store_max_bytes": LEXICAL_MAX, "lexical_store_bytes": lexical["output"]["bytes_on_disk"]},
        "source_inheritance": {"c14_manifest_path": str(C14_MANIFEST), "c14_manifest_sha256": python_meta["source_manifest_sha256"], "python_stdlib": python_meta},
        "pinned_science_source": openstax_meta,
        "source_snapshots": source_snapshots,
        "register_totals": dict(sorted(registers.items())),
        "raw_outputs": outputs,
        "lexical_store": lexical,
        "exclusions": [
            {"source": "OpenStax Chemistry 2e and College Physics 2e", "status": "EXCLUDED_PENDING_WRITTEN_PERMISSION", "reason": "item terms and AI-ingestion restrictions not cleared"},
            {"source": "US Supreme Court oral-argument transcripts", "status": "EXCLUDED_PENDING_TRANSCRIPT_RIGHTS", "reason": "transcript provider is a contractor; government publication alone is insufficient evidence"},
            {"source": "Congressional hearings/transcripts", "status": "ITEM_LEVEL_REVIEW_REQUIRED", "reason": "government-work status does not automatically settle third-party contributions"},
            {"source": "D:\\1Download", "status": "BANNED_NOT_ACCESSED", "reason": "owner's contamination firewall"},
            {"source": "C14 Jubilees legacy text", "status": "NOT_COPIED", "reason": "preserve C14 as a separate baseline; Omega literature splits by complete author group"},
        ],
        "limitations": [
            "Tatoeba supplies attributed sentence fragments, not multi-turn conversation transcripts.",
            "The six-register matrix is represented by five content registers plus the separate holdout and contamination-control register.",
            "The confirmation set is a source-group-disjoint sample, not a universal proof of statistical independence; see the exact 8-gram audit.",
            "This build measures a compact inherited lexical store. It does not qualify the scientific claims or serve as production integration.",
        ],
        "items": [{key: value for key, value in item.items() if key not in {"text", "raw_bytes"}} for item in items],
    }
    manifest_path = HERE / "SOURCE-MANIFEST-V01.json.gz"
    manifest_bytes = json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8") + b"\n"
    compressed_manifest = gzip.compress(manifest_bytes, compresslevel=9, mtime=0)
    manifest_path.write_bytes(compressed_manifest)
    lexical_receipt = {
        "campaign": "OMEGA-BOOK-V01",
        "status": "PASS_RESOURCE_GATE",
        "scientific_qualification": "HOLD",
        "created_at_utc": now_utc(),
        "plaintext_bytes": total_bytes,
        "lexical_store": lexical,
        "raw_outputs": outputs,
        "source_manifest": manifest_path.relative_to(HERE).as_posix(),
        "source_manifest_sha256": sha256(manifest_bytes),
        "source_manifest_compressed_bytes": len(compressed_manifest),
        "source_manifest_compressed_sha256": sha256(compressed_manifest),
    }
    (HERE / "LEXICAL-STORE-RECEIPT-V01.json").write_text(json.dumps(lexical_receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": manifest["status"], "items": len(items), "plaintext_bytes": total_bytes, "lexical_bytes": lexical["output"]["bytes_on_disk"], "dev_items": sum(1 for x in items if x["split"] == "dev"), "confirm_items": sum(1 for x in items if x["split"] == "confirm"), "manifest": str(manifest_path)}, indent=2))


if __name__ == "__main__":
    main()
