"""
Fabrique Runtime 00 — Python Twin.
Pure-NumPy vectorized runtime implementing the exact same FBRT00W1 weight format,
FBRT00P1 packet format, compile_negation_and_modality, dual-depth readout heads,
hybrid selective verification, and CLI contract as the Rust twin (`fabrique-runtime-00`).
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import re
import struct
import sys
import time
from typing import Any

import numpy as np

PREMISE_LABELS = ("SUPPORTED", "CONTRADICTED", "UNKNOWN")
ACTION_LABELS = ("APPLICABLE", "BLOCKED", "UNKNOWN")
_VALID_MODES = ("voice", "hybrid_full", "hybrid_checked")


# ==============================================================================
# Stage 1: Symbolic Negation/Modality Compiler & Span Builder (Pure Python)
# ==============================================================================

def compile_negation_and_modality(question_text: str) -> dict[str, str]:
    q = question_text.strip()
    is_neg = False

    if re.match(r"^Is it false that\s+", q):
        q = re.sub(r"^Is it false that\s+", "Is it true that ", q, count=1)
        is_neg = True
    elif re.match(r"^Is it disproven\b", q):
        q = re.sub(r"^Is it disproven\b", "Is it shown", q, count=1)
        is_neg = True
    elif re.search(r"\bdeny that\b", q):
        q = re.sub(r"\bdeny that\b", "show that", q, count=1)
        is_neg = True

    if re.search(r"\bcurrently not hold\b", q):
        q = re.sub(r"\bcurrently not hold\b", "currently hold", q)
        is_neg = True
    if re.search(r"\bdoes not hold\b", q):
        q = re.sub(r"\bdoes not hold\b", "holds", q)
        is_neg = True
    if re.search(r"\bdo not hold\b", q):
        q = re.sub(r"\bdo not hold\b", "hold", q)
        is_neg = True
    if re.search(r"\bis not holding\b", q):
        q = re.sub(r"\bis not holding\b", "is holding", q)
        is_neg = True
    if re.search(r"\bnot hold\b", q):
        q = re.sub(r"\bnot hold\b", "hold", q)
        is_neg = True

    q = re.sub(r"\b(confirm|verify|establish|show) whether\b", r"\1 that", q)
    return {
        "raw_question": question_text,
        "normalized_question": q,
        "operator_id": "NOT" if is_neg else "IDENTITY",
    }


def split_sentences(text: str) -> list[str]:
    parts = re.split(r"(?<=\.) ", text.strip())
    return [p for p in parts if p]


def word_spans(text: str, cs: int, ce: int) -> list[tuple[int, int]]:
    sub = text[cs:ce]
    out: list[tuple[int, int]] = []
    i = 0
    n = len(sub)
    delims = " ,.:;?"
    while i < n:
        while i < n and sub[i] in delims:
            i += 1
        if i >= n:
            break
        j = i
        while j < n and sub[j] not in delims:
            j += 1
        out.append((cs + i, cs + j))
        i = j
    return out


def contiguous_span_indices(n_words: int, max_span_words: int = 4) -> list[tuple[int, int]]:
    out: list[tuple[int, int]] = []
    for i in range(n_words):
        end_lim = min(n_words, i + max_span_words)
        for j in range(i, end_lim):
            out.append((i, j))
    return out


def span_text(text: str, w_spans: list[tuple[int, int]], pair: tuple[int, int]) -> str:
    return " ".join(text[w_spans[w][0] : w_spans[w][1]] for w in range(pair[0], pair[1] + 1))


def build_prompt_with_sentence_spans(sel_obs: str, norm_q: str) -> dict[str, Any]:
    sents = split_sentences(sel_obs)
    if len(sents) < 2:
        raise ValueError(f"Expected at least inventory + closure in: {sel_obs!r}")
    cand_sents = sents[:-2]
    inv_sent = sents[-2]
    clo_sent = sents[-1]

    prefix = "Observation: "
    cur = len(prefix)
    cand_spans: list[tuple[int, int]] = []
    inv_span = (0, 0)
    clo_span = (0, 0)
    for idx, s in enumerate(sents):
        cs = cur
        ce = cur + len(s)
        if idx < len(cand_sents):
            cand_spans.append((cs, ce))
        elif idx == len(cand_sents):
            inv_span = (cs, ce)
        else:
            clo_span = (cs, ce)
        cur = ce + 1

    obs_joined = " ".join(sents)
    q_prefix = f"{prefix}{obs_joined}\nQuestion: "
    full_text = f"{q_prefix}{norm_q}\nAnswer:"
    return {
        "text": full_text,
        "q_span": (len(q_prefix), len(q_prefix) + len(norm_q)),
        "inv_span": inv_span,
        "clo_span": clo_span,
        "cand_spans": cand_spans,
        "cand_sentences": cand_sents,
        "inv_sentence": inv_sent,
        "clo_sentence": clo_sent,
    }


# ==============================================================================
# Stage 2: Portable Weight Bundle (FBRT00W1) & Feature Packet (FBRT00P1) Loaders
# ==============================================================================

def _read_exact(f, n: int) -> bytes:
    b = f.read(n)
    if len(b) != n:
        raise EOFError(f"Expected {n} bytes, got {len(b)}")
    return b


def load_weight_bundle(path: Path) -> dict[str, Any]:
    with Path(path).open("rb") as f:
        magic = _read_exact(f, 8)
        if magic != b"FBRT00W1":
            raise ValueError(f"Invalid weights magic header: {magic!r}")
        hidden, dual_dim, max_span_words, rank, tau_dir, tau_q_ent, mix_w3, mix_wv = struct.unpack("<IIIIffff", _read_exact(f, 32))
        (n_tensors,) = struct.unpack("<I", _read_exact(f, 4))
        tensors: dict[str, np.ndarray] = {}
        for _ in range(n_tensors):
            (nlen,) = struct.unpack("<I", _read_exact(f, 4))
            name = _read_exact(f, nlen).decode("utf-8")
            (ndim,) = struct.unpack("<I", _read_exact(f, 4))
            shape = struct.unpack(f"<{ndim}I", _read_exact(f, 4 * ndim))
            numel = 1
            for d in shape:
                numel *= d
            arr = np.frombuffer(_read_exact(f, 4 * numel), dtype=np.float32).reshape(shape).copy()
            tensors[name] = arr

    def _stats(prefix: str) -> dict[str, np.ndarray]:
        return {sk: tensors[f"{prefix}.stats.{sk}"] for sk in ("c_m14", "c_s14", "c_m15", "c_s15", "q_m14", "q_s14", "q_m15", "q_s15")}

    def _span(prefix: str) -> dict[str, Any]:
        return {
            "len_bias": tensors[f"{prefix}.len_bias"],
            "pos_scale": float(tensors[f"{prefix}.pos_scale"][0]),
            "w_start_w": tensors[f"{prefix}.w_start.weight"][0],
            "w_start_b": float(tensors[f"{prefix}.w_start.bias"][0]),
            "w_end_w": tensors[f"{prefix}.w_end.weight"][0],
            "w_end_b": float(tensors[f"{prefix}.w_end.bias"][0]),
        }

    def _lin(prefix: str) -> tuple[np.ndarray, np.ndarray]:
        return tensors[f"{prefix}.weight"], tensors[f"{prefix}.bias"]

    return {
        "hidden": int(hidden),
        "dual_dim": int(dual_dim),
        "max_span_words": int(max_span_words),
        "rank": int(rank),
        "tau_dir": float(tau_dir),
        "tau_q_ent": float(tau_q_ent),
        "mix_w3": float(mix_w3),
        "mix_wv": float(mix_wv),
        "voice": {
            "stats": _stats("voice"),
            "s_sup": tensors["voice.s_sup"],
            "s_cmp": tensors["voice.s_cmp"],
            "c_p1": _span("voice.c_p1"),
            "c_p2": _span("voice.c_p2"),
            "q_p1": _span("voice.q_p1"),
            "q_p2": _span("voice.q_p2"),
            "proj_v": _lin("voice.proj_v"),
            "voice_mlp_0": _lin("voice.voice_mlp.0"),
            "voice_mlp_2": _lin("voice.voice_mlp.2"),
        },
        "antisym": {
            "stats": _stats("antisym"),
            "s_cmp": tensors["antisym.s_cmp"],
            "q_p1": _span("antisym.q_p1"),
            "q_p2": _span("antisym.q_p2"),
            "proj_ent": _lin("antisym.proj_ent"),
            "proj_ctx": _lin("antisym.proj_ctx"),
            "arg_head_0": _lin("antisym.arg_head.0"),
            "arg_head_2": _lin("antisym.arg_head.2"),
            "dir_head_0": _lin("antisym.dir_head.0"),
            "dir_head_2": _lin("antisym.dir_head.2"),
        },
    }


def load_packet_dataset(path: Path) -> dict[str, Any]:
    with Path(path).open("rb") as f:
        magic = _read_exact(f, 8)
        if magic != b"FBRT00P1":
            raise ValueError(f"Invalid packet magic header: {magic!r}")
        n_episodes, _n_prem_tot, hidden = struct.unpack("<III", _read_exact(f, 12))
        episodes: list[dict[str, Any]] = []
        for _ in range(n_episodes):
            eid_len, n_prem = struct.unpack("<II", _read_exact(f, 8))
            episode_id = _read_exact(f, eid_len).decode("utf-8")
            premises: list[dict[str, Any]] = []
            for _ in range(n_prem):
                premise_idx, q_len, sel_len, wq, sq, nc = struct.unpack("<IIIIII", _read_exact(f, 24))
                raw_question = _read_exact(f, q_len).decode("utf-8")
                sel_obs = _read_exact(f, sel_len).decode("utf-8")
                q14 = np.frombuffer(_read_exact(f, 4 * wq * hidden), dtype=np.float32).reshape(wq, hidden).copy()
                q15 = np.frombuffer(_read_exact(f, 4 * wq * hidden), dtype=np.float32).reshape(wq, hidden).copy()
                inv_hits = np.frombuffer(_read_exact(f, 4 * sq), dtype=np.float32).copy()
                cands: list[dict[str, Any]] = []
                for _ in range(nc):
                    wc, sc = struct.unpack("<II", _read_exact(f, 8))
                    c14 = np.frombuffer(_read_exact(f, 4 * wc * hidden), dtype=np.float32).reshape(wc, hidden).copy()
                    c15 = np.frombuffer(_read_exact(f, 4 * wc * hidden), dtype=np.float32).reshape(wc, hidden).copy()
                    eq_mat = np.frombuffer(_read_exact(f, 4 * sc * sq), dtype=np.float32).reshape(sc, sq).copy()
                    cands.append({"wc": wc, "sc": sc, "c14": c14, "c15": c15, "eq_mat": eq_mat})
                premises.append(
                    {
                        "premise_idx": premise_idx,
                        "raw_question": raw_question,
                        "sel_obs": sel_obs,
                        "wq": wq,
                        "sq": sq,
                        "q14": q14,
                        "q15": q15,
                        "inv_hits": inv_hits,
                        "cands": cands,
                    }
                )
            episodes.append({"episode_id": episode_id, "premises": premises})
    return {"hidden": int(hidden), "episodes": episodes}


# ==============================================================================
# Stage 3: Vectorized Dual-Depth Readout & Arbitration Engine
# ==============================================================================

_INV_SQRT2_F32 = np.float32(1.0 / math.sqrt(2.0))
_INV_SQRT2_F64 = 1.0 / math.sqrt(2.0)


def _norm_concat_dual(x14: np.ndarray, m14: np.ndarray, s14: np.ndarray, x15: np.ndarray, m15: np.ndarray, s15: np.ndarray) -> np.ndarray:
    z14 = (x14 - m14) / s14
    n14 = np.maximum(np.linalg.norm(z14, axis=-1, keepdims=True), np.float32(1e-6))
    z15 = (x15 - m15) / s15
    n15 = np.maximum(np.linalg.norm(z15, axis=-1, keepdims=True), np.float32(1e-6))
    return np.concatenate([(z14 / n14) * _INV_SQRT2_F32, (z15 / n15) * _INV_SQRT2_F32], axis=-1).astype(np.float32, copy=False)


def _make_pos(n_words: int) -> np.ndarray:
    return np.linspace(-1.0, 1.0, n_words, dtype=np.float32)


def _span_scores(head: dict[str, Any], words_dual: np.ndarray, pos: np.ndarray, pairs: list[tuple[int, int]]) -> tuple[int, float]:
    s_log = words_dual @ head["w_start_w"] + head["w_start_b"]
    e_log = words_dual @ head["w_end_w"] + head["w_end_b"]
    idx_s = np.fromiter((p[0] for p in pairs), dtype=np.int64, count=len(pairs))
    idx_e = np.fromiter((p[1] for p in pairs), dtype=np.int64, count=len(pairs))
    len_idx = idx_e - idx_s
    mid_pos = np.float32(0.5) * (pos[idx_s] + pos[idx_e])
    logits = s_log[idx_s] + e_log[idx_e] + head["len_bias"][len_idx] + np.float32(head["pos_scale"]) * mid_pos
    best_idx = int(np.argmax(logits))
    n_spans = len(pairs)
    if n_spans <= 1:
        return best_idx, 0.0
    z = logits.astype(np.float64) / 0.35
    z -= np.max(z)
    ex = np.exp(z)
    p = np.maximum(ex / np.sum(ex), 1e-9)
    h = float(-np.sum(p * np.log(p)))
    return best_idx, float(h / math.log(n_spans))


def _gelu_vec(x: np.ndarray) -> np.ndarray:
    return np.array([0.5 * float(v) * (1.0 + math.erf(float(v) * _INV_SQRT2_F64)) for v in x], dtype=np.float32)


def _sigmoid(x: float) -> float:
    return (1.0 / (1.0 + math.exp(-x))) if x >= 0.0 else (math.exp(x) / (1.0 + math.exp(x)))


def _state_margin(p: np.ndarray) -> tuple[int, float]:
    st_id = int(np.argmax(p))
    sp = np.sort(p)
    return st_id, float(sp[-1] - sp[-2])


def _eval_voice_premise(bundle: dict[str, Any], pkt: dict[str, Any], norm_q: str, operator_id: str) -> dict[str, Any]:
    m = bundle["voice"]
    st = m["stats"]
    bp = build_prompt_with_sentence_spans(pkt["sel_obs"], norm_q)

    q_dual = _norm_concat_dual(pkt["q14"], st["q_m14"], st["q_s14"], pkt["q15"], st["q_m15"], st["q_s15"])
    q_pos = _make_pos(pkt["wq"])
    q_pairs = contiguous_span_indices(pkt["wq"], bundle["max_span_words"])
    q_ws = word_spans(bp["text"], *bp["q_span"])

    q1_idx, ent1 = _span_scores(m["q_p1"], q_dual, q_pos, q_pairs)
    q2_idx, ent2 = _span_scores(m["q_p2"], q_dual, q_pos, q_pairs)
    q_ent = 0.5 * (ent1 + ent2)

    m1 = float(pkt["inv_hits"][q1_idx])
    m2 = float(pkt["inv_hits"][q2_idx])
    s_cmp = m["s_cmp"]
    pc = _sigmoid(float(s_cmp[0]) * m1 + float(s_cmp[1]) * m2 + float(s_cmp[2]) * m1 * m2 + float(s_cmp[3]))

    matched_evidence: list[dict[str, Any]] = []
    max_cl = float("-inf")
    pv_w, pv_b = m["proj_v"]
    v0_w, v0_b = m["voice_mlp_0"]
    v2_w, v2_b = m["voice_mlp_2"]
    s_sup = m["s_sup"]

    for j, cpkt in enumerate(pkt["cands"]):
        c_dual = _norm_concat_dual(cpkt["c14"], st["c_m14"], st["c_s14"], cpkt["c15"], st["c_m15"], st["c_s15"])
        c_pos = _make_pos(cpkt["wc"])
        c_pairs = contiguous_span_indices(cpkt["wc"], bundle["max_span_words"])
        a1_idx, _ = _span_scores(m["c_p1"], c_dual, c_pos, c_pairs)
        a2_idx, _ = _span_scores(m["c_p2"], c_dual, c_pos, c_pairs)
        s1_a, e1_a = c_pairs[a1_idx]
        s2_a, e2_a = c_pairs[a2_idx]

        h_a1 = c_dual[s1_a : e1_a + 1].mean(axis=0)
        h_a2 = c_dual[s2_a : e2_a + 1].mean(axis=0)
        lo_p = float(min(e1_a, s2_a))
        hi_p = float(max(s1_a, s2_a))
        w_idx = np.arange(cpkt["wc"], dtype=np.float32)
        mid_mask = (w_idx > lo_p + 0.1) & (w_idx < hi_p - 0.1)
        h_mid = c_dual[mid_mask].mean(axis=0) if np.any(mid_mask) else np.zeros(bundle["dual_dim"], dtype=np.float32)

        cat = np.concatenate([pv_w @ h_a1 + pv_b, pv_w @ h_a2 + pv_b, pv_w @ h_mid + pv_b])
        hid = _gelu_vec(v0_w @ cat + v0_b)
        v_logit = float((v2_w @ hid + v2_b)[0])
        is_pas = _sigmoid(v_logit) >= 0.5
        h_idx, o_idx = (a2_idx, a1_idx) if is_pas else (a1_idx, a2_idx)

        s1 = float(cpkt["eq_mat"][h_idx, q1_idx])
        s2 = float(cpkt["eq_mat"][o_idx, q2_idx])
        cl = float(s_sup[0]) * s1 + float(s_sup[1]) * s2 + float(s_sup[2]) * s1 * s2 + float(s_sup[3])
        if cl > max_cl:
            max_cl = cl
        if s1 > 0.5 and s2 > 0.5:
            cws = word_spans(bp["text"], *bp["cand_spans"][j])
            matched_evidence.append(
                {
                    "cand_idx": j,
                    "sentence": bp["cand_sentences"][j],
                    "holder_span": span_text(bp["text"], cws, c_pairs[h_idx]),
                    "held_span": span_text(bp["text"], cws, c_pairs[o_idx]),
                    "exact_id_match": True,
                }
            )

    ps = 0.0 if not pkt["cands"] else _sigmoid(max_cl)
    p_raw = np.array([ps, (1.0 - ps) * pc, (1.0 - ps) * (1.0 - pc)], dtype=np.float64)
    p_adj = np.array([p_raw[1], p_raw[0], p_raw[2]], dtype=np.float64) if operator_id == "NOT" else p_raw
    st_id, margin = _state_margin(p_adj)
    return {
        "p_adj": p_adj,
        "state_id": st_id,
        "margin": margin,
        "q_ent": q_ent,
        "q1_str": span_text(bp["text"], q_ws, q_pairs[q1_idx]),
        "q2_str": span_text(bp["text"], q_ws, q_pairs[q2_idx]),
        "in_subj_inv": m1 > 0.5,
        "in_obj_inv": m2 > 0.5,
        "matched_evidence": matched_evidence,
    }


def _eval_antisym_premise(bundle: dict[str, Any], pkt: dict[str, Any], norm_q: str, operator_id: str) -> dict[str, Any]:
    m = bundle["antisym"]
    st = m["stats"]
    bp = build_prompt_with_sentence_spans(pkt["sel_obs"], norm_q)

    q_dual = _norm_concat_dual(pkt["q14"], st["q_m14"], st["q_s14"], pkt["q15"], st["q_m15"], st["q_s15"])
    q_pos = _make_pos(pkt["wq"])
    q_pairs = contiguous_span_indices(pkt["wq"], bundle["max_span_words"])
    q_ws = word_spans(bp["text"], *bp["q_span"])

    q1_idx, ent1 = _span_scores(m["q_p1"], q_dual, q_pos, q_pairs)
    q2_idx, ent2 = _span_scores(m["q_p2"], q_dual, q_pos, q_pairs)
    q_ent = 0.5 * (ent1 + ent2)

    m1 = float(pkt["inv_hits"][q1_idx])
    m2 = float(pkt["inv_hits"][q2_idx])
    s_cmp = m["s_cmp"]
    pc = _sigmoid(float(s_cmp[0]) * m1 + float(s_cmp[1]) * m2 + float(s_cmp[2]) * m1 * m2 + float(s_cmp[3]))

    pe_w, pe_b = m["proj_ent"]
    pc_w, pc_b = m["proj_ctx"]
    ah0_w, ah0_b = m["arg_head_0"]
    ah2_w, ah2_b = m["arg_head_2"]
    dh0_w, dh0_b = m["dir_head_0"]
    dh2_w, dh2_b = m["dir_head_2"]

    matched_evidence: list[dict[str, Any]] = []
    max_cl = float("-inf")
    has_both_any = False
    arg_gate_max = 0.0
    dir_margin_min = 99.0

    for j, cpkt in enumerate(pkt["cands"]):
        ms_col = cpkt["eq_mat"][:, q1_idx]
        mo_col = cpkt["eq_mat"][:, q2_idx]
        best_s = int(np.argmax(ms_col))
        best_o = int(np.argmax(mo_col))
        max_ms = float(ms_col[best_s])
        max_mo = float(mo_col[best_o])
        c_pairs = contiguous_span_indices(cpkt["wc"], bundle["max_span_words"])
        s_s, e_s = c_pairs[best_s]
        s_o, e_o = c_pairs[best_o]
        has_both = (max_ms > 0.5) and (max_mo > 0.5) and not (s_s <= e_o and s_o <= e_s)

        if not has_both:
            cl = -20.0
        else:
            c_dual = _norm_concat_dual(cpkt["c14"], st["c_m14"], st["c_s14"], cpkt["c15"], st["c_m15"], st["c_s15"])
            h_s = c_dual[s_s : e_s + 1].mean(axis=0)
            h_o = c_dual[s_o : e_o + 1].mean(axis=0)
            s_first_is_s = s_s < s_o
            end_left = e_s if s_first_is_s else e_o
            start_right = s_o if s_first_is_s else s_s
            start_left = s_s if s_first_is_s else s_o
            ord_sign = np.float32(1.0 if s_first_is_s else -1.0)

            h_mid = c_dual[end_left + 1 : start_right].mean(axis=0) if (end_left + 1 < start_right) else np.zeros(bundle["dual_dim"], dtype=np.float32)
            h_left = c_dual[:start_left].mean(axis=0) if start_left > 0 else np.zeros(bundle["dual_dim"], dtype=np.float32)

            z_s = pe_w @ h_s + pe_b
            z_o = pe_w @ h_o + pe_b
            z_mid = pc_w @ h_mid + pc_b
            z_left = pc_w @ h_left + pc_b
            z_la, z_ra = (z_s, z_o) if s_first_is_s else (z_o, z_s)

            arg_in = np.concatenate([z_la, z_ra, z_mid, z_left])
            arg_logit = float((ah2_w @ _gelu_vec(ah0_w @ arg_in + ah0_b) + ah2_b)[0])

            dir_fwd = np.concatenate([z_s, z_o, z_mid, np.array([ord_sign], dtype=np.float32)])
            dir_rev = np.concatenate([z_o, z_s, z_mid, np.array([-ord_sign], dtype=np.float32)])
            d_fwd = float((dh2_w @ _gelu_vec(dh0_w @ dir_fwd + dh0_b) + dh2_b)[0])
            d_rev = float((dh2_w @ _gelu_vec(dh0_w @ dir_rev + dh0_b) + dh2_b)[0])
            dir_logit = d_fwd - d_rev

            p_arg = _sigmoid(arg_logit)
            has_both_any = True
            if p_arg > arg_gate_max:
                arg_gate_max = p_arg
            dm = abs(dir_logit)
            if dm < dir_margin_min:
                dir_margin_min = dm

            p_sup_c = min(max(p_arg * _sigmoid(dir_logit), 1e-5), 1.0 - 1e-5)
            cl = math.log(p_sup_c / (1.0 - p_sup_c))

        if cl > max_cl:
            max_cl = cl
        if cl > 0.0:
            cws = word_spans(bp["text"], *bp["cand_spans"][j])
            matched_evidence.append(
                {
                    "cand_idx": j,
                    "sentence": bp["cand_sentences"][j],
                    "holder_span": span_text(bp["text"], cws, c_pairs[best_s]),
                    "held_span": span_text(bp["text"], cws, c_pairs[best_o]),
                    "exact_id_match": True,
                }
            )

    ps = 0.0 if not pkt["cands"] else _sigmoid(max_cl)
    p_raw = np.array([ps, (1.0 - ps) * pc, (1.0 - ps) * (1.0 - pc)], dtype=np.float64)
    p_adj = np.array([p_raw[1], p_raw[0], p_raw[2]], dtype=np.float64) if operator_id == "NOT" else p_raw
    st_id, margin = _state_margin(p_adj)
    return {
        "p_adj": p_adj,
        "state_id": st_id,
        "margin": margin,
        "q_ent": q_ent,
        "q1_str": span_text(bp["text"], q_ws, q_pairs[q1_idx]),
        "q2_str": span_text(bp["text"], q_ws, q_pairs[q2_idx]),
        "in_subj_inv": m1 > 0.5,
        "in_obj_inv": m2 > 0.5,
        "matched_evidence": matched_evidence,
        "has_both_any": has_both_any,
        "arg_gate_max": arg_gate_max,
        "dir_margin_min": dir_margin_min,
    }


def evaluate_premise(bundle: dict[str, Any], pkt: dict[str, Any], mode: str) -> dict[str, Any]:
    cm = compile_negation_and_modality(pkt["raw_question"])
    norm_q = cm["normalized_question"]
    op = cm["operator_id"]

    if mode == "voice":
        rv = _eval_voice_premise(bundle, pkt, norm_q, op)
        return {
            "premise_idx": int(pkt["premise_idx"]),
            "question_text": pkt["raw_question"],
            "operator_id": op,
            "state": PREMISE_LABELS[rv["state_id"]],
            "state_id": rv["state_id"],
            "probs": [float(x) for x in rv["p_adj"]],
            "margin": float(rv["margin"]),
            "q_ptr_entropy": float(rv["q_ent"]),
            "c_ptr_entropy_max": 0.0,
            "selected_q_subj": rv["q1_str"],
            "selected_q_obj": rv["q2_str"],
            "in_subj_inventory": rv["in_subj_inv"],
            "in_obj_inventory": rv["in_obj_inv"],
            "matched_evidence": rv["matched_evidence"],
            "envelope_warnings": [],
            "verification_status": "SINGLE_PASS",
        }

    rv = _eval_voice_premise(bundle, pkt, norm_q, op)
    r3 = _eval_antisym_premise(bundle, pkt, norm_q, op)

    p3 = np.clip(r3["p_adj"], 1e-6, 1.0 - 1e-6)
    pv = np.clip(rv["p_adj"], 1e-6, 1.0 - 1e-6)
    p_mix = np.exp(bundle["mix_w3"] * np.log(p3) + bundle["mix_wv"] * np.log(pv))
    p_mix /= np.sum(p_mix)
    st_id, margin = _state_margin(p_mix)
    warnings: list[str] = []

    if mode == "hybrid_checked":
        if r3["q1_str"] == r3["q2_str"]:
            warnings.append("degenerate_same_arg")
        if r3["q_ent"] > bundle["tau_q_ent"] or rv["q_ent"] > bundle["tau_q_ent"]:
            warnings.append("high_query_entropy")
        if r3["q1_str"] != rv["q1_str"] or r3["q2_str"] != rv["q2_str"]:
            warnings.append("query_span_disagreement")
        if r3["has_both_any"] and r3["arg_gate_max"] > 0.5 and st_id != 2:
            if (r3["state_id"] != rv["state_id"] and r3["state_id"] != 2 and rv["state_id"] != 2) or r3["dir_margin_min"] < bundle["tau_dir"]:
                warnings.append("unresolved_direction_conflict")
        if warnings:
            st_id = 2
            v_status = "DEFERRED_REVIEW"
        elif st_id == 2:
            v_status = "CHECKED_UNKNOWN"
        else:
            v_status = "CONSENSUS"
    else:
        v_status = "UNCHECKED_HYBRID"

    matched = rv["matched_evidence"] if rv["matched_evidence"] else r3["matched_evidence"]
    return {
        "premise_idx": int(pkt["premise_idx"]),
        "question_text": pkt["raw_question"],
        "operator_id": op,
        "state": PREMISE_LABELS[st_id],
        "state_id": st_id,
        "probs": [float(x) for x in p_mix],
        "margin": float(margin),
        "q_ptr_entropy": float(r3["q_ent"]),
        "c_ptr_entropy_max": float(rv["q_ent"]),
        "selected_q_subj": r3["q1_str"],
        "selected_q_obj": r3["q2_str"],
        "in_subj_inventory": r3["in_subj_inv"],
        "in_obj_inventory": r3["in_obj_inv"],
        "matched_evidence": matched,
        "envelope_warnings": warnings,
        "verification_status": v_status,
    }


def evaluate_episode(bundle: dict[str, Any], ep: dict[str, Any], mode: str) -> dict[str, Any]:
    receipts: list[dict[str, Any]] = []
    blocking: list[int] = []
    unknown: list[int] = []
    supporting: list[int] = []
    effective_states: list[str] = []
    deferred_count = 0

    for pkt in ep["premises"]:
        r = evaluate_premise(bundle, pkt, mode)
        if r["envelope_warnings"]:
            deferred_count += 1
        effective_states.append(r["state"])
        if r["state_id"] == 1:
            blocking.append(r["premise_idx"])
        elif r["state_id"] == 2:
            unknown.append(r["premise_idx"])
        else:
            supporting.append(r["premise_idx"])
        receipts.append(r)

    if blocking:
        dec_id, dec_str = 1, "BLOCKED"
    elif unknown:
        dec_id, dec_str = 2, "UNKNOWN"
    else:
        dec_id, dec_str = 0, "APPLICABLE"

    if mode == "voice":
        ep_status = "SINGLE_PASS"
    elif mode == "hybrid_full":
        ep_status = "UNCHECKED_HYBRID"
    elif deferred_count > 0:
        ep_status = "DEFERRED_REVIEW"
    elif dec_id == 2:
        ep_status = "CHECKED_UNKNOWN"
    else:
        ep_status = "CONSENSUS"

    return {
        "episode_id": ep["episode_id"],
        "decision": dec_str,
        "decision_id": dec_id,
        "verification_status": ep_status,
        "deferred_premise_count": deferred_count,
        "effective_premise_states": effective_states,
        "blocking_premises": blocking,
        "unknown_premises": unknown,
        "supporting_premises": supporting,
        "premises": receipts,
    }


# ==============================================================================
# Stage 4: CLI Entrypoint Matching Rust Twin
# ==============================================================================

def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Fabrique Runtime 00 Python Twin")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_c = sub.add_parser("compile")
    p_c.add_argument("question")

    p_cb = sub.add_parser("compile-batch")
    p_cb.add_argument("in_json", type=Path)
    p_cb.add_argument("out_json", type=Path)

    p_ep = sub.add_parser("eval-packets")
    p_ep.add_argument("weights_bin", type=Path)
    p_ep.add_argument("packets_bin", type=Path)
    p_ep.add_argument("out_json", type=Path)
    p_ep.add_argument("--mode", choices=_VALID_MODES, default="voice")

    p_bn = sub.add_parser("bench")
    p_bn.add_argument("weights_bin", type=Path)
    p_bn.add_argument("packets_bin", type=Path)
    p_bn.add_argument("iters", type=int)
    p_bn.add_argument("--mode", choices=_VALID_MODES, default="voice")

    args = ap.parse_args(argv)

    if args.cmd == "compile":
        print(json.dumps(compile_negation_and_modality(args.question), indent=2))
    elif args.cmd == "compile-batch":
        inp = json.loads(args.in_json.read_text(encoding="utf-8"))
        out = [compile_negation_and_modality(q) for q in inp["questions"]]
        args.out_json.write_text(json.dumps(out), encoding="utf-8")
        print(f"compiled {len(out)} questions")
    elif args.cmd == "eval-packets":
        bundle = load_weight_bundle(args.weights_bin)
        ds = load_packet_dataset(args.packets_bin)
        t0 = time.perf_counter()
        ep_res = []
        n_prem = 0
        for ep in ds["episodes"]:
            n_prem += len(ep["premises"])
            ep_res.append(evaluate_episode(bundle, ep, args.mode))
        elapsed = time.perf_counter() - t0
        rep = {
            "abi_version": "FABRIQUE_RUNTIME_00_RECEIPT_V1",
            "runtime_impl": "python",
            "mode": args.mode,
            "n_episodes": len(ep_res),
            "n_premises": n_prem,
            "inference_seconds": elapsed,
            "episodes": ep_res,
        }
        args.out_json.write_text(json.dumps(rep, indent=2), encoding="utf-8")
        print(
            f"python eval-packets OK mode={args.mode} eps={len(ep_res)} prem={n_prem} "
            f"sec={elapsed:.4f} ms_per_prem={1000.0 * elapsed / max(1, n_prem):.4f}"
        )
    elif args.cmd == "bench":
        bundle = load_weight_bundle(args.weights_bin)
        ds = load_packet_dataset(args.packets_bin)
        n_prem = sum(len(ep["premises"]) for ep in ds["episodes"])
        for ep in ds["episodes"]:
            evaluate_episode(bundle, ep, args.mode)
        t0 = time.perf_counter()
        acc = 0
        for _ in range(args.iters):
            for ep in ds["episodes"]:
                acc += evaluate_episode(bundle, ep, args.mode)["decision_id"]
        elapsed = time.perf_counter() - t0
        tot_p = n_prem * args.iters
        tot_e = len(ds["episodes"]) * args.iters
        print(
            json.dumps(
                {
                    "runtime": "python",
                    "mode": args.mode,
                    "iters": args.iters,
                    "episodes": tot_e,
                    "premises": tot_p,
                    "seconds": round(elapsed, 6),
                    "ms_per_premise": round(1000.0 * elapsed / max(1, tot_p), 6),
                    "ms_per_episode": round(1000.0 * elapsed / max(1, tot_e), 6),
                    "checksum": acc,
                }
            )
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
