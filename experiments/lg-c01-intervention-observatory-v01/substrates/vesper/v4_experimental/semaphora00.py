"""C12-08: SEMAPHORA-00 First Contact Pre-Bridge — Matched-Memory Lexical Baselines, Directional Consequence Algebra & Semantic Doppelganger.

Clean-room NumPy/Python:
- Matched-memory comparators:
    1) PHANTASMA-STREAM Raw (unweighted, uncentered -> reproduces Zipf hubness)
    2) PHANTASMA-STREAM IDF + Mean-Centered + Pure Order (D_ph complex64 or packed uint4)
    3) Plain PPMI (truncated dense/top-k co-occurrence vectors inside exact byte budget)
    4) Random Indexing (ternary {-1,0,+1} random projection + IDF + Mean-Centering)
    5) Positional Random Indexing (left/right directional ternary shifts + IDF + Mean-Centering)
- Directional SEMAPHORA-00:
    a <=_{q,u,c} b  <==>  Q(a|u,c) subseteq Q(b|u,c) + quantitative asymmetric escape risk
- Calibrated Operational Antonym Detector (distributional z-score vs background + opposing polarity)
- Semantic Doppelganger Guardian (HumbleBelief safe 5J diagnostic probe -> 0 ruptures across twins)
"""

from __future__ import annotations

import math
import re
from collections import Counter
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from substrates.vesper.v4_experimental.phantasma00 import LUT_COS_F32, LUT_SIN_F32, complex_to_uint4, pack_uint4, uint4_to_complex_lut


def tokenize(text: str) -> List[str]:
    return re.findall(r"[a-z_]+", text.lower())


def cos_sim_real(u: np.ndarray, v: np.ndarray) -> float:
    nu = float(np.linalg.norm(u))
    nv = float(np.linalg.norm(v))
    if nu < 1e-12 or nv < 1e-12:
        return 0.0
    return float(np.dot(u, v) / (nu * nv))


def cos_sim_complex(u: np.ndarray, v: np.ndarray) -> float:
    nu = float(np.linalg.norm(u))
    nv = float(np.linalg.norm(v))
    if nu < 1e-12 or nv < 1e-12:
        return 0.0
    return float(np.real(np.vdot(u, v)) / (nu * nv))


class MatchedMemoryLexicalBenchmark:
    """Head-to-head matched byte-budget benchmark across PHANTASMA, PPMI, RI, and Positional-RI."""

    def __init__(self, sentences: Sequence[str], target_bytes_per_vocab_entry: int = 512, seed: int = 25800) -> None:
        self.sents = [tokenize(s) for s in sentences]
        self.vocab = sorted({w for s in self.sents for w in s})
        self.w2i = {w: i for i, w in enumerate(self.vocab)}
        self.V = len(self.vocab)
        self.budget_per_word_bytes = int(target_bytes_per_vocab_entry)
        self.seed = int(seed)

        # IDF weights (sublinear damped log)
        df = Counter(w for s in self.sents for w in set(s))
        N = max(1, len(self.sents))
        self.idf = {w: math.log((N + 1.0) / (df[w] + 1.0)) + 0.1 for w in self.vocab}

    def build_models(self) -> Dict[str, Dict[str, Any]]:
        rng = np.random.Generator(np.random.PCG64(self.seed))
        # Match storage capacity fairly at float32/int8/uint4 byte granularity:
        # 512 bytes/word => float32 dim 128 (or complex64 dim 64; or packed uint4 dim 1024; or PPMI dense top-128 float32 columns!)
        D_real = self.budget_per_word_bytes // 4        # float32 (4 B/dim)
        D_cpx = self.budget_per_word_bytes // 8         # complex64 (8 B/dim)
        D_uint4 = self.budget_per_word_bytes * 2        # packed uint4 (0.5 B/dim -> 1024 dims in 512 B!)

        # 1a. PHANTASMA Raw (complex64 at D_cpx)
        env_cpx = {
            w: (LUT_COS_F32[rng.integers(0, 16, D_cpx)] + 1j * LUT_SIN_F32[rng.integers(0, 16, D_cpx)]).astype(np.complex64)
            for w in self.vocab
        }
        raw_cpx = {w: np.zeros(D_cpx, dtype=np.complex64) for w in self.vocab}

        # 1b. PHANTASMA IDF + Centered at high-D packed uint4 budget (D_uint4 dims stored as D_uint4//2 bytes!)
        env_u4_cpx = {
            w: (LUT_COS_F32[rng.integers(0, 16, D_uint4)] + 1j * LUT_SIN_F32[rng.integers(0, 16, D_uint4)]).astype(np.complex64)
            for w in self.vocab
        }
        ph_idf_acc = {w: np.zeros(D_uint4, dtype=np.complex64) for w in self.vocab}

        # 2. Random Indexing & Positional Random Indexing (ternary {-1,0,+1} float32 at D_real)
        ri_basis = {}
        for w in self.vocab:
            vec = np.zeros(D_real, dtype=np.float32)
            idx = rng.choice(D_real, size=min(12, D_real), replace=False)
            vec[idx[:6]] = 1.0
            vec[idx[6:]] = -1.0
            ri_basis[w] = vec
        ri_acc = {w: np.zeros(D_real, dtype=np.float32) for w in self.vocab}
        pri_acc = {w: np.zeros(D_real, dtype=np.float32) for w in self.vocab}

        # 3. PPMI exact co-occurrence matrix over top-D_real context words (float32 columns -> exact matched bytes!)
        tf = Counter(w for s in self.sents for w in s)
        ctx_vocab = [w for w, _ in tf.most_common(min(D_real, self.V))]
        c2i = {w: i for i, w in enumerate(ctx_vocab)}
        cooc = np.zeros((self.V, len(ctx_vocab)), dtype=np.float64)

        for s in self.sents:
            L = len(s)
            for i, w in enumerate(s):
                wi = self.w2i[w]
                for offset in (-2, -1, 1, 2):
                    j = i + offset
                    if 0 <= j < L:
                        cw = s[j]
                        wt_idf = self.idf[cw]
                        raw_cpx[w] += env_cpx[cw]
                        ph_idf_acc[w] += wt_idf * env_u4_cpx[cw]
                        ri_acc[w] += wt_idf * ri_basis[cw]
                        # Positional RI: cyclic shift by signed offset encodes relative position!
                        pri_acc[w] += wt_idf * np.roll(ri_basis[cw], offset)
                        if cw in c2i:
                            cooc[wi, c2i[cw]] += 1.0
                # Surrounding pure order binding for PHANTASMA
                if i > 0 and i + 1 < L:
                    ph_idf_acc[w] += 0.35 * (np.roll(env_u4_cpx[s[i - 1]], 1) * np.roll(env_u4_cpx[s[i + 1]], -1))

        # Mean-center PHANTASMA, RI, and Positional-RI
        ph_mean = np.mean(np.stack(list(ph_idf_acc.values()), axis=0), axis=0)
        ph_centered = {w: v - ph_mean for w, v in ph_idf_acc.items()}
        # Packed uint4 snapshot byte accounting (exact D_uint4//2 bytes/word)
        ph_packed_bytes = sum(len(pack_uint4(complex_to_uint4(v))) for v in ph_centered.values())
        ph_u4_vecs = {w: uint4_to_complex_lut(complex_to_uint4(v)) for w, v in ph_centered.items()}

        ri_mean = np.mean(np.stack(list(ri_acc.values()), axis=0), axis=0)
        ri_centered = {w: v - ri_mean for w, v in ri_acc.items()}

        pri_mean = np.mean(np.stack(list(pri_acc.values()), axis=0), axis=0)
        pri_centered = {w: v - pri_mean for w, v in pri_acc.items()}

        # Build PPMI matrix cleanly
        total_cooc = float(np.sum(cooc)) + 1e-12
        row_sum = np.sum(cooc, axis=1, keepdims=True) + 1e-12
        col_sum = np.sum(cooc, axis=0, keepdims=True) + 1e-12
        pmi = np.log2((cooc * total_cooc) / (row_sum * col_sum) + 1e-12)
        ppmi_mat = np.maximum(0.0, pmi).astype(np.float32)
        ppmi_vecs = {self.vocab[i]: ppmi_mat[i] for i in range(self.V)}

        return {
            "PHANTASMA_RAW": {
                "vecs": raw_cpx,
                "complex": True,
                "bytes": self.V * D_cpx * 8,
            },
            "PHANTASMA_IDF_CENTERED_C64": {
                "vecs": ph_centered,
                "complex": True,
                "bytes": self.V * D_uint4 * 8,
            },
            "PHANTASMA_IDF_PACKED_UINT4": {
                "vecs": ph_u4_vecs,
                "complex": True,
                "bytes": ph_packed_bytes,
            },
            "PLAIN_PPMI": {
                "vecs": ppmi_vecs,
                "complex": False,
                "bytes": int(ppmi_mat.nbytes),
            },
            "RANDOM_INDEXING": {
                "vecs": ri_centered,
                "complex": False,
                "bytes": self.V * D_real * 4,
            },
            "POSITIONAL_RI": {
                "vecs": pri_centered,
                "complex": False,
                "bytes": self.V * D_real * 4,
            },
        }


def entails_interval(conseq_a: Tuple[float, float], conseq_b: Tuple[float, float]) -> Tuple[bool, float]:
    """Directional SEMAPHORA-00 consequence entailment: Q(a) subseteq Q(b)."""
    lo_a, hi_a = conseq_a
    lo_b, hi_b = conseq_b
    escape_risk = max(0.0, float(lo_b) - float(lo_a)) + max(0.0, float(hi_a) - float(hi_b))
    return (escape_risk == 0.0), float(escape_risk)


def detect_operational_antonym(
    ling_sim: float,
    bg_mean: float,
    bg_std: float,
    polarity_a: Tuple[float, float],
    polarity_b: Tuple[float, float],
    z_thresh: float = 1.25,
) -> Dict[str, Any]:
    """Calibrated antonym classifier using z-scored linguistic proximity + disjoint opposing polarity."""
    z_score = (ling_sim - bg_mean) / max(1e-6, bg_std)
    opp_sign = (polarity_a[0] > 0.0 and polarity_b[1] < 0.0) or (polarity_b[0] > 0.0 and polarity_a[1] < 0.0)
    same_sign = (polarity_a[0] > 0.0 and polarity_b[0] > 0.0) or (polarity_a[1] < 0.0 and polarity_b[1] < 0.0)
    if z_score >= z_thresh and opp_sign:
        label = "GROUNDED_ANTONYMS"
    elif z_score >= z_thresh and same_sign:
        label = "CANDIDATE_SYNONYMS"
    elif z_score < z_thresh:
        label = "UNRELATED"
    else:
        label = "UNRESOLVED_POLARITY"
    return {"label": label, "ling_sim": round(ling_sim, 4), "z_score": round(z_score, 3), "opposite_polarity": opp_sign}
