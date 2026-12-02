"""Gate 4 V02 question-set freeze (protocol R2.3 section 11 step 2). Stdlib only.

Reads the three author files, normalises the component format, checks the R2.3 allocation,
writes the frozen question set (with answer-key fields), the annotator view (answer keys and
stratum removed), and a freeze receipt with SHA-256 of every file. Fail-closed on any check.

Run:  python -I FREEZE_QUESTIONS_R23.py
"""
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
CORPUS = HERE / "selection_v02" / "G4V2_CORPUS_V01.json"
AUTHOR_FILES = [HERE / "questions_v02" / n for n in ("QUESTIONS_A1.json", "QUESTIONS_A2.json", "QUESTIONS_A3.json")]
FROZEN = HERE / "questions_v02" / "QUESTION_SET_R23_FROZEN.json"
ANNOT_VIEW = HERE / "questions_v02" / "ANNOTATOR_QUESTION_VIEW_R23_V02.json"
FREEZE_VERSION = "v02"  # v01 preserved in questions_v02/superseded_v01/
RECEIPT = HERE / "questions_v02" / "QUESTION_FREEZE_R23_RECEIPT.json"

TARGET = {"answerable": 14, "directional": 10, "identifier_cross_notation": 8,
          "complementary": 12, "ambiguous": 8, "corpus_absent": 8}
REQUIRED_KEYS = {"query_id", "primary_stratum", "query_text", "requested_operation", "observability",
                 "multipart", "supporting_doc_ids", "provenance"}


def sha_bytes(b):
    return hashlib.sha256(b).hexdigest()


def words(s):
    return re.findall(r"[a-z0-9]+", s.lower())


def normalise_components(rec):
    comps = rec.get("required_components")
    if comps is None:
        return None
    out = []
    for i, c in enumerate(comps, 1):
        if isinstance(c, dict):
            out.append({"component_id": c["component_id"], "type": c.get("type", "unrecorded"),
                        "doc_ids": c["doc_ids"]})
        else:  # author wrote a bare list of alternative doc_ids
            out.append({"component_id": f"C{i}", "type": "unrecorded", "doc_ids": list(c)})
    return out


def main():
    corpus = json.loads(CORPUS.read_text(encoding="utf-8"))
    doc_ids = {d["doc_id"] for d in corpus["docs"]}
    excerpt_runs = set()
    for d in corpus["docs"]:
        w = words(d["text"])
        for i in range(len(w) - 5):
            excerpt_runs.add(tuple(w[i:i + 6]))

    rows, file_hashes = [], {}
    for f in AUTHOR_FILES:
        raw = f.read_bytes()
        file_hashes[f.name] = sha_bytes(raw)
        rows += json.loads(raw.decode("utf-8"))["questions"]

    problems = []
    ids = [r["query_id"] for r in rows]
    if len(rows) != 60 or len(set(ids)) != 60:
        problems.append(f"count/uniqueness: {len(rows)} rows, {len(set(ids))} unique ids")
    if sorted(ids) != [f"Q{i:02d}" for i in range(1, 61)]:
        problems.append("ids are not Q01..Q60")
    for r in rows:
        missing = REQUIRED_KEYS - set(r)
        if missing:
            problems.append(f"{r.get('query_id')}: missing {sorted(missing)}")
        if r.get("version_identity"):
            problems.append(f"{r['query_id']}: revision field present")
        if r["primary_stratum"] == "corpus_absent" and not r.get("absence_reason"):
            problems.append(f"{r['query_id']}: corpus_absent without absence_reason")
        op = r.get("requested_operation", "")
        if op == "absence_check" or not re.fullmatch(r"[a-z_]{3,40}", op):
            problems.append(f"{r['query_id']}: requested_operation is not a neutral label: {op[:40]!r}")
        for d in r.get("supporting_doc_ids") or []:
            if d not in doc_ids:
                problems.append(f"{r['query_id']}: unknown doc_id {d}")
    if len({r["query_text"] for r in rows}) != 60:
        problems.append("duplicate query_text")
    counts = Counter(r["primary_stratum"] for r in rows)
    if dict(counts) != TARGET:
        problems.append(f"allocation differs from R2.3 section 3: {dict(counts)}")
    low_ans = sum(1 for r in rows if r["primary_stratum"] == "answerable" and r["observability"] == "low_overlap")
    if low_ans < 6:
        problems.append(f"low-overlap answerable {low_ans} < 6")

    quoted = []
    for r in rows:
        w = words(r["query_text"])
        if any(tuple(w[i:i + 6]) in excerpt_runs for i in range(len(w) - 5)):
            quoted.append(r["query_id"])
    if quoted:
        problems.append(f"six-word run shared with an excerpt: {quoted}")

    for r in rows:
        r["required_components"] = normalise_components(r)
    rows.sort(key=lambda r: r["query_id"])

    frozen = {"schema": "genesis.gate4_v02.question_set_frozen/v1", "protocol": "R2.3",
              "corpus_sha256": "f8f5d5da90b132d69b64f353c40d795274888c9ba8709c6b39e7eb095340adfd",
              "question_count": len(rows), "actual_distribution": dict(counts),
              "low_overlap_answerable": low_ans, "questions": rows}
    frozen_blob = json.dumps(frozen, indent=2, ensure_ascii=False) + "\n"

    annot = {"schema": "genesis.gate4_v02.annotator_question_view/v1", "protocol": "R2.3",
             "note": "Answer keys, supporting_doc_ids, notes, stratum and component definitions are withheld.",
             "questions": [{"query_id": r["query_id"], "query_text": r["query_text"],
                            "requested_operation": r["requested_operation"],
                            "intended_reading": r.get("intended_reading")} for r in rows]}
    annot_blob = json.dumps(annot, indent=2, ensure_ascii=False) + "\n"

    receipt = {"schema": "genesis.gate4_v02.question_freeze_receipt/v1", "protocol": "R2.3 section 11 step 2",
               "checks_passed": not problems, "problems": problems,
               "source_author_file_sha256": file_hashes,
               "frozen_question_set_sha256": sha_bytes(frozen_blob.encode("utf-8")),
               "annotator_question_view_sha256": sha_bytes(annot_blob.encode("utf-8")),
               "author_view_sha256": "221a17b36df5109c544ac461dc0a403054a14e8f4d13ba984be533937587a814",
               "actual_distribution": dict(counts), "low_overlap_answerable": low_ans,
               "deviations": [
                   "A1 and A2 authored against the full corpus file including origin_path (R2.2 brief).",
                   "Authors added notes and session fields beyond the R2.1 schema; session is unknown.",
                   "A1 and A2 component records are bare alternative lists with no type; types are recorded as unrecorded and are finalised in adjudication (R2.3 section 6).",
                   "Revision-sensitive category removed; no question carries version_identity.",
                   "C3 metadata block dropped (R2.3 section 2).",
                   "Q30 query_text reworded by its author after a six-word run was found in an excerpt.",
                   "Freeze v02 supersedes v01 (ff62c81f..., preserved in questions_v02/superseded_v01/). Defect in v01: the annotator view showed requested_operation, which for the eight corpus-absent questions was 'absence_check' (revealing the category and redefining the task) and for Q55-Q60 contained answer guidance. Authors relabelled requested_operation for Q24-Q27, Q51-Q54 and Q55-Q60 with a neutral operation label; Q55-Q60 answer guidance moved to notes. No query_text changed. Affected 14 questions re-annotated by fresh sessions."]}
    receipt["freeze_version"] = FREEZE_VERSION

    if problems:
        print("FREEZE FAILED:")
        for p in problems:
            print(" -", p)
        sys.exit(1)

    FROZEN.write_text(frozen_blob, encoding="utf-8", newline="\n")
    ANNOT_VIEW.write_text(annot_blob, encoding="utf-8", newline="\n")
    RECEIPT.write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: receipt[k] for k in ("checks_passed", "frozen_question_set_sha256",
                                              "annotator_question_view_sha256", "actual_distribution",
                                              "low_overlap_answerable")}, indent=2))


if __name__ == "__main__":
    main()
