"""Gate 4 freeze validator. Validates authored questions and exhaustive judgments against the
frozen corpus and writes GATE4_FREEZE_RECEIPT_V01.json (append-only). Does not run any system.

Expected files in this directory (NEON S01 schema):
    gate4_corpus_v01.json                 (frozen corpus; hash must match the manifest)
    gate4_queries_v01.json                {"queries": [{query_id, primary_stratum, query_text,
                                            requested_operation, observability, ...}]}
    gate4_raw_annotator_1.json / _2.json  raw independent annotations (any schema; hashed)
    gate4_qrels_frozen_v01.json           {"judgments": [{query_id, doc_id, grade, relation_tag,
                                            provenance}], "complementary_requirements": {...},
                                            "review_label": "AI-annotated" | "human-adjudicated" | ...}

Usage: python -I freeze_gate4.py          (validate only)
       python -I freeze_gate4.py --freeze (validate and write the receipt)
"""
import collections
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
QUOTA = {"answerable": 12, "corpus_absent": 8, "ambiguous": 6, "complementary": 8,
         "directional": 6, "revision_sensitive": 8}
OBSERVABILITY = {"lexically_observable", "low_overlap", "zero_overlap", "corpus_absent"}


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def load(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        return json.load(f)


def main():
    errors = []
    required = ["GATE4_CORPUS_MANIFEST_V01.json", "gate4_corpus_v01.json", "gate4_queries_v01.json",
                "gate4_qrels_frozen_v01.json"]
    missing = [n for n in required if not os.path.exists(os.path.join(HERE, n))]
    if missing:
        print("NOT FROZEN: missing " + ", ".join(missing))
        sys.exit(1)
    manifest = load("GATE4_CORPUS_MANIFEST_V01.json")
    if sha(os.path.join(HERE, "gate4_corpus_v01.json")) != manifest["corpus_sha256"]:
        errors.append("corpus hash differs from manifest")
    docs = [d["doc_id"] for d in load("gate4_corpus_v01.json")["docs"]]
    queries = load("gate4_queries_v01.json")["queries"]
    qrels = load("gate4_qrels_frozen_v01.json")
    counts = collections.Counter(q["primary_stratum"] for q in queries)
    if dict(counts) != QUOTA:
        errors.append(f"category quota mismatch: {dict(counts)} != {QUOTA}")
    for q in queries:
        for k in ("query_id", "primary_stratum", "query_text", "requested_operation", "observability"):
            if not q.get(k):
                errors.append(f"{q.get('query_id')}: missing {k}")
        if q.get("observability") not in OBSERVABILITY:
            errors.append(f"{q.get('query_id')}: bad observability label")
        if q.get("primary_stratum") == "complementary" and q["query_id"] not in qrels.get("complementary_requirements", {}):
            errors.append(f"{q['query_id']}: complementary question lacks required_components")
    pairs = collections.Counter((j["query_id"], j["doc_id"]) for j in qrels["judgments"])
    expected = {(q["query_id"], d) for q in queries for d in docs}
    if set(pairs) != expected or any(v != 1 for v in pairs.values()):
        errors.append(f"judgments not exhaustive/unique: {len(pairs)} pairs vs {len(expected)} expected")
    grades = collections.defaultdict(list)
    for j in qrels["judgments"]:
        if j["grade"] not in (0, 1, 2, 3) or not j.get("relation_tag"):
            errors.append(f"bad judgment {j['query_id']}/{j['doc_id']}")
        grades[j["query_id"]].append(j["grade"])
    for q in queries:
        g = grades.get(q["query_id"], [])
        if q["primary_stratum"] == "corpus_absent" and any(x > 0 for x in g):
            errors.append(f"{q['query_id']}: corpus-absent question has a relevant excerpt")
        if q["primary_stratum"] != "corpus_absent" and not any(x > 0 for x in g):
            errors.append(f"{q['query_id']}: answerable-category question has no relevant excerpt")
    for raw in ("gate4_raw_annotator_1.json", "gate4_raw_annotator_2.json"):
        if not os.path.exists(os.path.join(HERE, raw)):
            errors.append(f"missing {raw}")
    if not qrels.get("review_label"):
        errors.append("qrels must carry an honest review_label")
    if errors:
        print("NOT FROZEN:\n  " + "\n  ".join(errors[:50]))
        sys.exit(1)
    receipt = {
        "schema": "genesis.gate4.freeze_receipt.v1",
        "protocol_sha256": sha(os.path.join(HERE, "GATE4_FRESH_EVALUATION_PROTOCOL_V01.md")),
        "corpus_sha256": manifest["corpus_sha256"],
        "files": {n: sha(os.path.join(HERE, n)) for n in (
            "gate4_queries_v01.json", "gate4_raw_annotator_1.json", "gate4_raw_annotator_2.json",
            "gate4_qrels_frozen_v01.json")},
        "questions": len(queries), "pairs": len(expected), "review_label": qrels["review_label"],
        "categories": dict(counts),
    }
    print(json.dumps(receipt, indent=1))
    if "--freeze" in sys.argv:
        out = os.path.join(HERE, "GATE4_FREEZE_RECEIPT_V01.json")
        assert not os.path.exists(out), "append-only: freeze receipt exists"
        with open(out, "w", encoding="utf-8", newline="\n") as f:
            json.dump(receipt, f, indent=2)
            f.write("\n")
        print("frozen")


if __name__ == "__main__":
    main()
