"""G0 admission-loss analysis over the exposed Gate 4 V02 population (protocol R2.3, discovery only).

Reads the frozen R23 raw run (qrels and identity reference), the frozen question and corpus files, and
the G0 admission ledger written by gen-engine's `gate4_v02_admission_diag` bin. For every document with
relevance grade >= 1 that the question touched, it assigns the first stage that dropped it before
delivery, separately for strong (grade >= 2) and contextual (grade 1) documents. The Tier-2 gates are
recomputed from ledger facts and checked against the engine's own counters and pool order.

Writes only new files under results/ (an existing file is never overwritten):
  results/G0_ADMISSION_LOSS_TABLE_R23.json
  results/G0_ADMISSION_LOSS_TABLE_R23.md
  results/G0_ADMISSION_CHECKS_R23.json

Run from the gate4-v02 folder:  python -I G0_ADMISSION_ANALYSIS_R23.py
"""

import json
import struct
import sys
from collections import Counter, defaultdict
from fractions import Fraction
from pathlib import Path

HERE = Path(__file__).resolve().parent
RES = HERE / "results"
RAW_PATH = RES / "GATE4_V02_RUN_R23_RAW.json"
LEDGER_PATH = RES / "G0_ADMISSION_LEDGER_R23.json"
QUESTIONS_PATH = HERE / "judgments_v02" / "FINAL_CLASSIFICATION_R23.json"
SCORES_PATH = RES / "GATE4_V02_SCORES_R23.json"
CORPUS_PATH = HERE / "selection_v02" / "G4V2_CORPUS_V01.json"

OUT_JSON = RES / "G0_ADMISSION_LOSS_TABLE_R23.json"
OUT_MD = RES / "G0_ADMISSION_LOSS_TABLE_R23.md"
OUT_CHECKS = RES / "G0_ADMISSION_CHECKS_R23.json"

PROFILES = ["GEN", "GEN-ACQ v02"]
STRONG = 2
CONTEXTUAL = 1

STAGE_ORDER = [
    "S0_posting_visibility",
    "S1_coverage_floor",
    "S1a_floor_backfill_not_triggered",
    "S1z_zero_coverage",
    "S1b_backfill_df_gate",
    "S1c_backfill_quality_gate",
    "S1d_backfill_slot_cap",
    "admitted_tier1",
    "admitted_tier2",
    "S2_menu_not_selected",
    "S3_packing_budget",
    "delivered",
    "ERROR_tier1_not_pooled",
]


def f32(x):
    """Round a Python float to IEEE-754 single precision, as the Rust engine stores it."""
    return struct.unpack("f", struct.pack("f", float(x)))[0]


def load(path):
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def write_new(path, text):
    if path.exists():
        raise SystemExit(f"refusing to overwrite existing file: {path}")
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def analyse_profile(label, prof, raw, doc_ids, grade, stratum, doc_bytes, gen_rows, checks, failures):
    cfg = prof["engine_config"]
    n_docs = prof["engine_config"]["document_count"]
    floor = f32(cfg["coverage_floor"])
    is_acq = cfg["tier2_theta_df"] is not None
    theta = Fraction(f32(cfg["tier2_theta_df"])) if is_acq else None
    mvc = f32(cfg["tier2_min_visible_coverage"]) if is_acq and cfg["tier2_min_visible_coverage"] is not None else None
    menu_depth = 24
    limit = 150
    if is_acq:
        k_target = min(limit, max(menu_depth, cfg["tier2_k_target_min"]))
        bound = min(cfg["tier2_slot_cap"], k_target)
    else:
        bound = None

    stage_total = Counter()
    stage_map = {}
    eligible_all_by_query = {}
    eligible_feat_by_query = {}
    stage_by_stratum = defaultdict(Counter)
    grade1_stage = Counter()
    decomp = Counter()
    sums = Counter()
    pool_prec = Counter()
    bytes_sum = 0
    refused, ordering_bad, counter_bad, tier_bad, ledger_bad = [], [], [], [], []
    detail = []
    n_queries = 0

    for q in prof["per_query"]:
        qid = q["query_id"]
        if q.get("refusal"):
            refused.append({"query_id": qid, "refusal": q["refusal"]})
            continue
        n_queries += 1
        rows = {r[0]: r for r in q["ledger"]}
        touched = set(q["touched"])
        if set(rows) != touched:
            ledger_bad.append(qid)
        cand = {x[0]: x[1] for x in q["candidate_tiers"]}
        for ext, t in cand.items():
            if rows[ext][6] != t:
                tier_bad.append(qid)
                break
        menu = set(q["menu"])
        delivered = set(q["delivered"])
        ctr = q["acq_counters"]

        k1 = sum(1 for r in rows.values() if f32(r[1]) >= floor)
        triggered = is_acq and k1 < bound
        if is_acq:
            # Backfill-eligible set: below-floor, df gate and quality gate passed. Computed whether or
            # not the trigger fires, so the slot-budget curve below can use the same set.
            df_fail_n = quality_fail_n = 0
            eligible = []
            feat = {}
            for ext, r in rows.items():
                cov = f32(r[1])
                if not (cov > 0.0 and cov < floor):
                    continue
                if r[4] is None or Fraction(r[4], n_docs) > theta:
                    df_fail_n += 1
                    continue
                if mvc is not None and f32(r[3]) < mvc:
                    quality_fail_n += 1
                    continue
                eligible.append((-f32(r[7]), ext))
                feat[ext] = (f32(r[3]), r[4], r[5])
            eligible.sort()
            slots = bound - k1 if triggered else 0
            expected_t2 = {ext for _, ext in eligible[:slots]}
            eligible_all_by_query[qid] = (k1, [(ext, grade[qid].get(doc_ids[ext], 0)) for _, ext in eligible])
            eligible_feat_by_query[qid] = {ext: (i + 1,) + feat[ext] for i, (_, ext) in enumerate(eligible)}
            engine_t2 = {x for x, t in cand.items() if t == 1}
            if engine_t2 != expected_t2:
                ordering_bad.append(qid)
            if triggered:
                engine_df, engine_q = ctr["backfill_df_suppressed"], ctr["backfill_quality_suppressed"]
            else:
                # Gates are not evaluated when the trigger does not fire; engine counters stay zero.
                engine_df = engine_q = 0
                df_fail_n = quality_fail_n = 0
            if (
                ctr["tier1_admitted"] != min(k1, limit)
                or ctr["tier2_backfilled"] != len(engine_t2)
                or engine_df != df_fail_n
                or engine_q != quality_fail_n
            ):
                counter_bad.append(qid)
            sums["backfill_triggered_queries"] += int(triggered)
            sums["tier1_pool"] += k1
            sums["tier2_pool"] += len(engine_t2)
            sums["eligible_backfill_docs"] += len(eligible) if triggered else 0
            sums["slot_capped_docs"] += (len(eligible) - len(engine_t2)) if triggered else 0
        else:
            sums["tier1_pool"] += len(cand)

        sums["touched"] += len(touched)
        sums["pool"] += len(cand)
        sums["menu"] += len(menu)
        sums["delivered"] += len(delivered)
        bytes_sum += sum(doc_bytes[doc_ids[d]] for d in delivered)

        for ext, t in cand.items():
            g = grade[qid].get(doc_ids[ext], 0)
            bucket = "strong" if g >= STRONG else ("contextual" if g == CONTEXTUAL else "non_relevant")
            pool_prec[f"tier{t}|{bucket}"] += 1

        for doc, g in grade[qid].items():
            if g < CONTEXTUAL:
                continue
            ext = doc_ids.index(doc)
            row = rows.get(ext)
            if row is None:
                stage = "S0_posting_visibility"
            elif ext in cand:
                stage = "admitted_tier1" if cand[ext] == 0 else "admitted_tier2"
            else:
                cov = f32(row[1])
                if cov >= floor:
                    stage = "ERROR_tier1_not_pooled"
                elif not is_acq:
                    stage = "S1_coverage_floor"
                elif cov <= 0.0:
                    stage = "S1z_zero_coverage"
                elif not triggered:
                    stage = "S1a_floor_backfill_not_triggered"
                elif row[4] is None or Fraction(row[4], n_docs) > theta:
                    stage = "S1b_backfill_df_gate"
                elif mvc is not None and f32(row[3]) < mvc:
                    stage = "S1c_backfill_quality_gate"
                else:
                    stage = "S1d_backfill_slot_cap"
            if stage.startswith("admitted"):
                if ext not in menu:
                    stage = "S2_menu_not_selected"
                elif ext not in delivered:
                    stage = "S3_packing_budget"
                else:
                    stage = "delivered"

            if g >= STRONG:
                stage_map[(qid, doc)] = stage
                stage_total[stage] += 1
                stage_by_stratum[stratum[qid]][stage] += 1
                if label == "GEN-ACQ v02":
                    if row is None:
                        key = "not_touched"
                    else:
                        V = f32(row[1])
                        U = f32(row[2])
                        gen_row = gen_rows.get(qid, {}).get(ext)
                        G = f32(gen_row[1]) if gen_row is not None else None
                        if V >= floor:
                            key = "v02_tier1_under_visible_weights"
                        elif U >= floor:
                            key = "weighting_demoted_from_tier1"
                        elif G is not None and G >= floor:
                            key = "transport_demoted_from_tier1"
                        else:
                            key = "below_floor_under_every_weighting"
                    decomp[key] += 1
                if stage != "delivered":
                    entry = {"query_id": qid, "doc_id": doc, "stage": stage,
                             "cov_admit": round(f32(row[1]), 6) if row is not None else None}
                    if label == "GEN-ACQ v02" and row is not None:
                        entry.update({"cov_uniform": round(f32(row[2]), 6),
                                      "min_winner_df": row[4],
                                      "gen_cov_admit": round(f32(gen_rows[qid][ext][1]), 6)
                                      if ext in gen_rows.get(qid, {}) else None})
                    detail.append(entry)
            else:
                grade1_stage[stage] += 1

    total = sum(stage_total.values())
    checks[f"{label}: Tier-2 pool order equals recomputed ranking"] = not ordering_bad
    checks[f"{label}: gate counters equal engine AcqCounters"] = not counter_bad
    checks[f"{label}: ledger tier equals pool tier"] = not tier_bad
    checks[f"{label}: ledger covers exactly the touched set"] = not ledger_bad
    checks[f"{label}: no touched-and-admissible document left unpooled"] = stage_total["ERROR_tier1_not_pooled"] == 0
    for k, v in list(checks.items()):
        if k.startswith(f"{label}:") and v is False:
            failures.append(k)

    return {
        "queries_scored": n_queries,
        "refused": refused,
        "strong_docs_total": total,
        "strong_stage_counts": {s: stage_total.get(s, 0) for s in STAGE_ORDER if stage_total.get(s, 0)},
        "strong_stage_share": {s: round(stage_total[s] / total, 4) for s in STAGE_ORDER if stage_total.get(s, 0)} if total else {},
        "strong_stage_by_stratum": {st: {s: c[s] for s in STAGE_ORDER if c.get(s, 0)} for st, c in sorted(stage_by_stratum.items())},
        "contextual_stage_counts": {s: grade1_stage[s] for s in STAGE_ORDER if grade1_stage.get(s, 0)},
        "per_query_means": {k: round(v / n_queries, 3) for k, v in sorted(sums.items())},
        "mean_delivered_bytes_per_query": round(bytes_sum / n_queries, 1),
        "pool_by_tier_and_grade_bucket": dict(sorted(pool_prec.items())),
        "v02_tier1_demotion_decomposition_strong": dict(sorted(decomp.items())) if decomp else None,
        "tier2_bound": bound,
        "non_delivered_strong_docs": detail,
        "_stage_map": stage_map,
        "_eligible_all": eligible_all_by_query,
        "_eligible_feat": eligible_feat_by_query,
    }


def transitions(gen_map, v2_map):
    """GEN -> GEN-ACQ v02 change in the first losing stage, per strong pair."""
    counts = Counter()
    pairs = defaultdict(list)
    for key in sorted(set(gen_map) | set(v2_map)):
        g = gen_map.get(key)
        v = v2_map.get(key)
        g_lost = g != "delivered"
        v_lost = v != "delivered"
        cls = ("both_lost" if g_lost and v_lost else
               "gen_lost_v02_delivered" if g_lost else
               "v02_lost_gen_delivered" if v_lost else
               "both_delivered")
        counts[cls] += 1
        if cls != "both_delivered":
            pairs[cls].append({"query_id": key[0], "doc_id": key[1], "gen_stage": g, "v02_stage": v})
    return dict(counts), dict(pairs)


def _median(xs):
    xs = sorted(xs)
    n = len(xs)
    if n == 0:
        return None
    return xs[n // 2] if n % 2 else (xs[n // 2 - 1] + xs[n // 2]) / 2


def feature_summary(eligible_all, feat):
    """Where strong, contextual and non-relevant backfill-eligible documents sit in the Tier-2 order.
    Exploratory: the strong group has eight pairs, so these medians are descriptive only."""
    groups = defaultdict(list)
    for qid, (k1, el) in eligible_all.items():
        for ext, g in el:
            rank, cov_v, mindf, matched = feat[qid][ext]
            key = "strong" if g >= STRONG else ("contextual" if g == CONTEXTUAL else "non_relevant")
            groups[key].append((rank, cov_v, mindf, matched, k1))
    out = {}
    for key in ("strong", "contextual", "non_relevant"):
        lst = groups.get(key, [])
        if not lst:
            continue
        out[key] = {
            "pairs": len(lst),
            "median_rank_in_tier2_order": _median([x[0] for x in lst]),
            "share_rank_within_10": round(sum(1 for x in lst if x[0] <= 10) / len(lst), 4),
            "median_cov_visible": round(_median([x[1] for x in lst]), 4),
            "median_min_winner_df": _median([x[2] for x in lst]),
            "median_matched_groups": _median([x[3] for x in lst]),
            "median_tier1_count_k1": _median([x[4] for x in lst]),
        }
    return out


def rarity_order_row(eligible_all, feat, cap=10):
    """POST HOC descriptive row, not an evaluation: the same eligible set and cap, ordered by the
    smallest winner df first (ties by the current Tier-2 order). Chosen after inspecting R23, so it
    can only motivate a pre-registered test on fresh material."""
    strong = ctx = non = 0
    for qid, (k1, el) in eligible_all.items():
        ranked = sorted(el, key=lambda t: (feat[qid][t[0]][2], feat[qid][t[0]][0]))
        for ext, g in ranked[: max(0, cap - k1)]:
            if g >= STRONG:
                strong += 1
            elif g == CONTEXTUAL:
                ctx += 1
            else:
                non += 1
    return {"caveat": "POST HOC, exploratory. Same eligible set and total pool cap as the engine; only the "
                      "order differs. Not a candidate evaluation; must be pre-registered and tested on fresh material.",
            "total_pool_cap": cap, "strong_admitted": strong, "contextual_admitted": ctx,
            "non_relevant_admitted": non}


def slot_curve(eligible_all, mean_engine_pool=None, caps=(10, 12, 16, 20, 24, 32, 10**9)):
    """Descriptive admission curve over the backfill-eligible set: how many strong and non-relevant
    eligible documents a given total pool size would admit. Mechanism measurement on the exposed
    population. Not a proposed parameter and not an evaluation; any cap must be frozen and tested on
    fresh material."""
    total_strong = sum(1 for k1, el in eligible_all.values() for _, g in el if g >= STRONG)
    total_ctx = sum(1 for k1, el in eligible_all.values() for _, g in el if g == CONTEXTUAL)
    total_non = sum(1 for k1, el in eligible_all.values() for _, g in el if g < CONTEXTUAL)
    out = []
    for c in caps:
        strong = ctx = non = 0
        pool_sum = 0
        for k1, el in eligible_all.values():
            slots = max(0, c - k1)
            top = el[:slots]
            pool_sum += k1 + len(top)
            for _, g in top:
                if g >= STRONG:
                    strong += 1
                elif g == CONTEXTUAL:
                    ctx += 1
                else:
                    non += 1
        out.append({
            "total_pool_cap": "unbounded" if c >= 10**9 else c,
            "strong_eligible_admitted": strong,
            "strong_eligible_available": total_strong,
            "contextual_eligible_admitted": ctx,
            "non_relevant_eligible_admitted": non,
            "mean_pool_per_query": round(pool_sum / len(eligible_all), 3),
        })
    return {"caveat": "Descriptive mechanism curve on the exposed R23 population. Not a proposed parameter, "
                      "not an evaluation. Totals: strong {}, contextual {}, non-relevant {} backfill-eligible pairs."
                      .format(total_strong, total_ctx, total_non),
            "rows": out, "engine_mean_pool_for_reference": mean_engine_pool}


def markdown(payload):
    out = []
    out.append("# G0 admission-loss table, exposed Gate 4 V02 population (R23)\n")
    out.append("Discovery only. Descriptive counts over the 59 questions that the engine profiles answered "
               "(Q43 refused by all engine profiles and excluded here). Strong = grade >= 2 (101 pairs). "
               "Stage = first stage that drops the document before delivery. Not scoring, not qualification.\n")
    gen = payload["profiles"]["GEN"]
    v2 = payload["profiles"]["GEN-ACQ v02"]
    out.append("## 1. Strong-relevance documents by first losing stage\n")
    out.append("| Stage | GEN (frozen) | GEN-ACQ v02 |")
    out.append("|---|---:|---:|")
    stages = []
    for s in STAGE_ORDER:
        if gen["strong_stage_counts"].get(s, 0) or v2["strong_stage_counts"].get(s, 0):
            stages.append(s)
    for s in stages:
        out.append(f"| `{s}` | {gen['strong_stage_counts'].get(s, 0)} | {v2['strong_stage_counts'].get(s, 0)} |")
    out.append(f"| total strong pairs | {gen['strong_docs_total']} | {v2['strong_docs_total']} |\n")
    out.append("## 2. Per-query means (59 answered questions)\n")
    out.append("| Quantity | GEN | GEN-ACQ v02 |")
    out.append("|---|---:|---:|")
    keys = ["touched", "tier1_pool", "tier2_pool", "pool", "menu", "delivered"]
    for k in keys:
        out.append(f"| {k} | {gen['per_query_means'].get(k, '-')} | {v2['per_query_means'].get(k, '-')} |")
    out.append(f"| mean delivered bytes (title+text, UTF-8) | {gen['mean_delivered_bytes_per_query']} | "
               f"{v2['mean_delivered_bytes_per_query']} |")
    out.append("| eligible Tier-2 documents (df and quality passed) | - | "
               f"{v2['per_query_means'].get('eligible_backfill_docs', '-')} |")
    out.append("| slot-capped Tier-2 documents | - | "
               f"{v2['per_query_means'].get('slot_capped_docs', '-')} |\n")
    out.append("## 3. Strong-relevance documents by stratum (GEN-ACQ v02)\n")
    out.append("| Stratum | Stage | Count |")
    out.append("|---|---|---:|")
    for st, cs in v2["strong_stage_by_stratum"].items():
        for s, c in cs.items():
            if s not in ("delivered",):
                out.append(f"| {st} | `{s}` | {c} |")
    out.append("")
    out.append("## 4. GEN-ACQ v02 Tier-1 demotion decomposition (strong pairs)\n")
    out.append("| Class | Count |")
    out.append("|---|---:|")
    for k, v in (v2["v02_tier1_demotion_decomposition_strong"] or {}).items():
        out.append(f"| `{k}` | {v} |")
    out.append("")
    out.append("## 5. Tier-2 bound\n")
    out.append(f"Tier-2 bound for GEN-ACQ v02 = {v2['tier2_bound']} documents per query (slot cap 10 against K_target 24).\n")
    out.append("## 6. GEN to GEN-ACQ v02, change in first losing stage (strong pairs)\n")
    tr = payload["gen_to_v02_strong_transitions"]["counts"]
    out.append("| Class | Count |")
    out.append("|---|---:|")
    for k in ("both_delivered", "both_lost", "gen_lost_v02_delivered", "v02_lost_gen_delivered"):
        out.append(f"| `{k}` | {tr.get(k, 0)} |")
    out.append("")
    out.append("## 7. Descriptive slot-budget curve over the backfill-eligible set (GEN-ACQ v02)\n")
    out.append(payload["v02_backfill_slot_curve_descriptive"]["caveat"] + "\n")
    out.append("| Total pool cap | Strong admitted / available | Contextual admitted | Non-relevant admitted | Mean pool per query |")
    out.append("|---:|---:|---:|---:|---:|")
    for r in payload["v02_backfill_slot_curve_descriptive"]["rows"]:
        out.append(f"| {r['total_pool_cap']} | {r['strong_eligible_admitted']} / {r['strong_eligible_available']} | "
                   f"{r['contextual_eligible_admitted']} | {r['non_relevant_eligible_admitted']} | {r['mean_pool_per_query']} |")
    out.append("")
    out.append("## 8. Checks\n")
    for k, v in payload["checks"].items():
        out.append(f"- {k}: {'PASS' if v else 'FAIL'}")
    out.append("")
    return "\n".join(out) + "\n"


def main():
    raw = load(RAW_PATH)
    ledger = load(LEDGER_PATH)
    qdoc = load(QUESTIONS_PATH)
    corpus = load(CORPUS_PATH)

    doc_ids = raw["doc_index_to_doc_id"]
    doc_bytes = {d["doc_id"]: len((d["title"] + d["text"]).encode("utf-8")) for d in corpus["docs"]}
    # Final strata after the R23 reclassification pass (authored strata are superseded).
    stratum = {q["query_id"]: q["final_stratum"] for q in qdoc["questions"]}
    scores = load(SCORES_PATH)
    grade = defaultdict(dict)
    for qid, doc, g in raw["qrels_grades"]:
        grade[qid][doc] = g
    gen_rows = {}
    for q in ledger["profiles"]["GEN"]["per_query"]:
        gen_rows[q["query_id"]] = {r[0]: r for r in (q["ledger"] or [])}

    checks = {}
    failures = []
    profiles = {}
    for label in PROFILES:
        profiles[label] = analyse_profile(label, ledger["profiles"][label], raw, doc_ids, grade,
                                          stratum, doc_bytes, gen_rows, checks, failures)
        # Cross-check against the frozen scorer's per-question counts (same pairs, same deliveries).
        pq = scores["per_question"][label]
        strong_ok = all(
            pq[qid]["strong_total"] == sum(1 for g in grade[qid].values() if g >= STRONG)
            for qid in pq if not pq[qid]["refused"]
        )
        deliv_ok = True
        for q in ledger["profiles"][label]["per_query"]:
            if q.get("refusal"):
                continue
            n_del = sum(1 for d in q["delivered"] if grade[q["query_id"]].get(doc_ids[d], 0) >= STRONG)
            if n_del != pq[q["query_id"]]["deliv_strong"]:
                deliv_ok = False
        checks[f"{label}: strong pair counts equal frozen scorer per question"] = strong_ok
        checks[f"{label}: delivered strong counts equal frozen scorer per question"] = deliv_ok
        for k in ("strong pair counts equal frozen scorer per question", "delivered strong counts equal frozen scorer per question"):
            if not checks[f"{label}: {k}"]:
                failures.append(f"{label}: {k}")

    # Identity of the ledger run with the frozen R23 raw run, read from the ledger file's own check.
    ident = ledger["identity_check"]
    for label in PROFILES:
        checks[f"{label}: identity with frozen R23 raw run, both passes"] = (
            ident[label]["mismatches_without_ledger"] == 0 and ident[label]["mismatches_with_ledger"] == 0
        )
        if not checks[f"{label}: identity with frozen R23 raw run, both passes"]:
            failures.append(f"{label}: identity")

    stage_maps = {label: profiles[label].pop("_stage_map") for label in PROFILES}
    eligible = {label: profiles[label].pop("_eligible_all") for label in PROFILES}
    eligible_feat = {label: profiles[label].pop("_eligible_feat") for label in PROFILES}
    features = feature_summary(eligible["GEN-ACQ v02"], eligible_feat["GEN-ACQ v02"])
    rarity_row = rarity_order_row(eligible["GEN-ACQ v02"], eligible_feat["GEN-ACQ v02"], cap=10)
    trans_counts, trans_pairs = transitions(stage_maps["GEN"], stage_maps["GEN-ACQ v02"])
    curve = slot_curve(eligible["GEN-ACQ v02"], profiles["GEN-ACQ v02"]["per_query_means"]["pool"])
    cap10 = next(r for r in curve["rows"] if r["total_pool_cap"] == 10)
    checks["GEN-ACQ v02: descriptive curve at cap 10 reproduces engine pool size and Tier-2 strong count"] = (
        abs(cap10["mean_pool_per_query"] - profiles["GEN-ACQ v02"]["per_query_means"]["pool"]) < 1e-3
        and cap10["strong_eligible_admitted"] == profiles["GEN-ACQ v02"]["pool_by_tier_and_grade_bucket"]["tier1|strong"]
    )
    if not checks["GEN-ACQ v02: descriptive curve at cap 10 reproduces engine pool size and Tier-2 strong count"]:
        failures.append("curve at cap 10")

    payload = {
        "schema": "genesis.gate4_v02.admission_loss_table/v1",
        "protocol": "R2.3",
        "status": ("DISCOVERY ONLY. Descriptive counts on the exposed R23 population. Not scoring, "
                   "not qualification, not promotion. No threshold or rule was tuned on these counts."),
        "population": {"questions_total": len(qdoc["questions"]),
                       "answered_by_engine_profiles": len(qdoc["questions"]) - 1,
                       "refused_by_engine_profiles": ["Q43 (MAX_QUERY_GROUPS = 32)"],
                       "strong_grade": ">=2", "contextual_grade": 1},
        "profiles": profiles,
        "gen_to_v02_strong_transitions": {"counts": trans_counts, "pairs": trans_pairs},
        "v02_backfill_slot_curve_descriptive": curve,
        "v02_backfill_eligible_feature_summary_exploratory": features,
        "v02_post_hoc_rarity_order_row_descriptive": rarity_row,
        "checks": checks,
        "all_checks_passed": not failures,
        "failures": failures,
    }

    write_new(OUT_JSON, json.dumps(payload, indent=2, ensure_ascii=False) + "\n")
    write_new(OUT_CHECKS, json.dumps({"checks": checks, "all_checks_passed": not failures,
                                      "failures": failures}, indent=2, ensure_ascii=False) + "\n")
    write_new(OUT_MD, markdown(payload))
    for label in PROFILES:
        p = profiles[label]
        print(label, "strong total", p["strong_docs_total"], p["strong_stage_counts"])
    print("checks:", "PASS" if not failures else f"FAIL {failures}")
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
