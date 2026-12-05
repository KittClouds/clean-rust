"""ROB-02B B1 continuation: pilot segmentation, frozen pilot queries, manifest v02.

Run after b1_extract_and_lineage.py. Pilot passages are paragraph blocks of at least 8 words
from the normalised text. Offsets are character and UTF-8 byte offsets in the stored text file.
Queries and information needs are written here before any native retrieval exists for these roots.
"""
import hashlib, json, os, sys, datetime
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import b1_extract_and_lineage as m

B1 = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TXT = os.path.join(B1, "text")
RCP = os.path.join(B1, "receipts")
UTC = datetime.datetime.utcnow().strftime("%Y-%m-%dT%H:%M:%SZ")

PILOTS = {
    "D1": {
        "root_candidate_id": "B1-SRC-rfc2000-const-generics",
        "stem": "rfc2000-const-generics",
        "territory_class": "issue-tracker-proposal",
        "information_needs": [
            {"id": "D1-N1", "origin": "natural", "need": "Why can users not define their own types that are generic over constant values, and what does that prevent?"},
            {"id": "D1-N2", "origin": "natural", "need": "What limitation does the standard library have for trait implementations on arrays, and why does the proposal consider it a problem?"},
        ],
        "queries": [
            {"id": "D1-Q1", "need": "D1-N2", "text": "why are trait implementations for arrays limited in the standard library"},
            {"id": "D1-Q2", "need": "D1-N1", "text": "can users define types generic over constant values"},
        ],
    },
    "D2": {
        "root_candidate_id": "B1-SRC-arxiv-2409.15472v1",
        "stem": "arxiv-2409.15472v1.html",
        "territory_class": "scientific-method",
        "information_needs": [
            {"id": "D2-N1", "origin": "natural", "need": "How does the proposed benchmarking ecosystem keep software environments reproducible across runs?"},
            {"id": "D2-N2", "origin": "natural", "need": "What does the paper say makes the software dependencies of a benchmark a source of risk?"},
        ],
        "queries": [
            {"id": "D2-Q1", "need": "D2-N1", "text": "how are software environments kept reproducible in a benchmarking system"},
            {"id": "D2-Q2", "need": "D2-N2", "text": "why do software dependencies affect replicability of benchmark runs"},
        ],
    },
}

def sha(b):
    return hashlib.sha256(b).hexdigest()

def segment(text_path):
    raw = open(text_path, "rb").read()
    text = raw.decode("utf-8")
    out, cpos, bpos = [], 0, 0
    for line in text.split("\n"):
        line_len = len(line)
        if len(line.split()) >= 8:
            seg_bytes = line.encode("utf-8")
            out.append({
                "passage_index": len(out),
                "char_start": cpos, "char_end": cpos + line_len,
                "byte_start": bpos, "byte_end": bpos + len(seg_bytes),
                "sha256": sha(seg_bytes),
                "words": len(line.split()),
            })
        cpos += line_len + 1
        bpos += len(line.encode("utf-8")) + 1
    return out, sha(raw)

def main():
    # regenerate the normalised text and lineage screen for every source, including the new ones
    m.main()
    pilots = {}
    for key, spec in PILOTS.items():
        tp = os.path.join(TXT, spec["stem"].replace(".html", "") + ".txt")
        segs, text_sha = segment(tp)
        pilots[key] = {**spec, "text_file": os.path.relpath(tp, B1).replace(os.sep, "/"),
                       "text_sha256": text_sha, "passage_count": len(segs), "passages": segs}
    frozen = {"schema": "rob02b.b1_pilot_queries/v01", "frozen_utc": UTC,
              "note": "Written before any native retrieval for these roots. Queries are AI-authored from the source's own content; no relevance grade has been assigned.",
              "pilots": {k: {"information_needs": v["information_needs"], "queries": v["queries"]} for k, v in PILOTS.items()}}
    frozen_path = os.path.join(RCP, "B1_PILOT_QUERIES_FROZEN_V01.json")
    if not os.path.exists(frozen_path):  # the freeze is written once and never rewritten
        with open(frozen_path, "wb") as f:
            f.write(json.dumps(frozen, indent=1, ensure_ascii=False).encode("utf-8"))
    frozen_bytes = open(frozen_path, "rb").read()
    seg = {"schema": "rob02b.b1_pilot_segmentation/v01", "generated_utc": UTC,
           "rule": "paragraph blocks of at least 8 words from text/, one passage per line; heading path not recorded (disclosed deviation from section 7)",
           "pilots": pilots}
    with open(os.path.join(RCP, "B1_PILOT_SEGMENTATION_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(seg, f, indent=1, ensure_ascii=False)
    print({k: v["passage_count"] for k, v in pilots.items()}, "queries sha", sha(frozen_bytes))

if __name__ == "__main__":
    main()
