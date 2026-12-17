"""Chamber 03 Semantic Spectrometer: Consequence-Based Retrieval Over VESPER Structures (a025).

Separates:
  1. Candidate Retrieval (prefix hash index / exhaustive / witness narrowing)
  2. Adaptive Discrimination (random / balanced / goal-directed witness probes)
  3. Final Validation (verifies full observable consequence signature before accepting!)

Never conflates fewer probes with lower total computational cost (logs bit inspections,
signature bytes, index build time, update cost, and query latency separately).
"""

from __future__ import annotations

import time
from dataclasses import dataclass
from typing import Any, Dict, Hashable, List, Optional, Sequence, Tuple

import numpy as np


@dataclass
class VesperArchiveEntry:
    entry_id: str
    kind: str                   # 'parity', 'directed_rel', 'macro_thermal', 'synthetic_16'
    surface_tokens: Tuple[str, ...]
    signature: np.ndarray       # uint8 array of observable responses (length P)
    goal_consequence: int       # Task-relevant equivalence class label (e.g. SAFE/MELT or parity sign)
    applicability: str = "ctx_default"
    version: int = 1


class SemanticSpectrometer:
    """Indexed + adaptive consequence-based retriever with explicit final validation."""

    def __init__(self, entries: Sequence[VesperArchiveEntry], prefix_len: int = 8) -> None:
        self.entries: List[VesperArchiveEntry] = list(entries)
        self.n_entries = len(self.entries)
        self.sig_matrix = np.vstack([e.signature for e in self.entries]).astype(np.uint8)
        self.goal_vec = np.array([e.goal_consequence for e in self.entries], dtype=np.int32)
        self.n_probes = int(self.sig_matrix.shape[1]) if self.n_entries > 0 else 0
        self.prefix_len = min(int(prefix_len), self.n_probes)

        t0 = time.process_time()
        # Inverted prefix bucket index over first prefix_len signature bits
        self.prefix_index: Dict[bytes, np.ndarray] = {}
        buckets_tmp: Dict[bytes, List[int]] = {}
        for idx in range(self.n_entries):
            key = self.sig_matrix[idx, : self.prefix_len].tobytes()
            buckets_tmp.setdefault(key, []).append(idx)
        for k_b, idxs in buckets_tmp.items():
            self.prefix_index[k_b] = np.array(idxs, dtype=np.int32)
        # Full signature hash set ONLY for fast validation verification (or direct validation check)
        self.lexical_index: Dict[Tuple[str, ...], List[int]] = {}
        for idx, e in enumerate(self.entries):
            self.lexical_index.setdefault(e.surface_tokens, []).append(idx)
        self.index_build_cpu_s = time.process_time() - t0
        self.update_cpu_s = 0.0

    def storage_bytes(self) -> int:
        idx_bytes = sum(len(k) + v.nbytes for k, v in self.prefix_index.items())
        return int(self.sig_matrix.nbytes + self.goal_vec.nbytes + idx_bytes + len(self.entries) * 64)

    def update_entry(self, idx: int, new_sig: np.ndarray, new_goal: int, new_applicability: Optional[str] = None) -> None:
        """Update stale entry signature and incrementally repair prefix index cleanly."""
        t0 = time.process_time()
        old_key = self.sig_matrix[idx, : self.prefix_len].tobytes()
        if old_key in self.prefix_index:
            arr = self.prefix_index[old_key]
            arr_new = arr[arr != idx]
            if len(arr_new) == 0:
                del self.prefix_index[old_key]
            else:
                self.prefix_index[old_key] = arr_new

        e = self.entries[idx]
        e.signature = np.asarray(new_sig, dtype=np.uint8)
        e.goal_consequence = int(new_goal)
        if new_applicability is not None:
            e.applicability = new_applicability
        e.version += 1
        self.sig_matrix[idx] = e.signature
        self.goal_vec[idx] = e.goal_consequence

        new_key = self.sig_matrix[idx, : self.prefix_len].tobytes()
        if new_key in self.prefix_index:
            self.prefix_index[new_key] = np.append(self.prefix_index[new_key], np.int32(idx))
        else:
            self.prefix_index[new_key] = np.array([idx], dtype=np.int32)
        self.update_cpu_s += time.process_time() - t0

    def query(
        self,
        target_sig: np.ndarray,
        strategy: str,
        target_surface: Optional[Tuple[str, ...]] = None,
        allowed_probes: Optional[Sequence[int]] = None,
        validate_full: bool = True,
        rng: Optional[np.random.Generator] = None,
    ) -> Dict[str, Any]:
        """Execute one retrieval query separating candidate narrowing, discrimination, and final validation."""
        t0 = time.process_time()
        avail = list(range(self.n_probes)) if allowed_probes is None else list(allowed_probes)
        probes_asked = 0
        bit_inspections = 0

        if strategy == "7_LEXICAL_MATCH_REF":
            cands = np.array(self.lexical_index.get(target_surface or (), []), dtype=np.int32)
            # Lexical strategy does ZERO observational probes!
            status = "MATCHED_SINGLE_OR_EQUIV" if len(cands) > 0 else "REJECTED_ABSENT"
            return {
                "matched_indices": cands.tolist(),
                "candidate_count_before_val": int(len(cands)),
                "probes_asked": 0,
                "bit_inspections": 0,
                "status": status,
                "cpu_s": time.process_time() - t0,
            }

        if strategy == "1_EXHAUSTIVE_CONSEQUENCE":
            probes_asked = len(avail)
            bit_inspections = self.n_entries * len(avail)
            sub = self.sig_matrix[:, avail] == target_sig[avail]
            cands = np.flatnonzero(np.all(sub, axis=1))
        elif strategy == "2_FIXED_FINGERPRINT_8":
            p_set = avail[: min(8, len(avail))]
            probes_asked = len(p_set)
            bit_inspections = self.n_entries * len(p_set)
            cands = np.flatnonzero(np.all(self.sig_matrix[:, p_set] == target_sig[p_set], axis=1))
            if validate_full and len(cands) > 0:
                bit_inspections += len(cands) * len(avail)
                probes_asked = max(probes_asked, len(avail))
                cands = cands[np.all(self.sig_matrix[np.ix_(cands, avail)] == target_sig[avail], axis=1)]
        elif strategy == "3_INDEXED_FINGERPRINT":
            key = target_sig[: self.prefix_len].tobytes()
            probes_asked = self.prefix_len
            cands = self.prefix_index.get(key, np.array([], dtype=np.int32))
            bit_inspections = self.prefix_len + len(cands) * len(avail)
            if len(cands) > 0:
                rem = [j for j in avail if j >= self.prefix_len]
                if validate_full and rem:
                    probes_asked += len(rem)
                    cands = cands[np.all(self.sig_matrix[np.ix_(cands, rem)] == target_sig[rem], axis=1)]
        elif strategy in ("4_RANDOM_WITNESS", "5_ADAPTIVE_BALANCED_WITNESS", "6_GOAL_DIRECTED_WITNESS"):
            cands = np.arange(self.n_entries, dtype=np.int32)
            left = list(avail)
            if strategy == "4_RANDOM_WITNESS" and rng is not None:
                rng.shuffle(left)
            while len(cands) > 1 and left:
                if strategy == "4_RANDOM_WITNESS":
                    j = left.pop(0)
                    bit_inspections += len(cands)
                elif strategy == "5_ADAPTIVE_BALANCED_WITNESS":
                    bit_inspections += len(cands) * len(left)
                    sub = self.sig_matrix[np.ix_(cands, left)]
                    p1 = np.sum(sub, axis=0)
                    scores = np.minimum(p1, len(cands) - p1)
                    best_ix = int(np.argmax(scores))
                    j = left.pop(best_ix)
                else:  # 6_GOAL_DIRECTED_WITNESS
                    bit_inspections += len(cands) * len(left)
                    sub = self.sig_matrix[np.ix_(cands, left)]
                    g_c = self.goal_vec[cands]
                    # Pick probe minimizing max remaining distinct goals across outcome 0/1 (tie-break: balance)
                    best_ix = 0
                    best_sc = (-1e18, -1e18)
                    # Vectorized check over probe columns (fast!)
                    for col_i in range(len(left)):
                        mask1 = sub[:, col_i] == 1
                        c1 = len(set(g_c[mask1].tolist())) if np.any(mask1) else 0
                        c0 = len(set(g_c[~mask1].tolist())) if np.any(~mask1) else 0
                        worst_g = max(c1, c0)
                        bal = min(int(np.sum(mask1)), int(len(cands) - np.sum(mask1)))
                        sc = (-float(worst_g), float(bal))
                        if sc > best_sc:
                            best_sc = sc
                            best_ix = col_i
                    j = left.pop(best_ix)
                probes_asked += 1
                cands = cands[self.sig_matrix[cands, j] == target_sig[j]]
                # Early exit ONLY for goal-directed equivalence if unique goal AND validate_full is False;
                # if validate_full=True, we MUST verify remaining columns on surviving candidate(s)!
            cand_before_val = int(len(cands))
            if validate_full and len(cands) > 0 and left:
                # Validate FULL observable signature across remaining allowed probes!
                bit_inspections += len(cands) * len(left)
                cands = cands[np.all(self.sig_matrix[np.ix_(cands, left)] == target_sig[left], axis=1)]
                # Only count remaining probe checks as distinct queries if not already checked:
                probes_asked += len(left)
        else:
            raise ValueError(f"Unknown retrieval strategy: {strategy}")

        if strategy not in ("4_RANDOM_WITNESS", "5_ADAPTIVE_BALANCED_WITNESS", "6_GOAL_DIRECTED_WITNESS"):
            cand_before_val = int(len(cands))

        if len(cands) == 0:
            status = "REJECTED_ABSENT"
        elif len({int(self.goal_vec[i]) for i in cands}) == 1:
            status = "MATCHED_SINGLE_OR_EQUIV"
        else:
            status = "UNRESOLVED_AMBIGUOUS"

        return {
            "matched_indices": cands.tolist(),
            "candidate_count_before_val": cand_before_val,
            "probes_asked": probes_asked,
            "bit_inspections": bit_inspections,
            "status": status,
            "cpu_s": time.process_time() - t0,
        }
