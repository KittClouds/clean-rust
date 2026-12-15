#!/usr/bin/env python3
"""NEON-S02-B Fixed-Inventory Ranking & Cross-Channel Calibration Evaluator.

Strictly operates over the materialized frozen discovery inventory (`F01_MultiEnt_B20`).
Zero discovery changes, zero admission changes, zero neural training, zero label usage at inference.
Refuses any validation, held_out, heldout, or witness path.
"""
from __future__ import annotations

import ctypes
import hashlib
import json
import math
import re
import time
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
SD = ROOT / "experiments" / "neon-standalone"
INST_DIR = SD / "instrument"
RES_DIR = SD / "results"
DISTRACTOR_TAGS = ("role_reversal", "contradiction", "modality_difference", "scope_difference")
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


def ensure_opened_only(path: Path) -> None:
    low = str(path).lower()
    for bad in ("validation", "held_out", "heldout", "witness", "ff-wtns"):
        if bad in low:
            raise RuntimeError(f"S02-B custody violation: refused protected path {path}")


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


def tokenize_plain(text: str) -> list[str]:
    return re.findall(r"[a-z0-9_]+", text.lower())


def content_tokens(text: str) -> list[str]:
    return [t for t in tokenize_plain(text) if t not in STOPWORDS]


def dcg_at_k(ranked: list[int], grades_row: list[int], k: int) -> float:
    s = 0.0
    for idx, d in enumerate(ranked[:k]):
        g = grades_row[d]
        if g > 0:
            s += ((1 << g) - 1) / math.log2(idx + 2.0)
    return s


def dcg_at_k_filtered(ranked: list[int], grades_row: list[int], k: int, allowed_grades: set[int]) -> float:
    s = 0.0
    for idx, d in enumerate(ranked[:k]):
        g = grades_row[d]
        if g in allowed_grades:
            s += ((1 << g) - 1) / math.log2(idx + 2.0)
    return s


def oracle_dcg_at_k(pool: list[int], grades_row: list[int], k: int, allowed_grades: set[int] | None = None) -> float:
    if allowed_grades is None:
        gs = [grades_row[d] for d in pool if grades_row[d] > 0]
    else:
        gs = [grades_row[d] for d in pool if grades_row[d] in allowed_grades]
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


def summarize_us(vals: list[float]) -> dict:
    if not vals:
        return {"count": 0, "median_us": 0.0, "p95_us": 0.0, "p99_us": 0.0, "mean_us": 0.0}
    s = sorted(vals)
    n = len(s)
    pct = lambda p: round(s[max(0, min(n - 1, int(round((n - 1) * p))))], 3)
    return {
        "count": n,
        "median_us": pct(0.50),
        "p95_us": pct(0.95),
        "p99_us": pct(0.99),
        "mean_us": round(sum(s) / n, 3),
    }


def splitmix64_shuffle(items: list[int], seed: int) -> list[int]:
    arr = list(items)
    state = seed & ((1 << 64) - 1)
    mask = (1 << 64) - 1
    for i in range(len(arr) - 1, 0, -1):
        state = (state + 0x9E3779B97F4A7C15) & mask
        z = state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & mask
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & mask
        z ^= z >> 31
        j = z % (i + 1)
        arr[i], arr[j] = arr[j], arr[i]
    return arr


def minmax_norm(vals: dict[int, float]) -> dict[int, float]:
    if not vals:
        return {}
    lo = min(vals.values())
    hi = max(vals.values())
    if hi - lo <= 1e-12:
        return {k: 0.0 for k in vals}
    return {k: (v - lo) / (hi - lo) for k, v in vals.items()}


def zscore_clip(vals: dict[int, float]) -> dict[int, float]:
    if not vals:
        return {}
    n = len(vals)
    mu = sum(vals.values()) / n
    var = sum((v - mu) ** 2 for v in vals.values()) / n
    sd = math.sqrt(var)
    if sd <= 1e-9:
        return {k: 0.0 for k in vals}
    return {k: max(-3.0, min(3.0, (v - mu) / sd)) for k, v in vals.items()}


def bigram_proximity_fraction(q_content: list[str], doc_toks: list[str], window: int = 6) -> float:
    if len(q_content) < 2:
        return 0.0
    pos_map: dict[str, list[int]] = defaultdict(list)
    for idx, t in enumerate(doc_toks):
        pos_map[t].append(idx)
    bigrams = [(q_content[i], q_content[i + 1]) for i in range(len(q_content) - 1)]
    hits = 0
    for a, b in bigrams:
        pa = pos_map.get(a)
        pb = pos_map.get(b)
        if not pa or not pb:
            continue
        found = False
        for ia in pa:
            for ib in pb:
                if abs(ia - ib) <= window:
                    found = True
                    break
            if found:
                break
        if found:
            hits += 1
    return hits / len(bigrams)


def classify_failure_axis(tag: str, stratum: str, requested_op: str, dist_is_partial: bool) -> str:
    if tag == "role_reversal" or stratum == "reversed_relational_role":
        return "predicate_direction"
    if tag == "contradiction":
        return "negation_scope"
    if tag == "modality_difference":
        return "modality"
    if tag == "scope_difference":
        return "temporal_or_operational_scope"
    if dist_is_partial or stratum == "identifier_cross_notation":
        return "entity_or_identifier_binding"
    return "missing_decision_surface_information"


def main() -> int:
    t_start = time.perf_counter()
    mem_before = get_process_memory_mib()

    corpus_p = INST_DIR / "s01_exhaustive_corpus.json"
    queries_p = INST_DIR / "s01_exhaustive_queries.json"
    qrels_p = INST_DIR / "s01_exhaustive_qrels_frozen.json"
    frozen_inv_p = RES_DIR / "s02a_f01_frozen_discovery_inventory.json"
    f01_comp_p = RES_DIR / "s02a_f01_composition_results.json"
    s01_res_p = RES_DIR / "s01_dev_campaign_results.json"

    for p in (corpus_p, queries_p, qrels_p, frozen_inv_p, f01_comp_p, s01_res_p):
        ensure_opened_only(p)

    corpus = json.loads(corpus_p.read_text(encoding="utf-8"))["docs"]
    queries = json.loads(queries_p.read_text(encoding="utf-8"))["queries"]
    qrels_file = json.loads(qrels_p.read_text(encoding="utf-8"))
    frozen_inv = json.loads(frozen_inv_p.read_text(encoding="utf-8"))
    f01_comp = json.loads(f01_comp_p.read_text(encoding="utf-8"))
    s01_res = json.loads(s01_res_p.read_text(encoding="utf-8"))

    n_docs = len(corpus)
    n_q = len(queries)
    assert n_docs == 150 and n_q == 40

    doc_id_to_idx = {d["doc_id"]: i for i, d in enumerate(corpus)}
    doc_source_type = [d["source_type"] for d in corpus]
    doc_title_toks = [tokenize_plain(d["title"]) for d in corpus]
    doc_full_toks = [tokenize_plain(f"{d['title']} {d['text']}") for d in corpus]
    doc_title_sets = [set(t) for t in doc_title_toks]
    doc_full_sets = [set(t) for t in doc_full_toks]

    # Corpus IDF over the 150 docs (pure corpus stats, zero labels)
    df = Counter()
    for s in doc_full_sets:
        for t in s:
            df[t] += 1
    idf = {t: math.log((n_docs + 1.0) / (c + 1.0)) + 1.0 for t, c in df.items()}

    query_ids = [q["query_id"] for q in queries]
    query_strata = [q["primary_stratum"] for q in queries]
    query_ops = [q["requested_operation"] for q in queries]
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
    g_dcg = {k: [oracle_dcg_at_k(all_docs, grades[qi], k) for qi in range(n_q)] for k in (5, 10, 20, 100)}
    g_hi_dcg10 = [oracle_dcg_at_k(all_docs, grades[qi], 10, {2, 3}) for qi in range(n_q)]
    g_lo_dcg10 = [oracle_dcg_at_k(all_docs, grades[qi], 10, {1}) for qi in range(n_q)]

    # Recompute exact S02-B target from frozen inputs
    s01_nat10 = s01_res["exhaustive_instrument"]["factorial_headroom_at_10"]
    s01_e_norm_ref = round(s01_nat10["norm_realized_e"] * (100.0 if s01_nat10["norm_realized_e"] <= 1.0 else 1.0), 4)
    frozen_oracle_norm = f01_comp["integrated_configurations"][frozen_inv["frozen_config_id"]]["norm_oracle_dcg10_full_ci95"][0]
    hr_pp = round(frozen_oracle_norm - s01_e_norm_ref, 4)
    delta_target_pp = round(hr_pp / 3.0, 4)
    q_target_pct = round(s01_e_norm_ref + delta_target_pp, 4)

    # =========================================================================
    # EXECUTE ALL RANKING ARMS OVER THE EXACT MATERIALIZED FROZEN INVENTORY
    # =========================================================================
    fixed_pools: list[list[int]] = []
    cand_meta_by_q: list[dict[int, dict]] = []
    for qrow in frozen_inv["queries"]:
        cands = qrow["candidates"]
        fixed_pools.append([c["doc_idx"] for c in cands])
        cand_meta_by_q.append({c["doc_idx"]: c for c in cands})

    def sort_with_tiebreak(qi: int, score_map: dict[int, float]) -> list[int]:
        cm = cand_meta_by_q[qi]
        return sorted(
            fixed_pools[qi],
            key=lambda d: (
                -score_map[d],
                0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1,
                d,
            ),
        )

    arm_rankings: dict[str, list[list[int]]] = {}
    arm_lats_us: dict[str, list[float]] = defaultdict(list)

    # 0. B0_Orig_S01_Realized (original S01 output, preserved separately)
    arm_rankings["B0_Orig_S01_Realized"] = [list(qrow["s01_e_ranked_indices"]) for qrow in frozen_inv["queries"]]
    arm_lats_us["B0_Orig_S01_Realized"] = [0.0] * n_q

    # 1. B0_FixedPool_S01_Tail
    b0_fp = []
    for qi, qrow in enumerate(frozen_inv["queries"]):
        t0 = time.perf_counter()
        cm = cand_meta_by_q[qi]
        in_e = sorted([d for d in fixed_pools[qi] if cm[d]["e_rank"] is not None], key=lambda d: cm[d]["e_rank"])
        not_e = sorted([d for d in fixed_pools[qi] if cm[d]["e_rank"] is None])
        b0_fp.append(in_e + not_e)
        arm_lats_us["B0_FixedPool_S01_Tail"].append((time.perf_counter() - t0) * 1e6)
    arm_rankings["B0_FixedPool_S01_Tail"] = b0_fp

    # 2. B1_CharNgram
    b1 = []
    for qi in range(n_q):
        t0 = time.perf_counter()
        cm = cand_meta_by_q[qi]
        b1.append(sort_with_tiebreak(qi, {d: float(cm[d]["char_ngram_cosine"]) for d in fixed_pools[qi]}))
        arm_lats_us["B1_CharNgram"].append((time.perf_counter() - t0) * 1e6)
    arm_rankings["B1_CharNgram"] = b1

    # 3. B2_BM25F_FullPool & B2b_BM25F_DefaultFloor
    b2, b2b = [], []
    for qi in range(n_q):
        cm = cand_meta_by_q[qi]
        t0 = time.perf_counter()
        b2.append(sort_with_tiebreak(qi, {d: float(cm[d]["bm25f_fullpool_zero_floor_score"]) for d in fixed_pools[qi]}))
        arm_lats_us["B2_BM25F_FullPool"].append((time.perf_counter() - t0) * 1e6)
        t1 = time.perf_counter()
        b2b.append(sort_with_tiebreak(qi, {d: float(cm[d]["bm25f_default_floor_score"]) for d in fixed_pools[qi]}))
        arm_lats_us["B2b_BM25F_DefaultFloor"].append((time.perf_counter() - t1) * 1e6)
    arm_rankings["B2_BM25F_FullPool"] = b2
    arm_rankings["B2b_BM25F_DefaultFloor"] = b2b

    # 4. B3_RRF_3Way & B3b_RRF_E_Char
    b3, b3b = [], []
    for qi in range(n_q):
        cm = cand_meta_by_q[qi]
        pool = fixed_pools[qi]
        t0 = time.perf_counter()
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
        b3.append(sort_with_tiebreak(qi, sc3))
        arm_lats_us["B3_RRF_3Way"].append((time.perf_counter() - t0) * 1e6)

        t1 = time.perf_counter()
        e_sub = sorted([d for d in pool if cm[d]["e_rank"] is not None], key=lambda d: cm[d]["e_rank"])
        r_e = {d: i + 1 for i, d in enumerate(e_sub)}
        sc2 = {
            d: (1.0 / (60.0 + r_e[d]) if d in r_e else 0.0) + (1.0 / (60.0 + r_c[d]))
            for d in pool
        }
        b3b.append(sort_with_tiebreak(qi, sc2))
        arm_lats_us["B3b_RRF_E_Char"].append((time.perf_counter() - t1) * 1e6)
    arm_rankings["B3_RRF_3Way"] = b3
    arm_rankings["B3b_RRF_E_Char"] = b3b

    # 5. B4_MinMax_Equal & B4b_ZScore_Equal
    b4, b4b = [], []
    for qi in range(n_q):
        cm = cand_meta_by_q[qi]
        pool = fixed_pools[qi]
        t0 = time.perf_counter()
        bm_raw = {d: float(cm[d]["bm25f_fullpool_zero_floor_score"]) for d in pool}
        ch_raw = {d: float(cm[d]["char_ngram_cosine"]) for d in pool}
        bm_mm = minmax_norm(bm_raw)
        ch_mm = minmax_norm(ch_raw)
        b4.append(sort_with_tiebreak(qi, {d: 0.50 * bm_mm[d] + 0.50 * ch_mm[d] for d in pool}))
        arm_lats_us["B4_MinMax_Equal"].append((time.perf_counter() - t0) * 1e6)

        t1 = time.perf_counter()
        bm_z = zscore_clip(bm_raw)
        ch_z = zscore_clip(ch_raw)
        b4b.append(sort_with_tiebreak(qi, {d: 0.50 * bm_z[d] + 0.50 * ch_z[d] for d in pool}))
        arm_lats_us["B4b_ZScore_Equal"].append((time.perf_counter() - t1) * 1e6)
    arm_rankings["B4_MinMax_Equal"] = b4
    arm_rankings["B4b_ZScore_Equal"] = b4b

    # 6. B5_DetLexStruct
    b5 = []
    for qi in range(n_q):
        cm = cand_meta_by_q[qi]
        pool = fixed_pools[qi]
        t0 = time.perf_counter()
        bm_mm = minmax_norm({d: float(cm[d]["bm25f_fullpool_zero_floor_score"]) for d in pool})
        ch_mm = minmax_norm({d: float(cm[d]["char_ngram_cosine"]) for d in pool})
        q_ct = content_tokens(queries[qi]["query_text"])
        q_ct_uniq = list(dict.fromkeys(q_ct))
        q_idf_sum = sum(idf.get(t, math.log(n_docs + 1.0) + 1.0) for t in q_ct_uniq)
        sc5 = {}
        for d in pool:
            if q_idf_sum > 0.0:
                idf_cov = sum(idf.get(t, math.log(n_docs + 1.0) + 1.0) for t in q_ct_uniq if t in doc_full_sets[d]) / q_idf_sum
                title_cov = sum(idf.get(t, math.log(n_docs + 1.0) + 1.0) for t in q_ct_uniq if t in doc_title_sets[d]) / q_idf_sum
            else:
                idf_cov = 0.0
                title_cov = 0.0
            bg_prox = bigram_proximity_fraction(q_ct, doc_full_toks[d], window=6)
            hard_bonus = 1.0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 0.0
            sc5[d] = (
                0.30 * bm_mm[d]
                + 0.30 * ch_mm[d]
                + 0.15 * idf_cov
                + 0.10 * bg_prox
                + 0.05 * title_cov
                + 0.10 * hard_bonus
            )
        b5.append(sort_with_tiebreak(qi, sc5))
        arm_lats_us["B5_DetLexStruct"].append((time.perf_counter() - t0) * 1e6)
    arm_rankings["B5_DetLexStruct"] = b5

    # 7. B6_Random_Control (single seed + 100-trial exact expectation)
    b6_single = []
    b6_trials_norm10 = [[0.0] * n_q for _ in range(100)]
    for qi in range(n_q):
        t0 = time.perf_counter()
        p0 = splitmix64_shuffle(fixed_pools[qi], 20261124 + qi * 1009)
        b6_single.append(p0)
        arm_lats_us["B6_Random_SingleSeed"].append((time.perf_counter() - t0) * 1e6)
        for tr in range(100):
            ptr = splitmix64_shuffle(fixed_pools[qi], 20261124 + tr * 100003 + qi * 1009)
            b6_trials_norm10[tr][qi] = 100.0 * dcg_at_k(ptr, grades[qi], 10) / g_dcg[10][qi]
    arm_rankings["B6_Random_SingleSeed"] = b6_single
    b6_100mean_per_q = [sum(b6_trials_norm10[tr][qi] for tr in range(100)) / 100.0 for qi in range(n_q)]

    # 8. Oracle_FixedPool
    oracle_fp = []
    for qi in range(n_q):
        oracle_fp.append(sorted(fixed_pools[qi], key=lambda d: (-grades[qi][d], d)))
    arm_rankings["Oracle_FixedPool"] = oracle_fp

    # =========================================================================
    # FIXED-INVENTORY PARITY RECEIPT (MANDATORY)
    # =========================================================================
    fixed_pool_arms = [
        "B0_FixedPool_S01_Tail",
        "B1_CharNgram",
        "B2_BM25F_FullPool",
        "B2b_BM25F_DefaultFloor",
        "B3_RRF_3Way",
        "B3b_RRF_E_Char",
        "B4_MinMax_Equal",
        "B4b_ZScore_Equal",
        "B5_DetLexStruct",
        "B6_Random_SingleSeed",
        "Oracle_FixedPool",
    ]
    parity_mismatches = 0
    for arm in fixed_pool_arms:
        for qi in range(n_q):
            if set(arm_rankings[arm][qi]) != set(fixed_pools[qi]) or len(arm_rankings[arm][qi]) != len(fixed_pools[qi]):
                parity_mismatches += 1
    parity_receipt = {
        "frozen_config_id": frozen_inv["frozen_config_id"],
        "n_queries_checked": n_q,
        "fixed_pool_arms_checked": fixed_pool_arms,
        "total_candidate_set_mismatches": parity_mismatches,
        "all_fixed_pool_arms_identical_inventory": parity_mismatches == 0,
    }
    assert parity_mismatches == 0, f"Fixed-inventory parity violation: {parity_mismatches}"

    # =========================================================================
    # COMPREHENSIVE EVALUATION ACROSS ALL ARMS
    # =========================================================================
    b0_orig_norm10 = [100.0 * dcg_at_k(arm_rankings["B0_Orig_S01_Realized"][qi], grades[qi], 10) / g_dcg[10][qi] for qi in range(n_q)]
    b0_fp_norm10 = [100.0 * dcg_at_k(arm_rankings["B0_FixedPool_S01_Tail"][qi], grades[qi], 10) / g_dcg[10][qi] for qi in range(n_q)]

    def eval_arm(arm_name: str, rankings: list[list[int]]) -> tuple[dict, list[float]]:
        dcg_raw = {k: [dcg_at_k(rankings[qi], grades[qi], k) for qi in range(n_q)] for k in (5, 10, 20, 100)}
        ndcg = {k: [100.0 * dcg_raw[k][qi] / g_dcg[k][qi] for qi in range(n_q)] for k in (5, 10, 20, 100)}
        norm10 = ndcg[10]

        # High-relevance (grade >= 2) vs peripheral (grade == 1)
        hi_ndcg10, lo_ndcg10 = [], []
        hi_hits10 = lo_hits10 = 0
        hi_total_in_pool = lo_total_in_pool = 0
        hit1 = hit5 = hit10 = 0
        hi_hit10 = 0
        partial_in_top10 = 0
        partial_in_top10_rel = 0
        partial_in_top10_irr = 0
        non_strict_in_top10_from_new = 0
        dist_top10 = {t: 0 for t in DISTRACTOR_TAGS}
        dist_top10_irr = {t: 0 for t in DISTRACTOR_TAGS}
        contradiction_top10_rel = 0
        contradiction_top10_irr = 0
        new_cand_promoted_top10 = 0
        new_cand_promoted_top10_rel = 0
        wins_vs_b0 = ties_vs_b0 = losses_vs_b0 = 0
        rank_displacements = []

        b0_orig = arm_rankings["B0_Orig_S01_Realized"]
        for qi in range(n_q):
            rk = rankings[qi]
            top10 = rk[:10]
            cm = cand_meta_by_q[qi]

            if any(grades[qi][d] > 0 for d in rk[:1]):
                hit1 += 1
            if any(grades[qi][d] > 0 for d in rk[:5]):
                hit5 += 1
            if any(grades[qi][d] > 0 for d in top10):
                hit10 += 1
            if any(grades[qi][d] >= 2 for d in top10):
                hi_hit10 += 1

            if g_hi_dcg10[qi] > 0:
                hi_ndcg10.append(100.0 * dcg_at_k_filtered(rk, grades[qi], 10, {2, 3}) / g_hi_dcg10[qi])
            if g_lo_dcg10[qi] > 0:
                lo_ndcg10.append(100.0 * dcg_at_k_filtered(rk, grades[qi], 10, {1}) / g_lo_dcg10[qi])

            for d in fixed_pools[qi]:
                if grades[qi][d] >= 2:
                    hi_total_in_pool += 1
                elif grades[qi][d] == 1:
                    lo_total_in_pool += 1

            for d in top10:
                g = grades[qi][d]
                if g >= 2:
                    hi_hits10 += 1
                elif g == 1:
                    lo_hits10 += 1
                if d in cm:
                    if cm[d]["eligibility_tier"] == "partial_entity_inspectable":
                        partial_in_top10 += 1
                        if g > 0:
                            partial_in_top10_rel += 1
                        else:
                            partial_in_top10_irr += 1
                    if cm[d]["e_rank"] is None:
                        new_cand_promoted_top10 += 1
                        if g > 0:
                            new_cand_promoted_top10_rel += 1
                        if not cm[d]["passes_strict_revb"] and cm[d]["eligibility_tier"] == "hard_identity_eligible":
                            non_strict_in_top10_from_new += 1
                t = tags[qi][d]
                if t in dist_top10:
                    dist_top10[t] += 1
                    if g == 0:
                        dist_top10_irr[t] += 1
                if t == "contradiction":
                    if g > 0:
                        contradiction_top10_rel += 1
                    else:
                        contradiction_top10_irr += 1

            diff = norm10[qi] - b0_orig_norm10[qi]
            if diff > 1e-6:
                wins_vs_b0 += 1
            elif diff < -1e-6:
                losses_vs_b0 += 1
            else:
                ties_vs_b0 += 1

            # Rank displacement for shared top-10 docs vs B0_Orig
            b0_pos = {d: i + 1 for i, d in enumerate(b0_orig[qi])}
            for i, d in enumerate(top10):
                if d in b0_pos:
                    rank_displacements.append(abs((i + 1) - b0_pos[d]))

        # Authentic 80 vs Controlled 70
        sub_res = {}
        for stype, lbl in (("opened_workspace_excerpt", "authentic_80"), ("controlled_contrast_fixture", "controlled_70")):
            vals = []
            for qi in range(n_q):
                g_sub = oracle_dcg_at_k([d for d in all_docs if doc_source_type[d] == stype], grades[qi], 10)
                if g_sub > 0:
                    rk_sub = [d for d in rankings[qi][:10] if doc_source_type[d] == stype]
                    # Compute DCG@10 contribution from subset docs at their actual top-10 positions
                    s_sub = sum(
                        ((1 << grades[qi][d]) - 1) / math.log2(idx + 2.0)
                        for idx, d in enumerate(rankings[qi][:10])
                        if doc_source_type[d] == stype and grades[qi][d] > 0
                    )
                    vals.append(100.0 * s_sub / g_sub)
            sub_res[lbl] = round(sum(vals) / len(vals), 4)

        strata_map = defaultdict(list)
        for qi in range(n_q):
            strata_map[query_strata[qi]].append(norm10[qi])

        # Complementary Q37-Q40 at top-10
        comp_full10 = 0
        comp_cov10 = 0.0
        for qi, req_comps in comp_reqs.items():
            t10 = set(rankings[qi][:10])
            sat = sum(1 for comp in req_comps if any(d in t10 for d in comp))
            comp_cov10 += sat / len(req_comps)
            if sat == len(req_comps):
                comp_full10 += 1

        d_vs_b0_orig = [norm10[qi] - b0_orig_norm10[qi] for qi in range(n_q)]
        d_vs_b0_fp = [norm10[qi] - b0_fp_norm10[qi] for qi in range(n_q)]
        d_vs_b6 = [norm10[qi] - b6_100mean_per_q[qi] for qi in range(n_q)]
        mean_norm10 = sum(norm10) / n_q

        out = {
            "arm_name": arm_name,
            "norm_realized_dcg10_ci95": bootstrap_ci95(norm10),
            "delta_vs_B0_Orig_S01_pp_ci95": bootstrap_ci95(d_vs_b0_orig),
            "delta_vs_B0_FixedPool_pp_ci95": bootstrap_ci95(d_vs_b0_fp),
            "delta_vs_B6_Random100_pp_ci95": bootstrap_ci95(d_vs_b6),
            "fraction_of_HR_23_35pp_recovered_pct": round(100.0 * (mean_norm10 - s01_e_norm_ref) / hr_pp, 2),
            "meets_one_third_HR_target_77_21pct": mean_norm10 >= q_target_pct,
            "raw_mean_dcg": {f"at_{k}": round(sum(dcg_raw[k]) / n_q, 4) for k in (5, 10, 20, 100)},
            "mean_ndcg_pct": {f"at_{k}": round(sum(ndcg[k]) / n_q, 4) for k in (5, 10, 20, 100)},
            "hit_rates": {
                "hit_at_1": round(hit1 / n_q, 4),
                "hit_at_5": round(hit5 / n_q, 4),
                "hit_at_10": round(hit10 / n_q, 4),
                "high_rel_grade_ge2_hit_at_10": round(hi_hit10 / n_q, 4),
            },
            "grade_stratified_at_10": {
                "high_rel_grade_ge2_ndcg10_pct": round(sum(hi_ndcg10) / len(hi_ndcg10), 4),
                "high_rel_active_queries": len(hi_ndcg10),
                "high_rel_hits_in_top10": hi_hits10,
                "high_rel_available_in_frozen_pool": hi_total_in_pool,
                "peripheral_grade_1_ndcg10_pct": round(sum(lo_ndcg10) / len(lo_ndcg10), 4),
                "peripheral_active_queries": len(lo_ndcg10),
                "peripheral_hits_in_top10": lo_hits10,
                "peripheral_available_in_frozen_pool": lo_total_in_pool,
            },
            "authentic_vs_controlled_top10_contribution_pct": sub_res,
            "by_stratum_norm_dcg10_pct": {k: round(sum(v) / len(v), 4) for k, v in sorted(strata_map.items())},
            "pairwise_vs_B0_Orig_S01": {"wins": wins_vs_b0, "ties": ties_vs_b0, "losses": losses_vs_b0},
            "mean_abs_rank_displacement_shared_top10": round(sum(rank_displacements) / len(rank_displacements), 3) if rank_displacements else 0.0,
            "candidate_utilization_top10": {
                "new_frozen_candidates_promoted_to_top10": new_cand_promoted_top10,
                "new_frozen_candidates_promoted_to_top10_relevant": new_cand_promoted_top10_rel,
                "partial_entity_in_top10_total": partial_in_top10,
                "partial_entity_in_top10_relevant": partial_in_top10_rel,
                "partial_entity_in_top10_irrelevant": partial_in_top10_irr,
                "new_hard_identity_violations_in_top10": non_strict_in_top10_from_new,
            },
            "semantic_intrusions_top10": {
                "all_by_tag": dist_top10,
                "irrelevant_grade0_by_tag": dist_top10_irr,
                "total_irrelevant_semantic_distractors_top10": sum(dist_top10_irr.values()),
                "contradiction_split": {
                    "relevant_grade_gt0": contradiction_top10_rel,
                    "irrelevant_grade0": contradiction_top10_irr,
                },
            },
            "complementary_q37_q40_at_10": {
                "joint_full_of_4": comp_full10,
                "mean_component_coverage": round(comp_cov10 / len(comp_reqs), 4),
            },
            "ranking_latency_us": summarize_us(arm_lats_us.get(arm_name, [])),
        }
        return out, norm10

    arm_order = [
        "B0_Orig_S01_Realized",
        "B0_FixedPool_S01_Tail",
        "B1_CharNgram",
        "B2_BM25F_FullPool",
        "B2b_BM25F_DefaultFloor",
        "B3_RRF_3Way",
        "B3b_RRF_E_Char",
        "B4_MinMax_Equal",
        "B4b_ZScore_Equal",
        "B5_DetLexStruct",
        "B6_Random_SingleSeed",
        "Oracle_FixedPool",
    ]

    arm_summaries = {}
    arm_norm10_vecs = {}
    for arm in arm_order:
        res, vec = eval_arm(arm, arm_rankings[arm])
        arm_summaries[arm] = res
        arm_norm10_vecs[arm] = vec

    # Add 100-trial random expectation summary explicitly
    b6_100_ci = bootstrap_ci95(b6_100mean_per_q)

    # Identify best executable deterministic arm (excluding Oracle & Random)
    exec_arms = [
        "B1_CharNgram",
        "B2_BM25F_FullPool",
        "B2b_BM25F_DefaultFloor",
        "B3_RRF_3Way",
        "B3b_RRF_E_Char",
        "B4_MinMax_Equal",
        "B4b_ZScore_Equal",
        "B5_DetLexStruct",
    ]
    best_arm = max(exec_arms, key=lambda a: arm_summaries[a]["norm_realized_dcg10_ci95"][0])

    # =========================================================================
    # RESIDUAL SEMANTIC FAILURE LEDGER ON BEST DETERMINISTIC ARM (S02-D TRIGGER)
    # =========================================================================
    best_rankings = arm_rankings[best_arm]
    failure_entries = []
    axis_counts = Counter()
    stratum_fail_counts = Counter()
    queries_with_visible_semantic_inversion = 0

    for qi in range(n_q):
        rk = best_rankings[qi]
        pos_map = {d: i + 1 for i, d in enumerate(rk)}
        cm = cand_meta_by_q[qi]

        vis_rel = [d for d in rk if grades[qi][d] > 0]
        vis_sem_dist = [
            d for d in rk
            if grades[qi][d] == 0 and (tags[qi][d] in DISTRACTOR_TAGS or query_strata[qi] in ("high_overlap_distractor", "reversed_relational_role", "polarity_modality"))
        ]
        # Specifically track semantic distractors that outrank a visible relevant doc inside top-10
        q_inversions = []
        for dist_d in vis_sem_dist:
            dist_pos = pos_map[dist_d]
            if dist_pos > 10:
                continue
            tag = tags[qi][dist_d]
            # Only count genuine tagged semantic distractors OR high-overlap distractors outranking a higher-grade relevant doc
            if tag not in DISTRACTOR_TAGS and query_strata[qi] != "high_overlap_distractor":
                continue
            outranked_rels = [
                {
                    "doc_id": corpus[rd]["doc_id"],
                    "grade": grades[qi][rd],
                    "rank": pos_map[rd],
                    "relation_tag": tags[qi][rd],
                }
                for rd in vis_rel
                if pos_map[rd] > dist_pos
            ]
            if outranked_rels:
                axis = classify_failure_axis(
                    tag,
                    query_strata[qi],
                    query_ops[qi],
                    cm[dist_d]["eligibility_tier"] == "partial_entity_inspectable",
                )
                axis_counts[axis] += 1
                q_inversions.append({
                    "distractor_doc_id": corpus[dist_d]["doc_id"],
                    "distractor_rank": dist_pos,
                    "distractor_tag": tag,
                    "distractor_tier": cm[dist_d]["eligibility_tier"],
                    "distractor_bm25f": cm[dist_d]["bm25f_fullpool_zero_floor_score"],
                    "distractor_char_cos": cm[dist_d]["char_ngram_cosine"],
                    "failure_axis": axis,
                    "outranked_visible_relevant_docs": outranked_rels,
                })

        if q_inversions:
            queries_with_visible_semantic_inversion += 1
            stratum_fail_counts[query_strata[qi]] += 1
            failure_entries.append({
                "query_id": query_ids[qi],
                "primary_stratum": query_strata[qi],
                "requested_operation": query_ops[qi],
                "query_text": queries[qi]["query_text"],
                "best_arm_norm_dcg10_pct": round(arm_norm10_vecs[best_arm][qi], 4),
                "oracle_fixed_pool_norm_dcg10_pct": round(arm_norm10_vecs["Oracle_FixedPool"][qi], 4),
                "residual_ranking_gap_pp": round(arm_norm10_vecs["Oracle_FixedPool"][qi] - arm_norm10_vecs[best_arm][qi], 4),
                "inversions": q_inversions,
            })

    sem_ledger = {
        "schema": "neon.standalone.s02b_semantic_failure_ledger.v1",
        "stage": "NEON-S02-B",
        "analyzed_arm": best_arm,
        "queries_with_visible_semantic_inversion": queries_with_visible_semantic_inversion,
        "total_visible_semantic_inversions_in_top10": sum(axis_counts.values()),
        "inversions_by_failure_axis": dict(sorted(axis_counts.items())),
        "affected_queries_by_stratum": dict(sorted(stratum_fail_counts.items())),
        "s02d_conditional_trigger_assessment": {
            "residual_ranking_headroom_after_best_s02b_pp": round(frozen_oracle_norm - arm_summaries[best_arm]["norm_realized_dcg10_ci95"][0], 4),
            "visible_semantic_inversions_persist": queries_with_visible_semantic_inversion > 0,
            "recommended_next_branch": "NEON-S02-D (Relational Semantic Discrimination over Frozen Inventory) pending owner authorization",
        },
        "query_failure_records": failure_entries,
    }
    ledger_p = RES_DIR / "s02b_semantic_failure_ledger.json"
    ledger_p.write_text(json.dumps(sem_ledger, indent=2) + "\n", encoding="utf-8")

    # Per-query comparison table across key arms
    per_query_table = []
    for qi in range(n_q):
        per_query_table.append({
            "query_id": query_ids[qi],
            "primary_stratum": query_strata[qi],
            "requested_operation": query_ops[qi],
            "frozen_pool_size": len(fixed_pools[qi]),
            "B0_Orig_S01": round(arm_norm10_vecs["B0_Orig_S01_Realized"][qi], 4),
            "B0_FixedPool": round(arm_norm10_vecs["B0_FixedPool_S01_Tail"][qi], 4),
            "B1_CharNgram": round(arm_norm10_vecs["B1_CharNgram"][qi], 4),
            "B2_BM25F_FullPool": round(arm_norm10_vecs["B2_BM25F_FullPool"][qi], 4),
            "B3_RRF_3Way": round(arm_norm10_vecs["B3_RRF_3Way"][qi], 4),
            "B4_MinMax_Equal": round(arm_norm10_vecs["B4_MinMax_Equal"][qi], 4),
            "B5_DetLexStruct": round(arm_norm10_vecs["B5_DetLexStruct"][qi], 4),
            "B6_Random_100Mean": round(b6_100mean_per_q[qi], 4),
            "Oracle_FixedPool": round(arm_norm10_vecs["Oracle_FixedPool"][qi], 4),
        })

    mem_after = get_process_memory_mib()
    # End-to-end discovery + ranking median latency (L0 + CharNgram + ranking arm)
    disc_med_ms = (
        f01_comp["resource_telemetry"]["qps_l0_latency_ms"]["median_ms"]
        + f01_comp["resource_telemetry"]["char_ngram_index_and_latency"]["query_latency_ms"]["median_ms"]
    )
    end_to_end_lat = {
        arm: round(disc_med_ms + arm_summaries[arm]["ranking_latency_us"]["median_us"] / 1000.0, 4)
        for arm in exec_arms
    }

    report = {
        "schema": "neon.standalone.s02b_ranking_results.v1",
        "stage": "NEON-S02-B",
        "runtime_seconds": round(time.perf_counter() - t_start, 3),
        "process_memory_mib": {"before": mem_before, "after": mem_after},
        "preregistered_target": {
            "frozen_config_id": frozen_inv["frozen_config_id"],
            "s01_realized_reference_pct": s01_e_norm_ref,
            "frozen_pool_oracle_pct": frozen_oracle_norm,
            "fixed_pool_ranking_headroom_HR_pp": hr_pp,
            "required_one_third_recovery_pp": delta_target_pp,
            "target_norm_realized_dcg10_pct": q_target_pct,
        },
        "fixed_inventory_parity_receipt": parity_receipt,
        "best_executable_arm": best_arm,
        "b6_random_100_trial_expectation_norm10_ci95": b6_100_ci,
        "arm_summaries": arm_summaries,
        "end_to_end_discovery_plus_ranking_median_ms": end_to_end_lat,
        "per_query_norm_dcg10": per_query_table,
    }
    out_p = RES_DIR / "s02b_ranking_results.json"
    out_p.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    print(f"=== NEON-S02-B FIXED-INVENTORY RANKING SUMMARY (Target >= {q_target_pct:.2f}%, +7.78pp over B0_Orig {s01_e_norm_ref:.2f}%) ===", flush=True)
    for arm in arm_order:
        r = arm_summaries[arm]
        n10 = r["norm_realized_dcg10_ci95"]
        d0 = r["delta_vs_B0_Orig_S01_pp_ci95"]
        hi = r["grade_stratified_at_10"]["high_rel_grade_ge2_ndcg10_pct"]
        lo = r["grade_stratified_at_10"]["peripheral_grade_1_ndcg10_pct"]
        sdist = r["semantic_intrusions_top10"]["total_irrelevant_semantic_distractors_top10"]
        dt = r["semantic_intrusions_top10"]["irrelevant_grade0_by_tag"]
        wtl = r["pairwise_vs_B0_Orig_S01"]
        print(
            f"{arm:24} | norm10={n10[0]:6.2f}% [{n10[1]:5.2f},{n10[2]:5.2f}] | dB0={d0[0]:+6.2f} [{d0[1]:+5.2f},{d0[2]:+5.2f}] ({r['fraction_of_HR_23_35pp_recovered_pct']:5.1f}% HR) | G>=2={hi:5.2f}% G1={lo:5.2f}% | W/T/L={wtl['wins']:2d}/{wtl['ties']:2d}/{wtl['losses']:2d} | irrSemDist={sdist:2d} {dt} | lat={r['ranking_latency_us']['median_us']:6.1f}us",
            flush=True,
        )
    print(f"B6_Random_100TrialMean   | norm10={b6_100_ci[0]:6.2f}% [{b6_100_ci[1]:5.2f},{b6_100_ci[2]:5.2f}]", flush=True)
    print(f"Best arm: {best_arm} | Visible semantic inversions: {queries_with_visible_semantic_inversion} queries, {sum(axis_counts.values())} inversions | axes={dict(axis_counts)}", flush=True)
    print(f"Process memory: before={mem_before}, after={mem_after}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
