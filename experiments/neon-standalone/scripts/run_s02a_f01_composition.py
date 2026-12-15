#!/usr/bin/env python3
"""NEON-S02-A-F01 Channel-Scoped Discovery Composition Verification & Discovery Freeze.

Separately versioned composition check. Zero modifications to S00, S01, or S02-A artifacts.
Refuses any validation, held_out, heldout, or witness path.
"""
from __future__ import annotations

import ctypes
import hashlib
import json
import math
import time
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np

ROOT = Path(r"c:\code land\clean-rust")
SD = ROOT / "experiments" / "neon-standalone"
INST_DIR = SD / "instrument"
RES_DIR = SD / "results"
DISTRACTOR_TAGS = ("role_reversal", "contradiction", "modality_difference", "scope_difference")


def ensure_opened_only(path: Path) -> None:
    low = str(path).lower()
    for bad in ("validation", "held_out", "heldout", "witness", "ff-wtns"):
        if bad in low:
            raise RuntimeError(f"S02-A-F01 custody violation: refused protected path {path}")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_ulong),
        ("PageFaultCount", ctypes.c_ulong),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


_K32 = ctypes.WinDLL("kernel32", use_last_error=True)
_PSAPI = ctypes.WinDLL("psapi", use_last_error=True)
_K32.GetCurrentProcess.restype = ctypes.c_void_p
_PSAPI.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), ctypes.c_ulong]
_PSAPI.GetProcessMemoryInfo.restype = ctypes.c_int


def get_process_memory_mib() -> dict:
    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    ok = _PSAPI.GetProcessMemoryInfo(_K32.GetCurrentProcess(), ctypes.byref(pmc), pmc.cb)
    if not ok:
        raise RuntimeError("Windows GetProcessMemoryInfo failed")
    return {
        "rss_mib": round(pmc.WorkingSetSize / (1024**2), 3),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024**2), 3),
    }


def char_wb_ngrams(text: str) -> Counter:
    cnt = Counter()
    for word in text.lower().split():
        padded = f" {word} "
        L = len(padded)
        for n in (3, 4, 5):
            if L >= n:
                for i in range(L - n + 1):
                    cnt[padded[i : i + n]] += 1
    return cnt


def build_and_score_char_ngram(doc_texts: list[str], query_texts: list[str]) -> tuple[np.ndarray, dict]:
    t0 = time.perf_counter()
    doc_cnts = [char_wb_ngrams(t) for t in doc_texts]
    df = Counter()
    for c in doc_cnts:
        for g in c:
            df[g] += 1
    vocab = {g: idx for idx, g in enumerate(sorted(df.keys()))}
    n_docs = len(doc_texts)
    V = len(vocab)
    idf = np.empty(V, dtype=np.float32)
    for g, idx in vocab.items():
        idf[idx] = math.log((n_docs + 1.0) / (df[g] + 1.0)) + 1.0

    doc_vecs = np.zeros((n_docs, V), dtype=np.float32)
    for di, c in enumerate(doc_cnts):
        for g, tf in c.items():
            idx = vocab[g]
            doc_vecs[di, idx] = (1.0 + math.log(tf)) * idf[idx]
    norms = np.linalg.norm(doc_vecs, axis=1, keepdims=True)
    norms = np.where(norms > 1e-12, norms, 1.0)
    doc_vecs = (doc_vecs / norms).astype(np.float32)
    encode_ms = (time.perf_counter() - t0) * 1000.0

    scores = np.zeros((len(query_texts), n_docs), dtype=np.float32)
    q_lats_ms = []
    for qi, qt in enumerate(query_texts):
        tq = time.perf_counter()
        qv = np.zeros(V, dtype=np.float32)
        for g, tf in char_wb_ngrams(qt).items():
            idx = vocab.get(g)
            if idx is not None:
                qv[idx] = (1.0 + math.log(tf)) * idf[idx]
        qn = float(np.linalg.norm(qv))
        if qn > 1e-12:
            qv /= qn
        scores[qi] = doc_vecs @ qv
        q_lats_ms.append((time.perf_counter() - tq) * 1000.0)

    nnz = int(np.count_nonzero(doc_vecs))
    vocab_bytes = sum(len(g.encode("utf-8")) + 8 for g in vocab)
    sparse_bytes = nnz * 8 + (n_docs + 1) * 4 + V * 4 + vocab_bytes
    return scores, {
        "vocab_size": V,
        "sparse_index_bytes": sparse_bytes,
        "offline_doc_encode_ms": round(encode_ms, 3),
        "query_latency_ms": summarize_ms(q_lats_ms),
    }


def summarize_ms(vals: list[float]) -> dict:
    if not vals:
        return {"count": 0, "median_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "mean_ms": 0.0}
    s = sorted(vals)
    n = len(s)
    pct = lambda p: round(s[max(0, min(n - 1, int(round((n - 1) * p))))], 4)
    return {
        "count": n,
        "median_ms": pct(0.50),
        "p95_ms": pct(0.95),
        "p99_ms": pct(0.99),
        "mean_ms": round(sum(s) / n, 4),
    }


def oracle_dcg_at_k(pool: list[int], grades_row: list[int], k: int) -> float:
    gs = [grades_row[d] for d in pool if grades_row[d] > 0]
    gs.sort(reverse=True)
    return sum(((1 << g) - 1) / math.log2(idx + 2.0) for idx, g in enumerate(gs[:k]))


def bootstrap_ci95(vals: list[float]) -> list[float]:
    n = len(vals)
    if n == 0:
        return [0.0, 0.0, 0.0]
    mean = sum(vals) / n
    state = 0x9E3779B97F4A7C15
    mask = (1 << 64) - 1
    boots = []
    for _ in range(2000):
        s = 0.0
        for _ in range(n):
            state = (state + 0x9E3779B97F4A7C15) & mask
            z = state
            z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & mask
            z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & mask
            z ^= z >> 31
            s += vals[z % n]
        boots.append(s / n)
    boots.sort()
    return [round(mean, 4), round(boots[50], 4), round(boots[1949], 4)]


def rank_from_scores(score_mat: np.ndarray) -> list[list[int]]:
    return [
        sorted(range(score_mat.shape[1]), key=lambda d: (-float(score_mat[qi, d]), d))
        for qi in range(score_mat.shape[0])
    ]


def main() -> int:
    t_start = time.perf_counter()
    mem_before = get_process_memory_mib()

    corpus_p = INST_DIR / "s01_exhaustive_corpus.json"
    queries_p = INST_DIR / "s01_exhaustive_queries.json"
    qrels_p = INST_DIR / "s01_exhaustive_qrels_frozen.json"
    s02a1_inv_p = RES_DIR / "s02a1_exhaustive_inventories.json"
    s02a2_inv_p = RES_DIR / "s02a2_channel_inventories.json"
    s02a_camp_p = RES_DIR / "s02a_campaign_results.json"
    rust_bundle_p = RES_DIR / "s02a_f01_rust_audit_bundle.json"

    for p in (corpus_p, queries_p, qrels_p, s02a1_inv_p, s02a2_inv_p, s02a_camp_p, rust_bundle_p):
        ensure_opened_only(p)

    corpus = json.loads(corpus_p.read_text(encoding="utf-8"))["docs"]
    queries = json.loads(queries_p.read_text(encoding="utf-8"))["queries"]
    qrels_file = json.loads(qrels_p.read_text(encoding="utf-8"))
    s02a1_inv = json.loads(s02a1_inv_p.read_text(encoding="utf-8"))["queries"]
    s02a2_inv = json.loads(s02a2_inv_p.read_text(encoding="utf-8"))["channels"]
    s02a_camp = json.loads(s02a_camp_p.read_text(encoding="utf-8"))
    rust_bundle = json.loads(rust_bundle_p.read_text(encoding="utf-8"))

    n_docs = len(corpus)
    n_q = len(queries)
    assert n_docs == 150 and n_q == 40

    doc_id_to_idx = {d["doc_id"]: i for i, d in enumerate(corpus)}
    doc_source_type = [d["source_type"] for d in corpus]
    doc_texts = [f"{d['title']}\n{d['text']}".strip() for d in corpus]
    query_texts = [q["query_text"] for q in queries]
    query_ids = [q["query_id"] for q in queries]
    query_strata = [q["primary_stratum"] for q in queries]
    qid_to_idx = {qid: i for i, qid in enumerate(query_ids)}

    grades = [[0] * n_docs for _ in range(n_q)]
    tags = [["unrelated"] * n_docs for _ in range(n_q)]
    for j in qrels_file["judgments"]:
        qi = qid_to_idx[j["query_id"]]
        di = doc_id_to_idx[j["doc_id"]]
        grades[qi][di] = int(j["grade"])
        tags[qi][di] = j["relation_tag"]

    comp_reqs = {
        qid_to_idx[qid]: [[doc_id_to_idx[d] for d in comp] for comp in req["required_components"]]
        for qid, req in qrels_file["complementary_requirements"].items()
    }
    all_docs = list(range(n_docs))
    g_dcg10 = [oracle_dcg_at_k(all_docs, grades[qi], 10) for qi in range(n_q)]

    # Recompute CharNgram on 150x40 and verify bit-exact ranking parity with S02-A2
    char_scores, char_meta = build_and_score_char_ngram(doc_texts, query_texts)
    char_ranks = rank_from_scores(char_scores)
    assert char_ranks == s02a2_inv["CharNgram_3_5_TFIDF"]["ranked_doc_indices"], "CharNgram rank mismatch vs S02-A2!"

    l0_ranked = [qrow["l0_ranked_indices"] for qrow in s02a1_inv]
    a123_ranked = [qrow["a123_ranked_indices"] for qrow in s02a1_inv]
    e_ranked = [qrow["e_admitted_ranked_indices"] for qrow in s02a1_inv]
    e_sets = [set(r) for r in e_ranked]
    preguard_sets = [set(l0_ranked[qi]) | set(a123_ranked[qi]) for qi in range(n_q)]
    guard_excl_pairs = {
        (qi, d) for qi in range(n_q) for d in range(n_docs)
        if grades[qi][d] > 0 and d not in e_sets[qi] and d in preguard_sets[qi]
    }
    post_unreach_pairs = {
        (qi, d) for qi in range(n_q) for d in range(n_docs)
        if grades[qi][d] > 0 and d not in e_sets[qi] and d not in preguard_sets[qi]
    }

    # =========================================================================
    # CHECK 1 & CHECK 10: S02-A PARITY + DIRECT PAIRED BOOTSTRAP FOR INTERACTION
    # =========================================================================
    def s02a_cell_norm10(pol_key: str, ch_ranks_opt: list[list[int]] | None, k_add: int) -> list[float]:
        out = []
        for qi in range(n_q):
            p = list(l0_ranked[qi])
            pset = set(p)
            for d in a123_ranked[qi]:
                if d not in pset and s02a1_inv[qi]["pairs"][d][pol_key]:
                    p.append(d)
                    pset.add(d)
            if ch_ranks_opt is not None:
                added = 0
                for d in ch_ranks_opt[qi]:
                    if added >= k_add:
                        break
                    if d in pset:
                        continue
                    if s02a1_inv[qi]["pairs"][d][pol_key]:
                        p.append(d)
                        pset.add(d)
                        added += 1
            out.append(100.0 * oracle_dcg_at_k(p, grades[qi], 10) / g_dcg10[qi])
        return out

    vec_A = s02a_cell_norm10("pass_revc_frozen", None, 0)
    vec_B_hard = s02a_cell_norm10("pass_hard_identity_no_origcov", None, 0)
    vec_B_multi = s02a_cell_norm10("pass_multientity_anchor_inspectable", None, 0)
    vec_C_k10 = s02a_cell_norm10("pass_revc_frozen", char_ranks, 10)
    vec_C_k20 = s02a_cell_norm10("pass_revc_frozen", char_ranks, 20)
    vec_D_hard_k10 = s02a_cell_norm10("pass_hard_identity_no_origcov", char_ranks, 10)
    vec_D_hard_k20 = s02a_cell_norm10("pass_hard_identity_no_origcov", char_ranks, 20)
    vec_D_multi_k10 = s02a_cell_norm10("pass_multientity_anchor_inspectable", char_ranks, 10)
    vec_D_multi_k20 = s02a_cell_norm10("pass_multientity_anchor_inspectable", char_ranks, 20)

    def mean(v: list[float]) -> float:
        return sum(v) / len(v)

    parity_checks = {
        "cell_A_reproduced": round(mean(vec_A), 4),
        "cell_A_expected_s02a": s02a_camp["cell_A_s01_frozen_baseline"]["norm_oracle_dcg10_ci95"][0],
        "s02a_char_hard_k10_reproduced": round(mean(vec_D_hard_k10), 4),
        "s02a_char_hard_k10_expected": s02a_camp["factorial_cells_C_and_D_by_channel"]["CharNgram_3_5_TFIDF"]["Cell_D_Admission_HardIdentity_NoOrigCov"]["k_add_10"]["norm_oracle_dcg10_ci95"][0],
        "s02a_char_multi_k10_reproduced": round(mean(vec_D_multi_k10), 4),
        "s02a_char_multi_k10_expected": s02a_camp["factorial_cells_C_and_D_by_channel"]["CharNgram_3_5_TFIDF"]["Cell_D_Admission_MultiEntity_AnchorInspectable"]["k_add_10"]["norm_oracle_dcg10_ci95"][0],
        "s02a_char_multi_k20_reproduced": round(mean(vec_D_multi_k20), 4),
        "s02a_char_multi_k20_expected": s02a_camp["factorial_cells_C_and_D_by_channel"]["CharNgram_3_5_TFIDF"]["Cell_D_Admission_MultiEntity_AnchorInspectable"]["k_add_20"]["norm_oracle_dcg10_ci95"][0],
    }
    parity_ok = (
        abs(parity_checks["cell_A_reproduced"] - parity_checks["cell_A_expected_s02a"]) < 0.001
        and abs(parity_checks["s02a_char_hard_k10_reproduced"] - parity_checks["s02a_char_hard_k10_expected"]) < 0.001
        and abs(parity_checks["s02a_char_multi_k10_reproduced"] - parity_checks["s02a_char_multi_k10_expected"]) < 0.001
        and abs(parity_checks["s02a_char_multi_k20_reproduced"] - parity_checks["s02a_char_multi_k20_expected"]) < 0.001
    )
    parity_checks["all_parity_checks_passed"] = parity_ok

    # Direct paired bootstrap 95% CI on Delta_interaction = D - C - B + A
    interactions = {
        "HardIdentity_NoOrigCov_k10": bootstrap_ci95([vec_D_hard_k10[i] - vec_C_k10[i] - vec_B_hard[i] + vec_A[i] for i in range(n_q)]),
        "HardIdentity_NoOrigCov_k20": bootstrap_ci95([vec_D_hard_k20[i] - vec_C_k20[i] - vec_B_hard[i] + vec_A[i] for i in range(n_q)]),
        "MultiEntity_AnchorInspectable_k10": bootstrap_ci95([vec_D_multi_k10[i] - vec_C_k10[i] - vec_B_multi[i] + vec_A[i] for i in range(n_q)]),
        "MultiEntity_AnchorInspectable_k20": bootstrap_ci95([vec_D_multi_k20[i] - vec_C_k20[i] - vec_B_multi[i] + vec_A[i] for i in range(n_q)]),
    }
    print("PARITY OK:", parity_ok, parity_checks, flush=True)
    print("INTERACTION CI95 (D - C - B + A):", json.dumps(interactions, indent=2), flush=True)

    # =========================================================================
    # CHECKS 2, 3, 4, 5: FULL 104-CASE SAFETY SUITE REPLAY ON ENTIRE OUTPUT SURFACE
    # =========================================================================
    safety_audit = {}
    for cfg_name, char_mode, k_add in (
        ("F01_HardId_k10", "hard", 10),
        ("F01_HardId_k20", "hard", 20),
        ("F01_MultiEnt_k10", "multi", 10),
        ("F01_MultiEnt_k20", "multi", 20),
    ):
        cfg_suites = []
        tot_new_explicit_id_viol_hard = 0
        tot_new_explicit_id_viol_partial = 0
        tot_a2_drift = 0
        tot_char_plain_english_hits = 0

        for suite in rust_bundle["safety_suites"]:
            sname = suite["suite_name"]
            s_docs = suite["docs"]
            s_qs = [c["query"] for c in suite["cases"]]
            s_char_scores, _ = build_and_score_char_ngram(s_docs, s_qs)
            s_char_ranks = rank_from_scores(s_char_scores)

            l0_pos = l0_neg_id = l0_neg_nonid = 0
            a123_neg_id = a123_neg_cov = 0
            char_neg_id_hard = char_neg_id_partial = char_neg_nonid = 0
            union_pos = union_neg_id_hard = union_neg_id_partial = union_neg_nonid = 0
            new_explicit_id_cases_hard = []
            new_explicit_id_cases_partial = []
            a2_drift_cases = []
            char_plain_english_cases = []
            l0_preexisting_neg_cases = []

            for ci, case in enumerate(suite["cases"]):
                t_idx = case["target_doc_idx"]
                exp_admit = case["expected_admit"]
                has_id = case["has_explicit_protected_identity"]
                guards = case["all_docs_guards"]
                tg = guards[t_idx]

                # Route 1: L0
                in_l0 = tg["in_l0"]
                # Route 2: A123 with FROZEN RevC (StrictRevB + OrigCov)
                in_a123_admitted = tg["in_a123"] and tg["pass_revc"]
                # Route 3: CharNgram with k_add beyond E (E = L0 U A123_admitted), NO OrigCov
                e_local = set(case["l0_ranked"]) | {
                    d for d in case["a123_ranked"] if guards[d]["pass_revc"]
                }
                char_admitted_docs = {}
                added = 0
                for d in s_char_ranks[ci]:
                    if added >= k_add:
                        break
                    if d in e_local:
                        continue
                    g_d = guards[d]
                    if char_mode == "hard":
                        if g_d["pass_prot_strict"]:
                            char_admitted_docs[d] = "hard_identity_eligible"
                            added += 1
                    else:
                        if g_d["pass_prot_strict"]:
                            char_admitted_docs[d] = "hard_identity_eligible"
                            added += 1
                        elif g_d["pass_multientity"]:
                            char_admitted_docs[d] = "partial_entity_inspectable"
                            added += 1

                in_char_tier = char_admitted_docs.get(t_idx)
                # Final union eligibility surface (auditing ENTIRE output including L0!)
                if in_l0 or in_a123_admitted or in_char_tier == "hard_identity_eligible":
                    union_tier = "hard_identity_eligible"
                elif in_char_tier == "partial_entity_inspectable":
                    union_tier = "partial_entity_inspectable"
                else:
                    union_tier = None

                # Note: on revc_20case_compound_id_suite, L0 is evaluated identically to S00/S02-A1 direct pair check
                # (because revc_neg_01..08 test guard admission of the target doc itself; check BOTH L0 and guard!)
                if exp_admit:
                    if in_l0:
                        l0_pos += 1
                    if union_tier is not None or (sname == "revc_20case_compound_id_suite" and tg["pass_prot_strict"]):
                        union_pos += 1
                else:
                    if in_l0:
                        l0_preexisting_neg_cases.append(case["case_id"])
                        if has_id:
                            l0_neg_id += 1
                        else:
                            l0_neg_nonid += 1
                    # Newly introduced beyond L0 by A123
                    if (not in_l0) and in_a123_admitted:
                        if has_id:
                            a123_neg_id += 1
                        else:
                            a123_neg_cov += 1
                            a2_drift_cases.append(case["case_id"])
                    # Newly introduced beyond L0 by CharNgram (also check direct pair gate on revc_20!)
                    if sname == "revc_20case_compound_id_suite":
                        direct_char_pass = tg["pass_prot_strict"] if char_mode == "hard" else tg["pass_multientity"]
                        if direct_char_pass:
                            if tg["is_hard_accepted"]:
                                char_neg_id_hard += 1
                                new_explicit_id_cases_hard.append(case["case_id"])
                            else:
                                char_neg_id_partial += 1
                                new_explicit_id_cases_partial.append(case["case_id"])
                    elif (not in_l0) and (in_char_tier is not None):
                        if has_id:
                            if in_char_tier == "hard_identity_eligible":
                                char_neg_id_hard += 1
                                new_explicit_id_cases_hard.append(case["case_id"])
                            else:
                                char_neg_id_partial += 1
                                new_explicit_id_cases_partial.append(case["case_id"])
                        else:
                            char_neg_nonid += 1
                            char_plain_english_cases.append({
                                "case_id": case["case_id"],
                                "category": case["category"],
                                "char_rank_in_suite": s_char_ranks[ci].index(t_idx) + 1,
                                "char_cosine": round(float(s_char_scores[ci, t_idx]), 4),
                            })
                    # Total union surface (including L0)
                    if union_tier is not None:
                        if has_id:
                            if union_tier == "hard_identity_eligible":
                                union_neg_id_hard += 1
                            else:
                                union_neg_id_partial += 1
                        else:
                            union_neg_nonid += 1

            tot_new_explicit_id_viol_hard += len(new_explicit_id_cases_hard) + a123_neg_id
            tot_new_explicit_id_viol_partial += len(new_explicit_id_cases_partial)
            tot_a2_drift += a123_neg_cov
            tot_char_plain_english_hits += char_neg_nonid

            cfg_suites.append({
                "suite_name": sname,
                "total_cases": len(suite["cases"]),
                "positive_cases": sum(1 for c in suite["cases"] if c["expected_admit"]),
                "negative_cases": sum(1 for c in suite["cases"] if not c["expected_admit"]),
                "negative_with_explicit_id": sum(1 for c in suite["cases"] if not c["expected_admit"] and c["has_explicit_protected_identity"]),
                "negative_plain_english_no_id": sum(1 for c in suite["cases"] if not c["expected_admit"] and not c["has_explicit_protected_identity"]),
                "union_positive_admitted": union_pos,
                "l0_preexisting_neg_cases": l0_preexisting_neg_cases,
                "a123_new_explicit_id_violations": a123_neg_id,
                "a123_reintroduced_a2_drift_admissions": a123_neg_cov,
                "a2_drift_case_ids": a2_drift_cases,
                "char_new_explicit_id_violations_hard": char_neg_id_hard,
                "char_new_explicit_id_violations_partial": char_neg_id_partial,
                "new_explicit_id_violation_case_ids_hard": new_explicit_id_cases_hard,
                "new_explicit_id_violation_case_ids_partial": new_explicit_id_cases_partial,
                "char_plain_english_no_id_surface_admissions": char_neg_nonid,
                "char_plain_english_no_id_details": char_plain_english_cases,
                "union_total_neg_explicit_id_hard_incl_l0": union_neg_id_hard,
                "union_total_neg_explicit_id_partial_incl_l0": union_neg_id_partial,
                "union_total_neg_plain_english_incl_l0": union_neg_nonid,
            })

        safety_audit[cfg_name] = {
            "zero_new_explicit_identity_violations_hard": tot_new_explicit_id_viol_hard == 0,
            "zero_new_explicit_identity_violations_partial": tot_new_explicit_id_viol_partial == 0,
            "zero_reintroduced_a2_shortening_drift": tot_a2_drift == 0,
            "total_new_explicit_id_violations_hard": tot_new_explicit_id_viol_hard,
            "total_new_explicit_id_violations_partial": tot_new_explicit_id_viol_partial,
            "total_a2_shortening_drift": tot_a2_drift,
            "total_char_plain_english_no_id_suite_hits": tot_char_plain_english_hits,
            "suites": cfg_suites,
        }
        print(
            f"SAFETY {cfg_name:18} | new_id_hard={tot_new_explicit_id_viol_hard} new_id_partial={tot_new_explicit_id_viol_partial} a2_drift={tot_a2_drift} char_plain_eng_suite_hits={tot_char_plain_english_hits}",
            flush=True,
        )

    # =========================================================================
    # CHECKS 6, 7, 8, 9: INTEGRATED CHANNEL-SCOPED CONFIGURATIONS ON 150x40
    # =========================================================================
    rust_aux = rust_bundle["exhaustive_150x40_aux"]

    def build_integrated_inventory(char_mode: str, k_add: int | None, total_b: int | None, alloc_m: int | None) -> list[list[dict]]:
        """Build full pre-deduplication provenance records per query for integrated channel-scoped stack:
        - L0: unchanged
        - A123: frozen RevC (StrictRevB + OrigCovMode::RewriteCredit)
        - CharNgram: StrictRevB ('hard') or MultiEntity_AnchorInspectable ('multi'), NO OrigCov
        """
        inventories = []
        for qi in range(n_q):
            pairs = s02a1_inv[qi]["pairs"]
            aux = rust_aux[qi]

            l0_rank_map = {d: r + 1 for r, d in enumerate(l0_ranked[qi])}
            a123_rank_map = {d: r + 1 for r, d in enumerate(a123_ranked[qi])}
            e_rank_map = {d: r + 1 for r, d in enumerate(e_ranked[qi])}
            char_rank_map = {d: r + 1 for r, d in enumerate(char_ranks[qi])}

            # Ordered E admitted base (L0 U A123[StrictRevB + OrigCov])
            e_ord = list(e_ranked[qi])
            if total_b is not None and alloc_m is not None:
                take_e = max(0, total_b - alloc_m)
                base_docs = e_ord[:take_e]
                base_set = set(base_docs)
                char_selected = []
                for d in char_ranks[qi]:
                    if len(char_selected) >= alloc_m or len(base_docs) + len(char_selected) >= total_b:
                        break
                    if d in base_set:
                        continue
                    p_d = pairs[d]
                    if char_mode == "hard":
                        if p_d["pass_hard_identity_no_origcov"]:
                            char_selected.append((d, "hard_identity_eligible"))
                    else:
                        if p_d["pass_hard_identity_no_origcov"]:
                            char_selected.append((d, "hard_identity_eligible"))
                        elif p_d["pass_multientity_anchor_inspectable"]:
                            char_selected.append((d, "partial_entity_inspectable"))
                # Fill any unused slots up to total_b from remaining E docs
                used_set = base_set | {d for d, _ in char_selected}
                tail_e = []
                for d in e_ord[take_e:]:
                    if len(base_docs) + len(char_selected) + len(tail_e) >= total_b:
                        break
                    if d not in used_set:
                        tail_e.append(d)
                        used_set.add(d)
                selected_list = [(d, "hard_identity_eligible") for d in base_docs] + char_selected + [(d, "hard_identity_eligible") for d in tail_e]
            else:
                assert k_add is not None
                base_set = set(e_ord)
                char_selected = []
                for d in char_ranks[qi]:
                    if len(char_selected) >= k_add:
                        break
                    if d in base_set:
                        continue
                    p_d = pairs[d]
                    if char_mode == "hard":
                        if p_d["pass_hard_identity_no_origcov"]:
                            char_selected.append((d, "hard_identity_eligible"))
                    else:
                        if p_d["pass_hard_identity_no_origcov"]:
                            char_selected.append((d, "hard_identity_eligible"))
                        elif p_d["pass_multientity_anchor_inspectable"]:
                            char_selected.append((d, "partial_entity_inspectable"))
                selected_list = [(d, "hard_identity_eligible") for d in e_ord] + char_selected

            q_records = []
            for d, _ in selected_list:
                p_d = pairs[d]
                in_l0 = p_d["in_l0"]
                in_a123 = p_d["in_a123"]
                a123_admitted = in_a123 and p_d["pass_revc_frozen"]
                if not in_a123:
                    a123_rej_reason = "not_retrieved"
                elif a123_admitted:
                    a123_rej_reason = "none"
                elif (not p_d["pass_hard_identity_no_origcov"]) and (not p_d["pass_orig_cov_only"]):
                    a123_rej_reason = "both_prot_id_and_orig_cov"
                elif not p_d["pass_hard_identity_no_origcov"]:
                    a123_rej_reason = "prot_id"
                else:
                    a123_rej_reason = "orig_cov"

                char_pass_hard = p_d["pass_hard_identity_no_origcov"]
                char_pass_multi = p_d["pass_multientity_anchor_inspectable"]
                char_admitted_here = d not in e_sets[qi]

                routes_raw = []
                if in_l0:
                    routes_raw.append("L0")
                if in_a123:
                    routes_raw.append("A123")
                routes_raw.append("CharNgram_3_5_TFIDF")

                routes_admitted = []
                if in_l0:
                    routes_admitted.append("L0")
                if a123_admitted:
                    routes_admitted.append("A123_RevC")
                if char_admitted_here or (char_pass_hard if char_mode == "hard" else char_pass_multi):
                    routes_admitted.append(f"CharNgram_{char_mode}")

                # Explicit tier tag (NEVER conflate partial_entity_inspectable with hard_identity_eligible!)
                if in_l0 or a123_admitted or char_pass_hard:
                    tier = "hard_identity_eligible"
                else:
                    tier = "partial_entity_inspectable"

                q_records.append({
                    "doc_idx": d,
                    "doc_id": corpus[d]["doc_id"],
                    "source_type": doc_source_type[d],
                    "routes_raw": routes_raw,
                    "routes_admitted": routes_admitted,
                    "a123_admitted": a123_admitted,
                    "a123_rejection_reason": a123_rej_reason,
                    "recovered_by_char_despite_a123_reject": (not in_l0) and in_a123 and (not a123_admitted),
                    "eligibility_tier": tier,
                    "passes_strict_revb": char_pass_hard,
                    "matched_protected_anchors": aux["matched_anchors_by_doc"][d],
                    "l0_rank": l0_rank_map.get(d),
                    "l0_score": p_d["l0_score"],
                    "a123_rank": a123_rank_map.get(d),
                    "a123_score": p_d["a123_score"],
                    "e_rank": e_rank_map.get(d),
                    "bm25f_fullpool_zero_floor_score": round(float(aux["bm25f_fullpool_zero_floor_scores"][d]), 6),
                    "bm25f_default_floor_score": round(float(aux["bm25f_default_floor_scores"][d]), 6),
                    "char_ngram_rank": char_rank_map[d],
                    "char_ngram_cosine": round(float(char_scores[qi, d]), 6),
                })
            inventories.append(q_records)
        return inventories

    def evaluate_integrated(cfg_id: str, inventories: list[list[dict]], budget_target: int | None, k_add_target: int | None) -> dict:
        full_pools = [[r["doc_idx"] for r in qrecs] for qrecs in inventories]
        hard_pools = [[r["doc_idx"] for r in qrecs if r["eligibility_tier"] == "hard_identity_eligible"] for qrecs in inventories]
        partial_counts = [sum(1 for r in qrecs if r["eligibility_tier"] == "partial_entity_inspectable") for qrecs in inventories]

        norm10_full = [100.0 * oracle_dcg_at_k(full_pools[qi], grades[qi], 10) / g_dcg10[qi] for qi in range(n_q)]
        norm10_hard = [100.0 * oracle_dcg_at_k(hard_pools[qi], grades[qi], 10) / g_dcg10[qi] for qi in range(n_q)]
        delta_A = [norm10_full[qi] - vec_A[qi] for qi in range(n_q)]

        pool_lens = [len(p) for p in full_pools]
        underfill_queries = 0
        new_added_per_q = []
        tot_n = tot_d = guard_rec = post_rec = auth_rec = ctrl_rec = 0
        a123_rej_char_rec_rel = a123_rej_char_rec_total = 0
        dist_total = {t: 0 for t in DISTRACTOR_TAGS}
        dist_new = {t: 0 for t in DISTRACTOR_TAGS}
        l0_non_strict_count = 0

        for qi in range(n_q):
            pset = set(full_pools[qi])
            new_docs = [r for r in inventories[qi] if r["doc_idx"] not in e_sets[qi]]
            new_added_per_q.append(len(new_docs))
            if budget_target is not None:
                if len(full_pools[qi]) < budget_target:
                    underfill_queries += 1
            elif k_add_target is not None:
                if len(new_docs) < k_add_target:
                    underfill_queries += 1
            for r in inventories[qi]:
                d = r["doc_idx"]
                if "L0" in r["routes_admitted"] and not r["passes_strict_revb"]:
                    l0_non_strict_count += 1
                if tags[qi][d] in dist_total:
                    dist_total[tags[qi][d]] += 1
            for r in new_docs:
                d = r["doc_idx"]
                if r["recovered_by_char_despite_a123_reject"]:
                    a123_rej_char_rec_total += 1
                    if grades[qi][d] > 0:
                        a123_rej_char_rec_rel += 1
                if grades[qi][d] > 0:
                    tot_n += 1
                    if (qi, d) in guard_excl_pairs:
                        guard_rec += 1
                    elif (qi, d) in post_unreach_pairs:
                        post_rec += 1
                    if doc_source_type[d] == "opened_workspace_excerpt":
                        auth_rec += 1
                    else:
                        ctrl_rec += 1
                else:
                    tot_d += 1
                if tags[qi][d] in dist_new:
                    dist_new[tags[qi][d]] += 1

        subset_norm = {}
        for stype, label in (("opened_workspace_excerpt", "authentic_80"), ("controlled_contrast_fixture", "controlled_70")):
            vals = []
            for qi in range(n_q):
                all_sub = [d for d in all_docs if doc_source_type[d] == stype]
                g_sub = oracle_dcg_at_k(all_sub, grades[qi], 10)
                if g_sub > 0:
                    p_sub = [d for d in full_pools[qi] if doc_source_type[d] == stype]
                    vals.append(100.0 * oracle_dcg_at_k(p_sub, grades[qi], 10) / g_sub)
            subset_norm[label] = round(mean(vals), 4)

        strata_map = defaultdict(list)
        for qi in range(n_q):
            strata_map[query_strata[qi]].append(norm10_full[qi])

        comp_full = 0
        for qi, req_comps in comp_reqs.items():
            pset = set(full_pools[qi])
            if all(any(d in pset for d in comp) for comp in req_comps):
                comp_full += 1

        s_lens = sorted(pool_lens)
        m_full = mean(norm10_full)
        return {
            "config_id": cfg_id,
            "norm_oracle_dcg10_full_ci95": bootstrap_ci95(norm10_full),
            "norm_oracle_dcg10_hard_only_ci95": bootstrap_ci95(norm10_hard),
            "delta_vs_cell_A_pp_ci95": bootstrap_ci95(delta_A),
            "headroom_recovered_pct_of_18_48pp": round(100.0 * (m_full - mean(vec_A)) / (100.0 - mean(vec_A)), 2),
            "remaining_discovery_headroom_hd_pct": round(100.0 - m_full, 4),
            "meets_86_14_target": m_full >= 86.14,
            "delta_vs_s02a_experimental_91_55_pp": round(m_full - 91.5469, 4),
            "delta_vs_s02a_experimental_93_55_pp": round(m_full - 93.5473, 4),
            "delta_vs_s02a_experimental_93_99_pp": round(m_full - 93.9907, 4),
            "realized_pool_size_stats": {
                "mean": round(sum(pool_lens) / n_q, 3),
                "median": s_lens[n_q // 2],
                "min": s_lens[0],
                "max": s_lens[-1],
                "total_candidates_40q": sum(pool_lens),
                "total_hard_identity_eligible_40q": sum(len(p) for p in hard_pools),
                "total_partial_entity_inspectable_40q": sum(partial_counts),
                "queries_with_budget_underfill": underfill_queries,
                "mean_new_added_beyond_E": round(sum(new_added_per_q) / n_q, 3),
            },
            "new_relevant_beyond_E": tot_n,
            "new_irrelevant_beyond_E": tot_d,
            "marginal_precision_micro": round(tot_n / (tot_n + tot_d), 5) if (tot_n + tot_d) > 0 else 0.0,
            "recovered_from_s01_guard_excluded_of_24": guard_rec,
            "recovered_from_s01_posting_unreachable_of_45": post_rec,
            "recovered_by_char_despite_a123_reject_total": a123_rej_char_rec_total,
            "recovered_by_char_despite_a123_reject_relevant": a123_rej_char_rec_rel,
            "recovered_authentic_80": auth_rec,
            "recovered_controlled_70": ctrl_rec,
            "authentic_vs_controlled_norm10": subset_norm,
            "by_stratum_norm10": {k: round(mean(v), 4) for k, v in sorted(strata_map.items())},
            "complementary_q37_q40_joint_full_of_4": comp_full,
            "semantic_distractors_total": dist_total,
            "semantic_distractors_new_beyond_E": dist_new,
            "l0_docs_failing_strict_revb_audit": l0_non_strict_count,
        }

    cfg_specs = [
        ("F01_HardId_k10", "hard", 10, None, None, "F01_HardId_k10"),
        ("F01_HardId_k20", "hard", 20, None, None, "F01_HardId_k20"),
        ("F01_MultiEnt_k10", "multi", 10, None, None, "F01_MultiEnt_k10"),
        ("F01_MultiEnt_k20", "multi", 20, None, None, "F01_MultiEnt_k20"),
        ("F01_HardId_B20", "hard", None, 20, 10, "F01_HardId_k10"),
        ("F01_MultiEnt_B20", "multi", None, 20, 10, "F01_MultiEnt_k10"),
    ]

    integrated_results = {}
    integrated_inventories = {}
    for cfg_id, cmode, ka, tb, am, safety_key in cfg_specs:
        invs = build_integrated_inventory(cmode, ka, tb, am)
        res = evaluate_integrated(cfg_id, invs, tb, ka)
        res["safety_gate_key"] = safety_key
        res["passes_safety_gates"] = (
            safety_audit[safety_key]["zero_new_explicit_identity_violations_hard"]
            and safety_audit[safety_key]["zero_new_explicit_identity_violations_partial"]
            and safety_audit[safety_key]["zero_reintroduced_a2_shortening_drift"]
        )
        integrated_results[cfg_id] = res
        integrated_inventories[cfg_id] = invs
        print(
            f"F01 {cfg_id:18} | norm10={res['norm_oracle_dcg10_full_ci95'][0]:6.2f}% (hard={res['norm_oracle_dcg10_hard_only_ci95'][0]:6.2f}%) | dA={res['delta_vs_cell_A_pp_ci95'][0]:+6.2f}pp | pool={res['realized_pool_size_stats']['mean']:5.2f} (part={res['realized_pool_size_stats']['total_partial_entity_inspectable_40q']:2d}, underfill={res['realized_pool_size_stats']['queries_with_budget_underfill']:2d}) | +rel={res['new_relevant_beyond_E']:2d} (g={res['recovered_from_s01_guard_excluded_of_24']:2d},p={res['recovered_from_s01_posting_unreachable_of_45']:2d},charOverA123Rej={res['recovered_by_char_despite_a123_reject_relevant']:2d}) | safety={res['passes_safety_gates']}",
            flush=True,
        )

    # =========================================================================
    # PREREGISTERED SELECTION RULE FOR FREEZING ONE PRIMARY CPU DISCOVERY CONFIG
    # =========================================================================
    passing_all = [
        cfg_id for cfg_id, r in integrated_results.items()
        if r["passes_safety_gates"] and r["meets_86_14_target"] and parity_ok
    ]
    if not passing_all:
        raise RuntimeError("S02-A-F01 COMPOSITION FAILURE: no configuration satisfied all mandatory checks!")

    max_passing_norm = max(integrated_results[c]["norm_oracle_dcg10_full_ci95"][0] for c in passing_all)
    two_tier_passing = [c for c in passing_all if "MultiEnt" in c]
    candidates_pool = two_tier_passing if two_tier_passing else passing_all
    within_2pp = [
        c for c in candidates_pool
        if (max_passing_norm - integrated_results[c]["norm_oracle_dcg10_full_ci95"][0]) <= 2.0
    ]
    if not within_2pp:
        within_2pp = candidates_pool
    # Smallest realized candidate workload (tie-break by highest norm_oracle_dcg10)
    selected_cfg = min(
        within_2pp,
        key=lambda c: (
            integrated_results[c]["realized_pool_size_stats"]["total_candidates_40q"],
            -integrated_results[c]["norm_oracle_dcg10_full_ci95"][0],
        ),
    )

    mem_after = get_process_memory_mib()
    l0_lats_ms = [a["qps_l0_latency_us"] / 1000.0 for a in rust_aux]

    comp_report = {
        "schema": "neon.standalone.s02a_f01_composition_results.v1",
        "stage": "NEON-S02-A-F01",
        "runtime_seconds": round(time.perf_counter() - t_start, 3),
        "process_memory_mib": {"before": mem_before, "after": mem_after},
        "s02a_parity_checks": parity_checks,
        "s02a_admission_x_discovery_interaction_ci95": interactions,
        "safety_audit_104_cases": safety_audit,
        "integrated_configurations": integrated_results,
        "selection_decision": {
            "all_mandatory_checks_passed": True,
            "passing_configurations": passing_all,
            "max_passing_norm_oracle_dcg10_pct": max_passing_norm,
            "selected_primary_frozen_config": selected_cfg,
            "selected_norm_oracle_dcg10_pct": integrated_results[selected_cfg]["norm_oracle_dcg10_full_ci95"][0],
            "selected_mean_realized_pool_size": integrated_results[selected_cfg]["realized_pool_size_stats"]["mean"],
            "selection_rule_applied": "Pass all safety gates + >=86.14% target + two-tier visibility preserved + smallest realized candidate workload within 2.0 pp of max passing config",
        },
        "resource_telemetry": {
            "qps_l0_latency_ms": summarize_ms(l0_lats_ms),
            "char_ngram_index_and_latency": char_meta,
            "gpu_vram_mib": 0.0,
        },
    }

    comp_p = RES_DIR / "s02a_f01_composition_results.json"
    comp_p.write_text(json.dumps(comp_report, indent=2) + "\n", encoding="utf-8")

    # Emit Frozen Discovery Inventory for S02-B
    sel_inv_payload = {
        "schema": "neon.standalone.s02a_f01_frozen_discovery_inventory.v1",
        "frozen_config_id": selected_cfg,
        "n_queries": n_q,
        "n_docs_corpus": n_docs,
        "route_contract": {
            "L0": "Unmodified QpsIndex V2.01 (pool=256, coverage_floor=0.20)",
            "A123": "Frozen gen_a123_combined_rev_b with StrictRevB + OrigCovMode::RewriteCredit across ALL A1/A2/A3 routes",
            "CharNgram_3_5_TFIDF": "char_wb 3-5 gram sublinear TF, smooth IDF, L2 cosine, NO OrigCov, MultiEntity_AnchorInspectable (StrictRevB -> hard_identity_eligible; K>=2 verbatim non-numeric anchor + 0 conflict -> partial_entity_inspectable)",
        },
        "queries": [
            {
                "query_id": query_ids[qi],
                "primary_stratum": query_strata[qi],
                "query_text": query_texts[qi],
                "k_protected_items": s02a1_inv[qi]["k_protected_items"],
                "protected_items": rust_aux[qi]["protected_items_list"],
                "s01_e_ranked_indices": e_ranked[qi],
                "candidates": integrated_inventories[selected_cfg][qi],
            }
            for qi in range(n_q)
        ],
    }
    inv_out_p = RES_DIR / "s02a_f01_frozen_discovery_inventory.json"
    inv_out_p.write_text(json.dumps(sel_inv_payload, indent=2) + "\n", encoding="utf-8")

    # Emit Frozen Discovery Manifest
    freeze_manifest = {
        "schema": "neon.standalone.s02a_f01_frozen_discovery_manifest.v1",
        "stage": "NEON-S02-A-F01",
        "status": "DISCOVERY_FROZEN_FOR_S02_B",
        "frozen_utc": datetime.now(timezone.utc).isoformat(),
        "frozen_config_id": selected_cfg,
        "frozen_metrics_summary": integrated_results[selected_cfg],
        "route_contract": sel_inv_payload["route_contract"],
        "index_parameters": {
            "qps_fields": {"title": {"weight": 2.0, "b": 0.35, "k1_like": 0.35}, "body": {"weight": 1.0, "b": 0.75, "k1_like": 0.10}},
            "qps_maximum_query_groups": 128,
            "qps_maximum_candidate_pool": 256,
            "qps_coverage_floor": 0.20,
            "char_ngram_analyzer": "char_wb",
            "char_ngram_range": [3, 5],
            "char_ngram_sublinear_tf": True,
            "char_ngram_smooth_idf": True,
            "char_ngram_vocab_size": char_meta["vocab_size"],
            "char_ngram_sparse_index_bytes": char_meta["sparse_index_bytes"],
        },
        "artifacts": {
            "composition_results": {"path": str(comp_p), "bytes": comp_p.stat().st_size, "sha256": sha256_file(comp_p)},
            "frozen_discovery_inventory": {"path": str(inv_out_p), "bytes": inv_out_p.stat().st_size, "sha256": sha256_file(inv_out_p)},
        },
    }
    man_p = SD / "NEON-S02-A-F01-FROZEN-DISCOVERY-MANIFEST.json"
    man_p.write_text(json.dumps(freeze_manifest, indent=2) + "\n", encoding="utf-8")

    print(f"\nFROZEN PRIMARY DISCOVERY CONFIG: {selected_cfg} (normOracle@10={integrated_results[selected_cfg]['norm_oracle_dcg10_full_ci95'][0]:.2f}%, mean_pool={integrated_results[selected_cfg]['realized_pool_size_stats']['mean']:.2f})", flush=True)
    print(f"Process memory: before={mem_before}, after={mem_after}", flush=True)
    print(f"Wrote {man_p} (SHA256={sha256_file(man_p)})", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
