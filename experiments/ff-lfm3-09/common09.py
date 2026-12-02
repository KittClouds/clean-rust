"""Shared helpers for FF-LFM3-09: Operation GREENFIELD."""
from collections import defaultdict
from pathlib import Path
import re
import sys
import time

import numpy as np
import torch

HERE = Path(__file__).resolve().parent
FF00_DIR = HERE.parent / "ff-lfm3-00"
FF01_DIR = HERE.parent / "ff-lfm3-01"
FF02_DIR = HERE.parent / "ff-lfm3-02"
FF03_DIR = HERE.parent / "ff-lfm3-03"
FF04_DIR = HERE.parent / "ff-lfm3-04"
FF05_DIR = HERE.parent / "ff-lfm3-05"
FF06_DIR = HERE.parent / "ff-lfm3-06"
FF07_DIR = HERE.parent / "ff-lfm3-07"
FF08_DIR = HERE.parent / "ff-lfm3-08"
ARTIFACTS_DIR = HERE / "artifacts"
D2_CKPT_PATH = FF07_DIR / "artifacts" / "ckpt_ArmD2_DirectRole_AuxSpan.pt"

for p in (
    str(FF08_DIR),
    str(FF07_DIR),
    str(FF06_DIR),
    str(FF05_DIR),
    str(FF04_DIR),
    str(FF03_DIR),
    str(FF02_DIR),
    str(FF01_DIR),
    str(FF00_DIR),
):
    if p not in sys.path:
        sys.path.append(p)

from common import (  # noqa: E402
    classification_metrics,
    eval_linear_probe,
    fit_linear_probe,
    read_json,
    stable_seed,
    write_json,
)
from common01 import unknown_precision_recall  # noqa: E402
from common03 import paired_family_bootstrap  # noqa: E402
from common07 import (  # noqa: E402
    CanonicalTokCache,
    LFM3Extractor,
    contiguous_span_indices,
    word_spans,
)
from common08 import ACTION_LABELS, PREMISE_LABELS  # noqa: E402
import run_05bc as r05  # noqa: E402


def ensure_09_dirs():
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)


def compile_negation_and_modality(question_text: str) -> dict:
    """
    Entity-agnostic grammatical negation & modal compiler.
    Separates logical polarity (IDENTITY vs NOT) from surface query text without touching entity names.
    """
    q = question_text.strip()
    is_neg = False

    # 1. Clause-prefix negations (strictly grammatical markers)
    if re.match(r"^Is it false that\s+", q):
        q = re.sub(r"^Is it false that\s+", "Is it true that ", q, count=1)
        is_neg = True
    elif re.match(r"^Is it disproven\b", q):
        q = re.sub(r"^Is it disproven\b", "Is it shown", q, count=1)
        is_neg = True
    elif re.search(r"\bdeny that\b", q):
        q = re.sub(r"\bdeny that\b", "show that", q, count=1)
        is_neg = True

    # 2. Predicate-level explicit negation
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

    # 3. Epistemic modal 'whether' -> 'that' normalization (does not affect polarity)
    q = re.sub(r"\b(confirm|verify|establish|show) whether\b", r"\1 that", q)

    return {
        "raw_question": question_text,
        "normalized_question": q,
        "operator_id": "NOT" if is_neg else "IDENTITY",
    }


def extract_09_dual_depth(
    ext: LFM3Extractor,
    unique_items: list[dict],
    batch_size: int = 16,
    max_span_words: int = 4,
) -> dict:
    """
    Single frozen LFM3 forward pass extracting dual-depth (L14_conv + L15_global) per-word vectors,
    sentence means, canonical BPE span tuples, exact span equality matrices, and exact inventory hits.
    Stores hidden vectors in float16 in RAM to stay comfortably below 10 GB host RAM.
    """
    t0 = time.perf_counter()
    if torch.cuda.is_available():
        torch.cuda.reset_peak_memory_stats()

    n = len(unique_items)
    tok_cache = CanonicalTokCache(ext.tokenizer)
    tokenized = [ext.tokenize_with_offsets(it["text"]) for it in unique_items]
    lengths = [len(ids) for ids, _, _ in tokenized]

    by_len = defaultdict(list)
    for i, length in enumerate(lengths):
        by_len[length].append(i)

    hidden = int(ext.config["hidden_size"])
    c_l14_words: list[list[np.ndarray]] = [None] * n  # type: ignore[list-item]
    c_l15_words: list[list[np.ndarray]] = [None] * n  # type: ignore[list-item]
    c_l15_mean: list[np.ndarray] = [None] * n  # type: ignore[list-item]
    c_w_spans: list[list[list[tuple[int, int]]]] = [None] * n  # type: ignore[list-item]
    c_spans: list[list[list[tuple[int, int]]]] = [None] * n  # type: ignore[list-item]
    c_toks: list[list[list[tuple[int, ...]]]] = [None] * n  # type: ignore[list-item]

    q_l14_words: list[np.ndarray] = [None] * n  # type: ignore[list-item]
    q_l15_words: list[np.ndarray] = [None] * n  # type: ignore[list-item]
    q_w_spans: list[list[tuple[int, int]]] = [None] * n  # type: ignore[list-item]
    q_spans: list[list[tuple[int, int]]] = [None] * n  # type: ignore[list-item]
    q_toks: list[list[tuple[int, ...]]] = [None] * n  # type: ignore[list-item]

    eq_mats: list[list[np.ndarray]] = [None] * n  # type: ignore[list-item]
    inv_hits: list[np.ndarray] = [None] * n  # type: ignore[list-item]

    for length in sorted(by_len):
        idxs = by_len[length]
        for pos in range(0, len(idxs), batch_size):
            chunk = idxs[pos : pos + batch_size]
            batch_ids = [tokenized[i][0] for i in chunk]
            cap = ext._run_batch(batch_ids)
            l14_b = cap["L14_conv"].float().cpu().numpy()
            l15_b = cap["L15_global"].float().cpu().numpy()
            del cap

            for b_i, row_i in enumerate(chunk):
                it = unique_items[row_i]
                txt, spans = it["text"], it["spans"]
                _, offs, spec = tokenized[row_i]
                h14 = l14_b[b_i]
                h15 = l15_b[b_i]

                def _w14(ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    return h14[m].mean(axis=0)

                def _w15(ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    return h15[m].mean(axis=0)

                qs, qe = spans["q"]
                qws = word_spans(txt, qs, qe)
                q_w_spans[row_i] = qws
                q_l14_words[row_i] = np.stack([_w14(s, e) for s, e in qws], axis=0).astype(np.float16)
                q_l15_words[row_i] = np.stack([_w15(s, e) for s, e in qws], axis=0).astype(np.float16)
                q_sp, q_tk = tok_cache.spans_for_words(txt, qws, max_span_words=max_span_words)
                q_spans[row_i] = q_sp
                q_toks[row_i] = q_tk

                ivs, ive = spans["inv"]
                iws = word_spans(txt, ivs, ive)
                _, inv_tk = tok_cache.spans_for_words(txt, iws, max_span_words=max_span_words)
                inv_set = {tk for tk in inv_tk if tk}
                inv_hits[row_i] = np.asarray([1.0 if (tk in inv_set) else 0.0 for tk in q_tk], dtype=np.float32)

                nc = it["n_candidates"]
                r_c14, r_c15, r_cm, r_cws, r_csp, r_ctk, r_eq = [], [], [], [], [], [], []
                for j in range(nc):
                    cs, ce = spans[f"c{j}"]
                    cws = word_spans(txt, cs, ce)
                    r_cws.append(cws)
                    r_c14.append(np.stack([_w14(s, e) for s, e in cws], axis=0).astype(np.float16))
                    r_c15.append(np.stack([_w15(s, e) for s, e in cws], axis=0).astype(np.float16))
                    r_cm.append(_w15(cs, ce).astype(np.float16))
                    csp, ctk = tok_cache.spans_for_words(txt, cws, max_span_words=max_span_words)
                    r_csp.append(csp)
                    r_ctk.append(ctk)

                    eq = np.zeros((len(ctk), len(q_tk)), dtype=np.float32)
                    for u_i, tk_u in enumerate(ctk):
                        if not tk_u:
                            continue
                        for v_i, tk_v in enumerate(q_tk):
                            if tk_u == tk_v:
                                eq[u_i, v_i] = 1.0
                    r_eq.append(eq)

                c_l14_words[row_i] = r_c14
                c_l15_words[row_i] = r_c15
                c_l15_mean[row_i] = (
                    np.stack(r_cm, axis=0).astype(np.float16) if nc > 0 else np.zeros((0, hidden), dtype=np.float16)
                )
                c_w_spans[row_i] = r_cws
                c_spans[row_i] = r_csp
                c_toks[row_i] = r_ctk
                eq_mats[row_i] = r_eq

            del l14_b, l15_b

    peak_mem = int(torch.cuda.max_memory_allocated()) if torch.cuda.is_available() else 0
    return {
        "extract_seconds": time.perf_counter() - t0,
        "peak_cuda_bytes": peak_mem,
        "tok_lens": lengths,
        "hidden": hidden,
        "c_l14_words": c_l14_words,
        "c_l15_words": c_l15_words,
        "c_l15_mean": c_l15_mean,
        "c_w_spans": c_w_spans,
        "c_spans": c_spans,
        "c_toks": c_toks,
        "q_l14_words": q_l14_words,
        "q_l15_words": q_l15_words,
        "q_w_spans": q_w_spans,
        "q_spans": q_spans,
        "q_toks": q_toks,
        "eq_mats": eq_mats,
        "inv_hits": inv_hits,
        # Aliases matching FF07 CoordArbiter compatibility
        "c_l15": c_l15_mean,
        "q_l15": q_l15_words,
    }
