"""C14-02: Deaf Dictionary (SEMAPHORA-02) & Directional METAMORPHA-00 Substitutability Filter.

Stage A (<= 8 MiB Lexical Store):
  Strict matched-budget comparison on unseen multi-register held-out probe suite:
    1) FIRST_ORDER_POSITIONAL_RI
    2) TYPED_SLOT_SECOND_ORDER_PPMI (<L1:w _>, <_ R1:w> paradigmatic frame signatures)
    3) HYBRID_RI_PLUS_TYPED_PPMI

Stage B (<= 64 KiB Core):
  Mandatory Directional METAMORPHA-00 3-Tuple Filter: (DomCompat, EscapeRisk, SignedPolarity)
    - SAFE_ONE_WAY_SPECIALIZATION
    - MAGNITUDE_VARIANT
    - OPERATIONAL_ANTONYM (blocked from synonymous swap!)
    - DOMAIN_MISMATCH (blocked from synonymous swap!)
"""

from __future__ import annotations

import base64
import hashlib
import json
import math
import re
from collections import Counter, defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

LEXICAL_CEILING_B = 8 * 1024 * 1024


def _tok(text: str) -> List[str]:
    return re.findall(r"[a-z]+", text.lower())


class DeafDictionaryBenchmark:
    """Matched-budget Stage-A comparison: 1st-Order Positional-RI vs 2nd-Order Typed-Slot PPMI vs Hybrid."""

    def __init__(self, max_vocab: int = 5000, dim_ri: int = 128, top_slots: int = 384, seed: int = 27200) -> None:
        self.max_vocab = int(max_vocab)
        self.dim_ri = int(dim_ri)
        self.top_slots = int(top_slots)
        self.seed = int(seed)
        self.vocab: List[str] = []
        self.w2i: Dict[str, int] = {}
        self.ri_vecs: np.ndarray = np.zeros((0, 0), dtype=np.float32)
        self.slot_ppmi_vecs: np.ndarray = np.zeros((0, 0), dtype=np.float32)
        self.hybrid_vecs: np.ndarray = np.zeros((0, 0), dtype=np.float32)

    def fit_multi_register(self, train_texts: Sequence[str]) -> Dict[str, Any]:
        sents = [_tok(t) for t in train_texts]
        sents = [s for s in sents if len(s) >= 2]
        tf = Counter(w for s in sents for w in s)
        df = Counter(w for s in sents for w in set(s))
        self.vocab = [w for w, _ in tf.most_common(self.max_vocab)]
        self.w2i = {w: i for i, w in enumerate(self.vocab)}
        V = len(self.vocab)
        N_doc = max(1, len(sents))
        idf = np.array([math.log((N_doc + 1.0) / (df[w] + 1.0)) + 0.1 for w in self.vocab], dtype=np.float32)

        # 1. First-Order Positional RI (ternary random basis shifted +/-1, +/-2)
        basis = np.zeros((V, self.dim_ri), dtype=np.float32)
        for idx, w in enumerate(self.vocab):
            sd = int.from_bytes(hashlib.blake2b(w.encode("utf-8"), digest_size=8).digest(), "little")
            rg = np.random.Generator(np.random.PCG64(sd))
            picks = rg.choice(self.dim_ri, size=8, replace=False)
            basis[idx, picks[:4]] = 1.0
            basis[idx, picks[4:]] = -1.0
        wbasis = basis * idf[:, None]
        shifted = {off: np.roll(wbasis, off, axis=1) for off in (-2, -1, 1, 2)}
        ri_acc = np.zeros((V, self.dim_ri), dtype=np.float32)

        # 2. Typed-Slot Second-Order Frames: count <L1:w> and <R1:w> + bigrams <L1:w1 R1:w2>
        slot_tf: Counter[str] = Counter()
        for s in sents:
            for i in range(len(s)):
                if s[i] not in self.w2i:
                    continue
                if i > 0:
                    slot_tf[f"L1:{s[i-1]}"] += 1
                if i + 1 < len(s):
                    slot_tf[f"R1:{s[i+1]}"] += 1
                if i > 0 and i + 1 < len(s):
                    slot_tf[f"B:{s[i-1]}_{s[i+1]}"] += 1

        chosen_slots = [sl for sl, _ in slot_tf.most_common(self.top_slots)]
        s2i = {sl: i for i, sl in enumerate(chosen_slots)}
        slot_counts = np.zeros((V, len(chosen_slots)), dtype=np.float32)

        for s in sents:
            idxs = [self.w2i.get(w, -1) for w in s]
            L = len(s)
            for i, wi in enumerate(idxs):
                if wi < 0:
                    continue
                for off in (-2, -1, 1, 2):
                    j = i + off
                    if 0 <= j < L and idxs[j] >= 0:
                        ri_acc[wi] += shifted[off][idxs[j]]
                if i > 0:
                    si = s2i.get(f"L1:{s[i-1]}")
                    if si is not None:
                        slot_counts[wi, si] += 1.0
                if i + 1 < L:
                    si = s2i.get(f"R1:{s[i+1]}")
                    if si is not None:
                        slot_counts[wi, si] += 1.0
                if i > 0 and i + 1 < L:
                    si = s2i.get(f"B:{s[i-1]}_{s[i+1]}")
                    if si is not None:
                        slot_counts[wi, si] += 1.5

        # Normalize First-Order Positional-RI
        ri_acc -= np.mean(ri_acc, axis=0, keepdims=True)
        ri_norm = ri_acc / (np.linalg.norm(ri_acc, axis=1, keepdims=True) + 1e-9)
        self.ri_vecs = ri_norm.astype(np.float32)

        # Compute Second-Order Typed-Slot PPMI & normalize rows
        tot = float(np.sum(slot_counts)) + 1e-9
        rsum = np.sum(slot_counts, axis=1, keepdims=True) + 1e-9
        csum = np.sum(slot_counts, axis=0, keepdims=True) + 1e-9
        ppmi = np.maximum(0.0, np.log2((slot_counts * tot) / (rsum * csum) + 1e-9))
        self.slot_ppmi_vecs = (ppmi / (np.linalg.norm(ppmi, axis=1, keepdims=True) + 1e-9)).astype(np.float32)

        # Hybrid representation projecting concatenated (RI + SVD-compressed/slot) cleanly at normalized weights
        self.hybrid_vecs = np.hstack([0.65 * self.ri_vecs, 0.75 * self.slot_ppmi_vecs]).astype(np.float32)
        self.hybrid_vecs /= np.linalg.norm(self.hybrid_vecs, axis=1, keepdims=True) + 1e-9

        return {
            "vocab_size": V,
            "train_sentences": len(sents),
            "ri_float16_bytes": int(self.ri_vecs.astype(np.float16).nbytes),
            "typed_slot_ppmi_float16_bytes": int(self.slot_ppmi_vecs.astype(np.float16).nbytes),
            "hybrid_float16_bytes": int(self.hybrid_vecs.astype(np.float16).nbytes),
        }

    def eval_probe_suite(self, matrix: np.ndarray, probes: Sequence[Tuple[str, str, str]]) -> Dict[str, Any]:
        """Evaluate recall@k and mean cosine across unseen multi-register held-out probes."""
        hits = {1: 0, 5: 0, 10: 0, 20: 0}
        tested = 0
        rows = []
        for w, target, reg in probes:
            iw, it = self.w2i.get(w), self.w2i.get(target)
            if iw is None or it is None:
                continue
            tested += 1
            sims = matrix @ matrix[iw]
            sims[iw] = -2.0
            rank_order = np.argsort(sims)[::-1]
            rnk = int(np.where(rank_order == it)[0][0]) + 1
            for k in hits:
                if rnk <= k:
                    hits[k] += 1
            rows.append({"word": w, "target": target, "register": reg, "rank": rnk, "sim": round(float(sims[it]), 4)})
        return {
            "tested": tested,
            "recall_at": {str(k): f"{hits[k]}/{tested}" for k in (1, 5, 10, 20)},
            "recall20_num": hits[20],
            "mean_rank": round(float(np.mean([r["rank"] for r in rows])) if rows else 9999.0, 2),
            "rows": rows,
        }


# ---------------------------------------------------------------------------
# Stage B: Directional METAMORPHA-00 3-Tuple Consequence Substitutability Filter
# ---------------------------------------------------------------------------
@dataclass(frozen=True)
class ConsequenceProfile:
    name: str
    domain_kind: str        # "thermal_vessel", "thermal_action", "thermal_state_var", "io_action", "io_resource", "temporal_noun"
    outcome_range: Tuple[float, float]  # signed physical/operational consequence interval


def metamorpha_classify(src: ConsequenceProfile, dst: ConsequenceProfile) -> Dict[str, Any]:
    """Classify directed substitution (src -> dst) via 3-tuple (DomCompat, EscapeRisk, SignedPolarity).

    Never swaps antonyms (opposite signs) or domain-mismatched state/action terms regardless of rank-1 PPMI!
    """
    dom_compat = src.domain_kind == dst.domain_kind
    if not dom_compat:
        return {
            "src": src.name,
            "dst": dst.name,
            "dom_compat": False,
            "escape_risk": float("inf"),
            "polarity": "INCOMPATIBLE",
            "verdict": "DOMAIN_MISMATCH",
            "safe_to_substitute": False,
        }

    lo_s, hi_s = src.outcome_range
    lo_d, hi_d = dst.outcome_range
    # Opposite signed polarity detection
    opp = (lo_s > 0.0 and hi_d < 0.0) or (lo_d > 0.0 and hi_s < 0.0)
    if opp:
        return {
            "src": src.name,
            "dst": dst.name,
            "dom_compat": True,
            "escape_risk": round(abs(hi_s - lo_d), 3),
            "polarity": "OPPOSITE_SIGN",
            "verdict": "OPERATIONAL_ANTONYM",
            "safe_to_substitute": False,
        }

    # Directed interval containment Q(src) subseteq Q(dst) -> safe one-way specialization!
    escape_risk = max(0.0, lo_d - lo_s) + max(0.0, hi_s - hi_d)
    if escape_risk == 0.0:
        return {
            "src": src.name,
            "dst": dst.name,
            "dom_compat": True,
            "escape_risk": 0.0,
            "polarity": "SAME_SIGN",
            "verdict": "SAFE_ONE_WAY_SPECIALIZATION",
            "safe_to_substitute": True,
        }

    return {
        "src": src.name,
        "dst": dst.name,
        "dom_compat": True,
        "escape_risk": round(escape_risk, 3),
        "polarity": "SAME_SIGN",
        "verdict": "MAGNITUDE_VARIANT",
        "safe_to_substitute": False,
    }
