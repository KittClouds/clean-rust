"""Acquire, render, audit, and freeze Omega Book v02 under the 15A contract.

The script writes only to experiments/omega-book-v02/run-15a-v02-a001.
It does not contact ORRÆNIX, Phoenix, Jina, or any protected corpus.
"""
from __future__ import annotations

import csv
import gzip
import hashlib
import html
import json
import re
import sqlite3
import struct
import sys
import tempfile
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from collections import defaultdict
from datetime import datetime, timezone
from html.parser import HTMLParser
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parents[1]
ATTEMPT = "15A-v02-a002"
RUN = HERE / "run-15a-v02-a002"
V01 = HERE.parent / "omega-book-v01"
PLAN = HERE / "SPLIT-LOCK-V01.json"
PLAN_AMENDMENT = HERE / "SPLIT-LOCK-AMENDMENT-01.json"
UA = "OmegaBookCorpus/0.2 (15A-v02 public-source lineage audit)"
OPENSTAX_COMMIT = "56e71824e73e371c0d20eb68a77611aa438b5f89"
OPENSTAX_BASE = f"https://raw.githubusercontent.com/openstax/osbooks-physics/{OPENSTAX_COMMIT}/"
RFC_FAMILIES = {
    "dev": {
        "ietf-http-quic-tls-core": [8446, 9000, 9110, 9111, 9112, 9113, 9114, 9115, 9293, 9530],
    },
    "confirm": {
        "ietf-uuid-lineage": [4122, 9562],
        "ietf-dns-lineage": [1035, 2181, 4343],
        "ietf-json-lineage": [8259],
    },
}
PYDOCS = {
    "dev": {
        "cpython-asyncio": ["asyncio"],
        "cpython-email": ["email"],
        "cpython-http-url": ["http", "urllib"],
        "cpython-unittest": ["unittest"],
        "cpython-typing": ["typing"],
    },
    "confirm": {"cpython-profiling": ["profiling", "profiling.tracing", "profiling.sampling"]},
}
OPENSTAX_MODULES = ["m54057", "m54082", "m54083", "m54094", "m54104"]
WIKI_FAMILIES = {
    "dev": {"wiki-geology-topic": ["Earthquake", "Plate tectonics", "Volcano"]},
    "confirm": {"wiki-traditional-crafts-topic": ["Blacksmith", "Pottery", "Weaving"]},
}
WIKI_REQUESTED_ALIASES = {"Blacksmith": "Blacksmithing"}
GUTENBERG = {
    "dev": {35: ("The Time Machine", "H. G. Wells")},
    "confirm": {55: ("The Wonderful Wizard of Oz", "L. Frank Baum")},
}
NGRAM = 8
TOKEN_RE = re.compile(r"[^\W_]+", re.UNICODE)
DROP_CNXML = {"figure", "media", "table", "note", "exercise", "solution", "answer", "footnote"}


def now_utc() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def fetch(url: str, timeout: int = 45) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        if response.status != 200:
            raise RuntimeError(f"HTTP {response.status} for {url}")
        return response.read()


def save_source(relpath: str, data: bytes) -> dict[str, Any]:
    path = RUN / "sources" / relpath
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return {"path": path.relative_to(RUN).as_posix(), "bytes": len(data), "sha256": sha(data)}


def normalized_paragraphs(text: str) -> str:
    text = text.replace("\r\n", "\n").replace("\r", "\n").replace("\x0c", "\n")
    lines = [re.sub(r"\s+", " ", line).strip() for line in text.split("\n")]
    out: list[str] = []
    part: list[str] = []
    for line in lines:
        if not line:
            if part:
                out.append(" ".join(part))
                part = []
        else:
            part.append(line)
    if part:
        out.append(" ".join(part))
    return "\n\n".join(out).strip()


def remove_balanced(text: str, opening: str, closing: str) -> str:
    out: list[str] = []
    i = 0
    while i < len(text):
        if text.startswith(opening, i):
            depth = 1
            i += len(opening)
            while i < len(text) and depth:
                if text.startswith(opening, i):
                    depth += 1
                    i += len(opening)
                elif text.startswith(closing, i):
                    depth -= 1
                    i += len(closing)
                else:
                    i += 1
            out.append(" ")
        else:
            out.append(text[i])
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
        raise ValueError("Project Gutenberg markers missing")
    return normalized_paragraphs(raw[start.end():end.start()])


def cnxml_extract(data: bytes) -> tuple[str, str]:
    root = ET.fromstring(data)
    chunks: list[str] = []
    titles: list[str] = []

    def walk(el: ET.Element, blocked: bool = False) -> None:
        tag = el.tag.rsplit("}", 1)[-1].lower()
        blocked = blocked or tag in DROP_CNXML
        if blocked:
            return
        if tag == "title" and el.text:
            titles.append(el.text)
        if el.text:
            chunks.append(el.text)
        for child in list(el):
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
    return title, text


class PythonDocText(HTMLParser):
    """Collect only the Python docs main body; drop navigation and chrome."""
    SKIP_TAGS = {"script", "style", "nav", "header", "footer", "form"}
    SKIP_CLASSES = {"related", "sphinxsidebar", "sphinxsidebarwrapper", "headerlink", "viewcode-link", "toctree-wrapper", "breadcrumb"}
    VOID_TAGS = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"}

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.stack: list[bool] = []
        self.skip_depth = 0
        self.main_depth: int | None = None
        self.capture = False
        self.parts: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        a = dict(attrs)
        classes = set((a.get("class") or "").split())
        skip = tag in self.SKIP_TAGS or bool(classes & self.SKIP_CLASSES)
        if tag not in self.VOID_TAGS:
            self.stack.append(skip)
        if skip:
            self.skip_depth += 1
        if tag == "div" and (a.get("role") == "main" or "body" in classes):
            if self.main_depth is None:
                self.main_depth = len(self.stack)
                self.capture = True
        if self.capture and not self.skip_depth and tag in {"p", "li", "dd", "dt", "h1", "h2", "h3", "h4", "pre", "tr"}:
            self.parts.append("\n\n")

    def handle_startendtag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        self.handle_starttag(tag, attrs)
        self.handle_endtag(tag)

    def handle_endtag(self, tag: str) -> None:
        if not self.stack or tag in self.VOID_TAGS:
            return
        skipped = self.stack.pop()
        if skipped:
            self.skip_depth -= 1
        if self.main_depth == len(self.stack) + 1:
            self.main_depth = None
            self.capture = False
        if self.capture and not self.skip_depth and tag in {"p", "li", "dd", "dt", "h1", "h2", "h3", "h4", "pre", "tr"}:
            self.parts.append("\n\n")

    def handle_data(self, data: str) -> None:
        if self.capture and not self.skip_depth:
            self.parts.append(data)


def python_docs_text(data: bytes) -> str:
    parser = PythonDocText()
    parser.feed(data.decode("utf-8", errors="replace"))
    return normalized_paragraphs("".join(parser.parts))


def add_item(items: list[dict[str, Any]], text: str, raw_bytes: bytes | None = None, **meta: Any) -> None:
    text = text.strip()
    if not text:
        raise ValueError(f"empty extracted item {meta.get('item_id')}")
    meta.update({"text": text, "raw_bytes": raw_bytes, "acquired_at_utc": now_utc()})
    items.append(meta)


def load_v01() -> tuple[set[str], set[str], set[int], set[str], set[str]]:
    with gzip.open(V01 / "SOURCE-MANIFEST-V01.json.gz", "rt", encoding="utf-8") as f:
        old = json.load(f)
    contributors = {str(x["contributor"]) for x in old["items"] if x.get("register") == "contemporary_sentence_fragments" and x.get("contributor")}
    sentence_ids = {str(x["sentence_id"]) for x in old["items"] if x.get("sentence_id")}
    page_ids = {int(x["page_id"]) for x in old["items"] if x.get("page_id")}
    titles = {str(x["title"]).casefold() for x in old["items"] if x.get("register") == "encyclopedia_reference"}
    literary_authors = {str(x["author"]).casefold() for x in old["items"] if x.get("register") == "historical_literary" and x.get("author")}
    return contributors, sentence_ids, page_ids, titles, literary_authors


def acquire_rfcs(items: list[dict[str, Any]], snapshots: list[dict[str, Any]]) -> None:
    for split, families in RFC_FAMILIES.items():
        for family_id, nums in families.items():
            for num in nums:
                url = f"https://www.rfc-editor.org/rfc/rfc{num}.txt"
                data = fetch(url)
                rel = f"rfc/rfc{num}.txt"
                stored = save_source(rel, data)
                text = data.decode("utf-8", errors="replace")
                title_match = re.search(r"^\s*([A-Z][^\n]{5,120})\s*$", text, re.M)
                title = title_match.group(1).strip() if title_match else f"RFC {num}"
                copyright = [line.strip() for line in text.splitlines() if "Copyright" in line or "IETF Trust" in line][:6]
                add_item(items, text, raw_bytes=data, item_id=f"rfc-{num}", register="technical_procedural", split=split, split_group=f"rfc-family:{family_id}", title=title, author="IETF contributors; attribution and copyright notice in source", contributor=None, source_url=url, source_revision=f"RFC {num}; numbered publication; retrieved {now_utc()}", source_sha256=stored["sha256"], license="IETF Trust Legal Provisions; exact publication copyright notice retained", license_url="https://trustee.ietf.org/documents/trust-legal-provisions/", extraction="Exact RFC Editor plaintext bytes", copyright_notice=copyright, source_path=stored["path"])
                snapshots.append({"item_id": f"rfc-{num}", "split": split, "family_id": family_id, **stored, "source_url": url})


def acquire_python_docs(items: list[dict[str, Any]], snapshots: list[dict[str, Any]]) -> None:
    lic_url = "https://docs.python.org/3/license.html"
    lic = fetch(lic_url)
    lic_record = save_source("python/license.html", lic)
    if b"PSF License" not in lic or b"Python Software Foundation License" not in lic:
        raise RuntimeError("Python documentation license page did not confirm the PSF license")
    for split, families in PYDOCS.items():
        for family_id, slugs in families.items():
            for slug in slugs:
                url = f"https://docs.python.org/3.15/library/{slug}.html"
                data = fetch(url)
                stored = save_source(f"python/{slug.replace('.', '_')}.html", data)
                page_title = re.search(rb"<title>(.*?)</title>", data, re.S)
                title = html.unescape(page_title.group(1).decode("utf-8", errors="replace")) if page_title else slug
                if "Python 3.15.3 documentation" not in title:
                    raise RuntimeError(f"Python docs version mismatch for {slug}: {title}")
                text = python_docs_text(data)
                add_item(items, text, item_id=f"python-doc-{slug}", register="technical_procedural", split=split, split_group=f"python-subsystem:{family_id}", title=title, author="Python Software Foundation and Python contributors", contributor=None, source_url=url, source_revision="Python 3.15.3 documentation page; exact downloaded HTML hash retained", source_sha256=stored["sha256"], license="PSF-2.0; documentation license page pinned; code examples also carry the published 0BSD dual license", license_url=lic_url, license_evidence_sha256=lic_record["sha256"], extraction="Main documentation body; navigation and site chrome excluded; paragraphs normalized", source_path=stored["path"])
                snapshots.append({"item_id": f"python-doc-{slug}", "split": split, "family_id": family_id, **stored, "source_url": url, "title": title})
    snapshots.append({"item_id": "python-doc-license", **lic_record, "source_url": lic_url})


def acquire_openstax(items: list[dict[str, Any]], snapshots: list[dict[str, Any]]) -> None:
    license_url = OPENSTAX_BASE + "LICENSE"
    license_data = fetch(license_url)
    lic = save_source("openstax/LICENSE", license_data)
    if b"Attribution 4.0 International" not in license_data or b"NonCommercial" in license_data:
        raise RuntimeError("Pinned OpenStax LICENSE does not provide unambiguous CC BY 4.0")
    for module in OPENSTAX_MODULES:
        url = OPENSTAX_BASE + f"modules/{module}/index.cnxml"
        data = fetch(url)
        stored = save_source(f"openstax/{module}.cnxml", data)
        title, text = cnxml_extract(data)
        add_item(items, text, item_id=f"openstax-physics-{module}", register="physical_science", split="dev", split_group=f"openstax-book:physics:{OPENSTAX_COMMIT}", title=title or module, author="OpenStax Physics contributors; contributor credits remain attached to the pinned edition", contributor="OpenStax", source_url=url, source_revision=f"openstax/osbooks-physics commit {OPENSTAX_COMMIT}; module {module}", source_sha256=stored["sha256"], license="CC BY 4.0 at the exact pinned repository revision", license_url=license_url, license_evidence_sha256=lic["sha256"], extraction="CNXML prose; figures, media, tables, notes, exercises, solutions, answers, and footnotes excluded; paragraphs normalized", register_label="PHYSICAL_SCIENCE", book_attribution="OpenStax, Physics, exact repository commit and module retained", source_path=stored["path"])
        snapshots.append({"item_id": f"openstax-physics-{module}", "split": "dev", "family_id": "openstax-physics-book", **stored, "source_url": url})
    snapshots.append({"item_id": "openstax-license", **lic, "source_url": license_url, "commit": OPENSTAX_COMMIT})


def acquire_wikipedia(items: list[dict[str, Any]], snapshots: list[dict[str, Any]], old_page_ids: set[int], old_titles: set[str]) -> None:
    for split, families in WIKI_FAMILIES.items():
        for family_id, titles in families.items():
            for title in titles:
                params = {"action": "query", "prop": "revisions", "rvslots": "main", "rvprop": "ids|timestamp|user|content", "titles": title, "format": "json", "formatversion": "2"}
                url = "https://en.wikipedia.org/w/api.php?" + urllib.parse.urlencode(params)
                data = fetch(url)
                payload = json.loads(data)
                page = payload["query"]["pages"][0]
                if page.get("missing") is not None or not page.get("revisions"):
                    raise RuntimeError(f"Wikipedia page unavailable: {title}")
                if int(page["pageid"]) in old_page_ids or page["title"].casefold() in old_titles:
                    raise RuntimeError(f"Wikipedia v02 item overlaps v01 item: {title}")
                rev = page["revisions"][0]
                wikitext = rev.get("slots", {}).get("main", {}).get("content", "")
                if not wikitext:
                    raise RuntimeError(f"Wikipedia revision has no main-slot content: {title}")
                text = wiki_plaintext(wikitext)
                if len(text) < 200:
                    raise RuntimeError(f"Wikipedia extraction too short: {title}")
                stored = save_source(f"wikipedia/{page['pageid']}-{rev['revid']}.json", data)
                item_id = f"wikipedia-en-{page['pageid']}-{rev['revid']}"
                rev_url = f"https://en.wikipedia.org/w/index.php?oldid={rev['revid']}"
                add_item(items, text, item_id=item_id, register="encyclopedia_reference", split=split, split_group=f"wiki-topic:{family_id}", title=page["title"], requested_title=WIKI_REQUESTED_ALIASES.get(title, title), author="Wikipedia contributors", contributor=rev.get("user"), source_url=rev_url, source_revision=f"pageid {page['pageid']}; revision {rev['revid']}; timestamp {rev.get('timestamp')}", source_sha256=sha(wikitext.encode("utf-8")), api_response_sha256=stored["sha256"], license="CC BY-SA 4.0; revision attribution retained", license_url="https://en.wikipedia.org/wiki/Wikipedia:Copyrights", extraction="Pinned revision wikitext; templates, tables, refs, media markup removed; plaintext paragraphs retained", page_id=int(page["pageid"]), revision_id=int(rev["revid"]), revision_timestamp=rev.get("timestamp"), revision_user=rev.get("user"), selected_topic_family=family_id, source_path=stored["path"])
                snapshots.append({"item_id": item_id, "split": split, "family_id": family_id, **stored, "source_url": rev_url})


def acquire_gutenberg(items: list[dict[str, Any]], snapshots: list[dict[str, Any]], old_authors: set[str]) -> None:
    for split, works in GUTENBERG.items():
        for ebook, (title, author) in works.items():
            if author.casefold() in old_authors:
                raise RuntimeError(f"Gutenberg author family was already used in v01: {author}")
            page_url = f"https://www.gutenberg.org/ebooks/{ebook}"
            page = fetch(page_url)
            if not re.search(rb"public domain", page, re.I):
                raise RuntimeError(f"Gutenberg item page lacks US public-domain statement: {ebook}")
            page_record = save_source(f"gutenberg/pg{ebook}-record.html", page)
            url = f"https://www.gutenberg.org/cache/epub/{ebook}/pg{ebook}.txt"
            data = fetch(url, timeout=120)
            stored = save_source(f"gutenberg/pg{ebook}.txt", data)
            text = clean_gutenberg(data)
            if not text:
                raise RuntimeError(f"Gutenberg body extraction empty: {ebook}")
            item_id = f"gutenberg-{ebook}"
            add_item(items, text, item_id=item_id, register="historical_literary", split=split, split_group=f"gutenberg-author:{author}", title=title, author=author, contributor=None, source_url=page_url, source_revision=f"Project Gutenberg ebook {ebook}; body file hash pinned at acquisition", source_sha256=stored["sha256"], source_record_sha256=page_record["sha256"], license="United States public domain per item record; publication year predates 1929", license_url=page_url, extraction="Body between Project Gutenberg start/end markers; standardized front/back matter excluded; paragraphs normalized", register_label="HISTORICAL_LITERARY", source_path=stored["path"])
            snapshots.append({"item_id": item_id, "split": split, "family_id": f"gutenberg-author:{author}", **stored, "record_page_sha256": page_record["sha256"], "source_url": url})


def owner_split(owner: str) -> str:
    digest = hashlib.sha256(("omega-book-v02:tatoeba-owner:" + owner).encode("utf-8")).digest()
    return "dev" if digest[0] % 2 == 0 else "confirm"


def acquire_tatoeba(items: list[dict[str, Any]], snapshots: list[dict[str, Any]], old_contributors: set[str], old_sentence_ids: set[str]) -> None:
    candidates: dict[str, dict[str, dict[str, Any]]] = defaultdict(dict)
    response_hashes: list[str] = []
    for attempt in range(20):
        params = {"lang": "eng", "is_orphan": "no", "is_unapproved": "no", "showtrans": "none", "limit": "100", "sort": "random"}
        url = "https://api.tatoeba.org/v1/sentences?" + urllib.parse.urlencode(params)
        data = fetch(url)
        response_hashes.append(sha(data))
        payload = json.loads(data)
        for row in payload.get("data", []):
            owner = str(row.get("owner") or "").strip()
            sid = str(row.get("id") or "")
            if not owner or owner in old_contributors or sid in old_sentence_ids:
                continue
            if row.get("license") != "CC BY 2.0 FR" or row.get("is_unapproved"):
                continue
            sentence = re.sub(r"\s+", " ", str(row.get("text") or "")).strip()
            if len(sentence) < 20:
                continue
            candidates[owner][sid] = {"id": sid, "owner": owner, "text": sentence, "license": row["license"]}
        counts = {s: sum(1 for owner in candidates if owner_split(owner) == s) for s in ("dev", "confirm")}
        if min(counts.values()) >= 8:
            break
    selected_owners: dict[str, list[str]] = {"dev": [], "confirm": []}
    for owner in sorted(candidates, key=lambda x: hashlib.sha256(("omega-book-v02:owner-select:" + x).encode()).hexdigest()):
        split = owner_split(owner)
        if len(selected_owners[split]) < 8:
            selected_owners[split].append(owner)
    if not selected_owners["dev"] or not selected_owners["confirm"]:
        raise RuntimeError("Tatoeba random API sampling did not provide unseen contributor families in both splits")
    for split, owners in selected_owners.items():
        for owner in owners:
            owner_params = {"lang": "eng", "owner": owner, "is_orphan": "no", "is_unapproved": "no", "showtrans": "none", "limit": "100", "sort": "random"}
            owner_url = "https://api.tatoeba.org/v1/sentences?" + urllib.parse.urlencode(owner_params)
            owner_data = fetch(owner_url)
            owner_hash = sha(owner_data)
            owner_response = json.loads(owner_data)
            rows = []
            for record in owner_response.get("data", []):
                sid = str(record.get("id") or "")
                license_name = str(record.get("license") or "")
                text = re.sub(r"\s+", " ", str(record.get("text") or "")).strip()
                if sid in old_sentence_ids or license_name != "CC BY 2.0 FR" or record.get("is_unapproved"):
                    continue
                if str(record.get("owner") or "") != owner or str(record.get("lang")) != "eng" or len(text) < 20:
                    continue
                rows.append({"id": sid, "owner": owner, "text": text, "license": license_name})
            rows = sorted(rows, key=lambda x: hashlib.sha256(("omega-book-v02:sentence:" + x["id"]).encode()).hexdigest())[:5]
            if not rows:
                continue
            stored = save_source(f"tatoeba/{hashlib.sha256(owner.encode()).hexdigest()[:16]}-sentences.json", owner_data)
            for row in rows:
                sid = row["id"]
                item_id = f"tatoeba-{sid}"
                add_item(items, row["text"], item_id=item_id, register="contemporary_sentence_fragments", split=split, split_group=f"tatoeba-contributor:{owner}", title=f"Tatoeba English sentence {sid}", author=owner, contributor=owner, source_url=f"https://tatoeba.org/en/sentences/show/{sid}", source_revision=f"Tatoeba API sentence {sid}; owner {owner}; response pinned at acquisition", source_sha256=stored["sha256"], license="CC BY 2.0 France; sentence-level contributor attribution retained", license_url="https://tatoeba.org/en/downloads", extraction="Single English sentence field; whitespace normalized; no translation or dialogue context included", sentence_id=sid, register_label="SINGLE_SENTENCE_FRAGMENT", source_path=stored["path"])
                snapshots.append({"item_id": item_id, "split": split, "family_id": f"tatoeba-contributor:{owner}", **stored, "source_url": owner_url})
    snapshots.append({"item_id": "tatoeba-random-candidate-queries", "api": "https://api.tatoeba.org/v1/sentences", "query_response_sha256": response_hashes, "attempts": len(response_hashes), "selected_owner_counts": {k: len(v) for k, v in selected_owners.items()}, "selected_sentence_counts": {s: sum(1 for x in items if x["register"] == "contemporary_sentence_fragments" and x["split"] == s) for s in ("dev", "confirm")}, "limitations": "Single-sentence fragments only; no dialogue context."})


def write_corpora(items: list[dict[str, Any]]) -> dict[str, Any]:
    output: dict[str, Any] = {}
    grouped: dict[tuple[str, str], list[dict[str, Any]]] = defaultdict(list)
    for item in items:
        grouped[(item["split"], item["register"])].append(item)
    for (split, register), rows in sorted(grouped.items()):
        rows.sort(key=lambda x: x["item_id"])
        path = RUN / "raw" / split / f"{register}.txt"
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("wb") as f:
            for row in rows:
                body = row.get("raw_bytes") or row["text"].encode("utf-8")
                row["corpus_path"] = path.relative_to(RUN).as_posix()
                row["byte_start"] = f.tell()
                f.write(body)
                row["byte_end"] = f.tell()
                row["text_bytes"] = len(body)
                row["text_sha256"] = sha(body)
                f.write(b"\n\n")
        data = path.read_bytes()
        output[path.relative_to(RUN).as_posix()] = {"bytes": len(data), "sha256": sha(data), "items": len(rows)}
    return output


def token_iter(text: str):
    normalized = unicodedata.normalize("NFKC", text).casefold()
    return [(m.group(0), m.start(), m.end()) for m in TOKEN_RE.finditer(normalized)]


def exact_overlap(items: list[dict[str, Any]]) -> dict[str, Any]:
    start_cpu, start_wall = time.process_time(), time.perf_counter()
    dbpath = RUN / "results" / "exact-8gram.sqlite"
    dbpath.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(dbpath)
    db.execute("PRAGMA journal_mode=OFF")
    db.execute("PRAGMA synchronous=OFF")
    db.execute("PRAGMA temp_store=MEMORY")
    db.execute("PRAGMA cache_size=-65536")
    db.execute("CREATE TABLE grams(split TEXT, gram BLOB, item_id TEXT, token_start INTEGER, char_start INTEGER, char_end INTEGER)")
    db.execute("CREATE TABLE token_ids(token TEXT PRIMARY KEY, id INTEGER) WITHOUT ROWID")
    db.execute("CREATE TABLE itemmeta(item_id TEXT PRIMARY KEY, register TEXT, split TEXT) WITHOUT ROWID")
    db.executemany("INSERT INTO itemmeta VALUES (?,?,?)", [(x["item_id"], x["register"], x["split"]) for x in items])
    ids: dict[str, int] = {}
    batch: list[tuple[str, bytes, str, int, int, int]] = []
    for item in items:
        toks = token_iter(item["text"])
        if len(toks) < NGRAM:
            continue
        word_ids = []
        for token, _, _ in toks:
            value = ids.get(token)
            if value is None:
                value = len(ids) + 1
                ids[token] = value
            word_ids.append(value)
        for i in range(len(word_ids) - NGRAM + 1):
            gram = struct.pack("<8I", *word_ids[i:i + NGRAM])
            batch.append((item["split"], gram, item["item_id"], i, toks[i][1], toks[i + NGRAM - 1][2]))
        if len(batch) >= 10000:
            db.executemany("INSERT INTO grams VALUES (?,?,?,?,?,?)", batch)
            db.commit()
            batch.clear()
    if batch:
        db.executemany("INSERT INTO grams VALUES (?,?,?,?,?,?)", batch)
        db.commit()
    db.execute("CREATE INDEX grams_lookup ON grams(gram,split)")
    overlap = db.execute("SELECT COUNT(*) FROM (SELECT gram FROM grams GROUP BY gram HAVING COUNT(DISTINCT split)=2)").fetchone()[0]
    by_register = db.execute("SELECT d.register, c.register, COUNT(DISTINCT d.gram) FROM (SELECT DISTINCT g.gram,m.register FROM grams g JOIN itemmeta m USING(item_id) WHERE g.split='dev') d JOIN (SELECT DISTINCT g.gram,m.register FROM grams g JOIN itemmeta m USING(item_id) WHERE g.split='confirm') c USING(gram) GROUP BY d.register,c.register ORDER BY d.register,c.register").fetchall()
    groups = defaultdict(set)
    for item in items:
        groups[item["split_group"]].add(item["split"])
    crossed = [{"split_group": k, "splits": sorted(v)} for k, v in sorted(groups.items()) if len(v) != 1]
    ledger_path = RUN / "results" / "EXACT-8GRAM-SOURCE-SPAN-LEDGER-V01.jsonl.gz"
    with ledger_path.open("wb") as ledger_file, gzip.GzipFile(fileobj=ledger_file, mode="wb", compresslevel=9, mtime=0) as out:
        query = "SELECT gram, split, item_id, token_start, char_start, char_end FROM grams WHERE gram IN (SELECT gram FROM grams GROUP BY gram HAVING COUNT(DISTINCT split)=2) ORDER BY gram, split, item_id, token_start"
        current = None
        refs: list[dict[str, Any]] = []
        for gram, split, item_id, token_start, char_start, char_end in db.execute(query):
            if current is not None and gram != current:
                out.write((json.dumps({"exact_key_sha256": sha(current), "occurrences": refs}, separators=(",", ":")) + "\n").encode("utf-8"))
                refs = []
            current = gram
            refs.append({"split": split, "item_id": item_id, "token_start": token_start, "char_start_nfkc_casefold": char_start, "char_end_nfkc_casefold": char_end})
        if current is not None:
            out.write((json.dumps({"exact_key_sha256": sha(current), "occurrences": refs}, separators=(",", ":")) + "\n").encode("utf-8"))
    db.close()
    dbpath.unlink(missing_ok=True)
    return {"status": "COMPUTED_REVIEW_REQUIRED" if overlap else "PASS_ZERO_CROSS_SPLIT_8GRAMS", "algorithm": "Exact document-bounded Unicode NFKC+casefold word 8-grams using [^\\W_]+; each unique token receives an integer ID and each 8-gram is an exact 8xuint32 key.", "unique_cross_split_8grams": int(overlap), "cross_register_counts": [{"dev_register": a, "confirm_register": b, "shared_unique_8grams": int(n)} for a, b, n in by_register], "lineage_cross_split_groups": crossed, "source_span_ledger": ledger_path.relative_to(RUN).as_posix(), "ledger_has_source_phrases": False, "cpu_seconds": round(time.process_time() - start_cpu, 6), "wall_seconds": round(time.perf_counter() - start_wall, 6)}


def build_lexical(items: list[dict[str, Any]]) -> dict[str, Any]:
    c14 = HERE.parents[1] / "lg-c01-intervention-observatory-v01"
    source = c14 / "substrates" / "vesper" / "v5_contact" / "voice_echo00.py"
    if not source.is_file():
        raise RuntimeError("Pinned lexical image implementation unavailable")
    sys.path.insert(0, str(c14))
    from substrates.vesper.v5_contact.voice_echo00 import LexicalStore8MiB
    docs = [x["text"] for x in items if x["split"] == "dev"]
    start_cpu, start_wall = time.process_time(), time.perf_counter()
    store = LexicalStore8MiB(max_vocab=6500, dim_ri=128, top_ppmi_cols=96, seed=26500)
    fit = store.fit_corpus(docs)
    path = RUN / "index" / "OMEGA-LEXICAL-STORE-V02.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    result = store.save_metered(path)
    if result["bytes_on_disk"] > 8 * 1024 * 1024:
        raise RuntimeError(f"dev-only lexical image exceeds 8 MiB: {result['bytes_on_disk']}")
    return {"status": "PASS_DEV_ONLY_8MIB", "implementation": "C14 Vesper LexicalStore8MiB", "implementation_sha256": sha(source.read_bytes()), "config": {"max_vocab": 6500, "dim_ri": 128, "top_ppmi_cols": 96, "seed": 26500}, "source_documents": len(docs), "fit_receipt": fit, "output": {"path": path.relative_to(RUN).as_posix(), **result}, "cpu_seconds": round(time.process_time() - start_cpu, 6), "wall_seconds": round(time.perf_counter() - start_wall, 6)}


def main() -> None:
    if RUN.exists():
        raise SystemExit(f"Preserve existing attempt; output already exists: {RUN}")
    if not PLAN.is_file() or not PLAN_AMENDMENT.is_file():
        raise RuntimeError("split lock or its source-canonicalization amendment is missing")
    RUN.mkdir(parents=True)
    started_cpu, started_wall, started_at = time.process_time(), time.perf_counter(), now_utc()
    attempts: list[dict[str, Any]] = []
    try:
        old_contributors, old_sentence_ids, old_page_ids, old_titles, old_authors = load_v01()
        items: list[dict[str, Any]] = []
        snapshots: list[dict[str, Any]] = []
        acquire_rfcs(items, snapshots)
        acquire_python_docs(items, snapshots)
        acquire_openstax(items, snapshots)
        acquire_wikipedia(items, snapshots, old_page_ids, old_titles)
        acquire_gutenberg(items, snapshots, old_authors)
        acquire_tatoeba(items, snapshots, old_contributors, old_sentence_ids)
        ids = [x["item_id"] for x in items]
        if len(ids) != len(set(ids)):
            raise RuntimeError("duplicate item identity in v02 population")
        texts = [x["text_sha256"] for x in items if x.get("text_sha256")]
        outputs = write_corpora(items)
        hashes_by_text: dict[str, list[dict[str, str]]] = defaultdict(list)
        for item in items:
            hashes_by_text[item["text_sha256"]].append({"item_id": item["item_id"], "split": item["split"], "split_group": item["split_group"]})
        duplicate_documents = [rows for rows in hashes_by_text.values() if len(rows) > 1]
        manifest = {
            "schema_version": "OMEGA-BOOK-SOURCE-MANIFEST-v2",
            "campaign": "OMEGA-BOOK-V02",
            "attempt": ATTEMPT,
            "created_at_utc": started_at,
            "status": "BUILT_AWAITING_OVERLAP_REVIEW",
            "scientific_qualification": "HOLD",
            "split_lock": {"path": PLAN.relative_to(HERE).as_posix(), "sha256": sha(PLAN.read_bytes())},
            "split_lock_amendment": {"path": PLAN_AMENDMENT.relative_to(HERE).as_posix(), "sha256": sha(PLAN_AMENDMENT.read_bytes())},
            "split_names": {"dev": "development only; sole lexical-fit population", "confirm": "unexposed confirmation population; no fit or tuning before separate authorization"},
            "population_policy": {"new_version": True, "v01_confirmation_reused": False, "grouping_unit": "derivation family, standard-library subsystem, OpenStax book, Wikipedia topic cluster, Gutenberg author, Tatoeba contributor", "tatoeba_scope": "single-sentence fragments only; multi-turn dialogue remains uncovered"},
            "source_snapshots": snapshots,
            "source_items": [{k: v for k, v in x.items() if k not in {"text", "raw_bytes"}} for x in items],
            "raw_outputs": outputs,
            "duplicate_document_groups": duplicate_documents,
            "exclusions": ["D:\\1Download (banned; not accessed)", "Heritage Reporting Corp. SCOTUS transcripts (banned; not accessed)", "OpenStax editions without exact unambiguous CC BY 4.0 evidence", "all v01 confirmation items from v02 confirmation"],
        }
        mdata = json.dumps(manifest, ensure_ascii=False, separators=(",", ":")).encode("utf-8") + b"\n"
        compressed = gzip.compress(mdata, compresslevel=9, mtime=0)
        manifest_path = RUN / "SOURCE-MANIFEST-V01.json.gz"
        manifest_path.write_bytes(compressed)
        lexical = build_lexical(items)
        overlap = exact_overlap(items)
        result = {"campaign": "OMEGA-BOOK-V02", "attempt": ATTEMPT, "created_at_utc": started_at, "status": "HOLD_OVERLAP_REVIEW_REQUIRED" if overlap["unique_cross_split_8grams"] or duplicate_documents else "PASS_15A_V02_PRESEAL", "scientific_qualification": "HOLD", "item_count": len(items), "duplicate_document_groups": duplicate_documents, "raw_outputs": outputs, "manifest": {"path": manifest_path.relative_to(RUN).as_posix(), "bytes": len(compressed), "sha256": sha(compressed), "uncompressed_sha256": sha(mdata)}, "lexical_image": lexical, "overlap": overlap, "resource": {"cpu_seconds": round(time.process_time() - started_cpu, 6), "wall_seconds": round(time.perf_counter() - started_wall, 6), "cpu_cap_seconds": 144.0}}
        (RUN / "results").mkdir(exist_ok=True)
        (RUN / "results" / "15A-V02-PRESEAL-RECEIPT-V01.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        if result["resource"]["cpu_seconds"] > 144.0:
            result["status"] = "HOLD_CPU_CAP_EXCEEDED"
            raise RuntimeError("15A-v02 CPU cap exceeded")
        if overlap["lineage_cross_split_groups"]:
            result["status"] = "HOLD_LINEAGE_SPLIT_FAILURE"
            raise RuntimeError("a source lineage group crossed dev/confirm")
        print(json.dumps({"status": result["status"], "items": len(items), "cpu_seconds": result["resource"]["cpu_seconds"], "lexical_bytes": lexical["output"]["bytes_on_disk"], "cross_split_8grams": overlap["unique_cross_split_8grams"], "run": str(RUN)}, indent=2))
    except Exception as exc:
        err = {"attempt": ATTEMPT, "status": "FAILED_OR_PARTIAL", "error_type": type(exc).__name__, "error": str(exc), "elapsed_cpu_seconds": round(time.process_time() - started_cpu, 6), "elapsed_wall_seconds": round(time.perf_counter() - started_wall, 6), "time_utc": now_utc()}
        (RUN / "BUILD-FAILURE-RECEIPT-V01.json").write_text(json.dumps(err, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        raise


if __name__ == "__main__":
    main()
