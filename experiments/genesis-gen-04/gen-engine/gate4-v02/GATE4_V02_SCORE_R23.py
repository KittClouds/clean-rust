"""Gate 4 V02 scoring and statistics (protocol R2.3 sections 6, 8, 9). Stdlib only.

Input:  results/GATE4_V02_RUN_R23_RAW.json (written by src/bin/gate4_v02_run.rs; retrieval only)
        judgments_v02/FINAL_QRELS_R23.json, FINAL_UNRESOLVED_R23.json, FINAL_COMPONENTS_R23.json,
        FINAL_CLASSIFICATION_R23.json, questions_v02/QUESTION_SET_R23_FROZEN.json
Output: results/GATE4_V02_SCORES_R23.json

Metric definitions (fixed here, before scored output was read):
  - Strong relevance: grade >= 2. Any relevance: grade >= 1.
  - Recall@10 strong = |top10 with g>=2| / |g>=2 docs|   (undefined when no g>=2 doc: excluded)
  - nDCG@10: gain 2^g - 1, ideal from all 200 graded docs of the question.
  - Hit@10 strong: at least one g>=2 doc in top10.
  - Delivered recall strong = |delivered with g>=2| / |g>=2 docs|  (the 24-item delivery).
  - Component coverage (delivered): fraction of required components with at least one alternative delivered.
  - Complete = every component covered.
  - Top-10 ranking losses and delivery losses are reported separately (R2.3 section 8).
  - The unresolved pair Q22|G4V2-DOC-057 is removed from rankings and gains before scoring.
  - A native refusal (engine query-size limit) is a delivery of nothing: it scores zero and is
    reported as a refusal; a sensitivity analysis excludes refused questions.

Contrasts (paired, over questions; bootstrap 10,000 resamples over questions, seed 20261130):
  C1 primary structural depth  V3-AB - V3-A           complementary questions
  C2 secondary frontier        V3-AB - GEN-ACQ v02     all questions
  C3 accessibility             V3-A - V3-0             low-overlap answerable questions
  C4 additive                  E3b - V3-AB             ambiguous questions
  C5 compression               V3-ABC-RN - V3-AB       complementary questions
  C6 composite (architectural) GEN - QPS               all questions
  C7 composite (architectural) GEN-ACQ v02 - QPS       all questions
Each contrast is reported on delivered recall strong (primary), nDCG@10 and hit@10 strong.
"""
import hashlib
import json
import random
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
RAW = HERE / "results" / "GATE4_V02_RUN_R23_RAW.json"
OUT = HERE / "results" / "GATE4_V02_SCORES_R23.json"
J = HERE / "judgments_v02"
Q = HERE / "questions_v02"
BOOT = 10_000
SEED = 20261130
UNRESOLVED_PAIR = ("Q22", "G4V2-DOC-057")
EXPLICIT_NEG = {"Q25", "Q26", "Q51", "Q54"}


def sha_file(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def load(p):
    return json.loads(Path(p).read_text(encoding="utf-8"))


def dcg(gains):
    return sum(g / __import__("math").log2(i + 2) for i, g in enumerate(gains))


def main():
    raw = load(RAW)
    doc_ids = raw["doc_index_to_doc_id"]
    idx = {d: i for i, d in enumerate(doc_ids)}
    qrels = load(J / "FINAL_QRELS_R23.json")["qrels"]
    grade = defaultdict(dict)
    for r in qrels:
        grade[r["query_id"]][idx[r["doc_id"]]] = r["grade"]
    unres_idx = idx[UNRESOLVED_PAIR[1]]
    cls = {c["query_id"]: c for c in load(J / "FINAL_CLASSIFICATION_R23.json")["questions"]}
    comps = {c["query_id"]: c for c in load(J / "FINAL_COMPONENTS_R23.json")["questions"]}
    qset = sorted(cls)
    observ = {q["query_id"]: q["observability"] for q in load(Q / "QUESTION_SET_R23_FROZEN.json")["questions"]}

    profiles = list(raw["profiles"].keys())
    per = {p: {} for p in profiles}
    for p in profiles:
        for rec in raw["profiles"][p]["per_query"]:
            qid = rec["query_id"]
            menu = [d for d in rec["menu"] if not (qid == UNRESOLVED_PAIR[0] and d == unres_idx)]
            deliv = [d for d in rec["delivered"] if not (qid == UNRESOLVED_PAIR[0] and d == unres_idx)]
            g = grade[qid]
            if qid == UNRESOLVED_PAIR[0]:
                g = {k: v for k, v in g.items() if k != unres_idx}
            strong = {d for d, v in g.items() if v >= 2}
            anyrel = {d for d, v in g.items() if v >= 1}
            top10 = menu[:10]
            gains_ideal = sorted((v for v in g.values()), reverse=True)[:10]
            ideal = dcg([2 ** v - 1 for v in gains_ideal])
            got = dcg([2 ** g.get(d, 0) - 1 for d in top10])
            row = {
                "refused": "refusal" in rec,
                "strong_total": len(strong),
                "recall10_strong": (len(set(top10) & strong) / len(strong)) if strong else None,
                "recall10_any": (len(set(top10) & anyrel) / len(anyrel)) if anyrel else None,
                "ndcg10": (got / ideal) if ideal > 0 else None,
                "hit10_strong": (1.0 if set(top10) & strong else 0.0) if strong else None,
                "deliv_recall_strong": (len(set(deliv) & strong) / len(strong)) if strong else None,
                "deliv_n": len(deliv),
                "deliv_strong": len(set(deliv) & strong),
            }
            # component coverage (complementary questions)
            if qid in comps and comps[qid]["components"]:
                cs = comps[qid]["components"]
                cov_del = [any(idx[d] in deliv for d in c["doc_ids"]) for c in cs]
                cov_top = [any(idx[d] in top10 for d in c["doc_ids"]) for c in cs]
                row["components_total"] = len(cs)
                row["component_cov_deliv"] = sum(cov_del) / len(cs)
                row["component_complete_deliv"] = all(cov_del)
                row["component_cov_top10"] = sum(cov_top) / len(cs)
            # first observable boundary for each relevant undelivered document (R2.3 section 8)
            touched = set(rec.get("touched") or []) if rec.get("touched") is not None else None
            tiers = {t[0]: t[1] for t in (rec.get("candidate_tiers") or [])}
            inv = set(rec["v3_inventory"]) if rec.get("v3_inventory") is not None else None
            sel = set(rec["v3_selected"]) if rec.get("v3_selected") is not None else None
            menu_set = set(menu)
            boundaries = {}
            for d in strong - set(deliv):
                if touched is None:
                    boundaries[d] = "unobservable"
                elif d not in touched:
                    boundaries[d] = "posting_visibility"
                elif d not in tiers:
                    boundaries[d] = "eligibility_or_acquisition_capacity"
                elif inv is not None and d not in inv:
                    boundaries[d] = "structural_depth"
                elif sel is not None and d in inv and d not in sel:
                    boundaries[d] = "adaptive_selection"
                elif d not in menu_set:
                    boundaries[d] = "ranking_or_menu"
                else:
                    boundaries[d] = "physical_packing"
            row["boundaries"] = {str(k): v for k, v in boundaries.items()}
            row["top10_loss_docs"] = len(strong - set(top10))
            per[p][qid] = row

    # ---- contrasts -------------------------------------------------------------------------
    def qs_of(stratum=None, cat=None, exclude=()):
        out = []
        for q in qset:
            if q in exclude:
                continue
            if stratum is not None and cls[q]["final_stratum"] != stratum:
                continue
            if cat is not None and q not in cat:
                continue
            out.append(q)
        return out

    complementary = qs_of("complementary")
    ambiguous = qs_of("ambiguous")
    low_ans = [q for q in qset if cls[q]["final_stratum"] == "answerable" and observ[q] == "low_overlap"]
    all_q = qset
    refused = {q for q in qset if per["GEN"][q]["refused"] or per["V3-AB"][q]["refused"]}

    def paired(a, b, qs, metric):
        vals = []
        for q in qs:
            x, y = per[a][q][metric], per[b][q][metric]
            if x is None or y is None:
                continue
            vals.append((q, x - y))
        return vals

    def summarize(vals):
        if not vals:
            return {"n": 0}
        d = [v for _, v in vals]
        rng = random.Random(SEED)
        n = len(d)
        boots = []
        for _ in range(BOOT):
            s = 0.0
            for _ in range(n):
                s += d[rng.randrange(n)]
            boots.append(s / n)
        boots.sort()
        mean = sum(d) / n
        return {
            "n": n,
            "mean_difference": mean,
            "ci95_paired_bootstrap": [boots[int(0.025 * BOOT)], boots[int(0.975 * BOOT) - 1]],
            "wins": sum(1 for x in d if x > 0),
            "losses": sum(1 for x in d if x < 0),
            "ties": sum(1 for x in d if x == 0),
        }

    contrasts = {
        "C1_structural_depth_V3AB_minus_VA_complementary": ("V3-AB", "V3-A", complementary),
        "C2_frontier_V3AB_minus_GENACQv02_all": ("V3-AB", "GEN-ACQ v02", all_q),
        "C3_accessibility_VA_minus_V30_low_overlap_answerable": ("V3-A", "V3-0", low_ans),
        "C4_additive_E3b_minus_V3AB_ambiguous": ("E3b ADD-MEAN", "V3-AB", ambiguous),
        "C5_compression_VABCRN_minus_VAB_complementary": ("V3-ABC-RN", "V3-AB", complementary),
        "C6_composite_GEN_minus_QPS_all": ("GEN", "Canonical Phoenix QPS V2.01", all_q),
        "C7_composite_GENACQv02_minus_QPS_all": ("GEN-ACQ v02", "Canonical Phoenix QPS V2.01", all_q),
    }
    metrics = ["deliv_recall_strong", "ndcg10", "hit10_strong"]
    results = {"contrasts": {}, "contrasts_excluding_refused": {}}
    for name, (a, b, qs) in contrasts.items():
        results["contrasts"][name] = {m: summarize(paired(a, b, qs, m)) for m in metrics}
        results["contrasts_excluding_refused"][name] = {
            m: summarize(paired(a, b, [q for q in qs if q not in refused], m)) for m in metrics
        }

    # ---- per-profile, per-stratum descriptive means ----------------------------------------
    descriptive = {}
    for p in profiles:
        block = {}
        for stratum in ["answerable", "directional", "identifier_cross_notation", "complementary", "ambiguous", "corpus_absent"]:
            qs = qs_of(stratum)
            vals = {m: [per[p][q][m] for q in qs if per[p][q][m] is not None] for m in ["deliv_recall_strong", "ndcg10", "hit10_strong"]}
            block[stratum] = {m: (sum(v) / len(v) if v else None) for m, v in vals.items()}
            block[stratum]["n_defined_recall"] = len(vals["deliv_recall_strong"])
        block["explicit_negative_subset"] = {m: (sum(per[p][q][m] for q in EXPLICIT_NEG if per[p][q][m] is not None) / max(1, sum(1 for q in EXPLICIT_NEG if per[p][q][m] is not None))) for m in ["deliv_recall_strong", "ndcg10"]}
        block["refusals"] = sorted(q for q in qset if per[p][q]["refused"])
        block["boundary_counts_relevant_undelivered"] = dict(Counter(
            b for q in qset for b in per[p][q].get("boundaries", {}).values()))
        block["component_complete_rate_complementary"] = (
            sum(1 for q in complementary if per[p][q].get("component_complete_deliv")) / len(complementary)
            if complementary else None)
        block["component_cov_deliv_complementary"] = (
            sum(per[p][q].get("component_cov_deliv", 0) for q in complementary) / len(complementary) if complementary else None)
        descriptive[p] = block

    out = {
        "schema": "genesis.gate4_v02.scores/v1",
        "protocol": "R2.3",
        "scoring_script_sha256": sha_file(Path(__file__).resolve()),
        "raw_run_sha256": sha_file(RAW),
        "bootstrap": {"resamples": BOOT, "seed": SEED, "unit": "question"},
        "question_counts": {
            "all": len(all_q), "complementary": len(complementary), "ambiguous": len(ambiguous),
            "answerable_low_overlap": len(low_ans), "refused_questions": sorted(refused),
        },
        "primary_metric": "deliv_recall_strong",
        "descriptive": descriptive,
        "contrasts": results["contrasts"],
        "contrasts_excluding_refused_questions": results["contrasts_excluding_refused"],
        "per_question": {p: per[p] for p in profiles},
        "profiles_identity_mismatches": {p: raw["profiles"][p]["identity_mismatches"] for p in profiles},
        "latency": {p: raw["profiles"][p]["latency"] for p in profiles},
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    print(json.dumps({"scores_sha256": sha_file(OUT), "contrasts": {k: v["deliv_recall_strong"] for k, v in results["contrasts"].items()}}, indent=1))
    for p in profiles:
        d = descriptive[p]
        print(f"{p:28s} rec_strong(all-defined) comp={d['complementary']['deliv_recall_strong']} "
              f"amb={d['ambiguous']['deliv_recall_strong']} ans={d['answerable']['deliv_recall_strong']} "
              f"dir={d['directional']['deliv_recall_strong']} id={d['identifier_cross_notation']['deliv_recall_strong']} "
              f"refused={len(d['refusals'])}")


if __name__ == "__main__":
    main()
