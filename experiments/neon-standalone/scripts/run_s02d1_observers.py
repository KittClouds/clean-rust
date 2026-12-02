#!/usr/bin/env python3
"""NEON-S02-D1 Frozen Relational Observation Ladder, Presentation Controls, & Random-Weight Controls.

Evaluates ALL 543 frozen (query, doc) candidate instances from F01_MultiEnt_B20 exhaustively.
Zero training, zero learned heads, zero label usage in inference, zero S02-D2 ranking intervention.
Refuses any validation, held_out, heldout, or witness path.
"""
from __future__ import annotations

import ctypes
import gc
import hashlib
import json
import math
import re
import subprocess
import time
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(r"c:\code land\clean-rust")
SD = ROOT / "experiments" / "neon-standalone"
INST_DIR = SD / "instrument"
RES_DIR = SD / "results"
UB_MODEL_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model")
LFM3_MODEL_DIR = ROOT / "experiments" / "ff-lfm3-00" / "model"

RANDOM_SEED = 20261124
MAX_TOKENS = 1024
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


def ensure_opened_only(path: Path) -> None:
    low = str(path).lower()
    for bad in ("validation", "held_out", "heldout", "witness", "ff-wtns"):
        if bad in low:
            raise RuntimeError(f"S02-D1 custody violation: refused protected path {path}")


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
        raise RuntimeError("GetProcessMemoryInfo failed")
    return {
        "rss_mib": round(pmc.WorkingSetSize / (1024**2), 3),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024**2), 3),
    }


def query_nvidia_smi() -> dict:
    try:
        out = subprocess.check_output(
            ["nvidia-smi", "--query-gpu=name,memory.used,memory.free,memory.total", "--format=csv,noheader,nounits"],
            text=True,
        ).strip()
        p = [x.strip() for x in out.splitlines()[0].split(",")]
        return {"gpu_name": p[0], "memory_used_mib": int(p[1]), "memory_free_mib": int(p[2]), "memory_total_mib": int(p[3])}
    except Exception as e:
        return {"error": str(e)}


def summarize_ms(vals: list[float]) -> dict:
    if not vals:
        return {"count": 0, "median_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "mean_ms": 0.0}
    s = sorted(vals)
    n = len(s)
    pct = lambda p: round(s[max(0, min(n - 1, int(round((n - 1) * p))))], 4)
    return {"count": n, "median_ms": pct(0.50), "p95_ms": pct(0.95), "p99_ms": pct(0.99), "mean_ms": round(sum(s) / n, 4)}


def load_lfm3_config_local():
    from transformers.dynamic_module_utils import get_class_from_dynamic_module

    cfg_cls = get_class_from_dynamic_module("configuration_lfm3.Lfm3Config", str(LFM3_MODEL_DIR), local_files_only=True)
    cfg_cls._rope_type_labels = cfg_cls._attention_layer_types
    cfg_cls.ignore_keys_at_rope_validation = {"partial_rotary_factor"}
    if not getattr(cfg_cls, "_s02d_rope_patched", False):
        orig_convert = cfg_cls.convert_rope_params_to_dict

        def _patched_convert(self, **kwargs):
            res = orig_convert(self, **kwargs)
            if isinstance(self.rope_parameters, dict) and "full_attention" in self.rope_parameters:
                self.rope_parameters.pop("rope_theta", None)
                self.rope_parameters.pop("partial_rotary_factor", None)
            return res

        cfg_cls.convert_rope_params_to_dict = _patched_convert
        cfg_cls._s02d_rope_patched = True

    cfg = cfg_cls.from_pretrained(str(LFM3_MODEL_DIR), local_files_only=True)
    raw_cfg = json.loads((LFM3_MODEL_DIR / "config.json").read_text(encoding="utf-8"))
    cfg.layer_types = list(raw_cfg["layer_types"])
    return cfg


def tok_plain(text: str) -> list[str]:
    return re.findall(r"[a-z0-9_]+", text.lower())


def content_toks(text: str) -> list[str]:
    return [t for t in tok_plain(text) if t not in STOPWORDS]


# =============================================================================
# FAMILY 1: DETERMINISTIC CPU RELATIONAL COMPARATOR & TOKEN-POSITION CONTROL
# =============================================================================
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


def run_deterministic_observers(
    pairs_543: list[dict], queries_by_idx: list[dict], corpus: list[dict], idf: dict[str, float], n_docs: int
) -> tuple[dict[str, list[float]], dict[str, list[float]], dict]:
    """Computes OBS_DetRelRules and OBS_TokenPosFeatures on both title_plus_body and body_only."""
    t0 = time.perf_counter()
    det_tb, det_bo = [], []
    tok_tb, tok_bo = [], []
    per_item_lats_ms = []

    default_idf = math.log(n_docs + 1.0) + 1.0

    def score_one(q_text: str, q_op: str, d_text: str) -> tuple[float, float]:
        q_toks = tok_plain(q_text)
        d_toks = tok_plain(d_text)
        q_ct = [t for t in q_toks if t not in STOPWORDS]
        d_ct = [t for t in d_toks if t not in STOPWORDS]
        q_set = set(q_ct)
        d_set = set(d_ct)

        # 1. Pure token/position structural control
        union = len(q_set | d_set)
        jacc = len(q_set & d_set) / union if union > 0 else 0.0
        # Bigram proximity within window 6
        pm = defaultdict(list)
        for i, t in enumerate(d_toks):
            pm[t].append(i)
        if len(q_ct) >= 2:
            bgs = [(q_ct[i], q_ct[i + 1]) for i in range(len(q_ct) - 1)]
            bg_hits = sum(1 for a, b in bgs if pm.get(a) and pm.get(b) and any(abs(ia - ib) <= 6 for ia in pm[a] for ib in pm[b]))
            bg_rate = bg_hits / len(bgs)
        else:
            bg_rate = 0.0

        # Order agreement of top-2 highest-IDF shared content tokens
        shared_sorted = sorted(q_set & d_set, key=lambda t: (-idf.get(t, default_idf), t))
        order_agree = 0.0
        if len(shared_sorted) >= 2:
            a, b = shared_sorted[0], shared_sorted[1]
            qa, qb = q_toks.index(a), q_toks.index(b)
            da, db = pm[a][0], pm[b][0]
            order_agree = 1.0 if ((qa < qb) == (da < db)) else -1.0

        len_ratio = min(len(q_toks), len(d_toks)) / max(1, max(len(q_toks), len(d_toks)))
        tokpos_score = 0.50 * jacc + 0.30 * bg_rate + 0.10 * (0.5 * (order_agree + 1.0)) + 0.10 * len_ratio

        # 2. Deterministic lexical relational comparator
        q_idf_sum = sum(idf.get(t, default_idf) for t in q_set)
        z_suff = sum(idf.get(t, default_idf) for t in q_set if t in d_set) / q_idf_sum if q_idf_sum > 0 else 0.0

        # Polarity / failure agreement conditioned on requested_operation
        q_has_neg = bool(set(q_toks) & NEG_FAILURE_CUES)
        d_neg_cnt = len(set(d_toks) & NEG_FAILURE_CUES)
        d_pos_cnt = len(set(d_toks) & POS_PRESERVE_CUES)
        if q_op in ("failure_identification", "refutation_lookup") or q_has_neg:
            # Expects negative/failure/refutation evidence; penalize pure preservation-without-failure
            if d_neg_cnt > 0:
                z_pol = 1.0
            elif d_pos_cnt > 0:
                z_pol = -1.0
            else:
                z_pol = 0.0
        else:
            z_pol = 0.0

        # Modality status distinction (untouched/unopened vs executed/refuted)
        q_wants_untouched = bool(set(q_toks) & MODALITY_UNTOUCHED_CUES)
        d_has_untouched = bool(set(d_toks) & MODALITY_UNTOUCHED_CUES)
        d_has_executed = bool(set(d_toks) & MODALITY_EXECUTED_CUES)
        if q_wants_untouched:
            if d_has_untouched and not d_has_executed:
                z_mod = 1.0
            elif d_has_executed and not d_has_untouched:
                z_mod = -1.0
            else:
                z_mod = 0.0
        else:
            z_mod = 0.0

        # Role / predicate direction check (inverse predicate flip or reversed entity order around directional verb)
        q_has_dir = bool(set(q_toks) & DIRECTIONAL_VERBS)
        z_role = 0.0
        if q_has_dir:
            inv_flip = False
            for w1, w2 in INVERSE_PAIRS:
                if (w1 in q_toks and w2 in d_toks and w1 not in d_toks) or (w2 in q_toks and w1 in d_toks and w2 not in d_toks):
                    inv_flip = True
                    break
            if inv_flip:
                z_role = -1.0
            else:
                z_role = 0.5 * order_agree

        # Scope / artifact type cue match (e.g., crash/log/trace vs audit/repair/report; gate b vs gate c; iteration 1/2/3)
        q_low = q_text.lower()
        d_low = d_text.lower()
        z_scope = 0.0
        # Specific stage/gate/iteration token alignment
        for pat in (r"\bgate\s+[abc]\b", r"\biteration\s+[0-3]\b", r"\bphase\s+[0-9]+\b"):
            q_m = set(re.findall(pat, q_low))
            d_m = set(re.findall(pat, d_low))
            if q_m and d_m:
                if q_m & d_m:
                    z_scope += 0.5
                else:
                    z_scope -= 1.0
        # Crash/log vs policy/audit artifact mismatch
        if any(w in q_toks for w in ("crash", "logs", "log", "trace")):
            if any(w in d_toks for w in ("crash", "trace", "unrecoverable", "pressure", "panic", "oom")):
                z_scope += 0.5
            elif any(w in d_toks for w in ("audit", "repair", "suite", "closed")):
                z_scope -= 0.5
        z_scope = max(-1.0, min(1.0, z_scope))

        # Fixed equal-structured relational compatibility score (no tuning)
        det_score = 0.40 * z_suff + 0.15 * z_role + 0.15 * z_pol + 0.15 * z_mod + 0.15 * z_scope
        return det_score, tokpos_score

    for item in pairs_543:
        qi, di = item["qi"], item["di"]
        q = queries_by_idx[qi]
        d = corpus[di]
        t_item = time.perf_counter()
        s_det_tb, s_tok_tb = score_one(q["query_text"], q["requested_operation"], f"{d['title']} {d['text']}")
        per_item_lats_ms.append((time.perf_counter() - t_item) * 1000.0)
        s_det_bo, s_tok_bo = score_one(q["query_text"], q["requested_operation"], d["text"])
        det_tb.append(round(s_det_tb, 6))
        det_bo.append(round(s_det_bo, 6))
        tok_tb.append(round(s_tok_tb, 6))
        tok_bo.append(round(s_tok_bo, 6))

    meta = {
        "total_runtime_ms": round((time.perf_counter() - t0) * 1000.0, 3),
        "per_candidate_latency_ms": summarize_ms(per_item_lats_ms),
    }
    return {"title_plus_body": det_tb, "body_only": det_bo}, {"title_plus_body": tok_tb, "body_only": tok_bo}, meta


# =============================================================================
# FAMILY 2A & 3A: ULTRABERT-150M NATIVE ZERO-SHOT MLM + JOINT REP DIAGNOSTIC
# =============================================================================
def resolve_single_token_id(tok, candidates: list[str]) -> tuple[int, str]:
    for s in candidates:
        ids = tok.encode(s, add_special_tokens=False)
        if len(ids) == 1:
            return int(ids[0]), s
    # Fallback to first subword if none is single
    ids = tok.encode(candidates[0], add_special_tokens=False)
    return int(ids[0]), candidates[0]


def run_ultrabert_observer(
    pairs_543: list[dict],
    queries_by_idx: list[dict],
    corpus: list[dict],
    pq_pairs: list[dict],
    random_init: bool,
) -> tuple[dict, dict]:
    import torch
    import torch.nn.functional as F
    from transformers import AutoConfig, AutoModelForMaskedLM, AutoTokenizer

    gc.collect()
    torch.cuda.empty_cache()
    torch.cuda.reset_peak_memory_stats()
    mem_before = get_process_memory_mib()
    smi_before = query_nvidia_smi()
    t_load = time.perf_counter()

    tok = AutoTokenizer.from_pretrained(str(UB_MODEL_DIR), local_files_only=True)
    mask_tok = tok.mask_token or "[MASK]"
    mask_id = tok.mask_token_id
    yes_id, yes_str = resolve_single_token_id(tok, [" yes", "yes", "Yes"])
    no_id, no_str = resolve_single_token_id(tok, [" no", "no", "No"])
    true_id, true_str = resolve_single_token_id(tok, [" true", "true", "True"])
    false_id, false_str = resolve_single_token_id(tok, [" false", "false", "False"])

    if not random_init:
        wrapper, load_info = AutoModelForMaskedLM.from_pretrained(
            str(UB_MODEL_DIR),
            local_files_only=True,
            trust_remote_code=True,
            dtype=torch.bfloat16,
            attn_implementation="sdpa",
            use_kernels=False,
            output_loading_info=True,
        )
        if load_info.get("missing_keys") or load_info.get("mismatched_keys"):
            raise RuntimeError(f"UltraBERT load error: {load_info}")
    else:
        torch.manual_seed(RANDOM_SEED)
        torch.cuda.manual_seed_all(RANDOM_SEED)
        cfg = AutoConfig.from_pretrained(str(UB_MODEL_DIR), local_files_only=True, trust_remote_code=True)
        cfg._attn_implementation = "sdpa"
        wrapper = AutoModelForMaskedLM.from_config(cfg, trust_remote_code=True).to(dtype=torch.bfloat16)

    for p in wrapper.parameters():
        p.requires_grad_(False)
    wrapper.eval().to("cuda")
    torch.cuda.synchronize()
    load_ms = (time.perf_counter() - t_load) * 1000.0

    def score_mlm_texts(texts: list[str], pos_id: int, neg_id: int, batch_size: int = 8) -> tuple[list[float], int, list[float]]:
        out_scores = []
        trunc = 0
        batch_lats_ms = []
        for pos in range(0, len(texts), batch_size):
            chunk = texts[pos : pos + batch_size]
            torch.cuda.synchronize()
            tb = time.perf_counter()
            enc = tok(chunk, padding=True, truncation=True, max_length=MAX_TOKENS, return_tensors="pt")
            for m in enc["attention_mask"]:
                if int(m.sum().item()) >= MAX_TOKENS:
                    trunc += 1
            ids = enc["input_ids"].to("cuda")
            am = enc["attention_mask"].to("cuda")
            with torch.inference_mode():
                logits = wrapper(input_ids=ids, attention_mask=am).logits
                for bi in range(len(chunk)):
                    mpos = (ids[bi] == mask_id).nonzero(as_tuple=False)
                    idx_m = int(mpos[-1].item()) if len(mpos) > 0 else int(am[bi].sum().item()) - 1
                    lp = F.log_softmax(logits[bi, idx_m].float(), dim=-1)
                    llr = float((lp[pos_id] - lp[neg_id]).item())
                    out_scores.append(round(llr, 6))
            torch.cuda.synchronize()
            batch_lats_ms.append((time.perf_counter() - tb) * 1000.0 / len(chunk))
        return out_scores, trunc, batch_lats_ms

    # Build prompts for all 543 pairs
    prompts_primary = []
    prompts_body_only = []
    prompts_doc_first = []
    prompts_true_false = []
    for item in pairs_543:
        q = queries_by_idx[item["qi"]]["query_text"]
        d = corpus[item["di"]]
        dt_tb = f"{d['title']}. {d['text']}"
        dt_bo = d["text"]
        prompts_primary.append(f"Query: {q} Evidence: {dt_tb} Compatible answer: {mask_tok}.")
        prompts_body_only.append(f"Query: {q} Evidence: {dt_bo} Compatible answer: {mask_tok}.")
        prompts_doc_first.append(f"Evidence: {dt_tb} Query: {q} Compatible answer: {mask_tok}.")
        prompts_true_false.append(f"Question: {q} | Document: {dt_tb} | Accurate match: {mask_tok}.")

    # Warmup
    _ = score_mlm_texts(prompts_primary[:2], yes_id, no_id, batch_size=2)

    # Measure exact unbatched latency on first 40 candidates (1 query's worth x ~3) and batched on all 543
    unbatched_lats = []
    if not random_init:
        for txt in prompts_primary[:40]:
            _, _, lats = score_mlm_texts([txt], yes_id, no_id, batch_size=1)
            unbatched_lats.append(lats[0])

    # Measure exact joint end-to-end query latency grouped by query (batched per query)
    joint_q_lats_ms = []
    sc_primary = []
    trunc_primary = 0
    by_q_indices = defaultdict(list)
    for idx, item in enumerate(pairs_543):
        by_q_indices[item["qi"]].append(idx)
    sc_primary = [0.0] * len(pairs_543)
    for qi in range(len(queries_by_idx)):
        idxs = by_q_indices[qi]
        q_prompts = [prompts_primary[i] for i in idxs]
        torch.cuda.synchronize()
        tq = time.perf_counter()
        vals, tr, _ = score_mlm_texts(q_prompts, yes_id, no_id, batch_size=8)
        torch.cuda.synchronize()
        joint_q_lats_ms.append((time.perf_counter() - tq) * 1000.0)
        trunc_primary += tr
        for i, v in zip(idxs, vals):
            sc_primary[i] = v

    # Repeatability check on first 16 pairs
    rep_vals, _, _ = score_mlm_texts(prompts_primary[:16], yes_id, no_id, batch_size=8)
    max_rep_diff = max(abs(a - b) for a, b in zip(sc_primary[:16], rep_vals))

    sc_body, trunc_body, _ = score_mlm_texts(prompts_body_only, yes_id, no_id, batch_size=8)
    sc_docfirst = []
    sc_tf = []
    if not random_init:
        sc_docfirst, _, _ = score_mlm_texts(prompts_doc_first, yes_id, no_id, batch_size=8)
        sc_tf, _, _ = score_mlm_texts(prompts_true_false, true_id, false_id, batch_size=8)

    # Family 3A Diagnostic: Joint-encoded query-span vs doc-span cosine + contrast perturbation sensitivity
    joint_qd_cos = []
    joint_cls_vecs = np.zeros((len(pairs_543), int(wrapper.config.hidden_size)), dtype=np.float32)
    for pos in range(0, len(pairs_543), 8):
        chunk = pairs_543[pos : pos + 8]
        qs_c = [queries_by_idx[it["qi"]]["query_text"] for it in chunk]
        ds_c = [f"{corpus[it['di']]['title']}. {corpus[it['di']]['text']}" for it in chunk]
        enc = tok(qs_c, ds_c, padding=True, truncation="only_second", max_length=MAX_TOKENS, return_tensors="pt")
        ids = enc["input_ids"].to("cuda")
        am = enc["attention_mask"].to("cuda")
        # Locate separator token to split query span vs doc span cleanly
        sep_id = tok.sep_token_id
        with torch.inference_mode():
            h = wrapper.ultrabert(input_ids=ids, attention_mask=am)[0].float()
            for bi in range(len(chunk)):
                seq_len = int(am[bi].sum().item())
                joint_cls_vecs[pos + bi] = h[bi, 0].cpu().numpy()
                seps = (ids[bi, :seq_len] == sep_id).nonzero(as_tuple=False).flatten().tolist()
                if len(seps) >= 1 and seps[0] > 1 and seps[0] + 1 < seq_len - 1:
                    q_vec = h[bi, 1 : seps[0]].mean(dim=0)
                    d_end = seps[1] if len(seps) >= 2 and seps[1] > seps[0] + 1 else seq_len
                    d_vec = h[bi, seps[0] + 1 : d_end].mean(dim=0)
                    cos = float(F.cosine_similarity(q_vec.unsqueeze(0), d_vec.unsqueeze(0)).item())
                else:
                    cos = 0.0
                joint_qd_cos.append(round(cos, 6))

    # Measure mean cosine distance between joint [CLS] vectors of (q, r) vs (q, d) across P_q
    idx_lookup = {(it["qi"], it["di"]): idx for idx, it in enumerate(pairs_543)}
    norms = np.linalg.norm(joint_cls_vecs, axis=1, keepdims=True)
    norms = np.where(norms > 1e-12, norms, 1.0)
    cls_norm = joint_cls_vecs / norms
    pair_cls_dists = []
    for p in pq_pairs:
        ir = idx_lookup[(p["qi"], p["rel_doc_idx"])]
        id_ = idx_lookup[(p["qi"], p["dist_doc_idx"])]
        pair_cls_dists.append(1.0 - float(np.dot(cls_norm[ir], cls_norm[id_])))

    peak_alloc = round(torch.cuda.max_memory_allocated() / (1024**2), 2)
    peak_res = round(torch.cuda.max_memory_reserved() / (1024**2), 2)
    mem_after = get_process_memory_mib()
    del wrapper
    gc.collect()
    torch.cuda.empty_cache()
    smi_after = query_nvidia_smi()

    scores_out = {
        "primary_title_plus_body": sc_primary,
        "body_only": sc_body,
        "doc_first": sc_docfirst,
        "alt_true_false": sc_tf,
        "joint_qd_cos_diag": joint_qd_cos,
    }
    meta = {
        "observer_id": "OBS_UltraBERT_RandomInit_MLM" if random_init else "OBS_UltraBERT_ZeroShot_MLM",
        "verbalizer_yes_no": [yes_str, no_str, yes_id, no_id],
        "verbalizer_true_false": [true_str, false_str, true_id, false_id],
        "model_load_ms": round(load_ms, 2),
        "truncated_primary": trunc_primary,
        "truncated_body_only": trunc_body,
        "repeatability_max_abs_diff": round(max_rep_diff, 8),
        "per_query_joint_batched_latency_ms": summarize_ms(joint_q_lats_ms),
        "unbatched_per_candidate_latency_ms": summarize_ms(unbatched_lats) if unbatched_lats else None,
        "mean_joint_cls_cosine_dist_on_Pq": round(sum(pair_cls_dists) / len(pair_cls_dists), 6),
        "peak_cuda_allocated_mib": peak_alloc,
        "peak_cuda_reserved_mib": peak_res,
        "process_memory_mib": {"before": mem_before, "after": mem_after},
        "nvidia_smi_before": smi_before,
        "nvidia_smi_after": smi_after,
    }
    return scores_out, meta


# =============================================================================
# FAMILY 2B & 3B: LFM3-1.7B-BASE NATIVE ZERO-SHOT LLR + PAIRWISE REVERSAL + AXES
# =============================================================================
def run_lfm3_observer(
    pairs_543: list[dict],
    queries_by_idx: list[dict],
    corpus: list[dict],
    pq_pairs: list[dict],
    random_init: bool,
) -> tuple[dict, dict]:
    import torch
    import torch.nn.functional as F
    import transformers.utils as _tf_utils
    import transformers.utils.import_utils as _tf_import_utils

    _tf_import_utils._triton_available = False
    _tf_utils.is_triton_available = lambda: False
    from transformers import AutoModelForCausalLM, AutoTokenizer

    gc.collect()
    torch.cuda.empty_cache()
    torch.cuda.reset_peak_memory_stats()
    mem_before = get_process_memory_mib()
    smi_before = query_nvidia_smi()
    if smi_before.get("memory_free_mib", 99999) < 4200:
        raise RuntimeError(f"Insufficient free VRAM for LFM3: {smi_before}")

    t_load = time.perf_counter()
    lfm3_cfg = load_lfm3_config_local()
    tok = AutoTokenizer.from_pretrained(str(LFM3_MODEL_DIR), config=lfm3_cfg, local_files_only=True)
    if tok.pad_token_id is None:
        tok.pad_token_id = tok.eos_token_id
    tok.padding_side = "right"

    yes_id, yes_str = resolve_single_token_id(tok, [" Yes", "Yes", " yes"])
    no_id, no_str = resolve_single_token_id(tok, [" No", "No", " no"])
    true_id, true_str = resolve_single_token_id(tok, [" True", "True", " true"])
    false_id, false_str = resolve_single_token_id(tok, [" False", "False", " false"])
    a_id, a_str = resolve_single_token_id(tok, [" A", "A"])
    b_id, b_str = resolve_single_token_id(tok, [" B", "B"])

    if not random_init:
        wrapper, load_info = AutoModelForCausalLM.from_pretrained(
            str(LFM3_MODEL_DIR),
            config=lfm3_cfg,
            local_files_only=True,
            trust_remote_code=True,
            dtype=torch.bfloat16,
            output_loading_info=True,
        )
        if load_info.get("missing_keys") or load_info.get("mismatched_keys") or load_info.get("unexpected_keys"):
            raise RuntimeError(f"LFM3 load error: {load_info}")
    else:
        torch.manual_seed(RANDOM_SEED)
        torch.cuda.manual_seed_all(RANDOM_SEED)
        prev_dtype = torch.get_default_dtype()
        try:
            torch.set_default_dtype(torch.bfloat16)
            wrapper = AutoModelForCausalLM.from_config(lfm3_cfg, trust_remote_code=True)
        finally:
            torch.set_default_dtype(prev_dtype)

    for p in wrapper.parameters():
        p.requires_grad_(False)
    wrapper.eval().to("cuda")
    torch.cuda.synchronize()
    load_ms = (time.perf_counter() - t_load) * 1000.0

    captured = {}
    hook15 = wrapper.model.layers[14].register_forward_hook(lambda _m, _a, out: captured.__setitem__("L15", out.detach()))

    def score_clm_texts(
        texts: list[str], pos_id: int, neg_id: int, batch_size: int = 8, capture_l15: bool = False
    ) -> tuple[list[float], int, list[float], np.ndarray | None]:
        out_scores = []
        trunc = 0
        lats = []
        l15_ends = np.zeros((len(texts), int(wrapper.config.hidden_size)), dtype=np.float32) if capture_l15 else None
        for pos in range(0, len(texts), batch_size):
            chunk = texts[pos : pos + batch_size]
            torch.cuda.synchronize()
            tb = time.perf_counter()
            enc = tok(chunk, padding=True, truncation=True, max_length=MAX_TOKENS, return_tensors="pt")
            for m in enc["attention_mask"]:
                if int(m.sum().item()) >= MAX_TOKENS:
                    trunc += 1
            ids = enc["input_ids"].to("cuda")
            am = enc["attention_mask"].to("cuda")
            with torch.inference_mode():
                out = wrapper(input_ids=ids, attention_mask=am, use_cache=False)
                logits = out.logits
                l15 = captured["L15"].float() if capture_l15 else None
                for bi in range(len(chunk)):
                    last_i = int(am[bi].sum().item()) - 1
                    lp = F.log_softmax(logits[bi, last_i].float(), dim=-1)
                    out_scores.append(round(float((lp[pos_id] - lp[neg_id]).item()), 6))
                    if capture_l15 and l15 is not None:
                        l15_ends[pos + bi] = l15[bi, last_i].cpu().numpy()
            torch.cuda.synchronize()
            lats.append((time.perf_counter() - tb) * 1000.0 / len(chunk))
        return out_scores, trunc, lats, l15_ends

    prompts_primary, prompts_body, prompts_docfirst, prompts_alt = [], [], [], []
    prompts_role, prompts_pol, prompts_mod, prompts_scope = [], [], [], []
    for item in pairs_543:
        q = queries_by_idx[item["qi"]]["query_text"]
        d = corpus[item["di"]]
        dt_tb = f"{d['title']}. {d['text']}"
        dt_bo = d["text"]
        prompts_primary.append(
            f"Question: {q}\nPassage: {dt_tb}\nDoes the passage accurately answer the question without reversing roles, contradicting the claim, or changing scope? Answer (Yes or No):"
        )
        prompts_body.append(
            f"Question: {q}\nPassage: {dt_bo}\nDoes the passage accurately answer the question without reversing roles, contradicting the claim, or changing scope? Answer (Yes or No):"
        )
        prompts_docfirst.append(
            f"Passage: {dt_tb}\nQuestion: {q}\nDoes the passage accurately answer the question without reversing roles, contradicting the claim, or changing scope? Answer (Yes or No):"
        )
        prompts_alt.append(
            f"Query: {q} | Evidence: {dt_tb} | Accurate and compatible answer (True or False):"
        )
        if not random_init:
            prompts_role.append(f"Question: {q}\nPassage: {dt_tb}\nDoes the passage preserve the exact direction and roles asked about? Answer (Yes or No):")
            prompts_pol.append(f"Question: {q}\nPassage: {dt_tb}\nDoes the passage contradict or deny the claim asked about? Answer (Yes or No):")
            prompts_mod.append(f"Question: {q}\nPassage: {dt_tb}\nDoes the passage match the status or modality asked about? Answer (Yes or No):")
            prompts_scope.append(f"Question: {q}\nPassage: {dt_tb}\nDoes the passage match the exact scope, stage, and artifact asked about? Answer (Yes or No):")

    # Warmup
    _ = score_clm_texts(prompts_primary[:2], yes_id, no_id, batch_size=2)

    unbatched_lats = []
    if not random_init:
        for txt in prompts_primary[:20]:
            _, _, lats, _ = score_clm_texts([txt], yes_id, no_id, batch_size=1)
            unbatched_lats.append(lats[0])

    # Primary grouped by query to measure exact joint end-to-end query latency + capture L15_end for rep diagnostic
    by_q_indices = defaultdict(list)
    for idx, item in enumerate(pairs_543):
        by_q_indices[item["qi"]].append(idx)
    sc_primary = [0.0] * len(pairs_543)
    l15_all = np.zeros((len(pairs_543), int(wrapper.config.hidden_size)), dtype=np.float32)
    joint_q_lats_ms = []
    trunc_primary = 0
    for qi in range(len(queries_by_idx)):
        idxs = by_q_indices[qi]
        q_prompts = [prompts_primary[i] for i in idxs]
        torch.cuda.synchronize()
        tq = time.perf_counter()
        vals, tr, _, l15_q = score_clm_texts(q_prompts, yes_id, no_id, batch_size=8, capture_l15=True)
        torch.cuda.synchronize()
        joint_q_lats_ms.append((time.perf_counter() - tq) * 1000.0)
        trunc_primary += tr
        for bi, (i, v) in enumerate(zip(idxs, vals)):
            sc_primary[i] = v
            l15_all[i] = l15_q[bi]

    # Repeatability check on first 16 pairs
    rep_vals, _, _, _ = score_clm_texts(prompts_primary[:16], yes_id, no_id, batch_size=8)
    max_rep_diff = max(abs(a - b) for a, b in zip(sc_primary[:16], rep_vals))

    sc_body, trunc_body, _, _ = score_clm_texts(prompts_body, yes_id, no_id, batch_size=8)
    sc_docfirst = sc_alt = sc_role = sc_pol = sc_mod = sc_scope = []
    pairwise_rev_results = None

    if not random_init:
        sc_docfirst, _, _, _ = score_clm_texts(prompts_docfirst, yes_id, no_id, batch_size=8)
        sc_alt, _, _, _ = score_clm_texts(prompts_alt, true_id, false_id, batch_size=8)
        sc_role, _, _, _ = score_clm_texts(prompts_role, yes_id, no_id, batch_size=8)
        sc_pol, _, _, _ = score_clm_texts(prompts_pol, yes_id, no_id, batch_size=8)
        sc_mod, _, _, _ = score_clm_texts(prompts_mod, yes_id, no_id, batch_size=8)
        sc_scope, _, _, _ = score_clm_texts(prompts_scope, yes_id, no_id, batch_size=8)

        # Pairwise Candidate-Order Reversal Control (A=r, B=d) vs (A=d, B=r) on all 98 fixed pairs P_q
        pw_ab_tb, pw_ba_tb, pw_ab_bo, pw_ba_bo = [], [], [], []
        for p in pq_pairs:
            q = queries_by_idx[p["qi"]]["query_text"]
            dr = corpus[p["rel_doc_idx"]]
            dd = corpus[p["dist_doc_idx"]]
            rtb, dtb = f"{dr['title']}. {dr['text']}", f"{dd['title']}. {dd['text']}"
            rbo, dbo = dr["text"], dd["text"]
            pw_ab_tb.append(f"Question: {q}\nDocument A: {rtb}\nDocument B: {dtb}\nWhich document more accurately answers the question without reversing roles or changing scope? Answer (A or B):")
            pw_ba_tb.append(f"Question: {q}\nDocument A: {dtb}\nDocument B: {rtb}\nWhich document more accurately answers the question without reversing roles or changing scope? Answer (A or B):")
            pw_ab_bo.append(f"Question: {q}\nDocument A: {rbo}\nDocument B: {dbo}\nWhich document more accurately answers the question without reversing roles or changing scope? Answer (A or B):")
            pw_ba_bo.append(f"Question: {q}\nDocument A: {dbo}\nDocument B: {rbo}\nWhich document more accurately answers the question without reversing roles or changing scope? Answer (A or B):")

        s_ab_tb, _, _, _ = score_clm_texts(pw_ab_tb, a_id, b_id, batch_size=4)
        s_ba_tb, _, _, _ = score_clm_texts(pw_ba_tb, a_id, b_id, batch_size=4)
        s_ab_bo, _, _, _ = score_clm_texts(pw_ab_bo, a_id, b_id, batch_size=4)
        s_ba_bo, _, _, _ = score_clm_texts(pw_ba_bo, a_id, b_id, batch_size=4)

        def summarize_pw_rev(s_ab: list[float], s_ba: list[float]) -> dict:
            # In AB, positive => picks A (relevant). In BA, negative => picks B (relevant).
            ab_ok = sum(1 for x in s_ab if x > 0)
            ba_ok = sum(1 for x in s_ba if x < 0)
            # Consistent correct: BOTH orders pick relevant; order-flipped: AB and BA disagree on which doc wins!
            cons_ok = sum(1 for x, y in zip(s_ab, s_ba) if x > 0 and y < 0)
            flips = sum(1 for x, y in zip(s_ab, s_ba) if (x > 0) == (y > 0))
            avg_ok = sum(1 for x, y in zip(s_ab, s_ba) if (x - y) > 0)
            n = len(s_ab)
            return {
                "n_pairs": n,
                "ab_order_acc": round(ab_ok / n, 4),
                "ba_order_acc": round(ba_ok / n, 4),
                "order_consistent_correct_rate": round(cons_ok / n, 4),
                "order_flip_rate": round(flips / n, 4),
                "order_debiased_avg_acc": round(avg_ok / n, 4),
            }

        pairwise_rev_results = {
            "title_plus_body": summarize_pw_rev(s_ab_tb, s_ba_tb),
            "body_only": summarize_pw_rev(s_ab_bo, s_ba_bo),
        }

    # L15 representation distance diagnostic across P_q
    idx_lookup = {(it["qi"], it["di"]): idx for idx, it in enumerate(pairs_543)}
    norms = np.linalg.norm(l15_all, axis=1, keepdims=True)
    norms = np.where(norms > 1e-12, norms, 1.0)
    l15_norm = l15_all / norms
    pair_l15_dists = [
        1.0 - float(np.dot(l15_norm[idx_lookup[(p["qi"], p["rel_doc_idx"])]], l15_norm[idx_lookup[(p["qi"], p["dist_doc_idx"])]]))
        for p in pq_pairs
    ]

    hook15.remove()
    peak_alloc = round(torch.cuda.max_memory_allocated() / (1024**2), 2)
    peak_res = round(torch.cuda.max_memory_reserved() / (1024**2), 2)
    mem_after = get_process_memory_mib()
    del wrapper
    gc.collect()
    torch.cuda.empty_cache()
    smi_after = query_nvidia_smi()

    scores_out = {
        "primary_title_plus_body": sc_primary,
        "body_only": sc_body,
        "doc_first": sc_docfirst,
        "alt_true_false": sc_alt,
        "axis_role": sc_role,
        "axis_polarity": sc_pol,
        "axis_modality": sc_mod,
        "axis_scope": sc_scope,
    }
    meta = {
        "observer_id": "OBS_LFM3_RandomInit_LLR" if random_init else "OBS_LFM3_ZeroShot_LLR",
        "verbalizer_yes_no": [yes_str, no_str, yes_id, no_id],
        "verbalizer_true_false": [true_str, false_str, true_id, false_id],
        "verbalizer_a_b": [a_str, b_str, a_id, b_id],
        "model_load_ms": round(load_ms, 2),
        "truncated_primary": trunc_primary,
        "truncated_body_only": trunc_body,
        "repeatability_max_abs_diff": round(max_rep_diff, 8),
        "per_query_joint_batched_latency_ms": summarize_ms(joint_q_lats_ms),
        "unbatched_per_candidate_latency_ms": summarize_ms(unbatched_lats) if unbatched_lats else None,
        "mean_l15_end_cosine_dist_on_Pq": round(sum(pair_l15_dists) / len(pair_l15_dists), 6),
        "pairwise_candidate_order_reversal_control": pairwise_rev_results,
        "peak_cuda_allocated_mib": peak_alloc,
        "peak_cuda_reserved_mib": peak_res,
        "process_memory_mib": {"before": mem_before, "after": mem_after},
        "nvidia_smi_before": smi_before,
        "nvidia_smi_after": smi_after,
    }
    return scores_out, meta


def eval_observer_on_pq(scores_543: list[float], idx_lookup: dict[tuple[int, int], int], pq_pairs: list[dict], orig11_qids: set[str]) -> dict:
    tot = len(pq_pairs)
    ok = ties = 0
    ok_body_res = tot_body_res = 0
    ok_open_dir = tot_open_dir = 0
    ok_orig11 = tot_orig11 = 0
    ok_rem29 = tot_rem29 = 0
    ok_b3_inv = tot_b3_inv = 0
    ok_b3_corr = tot_b3_corr = 0
    by_fam = defaultdict(lambda: [0, 0])

    for p in pq_pairs:
        sr = scores_543[idx_lookup[(p["qi"], p["rel_doc_idx"])]]
        sd = scores_543[idx_lookup[(p["qi"], p["dist_doc_idx"])]]
        win = sr > sd
        tie = abs(sr - sd) <= 1e-9
        if win:
            ok += 1
        if tie:
            ties += 1
        by_fam[p["dist_tag"]][1] += 1
        if win:
            by_fam[p["dist_tag"]][0] += 1
        if p["body_only_underdetermined"]:
            tot_open_dir += 1
            if win:
                ok_open_dir += 1
        else:
            tot_body_res += 1
            if win:
                ok_body_res += 1
        if p["query_id"] in orig11_qids:
            tot_orig11 += 1
            if win:
                ok_orig11 += 1
        else:
            tot_rem29 += 1
            if win:
                ok_rem29 += 1
        if p["inverted_in_b3"]:
            tot_b3_inv += 1
            if win:
                ok_b3_inv += 1
        else:
            tot_b3_corr += 1
            if win:
                ok_b3_corr += 1

    return {
        "overall_98_pairs_acc": round(ok / tot, 4),
        "overall_98_wins_of_98": ok,
        "ties_of_98": ties,
        "body_only_resolvable_acc": round(ok_body_res / tot_body_res, 4) if tot_body_res else 0.0,
        "body_only_resolvable_wins": f"{ok_body_res}/{tot_body_res}",
        "open_direction_underdet_acc": round(ok_open_dir / tot_open_dir, 4) if tot_open_dir else 0.0,
        "open_direction_underdet_wins": f"{ok_open_dir}/{tot_open_dir}",
        "orig11_queries_acc": round(ok_orig11 / tot_orig11, 4) if tot_orig11 else 0.0,
        "rem29_queries_acc": round(ok_rem29 / tot_rem29, 4) if tot_rem29 else 0.0,
        "b3_currently_inverted_40_acc": round(ok_b3_inv / tot_b3_inv, 4) if tot_b3_inv else 0.0,
        "b3_currently_correct_58_preservation": round(ok_b3_corr / tot_b3_corr, 4) if tot_b3_corr else 0.0,
        "by_family_acc": {f: round(w / n, 4) for f, (w, n) in sorted(by_fam.items())},
    }


def eval_presentation_flip_rate(sc_a: list[float], sc_b: list[float], idx_lookup: dict[tuple[int, int], int], pq_pairs: list[dict]) -> float:
    flips = 0
    for p in pq_pairs:
        ir, id_ = idx_lookup[(p["qi"], p["rel_doc_idx"])], idx_lookup[(p["qi"], p["dist_doc_idx"])]
        da = sc_a[ir] - sc_a[id_]
        db = sc_b[ir] - sc_b[id_]
        if (da > 0) != (db > 0):
            flips += 1
    return round(flips / len(pq_pairs), 4)


def main() -> int:
    t0 = time.perf_counter()
    corpus_p = INST_DIR / "s01_exhaustive_corpus.json"
    queries_p = INST_DIR / "s01_exhaustive_queries.json"
    frozen_inv_p = RES_DIR / "s02a_f01_frozen_discovery_inventory.json"
    audit_p = RES_DIR / "s02d1_inversion_and_visibility_audit.json"
    for p in (corpus_p, queries_p, frozen_inv_p, audit_p, UB_MODEL_DIR, LFM3_MODEL_DIR):
        ensure_opened_only(p)

    corpus = json.loads(corpus_p.read_text(encoding="utf-8"))["docs"]
    queries = json.loads(queries_p.read_text(encoding="utf-8"))["queries"]
    frozen_inv = json.loads(frozen_inv_p.read_text(encoding="utf-8"))
    audit = json.loads(audit_p.read_text(encoding="utf-8"))

    n_docs = len(corpus)
    qid_to_idx = {q["query_id"]: i for i, q in enumerate(queries)}
    orig11_qids = {r["query_id"] for r in audit["original_22_inversions_audit"]["records"]}

    # Build flat 543-item list matching exact frozen inventory order
    pairs_543 = []
    for qi, qrow in enumerate(frozen_inv["queries"]):
        for c in qrow["candidates"]:
            pairs_543.append({"qi": qi, "query_id": qrow["query_id"], "di": c["doc_idx"], "doc_id": c["doc_id"]})
    assert len(pairs_543) == 543
    idx_lookup = {(it["qi"], it["di"]): i for i, it in enumerate(pairs_543)}

    pq_pairs = []
    for qid, plist in audit["complete_fixed_pair_inventory_P_q"]["pairs_by_query"].items():
        qi = qid_to_idx[qid]
        for p in plist:
            p2 = dict(p)
            p2["qi"] = qi
            pq_pairs.append(p2)
    assert len(pq_pairs) == 98

    # Corpus IDF
    df = Counter()
    for d in corpus:
        for t in set(tok_plain(f"{d['title']} {d['text']}")):
            df[t] += 1
    idf = {t: math.log((n_docs + 1.0) / (c + 1.0)) + 1.0 for t, c in df.items()}

    print("1/5 Running Deterministic CPU observers (OBS_DetRelRules, OBS_TokenPosFeatures)...", flush=True)
    det_sc, tok_sc, det_meta = run_deterministic_observers(pairs_543, queries, corpus, idf, n_docs)

    print("2/5 Running UltraBERT-150M Zero-Shot MLM + Joint Rep Diagnostic...", flush=True)
    ub_sc, ub_meta = run_ultrabert_observer(pairs_543, queries, corpus, pq_pairs, random_init=False)

    print("3/5 Running UltraBERT-150M Matched Random-Weight Control...", flush=True)
    ub_rand_sc, ub_rand_meta = run_ultrabert_observer(pairs_543, queries, corpus, pq_pairs, random_init=True)

    print("4/5 Running LFM3-1.7B-Base Zero-Shot LLR + Axes + Pairwise Reversal Control...", flush=True)
    lfm_sc, lfm_meta = run_lfm3_observer(pairs_543, queries, corpus, pq_pairs, random_init=False)

    print("5/5 Running LFM3-1.7B-Base Matched Random-Weight Control...", flush=True)
    lfm_rand_sc, lfm_rand_meta = run_lfm3_observer(pairs_543, queries, corpus, pq_pairs, random_init=True)

    # Evaluate every observer & control on the exact committed 98-pair P_q inventory
    eval_table = {
        "OBS_DetRelRules_TitleBody": eval_observer_on_pq(det_sc["title_plus_body"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_DetRelRules_BodyOnly": eval_observer_on_pq(det_sc["body_only"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_TokenPosFeatures_TitleBody": eval_observer_on_pq(tok_sc["title_plus_body"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_TokenPosFeatures_BodyOnly": eval_observer_on_pq(tok_sc["body_only"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_UltraBERT_ZeroShot_Primary_TitleBody": eval_observer_on_pq(ub_sc["primary_title_plus_body"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_UltraBERT_ZeroShot_BodyOnly": eval_observer_on_pq(ub_sc["body_only"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_UltraBERT_ZeroShot_DocFirst": eval_observer_on_pq(ub_sc["doc_first"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_UltraBERT_ZeroShot_TrueFalse": eval_observer_on_pq(ub_sc["alt_true_false"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_UltraBERT_RandomInit_Primary_TitleBody": eval_observer_on_pq(ub_rand_sc["primary_title_plus_body"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_UltraBERT_RandomInit_BodyOnly": eval_observer_on_pq(ub_rand_sc["body_only"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_UltraBERT_JointQDCos_Diag_Frozen": eval_observer_on_pq(ub_sc["joint_qd_cos_diag"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_UltraBERT_JointQDCos_Diag_Random": eval_observer_on_pq(ub_rand_sc["joint_qd_cos_diag"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_ZeroShot_Primary_TitleBody": eval_observer_on_pq(lfm_sc["primary_title_plus_body"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_ZeroShot_BodyOnly": eval_observer_on_pq(lfm_sc["body_only"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_ZeroShot_DocFirst": eval_observer_on_pq(lfm_sc["doc_first"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_ZeroShot_AltTrueFalse": eval_observer_on_pq(lfm_sc["alt_true_false"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_ZeroShot_Axis_Role": eval_observer_on_pq(lfm_sc["axis_role"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_ZeroShot_Axis_Polarity_Negated": eval_observer_on_pq([-x for x in lfm_sc["axis_polarity"]], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_ZeroShot_Axis_Modality": eval_observer_on_pq(lfm_sc["axis_modality"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_ZeroShot_Axis_Scope": eval_observer_on_pq(lfm_sc["axis_scope"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_RandomInit_Primary_TitleBody": eval_observer_on_pq(lfm_rand_sc["primary_title_plus_body"], idx_lookup, pq_pairs, orig11_qids),
        "OBS_LFM3_RandomInit_BodyOnly": eval_observer_on_pq(lfm_rand_sc["body_only"], idx_lookup, pq_pairs, orig11_qids),
    }

    presentation_sensitivity = {
        "UltraBERT_Primary_vs_BodyOnly_flip_rate": eval_presentation_flip_rate(ub_sc["primary_title_plus_body"], ub_sc["body_only"], idx_lookup, pq_pairs),
        "UltraBERT_Primary_vs_DocFirst_flip_rate": eval_presentation_flip_rate(ub_sc["primary_title_plus_body"], ub_sc["doc_first"], idx_lookup, pq_pairs),
        "UltraBERT_Primary_vs_TrueFalse_flip_rate": eval_presentation_flip_rate(ub_sc["primary_title_plus_body"], ub_sc["alt_true_false"], idx_lookup, pq_pairs),
        "LFM3_Primary_vs_BodyOnly_flip_rate": eval_presentation_flip_rate(lfm_sc["primary_title_plus_body"], lfm_sc["body_only"], idx_lookup, pq_pairs),
        "LFM3_Primary_vs_DocFirst_flip_rate": eval_presentation_flip_rate(lfm_sc["primary_title_plus_body"], lfm_sc["doc_first"], idx_lookup, pq_pairs),
        "LFM3_Primary_vs_AltTrueFalse_flip_rate": eval_presentation_flip_rate(lfm_sc["primary_title_plus_body"], lfm_sc["alt_true_false"], idx_lookup, pq_pairs),
        "LFM3_Pairwise_AB_vs_BA_control": lfm_meta["pairwise_candidate_order_reversal_control"],
    }

    # Save raw 543-item observer scores for conditional S02-D2
    raw_scores_out = {
        "schema": "neon.standalone.s02d1_observer_scores.v1",
        "n_pairs": len(pairs_543),
        "pairs_index": pairs_543,
        "observers": {
            "OBS_DetRelRules": det_sc,
            "OBS_TokenPosFeatures": tok_sc,
            "OBS_UltraBERT_ZeroShot_MLM": ub_sc,
            "OBS_UltraBERT_RandomInit_MLM": ub_rand_sc,
            "OBS_LFM3_ZeroShot_LLR": lfm_sc,
            "OBS_LFM3_RandomInit_LLR": lfm_rand_sc,
        },
    }
    (RES_DIR / "s02d1_observer_scores.json").write_text(json.dumps(raw_scores_out) + "\n", encoding="utf-8")

    summary_out = {
        "schema": "neon.standalone.s02d1_observation_results.v1",
        "stage": "NEON-S02-D1",
        "runtime_seconds": round(time.perf_counter() - t0, 2),
        "evaluation_on_98_fixed_pairs_P_q": eval_table,
        "presentation_and_decision_surface_controls": presentation_sensitivity,
        "representation_and_resource_manifest": {
            "deterministic_cpu": det_meta,
            "ultrabert_frozen": ub_meta,
            "ultrabert_random": ub_rand_meta,
            "lfm3_frozen": lfm_meta,
            "lfm3_random": lfm_rand_meta,
        },
    }
    (RES_DIR / "s02d1_observation_results.json").write_text(json.dumps(summary_out, indent=2) + "\n", encoding="utf-8")

    print("\n=== NEON-S02-D1 RELATIONAL OBSERVATION LADDER (Complete 98-Pair Fixed Inventory P_q) ===", flush=True)
    for k, v in eval_table.items():
        print(
            f"{k:44} | all98={v['overall_98_pairs_acc']:6.2%} ({v['overall_98_wins_of_98']:2d}/98) | bodyRes={v['body_only_resolvable_acc']:6.2%} | openDir={v['open_direction_underdet_acc']:6.2%} | b3Inv={v['b3_currently_inverted_40_acc']:6.2%} | b3Pres={v['b3_currently_correct_58_preservation']:6.2%} | fam={v['by_family_acc']}",
            flush=True,
        )
    print("\n=== PRESENTATION & ORDER-REVERSAL SENSITIVITY ===", flush=True)
    print(json.dumps(presentation_sensitivity, indent=2), flush=True)
    print(f"\nDone S02-D1 in {summary_out['runtime_seconds']}s", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
