#!/usr/bin/env python3
"""Shared CPU feature engineering, evaluation metrics, and PyTorch CPU readout training for Iteration 1."""
from __future__ import annotations

import json
import math
import re
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

IT0_ARTIFACTS = Path(r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-00\artifacts")
IT1_DIR = Path(__file__).resolve().parent
DATA_DIR = IT1_DIR / "cache" / "data"

STOPWORDS = frozenset({
    "a", "an", "and", "are", "as", "at", "be", "been", "being", "but", "by", "can", "could",
    "did", "do", "does", "doing", "done", "for", "from", "had", "has", "have", "having", "he",
    "her", "here", "hers", "him", "his", "how", "i", "if", "in", "into", "is", "it", "its",
    "may", "me", "might", "more", "most", "must", "my", "no", "not", "of", "on", "or", "other",
    "our", "out", "over", "same", "shall", "she", "should", "so", "some", "such", "than", "that",
    "the", "their", "them", "then", "there", "these", "they", "this", "those", "through", "to",
    "too", "under", "up", "very", "was", "we", "were", "what", "when", "where", "which", "while",
    "who", "whom", "why", "will", "with", "would", "you", "your",
})

# Minimal domain-general antonym / polarity-flip pairs for cheap baseline v2 (no BEIR leakage)
ANTONYM_PAIRS = frozenset({
    ("allow", "forbid"), ("forbid", "allow"), ("prove", "disprove"), ("disprove", "prove"),
    ("holds", "lacks"), ("lacks", "holds"), ("hold", "lack"), ("lack", "hold"),
    ("current", "former"), ("former", "current"), ("active", "deprecated"), ("deprecated", "active"),
    ("active", "inactive"), ("inactive", "active"), ("increase", "decrease"), ("decrease", "increase"),
    ("rise", "fall"), ("fall", "rise"), ("accept", "reject"), ("reject", "accept"),
    ("approve", "block"), ("block", "approve"), ("true", "false"), ("false", "true"),
    ("start", "stop"), ("stop", "start"), ("begin", "end"), ("end", "begin"),
    ("open", "close"), ("close", "open"), ("win", "lose"), ("lose", "win"),
    ("old", "new"), ("new", "old"), ("good", "bad"), ("bad", "good"),
    ("high", "low"), ("low", "high"), ("always", "never"), ("never", "always"),
    ("supported", "unresolved"), ("unresolved", "supported"), ("replaced", "preserved"), ("preserved", "replaced"),
    ("must", "may"), ("may", "must"), ("transfer", "receive"), ("receive", "transfer"),
    ("supersede", "precede"), ("precede", "supersede"), ("depends", "supports"), ("supports", "depends"),
})


def row_normalize(x: np.ndarray, eps: float = 1e-6) -> np.ndarray:
    x32 = x.astype(np.float32, copy=False)
    norms = np.linalg.norm(x32, axis=-1, keepdims=True)
    return x32 / np.maximum(norms, eps)


def batched_cosine(a: np.ndarray, idx_a: np.ndarray, b: np.ndarray, idx_b: np.ndarray, chunk: int = 32768) -> np.ndarray:
    n = len(idx_a)
    out = np.empty(n, dtype=np.float32)
    a_n = row_normalize(a)
    b_n = row_normalize(b)
    for s in range(0, n, chunk):
        e = min(n, s + chunk)
        out[s:e] = np.sum(a_n[idx_a[s:e]] * b_n[idx_b[s:e]], axis=-1)
    return out


def occ_zscore_and_rank(values: np.ndarray, occ_idx: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Within-occurrence normalization (zero leakage across queries/corpora)."""
    n = len(values)
    z = np.zeros(n, dtype=np.float32)
    rel_rank = np.zeros(n, dtype=np.float32)
    by_occ: dict[int, list[int]] = defaultdict(list)
    for i, o in enumerate(occ_idx.tolist()):
        by_occ[o].append(i)
    for idxs in by_occ.values():
        v = values[idxs]
        mu = float(np.mean(v))
        sd = float(np.std(v))
        z[idxs] = (v - mu) / max(sd, 1e-4)
        order = np.argsort(-v, kind="mergesort")
        denom = max(1, len(idxs) - 1)
        for r, pos in enumerate(order):
            rel_rank[idxs[pos]] = 1.0 - (r / denom)
    return z, rel_rank


def char_ngrams(word: str, n: int = 3) -> set[str]:
    padded = f"^{word}$"
    if len(padded) <= n:
        return {padded}
    return {padded[i : i + n] for i in range(len(padded) - n + 1)}


def levenshtein_ratio(a: str, b: str) -> float:
    if a == b:
        return 1.0
    la, lb = len(a), len(b)
    if la == 0 or lb == 0:
        return 0.0
    dp = list(range(lb + 1))
    for i, ca in enumerate(a, 1):
        prev = dp[0]
        dp[0] = i
        for j, cb in enumerate(b, 1):
            cur = dp[j]
            cost = 0 if ca == cb else 1
            dp[j] = min(dp[j] + 1, dp[j - 1] + 1, prev + cost)
            prev = cur
    return 1.0 - (dp[lb] / max(la, lb))


def load_roster_fanout() -> dict[str, int]:
    prop_doc = json.loads((IT0_ARTIFACTS / "single_token_proposals.json").read_text(encoding="utf-8"))
    return {s: len(ds) for s, ds in prop_doc["by_source"].items()}


def build_cheap_priors_and_prototypes(
    vocab_words: list[str],
    sup_ctxs: list[dict],
    sup_occs: list[dict],
    sup_pairs: dict,
) -> dict:
    """Compute statistics strictly from sup_train ONLY (zero sup_dev or BEIR leakage)."""
    is_tr = sup_pairs["is_train"] == 1
    src_ids = sup_pairs["src_id"][is_tr]
    dst_ids = sup_pairs["dst_id"][is_tr]
    y_soft = sup_pairs["y_soft"][is_tr]

    pair_sum = defaultdict(float)
    pair_cnt = defaultdict(int)
    src_sum = defaultdict(float)
    src_cnt = defaultdict(int)
    dst_sum = defaultdict(float)
    dst_cnt = defaultdict(int)

    for s, d, y in zip(src_ids.tolist(), dst_ids.tolist(), y_soft.tolist()):
        pair_sum[(s, d)] += y
        pair_cnt[(s, d)] += 1
        src_sum[s] += y
        src_cnt[s] += 1
        dst_sum[d] += y
        dst_cnt[d] += 1

    # Context-window word prototypes for L2_cheap_v2 (from sup_train positive contexts only)
    def ctx_window_tokens(text: str, cs: int, ce: int) -> list[str]:
        left = re.findall(r"[a-z0-9_]+", text[max(0, cs - 80) : cs].lower())[-5:]
        right = re.findall(r"[a-z0-9_]+", text[ce : min(len(text), ce + 80)].lower())[:5]
        return [t for t in (left + right) if t not in STOPWORDS and len(t) > 1]

    occ_to_tokens: dict[int, list[str]] = {}
    for o in sup_occs:
        c = sup_ctxs[o["ctx_idx"]]
        if c["split"] == "sup_train":
            occ_to_tokens[o["occ_idx"]] = ctx_window_tokens(c["text"], o["char_start"], o["char_end"])

    # Compute IDF from sup_train contexts
    df = Counter()
    n_tr_ctx = 0
    for c in sup_ctxs:
        if c["split"] == "sup_train":
            n_tr_ctx += 1
            df.update(set(re.findall(r"[a-z0-9_]+", c["text"].lower())))
    idf = {w: math.log((n_tr_ctx + 1.0) / (cnt + 1.0)) + 1.0 for w, cnt in df.items()}

    dst_proto: dict[int, dict[str, float]] = defaultdict(lambda: defaultdict(float))
    for oid, d, y in zip(sup_pairs["occ_idx"][is_tr].tolist(), dst_ids.tolist(), y_soft.tolist()):
        if y >= 0.5:
            for tok in occ_to_tokens.get(oid, ()):
                dst_proto[d][tok] += y * idf.get(tok, 1.0)

    # Normalize prototypes
    dst_proto_norm: dict[int, dict[str, float]] = {}
    for d, vec in dst_proto.items():
        norm = math.sqrt(sum(v * v for v in vec.values()))
        if norm > 0:
            dst_proto_norm[d] = {k: v / norm for k, v in vec.items()}

    return {
        "pair_sum": pair_sum,
        "pair_cnt": pair_cnt,
        "src_sum": src_sum,
        "src_cnt": src_cnt,
        "dst_sum": dst_sum,
        "dst_cnt": dst_cnt,
        "idf": idf,
        "dst_proto": dst_proto_norm,
    }


def extract_cheap_features(
    vocab_words: list[str],
    fanout_map: dict[str, int],
    priors: dict,
    texts: list[str],
    occs: list[dict],
    pair_occ_idx: np.ndarray,
    pair_src_id: np.ndarray,
    pair_dst_id: np.ndarray,
    text_key: str,
) -> np.ndarray:
    """Extract 18-dimensional CPU lexical+statistical+context-prototype features (zero BEIR qrel leakage)."""
    n_pairs = len(pair_occ_idx)
    n_texts = len(texts)
    text_tok_lens = [max(1, len(re.findall(r"[a-z0-9_]+", t))) for t in texts]

    # Precompute context window TF-IDF dicts per occurrence
    idf = priors["idf"]
    occ_win_vecs: list[dict[str, float]] = []
    occ_rel_pos = np.zeros(len(occs), dtype=np.float32)
    occ_qlen = np.zeros(len(occs), dtype=np.float32)
    for oid, o in enumerate(occs):
        tidx = o[text_key]
        txt = texts[tidx]
        cs, ce = o["char_start"], o["char_end"]
        occ_rel_pos[oid] = cs / max(1, len(txt))
        occ_qlen[oid] = math.log1p(text_tok_lens[tidx])
        left = re.findall(r"[a-z0-9_]+", txt[max(0, cs - 80) : cs].lower())[-5:]
        right = re.findall(r"[a-z0-9_]+", txt[ce : min(len(txt), ce + 80)].lower())[:5]
        w_toks = [t for t in (left + right) if t not in STOPWORDS and len(t) > 1]
        vec: dict[str, float] = defaultdict(float)
        for t in w_toks:
            vec[t] += idf.get(t, 1.0)
        norm = math.sqrt(sum(v * v for v in vec.values()))
        if norm > 0:
            vec = {k: v / norm for k, v in vec.items()}
        occ_win_vecs.append(vec)

    # Precompute pair lexical stats by unique (src_id, dst_id)
    lex_cache: dict[tuple[int, int], tuple[float, ...]] = {}
    pair_sum = priors["pair_sum"]
    pair_cnt = priors["pair_cnt"]
    src_sum = priors["src_sum"]
    src_cnt = priors["src_cnt"]
    dst_sum = priors["dst_sum"]
    dst_cnt = priors["dst_cnt"]
    dst_proto = priors["dst_proto"]

    feats = np.zeros((n_pairs, 18), dtype=np.float32)
    for pi in range(n_pairs):
        oid = int(pair_occ_idx[pi])
        sid = int(pair_src_id[pi])
        did = int(pair_dst_id[pi])
        key = (sid, did)
        cached = lex_cache.get(key)
        if cached is None:
            sw = vocab_words[sid]
            dw = vocab_words[did]
            ng_s = char_ngrams(sw, 3)
            ng_d = char_ngrams(dw, 3)
            jacc = len(ng_s & ng_d) / max(1, len(ng_s | ng_d))
            lev = levenshtein_ratio(sw, dw)
            len_s = float(len(sw))
            len_d = float(len(dw))
            len_ratio = min(len_s, len_d) / max(1.0, max(len_s, len_d))
            pref3 = 1.0 if sw[:3] == dw[:3] else 0.0
            suf2 = 1.0 if sw[-2:] == dw[-2:] else 0.0
            src_stop = 1.0 if sw in STOPWORDS else 0.0
            dst_stop = 1.0 if dw in STOPWORDS else 0.0
            antonym = 1.0 if (sw, dw) in ANTONYM_PAIRS else 0.0
            fan = math.log1p(fanout_map.get(sw, 0))
            pc = pair_cnt.get(key, 0)
            p_prior = (pair_sum.get(key, 0.0) + 1.0) / (pc + 3.0)
            sc = src_cnt.get(sid, 0)
            s_prior = (src_sum.get(sid, 0.0) + 1.0) / (sc + 3.0)
            dc = dst_cnt.get(did, 0)
            d_prior = (dst_sum.get(did, 0.0) + 1.0) / (dc + 3.0)
            cached = (
                jacc, lev, len_s / 12.0, len_d / 12.0, len_ratio, pref3, suf2,
                src_stop, dst_stop, antonym, fan, p_prior, math.log1p(pc), s_prior, d_prior,
            )
            lex_cache[key] = cached

        # Context window cosine to dst prototype
        wvec = occ_win_vecs[oid]
        dvec = dst_proto.get(did)
        proto_cos = 0.0
        if wvec and dvec:
            for k, v in wvec.items():
                if k in dvec:
                    proto_cos += v * dvec[k]

        feats[pi, :15] = cached
        feats[pi, 15] = occ_qlen[oid]
        feats[pi, 16] = occ_rel_pos[oid]
        feats[pi, 17] = proto_cos

    return feats


def compute_scalar_metrics(y_true_bin: np.ndarray, scores: np.ndarray, is_swords: np.ndarray | None = None) -> dict:
    # Fast ROC-AUC via rank method
    pos = y_true_bin == 1
    n_pos = int(pos.sum())
    n_neg = int(len(y_true_bin) - n_pos)
    if n_pos == 0 or n_neg == 0:
        auc = 0.5
    else:
        order = np.argsort(scores, kind="mergesort")
        ranks = np.empty(len(scores), dtype=np.float64)
        ranks[order] = np.arange(1, len(scores) + 1, dtype=np.float64)
        auc = float((ranks[pos].sum() - n_pos * (n_pos + 1) / 2.0) / (n_pos * n_neg))

    probs = 1.0 / (1.0 + np.exp(-np.clip(scores, -30.0, 30.0))) if (scores.min() < 0 or scores.max() > 1) else np.clip(scores, 1e-6, 1.0 - 1e-6)
    pred = (probs >= 0.5).astype(np.int32)
    tp = int(((pred == 1) & (y_true_bin == 1)).sum())
    fp = int(((pred == 1) & (y_true_bin == 0)).sum())
    fn = int(((pred == 0) & (y_true_bin == 1)).sum())
    prec = tp / max(1, tp + fp)
    rec = tp / max(1, tp + fn)
    f1 = 2 * prec * rec / max(1e-9, prec + rec)
    bce = -float(np.mean(y_true_bin * np.log(np.clip(probs, 1e-6, 1.0)) + (1 - y_true_bin) * np.log(np.clip(1.0 - probs, 1e-6, 1.0))))
    out = {"auc": round(auc, 4), "f1_05": round(f1, 4), "prec_05": round(prec, 4), "rec_05": round(rec, 4), "bce": round(bce, 4)}
    if is_swords is not None and is_swords.any():
        sw_mask = is_swords == 1
        out["swords_auc"] = compute_scalar_metrics(y_true_bin[sw_mask], scores[sw_mask])["auc"]
    return out


class TabularMLP(nn.Module):
    def __init__(self, in_dim: int, hidden: int = 128, depth: int = 2, dropout: float = 0.1):
        super().__init__()
        if depth == 1:
            self.net = nn.Linear(in_dim, 1)
        else:
            layers = [nn.Linear(in_dim, hidden), nn.SiLU(), nn.Dropout(dropout)]
            if depth >= 3:
                layers += [nn.Linear(hidden, hidden // 2), nn.SiLU(), nn.Dropout(dropout), nn.Linear(hidden // 2, 1)]
            else:
                layers += [nn.Linear(hidden, 1)]
            self.net = nn.Sequential(*layers)

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.net(x).squeeze(-1)


class DualProjectionGate(nn.Module):
    """Low-rank projection + scalar interaction + residual MLP over frozen transformer representations."""
    def __init__(
        self,
        ctx_dim: int,
        word_dim: int,
        scalar_dim: int,
        proj_dim: int = 64,
        hidden: int = 128,
        linear_only: bool = False,
        use_dual_l14: bool = False,
    ):
        super().__init__()
        self.use_dual_l14 = use_dual_l14
        self.proj_ctx = nn.Linear(ctx_dim, proj_dim, bias=False)
        self.proj_word = nn.Linear(word_dim, proj_dim, bias=False)
        if use_dual_l14:
            self.proj_ctx14 = nn.Linear(ctx_dim, proj_dim, bias=False)
            self.proj_ctx_end = nn.Linear(ctx_dim, proj_dim, bias=False)
            vec_dim = proj_dim * 8
        else:
            vec_dim = proj_dim * 6
        in_dim = vec_dim + scalar_dim
        self.linear_only = linear_only
        if linear_only:
            self.head = nn.Linear(in_dim, 1)
        else:
            self.head = nn.Sequential(
                nn.Linear(in_dim, hidden),
                nn.LayerNorm(hidden),
                nn.SiLU(),
                nn.Dropout(0.15),
                nn.Linear(hidden, hidden // 2),
                nn.SiLU(),
                nn.Linear(hidden // 2, 1),
            )

    def forward(
        self,
        h_focal: torch.Tensor,
        h_ctx2: torch.Tensor,
        e_src: torch.Tensor,
        e_dst: torch.Tensor,
        scalars: torch.Tensor,
        h14_focal: torch.Tensor | None = None,
    ) -> torch.Tensor:
        pf = F.normalize(self.proj_ctx(h_focal), dim=-1)
        ps = F.normalize(self.proj_word(e_src), dim=-1)
        pd = F.normalize(self.proj_word(e_dst), dim=-1)
        if self.use_dual_l14 and h14_focal is not None:
            p14 = F.normalize(self.proj_ctx14(h14_focal), dim=-1)
            pend = F.normalize(self.proj_ctx_end(h_ctx2), dim=-1)
            feats = torch.cat(
                [pf, p14, pend, pd - ps, pf * pd, torch.abs(pf - pd), p14 * pd, pend * pd, scalars],
                dim=-1,
            )
        else:
            pq = F.normalize(self.proj_ctx(h_ctx2), dim=-1)
            feats = torch.cat([pf, pq, pd - ps, pf * pd, torch.abs(pf - pd), pq * pd, scalars], dim=-1)
        return self.head(feats).squeeze(-1)


def fit_tabular_model(
    x_tr: np.ndarray,
    y_tr: np.ndarray,
    w_tr: np.ndarray,
    x_dev: np.ndarray,
    y_dev: np.ndarray,
    epochs: int = 18,
    lr: float = 3e-3,
    weight_decay: float = 1e-3,
    depth: int = 2,
    hidden: int = 128,
    seed: int = 42,
) -> tuple[TabularMLP, np.ndarray, np.ndarray]:
    torch.manual_seed(seed)
    mu = x_tr.mean(axis=0, keepdims=True)
    sd = np.maximum(x_tr.std(axis=0, keepdims=True), 1e-4)
    x_tr_n = np.clip((x_tr - mu) / sd, -10.0, 10.0).astype(np.float32)
    x_dev_n = np.clip((x_dev - mu) / sd, -10.0, 10.0).astype(np.float32)

    model = TabularMLP(x_tr.shape[1], hidden=hidden, depth=depth)
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=weight_decay)
    tx = torch.from_numpy(x_tr_n)
    ty = torch.from_numpy(y_tr.astype(np.float32))
    tw = torch.from_numpy(w_tr.astype(np.float32))
    dx = torch.from_numpy(x_dev_n)

    best_auc = -1.0
    best_state = None
    bs = 2048
    n = len(x_tr_n)
    rng = np.random.default_rng(seed)

    for _ep in range(epochs):
        model.train()
        perm = rng.permutation(n)
        for s in range(0, n, bs):
            idx = perm[s : s + bs]
            logits = model(tx[idx])
            loss = (F.binary_cross_entropy_with_logits(logits, ty[idx], reduction="none") * tw[idx]).mean()
            opt.zero_grad()
            loss.backward()
            opt.step()

        model.eval()
        with torch.no_grad():
            dev_logits = model(dx).numpy()
        m = compute_scalar_metrics((y_dev >= 0.5).astype(np.int32), dev_logits)
        if m["auc"] > best_auc:
            best_auc = m["auc"]
            best_state = {k: v.clone() for k, v in model.state_dict().items()}

    if best_state is not None:
        model.load_state_dict(best_state)
    model.eval()
    return model, mu, sd
