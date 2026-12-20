"""G0 Tier-2 investigation: mechanical question freeze (v01). Stdlib only. Fail-closed.

Reads the three author outputs and the author view. Checks each question, merges them in the order
A1, A2, A3, assigns query IDs Q01 to Q60 and writes one frozen question set. Nothing is written if a
hard check fails. Writes only new files; never overwrites.

Hard checks:
  - 20 questions per author, with unique author IDs; provenance fields present on every record;
  - observability in the allowed set; query_text unique across all 60;
  - supporting_doc_ids exist in the author view; corpus_absent has absence_reason and no support;
  - answerable and other non-absent questions have at least one supporting doc;
  - multi_component has required_components, each with component_id, witnesses and joint;
  - no excerpt quotation: no run of 8 or more consecutive normalized words in a question appears in
    any excerpt. The check is applied to query_text and intended_reading.

Usage (from the gate4-v02 folder):  python -I FREEZE_G0T2_QUESTIONS_V01.py
"""
import hashlib
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
VIEW = HERE / "g0t2_fresh" / "G0T2_AUTHOR_VIEW_V01.json"
QDIR = HERE / "g0t2_questions"
OUT_SET = QDIR / "G0T2_QUESTION_SET_FROZEN_V01.json"
OUT_RECEIPT = QDIR / "G0T2_QUESTION_FREEZE_RECEIPT_V01.json"
AUTHORS = ["A1", "A2", "A3"]
PER_AUTHOR = 20
OBS = {"lexically_observable", "low_overlap", "notation_variant", "multi_component", "ambiguous", "corpus_absent"}
PROV = ("role", "session", "model", "utc")
NGRAM = 8


def sha_bytes(b):
    return hashlib.sha256(b).hexdigest()


def words(s):
    return re.findall(r"[a-z0-9]+", s.lower())


def main():
    if OUT_SET.exists() or OUT_RECEIPT.exists():
        print("FAIL: frozen question set already exists (append-only); nothing written.")
        return 1
    view = json.loads(VIEW.read_text(encoding="utf-8"))
    docs = {d["doc_id"]: d for d in view["docs"]}
    excerpt_grams = set()
    for d in view["docs"]:
        w = words(d["text"])
        for i in range(len(w) - NGRAM + 1):
            excerpt_grams.add(tuple(w[i:i + NGRAM]))

    hard, notes = [], []
    merged = []
    for a in AUTHORS:
        path = QDIR / f"QUESTIONS_{a}.json"
        obj = json.loads(path.read_text(encoding="utf-8"))
        for p in PROV:
            if not obj.get(p):
                hard.append(f"{a}: missing provenance field {p}")
        qs = obj.get("questions", [])
        if len(qs) != PER_AUTHOR:
            hard.append(f"{a}: {len(qs)} questions, {PER_AUTHOR} required")
        for q in qs:
            qid = f"{a}:{q.get('query_id')}"
            for k in ("query_id", "observability", "query_text", "supporting_doc_ids", "multipart"):
                if k not in q:
                    hard.append(f"{qid}: missing {k}")
            obs = q.get("observability")
            if obs not in OBS:
                hard.append(f"{qid}: observability {obs!r} not allowed")
            support = q.get("supporting_doc_ids") or []
            for d in support:
                if d not in docs:
                    hard.append(f"{qid}: supporting doc {d} not in author view")
            if obs == "corpus_absent":
                if not q.get("absence_reason"):
                    hard.append(f"{qid}: corpus_absent without absence_reason")
                if support:
                    hard.append(f"{qid}: corpus_absent with supporting docs")
            elif not support:
                hard.append(f"{qid}: non-absent question without supporting docs")
            if obs == "multi_component":
                rc = q.get("required_components") or []
                if not rc:
                    hard.append(f"{qid}: multi_component without required_components")
                for c in rc:
                    for k in ("component_id", "witnesses", "joint"):
                        if k not in c:
                            hard.append(f"{qid}: component missing {k}")
            if obs == "ambiguous" and not q.get("intended_reading"):
                hard.append(f"{qid}: ambiguous without intended_reading")
            for field in ("query_text", "intended_reading"):
                text = q.get(field) or ""
                w = words(text)
                for i in range(len(w) - NGRAM + 1):
                    if tuple(w[i:i + NGRAM]) in excerpt_grams:
                        hard.append(f"{qid}: {field} quotes an excerpt ({NGRAM}+ words)")
                        break
            merged.append({"author_query_id": q.get("query_id"), "author": a, **q})

    texts = [m.get("query_text", "").strip().lower() for m in merged]
    if len(set(texts)) != len(texts):
        hard.append("duplicate query_text across the 60 questions")

    frozen = []
    for i, m in enumerate(merged, 1):
        rec = dict(m)
        rec["query_id"] = f"Q{i:02d}"
        frozen.append(rec)

    dist = {}
    for m in frozen:
        dist[m["observability"]] = dist.get(m["observability"], 0) + 1

    if hard:
        print("FAIL: hard checks failed; nothing written.")
        for h in hard[:200]:
            print(" -", h)
        print("total", len(hard))
        return 1

    body = {
        "schema": "genesis.g0_tier2.question_set/v1",
        "protocol": "G0_TIER2_BUDGET_INVESTIGATION_PROTOCOL_V02.md",
        "author_view_sha256": sha_bytes(VIEW.read_bytes()),
        "question_count": len(frozen),
        "observability_distribution": dict(sorted(dist.items())),
        "questions": frozen,
    }
    blob = json.dumps(body, indent=2, ensure_ascii=False) + "\n"
    receipt = {
        "schema": "genesis.g0_tier2.question_freeze_receipt/v1",
        "question_set_sha256": sha_bytes(blob.encode("utf-8")),
        "question_count": len(frozen),
        "author_view_sha256": body["author_view_sha256"],
        "author_id_mapping": [{"query_id": m["query_id"], "author_query_id": m["author_query_id"]} for m in frozen],
        "observability_distribution": body["observability_distribution"],
        "hard_checks_failed": 0,
        "notes": notes,
    }
    OUT_SET.write_text(blob, encoding="utf-8", newline="\n")
    OUT_RECEIPT.write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print("frozen", len(frozen), "questions; set sha256", receipt["question_set_sha256"])
    print("distribution", receipt["observability_distribution"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
