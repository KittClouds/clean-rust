"""Chamber 05 Open Lexicon: Raw Stream Segmentation, Clarification, Expansion & Inadequacy (a026).

No external grammar induction or Transformer inheritance:
- Raw unsegmented anonymous character streams over 3-bit state action maps.
- Stage C1: Fixed window vs Exhaustive admissible DP segmentation vs Prefix-free control vs Consequence-aware.
- Stage C2: Active boundary clarification (random vs parse-balanced vs consequence outcome_gain)
            across noiseless, noisy (eta=0.20), and misleading/unavailable clarification channels.
- Stage C3: Limited vocabulary expansion (separates synonym for existing primitive from novel operation).
- Stage C4: Model inadequacy detection (out-of-family operation collapses candidate set to EMPTY -> abstain!).
"""

from __future__ import annotations

import itertools
import time
from functools import lru_cache
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

import numpy as np


WORDS_POOL: Tuple[str, ...] = ("a", "b", "aa", "ab", "ba", "bb")
ALL_STATES = np.arange(8, dtype=np.int32)
PRIMITIVE_MAPS = np.array(
    [
        ALL_STATES ^ 1,                  # op 0: toggle bit 0
        ALL_STATES ^ ((ALL_STATES & 1) << 1),  # op 1: toggle bit 1 iff bit 0 == 1
        ((ALL_STATES << 1) & 7) | (ALL_STATES >> 2),  # op 2: 3-bit left rotate
    ],
    dtype=np.int32,
)
OUT_OF_FAMILY_MAP = ALL_STATES ^ 7  # Bitwise complement (impossible to express in single primitive step or outside repertoire)

ALL_DICTS: List[Tuple[str, ...]] = list(itertools.permutations(WORDS_POOL, 3))


def is_prefix_free(d: Tuple[str, ...]) -> bool:
    return all(not b.startswith(a) for a, b in itertools.permutations(d, 2))


def possible_outcomes(raw: str, s_start: int, lex_dict: Tuple[str, ...], maps: np.ndarray = PRIMITIVE_MAPS) -> frozenset[int]:
    """Exact DP forward image over all admissible segmentations of raw stream."""
    dp: List[Set[int]] = [set() for _ in range(len(raw) + 1)]
    dp[0].add(int(s_start))
    for i in range(len(raw)):
        cur = dp[i]
        if not cur:
            continue
        for j, w in enumerate(lex_dict):
            if raw.startswith(w, i):
                nxt = dp[i + len(w)]
                mp = maps[j]
                for z in cur:
                    nxt.add(int(mp[z]))
    return frozenset(dp[-1])


@lru_cache(maxsize=65536)
def cached_outcomes(d_idx: int, raw: str, s_start: int) -> frozenset[int]:
    return possible_outcomes(raw, s_start, ALL_DICTS[d_idx])


def all_parses_with_boundaries(
    raw: str, s_start: int, lex_dict: Tuple[str, ...], i: int = 0, bs: Tuple[int, ...] = ()
) -> List[Tuple[int, Tuple[int, ...]]]:
    """Return list of (final_state, boundary_tuple) for every valid segmentation of raw."""
    if i == len(raw):
        return [(int(s_start), bs)]
    ret: List[Tuple[int, Tuple[int, ...]]] = []
    for a, w in enumerate(lex_dict):
        if raw.startswith(w, i):
            ret.extend(all_parses_with_boundaries(raw, int(PRIMITIVE_MAPS[a, s_start]), lex_dict, i + len(w), bs + (i + len(w),)))
    return ret


def fixed_window_segment_predict(raw: str, s_start: int, lex_dict: Tuple[str, ...], win: int = 2) -> Optional[int]:
    """Naive baseline: chop raw into fixed-length chunks ignoring actual variable word boundaries."""
    s = int(s_start)
    for i in range(0, len(raw), win):
        tok = raw[i : i + win]
        if tok in lex_dict:
            s = int(PRIMITIVE_MAPS[lex_dict.index(tok), s])
        else:
            return None  # Fails to parse variable-width words!
    return s


class OpenLexiconLearner:
    """Blind open-lexicon acquisition over candidate dictionaries & primitives with inadequacy guard."""

    def __init__(self, prefix_free_prior: bool = False) -> None:
        self.prefix_free_prior = bool(prefix_free_prior)
        if prefix_free_prior:
            self.cand_dict_indices: List[int] = [i for i, d in enumerate(ALL_DICTS) if is_prefix_free(d)]
        else:
            self.cand_dict_indices = list(range(len(ALL_DICTS)))
        self.model_inadequate: bool = False
        self.expansion_synonym_map: Dict[str, Optional[int]] = {}  # new_word -> primitive_op_idx (or None if novel/unknown)
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        return 256 + len(self.cand_dict_indices) * 8 + len(self.expansion_synonym_map) * 48

    def observe_raw_episode(self, raw: str, s_start: int, s_end: int) -> None:
        t0 = time.process_time()
        if not self.cand_dict_indices:
            self.model_inadequate = True
            self.cpu_s += time.process_time() - t0
            return
        self.cand_dict_indices = [i for i in self.cand_dict_indices if int(s_end) in cached_outcomes(i, raw, int(s_start))]
        if len(self.cand_dict_indices) == 0:
            self.model_inadequate = True
        self.cpu_s += time.process_time() - t0

    def predict_raw(self, raw: str, s_start: int, consequence_collapse: bool = True) -> Dict[str, Any]:
        """Predict final state set across all surviving admissible segmentations & candidate dictionaries."""
        t0 = time.process_time()
        if self.model_inadequate or len(self.cand_dict_indices) == 0:
            self.cpu_s += time.process_time() - t0
            return {"pred": None, "status": "MODEL_INADEQUATE_EMPTY_CANDIDATES", "n_outcomes": 0}
        out_set: Set[int] = set()
        for di in self.cand_dict_indices:
            out_set.update(cached_outcomes(di, raw, int(s_start)))
        self.cpu_s += time.process_time() - t0
        if len(out_set) == 0:
            return {"pred": None, "status": "MODEL_INADEQUATE_EMPTY_CANDIDATES", "n_outcomes": 0}
        if len(out_set) == 1:
            return {"pred": next(iter(out_set)), "status": "RESOLVED_UNIQUE", "n_outcomes": 1}
        # Consequence-aware note: multiple candidate dictionaries/parses may yield >1 outcome -> MUST STAY UNRESOLVED!
        return {"pred": None, "status": "UNRESOLVED_AMBIGUOUS_PARSE", "n_outcomes": len(out_set)}

    def probe_unseen_word(self, new_word: str, transitions: Sequence[Tuple[int, int]]) -> Dict[str, Any]:
        """Stage C3: Test whether unseen surface word corresponds to an existing primitive op [0,1,2]
        vs out-of-family/composite operation."""
        t0 = time.process_time()
        matching_ops = []
        for op_j in range(len(PRIMITIVE_MAPS)):
            if all(int(PRIMITIVE_MAPS[op_j, s0]) == int(s1) for s0, s1 in transitions):
                matching_ops.append(op_j)

        if len(matching_ops) == 1:
            op_idx = matching_ops[0]
            self.expansion_synonym_map[new_word] = op_idx
            self.cpu_s += time.process_time() - t0
            return {"classification": "NEW_SYNONYM_EXISTING_OP", "op_idx": op_idx, "abstained": False}

        # Check 2-step composite pairs within existing primitives
        for op_a in range(len(PRIMITIVE_MAPS)):
            for op_b in range(len(PRIMITIVE_MAPS)):
                if all(int(PRIMITIVE_MAPS[op_b, int(PRIMITIVE_MAPS[op_a, s0])]) == int(s1) for s0, s1 in transitions):
                    self.expansion_synonym_map[new_word] = None
                    self.cpu_s += time.process_time() - t0
                    return {"classification": "PROVISIONAL_COMPOSITE_HOLD", "composite": (op_a, op_b), "abstained": True}

        self.expansion_synonym_map[new_word] = None
        self.cpu_s += time.process_time() - t0
        return {"classification": "MODEL_INADEQUATE_OUT_OF_FAMILY_OP", "abstained": True}
