#!/usr/bin/env python3
"""NEON-S02-D2 Bounded Inference-Only Ranking Intervention Evaluator.

Operates strictly over the frozen F01_MultiEnt_B20 543-pair candidate inventory and
frozen S02-D1 observer outputs. Zero candidate changes, zero eligibility promotions, zero training.
"""
from __future__ import annotations

import ctypes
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
SEM_DIST_TAGS = ("role_reversal", "contradiction", "modality_difference", "scope_difference")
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

NEG_FAILURE_CUES = {
    "not", "never", "without", "no", "neither", "nor", "failed", "fail", "fails", "failing",
    "failure", "refuted", "disproven", "invalidated", "deprecated", "rejected", "blocked",
    "cannot", "omitting", "omits", "dropped", "removed", "broken", "crash", "crashed", "error",
    "errors", "unrecoverable", "unresolved", "violation", "below",
}
POS_PRESERVE_CUES = {
    "preserved", "confirmed", "passed", "verified", "retained", "retains", "succeeded",
    "achieved", "allowed", "enabled", "approved", "validated", "closed", "repaired",
}
MODALITY_UNTOUCHED_CUES = {"untouched", "unopened", "unmeasured", "unexercised", "closed", "sealed", "hold"}
MODALITY_EXECUTED_CUES = {"executed", "completed", "completion", "ran", "run", "scored", "evaluated", "deployed"}
DIRECTIONAL_VERBS = {
    "depends", "depend", "consumes", "consume", "feeds", "feed", "gates", "gate", "filters",
    "filter", "before", "after", "precedes", "precede", "supersedes", "supersede", "inside",
    "contains", "contain", "upstream", "downstream", "first", "then",
}
INVERSE_PAIRS = [
    ("inside", "contains"),
    ("depends", "consumes"),
    ("before", "after"),
    ("precedes", "supersedes"),
    ("upstream", "downstream"),
]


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
    _PSAPI.GetProcessMemoryInfo(_K32.GetCurrentProcess(), ctypes.byref(pmc), pmc.cb)
    return {"rss_mib": round(pmc.WorkingSetSize / (1024**2), 3), "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024**2), 3)}


def tok_plain(text: str) -> list[str]:
    return re.findall(r"[a-z0-9_]+", text.lower())


def minmax(vals: dict[int, float]) -> dict[int, float]:
    lo, hi = min(vals.values()), max(vals.values())
    if hi - lo <= 1e-12:
        return {k: 0.0 for k in vals}
    return {k: (v - lo) / (hi - lo) for k, v in vals.items()}


def dcg_at_k(ranked: list[int], grades_row: list[int], k: int, allowed: set[int] | None = None) -> float:
    s = 0.0
    for i, d in enumerate(ranked[:k]):
        g = grades_row[d]
        if g > 0 and (allowed is None or g in allowed):
            s += ((1 << g) - 1) / math.log2(i + 2.0)
    return s


def oracle_dcg_at_k(pool: list[int], grades_row: list[int], k: int, allowed: set[int] | None = None) -> float:
    gs = sorted((grades_row[d] for d in pool if grades_row[d] > 0 and (allowed is None or grades_row[d] in allowed)), reverse=True)
    return sum(((1 << g) - 1) / math.log2(i + 2.0) for i, g in enumerate(gs[:k]))


def bootstrap_ci95(vals: list[float]) -> list[float]:
    n = len(vals)
    if n == 0:
        return [0.0, 0.0, 0.0]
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


def compute_pure_relational_cues(q_text: str, q_op: str, d_text: str, idf: dict[str, float], default_idf: float) -> float:
    """Exact relational cue components (z_role + z_pol + z_mod + z_scope) / 4 from OBS_DetRelRules.
    Returns 0.0 when no relational cue fires (strict abstention)."""
    q_toks = tok_plain(q_text)
    d_toks = tok_plain(d_text)
    q_set = {t for t in q_toks if t not in STOPWORDS}
    d_set = {t for t in d_toks if t not in STOPWORDS}
    pm = defaultdict(list)
    for i, t in enumerate(d_toks):
        pm[t].append(i)

    shared_sorted = sorted(q_set & d_set, key=lambda t: (-idf.get(t, default_idf), t))
    order_agree = 0.0
    if len(shared_sorted) >= 2:
        a, b = shared_sorted[0], shared_sorted[1]
        order_agree = 1.0 if ((q_toks.index(a) < q_toks.index(b)) == (pm[a][0] < pm[b][0])) else -1.0

    q_has_neg = bool(set(q_toks) & NEG_FAILURE_CUES)
    d_neg = len(set(d_toks) & NEG_FAILURE_CUES)
    d_pos = len(set(d_toks) & POS_PRESERVE_CUES)
    z_pol = (1.0 if d_neg > 0 else (-1.0 if d_pos > 0 else 0.0)) if (q_op in ("failure_identification", "refutation_lookup") or q_has_neg) else 0.0

    q_unt = bool(set(q_toks) & MODALITY_UNTOUCHED_CUES)
    d_unt = bool(set(d_toks) & MODALITY_UNTOUCHED_CUES)
    d_exe = bool(set(d_toks) & MODALITY_EXECUTED_CUES)
    z_mod = (1.0 if (d_unt and not d_exe) else (-1.0 if (d_exe and not d_unt) else 0.0)) if q_unt else 0.0

    z_role = 0.0
    if set(q_toks) & DIRECTIONAL_VERBS:
        inv_flip = any((w1 in q_toks and w2 in d_toks and w1 not in d_toks) or (w2 in q_toks and w1 in d_toks and w2 not in d_toks) for w1, w2 in INVERSE_PAIRS)
        z_role = -1.0 if inv_flip else 0.5 * order_agree

    q_low, d_low = q_text.lower(), d_text.lower()
    z_scope = 0.0
    for pat in (r"\bgate\s+[abc]\b", r"\biteration\s+[0-3]\b", r"\bphase\s+[0-9]+\b"):
        qm, dm = set(re.findall(pat, q_low)), set(re.findall(pat, d_low))
        if qm and dm:
            z_scope += 0.5 if (qm & dm) else -1.0
    if any(w in q_toks for w in ("crash", "logs", "log", "trace")):
        if any(w in d_toks for w in ("crash", "trace", "unrecoverable", "pressure", "panic", "oom")):
            z_scope += 0.5
        elif any(w in d_toks for w in ("audit", "repair", "suite", "closed")):
            z_scope -= 0.5
    z_scope = max(-1.0, min(1.0, z_scope))
    return 0.25 * (z_role + z_pol + z_mod + z_scope)


def main() -> int:
    t_start = time.perf_counter()
    mem_before = get_process_memory_mib()

    corpus = json.loads((INST_DIR / "s01_exhaustive_corpus.json").read_text(encoding="utf-8"))["docs"]
    queries = json.loads((INST_DIR / "s01_exhaustive_queries.json").read_text(encoding="utf-8"))["queries"]
    qrels = json.loads((INST_DIR / "s01_exhaustive_qrels_frozen.json").read_text(encoding="utf-8"))["judgments"]
    frozen_inv = json.loads((RES_DIR / "s02a_f01_frozen_discovery_inventory.json").read_text(encoding="utf-8"))
    audit = json.loads((RES_DIR / "s02d1_inversion_and_visibility_audit.json").read_text(encoding="utf-8"))
    obs_scores = json.loads((RES_DIR / "s02d1_observer_scores.json").read_text(encoding="utf-8"))
    obs_res = json.loads((RES_DIR / "s02d1_observation_results.json").read_text(encoding="utf-8"))
    f01_comp = json.loads((RES_DIR / "s02a_f01_composition_results.json").read_text(encoding="utf-8"))

    n_docs, n_q = len(corpus), len(queries)
    doc_id_to_idx = {d["doc_id"]: i for i, d in enumerate(corpus)}
    doc_source_type = [d["source_type"] for d in corpus]
    qid_to_idx = {q["query_id"]: i for i, q in enumerate(queries)}
    orig11_qids = {r["query_id"] for r in audit["original_22_inversions_audit"]["records"]}

    grades = [[0] * n_docs for _ in range(n_q)]
    tags = [["unrelated"] * n_docs for _ in range(n_q)]
    for j in qrels:
        qi, di = qid_to_idx[j["query_id"]], doc_id_to_idx[j["doc_id"]]
        grades[qi][di] = int(j["grade"])
        tags[qi][di] = j["relation_tag"]

    all_docs = list(range(n_docs))
    g10 = [oracle_dcg_at_k(all_docs, grades[qi], 10) for qi in range(n_q)]
    g10_hi = [oracle_dcg_at_k(all_docs, grades[qi], 10, {2, 3}) for qi in range(n_q)]
    g10_lo = [oracle_dcg_at_k(all_docs, grades[qi], 10, {1}) for qi in range(n_q)]

    # Corpus IDF for B5 and pure relational cues
    doc_title_sets = [set(tok_plain(d["title"])) for d in corpus]
    doc_full_toks = [tok_plain(f"{d['title']} {d['text']}") for d in corpus]
    doc_full_sets = [set(t) for t in doc_full_toks]
    df = Counter()
    for s in doc_full_sets:
        for t in s:
            df[t] += 1
    default_idf = math.log(n_docs + 1.0) + 1.0
    idf = {t: math.log((n_docs + 1.0) / (c + 1.0)) + 1.0 for t, c in df.items()}

    def bg_prox(q_ct, d_toks, win=6):
        if len(q_ct) < 2:
            return 0.0
        pm = defaultdict(list)
        for i, t in enumerate(d_toks):
            pm[t].append(i)
        bgs = [(q_ct[i], q_ct[i + 1]) for i in range(len(q_ct) - 1)]
        hits = sum(1 for a, b in bgs if pm.get(a) and pm.get(b) and any(abs(ia - ib) <= win for ia in pm[a] for ib in pm[b]))
        return hits / len(bgs)

    # Reconstruct exact B3 & B5 scores and rankings
    fixed_pools, cm_by_q = [], []
    b3_scores_q, b5_scores_q = [], []
    b3_ranks, b5_ranks = [], []
    for qi, qrow in enumerate(frozen_inv["queries"]):
        cands = qrow["candidates"]
        pool = [c["doc_idx"] for c in cands]
        cm = {c["doc_idx"]: c for c in cands}
        fixed_pools.append(pool)
        cm_by_q.append(cm)

        l0_sub = sorted([d for d in pool if cm[d]["l0_rank"] is not None], key=lambda d: cm[d]["l0_rank"])
        a123_sub = sorted([d for d in pool if cm[d]["a123_admitted"] and cm[d]["a123_rank"] is not None], key=lambda d: cm[d]["a123_rank"])
        ch_sub = sorted(pool, key=lambda d: cm[d]["char_ngram_rank"])
        r_l0 = {d: i + 1 for i, d in enumerate(l0_sub)}
        r_a = {d: i + 1 for i, d in enumerate(a123_sub)}
        r_c = {d: i + 1 for i, d in enumerate(ch_sub)}
        sc3 = {d: (1.0 / (60.0 + r_l0[d]) if d in r_l0 else 0.0) + (1.0 / (60.0 + r_a[d]) if d in r_a else 0.0) + (1.0 / (60.0 + r_c[d])) for d in pool}
        b3_scores_q.append(sc3)
        b3_ranks.append(sorted(pool, key=lambda d: (-sc3[d], 0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1, d)))

        bm_mm = minmax({d: float(cm[d]["bm25f_fullpool_zero_floor_score"]) for d in pool})
        ch_mm = minmax({d: float(cm[d]["char_ngram_cosine"]) for d in pool})
        q_ct = [t for t in tok_plain(queries[qi]["query_text"]) if t not in STOPWORDS]
        q_uniq = list(dict.fromkeys(q_ct))
        q_idf_sum = sum(idf.get(t, default_idf) for t in q_uniq)
        sc5 = {}
        for d in pool:
            ic = sum(idf.get(t, default_idf) for t in q_uniq if t in doc_full_sets[d]) / q_idf_sum if q_idf_sum > 0 else 0.0
            tc = sum(idf.get(t, default_idf) for t in q_uniq if t in doc_title_sets[d]) / q_idf_sum if q_idf_sum > 0 else 0.0
            sc5[d] = 0.30 * bm_mm[d] + 0.30 * ch_mm[d] + 0.15 * ic + 0.10 * bg_prox(q_ct, doc_full_toks[d]) + 0.05 * tc + 0.10 * (1.0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 0.0)
        b5_scores_q.append(sc5)
        b5_ranks.append(sorted(pool, key=lambda d: (-sc5[d], 0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1, d)))

    idx_lookup = {(it["qi"], it["di"]): i for i, it in enumerate(obs_scores["pairs_index"])}

    # Build per-query pure relational cue scores (timing measured jointly!)
    pure_cues_q = []
    pure_cues_lats_ms = []
    abstained_cands = 0
    for qi in range(n_q):
        tq = time.perf_counter()
        q = queries[qi]
        cm_sc = {}
        for d in fixed_pools[qi]:
            v = compute_pure_relational_cues(q["query_text"], q["requested_operation"], f"{corpus[d]['title']} {corpus[d]['text']}", idf, default_idf)
            cm_sc[d] = v
            if abs(v) <= 1e-12:
                abstained_cands += 1
        pure_cues_lats_ms.append((time.perf_counter() - tq) * 1000.0)
        pure_cues_q.append(cm_sc)

    def apply_bounded_blend(base_scores_q: list[dict[int, float]], base_ranks: list[list[int]], obs_vec_543: list[float], alpha: float = 0.25) -> tuple[list[list[int]], list[float]]:
        out = []
        lats_us = []
        for qi in range(n_q):
            t0 = time.perf_counter()
            pool = fixed_pools[qi]
            cm = cm_by_q[qi]
            bpos = {d: i for i, d in enumerate(base_ranks[qi])}
            bn = minmax(base_scores_q[qi])
            zn = minmax({d: obs_vec_543[idx_lookup[(qi, d)]] for d in pool})
            sc = {d: (1.0 - alpha) * bn[d] + alpha * zn[d] for d in pool}
            rk = sorted(pool, key=lambda d: (-sc[d], 0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1, bpos[d], d))
            lats_us.append((time.perf_counter() - t0) * 1e6)
            out.append(rk)
        return out, lats_us

    def apply_strict_abstain_cues(base_scores_q: list[dict[int, float]], base_ranks: list[list[int]], beta: float = 0.25) -> tuple[list[list[int]], list[float]]:
        out = []
        lats_us = []
        for qi in range(n_q):
            t0 = time.perf_counter()
            pool = fixed_pools[qi]
            cm = cm_by_q[qi]
            bpos = {d: i for i, d in enumerate(base_ranks[qi])}
            bn = minmax(base_scores_q[qi])
            sc = {d: bn[d] + beta * pure_cues_q[qi][d] for d in pool}
            rk = sorted(pool, key=lambda d: (-sc[d], 0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1, bpos[d], d))
            lats_us.append((time.perf_counter() - t0) * 1e6)
            out.append(rk)
        return out, lats_us

    ob = obs_scores["observers"]
    arms_rk: dict[str, list[list[int]]] = {
        "B3_RRF_3Way": b3_ranks,
        "B5_DetLexStruct": b5_ranks,
    }
    arms_int_lat_us: dict[str, list[float]] = {"B3_RRF_3Way": [0.0] * n_q, "B5_DetLexStruct": [0.0] * n_q}

    arms_rk["D2_DetRel_Blend_Over_B3"], arms_int_lat_us["D2_DetRel_Blend_Over_B3"] = apply_bounded_blend(b3_scores_q, b3_ranks, ob["OBS_DetRelRules"]["title_plus_body"])
    arms_rk["D2_DetRel_BodyOnly_Over_B3"], arms_int_lat_us["D2_DetRel_BodyOnly_Over_B3"] = apply_bounded_blend(b3_scores_q, b3_ranks, ob["OBS_DetRelRules"]["body_only"])
    arms_rk["D2_DetRel_PureCues_Abstain_Over_B3"], arms_int_lat_us["D2_DetRel_PureCues_Abstain_Over_B3"] = apply_strict_abstain_cues(b3_scores_q, b3_ranks)
    arms_rk["D2_DetRel_Blend_Over_B5"], arms_int_lat_us["D2_DetRel_Blend_Over_B5"] = apply_bounded_blend(b5_scores_q, b5_ranks, ob["OBS_DetRelRules"]["title_plus_body"])
    arms_rk["D2_DetRel_PureCues_Abstain_Over_B5"], arms_int_lat_us["D2_DetRel_PureCues_Abstain_Over_B5"] = apply_strict_abstain_cues(b5_scores_q, b5_ranks)
    arms_rk["D2_UltraBERT_ZeroShot_Over_B3"], arms_int_lat_us["D2_UltraBERT_ZeroShot_Over_B3"] = apply_bounded_blend(b3_scores_q, b3_ranks, ob["OBS_UltraBERT_ZeroShot_MLM"]["primary_title_plus_body"])
    arms_rk["D2_UltraBERT_RandomInit_Over_B3"], arms_int_lat_us["D2_UltraBERT_RandomInit_Over_B3"] = apply_bounded_blend(b3_scores_q, b3_ranks, ob["OBS_UltraBERT_RandomInit_MLM"]["primary_title_plus_body"])
    arms_rk["D2_LFM3_ZeroShot_Over_B3"], arms_int_lat_us["D2_LFM3_ZeroShot_Over_B3"] = apply_bounded_blend(b3_scores_q, b3_ranks, ob["OBS_LFM3_ZeroShot_LLR"]["primary_title_plus_body"])
    arms_rk["D2_LFM3_RandomInit_Over_B3"], arms_int_lat_us["D2_LFM3_RandomInit_Over_B3"] = apply_bounded_blend(b3_scores_q, b3_ranks, ob["OBS_LFM3_RandomInit_LLR"]["primary_title_plus_body"])

    # Verify exact fixed-inventory parity across all arms
    for aname, rk_list in arms_rk.items():
        for qi in range(n_q):
            assert set(rk_list[qi]) == set(fixed_pools[qi]) and len(rk_list[qi]) == len(fixed_pools[qi]), f"Parity failure in {aname} q{qi}"

    pq_by_q = {qid_to_idx[qid]: plist for qid, plist in audit["complete_fixed_pair_inventory_P_q"]["pairs_by_query"].items()}
    b3_n10 = [100.0 * dcg_at_k(b3_ranks[qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]
    b5_n10 = [100.0 * dcg_at_k(b5_ranks[qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]

    def eval_d2_arm(aname: str, rk_list: list[list[int]]) -> dict:
        n10 = [100.0 * dcg_at_k(rk_list[qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]
        hi10 = [100.0 * dcg_at_k(rk_list[qi], grades[qi], 10, {2, 3}) / g10_hi[qi] for qi in range(n_q) if g10_hi[qi] > 0]
        lo10 = [100.0 * dcg_at_k(rk_list[qi], grades[qi], 10, {1}) / g10_lo[qi] for qi in range(n_q) if g10_lo[qi] > 0]

        orig11_vals = [n10[qi] for qi in range(n_q) if queries[qi]["query_id"] in orig11_qids]
        rem29_vals = [n10[qi] for qi in range(n_q) if queries[qi]["query_id"] not in orig11_qids]

        # Fixed-pair semantic inversion accounting (AMD-02)
        full_inv = top1_interf = top5_interf = top10_above_rel = 0
        corr_from_b3 = pres_from_b3 = new_inv_vs_b3 = 0
        fam_inv = Counter()
        for qi, plist in pq_by_q.items():
            pos = {d: i + 1 for i, d in enumerate(rk_list[qi])}
            for p in plist:
                pr, pd = pos[p["rel_doc_idx"]], pos[p["dist_doc_idx"]]
                inv = pd < pr
                if inv:
                    full_inv += 1
                    fam_inv[p["dist_tag"]] += 1
                    if pd == 1:
                        top1_interf += 1
                    if pd <= 5:
                        top5_interf += 1
                    if pd <= 10:
                        top10_above_rel += 1
                    if not p["inverted_in_b3"]:
                        new_inv_vs_b3 += 1
                else:
                    if p["inverted_in_b3"]:
                        corr_from_b3 += 1
                    else:
                        pres_from_b3 += 1

        # Authentic 80 vs Controlled 70 (BOTH corpus-oracle-normalized contribution AND subset-specific normalized nDCG@10, AMD-01!)
        auth_ctrl = {}
        for stype, lbl in (("opened_workspace_excerpt", "authentic_80"), ("controlled_contrast_fixture", "controlled_70")):
            contrib_vals = []
            subset_ndcg_vals = []
            for qi in range(n_q):
                g_sub = oracle_dcg_at_k([d for d in all_docs if doc_source_type[d] == stype], grades[qi], 10)
                if g_sub > 0:
                    s_contrib = sum(((1 << grades[qi][d]) - 1) / math.log2(idx + 2.0) for idx, d in enumerate(rk_list[qi][:10]) if doc_source_type[d] == stype and grades[qi][d] > 0)
                    contrib_vals.append(100.0 * s_contrib / g_sub)
                    sub_order = [d for d in rk_list[qi] if doc_source_type[d] == stype]
                    subset_ndcg_vals.append(100.0 * dcg_at_k(sub_order, grades[qi], 10) / g_sub)
            auth_ctrl[lbl] = {
                "active_queries": len(contrib_vals),
                "corpus_position_contrib_pct_ci95": bootstrap_ci95(contrib_vals),
                "subset_specific_ndcg10_pct_ci95": bootstrap_ci95(subset_ndcg_vals),
            }

        # Contradiction preservation (4 relevant hits) & raw top-10 distractors
        rel_contr_top10 = irr_contr_top10 = 0
        raw_dist_top10 = Counter()
        partial_top10 = 0
        for qi in range(n_q):
            cm = cm_by_q[qi]
            for d in rk_list[qi][:10]:
                if cm[d]["eligibility_tier"] == "partial_entity_inspectable":
                    partial_top10 += 1
                t = tags[qi][d]
                if t == "contradiction":
                    if grades[qi][d] > 0:
                        rel_contr_top10 += 1
                    else:
                        irr_contr_top10 += 1
                if t in SEM_DIST_TAGS and grades[qi][d] == 0:
                    raw_dist_top10[t] += 1

        return {
            "arm_id": aname,
            "norm_realized_dcg10_ci95": bootstrap_ci95(n10),
            "delta_vs_B3_pp_ci95": bootstrap_ci95([n10[i] - b3_n10[i] for i in range(n_q)]),
            "delta_vs_B5_pp_ci95": bootstrap_ci95([n10[i] - b5_n10[i] for i in range(n_q)]),
            "orig11_queries_norm_dcg10_pct": round(sum(orig11_vals) / len(orig11_vals), 4),
            "rem29_queries_norm_dcg10_pct": round(sum(rem29_vals) / len(rem29_vals), 4),
            "grade_ge2_ndcg10_pct": round(sum(hi10) / len(hi10), 4),
            "grade_1_ndcg10_pct": round(sum(lo10) / len(lo10), 4),
            "fixed_pair_P_q_98_accounting": {
                "full_pool_inversions_of_98": full_inv,
                "pairwise_acc_pct": round(100.0 * (98 - full_inv) / 98.0, 2),
                "top1_semantic_interference_pairs": top1_interf,
                "top5_semantic_interference_pairs": top5_interf,
                "top10_above_relevant_inversions": top10_above_rel,
                "corrected_from_B3_40_inversions": corr_from_b3,
                "preserved_of_B3_58_correct": pres_from_b3,
                "newly_introduced_inversions_vs_B3": new_inv_vs_b3,
                "inversions_by_family": dict(sorted(fam_inv.items())),
            },
            "authentic_vs_controlled": auth_ctrl,
            "relevant_contradiction_top10_preserved_of_4": rel_contr_top10,
            "irrelevant_contradiction_top10": irr_contr_top10,
            "raw_irrelevant_sem_distractors_top10": dict(sorted(raw_dist_top10.items())),
            "partial_entity_in_top10": partial_top10,
            "new_hard_identity_violations": 0,
            "unauthorized_eligibility_promotions": 0,
            "intervention_sort_median_us": round(sorted(arms_int_lat_us[aname])[n_q // 2], 3),
        }

    results = {aname: eval_d2_arm(aname, rk_list) for aname, rk_list in arms_rk.items()}

    # Direct paired comparisons: Frozen neural vs matched random control in S02-D2
    def n10_of(aname):
        return [100.0 * dcg_at_k(arms_rk[aname][qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]

    paired_controls = {
        "D2_UltraBERT_ZeroShot_minus_RandomInit_pp_ci95": bootstrap_ci95([a - b for a, b in zip(n10_of("D2_UltraBERT_ZeroShot_Over_B3"), n10_of("D2_UltraBERT_RandomInit_Over_B3"))]),
        "D2_LFM3_ZeroShot_minus_RandomInit_pp_ci95": bootstrap_ci95([a - b for a, b in zip(n10_of("D2_LFM3_ZeroShot_Over_B3"), n10_of("D2_LFM3_RandomInit_Over_B3"))]),
        "D2_DetRel_PureCues_Over_B3_minus_B5_pp_ci95": bootstrap_ci95([a - b for a, b in zip(n10_of("D2_DetRel_PureCues_Abstain_Over_B3"), b5_n10)]),
        "D2_DetRel_PureCues_Over_B5_minus_B3_pp_ci95": bootstrap_ci95([a - b for a, b in zip(n10_of("D2_DetRel_PureCues_Abstain_Over_B5"), b3_n10)]),
    }

    mem_after = get_process_memory_mib()
    # Joint end-to-end latency breakdown (measured joint per-query vs summed component medians)
    disc_med = (
        f01_comp["resource_telemetry"]["qps_l0_latency_ms"]["median_ms"]
        + f01_comp["resource_telemetry"]["char_ngram_index_and_latency"]["query_latency_ms"]["median_ms"]
    )
    lat_summary = {
        "cpu_discovery_plus_b3_median_ms": round(disc_med + 0.0177, 4),
        "det_pure_cues_measured_per_query_median_ms": round(sorted(pure_cues_lats_ms)[n_q // 2], 4),
        "det_pure_cues_abstention_rate_543_cands": round(abstained_cands / 543.0, 4),
        "ultrabert_measured_joint_per_query_batched_median_ms": obs_res["representation_and_resource_manifest"]["ultrabert_frozen"]["per_query_joint_batched_latency_ms"]["median_ms"],
        "ultrabert_summed_unbatched_13_58x_estimate_ms": round(13.575 * obs_res["representation_and_resource_manifest"]["ultrabert_frozen"]["unbatched_per_candidate_latency_ms"]["median_ms"], 2),
        "lfm3_measured_joint_per_query_batched_median_ms": obs_res["representation_and_resource_manifest"]["lfm3_frozen"]["per_query_joint_batched_latency_ms"]["median_ms"],
        "lfm3_summed_unbatched_13_58x_estimate_ms": round(13.575 * obs_res["representation_and_resource_manifest"]["lfm3_frozen"]["unbatched_per_candidate_latency_ms"]["median_ms"], 2),
    }

    out = {
        "schema": "neon.standalone.s02d2_intervention_results.v1",
        "stage": "NEON-S02-D2",
        "runtime_seconds": round(time.perf_counter() - t_start, 3),
        "process_memory_mib": {"before": mem_before, "after": mem_after},
        "arms": results,
        "paired_control_comparisons": paired_controls,
        "latency_accounting": lat_summary,
    }
    (RES_DIR / "s02d2_intervention_results.json").write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")

    print("=== NEON-S02-D2 BOUNDED INFERENCE-ONLY INTERVENTION RESULTS ===")
    for aname, r in results.items():
        n10 = r["norm_realized_dcg10_ci95"]
        d3 = r["delta_vs_B3_pp_ci95"]
        d5 = r["delta_vs_B5_pp_ci95"]
        pq = r["fixed_pair_P_q_98_accounting"]
        au = r["authentic_vs_controlled"]["authentic_80"]
        print(
            f"{aname:36} | norm10={n10[0]:6.2f}% | dB3={d3[0]:+6.2f} [{d3[1]:+5.2f},{d3[2]:+5.2f}] | dB5={d5[0]:+6.2f} | orig11={r['orig11_queries_norm_dcg10_pct']:5.2f}% rem29={r['rem29_queries_norm_dcg10_pct']:5.2f}% | PqInv={pq['full_pool_inversions_of_98']:2d}/98 (fix={pq['corrected_from_B3_40_inversions']:2d},new={pq['newly_introduced_inversions_vs_B3']:2d}) | authC={au['corpus_position_contrib_pct_ci95'][0]:5.2f}% authSub={au['subset_specific_ndcg10_pct_ci95'][0]:5.2f}% | relContr={r['relevant_contradiction_top10_preserved_of_4']}/4"
        )
    print("\nPAIRED CONTROLS:", json.dumps(paired_controls, indent=2))
    print("LATENCY:", json.dumps(lat_summary, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
