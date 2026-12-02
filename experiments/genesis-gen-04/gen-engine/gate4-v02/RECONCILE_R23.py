"""Gate 4 V02 closeout reconciliation (Scientist 1 closeout). Reads frozen outputs only; runs no
retrieval and changes no parameter. Stdlib only. Writes results/GATE4_V02_RECONCILIATION_DATA_R23.json.
"""
import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
RAW = HERE / "results" / "GATE4_V02_RUN_R23_RAW.json"
SCORES = HERE / "results" / "GATE4_V02_SCORES_R23.json"
CLS = HERE / "judgments_v02" / "FINAL_CLASSIFICATION_R23.json"
QRELS = HERE / "judgments_v02" / "FINAL_QRELS_R23.json"
CORPUS = HERE / "selection_v02" / "G4V2_CORPUS_V01.json"
OUT = HERE / "results" / "GATE4_V02_RECONCILIATION_DATA_R23.json"


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def main():
    raw = json.loads(RAW.read_text(encoding="utf-8"))
    scores = json.loads(SCORES.read_text(encoding="utf-8"))
    cls = {c["query_id"]: c for c in json.loads(CLS.read_text(encoding="utf-8"))["questions"]}
    qrels = json.loads(QRELS.read_text(encoding="utf-8"))["qrels"]
    corpus = {d["doc_id"]: d for d in json.loads(CORPUS.read_text(encoding="utf-8"))["docs"]}
    doc_ids = raw["doc_index_to_doc_id"]
    grade = {}
    for r in qrels:
        grade.setdefault(r["query_id"], {})[r["doc_id"]] = r["grade"]

    def bytes_of(d):
        c = corpus[doc_ids[d]]
        return len(c["title"].encode("utf-8")) + len(c["text"].encode("utf-8"))

    prof = raw["profiles"]
    agg = {}
    for name, p in prof.items():
        items, bts, admitted, touched, n_ok = [], [], [], [], 0
        for rec in p["per_query"]:
            dl = rec["delivered"]
            items.append(len(dl))
            bts.append(sum(bytes_of(d) for d in dl))
            if rec.get("candidate_tiers") is not None and "refusal" not in rec:
                admitted.append(len(rec["candidate_tiers"]))
                touched.append(len(rec["touched"]))
            if "refusal" not in rec:
                n_ok += 1
        agg[name] = {
            "questions": len(items),
            "answered_questions": n_ok,
            "delivered_items_total": sum(items),
            "delivered_items_mean": sum(items) / len(items),
            "delivered_bytes_total_corpus_measure": sum(bts),
            "delivered_bytes_mean_corpus_measure": sum(bts) / len(bts),
            "delivered_tokens": "unavailable: engine token accounting is not exported; the reference packer's token count is not exported",
            "admitted_candidates_mean": (sum(admitted) / len(admitted)) if admitted else None,
            "touched_terms_mean": (sum(touched) / len(touched)) if touched else None,
            "median_sweep_p95_us": p["latency"]["median_sweep_p95_us"],
        }

    # V3-A versus V3-AB: quality and membership
    va, vab = prof["V3-A"]["per_query"], prof["V3-AB"]["per_query"]
    same_members = sum(1 for a, b in zip(va, vab) if sorted(a["delivered"]) == sorted(b["delivered"]))
    same_order = sum(1 for a, b in zip(va, vab) if a["delivered"] == b["delivered"])
    per = scores["per_question"]
    eq_recall_diff_members = []
    for a, b in zip(va, vab):
        q = a["query_id"]
        ra = per["V3-A"][q]["deliv_recall_strong"]
        rb = per["V3-AB"][q]["deliv_recall_strong"]
        if ra is not None and ra == rb and sorted(a["delivered"]) != sorted(b["delivered"]):
            eq_recall_diff_members.append(q)
    defined = [q for q in per["V3-A"] if per["V3-A"][q]["deliv_recall_strong"] is not None]
    pairs_equal_recall = sum(1 for q in defined if per["V3-A"][q]["deliv_recall_strong"] == per["V3-AB"][q]["deliv_recall_strong"])

    # boundary attribution check: which questions carry posting_visibility losses, and their strong sets
    pv = {}
    for p in per:
        for q in per[p]:
            for d, b in per[p][q].get("boundaries", {}).items():
                if b == "posting_visibility":
                    pv.setdefault(p, {}).setdefault(q, set()).add(d)
    pv_docs = {}
    for p in pv:
        for q in pv[p]:
            pv_docs.setdefault(q, set()).update(pv[p][q])
    pv_check = {}
    for q, v in pv_docs.items():
        g = grade.get(q, {})
        pv_check[q] = {
            "docs": sorted(doc_ids[int(d)] for d in v),
            "grades_of_those_docs": {doc_ids[int(d)]: g.get(doc_ids[int(d)]) for d in v},
            "refused_in_any_engine_profile": any(raw_refused(raw, q, p) for p in prof if p not in ("SQLite FTS5", "Canonical Phoenix QPS V2.01")),
            "strong_relevant_total": sum(1 for x in g.values() if x >= 2),
            "posting_visibility_strong_docs": sum(1 for d in v if g.get(doc_ids[int(d)], 0) >= 2),
        }

    # corpus-absent: defined nDCG and denominators
    absent = [q for q in cls if cls[q]["final_stratum"] == "corpus_absent"]
    absent_detail = {}
    for q in absent:
        g = grade.get(q, {})
        absent_detail[q] = {
            "strong_relevant_docs_g2plus": sum(1 for v in g.values() if v >= 2),
            "contextual_docs_g1": sum(1 for v in g.values() if v == 1),
            "ndcg10_by_profile": {p: per[p][q]["ndcg10"] for p in per},
            "recall_strong_defined": per["GEN"][q]["recall10_strong"] is not None,
        }

    # secondary nDCG contrasts
    sec = {k: scores["contrasts"][k]["ndcg10"] for k in ["C2_frontier_V3AB_minus_GENACQv02_all", "C3_accessibility_VA_minus_V30_low_overlap_answerable"]}
    sec_wl = {k: {"wins": v["wins"], "losses": v["losses"], "ties": v["ties"]} for k, v in sec.items()}

    # near-tie: needs structural candidate scores, which the frozen run output does not record
    near_tie = "unavailable: the frozen run output records candidate tiers but not structural scores; the near-tie subset (R2.1 section 4.1) cannot be recomputed without a new run, which this closeout does not perform"

    out = {
        "schema": "genesis.gate4_v02.reconciliation_data/v1",
        "inputs_sha256": {"raw_run": sha(RAW), "scores": sha(SCORES), "classification": sha(CLS), "qrels": sha(QRELS)},
        "aggregates": agg,
        "v3a_vs_v3ab": {
            "delivered_sets_identical_questions": same_members,
            "delivered_order_identical_questions": same_order,
            "questions_equal_recall_with_different_member_sets": eq_recall_diff_members,
            "questions_with_defined_recall_equal": pairs_equal_recall,
            "questions_with_defined_recall": len(defined),
            "total_questions": len(va),
        },
        "posting_visibility_check": pv_check,
        "corpus_absent": absent_detail,
        "secondary_ndcg_contrasts": sec,
        "secondary_contrast_wins_losses": sec_wl,
        "near_tie": near_tie,
        "directional_identifier_diagnostics": "category-level means only (scores file descriptive block); notation-level and direction-level diagnostics were not computed in the frozen outputs",
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False, default=lambda o: sorted(o) if isinstance(o, set) else str(o)), encoding="utf-8", newline="\n")
    print(json.dumps({"out_sha256": sha(OUT), "pv_check": pv_check, "absent": {q: (v["strong_relevant_docs_g2plus"], v["contextual_docs_g1"]) for q, v in absent_detail.items()}, "v3a_vs_v3ab": out["v3a_vs_v3ab"]}, indent=1, default=str))


def raw_refused(raw, q, profile):
    for rec in raw["profiles"][profile]["per_query"]:
        if rec["query_id"] == q:
            return rec.get("refusal")
    return None


if __name__ == "__main__":
    main()
