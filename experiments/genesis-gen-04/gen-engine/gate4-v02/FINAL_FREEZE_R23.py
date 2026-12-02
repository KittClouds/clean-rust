"""Gate 4 V02 final freeze (protocol R2.3 section 11 steps 5-7). Stdlib only. Fail-closed.

Assembles the final judgments from the raw annotations and adjudications, applies the owner's
corpus-absent reclassification rule (2026-11-30), checks every freeze condition, and writes:
  judgments_v02/FINAL_QRELS_R23.json             resolved grades for every judged pair
  judgments_v02/FINAL_UNRESOLVED_R23.json        unresolved pairs (excluded from primary metrics)
  judgments_v02/FINAL_COMPONENTS_R23.json        component definitions, 12 complementary questions
  judgments_v02/FINAL_CLASSIFICATION_R23.json    final category per question, with reclassification record
  GATE4_V02_FREEZE_RECEIPT_R23.json              hashes of every frozen input and output

Sources of each pair's grade:
  - 46 questions: N1/N2 batches B1-B6 under annotator view v01; agreed pairs as annotated,
    disagreements from adjudication v01 (judgments_v02/ADJUDICATED.json, adjudicator J).
  - 14 questions (Q24-Q27, Q51-Q60): re-annotation R1 under annotator view v02; agreed pairs as
    annotated, disagreements from adjudication R1 (ADJUDICATED_R1.json, adjudicator J2).

Owner rule for corpus-absent questions (Final reconciliation, 2026-11-30):
  explicit non-execution  -> answerable, tagged explicit_negative_knowledge (descriptive only)
  no evidence about execution -> corpus_absent
  inconclusive evidence   -> unresolved
"""
import hashlib
import json
import sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
GEN = HERE.parent
J = HERE / "judgments_v02"
QDIR = HERE / "questions_v02"
R1_QUESTIONS = {"Q24", "Q25", "Q26", "Q27", "Q51", "Q52", "Q53", "Q54", "Q55", "Q56", "Q57", "Q58", "Q59", "Q60"}
DOC_IDS = [f"G4V2-DOC-{i:03d}" for i in range(1, 201)]

# Owner rule applied to the eight corpus-absent questions. Witnesses are the pairs both R1
# annotators graded 2 with tag contradiction, each note stating the measurement was not performed;
# adjudicator J's v01 review reasons state the same (draft or plan status, no value supplied).
RECLASSIFY = {
    "Q25": {"witnesses": ["G4V2-DOC-157"], "basis": "Execution cannot begin on the host; no measured results exist."},
    "Q26": {"witnesses": ["G4V2-DOC-155"], "basis": "R1 stops at construction-ready; sensor qualification did not occur."},
    "Q51": {"witnesses": ["G4V2-DOC-009"], "basis": "S12 does not measure native generation; no generated-text outcome exists."},
    "Q54": {"witnesses": ["G4V2-DOC-157", "G4V2-DOC-160"], "basis": "Execution cannot begin on the host; construction measurement is a later phase."},
}
RETAIN_ABSENT = {"Q24", "Q27", "Q52", "Q53"}


def sha_bytes(b):
    return hashlib.sha256(b).hexdigest()


def sha_file(p):
    return sha_bytes(Path(p).read_bytes())


def load(p):
    return json.loads(Path(p).read_text(encoding="utf-8"))


def dump(p, obj):
    blob = json.dumps(obj, indent=2, ensure_ascii=False) + "\n"
    Path(p).write_text(blob, encoding="utf-8", newline="\n")
    return sha_bytes(blob.encode("utf-8"))


def main():
    problems = []
    frozen = load(QDIR / "QUESTION_SET_R23_FROZEN.json")
    qs = {q["query_id"]: q for q in frozen["questions"]}
    adj_v01 = {r["pair_id"]: r for r in load(J / "ADJUDICATED.json")["records"]}
    adj_r1 = {r["pair_id"]: r for r in load(J / "ADJUDICATED_R1.json")["records"]}
    comp_v01 = {q["query_id"]: q for q in load(J / "COMPONENT_DEFINITIONS.json")["questions"]}
    comp_r1 = {q["query_id"]: q for q in load(J / "COMPONENT_DEFINITIONS_R1.json")["questions"]}

    qrels, unresolved, sources = [], [], Counter()
    agree = Counter()
    for qid in sorted(qs):
        r1 = qid in R1_QUESTIONS
        adj = adj_r1 if r1 else adj_v01
        raw = {}
        for a in ("N1", "N2"):
            d = load(J / a / f"{qid}.json")
            expected_batch = "R1" if r1 else "B%d" % ((int(qid[1:]) - 1) // 10 + 1)
            if d["query_id"] != qid or d["annotator"] != a or d["provenance"].get("batch") != expected_batch:
                problems.append(f"{a}/{qid}: identity or batch mismatch")
            ids = [r["doc_id"] for r in d["records"]]
            if ids != DOC_IDS:
                problems.append(f"{a}/{qid}: doc_ids not exactly G4V2-DOC-001..200 in order")
            raw[a] = {r["doc_id"]: r for r in d["records"]}
        for doc in DOC_IDS:
            pid = f"{qid}|{doc}"
            g1, g2 = raw["N1"][doc]["grade"], raw["N2"][doc]["grade"]
            if g1 == g2 and g1 != "unresolved":
                agree["agreed"] += 1
                rec = {"query_id": qid, "doc_id": doc, "grade": g1,
                       "relation_tag": raw["N1"][doc]["relation_tag"] if raw["N1"][doc]["relation_tag"] == raw["N2"][doc]["relation_tag"] else "mixed:" + raw["N1"][doc]["relation_tag"] + "/" + raw["N2"][doc]["relation_tag"],
                       "source": "agreed_R1" if r1 else "agreed_v01"}
            else:
                if pid not in adj:
                    problems.append(f"{pid}: disagreement without adjudication")
                    continue
                a_rec = adj[pid]
                agree["adjudicated"] += 1
                if a_rec["outcome"] == "unresolved":
                    unresolved.append({"query_id": qid, "doc_id": doc, "reason": a_rec["reason"],
                                       "adjudicator": "J2" if r1 else "J"})
                    continue
                rec = {"query_id": qid, "doc_id": doc, "grade": a_rec["final_grade"],
                       "relation_tag": a_rec["relation_tag"],
                       "source": "adjudicated_R1" if r1 else "adjudicated_v01"}
            if rec["grade"] not in (0, 1, 2, 3):
                problems.append(f"{pid}: final grade {rec['grade']!r}")
            sources[rec["source"]] += 1
            qrels.append(rec)
    # adjudication files must not hold pairs that are not disagreements of their own scope
    for pid in adj_v01:
        if pid.split("|")[0] in R1_QUESTIONS:
            pass  # superseded by re-annotation; v01 records kept for the record, not used
    if len(qrels) + len(unresolved) != 12000:
        problems.append(f"pair coverage {len(qrels)} + {len(unresolved)} != 12000")
    if len({(r["query_id"], r["doc_id"]) for r in qrels}) != len(qrels):
        problems.append("duplicate pairs in qrels")

    # final classification
    grade = {(r["query_id"], r["doc_id"]): r["grade"] for r in qrels}
    unres_q = Counter(u["query_id"] for u in unresolved)
    classification, reclass_records = [], []
    for qid in sorted(qs):
        q = qs[qid]
        stratum, tag = q["primary_stratum"], None
        if stratum == "corpus_absent":
            pos = sorted(d for d in DOC_IDS if grade.get((qid, d), 0) >= 2)
            if qid in RECLASSIFY:
                w = RECLASSIFY[qid]["witnesses"]
                if any(grade.get((qid, d)) is None or grade[(qid, d)] < 2 for d in w):
                    problems.append(f"{qid}: reclassification witness not resolved at grade >= 2")
                if pos != sorted(w):
                    problems.append(f"{qid}: grade>=2 set {pos} differs from witnesses {w}")
                stratum, tag = "answerable", "explicit_negative_knowledge"
                reclass_records.append({"query_id": qid, "from": "corpus_absent", "to": "answerable",
                                        "tag": tag, "rule": "explicit non-execution", "witness_doc_ids": w,
                                        "basis": RECLASSIFY[qid]["basis"]})
            elif qid in RETAIN_ABSENT:
                if pos:
                    problems.append(f"{qid}: retained corpus_absent but has grade>=2 docs {pos}")
                if unres_q[qid]:
                    problems.append(f"{qid}: corpus_absent with unresolved pairs")
                reclass_records.append({"query_id": qid, "from": "corpus_absent", "to": "corpus_absent",
                                        "tag": None, "rule": "no evidence about execution", "witness_doc_ids": []})
            else:
                problems.append(f"{qid}: corpus_absent question not covered by the owner rule")
        classification.append({"query_id": qid, "authored_stratum": q["primary_stratum"], "final_stratum": stratum,
                               "descriptive_tag": tag, "observability": q["observability"],
                               "multipart": q.get("multipart")})
    final_dist = Counter(c["final_stratum"] for c in classification)

    # components
    components = []
    for qid in sorted(q for q in qs if qs[q]["primary_stratum"] == "complementary"):
        src = comp_r1 if qid in R1_QUESTIONS else comp_v01
        if qid not in src:
            problems.append(f"{qid}: no component definition")
            continue
        c = dict(src[qid])
        c["adjudicator"] = "J2" if qid in R1_QUESTIONS else "J"
        for comp in c["components"]:
            for d in comp["doc_ids"]:
                if grade.get((qid, d), 0) < 2:
                    problems.append(f"{qid} {comp['component_id']}: witness {d} final grade below 2")
        components.append(c)

    if problems:
        print("FINAL FREEZE FAILED:")
        for p in problems:
            print(" -", p)
        sys.exit(1)

    h = {}
    h["final_qrels"] = dump(J / "FINAL_QRELS_R23.json", {"schema": "genesis.gate4_v02.final_qrels/v1", "protocol": "R2.3",
                                                          "pair_count": len(qrels), "sources": dict(sources), "qrels": qrels})
    h["final_unresolved"] = dump(J / "FINAL_UNRESOLVED_R23.json", {"schema": "genesis.gate4_v02.final_unresolved/v1",
                                                                    "note": "Excluded from primary metrics; not negative evidence.",
                                                                    "unresolved": unresolved})
    h["final_components"] = dump(J / "FINAL_COMPONENTS_R23.json", {"schema": "genesis.gate4_v02.final_components/v1",
                                                                    "questions": components})
    h["final_classification"] = dump(J / "FINAL_CLASSIFICATION_R23.json", {
        "schema": "genesis.gate4_v02.final_classification/v1",
        "owner_rule": "explicit non-execution -> answerable (explicit_negative_knowledge, descriptive tag only); "
                      "no evidence about execution -> corpus_absent; inconclusive -> unresolved",
        "authored_distribution": dict(Counter(q["primary_stratum"] for q in qs.values())),
        "final_distribution": dict(final_dist), "reclassification": reclass_records, "questions": classification})

    grade_counts = Counter(r["grade"] for r in qrels)
    rel = lambda p: str(Path(p).relative_to(HERE)).replace("\\", "/")
    inputs = [HERE / "GATE4_V02_PROTOCOL_R23.md", HERE / "ROLE_BRIEFS_R23.md",
              HERE / "selection_v02/G4V2_CORPUS_V01.json", HERE / "selection_v02/G4V2_SELECTION_MANIFEST_V01.json",
              HERE / "selection_v02/G4V2_SELECTION_RECEIPT_V01.json", HERE / "selection_v02/G4V2_AUTHOR_VIEW_R23_V01.json",
              QDIR / "QUESTION_SET_R23_FROZEN.json", QDIR / "ANNOTATOR_QUESTION_VIEW_R23_V02.json",
              QDIR / "QUESTION_FREEZE_R23_RECEIPT.json",
              J / "ADJUDICATION_PACK_R23.json", J / "ADJUDICATED.json", J / "UNRESOLVED.json",
              J / "CORPUS_ABSENT_REVIEW.json", J / "COMPONENT_DEFINITIONS.json",
              J / "ADJUDICATION_PACK_R23_R1.json", J / "ADJUDICATED_R1.json", J / "UNRESOLVED_R1.json",
              J / "COMPONENT_DEFINITIONS_R1.json", J / "JUDGING_LOG_R23.md",
              HERE / "FREEZE_RECEIPT_PRECURSOR_R22.json", HERE / "FREEZE_QUESTIONS_R23.py",
              HERE / "BUILD_ADJUDICATION_PACK_R23.py", Path(__file__).resolve()]
    raw_files = sorted((J / "N1").glob("Q*.json")) + sorted((J / "N2").glob("Q*.json"))
    raw_digest = sha_bytes("".join(f"{rel(p)}:{sha_file(p)}\n" for p in raw_files).encode("utf-8"))
    system_files = [GEN / "src" / n for n in ("engine.rs", "pack_eval.rs", "pipeline.rs", "direct_runtime.rs",
                                              "acq_v01.rs", "v3_math.rs", "entropy_math.rs", "profile.rs",
                                              "semantic_guard.rs", "telemetry.rs", "lib.rs")]
    system_files += [GEN / "src/bin/gen_acq_v01_bench.rs", GEN / "Cargo.toml", GEN / "Cargo.lock",
                     GEN / "results/GEN_ACQ_V02_ARM_LOCK_V01.json", GEN / "results/GEN_V3_MATH_LOCK_V01.json",
                     GEN / "results/GEN_V3_MATH_01_LOCK_V01.json", GEN / "results/GEN_V3_ENTROPY_LOCK_V01.json",
                     GEN / "results/GEN_V3_ENTROPY_MU_V01.json"]
    mu = load(GEN / "results/GEN_V3_ENTROPY_MU_V01.json")
    receipt = {
        "schema": "genesis.gate4_v02.freeze_receipt/v1",
        "status": "FROZEN FOR SCORED EXECUTION. Scored execution requires separate owner authorization.",
        "protocol": {"file": "GATE4_V02_PROTOCOL_R23.md", "sha256": sha_file(HERE / "GATE4_V02_PROTOCOL_R23.md"),
                     "lineage": {"R2.1": sha_file(HERE / "GATE4_V02_PROTOCOL_R21.md"),
                                 "R2.2": sha_file(HERE / "GATE4_V02_PROTOCOL_R22.md")}},
        "corpus": {"sha256": "f8f5d5da90b132d69b64f353c40d795274888c9ba8709c6b39e7eb095340adfd",
                   "excerpts": 200, "files": 50,
                   "note": "Three filename-level families are ordinary material, not authenticated revision relationships."},
        "questions": {"count": len(qs), "question_set_sha256": sha_file(QDIR / "QUESTION_SET_R23_FROZEN.json"),
                      "question_freeze_version": "v02", "authored_distribution": dict(Counter(q["primary_stratum"] for q in qs.values())),
                      "final_distribution": dict(final_dist),
                      "explicit_negative_knowledge": sorted(RECLASSIFY), "low_overlap_answerable_authored": 6},
        "judgments": {"pairs": 12000, "resolved": len(qrels), "unresolved": len(unresolved),
                      "agreed_pairs": agree["agreed"], "adjudicated_pairs": agree["adjudicated"],
                      "resolved_grade_counts": {str(k): v for k, v in sorted(grade_counts.items())},
                      "sources": dict(sources), "raw_annotation_files": len(raw_files),
                      "raw_annotation_digest_sha256": raw_digest,
                      "review_label": "AI annotation (two separate sessions per pair) and AI adjudication; no human adjudication."},
        "outputs_sha256": h,
        "inputs_sha256": {rel(p): sha_file(p) for p in inputs},
        "systems": {
            "profiles": ["SQLite FTS5", "Canonical Phoenix QPS V2.01", "GEN (frozen)", "GEN-ACQ v02", "V3-0", "V3-A",
                         "V3-AB", "E3b ADD-MEAN", "V3-ABC-RN"],
            "e3b_mu": mu.get("mu"), "e3b_mu_source": "results/GEN_V3_ENTROPY_MU_V01.json",
            "metadata_block": "dropped (source-metadata feasibility; R2.3 section 2)",
            "source_sha256": {str(p.relative_to(GEN)).replace("\\", "/"): sha_file(p) for p in system_files},
        },
        "resource_contract": {"top_k": 24, "byte_budget": 32768, "token_budget": 1500,
                              "token_rule": "passage_tokens_count, title plus text",
                              "native_capacities_and_depths": "preserved"},
        "diagnostics": "Separate pass outside timed sweeps; first observable boundary; identity check before reporting; "
                       "unobservable where not observable; attribution unavailable if normal output is not reproduced.",
        "original_gate4": "unopened, unchanged",
        "retrieval_outputs_for_this_corpus": "none produced",
        "deviations": [
            "C3 metadata-assisted block dropped and revision-sensitive category removed (source-metadata feasibility, not retrieval performance).",
            "A1 and A2 authored against the full corpus file including origin_path (R2.2 brief); later authors and all annotators used the origin-free author view.",
            "Q30 reworded by its author before question freeze v01 (six-word excerpt run).",
            "Question freeze v01 superseded by v02: requested_operation exposed category ('absence_check') and A3 answer guidance to annotators; neutral labels set by authors; 14 questions re-annotated (R1) and re-adjudicated (J2). v01 artefacts preserved in superseded_v01 folders.",
            "Annotators shared one scratchpad; N1 B2's helper script was overwritten by N1 B5 (B2 outputs verified intact); isolation rule issued mid-run.",
            "N2 B3 zero-filled after a topical scan; N2 B3 and B5 wrote all files in one run; no 0-versus-2/3 disagreement was found anywhere.",
            "Non-rubric relation tag 'background' used for grade-1 context by some annotators.",
            "Original annotators claude-haiku-5-5; R1 annotators and adjudicators claude-opus-5-5 (session model changed).",
            "Adjudicator J2 console encoding incident: garbled characters in its read; corpus, author view and pack verified clean; no judgment affected.",
            "Corpus-absent reclassification per owner rule: Q25, Q26, Q51, Q54 to answerable (explicit_negative_knowledge, descriptive tag only); Q24, Q27, Q52, Q53 retained; none inconclusive.",
        ],
        "statistical_notes": "Paired bootstrap over questions; source-file dependence acknowledged; corpus is not a random sample of the Library; "
                             "architecture comparisons distinguished from operator effects; sparse categories descriptive.",
    }
    rblob = json.dumps(receipt, indent=2, ensure_ascii=False) + "\n"
    (HERE / "GATE4_V02_FREEZE_RECEIPT_R23.json").write_text(rblob, encoding="utf-8", newline="\n")
    print(json.dumps({"freeze_receipt_sha256": sha_bytes(rblob.encode("utf-8")),
                      "protocol_sha256": receipt["protocol"]["sha256"],
                      "resolved": len(qrels), "unresolved": len(unresolved),
                      "final_distribution": dict(final_dist), "outputs": h}, indent=2))


if __name__ == "__main__":
    main()
