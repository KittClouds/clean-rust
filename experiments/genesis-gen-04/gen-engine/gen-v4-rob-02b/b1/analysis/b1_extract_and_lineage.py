"""ROB-02B B1: deterministic text extraction and lineage overlap check (no relevance information used).

Extracts main text from saved HTML or text sources, writes normalised text, and computes
12-word shingle overlap between all pairs of source documents. Pairs with high overlap are
flagged as candidate lineage links for human/AI verification before partition assignment.
"""
import hashlib
import html
import itertools
import json
import os
import re
import sys
from html.parser import HTMLParser

HERE = os.path.dirname(os.path.abspath(__file__))
B1 = os.path.dirname(HERE)
SRC = os.path.join(B1, "sources")
OUT = os.path.join(B1, "text")
SKIP = {"script", "style", "nav", "header", "footer", "noscript", "svg", "button", "form"}
BLOCK = {"p", "div", "li", "h1", "h2", "h3", "h4", "h5", "h6", "pre", "tr", "br", "section", "article", "dt", "dd", "table"}


class MainText(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.depth_skip = 0
        self.parts = []
        self.main_depth = 0
        self.in_main = 0
        self.saw_main = False

    def handle_starttag(self, tag, attrs):
        if tag in SKIP:
            self.depth_skip += 1
        if tag in ("main", "article") or any(k == "id" and v == "content" for k, v in attrs):
            self.in_main += 1
            self.saw_main = True
        if tag in BLOCK:
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in SKIP and self.depth_skip:
            self.depth_skip -= 1
        if tag in ("main", "article") and self.in_main:
            self.in_main -= 1
        if tag in BLOCK:
            self.parts.append("\n")

    def handle_data(self, data):
        if self.depth_skip:
            return
        self.parts.append(data)


def extract(path):
    raw = open(path, "rb").read().decode("utf-8", errors="replace")
    if path.endswith(".html"):
        p = MainText()
        p.feed(raw)
        text = "".join(p.parts)
    else:
        text = raw
    text = html.unescape(text)
    if path.endswith(".html"):
        lines = [re.sub(r"[ \t\r\f\v]+", " ", ln).strip() for ln in text.split("\n")]
        lines = [ln for ln in lines if ln]
        return "\n".join(lines) + "\n"
    # plain text and markdown: a paragraph is a run of non-blank lines; wrapped lines are joined;
    # a markdown heading line (starting with '#') is its own paragraph
    paras, cur = [], []
    for raw_ln in text.split("\n"):
        s_ = raw_ln.strip()
        if not s_:
            if cur:
                paras.append(" ".join(cur))
                cur = []
            continue
        if s_.startswith("#"):
            if cur:
                paras.append(" ".join(cur))
                cur = []
            paras.append(" ".join(s_.split()))
            continue
        cur.append(" ".join(s_.split()))
    if cur:
        paras.append(" ".join(cur))
    return "\n".join(paras) + "\n"


def words(text):
    return re.findall(r"[A-Za-z0-9]+", text.lower())


def shingles(ws, n=12):
    return {tuple(ws[i:i + n]) for i in range(max(0, len(ws) - n + 1))}


def main():
    os.makedirs(OUT, exist_ok=True)
    docs = {}
    for name in sorted(os.listdir(SRC)):
        p = os.path.join(SRC, name)
        if not os.path.isfile(p) or name in ("fetch_times.txt",):
            continue
        txt = extract(p)
        stem = os.path.splitext(name)[0]
        outp = os.path.join(OUT, stem + ".txt")
        with open(outp, "w", encoding="utf-8", newline="\n") as f:
            f.write(txt)
        ws = words(txt)
        docs[stem] = {"words": len(ws), "sha256_text": hashlib.sha256(txt.encode("utf-8")).hexdigest(),
                      "sha256_raw": hashlib.sha256(open(p, "rb").read()).hexdigest(), "ws": ws}
    sh = {k: shingles(v["words"] and v["ws"]) for k, v in docs.items()}
    pairs = []
    for a, b in itertools.combinations(sorted(docs), 2):
        if not sh[a] or not sh[b]:
            continue
        inter = len(sh[a] & sh[b])
        small = min(len(sh[a]), len(sh[b]))
        pairs.append({"a": a, "b": b, "shared_12grams": inter, "overlap_of_smaller": round(inter / small, 4) if small else 0.0})
    pairs.sort(key=lambda r: -r["overlap_of_smaller"])
    summary = {"schema": "rob02b.b1_extract_lineage/v01",
               "documents": {k: {"words": v["words"], "sha256_raw": v["sha256_raw"], "sha256_text": v["sha256_text"]} for k, v in docs.items()},
               "pairs_sorted_by_overlap": pairs}
    with open(os.path.join(B1, "receipts", "b1_extract_lineage.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(summary, f, indent=1)
    for r in pairs[:12]:
        print(r)
    print("documents", len(docs))


if __name__ == "__main__":
    sys.exit(main())
