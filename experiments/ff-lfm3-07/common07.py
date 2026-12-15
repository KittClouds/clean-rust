"""Shared helpers for FF-LFM3-07: Learned Role Coordinates & Exact Identity."""
from collections import defaultdict
from pathlib import Path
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
ARTIFACTS_DIR = HERE / "artifacts"
FROZEN_06_CKPT = FF06_DIR / "artifacts" / "frozen_ff05_systemc.pt"

for p in (str(FF06_DIR), str(FF05_DIR), str(FF04_DIR), str(FF03_DIR), str(FF02_DIR), str(FF01_DIR), str(FF00_DIR)):
    if p not in sys.path:
        sys.path.append(p)

from common import (  # noqa: E402
    classification_metrics,
    read_json,
    stable_seed,
    write_json,
)
from common01 import unknown_precision_recall  # noqa: E402
from common03 import paired_family_bootstrap  # noqa: E402
from extractor import LFM3Extractor  # noqa: E402
import run_05bc as r05  # noqa: E402


def ensure_07_dirs():
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)


def word_spans(txt: str, cs: int, ce: int) -> list[tuple[int, int]]:
    """Split txt[cs:ce] into punctuation-trimmed word char spans (s, e)."""
    return r05._word_spans(txt, cs, ce)


def contiguous_span_indices(n_words: int, max_span_words: int = 4) -> list[tuple[int, int]]:
    """Enumerate inclusive word-index spans (i, j) with 1 <= j - i + 1 <= max_span_words."""
    out = []
    for i in range(n_words):
        end_lim = min(n_words, i + max_span_words)
        for j in range(i, end_lim):
            out.append((i, j))
    return out


class CanonicalTokCache:
    """Position-invariant BPE token-ID tuple encoder for normalized entity/word spans."""

    def __init__(self, tokenizer):
        self.tokenizer = tokenizer
        self.cache: dict[str, tuple[int, ...]] = {}

    def encode_span(self, span_str: str) -> tuple[int, ...]:
        key = span_str.strip(" ,.:;?!'\"")
        toks = self.cache.get(key)
        if toks is None:
            if not key:
                toks = ()
            else:
                # Leading space matches mid-sentence tokenization so span identity is position-invariant.
                ids = self.tokenizer(" " + key, add_special_tokens=False)["input_ids"]
                toks = tuple(int(x) for x in ids)
            self.cache[key] = toks
        return toks

    def spans_for_words(
        self, txt: str, w_spans: list[tuple[int, int]], max_span_words: int = 4
    ) -> tuple[list[tuple[int, int]], list[tuple[int, ...]]]:
        words = [txt[s:e] for s, e in w_spans]
        idx_pairs = contiguous_span_indices(len(words), max_span_words=max_span_words)
        toks = [self.encode_span(" ".join(words[i : j + 1])) for i, j in idx_pairs]
        return idx_pairs, toks


def extract_07_features(
    ext: LFM3Extractor,
    unique_items: list[dict],
    batch_size: int = 16,
    max_span_words: int = 4,
    include_ff05_embs: bool = False,
    include_cand_word_embs: bool = True,
) -> dict:
    """
    Single frozen LFM3 forward pass extracting:
      - L15_global per-word vectors for each candidate clause & question, plus sentence means
      - Exact canonical BPE token-ID tuples for all contiguous word spans <= max_span_words
      - Exact precomputed span-equality matrices E(cand_span, q_span) and I_inv(q_span)
      - Optional embed_tokens word vectors for FF05/FF06 compatibility & oracle baselines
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
    c_l15_words: list[list[np.ndarray]] = [None] * n  # type: ignore[list-item]
    c_l15_mean: list[np.ndarray] = [None] * n  # type: ignore[list-item]
    c_w_spans: list[list[list[tuple[int, int]]]] = [None] * n  # type: ignore[list-item]
    c_spans: list[list[list[tuple[int, int]]]] = [None] * n  # type: ignore[list-item]
    c_toks: list[list[list[tuple[int, ...]]]] = [None] * n  # type: ignore[list-item]

    q_l15_words: list[np.ndarray] = [None] * n  # type: ignore[list-item]
    q_w_spans: list[list[tuple[int, int]]] = [None] * n  # type: ignore[list-item]
    q_spans: list[list[tuple[int, int]]] = [None] * n  # type: ignore[list-item]
    q_toks: list[list[tuple[int, ...]]] = [None] * n  # type: ignore[list-item]

    eq_mats: list[list[np.ndarray]] = [None] * n  # type: ignore[list-item]
    inv_hits: list[np.ndarray] = [None] * n  # type: ignore[list-item]

    c_w1_emb = [None] * n if include_ff05_embs else None
    c_w2_emb = [None] * n if include_ff05_embs else None
    q_embs = [None] * n if include_ff05_embs else None
    inv_embs = [None] * n if include_ff05_embs else None
    c_word_embs = [None] * n if (include_ff05_embs and include_cand_word_embs) else None

    for length in sorted(by_len):
        idxs = by_len[length]
        for pos in range(0, len(idxs), batch_size):
            chunk = idxs[pos : pos + batch_size]
            batch_ids = [tokenized[i][0] for i in chunk]
            cap = ext._run_batch(batch_ids)
            l15_b = cap["L15_global"].float().cpu().numpy()
            del cap

            emb_b = None
            if include_ff05_embs:
                with torch.inference_mode():
                    ids_t = torch.tensor(batch_ids, dtype=torch.long, device=ext.device)
                    emb_b = ext.model.embed_tokens(ids_t).float().cpu().numpy()
                del ids_t

            for b_i, row_i in enumerate(chunk):
                it = unique_items[row_i]
                txt, spans = it["text"], it["spans"]
                _, offs, spec = tokenized[row_i]
                h15 = l15_b[b_i]
                e_arr = emb_b[b_i] if emb_b is not None else None

                def _hl15(ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    return h15[m].mean(axis=0)

                def _wemb(ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    v = e_arr[m].mean(axis=0)
                    return v / (np.linalg.norm(v) + 1e-8)

                # Query words & canonical spans
                qs, qe = spans["q"]
                qws = word_spans(txt, qs, qe)
                q_w_spans[row_i] = qws
                q_l15_words[row_i] = np.stack([_hl15(s, e) for s, e in qws], axis=0)
                q_sp, q_tk = tok_cache.spans_for_words(txt, qws, max_span_words=max_span_words)
                q_spans[row_i] = q_sp
                q_toks[row_i] = q_tk

                # Inventory canonical span set (delimiter-agnostic sub-spans after header or entire inv)
                ivs, ive = spans["inv"]
                iws = word_spans(txt, ivs, ive)
                _, inv_tk = tok_cache.spans_for_words(txt, iws, max_span_words=max_span_words)
                inv_set = {tk for tk in inv_tk if tk}
                inv_hits[row_i] = np.asarray([1.0 if (tk in inv_set) else 0.0 for tk in q_tk], dtype=np.float32)

                if include_ff05_embs:
                    q_embs[row_i] = np.stack([_wemb(s, e) for s, e in qws], axis=0)  # type: ignore[index]
                    inv_embs[row_i] = np.stack([_wemb(s, e) for s, e in iws], axis=0)  # type: ignore[index]

                # Candidates
                nc = it["n_candidates"]
                row_cw_l15, row_cm, row_cws, row_csp, row_ctk, row_eq = [], [], [], [], [], []
                row_w1, row_w2, row_cw_emb = [], [], []
                for j in range(nc):
                    cs, ce = spans[f"c{j}"]
                    cws = word_spans(txt, cs, ce)
                    row_cws.append(cws)
                    row_cw_l15.append(np.stack([_hl15(s, e) for s, e in cws], axis=0))
                    row_cm.append(_hl15(cs, ce))
                    csp, ctk = tok_cache.spans_for_words(txt, cws, max_span_words=max_span_words)
                    row_csp.append(csp)
                    row_ctk.append(ctk)

                    eq = np.zeros((len(ctk), len(q_tk)), dtype=np.float32)
                    for u_i, tk_u in enumerate(ctk):
                        if not tk_u:
                            continue
                        for v_i, tk_v in enumerate(q_tk):
                            if tk_u == tk_v:
                                eq[u_i, v_i] = 1.0
                    row_eq.append(eq)

                    if include_ff05_embs:
                        if include_cand_word_embs:
                            ew = np.stack([_wemb(s, e) for s, e in cws], axis=0)
                            row_cw_emb.append(ew)
                            row_w1.append(ew[0])
                            row_w2.append(ew[-1])
                        else:
                            row_w1.append(_wemb(*cws[0]))
                            row_w2.append(_wemb(*cws[-1]))

                c_l15_words[row_i] = row_cw_l15
                c_l15_mean[row_i] = np.stack(row_cm, axis=0) if nc > 0 else np.zeros((0, hidden), dtype=np.float32)
                c_w_spans[row_i] = row_cws
                c_spans[row_i] = row_csp
                c_toks[row_i] = row_ctk
                eq_mats[row_i] = row_eq

                if include_ff05_embs:
                    if include_cand_word_embs:
                        c_word_embs[row_i] = row_cw_emb  # type: ignore[index]
                    c_w1_emb[row_i] = np.stack(row_w1, axis=0) if nc > 0 else np.zeros((0, hidden), dtype=np.float32)  # type: ignore[index]
                    c_w2_emb[row_i] = np.stack(row_w2, axis=0) if nc > 0 else np.zeros((0, hidden), dtype=np.float32)  # type: ignore[index]

            del l15_b
            if emb_b is not None:
                del emb_b

    peak_mem = int(torch.cuda.max_memory_allocated()) if torch.cuda.is_available() else 0
    out = {
        "extract_seconds": time.perf_counter() - t0,
        "peak_cuda_bytes": peak_mem,
        "tok_lens": lengths,
        "hidden": hidden,
        "c_l15_words": c_l15_words,
        "c_l15_mean": c_l15_mean,
        "c_w_spans": c_w_spans,
        "c_spans": c_spans,
        "c_toks": c_toks,
        "q_l15_words": q_l15_words,
        "q_w_spans": q_w_spans,
        "q_spans": q_spans,
        "q_toks": q_toks,
        "eq_mats": eq_mats,
        "inv_hits": inv_hits,
    }
    if include_ff05_embs:
        out["c_w1"] = c_w1_emb
        out["c_w2"] = c_w2_emb
        out["c_l15"] = c_l15_mean
        out["c_word_embs"] = c_word_embs
        out["q_embs"] = q_embs
        out["q_l15"] = q_l15_words
        out["inv_embs"] = inv_embs
    return out
