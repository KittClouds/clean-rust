#!/usr/bin/env python3
"""NEON-S02-D1 Semantic Inversion Visibility Audit & Targeted Analytical Oracles.

Strictly analytical (oracle information NEVER enters executable inference or routing).
Operates over the exact frozen F01_MultiEnt_B20 543-pair inventory and frozen B3/B5 orderings.
"""
from __future__ import annotations

import json
import math
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
SD = ROOT / "experiments" / "neon-standalone"
INST_DIR = SD / "instrument"
RES_DIR = SD / "results"
SEM_DIST_TAGS = ("role_reversal", "contradiction", "modality_difference", "scope_difference")


def dcg_at_k(ranked: list[int], grades_row: list[int], k: int) -> float:
    return sum(
        ((1 << grades_row[d]) - 1) / math.log2(i + 2.0)
        for i, d in enumerate(ranked[:k])
        if grades_row[d] > 0
    )


def oracle_dcg_at_k(pool: list[int], grades_row: list[int], k: int) -> float:
    gs = sorted((grades_row[d] for d in pool if grades_row[d] > 0), reverse=True)
    return sum(((1 << g) - 1) / math.log2(i + 2.0) for i, g in enumerate(gs[:k]))


def bootstrap_ci95(vals: list[float]) -> list[float]:
    n = len(vals)
    mu = sum(vals) / n
    state = 0x9E3779B97F4A7C15
    mask = (1 << 64) - 1
    bs = []
    for _ in range(2000):
        s = 0.0
        for _ in range(n):
            state = (state + 0x9E3779B97F4A7C15) & mask
            z = state
            z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & mask
            z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & mask
            z ^= z >> 31
            s += vals[z % n]
        bs.append(s / n)
    bs.sort()
    return [round(mu, 4), round(bs[50], 4), round(bs[1949], 4)]


def minimal_dag_repair(base_order: list[int], constraints: list[tuple[int, int]]) -> tuple[list[int], int]:
    """Deterministic minimal topological repair preserving base_order as closely as possible.
    Each constraint (r, d) enforces r precedes d.
    Uses Kahn's algorithm with a priority queue keyed by original base_order index (smallest base rank first).
    Returns (repaired_order, cycle_count). Never silently resolves cycles."""
    if not constraints:
        return list(base_order), 0
    base_pos = {doc: idx for idx, doc in enumerate(base_order)}
    adj: dict[int, set[int]] = {doc: set() for doc in base_order}
    indeg: dict[int, int] = {doc: 0 for doc in base_order}
    for r, d in constraints:
        if r in adj and d in adj and r != d and d not in adj[r]:
            adj[r].add(d)
            indeg[d] += 1

    ready = sorted([doc for doc, deg in indeg.items() if deg == 0], key=lambda x: base_pos[x])
    out = []
    while ready:
        cur = ready.pop(0)
        out.append(cur)
        for nxt in adj[cur]:
            indeg[nxt] -= 1
            if indeg[nxt] == 0:
                ready.append(nxt)
                ready.sort(key=lambda x: base_pos[x])
    cycles = len(base_order) - len(out)
    if cycles > 0:
        return list(base_order), cycles
    return out, 0


def reconstruct_b3_and_b5(frozen_inv: dict, corpus: list[dict], queries: list[dict]) -> tuple[list[list[int]], list[list[int]]]:
    import re
    STOPWORDS = {
        "a", "an", "and", "are", "as", "at", "be", "been", "being", "but", "by", "can", "could",
        "did", "do", "does", "doing", "done", "for", "from", "had", "has", "have", "having", "he",
        "her", "here", "hers", "him", "his", "how", "i", "if", "in", "into", "is", "it", "its",
        "may", "me", "might", "more", "most", "must", "my", "no", "not", "of", "on", "or", "other",
        "our", "out", "over", "same", "shall", "she", "should", "so", "some", "such", "than", "that",
        "the", "their", "them", "then", "there", "these", "they", "this", "those", "through", "to",
        "too", "under", "up", "very", "was", "we", "were", "what", "when", "where", "which", "while",
        "who", "whom", "why", "will", "with", "would", "you", "your",
    }
    tok = lambda s: re.findall(r"[a-z0-9_]+", s.lower())
    doc_title_sets = [set(tok(d["title"])) for d in corpus]
    doc_full_toks = [tok(f"{d['title']} {d['text']}") for d in corpus]
    doc_full_sets = [set(t) for t in doc_full_toks]
    df = Counter()
    for s in doc_full_sets:
        for t in s:
            df[t] += 1
    n_docs = len(corpus)
    idf = {t: math.log((n_docs + 1.0) / (c + 1.0)) + 1.0 for t, c in df.items()}

    def minmax(vals):
        lo, hi = min(vals.values()), max(vals.values())
        return {k: 0.0 if hi - lo <= 1e-12 else (v - lo) / (hi - lo) for k, v in vals.items()}

    def bg_prox(q_ct, d_toks, win=6):
        if len(q_ct) < 2:
            return 0.0
        pm = defaultdict(list)
        for i, t in enumerate(d_toks):
            pm[t].append(i)
        bgs = [(q_ct[i], q_ct[i + 1]) for i in range(len(q_ct) - 1)]
        hits = 0
        for a, b in bgs:
            pa, pb = pm.get(a), pm.get(b)
            if pa and pb and any(abs(ia - ib) <= win for ia in pa for ib in pb):
                hits += 1
        return hits / len(bgs)

    b3_all, b5_all = [], []
    for qi, qrow in enumerate(frozen_inv["queries"]):
        cands = qrow["candidates"]
        pool = [c["doc_idx"] for c in cands]
        cm = {c["doc_idx"]: c for c in cands}

        l0_sub = sorted([d for d in pool if cm[d]["l0_rank"] is not None], key=lambda d: cm[d]["l0_rank"])
        a123_sub = sorted([d for d in pool if cm[d]["a123_admitted"] and cm[d]["a123_rank"] is not None], key=lambda d: cm[d]["a123_rank"])
        ch_sub = sorted(pool, key=lambda d: cm[d]["char_ngram_rank"])
        r_l0 = {d: i + 1 for i, d in enumerate(l0_sub)}
        r_a = {d: i + 1 for i, d in enumerate(a123_sub)}
        r_c = {d: i + 1 for i, d in enumerate(ch_sub)}
        sc3 = {
            d: (1.0 / (60.0 + r_l0[d]) if d in r_l0 else 0.0)
            + (1.0 / (60.0 + r_a[d]) if d in r_a else 0.0)
            + (1.0 / (60.0 + r_c[d]))
            for d in pool
        }
        b3 = sorted(pool, key=lambda d: (-sc3[d], 0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1, d))
        b3_all.append(b3)

        bm_mm = minmax({d: float(cm[d]["bm25f_fullpool_zero_floor_score"]) for d in pool})
        ch_mm = minmax({d: float(cm[d]["char_ngram_cosine"]) for d in pool})
        q_ct = [t for t in tok(queries[qi]["query_text"]) if t not in STOPWORDS]
        q_uniq = list(dict.fromkeys(q_ct))
        q_idf_sum = sum(idf.get(t, math.log(n_docs + 1.0) + 1.0) for t in q_uniq)
        sc5 = {}
        for d in pool:
            ic = sum(idf.get(t, math.log(n_docs + 1.0) + 1.0) for t in q_uniq if t in doc_full_sets[d]) / q_idf_sum if q_idf_sum > 0 else 0.0
            tc = sum(idf.get(t, math.log(n_docs + 1.0) + 1.0) for t in q_uniq if t in doc_title_sets[d]) / q_idf_sum if q_idf_sum > 0 else 0.0
            sc5[d] = 0.30 * bm_mm[d] + 0.30 * ch_mm[d] + 0.15 * ic + 0.10 * bg_prox(q_ct, doc_full_toks[d]) + 0.05 * tc + 0.10 * (1.0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 0.0)
        b5 = sorted(pool, key=lambda d: (-sc5[d], 0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1, d))
        b5_all.append(b5)

    return b3_all, b5_all


def main() -> int:
    corpus = json.loads((INST_DIR / "s01_exhaustive_corpus.json").read_text(encoding="utf-8"))["docs"]
    queries = json.loads((INST_DIR / "s01_exhaustive_queries.json").read_text(encoding="utf-8"))["queries"]
    qrels = json.loads((INST_DIR / "s01_exhaustive_qrels_frozen.json").read_text(encoding="utf-8"))["judgments"]
    frozen_inv = json.loads((RES_DIR / "s02a_f01_frozen_discovery_inventory.json").read_text(encoding="utf-8"))
    s02b = json.loads((RES_DIR / "s02b_ranking_results.json").read_text(encoding="utf-8"))
    s02b_led = json.loads((RES_DIR / "s02b_semantic_failure_ledger.json").read_text(encoding="utf-8"))

    n_docs, n_q = len(corpus), len(queries)
    doc_id_to_idx = {d["doc_id"]: i for i, d in enumerate(corpus)}
    qid_to_idx = {q["query_id"]: i for i, q in enumerate(queries)}
    grades = [[0] * n_docs for _ in range(n_q)]
    tags = [["unrelated"] * n_docs for _ in range(n_q)]
    for j in qrels:
        qi, di = qid_to_idx[j["query_id"]], doc_id_to_idx[j["doc_id"]]
        grades[qi][di] = int(j["grade"])
        tags[qi][di] = j["relation_tag"]

    all_docs = list(range(n_docs))
    g10 = [oracle_dcg_at_k(all_docs, grades[qi], 10) for qi in range(n_q)]

    b3_ranks, b5_ranks = reconstruct_b3_and_b5(frozen_inv, corpus, queries)
    # Verify exact parity with frozen S02-B B3 & B5
    b3_n10 = [100.0 * dcg_at_k(b3_ranks[qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]
    b5_n10 = [100.0 * dcg_at_k(b5_ranks[qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]
    assert abs(sum(b3_n10) / n_q - s02b["arm_summaries"]["B3_RRF_3Way"]["norm_realized_dcg10_ci95"][0]) < 1e-3
    assert abs(sum(b5_n10) / n_q - s02b["arm_summaries"]["B5_DetLexStruct"]["norm_realized_dcg10_ci95"][0]) < 1e-3

    # =========================================================================
    # 1. COMPLETE COMMITTED FIXED-PAIR INVENTORY P_q ACROSS ALL 40 QUERIES (AMD-02)
    # =========================================================================
    # Core P_q: all visible (r, d) pairs in F01_MultiEnt_B20 where grade(r) > 0, grade(d) == 0, tag(d) in SEM_DIST_TAGS
    fixed_pairs_by_q: list[list[dict]] = []
    fam_counts = Counter()
    b3_inv_count = 0
    b5_inv_count = 0
    queries_with_pairs = 0

    # Open-direction body-only underdetermined distractors identified in read-only audit:
    # Q16/DOC-114, Q18/DOC-118, Q20/DOC-122 (open "which direction / does A or B / at what stage" queries
    # where distractor body asserts opposite factual direction; title leaks "Inverted ...")
    open_dir_body_underdet = {("Q16", "DOC-114"), ("Q18", "DOC-118"), ("Q20", "DOC-122")}

    for qi, qrow in enumerate(frozen_inv["queries"]):
        qid = qrow["query_id"]
        pool = [c["doc_idx"] for c in qrow["candidates"]]
        b3_pos = {d: i + 1 for i, d in enumerate(b3_ranks[qi])}
        b5_pos = {d: i + 1 for i, d in enumerate(b5_ranks[qi])}
        rels = [d for d in pool if grades[qi][d] > 0]
        sem_dists = [d for d in pool if grades[qi][d] == 0 and tags[qi][d] in SEM_DIST_TAGS]
        q_pairs = []
        for r in rels:
            for d in sem_dists:
                fam = tags[qi][d]
                fam_counts[fam] += 1
                inv_b3 = b3_pos[d] < b3_pos[r]
                inv_b5 = b5_pos[d] < b5_pos[r]
                if inv_b3:
                    b3_inv_count += 1
                if inv_b5:
                    b5_inv_count += 1
                is_underdet_body = (qid, corpus[d]["doc_id"]) in open_dir_body_underdet
                q_pairs.append({
                    "query_id": qid,
                    "rel_doc_idx": r,
                    "rel_doc_id": corpus[r]["doc_id"],
                    "rel_grade": grades[qi][r],
                    "rel_tag": tags[qi][r],
                    "dist_doc_idx": d,
                    "dist_doc_id": corpus[d]["doc_id"],
                    "dist_tag": fam,
                    "b3_rel_rank": b3_pos[r],
                    "b3_dist_rank": b3_pos[d],
                    "b5_rel_rank": b5_pos[r],
                    "b5_dist_rank": b5_pos[d],
                    "inverted_in_b3": inv_b3,
                    "inverted_in_b5": inv_b5,
                    "body_only_underdetermined": is_underdet_body,
                    "title_contains_adversarial_cue": any(w in corpus[d]["title"].lower() for w in ("inverted", "reversed", "deprecated", "refuted")),
                })
        if q_pairs:
            queries_with_pairs += 1
        fixed_pairs_by_q.append(q_pairs)

    # Audit the 22 original S02-B ledger inversions explicitly (including Q13 4 cases)
    orig22_audit = []
    for qf in s02b_led["query_failure_records"]:
        qid = qf["query_id"]
        qi = qid_to_idx[qid]
        b3_pos = {d: i + 1 for i, d in enumerate(b3_ranks[qi])}
        b5_pos = {d: i + 1 for i, d in enumerate(b5_ranks[qi])}
        for inv in qf["inversions"]:
            dd_id = inv["distractor_doc_id"]
            dd_idx = doc_id_to_idx[dd_id]
            dd = corpus[dd_idx]
            is_q13 = qid == "Q13"
            is_open_dir = (qid, dd_id) in open_dir_body_underdet
            if is_q13:
                observability = "resolvable_from_body_topical_irrelevance_not_missing_info"
                decisive_present = True
                note = "Reclassified from S02-B heuristic 'missing_decision_surface_information': visible text cleanly shows distractor does not report decoupled RevC net@10 gain or Iteration 1 +3 inline ceiling (e.g., DOC-057 is TERMINAL_09 fabrique-runtime), whereas visible DOC-102/DOC-018 explicitly state the Iteration 1 +3 ceiling."
            elif is_open_dir:
                observability = "underdetermined_from_single_pair_body_only_requires_title_or_corpus_corroboration"
                decisive_present = False
                note = "Open factual-direction question (does not assert true direction in query). Distractor body directly asserts opposite direction; single-pair body_only is genuinely underdetermined without either fixture title ('Inverted ...') or cross-document corpus corroboration."
            else:
                observability = "resolvable_from_single_pair_body_alone"
                decisive_present = True
                note = "Decisive distinction (modality, scope, negation/failure status, or premise contradiction) is directly present in visible query + document body text."
            orig22_audit.append({
                "query_id": qid,
                "primary_stratum": qf["primary_stratum"],
                "requested_operation": qf["requested_operation"],
                "query_text": qf["query_text"],
                "distractor_doc_id": dd_id,
                "distractor_title": dd["title"],
                "distractor_text": dd["text"],
                "distractor_tag": inv["distractor_tag"],
                "s02b_axis": inv["failure_axis"],
                "b3_dist_rank": b3_pos[dd_idx],
                "b5_dist_rank": b5_pos[dd_idx],
                "outranked_visible_relevant": [
                    {
                        "doc_id": r["doc_id"],
                        "grade": r["grade"],
                        "b3_rank": b3_pos[doc_id_to_idx[r["doc_id"]]],
                        "b5_rank": b5_pos[doc_id_to_idx[r["doc_id"]]],
                        "title": corpus[doc_id_to_idx[r["doc_id"]]]["title"],
                    }
                    for r in inv["outranked_visible_relevant_docs"]
                ],
                "decisive_info_present_in_body_only": decisive_present,
                "observability_status": observability,
                "audit_note": note,
            })

    audit_out = {
        "schema": "neon.standalone.s02d1_inversion_and_visibility_audit.v1",
        "stage": "NEON-S02-D1",
        "complete_fixed_pair_inventory_P_q": {
            "total_queries": n_q,
            "queries_with_tagged_semantic_pairs": queries_with_pairs,
            "total_pairs_P_q": sum(len(x) for x in fixed_pairs_by_q),
            "pairs_by_family": dict(sorted(fam_counts.items())),
            "b3_full_pool_inversions": b3_inv_count,
            "b5_full_pool_inversions": b5_inv_count,
            "pairs_by_query": {queries[qi]["query_id"]: fixed_pairs_by_q[qi] for qi in range(n_q) if fixed_pairs_by_q[qi]},
        },
        "original_22_inversions_audit": {
            "total_records": len(orig22_audit),
            "resolvable_from_body_alone": sum(1 for x in orig22_audit if x["observability_status"] == "resolvable_from_single_pair_body_alone"),
            "q13_reclassified_topical_irrelevance": sum(1 for x in orig22_audit if x["observability_status"] == "resolvable_from_body_topical_irrelevance_not_missing_info"),
            "open_direction_underdetermined_body_only": sum(1 for x in orig22_audit if x["observability_status"] == "underdetermined_from_single_pair_body_only_requires_title_or_corpus_corroboration"),
            "records": orig22_audit,
        },
    }
    (RES_DIR / "s02d1_inversion_and_visibility_audit.json").write_text(json.dumps(audit_out, indent=2) + "\n", encoding="utf-8")

    # =========================================================================
    # 2. TARGETED ANALYTICAL ORACLES (A: PAIRWISE REPAIR, B: TYPED RELATION, C: RELEVANCE)
    # =========================================================================
    def eval_oracle_order(label: str, base_ranks: list[list[int]], base_n10: list[float], new_ranks: list[list[int]], total_cycles: int) -> dict:
        n10 = [100.0 * dcg_at_k(new_ranks[qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]
        delta = [n10[qi] - base_n10[qi] for qi in range(n_q)]
        # Count remaining fixed-pair inversions in P_q
        rem_inv = 0
        for qi in range(n_q):
            pos = {d: i + 1 for i, d in enumerate(new_ranks[qi])}
            for pair in fixed_pairs_by_q[qi]:
                if pos[pair["dist_doc_idx"]] < pos[pair["rel_doc_idx"]]:
                    rem_inv += 1
        return {
            "oracle_id": label,
            "norm_dcg10_ci95": bootstrap_ci95(n10),
            "delta_vs_base_pp_ci95": bootstrap_ci95(delta),
            "remaining_gap_to_oracle_C_pp": round(92.7691 - sum(n10) / n_q, 4),
            "remaining_P_q_inversions": rem_inv,
            "constraint_cycles_detected": total_cycles,
        }

    oracles = {}
    for base_lbl, base_ranks, base_n10 in (("over_B3", b3_ranks, b3_n10), ("over_B5", b5_ranks, b5_n10)):
        # A1a: Repair ONLY the 18 tagged semantic inversions from the original 22 (excluding Q13 unrelated)
        # A1b: Repair ONLY the body-only resolvable semantic inversions (excluding Q13 AND excluding open-dir Q16/18/20)
        # A1c: Repair ALL 22 reported inversions (including Q13)
        # A2:  Repair ALL inversions in the complete 40-query P_q_tagged_semantic inventory
        # A2_by_fam: Repair each relationship family individually!
        orig22_by_q = defaultdict(list)
        for rec in orig22_audit:
            qi = qid_to_idx[rec["query_id"]]
            d_idx = doc_id_to_idx[rec["distractor_doc_id"]]
            for r in rec["outranked_visible_relevant"]:
                r_idx = doc_id_to_idx[r["doc_id"]]
                orig22_by_q[qi].append((r_idx, d_idx, rec["observability_status"], rec["distractor_tag"]))

        variants = {
            "Oracle_A1_Orig22_ExclQ13_TaggedSemOnly": lambda qi: [(r, d) for r, d, obs, tag in orig22_by_q[qi] if tag in SEM_DIST_TAGS],
            "Oracle_A1b_Orig22_BodyOnlyResolvable_ExclQ13_ExclOpenDir": lambda qi: [(r, d) for r, d, obs, tag in orig22_by_q[qi] if obs == "resolvable_from_single_pair_body_alone"],
            "Oracle_A1c_Orig22_All22_InclQ13": lambda qi: [(r, d) for r, d, obs, tag in orig22_by_q[qi]],
            "Oracle_A2_All40Q_Complete_Pq_TaggedSem": lambda qi: [(p["rel_doc_idx"], p["dist_doc_idx"]) for p in fixed_pairs_by_q[qi]],
            "Oracle_A2_All40Q_Pq_BodyOnlyResolvable": lambda qi: [(p["rel_doc_idx"], p["dist_doc_idx"]) for p in fixed_pairs_by_q[qi] if not p["body_only_underdetermined"]],
        }
        for fam in SEM_DIST_TAGS:
            variants[f"Oracle_A2_FamilyOnly_{fam}"] = (lambda f: lambda qi: [(p["rel_doc_idx"], p["dist_doc_idx"]) for p in fixed_pairs_by_q[qi] if p["dist_tag"] == f])(fam)

        oracles[base_lbl] = {}
        for vname, fn in variants.items():
            repaired_all = []
            tot_cyc = 0
            for qi in range(n_q):
                rep, cyc = minimal_dag_repair(base_ranks[qi], fn(qi))
                repaired_all.append(rep)
                tot_cyc += cyc
            oracles[base_lbl][vname] = eval_oracle_order(vname, base_ranks, base_n10, repaired_all, tot_cyc)

        # Oracle B: Typed Relationship-Observation Oracle F(Z*(q,d), o(q))
        # Tier 0: compatible (grade > 0: equivalence/support/alias/relevant_contradiction — NEVER uses grade 3 vs 2 vs 1!)
        # Tier 1: neutral (grade == 0 and unrelated)
        # Tier 2: incompatible semantic distractor (grade == 0 and tag in SEM_DIST_TAGS)
        # Preserves exact base_ranks order within each tier!
        ob_ranks = []
        for qi in range(n_q):
            bpos = {d: i for i, d in enumerate(base_ranks[qi])}
            def tier_of(d):
                if grades[qi][d] > 0:
                    return 0
                if tags[qi][d] in SEM_DIST_TAGS:
                    return 2
                return 1
            ob_ranks.append(sorted(base_ranks[qi], key=lambda d: (tier_of(d), bpos[d])))
        oracles[base_lbl]["Oracle_B_TypedRelationCompatibility_3Tier"] = eval_oracle_order(
            "Oracle_B_TypedRelationCompatibility_3Tier", base_ranks, base_n10, ob_ranks, 0
        )

        # Also Oracle B_2Tier (demote incompatible semantic distractors below everything else; do NOT elevate relevant above unrelated!)
        ob2_ranks = []
        for qi in range(n_q):
            bpos = {d: i for i, d in enumerate(base_ranks[qi])}
            def tier2(d):
                return 1 if (grades[qi][d] == 0 and tags[qi][d] in SEM_DIST_TAGS) else 0
            ob2_ranks.append(sorted(base_ranks[qi], key=lambda d: (tier2(d), bpos[d])))
        oracles[base_lbl]["Oracle_B2_DemoteIncompatibleSemDistractorsOnly"] = eval_oracle_order(
            "Oracle_B2_DemoteIncompatibleSemDistractorsOnly", base_ranks, base_n10, ob2_ranks, 0
        )

        # Oracle C: Complete Fixed-Pool Relevance Oracle
        oc_ranks = [sorted(base_ranks[qi], key=lambda d: (-grades[qi][d], d)) for qi in range(n_q)]
        oracles[base_lbl]["Oracle_C_CompleteFixedPoolRelevance"] = eval_oracle_order(
            "Oracle_C_CompleteFixedPoolRelevance", base_ranks, base_n10, oc_ranks, 0
        )

    out_ora = {
        "schema": "neon.standalone.s02d1_targeted_oracles.v1",
        "stage": "NEON-S02-D1",
        "base_b3_norm_dcg10_pct": round(sum(b3_n10) / n_q, 4),
        "base_b5_norm_dcg10_pct": round(sum(b5_n10) / n_q, 4),
        "oracles": oracles,
    }
    (RES_DIR / "s02d1_targeted_oracles.json").write_text(json.dumps(out_ora, indent=2) + "\n", encoding="utf-8")

    print(f"COMPLETE P_q: {audit_out['complete_fixed_pair_inventory_P_q']['total_pairs_P_q']} pairs across {queries_with_pairs} queries | families={dict(fam_counts)} | B3_inv={b3_inv_count} B5_inv={b5_inv_count}")
    print("\n=== TARGETED ANALYTICAL ORACLES (over B3 = 78.36%) ===")
    for k, v in oracles["over_B3"].items():
        print(f"  {k:58} | norm10={v['norm_dcg10_ci95'][0]:6.2f}% | dB3={v['delta_vs_base_pp_ci95'][0]:+6.2f}pp [{v['delta_vs_base_pp_ci95'][1]:+5.2f},{v['delta_vs_base_pp_ci95'][2]:+5.2f}] | remGap={v['remaining_gap_to_oracle_C_pp']:5.2f}pp | remPqInv={v['remaining_P_q_inversions']:2d} | cyc={v['constraint_cycles_detected']}")
    print("\n=== TARGETED ANALYTICAL ORACLES (over B5 = 77.96%) ===")
    for k in ("Oracle_A2_All40Q_Complete_Pq_TaggedSem", "Oracle_A2_All40Q_Pq_BodyOnlyResolvable", "Oracle_B_TypedRelationCompatibility_3Tier", "Oracle_B2_DemoteIncompatibleSemDistractorsOnly"):
        v = oracles["over_B5"][k]
        print(f"  {k:58} | norm10={v['norm_dcg10_ci95'][0]:6.2f}% | dB5={v['delta_vs_base_pp_ci95'][0]:+6.2f}pp [{v['delta_vs_base_pp_ci95'][1]:+5.2f},{v['delta_vs_base_pp_ci95'][2]:+5.2f}] | remPqInv={v['remaining_P_q_inversions']:2d}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
