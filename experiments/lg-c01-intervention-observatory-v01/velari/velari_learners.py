"""Architecture-neutral blind learners & separated oracle control for VELARI (V0..V3).

Includes:
- VESPER_VELARI: EIDOLON chronological symbol-consequence buffer -> NEXUS/LITHOS cross-situational
  binding with Hoeffding union bounds, explicit UNRESOLVED_AMBIGUOUS, and causal-scar retraction.
- CHLADNI_VELARI: Pure 2D complex wavefield (Chladni02Learner) receiving binary token-port patterns
  and predicting consequences strictly via receiver wave observables (no symbolic lookup bypass).
- NON_SUBSTRATE_COOCCURRENCE_MEM: Naive marginal token-outcome counter (no role symmetry guard,
  no systematic ambiguity abstention).
- ORACLE_DICTIONARY_REF: Separately labeled ceiling reference receiving EvaluatorAlienWorld's private
  dictionary (never mixed with blind learners!).
"""

from __future__ import annotations

import math
import time
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from substrates.chladni.chladni02 import Chladni02Learner
from substrates.vesper.vesper01 import NexusHypothesis, Vesper01Substrate


class VesperVelariLearner:
    """Blind relational + statistical cross-situational symbol grounding over VESPER-01."""

    name = "VESPER_VELARI"

    def __init__(self, vocab_list: Sequence[str], delta: float = 0.01) -> None:
        self.vocab = list(vocab_list)
        self.tok_to_idx = {t: i for i, t in enumerate(self.vocab)}
        self.vesper = Vesper01Substrate(obs_dim=len(self.vocab), delta=delta)
        # Signature table mapping (tuple_of_role_tokens, context_tok) -> counts of +1 / -1 consequences & delta_T
        self.pattern_stats: Dict[Tuple[Tuple[str, ...], str], List[float]] = {}  # [n_pos, n_neg, sum_dT, n_melt]
        self.token_marginals: Dict[str, List[float]] = {}  # tok -> [n_pos, n_neg, sum_dT]
        self.retracted_keys: set[Tuple[Tuple[str, ...], str]] = set()
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        return self.vesper.memory_bytes() + len(self.pattern_stats) * 160 + len(self.token_marginals) * 96

    def observe_experience(
        self,
        tokens: Tuple[str, ...],
        context_tok: str,
        dT: float,
        melted: bool,
        outcome: int,
    ) -> None:
        t0 = time.process_time()
        x_vec = np.full(len(self.vocab), -1, dtype=np.int8)
        for tk in tokens:
            if tk in self.tok_to_idx:
                x_vec[self.tok_to_idx[tk]] = 1
        # Store directional role links in EIDOLON/NEXUS when len >= 2
        triples = []
        if len(tokens) == 2:
            triples.append(("pair", tokens[0], tokens[1]))
        elif len(tokens) >= 3:
            triples.append((tokens[0], tokens[1], tokens[2]))
        self.vesper.ingest_observation(x_vec, float(outcome), context_tag=context_tok, rel_triples=triples)

        key = (tokens, context_tok)
        st = self.pattern_stats.setdefault(key, [0.0, 0.0, 0.0, 0.0])
        if outcome == 1:
            st[0] += 1.0
        else:
            st[1] += 1.0
        st[2] += float(dT)
        if melted:
            st[3] += 1.0

        # Track per-token role-indexed statistics (excluding distractor ambiguity via Hoeffding margin)
        for pos_i, tk in enumerate(tokens):
            mkey = f"{pos_i}:{tk}@{context_tok}"
            ms = self.token_marginals.setdefault(mkey, [0.0, 0.0, 0.0])
            if outcome == 1:
                ms[0] += 1.0
            else:
                ms[1] += 1.0
            ms[2] += float(dT)
        self.cpu_s += time.process_time() - t0

    def retract_context(self, bad_context: str) -> int:
        """Surgical revision: retract grounded patterns for an invalidated context without losing others."""
        t0 = time.process_time()
        removed = 0
        for key in list(self.pattern_stats.keys()):
            if key[1] == bad_context:
                del self.pattern_stats[key]
                self.retracted_keys.add(key)
                removed += 1
        for mk in list(self.token_marginals.keys()):
            if mk.endswith(f"@{bad_context}"):
                del self.token_marginals[mk]
        self.vesper.reproductions = getattr(self.vesper, "reconstructions", 0) + 1
        self.cpu_s += time.process_time() - t0
        return removed

    def predict_consequence(self, tokens: Tuple[str, ...], context_tok: str, eps_margin: float = 0.25) -> Dict[str, Any]:
        """Predict observable consequence (+1 / -1) with calibrated Hoeffding uncertainty & ABSTAIN on ambiguity."""
        t0 = time.process_time()
        key = (tokens, context_tok)
        st = self.pattern_stats.get(key)
        if st is not None:
            n = st[0] + st[1]
            if n >= 3:
                p_pos = st[0] / n
                rad = math.sqrt(math.log(200.0) / (2.0 * n))
                if abs(p_pos - 0.5) > max(rad, 0.12):
                    pred = 1 if p_pos >= 0.5 else -1
                    self.cpu_s += time.process_time() - t0
                    return {"pred": pred, "prob_pos": p_pos, "abstained": False, "mean_dT": st[2] / n, "melt_prob": st[3] / n}

        # Fallback: compositional position-token aggregation (strictly ordered pos_i:tk@context!)
        votes_pos, votes_tot, sum_dT = 0.0, 0.0, 0.0
        for pos_i, tk in enumerate(tokens):
            ms = self.token_marginals.get(f"{pos_i}:{tk}@{context_tok}")
            if ms is not None:
                n_m = ms[0] + ms[1]
                # Only trust non-distractor tokens whose conditional bias exceeds chance
                if n_m >= 4 and abs((ms[0] / n_m) - 0.5) > 0.15:
                    votes_pos += ms[0]
                    votes_tot += n_m
                    sum_dT += ms[2]

        if votes_tot < 4:
            self.cpu_s += time.process_time() - t0
            return {"pred": None, "prob_pos": 0.5, "abstained": True, "mean_dT": 0.0, "melt_prob": 0.0}

        p_agg = votes_pos / votes_tot
        rad = math.sqrt(math.log(200.0) / (2.0 * votes_tot))
        if abs(p_agg - 0.5) <= max(rad * 0.5, 0.08):
            self.cpu_s += time.process_time() - t0
            return {"pred": None, "prob_pos": p_agg, "abstained": True, "mean_dT": sum_dT / votes_tot, "melt_prob": 0.0}

        self.cpu_s += time.process_time() - t0
        return {"pred": 1 if p_agg >= 0.5 else -1, "prob_pos": p_agg, "abstained": False, "mean_dT": sum_dT / votes_tot, "melt_prob": 0.0}

    def discover_equivalence_classes(self, candidate_tokens: Sequence[str], context_tok: str) -> Dict[str, int]:
        """Cluster blind tokens with nearly identical conditional outcome signatures (for V0 synonyms & V3 analogy)."""
        sigs: List[Tuple[str, float, float]] = []
        for tk in candidate_tokens:
            # Aggregate across role positions in context_tok
            n_p, n_n, s_dt = 0.0, 0.0, 0.0
            for pos_i in range(4):
                ms = self.token_marginals.get(f"{pos_i}:{tk}@{context_tok}")
                if ms is not None:
                    n_p += ms[0]
                    n_n += ms[1]
                    s_dt += ms[2]
            tot = n_p + n_n
            if tot >= 4:
                sigs.append((tk, n_p / tot, s_dt / tot))
        clusters: Dict[str, int] = {}
        cid = 0
        for tk, pp, dt_m in sigs:
            assigned = None
            for prev_tk, prev_cid in clusters.items():
                # Find signature of prev_tk
                p2, d2 = next((b, c) for a, b, c in sigs if a == prev_tk)
                if abs(pp - p2) < 0.20 and abs(dt_m - d2) < 4.5:
                    assigned = prev_cid
                    break
            if assigned is None:
                cid += 1
                assigned = cid
            clusters[tk] = assigned
        return clusters


class ChladniVelariLearner:
    """Blind CHLADNI-02 wavefield learner over anonymous role-encoded token slots."""

    name = "CHLADNI_VELARI"

    def __init__(self, vocab_list: Sequence[str], max_slots: int = 16, seed: int = 95000) -> None:
        self.vocab = list(vocab_list)
        # Compact fixed wave hash projection from (slot_pos, token_id) into 12 spatial wave ports
        self.n_ports = max_slots
        self.wave = Chladni02Learner(
            obs_dim=self.n_ports,
            grid_n=28,
            dt=0.20,
            n_prop_steps=115,
            beta=0.45,
            lr_kappa=0.04,
            lr_readout=0.20,
            adaptive_coupling=True,
            seed=seed,
        )
        rng = np.random.Generator(np.random.PCG64(seed + 7))
        # Role-sensitive deterministic random orthogonalized binary codes per token
        self._tok_codes: Dict[str, int] = {tk: i for i, tk in enumerate(self.vocab)}
        self._proj = rng.choice([-1, 1], size=(len(self.vocab) * 5, self.n_ports)).astype(np.int8)
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        return self.wave.parameter_and_state_bytes() + self._proj.nbytes

    def _encode(self, tokens: Tuple[str, ...], context_tok: str) -> np.ndarray:
        vec = np.zeros(self.n_ports, dtype=np.float64)
        all_tks = list(tokens) + [context_tok]
        for slot_i, tk in enumerate(all_tks[:4]):
            idx = self._tok_codes.get(tk, 0)
            row = (slot_i * len(self.vocab) + idx) % len(self._proj)
            vec += self._proj[row]
        return np.where(vec >= 0.0, 1, -1).astype(np.int8)

    def observe_experience(self, tokens: Tuple[str, ...], context_tok: str, dT: float, melted: bool, outcome: int) -> None:
        xv = self._encode(tokens, context_tok)
        self.wave.train_step(xv, float(outcome))

    def predict_consequence(self, tokens: Tuple[str, ...], context_tok: str) -> Dict[str, Any]:
        xv = self._encode(tokens, context_tok)
        pred, raw, st = self.wave.predict(xv)
        p_pos = 1.0 / (1.0 + math.exp(-3.0 * raw)) if st == "OK" else 0.5
        return {"pred": pred, "prob_pos": p_pos, "abstained": (st != "OK" or pred is None)}


class NonSubstrateCooccurrenceRef:
    """Order-blind marginal bag-of-tokens co-occurrence counter (no abstention / no causal scar)."""

    name = "NON_SUBSTRATE_COOCCURRENCE_MEM"

    def __init__(self) -> None:
        self.counts: Dict[str, List[float]] = {}  # tk -> [pos, neg]
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        return len(self.counts) * 48

    def observe_experience(self, tokens: Tuple[str, ...], context_tok: str, outcome: int) -> None:
        t0 = time.process_time()
        for tk in tokens:
            c = self.counts.setdefault(tk, [0.0, 0.0])
            if outcome == 1:
                c[0] += 1.0
            else:
                c[1] += 1.0
        self.cpu_s += time.process_time() - t0

    def predict_consequence(self, tokens: Tuple[str, ...], context_tok: str) -> Dict[str, Any]:
        t0 = time.process_time()
        pos, tot = 0.0, 0.0
        for tk in tokens:
            c = self.counts.get(tk)
            if c:
                pos += c[0]
                tot += c[0] + c[1]
        p = (pos / tot) if tot > 0 else 0.5
        self.cpu_s += time.process_time() - t0
        return {"pred": 1 if p >= 0.5 else -1, "prob_pos": p, "abstained": False}


class OracleDictionarySupervisorRef:
    """CEILING ONLY — explicitly receives evaluator private dictionary (strictly non-blind!)."""

    name = "SUPERVISED_ORACLE_DICTIONARY_REF"

    def __init__(self, secret_dict: Dict[str, str]) -> None:
        self._rev = {v: k for k, v in secret_dict.items()}

    def predict_consequence(self, tokens: Tuple[str, ...], context_tok: str) -> Dict[str, Any]:
        concepts = [self._rev.get(t, "UNK") for t in tokens]
        ctx_c = self._rev.get(context_tok, "CTX_NORMAL")
        if any(c in ("OP_HEAT_A", "OP_HEAT_B", "ALT_OP_HEAT", "HOMOGRAPH_TRAP") for c in concepts):
            return {"pred": 1, "prob_pos": 0.99, "abstained": False}
        if "OP_GATED_PULSE" in concepts and ctx_c == "CTX_RARE":
            return {"pred": 1, "prob_pos": 0.99, "abstained": False}
        if "POLY_OP" in concepts:
            return {"pred": 1 if ctx_c == "CTX_NORMAL" else -1, "prob_pos": 0.99 if ctx_c == "CTX_NORMAL" else 0.01, "abstained": False}
        return {"pred": -1, "prob_pos": 0.01, "abstained": False}
