"""Gate 4 V02 adjudication pack builder (protocol R2.3 section 11 step 4). Stdlib only.

Mechanical. Builds the adjudicator's input from the two raw annotation sets:
  1. every N1/N2 disagreement, with the excerpt text, the question and both judgments under
     neutral labels A and B (assigned per pair by SHA-256 parity, so neither annotator is
     consistently first);
  2. a corpus-absent review section for every corpus-absent question that has any excerpt graded
     1 or higher by either annotator;
  3. a component section for every complementary question, listing every excerpt graded 1 or
     higher by either annotator.
The label map is written separately and is not given to the adjudicator. Author answer keys
(supporting_doc_ids, notes, provisional components) are not included.

Run:  python -I BUILD_ADJUDICATION_PACK_R23.py
"""
import hashlib
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
J = HERE / "judgments_v02"
VIEW = HERE / "selection_v02" / "G4V2_AUTHOR_VIEW_R23_V01.json"
FROZEN = HERE / "questions_v02" / "QUESTION_SET_R23_FROZEN.json"
PACK = J / "ADJUDICATION_PACK_R23.json"
LABELS = J / "ADJUDICATION_LABEL_MAP_R23.json"


def sha(s):
    return hashlib.sha256(s.encode("utf-8")).hexdigest()


def pos(g, k):
    return isinstance(g, int) and g >= k


def main():
    # Optional subset run: python -I BUILD_ADJUDICATION_PACK_R23.py <suffix> Q24 Q25 ...
    global PACK, LABELS
    only = None
    if len(sys.argv) > 2:
        suffix, only = sys.argv[1], set(sys.argv[2:])
        PACK = J / f"ADJUDICATION_PACK_R23_{suffix}.json"
        LABELS = J / f"ADJUDICATION_LABEL_MAP_R23_{suffix}.json"
    docs = {d["doc_id"]: d for d in json.loads(VIEW.read_text(encoding="utf-8"))["docs"]}
    qs = {q["query_id"]: q for q in json.loads(FROZEN.read_text(encoding="utf-8"))["questions"]}
    disagreements, absent, comps, label_map = [], [], [], {}
    for qid in sorted(qs):
        if only is not None and qid not in only:
            continue
        q = qs[qid]
        raw = {a: {r["doc_id"]: r for r in json.loads((J / a / f"{qid}.json").read_text(encoding="utf-8"))["records"]}
               for a in ("N1", "N2")}
        qfields = {"query_id": qid, "query_text": q["query_text"], "requested_operation": q["requested_operation"],
                   "intended_reading": q.get("intended_reading")}

        def labelled(doc_id):
            first = "N1" if int(sha(qid + "|" + doc_id), 16) % 2 == 0 else "N2"
            second = "N2" if first == "N1" else "N1"
            label_map[f"{qid}|{doc_id}"] = {"A": first, "B": second}
            strip = lambda r: {"grade": r["grade"], "relation_tag": r["relation_tag"], "notes": r.get("notes", "")}
            return {"A": strip(raw[first][doc_id]), "B": strip(raw[second][doc_id])}

        def excerpt(doc_id):
            return {"doc_id": doc_id, "title": docs[doc_id]["title"], "text": docs[doc_id]["text"]}

        for doc_id in sorted(raw["N1"]):
            if raw["N1"][doc_id]["grade"] != raw["N2"][doc_id]["grade"]:
                disagreements.append({"pair_id": f"{qid}|{doc_id}", **qfields, **excerpt(doc_id),
                                      "judgments": labelled(doc_id)})
        cands = [d for d in sorted(raw["N1"]) if pos(raw["N1"][d]["grade"], 1) or pos(raw["N2"][d]["grade"], 1)]
        if q["primary_stratum"] == "corpus_absent" and cands:
            absent.append({**qfields, "author_absence_reason": q.get("absence_reason"),
                           "excerpts": [{**excerpt(d), "judgments": labelled(d)} for d in cands]})
        if q["primary_stratum"] == "complementary":
            comps.append({**qfields, "multipart": q.get("multipart"),
                          "candidates": [{**excerpt(d), "judgments": labelled(d)} for d in cands]})

    pack = {"schema": "genesis.gate4_v02.adjudication_pack/v1", "protocol": "R2.3 section 11 step 4",
            "disagreement_count": len(disagreements), "disagreements": disagreements,
            "corpus_absent_review": absent, "complementary_components": comps}
    blob = json.dumps(pack, indent=2, ensure_ascii=False) + "\n"
    PACK.write_text(blob, encoding="utf-8", newline="\n")
    lblob = json.dumps(label_map, indent=2) + "\n"
    LABELS.write_text(lblob, encoding="utf-8", newline="\n")
    print(json.dumps({"disagreements": len(disagreements), "corpus_absent_review_questions": len(absent),
                      "complementary_questions": len(comps),
                      "complementary_candidates": sum(len(c["candidates"]) for c in comps),
                      "pack_sha256": sha(blob), "label_map_sha256": sha(lblob)}, indent=2))


if __name__ == "__main__":
    main()
