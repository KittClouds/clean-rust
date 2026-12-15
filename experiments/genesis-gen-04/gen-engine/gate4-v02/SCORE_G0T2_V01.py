"""G0 Tier-2 investigation: frozen scoring script (v01). Stdlib only. Fail-closed.

Implements protocol v02 sections 7 to 11: delivered strong recall, top-10 comparison with occupied
slots and precision, delivered evidence completeness, delivered grade-0 counts, nDCG@10, the two
pre-declared contrasts K1 = A - B and K2 = C - B, paired bootstrap over questions, the engineering
tolerances, and the disposition rule. It writes one new results file and never overwrites.

Inputs:
  --questions  frozen question set (G0T2_QUESTION_SET_FROZEN_V01.json)
  --qrels      frozen judgments: {"pairs": [{"query_id","doc_id","grade"(0-3 or "unresolved")}]}
  --runs       raw run: {"doc_index_to_doc_id": [...], "arms": {"A": {"per_query": [...]}, "B": ..., "C": ...}}
               per_query entries: {"query_id", "menu": [ext ids], "delivered": [ext ids],
               "refusal": null or reason}. External ids are indices into doc_index_to_doc_id.
  --out        new results file

Refused questions are scored as zero delivery, as in R2.3, and a sensitivity run excludes them.
"""
import argparse
import hashlib
import json
import random
import sys
from pathlib import Path

BOOT_RESAMPLES = 10000
BOOT_SEED = 20261130
RECALL_TOLERANCE = 0.02      # protocol section 9, retained
GRADE0_TOLERANCE_C = 1.0     # provisional: at most one extra delivered grade-0 document per query
TOP_K_MENU = 10
DELIVERED_BUDGET_ITEMS = 24


def sha_file(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def gain(g):
    return (2 ** g) - 1


def ndcg10(ranked_docs, grades):
    dcg = 0.0
    for i, d in enumerate(ranked_docs[:TOP_K_MENU]):
        g = grades.get(d)
        g = g if isinstance(g, int) else 0  # unresolved and unjudged count as zero gain
        dcg += gain(g) / _log2(i + 2)
    ideal = sorted((g for g in grades.values() if isinstance(g, int)), reverse=True)[:TOP_K_MENU]
    idcg = sum(gain(g) / _log2(i + 2) for i, g in enumerate(ideal))
    return dcg / idcg if idcg > 0 else None


def _log2(x):
    import math
    return math.log2(x)


def per_question_metrics(q, arm_entry, grades, doc_ids):
    """Metrics for one arm on one question. grades: doc_id -> int (resolved only)."""
    qid = q["query_id"]
    ref = arm_entry.get("refusal")
    menu = [] if ref else [doc_ids[i] for i in arm_entry["menu"]]
    delivered = [] if ref else [doc_ids[i] for i in arm_entry["delivered"]]
    strong_total = sum(1 for g in grades.values() if isinstance(g, int) and g >= 2)
    strong_deliv = sum(1 for d in set(delivered) if isinstance(grades.get(d), int) and grades[d] >= 2)
    recall = (strong_deliv / strong_total) if strong_total else None

    top = menu[:TOP_K_MENU]
    occupied = len(top)
    top_nonrel = sum(1 for d in top if grades.get(d) == 0)
    top_relevant = sum(1 for d in top if isinstance(grades.get(d), int) and grades[d] >= 1)
    top_strong = sum(1 for d in top if isinstance(grades.get(d), int) and grades[d] >= 2)
    top_unresolved = sum(1 for d in top if grades.get(d) == "unresolved")
    precision10 = (top_relevant / occupied) if occupied else 0.0

    deliv_set = set(delivered)
    deliv_nonrel = sum(1 for d in deliv_set if grades.get(d) == 0)
    deliv_ctx = sum(1 for d in deliv_set if grades.get(d) == 1)

    if q["observability"] == "multi_component":
        comps = q.get("required_components") or []
        covered = 0
        for c in comps:
            wit = [w for w in c["witnesses"]]
            if c["joint"]:
                ok = bool(wit) and all(w in deliv_set for w in wit)
            else:
                ok = any(w in deliv_set for w in wit)
            covered += int(ok)
        completeness = covered / len(comps) if comps else None
    else:
        completeness = recall

    return {
        "query_id": qid,
        "observability": q["observability"],
        "refused": bool(ref),
        "strong_total": strong_total,
        "recall_strong": recall,
        "occupied_top10": occupied,
        "top10_nonrelevant": top_nonrel,
        "top10_relevant_ge1": top_relevant,
        "top10_strong": top_strong,
        "top10_unresolved": top_unresolved,
        "precision10": precision10,
        "evidence_completeness": completeness,
        "delivered_items": len(delivered),
        "delivered_nonrelevant": deliv_nonrel,
        "delivered_contextual": deliv_ctx,
        "ndcg10": ndcg10(menu, grades),
    }


def paired_bootstrap(diffs, rng, n):
    """Mean of per-question differences, resampled over questions. diffs: list of floats."""
    m = len(diffs)
    if m == 0:
        return None
    base = sum(diffs) / m
    means = []
    for _ in range(n):
        s = 0.0
        for _ in range(m):
            s += diffs[rng.randrange(m)]
        means.append(s / m)
    means.sort()
    lo = means[int(0.025 * n)]
    hi = means[min(n - 1, int(0.975 * n))]
    up95 = means[min(n - 1, int(0.95 * n))]
    lo95 = means[int(0.05 * n)]
    return {"n": m, "mean": base, "ci95": [lo, hi], "one_sided_95_lower": lo95, "one_sided_95_upper": up95}


def contrast(name, rows_x, rows_y, field, rng):
    """Paired per-question difference x - y on field, skipping questions where either is undefined."""
    pairs = []
    for rx, ry in zip(rows_x, rows_y):
        vx, vy = rx[field], ry[field]
        if vx is None or vy is None:
            continue
        pairs.append(float(vx) - float(vy))
    return paired_bootstrap(pairs, rng, BOOT_RESAMPLES)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--questions", required=True)
    ap.add_argument("--qrels", required=True)
    ap.add_argument("--runs", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    out = Path(a.out)
    if out.exists():
        sys.exit("FAIL: output exists (append-only).")

    qset = json.loads(Path(a.questions).read_text(encoding="utf-8"))
    questions = qset["questions"]
    qr = json.loads(Path(a.qrels).read_text(encoding="utf-8"))
    runs = json.loads(Path(a.runs).read_text(encoding="utf-8"))
    doc_ids = runs["doc_index_to_doc_id"]

    grades_by_q = {}
    for p in qr["pairs"]:
        grades_by_q.setdefault(p["query_id"], {})[p["doc_id"]] = p["grade"]

    arms = {k: {e["query_id"]: e for e in v["per_query"]} for k, v in runs["arms"].items()}
    for need in ("A", "B", "C"):
        if need not in arms:
            sys.exit(f"FAIL: arm {need} missing from the run file.")

    rows = {arm: [] for arm in ("A", "B", "C")}
    for q in questions:
        for arm in ("A", "B", "C"):
            entry = arms[arm].get(q["query_id"])
            if entry is None:
                sys.exit(f"FAIL: arm {arm} has no entry for {q['query_id']}.")
            rows[arm].append(per_question_metrics(q, entry, grades_by_q.get(q["query_id"], {}), doc_ids))

    rng = random.Random(BOOT_SEED)
    fields = ["recall_strong", "top10_nonrelevant", "evidence_completeness", "delivered_nonrelevant", "ndcg10"]
    contrasts = {}
    for label, (x, y) in {"K1_A_minus_B": ("A", "B"), "K2_C_minus_B": ("C", "B")}.items():
        contrasts[label] = {f: contrast(f"{label}:{f}", rows[x], rows[y], f, rng) for f in fields}

    # Dispositions (protocol section 11). Recall non-inferiority for A requires the one-sided 95 %
    # bound on the loss (B - A) to be below the tolerance. Loss = -(A - B).
    a_loss = contrasts["K1_A_minus_B"]["recall_strong"]
    recall_loss_upper = None
    if a_loss is not None:
        recall_loss_upper = -a_loss["one_sided_95_lower"]  # upper bound of (B - A) = -lower bound of (A - B)
    noninf_A = recall_loss_upper is not None and recall_loss_upper < RECALL_TOLERANCE
    top10_A = contrasts["K1_A_minus_B"]["top10_nonrelevant"]
    a_top10_reduction_ci_favourable = top10_A is not None and top10_A["ci95"][1] < 0
    c_recall = contrasts["K2_C_minus_B"]["recall_strong"]
    c_recall_gain_ci_excludes_zero = c_recall is not None and c_recall["ci95"][0] > 0
    c_grade0 = contrasts["K2_C_minus_B"]["delivered_nonrelevant"]
    c_grade0_ok = c_grade0 is not None and c_grade0["mean"] <= GRADE0_TOLERANCE_C
    top10_C = contrasts["K2_C_minus_B"]["top10_nonrelevant"]
    c_top10_not_increased = top10_C is not None and top10_C["mean"] <= 0

    prefer_A = a_top10_reduction_ci_favourable and noninf_A
    prefer_C = c_recall_gain_ci_excludes_zero and c_grade0_ok and c_top10_not_increased
    if prefer_A and not prefer_C:
        disposition = "prefer A (Tier-1 only) for further development; exploratory"
    elif prefer_C and not prefer_A:
        disposition = "prefer C (cap 24) for further development; exploratory"
    elif prefer_A and prefer_C:
        disposition = "unresolved (A and C both meet their criteria; exploratory, no ranking claimed)"
    elif a_top10_reduction_ci_favourable and not noninf_A:
        disposition = "unresolved (A's top-10 advantage holds but recall non-inferiority is not established)"
    else:
        disposition = "preserve B (neither A nor C meets its criteria; B not claimed superior)"

    summary = {
        "schema": "genesis.g0_tier2.scores/v1",
        "scoring_script_sha256": sha_file(Path(__file__).resolve()),
        "questions_sha256": sha_file(a.questions),
        "qrels_sha256": sha_file(a.qrels),
        "runs_sha256": sha_file(a.runs),
        "bootstrap": {"resamples": BOOT_RESAMPLES, "seed": BOOT_SEED, "unit": "question"},
        "tolerances": {"recall_loss_absolute": RECALL_TOLERANCE, "C_extra_grade0_per_query": GRADE0_TOLERANCE_C},
        "contrasts": contrasts,
        "criteria": {
            "A_recall_loss_upper_95": recall_loss_upper,
            "A_noninferior_recall_established": noninf_A,
            "A_top10_reduction_ci_favourable": a_top10_reduction_ci_favourable,
            "C_recall_gain_ci_excludes_zero": c_recall_gain_ci_excludes_zero,
            "C_extra_grade0_within_tolerance": c_grade0_ok,
            "C_top10_not_increased": c_top10_not_increased,
        },
        "disposition": disposition,
        "per_question": {arm: rows[arm] for arm in rows},
        "exploratory": True,
        "annotation": "AI-only independent annotation and adjudication; not human-adjudicated",
    }
    out.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"disposition": disposition, "criteria": summary["criteria"]}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
