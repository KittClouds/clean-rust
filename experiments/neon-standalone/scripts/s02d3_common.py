#!/usr/bin/env python3
"""Shared feature extraction, frozen backbone wrappers, factorized multi-head readouts,
and operation-conditioned scoring utilities for NEON-S02-D3.

Strictly enforces opened-only custody and immutable frozen backbone weights.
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
import torch
import torch.nn as nn

ROOT = Path(r"c:\code land\clean-rust")
SD = ROOT / "experiments" / "neon-standalone"
INST_DIR = SD / "instrument"
RES_DIR = SD / "results"
D3_DATA_DIR = SD / "d3_teaching_data"
D3_CACHE_DIR = SD / "d3_cache"
D3_MODELS_DIR = SD / "d3_models"

UB_MODEL_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model")
LFM3_MODEL_DIR = ROOT / "experiments" / "ff-lfm3-00" / "model"
EXPECTED_UB_WEIGHTS_SHA = "cade6bc9f5a0e7430a323fa2a0065a7d851b1751fa55b3df5a56212b6e084f44"
EXPECTED_LFM3_WEIGHTS_SHA = "61a3f541d65b03a2180d08964bf0d55e349463a2706032814d455ae046bc8b59"

RANDOM_BACKBONE_SEED = 20261124
COMMITTED_SEEDS = [101, 202, 303]
MAX_SEQ_LEN = 384

HEAD_SPECS = [
    ("z_role", ["match", "reversed", "unresolved_or_na"]),
    ("z_polarity", ["affirmed", "negated_or_contradicted", "na"]),
    ("z_modality", ["match", "mismatch", "na"]),
    ("z_scope", ["match", "mismatch", "na"]),
    ("z_compatibility", ["compatible", "incompatible", "neutral_unrelated", "unresolved"]),
    ("z_sufficiency", ["sufficient", "partial", "insufficient", "unresolved"]),
]
HEAD_SIZES = [len(labels) for _, labels in HEAD_SPECS]
TOTAL_LOGITS = sum(HEAD_SIZES)  # 20
HEAD_LABEL_TO_IDX = {h: {lbl: i for i, lbl in enumerate(lbls)} for h, lbls in HEAD_SPECS}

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

# Domain-agnostic English / systems engineering cue sets (ZERO Neon/Phoenix/Frizz terms)
NEG_CUES = {
    "not", "never", "without", "no", "neither", "nor", "fail", "failed", "fails", "failing",
    "failure", "regression", "broke", "broken", "refuted", "disproven", "rejected", "prohibited",
    "prohibits", "banned", "disallows", "forbidden", "disallowed", "abort", "aborts", "crash",
    "fault", "error", "errors", "timeout", "panic", "overflow", "breach", "shortfall", "loss",
    "drop", "seizure", "clog", "drift", "mismatch", "violation", "omitted", "omitting", "omits",
    "unrecoverable", "unresolved", "below", "fatal", "severe", "suffered", "interrupted",
}
POS_CUES = {
    "passed", "preserved", "confirmed", "verified", "sustained", "kept", "intact", "healthy",
    "clean", "cleanly", "permits", "permitted", "allowed", "authorized", "approves", "succeeded",
    "accepted", "achieved", "zero", "nominal", "validated", "above", "exceeding", "retained",
}
DEONTIC_MUST_CUES = {
    "must", "mandatory", "mandate", "obligated", "required", "halt", "closed", "strictly",
    "forbidden", "prohibited", "prohibits", "banned", "disallows", "disallowed", "abort", "refuse",
}
DEONTIC_MAY_CUES = {
    "may", "optional", "optionally", "warning", "warnings", "advisory", "permitted", "allowed",
    "continue", "proceed", "soft", "guideline", "permits", "authorized", "approves",
}
EPISTEMIC_UNRUN_CUES = {
    "untouched", "unopened", "unrun", "unexecuted", "unexercised", "unmeasured", "sealed", "hold",
}
EPISTEMIC_RUN_CUES = {
    "executed", "completed", "completion", "ran", "run", "tested", "testing", "trial", "trials",
    "scored", "evaluated", "evaluation",
}
SCOPE_ACTIVE_CUES = {"active", "current", "updated", "revised", "superseded", "superseding", "replaced"}
SCOPE_STALE_CUES = {"deprecated", "retired", "obsolete", "legacy", "prior", "before", "archived", "earlier"}
OP_INCIDENT_CUES = {"crash", "trace", "traces", "dump", "fault", "incident", "error", "stack", "panic", "oom", "fatal", "failure"}
OP_ROUTINE_CUES = {"audit", "checklist", "summary", "routine", "startup", "inspection", "certificate", "maintenance", "inventory", "supply", "logistics", "repair", "suite"}
DIR_VERBS_FWD = {"triggers", "feeds", "supervises", "drives", "routes", "governs", "dispatches", "activates", "commands", "gates", "invokes", "filters", "precedes", "before", "prior", "upstream", "inside", "within", "nested", "enclosed"}
DIR_VERBS_REV = {"contains", "encloses", "wraps", "surrounds", "follows", "after", "subsequent", "downstream", "depends", "consumes"}
INVERSE_DIR_PAIRS = [
    ({"inside", "within", "nested", "enclosed"}, {"contains", "encloses", "wraps", "surrounds"}),
    ({"before", "precedes", "prior", "upstream"}, {"after", "follows", "subsequent", "downstream"}),
    ({"depends"}, {"consumes", "feeds"}),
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


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def ensure_opened_only(path: Path) -> None:
    low = str(path).lower()
    for bad in ("validation", "held_out", "heldout", "witness", "ff-wtns"):
        if bad in low:
            raise RuntimeError(f"S02-D3 custody violation: refused protected path {path}")


def tok_plain(text: str) -> list[str]:
    return re.findall(r"[a-z0-9_]+", text.lower())


def tok_ident(text: str) -> list[str]:
    return re.findall(r"[a-z0-9]+(?:[-_][a-z0-9]+)+", text.lower())


def char_ngrams(text: str) -> Counter:
    s = re.sub(r"\s+", " ", text.lower()).strip()
    c = Counter()
    for n in (3, 4, 5):
        if len(s) >= n:
            for i in range(len(s) - n + 1):
                c[s[i : i + n]] += 1
    return c


class TrainOnlyLexicalStats:
    """Word and character n-gram IDF fitted strictly on isolated D3a training documents."""

    def __init__(self, word_idf: dict[str, float], char_idf: dict[str, float], default_word_idf: float, default_char_idf: float):
        self.word_idf = word_idf
        self.char_idf = char_idf
        self.default_word_idf = default_word_idf
        self.default_char_idf = default_char_idf

    @classmethod
    def fit(cls, train_docs: list[str]) -> "TrainOnlyLexicalStats":
        n = max(1, len(train_docs))
        w_df = Counter()
        c_df = Counter()
        for doc in train_docs:
            for t in set(tok_plain(doc)):
                w_df[t] += 1
            for g in char_ngrams(doc).keys():
                c_df[g] += 1
        word_idf = {t: math.log((n + 1.0) / (c + 1.0)) + 1.0 for t, c in w_df.items()}
        char_idf = {g: math.log((n + 1.0) / (c + 1.0)) + 1.0 for g, c in c_df.items()}
        def_idf = math.log(n + 1.0) + 1.0
        return cls(word_idf, char_idf, def_idf, def_idf)

    def to_dict(self) -> dict:
        return {
            "word_idf": self.word_idf,
            "char_idf": self.char_idf,
            "default_word_idf": self.default_word_idf,
            "default_char_idf": self.default_char_idf,
        }

    @classmethod
    def from_dict(cls, d: dict) -> "TrainOnlyLexicalStats":
        return cls(d["word_idf"], d["char_idf"], float(d["default_word_idf"]), float(d["default_char_idf"]))

    def char_cosine(self, q: str, d: str) -> float:
        cq, cd = char_ngrams(q), char_ngrams(d)
        if not cq or not cd:
            return 0.0
        dot = 0.0
        nq = 0.0
        nd = 0.0
        for g, v in cq.items():
            w = (1.0 + math.log(v)) * self.char_idf.get(g, self.default_char_idf)
            nq += w * w
            if g in cd:
                wd = (1.0 + math.log(cd[g])) * self.char_idf.get(g, self.default_char_idf)
                dot += w * wd
        for g, v in cd.items():
            wd = (1.0 + math.log(v)) * self.char_idf.get(g, self.default_char_idf)
            nd += wd * wd
        denom = math.sqrt(nq * nd)
        return dot / denom if denom > 1e-12 else 0.0


def _detect_passive(text_low: str) -> bool:
    return bool(re.search(r"\b(?:is|was|are|were|been)\s+(?:\w+\s+){0,2}\w+(?:ed|en)\s+(?:\w+\s+){0,2}by\b", text_low))


def _stage_tokens(text_low: str) -> list[tuple[str, str]]:
    """Extracts (prefix, identifier) pairs like ('phase', '1'), ('gate', 'a'), ('build', '20'), ('iteration', '3')."""
    out = []
    for m in re.finditer(r"\b([a-z]{2,14})[-_\s]+([a-z0-9]{1,4}\d+|\d+[a-z0-9]*|[a-z])\b", text_low):
        pref, val = m.group(1), m.group(2)
        if pref in ("phase", "stage", "gate", "build", "iteration", "epoch", "pass", "window", "season", "block", "passwin", "dockstage", "dispatch", "batch", "voyage", "tariff", "assay", "schema", "cycle", "cropplan", "timetable", "flightsw", "tier", "rev", "version"):
            out.append((pref, val))
    return out


def extract_cpu_lexpos_one(q_text: str, d_body: str, lex_stats: TrainOnlyLexicalStats) -> np.ndarray:
    q_low, d_low = q_text.lower(), d_body.lower()
    q_toks = tok_plain(q_text)
    d_toks = tok_plain(d_body)
    q_ct = [t for t in q_toks if t not in STOPWORDS]
    d_ct = [t for t in d_toks if t not in STOPWORDS]
    q_set, d_set = set(q_ct), set(d_ct)

    union = len(q_set | d_set)
    jacc = len(q_set & d_set) / union if union else 0.0
    q_cov = len(q_set & d_set) / len(q_set) if q_set else 0.0
    d_cov = len(q_set & d_set) / len(d_set) if d_set else 0.0
    q_idf_sum = sum(lex_stats.word_idf.get(t, lex_stats.default_word_idf) for t in q_set)
    idf_q_cov = sum(lex_stats.word_idf.get(t, lex_stats.default_word_idf) for t in q_set if t in d_set) / q_idf_sum if q_idf_sum > 0 else 0.0

    pm = defaultdict(list)
    for i, t in enumerate(d_toks):
        pm[t].append(i)
    if len(q_ct) >= 2:
        bgs = [(q_ct[i], q_ct[i + 1]) for i in range(len(q_ct) - 1)]
        bg_prox = sum(1 for a, b in bgs if pm.get(a) and pm.get(b) and any(abs(ia - ib) <= 6 for ia in pm[a] for ib in pm[b])) / len(bgs)
    else:
        bg_prox = 0.0

    if len(q_ct) >= 3:
        tgs = {tuple(q_ct[i : i + 3]) for i in range(len(q_ct) - 2)}
        d_tgs = {tuple(d_ct[i : i + 3]) for i in range(len(d_ct) - 2)}
        tg_rate = len(tgs & d_tgs) / len(tgs)
    else:
        tg_rate = 0.0

    shared_sorted = sorted(q_set & d_set, key=lambda t: (-lex_stats.word_idf.get(t, lex_stats.default_word_idf), t))
    order_agree = 0.0
    if len(shared_sorted) >= 2:
        a, b = shared_sorted[0], shared_sorted[1]
        order_agree = 1.0 if ((q_toks.index(a) < q_toks.index(b)) == (pm[a][0] < pm[b][0])) else -1.0

    len_ratio = min(len(q_toks), len(d_toks)) / max(1, max(len(q_toks), len(d_toks)))
    log_lq = math.log1p(len(q_toks))
    log_ld = math.log1p(len(d_toks))
    char_cos = lex_stats.char_cosine(q_text, d_body)

    q_ids = set(tok_ident(q_text))
    d_ids = set(tok_ident(d_body))
    id_q_cov = len(q_ids & d_ids) / len(q_ids) if q_ids else q_cov
    id_extra_d = math.log1p(len(d_ids - q_ids))

    shared_q_pos = [i / max(1, len(q_toks)) for i, t in enumerate(q_toks) if t in d_set]
    shared_d_pos = [i / max(1, len(d_toks)) for i, t in enumerate(d_toks) if t in q_set]
    fq_pos = shared_q_pos[0] if shared_q_pos else 1.0
    fd_pos = shared_d_pos[0] if shared_d_pos else 1.0
    ld_pos = shared_d_pos[-1] if shared_d_pos else 0.0

    q_st = _stage_tokens(q_low)
    d_st = _stage_tokens(d_low)
    q_st_set, d_st_set = set(q_st), set(d_st)
    num_ver_match = len(q_st_set & d_st_set) / len(q_st_set) if q_st_set else 0.0
    num_ver_mismatch = 0.0
    for pref, qv in q_st_set:
        d_vals = {dv for dp, dv in d_st_set if dp == pref}
        if d_vals and qv not in d_vals:
            num_ver_mismatch = 1.0
            break

    q_has_premise = 1.0 if re.search(r"\b(?:given|assuming|premise|knowing|presuming|because|taking as fixed|under the stated|starting from|when)\b", q_low) else 0.0
    q_has_open_dir = 1.0 if (
        q_has_premise < 0.5
        and bool(re.search(r"\b(?:which direction|which way|between\s+\S+.*?\band\b|or does|or the reverse|relative to|which subsystem acts upstream)\b", q_low))
    ) else 0.0

    return np.array([
        jacc, q_cov, d_cov, idf_q_cov, bg_prox, tg_rate, order_agree,
        len_ratio, log_lq, log_ld, char_cos, id_q_cov, id_extra_d,
        fq_pos, fd_pos, ld_pos, num_ver_match, num_ver_mismatch,
        q_has_open_dir, q_has_premise,
    ], dtype=np.float32)


def extract_cpu_detrel_one(q_text: str, q_op: str, d_body: str, lex_stats: TrainOnlyLexicalStats) -> np.ndarray:
    q_low, d_low = q_text.lower(), d_body.lower()
    q_toks = tok_plain(q_text)
    d_toks = tok_plain(d_body)
    q_set, d_set = set(q_toks), set(d_toks)

    # 1. Polarity / failure vs preservation cues
    q_neg = min(3, len(q_set & NEG_CUES)) / 3.0
    d_neg = min(3, len(d_set & NEG_CUES)) / 3.0
    q_pos = min(3, len(q_set & POS_CUES)) / 3.0
    d_pos = min(3, len(d_set & POS_CUES)) / 3.0
    op_expects_neg = 1.0 if q_op in ("failure_identification", "refutation_lookup", "policy_prohibition", "defect_identification") else 0.0
    op_expects_pos = 1.0 if q_op in ("success_identification",) else 0.0
    q_eff_neg = max(q_neg, op_expects_neg)
    q_eff_pos = max(q_pos, op_expects_pos)
    pol_both_neg = q_eff_neg * d_neg
    pol_neg_vs_pos = q_eff_neg * d_pos
    pol_both_pos = q_eff_pos * d_pos
    pol_pos_vs_neg = q_eff_pos * d_neg

    # 2. Deontic modality (must/prohibit vs may/optional/warning)
    q_must = 1.0 if (q_set & DEONTIC_MUST_CUES) else 0.0
    q_may = 1.0 if (q_set & DEONTIC_MAY_CUES) else 0.0
    d_must = 1.0 if (d_set & DEONTIC_MUST_CUES) else 0.0
    d_may = 1.0 if (d_set & DEONTIC_MAY_CUES) else 0.0
    mod_match = 1.0 if ((q_must and d_must and not d_may) or (q_may and d_may and not d_must)) else 0.0
    mod_mismatch = 1.0 if ((q_must and d_may and not d_must) or (q_may and d_must and not d_may)) else 0.0

    # 3. Epistemic status (unrun/untouched vs executed/refuted)
    q_unrun = 1.0 if (q_set & EPISTEMIC_UNRUN_CUES) else 0.0
    q_run = 1.0 if (q_set & EPISTEMIC_RUN_CUES) else 0.0
    d_unrun = 1.0 if (d_set & EPISTEMIC_UNRUN_CUES) else 0.0
    d_run = 1.0 if (d_set & EPISTEMIC_RUN_CUES) else 0.0
    epi_match = 1.0 if ((q_unrun and d_unrun and not d_run) or (q_run and not q_unrun and d_run and not d_unrun)) else 0.0
    epi_mismatch = 1.0 if ((q_unrun and d_run and not d_unrun) or (q_run and not q_unrun and d_unrun and not d_run)) else 0.0

    # 4. Canonicalized directional role agreement (handles active/passive + inverse predicates!)
    q_has_dir = 1.0 if (q_set & (DIR_VERBS_FWD | DIR_VERBS_REV)) else 0.0
    d_passive = 1.0 if _detect_passive(d_low) else 0.0
    q_passive = 1.0 if _detect_passive(q_low) else 0.0

    inv_flip = 0.0
    for s1, s2 in INVERSE_DIR_PAIRS:
        if ((q_set & s1) and (d_set & s2) and not (d_set & s1)) or ((q_set & s2) and (d_set & s1) and not (d_set & s2)):
            inv_flip = 1.0
            break

    # Find top-2 shared entity/identifier tokens (prefer hyphenated IDs, else highest-IDF content tokens)
    q_id_list = tok_ident(q_text)
    d_id_list = tok_ident(d_body)
    shared_ids = [x for x in dict.fromkeys(q_id_list) if x in set(d_id_list)]
    canon_role_dir = 0.0
    if len(shared_ids) >= 2:
        e1, e2 = shared_ids[0], shared_ids[1]
        raw_same = (q_low.find(e1) < q_low.find(e2)) == (d_low.find(e1) < d_low.find(e2))
        eff_flip = (q_passive != d_passive) ^ (inv_flip > 0.5)
        canon_role_dir = (-1.0 if raw_same else 1.0) if eff_flip else (1.0 if raw_same else -1.0)
    else:
        q_ct = [t for t in q_toks if t not in STOPWORDS]
        shared_ct = sorted(set(q_ct) & set(d_toks), key=lambda t: (-lex_stats.word_idf.get(t, lex_stats.default_word_idf), t))
        if len(shared_ct) >= 2:
            e1, e2 = shared_ct[0], shared_ct[1]
            raw_same = (q_toks.index(e1) < q_toks.index(e2)) == (d_toks.index(e1) < d_toks.index(e2))
            eff_flip = (q_passive != d_passive) ^ (inv_flip > 0.5)
            canon_role_dir = (-1.0 if raw_same else 1.0) if eff_flip else (1.0 if raw_same else -1.0)

    # 5. Lifecycle / operational scope
    q_act_sc = 1.0 if (q_set & SCOPE_ACTIVE_CUES) else 0.0
    d_act_sc = 1.0 if (d_set & SCOPE_ACTIVE_CUES) else 0.0
    d_stale_sc = 1.0 if (d_set & SCOPE_STALE_CUES) else 0.0
    scope_stale_conflict = 1.0 if (q_act_sc and d_stale_sc and not d_act_sc) else 0.0

    q_inc = 1.0 if (q_set & OP_INCIDENT_CUES) else 0.0
    d_inc = 1.0 if (d_set & OP_INCIDENT_CUES) else 0.0
    d_rout = 1.0 if (d_set & OP_ROUTINE_CUES) else 0.0
    op_inc_mismatch = 1.0 if (q_inc and d_rout and not d_inc) else 0.0

    # 6. Open-direction assertion detection (for mandatory unresolved abstention)
    q_has_premise = 1.0 if re.search(r"\b(?:given|assuming|premise|knowing|presuming|because|taking as fixed|under the stated|starting from|when)\b", q_low) else 0.0
    q_open_dir = 1.0 if (
        q_has_premise < 0.5
        and bool(re.search(r"\b(?:which direction|which way|between\s+\S+.*?\band\b|or does|or the reverse|relative to|which subsystem acts upstream)\b", q_low))
    ) else 0.0
    d_has_dir_claim = 1.0 if (len(shared_ids) >= 2 or (len(set(q_toks) & set(d_toks) - STOPWORDS) >= 3 and bool(d_set & (DIR_VERBS_FWD | DIR_VERBS_REV | {"initiates", "dispatches", "forwards", "acts", "gates"})))) else 0.0
    open_dir_claim_active = q_open_dir * d_has_dir_claim

    # 7. Partial/omission cue in doc
    d_partial_cue = 1.0 if re.search(r"\b(?:documented elsewhere|without specifying|omitted here|background summary|overview note|summary sheet)\b", d_low) else 0.0

    return np.array([
        q_neg, d_neg, q_pos, d_pos, pol_both_neg, pol_neg_vs_pos, pol_both_pos, pol_pos_vs_neg,
        q_must, q_may, d_must, d_may, mod_match, mod_mismatch,
        q_unrun, d_unrun, d_run, epi_match, epi_mismatch,
        q_has_dir, d_passive, inv_flip, canon_role_dir,
        scope_stale_conflict, op_inc_mismatch, q_open_dir, open_dir_claim_active, d_partial_cue,
    ], dtype=np.float32)


def extract_cpu_matrices(items: list[dict], lex_stats: TrainOnlyLexicalStats) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    x_lex = np.stack([extract_cpu_lexpos_one(it["query_text"], it["doc_body"], lex_stats) for it in items], axis=0)
    x_rel = np.stack([extract_cpu_detrel_one(it["query_text"], it["requested_operation"], it["doc_body"], lex_stats) for it in items], axis=0)
    x_comb = np.concatenate([x_lex, x_rel], axis=1)
    return x_lex, x_rel, x_comb


# =============================================================================
# NEURAL TOKEN-INTERACTION MAP STATISTICS M_ij = cos(h_i^q, h_j^d) (24 DIMS)
# =============================================================================
def compute_token_interaction_stats(hq_toks: torch.Tensor, hd_toks: torch.Tensor) -> np.ndarray:
    """hq_toks: [Lq, D], hd_toks: [Ld, D] (float32). Returns 24-dim summary vector."""
    if hq_toks.shape[0] == 0 or hd_toks.shape[0] == 0:
        return np.zeros(24, dtype=np.float32)
    hq = torch.nn.functional.normalize(hq_toks, p=2, dim=-1, eps=1e-6)
    hd = torch.nn.functional.normalize(hd_toks, p=2, dim=-1, eps=1e-6)
    M = torch.matmul(hq, hd.T)  # [Lq, Ld]
    m_flat = M.reshape(-1)
    qs = torch.quantile(m_flat, torch.tensor([0.25, 0.50, 0.75, 0.90], device=M.device))
    g_stats = [
        float(m_flat.mean()), float(m_flat.std(unbiased=False)),
        float(m_flat.min()), float(m_flat.max()),
        float(qs[0]), float(qs[1]), float(qs[2]), float(qs[3]),
    ]

    q_max, q_arg = M.max(dim=1)  # [Lq]
    q_qs = torch.quantile(q_max, torch.tensor([0.10, 0.50], device=M.device))
    q_stats = [
        float(q_max.mean()), float(q_max.std(unbiased=False)),
        float(q_max.min()), float(q_max.max()),
        float(q_qs[0]), float(q_qs[1]),
    ]

    d_max = M.max(dim=0).values  # [Ld]
    d_stats = [
        float(d_max.mean()), float(d_max.std(unbiased=False)),
        float(d_max.min()), float(torch.median(d_max)),
    ]

    Lq, Ld = M.shape
    if Lq >= 2 and Ld >= 2:
        qi_f = torch.linspace(0.0, 1.0, Lq, device=M.device)
        aj_f = q_arg.float() / max(1.0, float(Ld - 1))
        qc = qi_f - qi_f.mean()
        ac = aj_f - aj_f.mean()
        denom = float(torch.sqrt((qc * qc).sum() * (ac * ac).sum()))
        align_corr = float((qc * ac).sum()) / denom if denom > 1e-6 else 0.0
        mono_inc = float((q_arg[1:] >= q_arg[:-1]).float().mean())
    else:
        align_corr, mono_inc = 0.0, 0.5

    ii = torch.linspace(0.0, 1.0, Lq, device=M.device).unsqueeze(1)
    jj = torch.linspace(0.0, 1.0, Ld, device=M.device).unsqueeze(0)
    diag_mask = (torch.abs(ii - jj) < 0.25)
    anti_mask = (torch.abs(ii - (1.0 - jj)) < 0.25)
    diag_mean = float(M[diag_mask].mean()) if diag_mask.any() else g_stats[0]
    anti_mean = float(M[anti_mask].mean()) if anti_mask.any() else g_stats[0]
    p_attn = torch.softmax(M * 10.0, dim=1)
    attn_ent = float((-(p_attn * torch.log(p_attn.clamp_min(1e-8))).sum(dim=1)).mean()) / max(1.0, math.log(max(2, Ld)))

    align_stats = [align_corr, mono_inc, diag_mean, anti_mean, diag_mean - anti_mean, attn_ent]
    return np.array(g_stats + q_stats + d_stats + align_stats, dtype=np.float32)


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


def load_ultrabert_backbone(random_init: bool = False):
    from transformers import AutoConfig, AutoModel, AutoTokenizer

    ensure_opened_only(UB_MODEL_DIR)
    tok = AutoTokenizer.from_pretrained(str(UB_MODEL_DIR), local_files_only=True, trust_remote_code=True)
    if random_init:
        cfg = AutoConfig.from_pretrained(str(UB_MODEL_DIR), local_files_only=True, trust_remote_code=True)
        torch.manual_seed(RANDOM_BACKBONE_SEED)
        model = AutoModel.from_config(cfg, trust_remote_code=True)
        model.init_weights()
    else:
        model = AutoModel.from_pretrained(str(UB_MODEL_DIR), local_files_only=True, trust_remote_code=True)
    model.eval().to("cuda")
    for p in model.parameters():
        p.requires_grad_(False)
    return tok, model


def load_lfm3_backbone(random_init: bool = False):
    import transformers.utils.import_utils as _tf_iu
    from transformers import AutoModel, AutoTokenizer

    _tf_iu._triton_available = False
    ensure_opened_only(LFM3_MODEL_DIR)
    cfg = load_lfm3_config_local()
    tok = AutoTokenizer.from_pretrained(str(LFM3_MODEL_DIR), config=cfg, local_files_only=True, trust_remote_code=True)
    if tok.pad_token_id is None:
        tok.pad_token = tok.eos_token
    if random_init:
        torch.manual_seed(RANDOM_BACKBONE_SEED)
        model = AutoModel.from_config(cfg, trust_remote_code=True)
        model.init_weights()
        model = model.to(dtype=torch.bfloat16)
    else:
        model = AutoModel.from_pretrained(str(LFM3_MODEL_DIR), config=cfg, dtype=torch.bfloat16, local_files_only=True, trust_remote_code=True)
    model.eval().to("cuda")
    for p in model.parameters():
        p.requires_grad_(False)
    return tok, model


@torch.no_grad()
def extract_ultrabert_features(
    items: list[dict], tok, model, batch_size: int = 32, doc_field: str = "doc_body"
) -> tuple[np.ndarray, np.ndarray, dict]:
    """Returns (span_vecs [N, 3072], tok_inter_vecs [N, 24], timing_dict)."""
    cls_id = tok.cls_token_id if tok.cls_token_id is not None else 0
    sep_id = tok.sep_token_id if tok.sep_token_id is not None else (tok.eos_token_id if tok.eos_token_id is not None else 2)
    pad_id = tok.pad_token_id if tok.pad_token_id is not None else 0

    span_out = []
    inter_out = []
    torch.cuda.reset_peak_memory_stats()
    t0 = time.perf_counter()

    for start in range(0, len(items), batch_size):
        batch = items[start : start + batch_size]
        seqs, q_spans, d_spans = [], [], []
        for it in batch:
            q_ids = tok.encode(it["query_text"], add_special_tokens=False)[:96]
            d_ids = tok.encode(it[doc_field], add_special_tokens=False)[: MAX_SEQ_LEN - len(q_ids) - 3]
            if not q_ids:
                q_ids = [sep_id]
            if not d_ids:
                d_ids = [sep_id]
            seq = [cls_id] + q_ids + [sep_id] + d_ids + [sep_id]
            q_spans.append((1, 1 + len(q_ids)))
            d_spans.append((2 + len(q_ids), 2 + len(q_ids) + len(d_ids)))
            seqs.append(seq)
        max_l = max(len(s) for s in seqs)
        input_ids = torch.full((len(seqs), max_l), pad_id, dtype=torch.long, device="cuda")
        attn_mask = torch.zeros((len(seqs), max_l), dtype=torch.long, device="cuda")
        for i, s in enumerate(seqs):
            input_ids[i, : len(s)] = torch.tensor(s, dtype=torch.long, device="cuda")
            attn_mask[i, : len(s)] = 1

        with torch.amp.autocast("cuda", dtype=torch.bfloat16):
            out = model(input_ids=input_ids, attention_mask=attn_mask)
        H = out.last_hidden_state.float()  # [B, T, 768]
        for i in range(len(batch)):
            qs, qe = q_spans[i]
            ds, de = d_spans[i]
            hq_t = H[i, qs:qe]
            hd_t = H[i, ds:de]
            hq = hq_t.mean(dim=0)
            hd = hd_t.mean(dim=0)
            sv = torch.cat([hq, hd, hq - hd, hq * hd], dim=0).cpu().numpy().astype(np.float32)
            iv = compute_token_interaction_stats(hq_t, hd_t)
            span_out.append(sv)
            inter_out.append(iv)

    torch.cuda.synchronize()
    elapsed_ms = (time.perf_counter() - t0) * 1000.0
    telemetry = {
        "n_items": len(items),
        "batch_size": batch_size,
        "total_elapsed_ms": round(elapsed_ms, 3),
        "per_item_mean_ms": round(elapsed_ms / max(1, len(items)), 4),
        "gpu_peak_alloc_mib": round(torch.cuda.max_memory_allocated() / (1024**2), 2),
        "gpu_peak_reserved_mib": round(torch.cuda.max_memory_reserved() / (1024**2), 2),
    }
    return np.stack(span_out, axis=0), np.stack(inter_out, axis=0), telemetry


@torch.no_grad()
def extract_lfm3_features(
    items: list[dict], tok, model, batch_size: int = 16, doc_field: str = "doc_body"
) -> tuple[np.ndarray, np.ndarray, dict]:
    """Extracts 0.5 * (L14_full_attention + L15_conv) joint span pooling [N, 8192] + token interaction [N, 24]."""
    pad_id = tok.pad_token_id if tok.pad_token_id is not None else 0
    bos_ids = [tok.bos_token_id] if tok.bos_token_id is not None else []
    q_pref = tok.encode("Query: ", add_special_tokens=False)
    d_pref = tok.encode("\nDocument: ", add_special_tokens=False)

    span_out = []
    inter_out = []
    torch.cuda.reset_peak_memory_stats()
    t0 = time.perf_counter()

    for start in range(0, len(items), batch_size):
        batch = items[start : start + batch_size]
        seqs, q_spans, d_spans = [], [], []
        for it in batch:
            q_ids = tok.encode(it["query_text"], add_special_tokens=False)[:96]
            budget_d = MAX_SEQ_LEN - len(bos_ids) - len(q_pref) - len(q_ids) - len(d_pref)
            d_ids = tok.encode(it[doc_field], add_special_tokens=False)[: max(4, budget_d)]
            if not q_ids:
                q_ids = [pad_id]
            if not d_ids:
                d_ids = [pad_id]
            qs = len(bos_ids) + len(q_pref)
            qe = qs + len(q_ids)
            ds = qe + len(d_pref)
            de = ds + len(d_ids)
            seq = bos_ids + q_pref + q_ids + d_pref + d_ids
            seqs.append(seq)
            q_spans.append((qs, qe))
            d_spans.append((ds, de))

        max_l = max(len(s) for s in seqs)
        input_ids = torch.full((len(seqs), max_l), pad_id, dtype=torch.long, device="cuda")
        attn_mask = torch.zeros((len(seqs), max_l), dtype=torch.long, device="cuda")
        for i, s in enumerate(seqs):
            input_ids[i, : len(s)] = torch.tensor(s, dtype=torch.long, device="cuda")
            attn_mask[i, : len(s)] = 1

        out = model(input_ids=input_ids, attention_mask=attn_mask, output_hidden_states=True, use_cache=False)
        # hidden_states[0] is embeddings; hidden_states[15] is L14 (full_attention), hidden_states[16] is L15 (conv)
        H = 0.5 * (out.hidden_states[15].float() + out.hidden_states[16].float())  # [B, T, 2048]
        for i in range(len(batch)):
            qs, qe = q_spans[i]
            ds, de = d_spans[i]
            hq_t = H[i, qs:qe]
            hd_t = H[i, ds:de]
            hq = hq_t.mean(dim=0)
            hd = hd_t.mean(dim=0)
            sv = torch.cat([hq, hd, hq - hd, hq * hd], dim=0).cpu().numpy().astype(np.float32)
            iv = compute_token_interaction_stats(hq_t, hd_t)
            span_out.append(sv)
            inter_out.append(iv)

    torch.cuda.synchronize()
    elapsed_ms = (time.perf_counter() - t0) * 1000.0
    telemetry = {
        "n_items": len(items),
        "batch_size": batch_size,
        "total_elapsed_ms": round(elapsed_ms, 3),
        "per_item_mean_ms": round(elapsed_ms / max(1, len(items)), 4),
        "gpu_peak_alloc_mib": round(torch.cuda.max_memory_allocated() / (1024**2), 2),
        "gpu_peak_reserved_mib": round(torch.cuda.max_memory_reserved() / (1024**2), 2),
    }
    return np.stack(span_out, axis=0), np.stack(inter_out, axis=0), telemetry


# =============================================================================
# FACTORIZED MULTI-HEAD READOUT ARCHITECTURES & OPERATION-CONDITIONED SELECTOR
# =============================================================================
class FactorizedReadout(nn.Module):
    def __init__(self, d_in: int, arch: str = "linear", hidden: int = 128, dropout: float = 0.15):
        super().__init__()
        self.d_in = d_in
        self.arch = arch
        self.hidden = hidden
        if arch == "linear":
            self.net = nn.Linear(d_in, TOTAL_LOGITS)
        elif arch == "small_mlp":
            self.net = nn.Sequential(
                nn.Linear(d_in, hidden),
                nn.LayerNorm(hidden),
                nn.GELU(),
                nn.Dropout(dropout),
                nn.Linear(hidden, TOTAL_LOGITS),
            )
        else:
            raise ValueError(f"Unknown arch: {arch}")

    def forward(self, x: torch.Tensor) -> list[torch.Tensor]:
        logits = self.net(x)
        return list(torch.split(logits, HEAD_SIZES, dim=-1))


def logits_to_head_probs(head_logits: list[torch.Tensor]) -> dict[str, np.ndarray]:
    out = {}
    for (hname, _), lg in zip(HEAD_SPECS, head_logits):
        out[hname] = torch.softmax(lg, dim=-1).cpu().numpy()
    return out


def operation_conditioned_score(probs_by_head: dict[str, np.ndarray], idx: int, requested_op: str) -> tuple[float, bool]:
    """Committed Section 4 selector F(Z_theta(q, d), o(q)).
    Returns (z_op in [-1, +1], abstained_bool).
    """
    pc = probs_by_head["z_compatibility"][idx]  # [compatible, incompatible, neutral_unrelated, unresolved]
    ps = probs_by_head["z_sufficiency"][idx]    # [sufficient, partial, insufficient, unresolved]
    pr = probs_by_head["z_role"][idx]           # [match, reversed, unresolved_or_na]
    pp = probs_by_head["z_polarity"][idx]       # [affirmed, negated_or_contradicted, na]
    pm = probs_by_head["z_modality"][idx]       # [match, mismatch, na]
    psc = probs_by_head["z_scope"][idx]         # [match, mismatch, na]

    # 1. Mandatory unresolved abstention gate
    if max(float(pc[3]), float(ps[3])) >= 0.45:
        return 0.0, True

    # 2. Factorized compatibility + sufficiency base score
    s_base = 0.65 * (float(pc[0]) - float(pc[1])) + 0.35 * (float(ps[0]) + 0.40 * float(ps[1]) - float(ps[2]))

    # 3. Operation-conditioned explicit axis adjustment
    s_axis = 0.0
    if requested_op in ("failure_identification", "refutation_lookup", "policy_prohibition", "defect_identification"):
        s_axis = 0.15 * (float(pp[1]) - float(pp[0]))
    elif requested_op == "success_identification":
        s_axis = 0.15 * (float(pp[0]) - float(pp[1]))
    elif requested_op == "relation_direction":
        s_axis = 0.15 * (float(pr[0]) - float(pr[1]))
    elif requested_op in ("contract_requirement", "status_distinction", "safety_invariant"):
        s_axis = 0.15 * (float(pm[0]) - float(pm[1]))
    elif requested_op in ("incident_diagnosis", "spec_lookup", "identifier_lookup", "flag_lookup", "config_lookup", "version_lookup"):
        s_axis = 0.15 * (float(psc[0]) - float(psc[1]))

    z_raw = max(-1.0, min(1.0, s_base + s_axis))
    if abs(z_raw) < 0.10:
        return 0.0, True
    return z_raw, False


def release_cuda_model(model, tok=None) -> None:
    del model
    if tok is not None:
        del tok
    gc.collect()
    if torch.cuda.is_available():
        torch.cuda.empty_cache()
