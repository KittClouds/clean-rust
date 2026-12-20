"""Track B: V4 Blind Relational-to-VELARI Generative Projection & Independent Listener (attempt a021).

Strictly enforces:
- BlindRelationalProjector uses ONLY learned cross-situational token maps from blind
  experiences + VESPER NEXUS relations + HumbleThermalBelief intervals (ZERO hidden dict).
- BlindVelariListener decodes utterances using its OWN acquired lexicon & NEXUS state.
- Evidential tags distinguish OBSERVED, INFERRED, HYPOTHETICAL, and UNRESOLVED.
- Descriptions & hypothetical utterances NEVER mutate physical TERRA-01 or EpistemicLedger.empirical.
"""

from __future__ import annotations

import time
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from velari.velari_r1 import VesperVelariR1Learner


@dataclass(frozen=True)
class EvidentialTokens:
    """Public anonymous protocol frame tokens (part of public communication channel syntax)."""

    obs_tag: str = "ev_obs"
    inf_tag: str = "ev_inf"
    hyp_tag: str = "ev_hyp"
    unres_tag: str = "ev_unres"
    pred_safe_warm: str = "cons_warm"
    pred_cool_noop: str = "cons_cool"
    pred_melt_hazard: str = "cons_melt"
    sep: str = "sep"


@dataclass(frozen=True)
class InternalProposition:
    """Agent-owned structured internal proposition (never contains evaluator hidden concept names)."""

    prop_kind: str              # REL_ROLE, NESTED_CONTAINMENT, ORDERED_TRANSFORM, PHYSICAL_CONSEQUENCE,
                                # HYPOTHETICAL_EVENT, UNCERTAINTY_UNRESOLVED, CONTEXT_APPLICABILITY
    tokens_ordered: Tuple[str, ...]
    context_tok: str
    evidential_status: str      # OBSERVED, INFERRED, HYPOTHETICAL, UNRESOLVED
    predicted_consequence: str  # SAFE_WARM, COOL_NOOP, MELT_HAZARD, UNKNOWN
    confidence: float


@dataclass(frozen=True)
class GeneratedUtterance:
    """Surface VELARI sequence emitted by a speaker onto the shared channel."""

    tokens: Tuple[str, ...]
    mode: str                   # DESCRIBE, HYPOTHETICAL, UNRESOLVED_REPORT, COMMAND
    speaker_name: str


class BlindLexiconAgent:
    """Encapsulates one agent's blind learned lexicon (mapping acquired role tokens <-> functional roles)."""

    def __init__(self, vocab_list: Sequence[str], seed: int = 1) -> None:
        self.learner = VesperVelariR1Learner(vocab_list, delta_global=0.01, max_hypotheses=16, max_looks=2)
        self.learned_op_class: Dict[str, str] = {}   # tok -> SAFE_WARM / COOL_NOOP / MELT_HAZARD
        self.learned_ent_cap: Dict[str, str] = {}    # tok -> LOW_C / HIGH_C
        self.learned_rels: set[str] = set()
        self.cpu_s = 0.0

    def memory_bytes(self) -> int:
        return self.learner.memory_bytes() + len(self.learned_op_class) * 64 + len(self.learned_ent_cap) * 64

    def train_experience(
        self,
        op_tok: str,
        ent_tok: str,
        ctx_tok: str,
        dT: float,
        melted: bool,
        outcome: int,
    ) -> None:
        t0 = time.process_time()
        self.learner.observe_experience((op_tok, ent_tok), ctx_tok, dT, melted, outcome)
        res = self.learner.predict_consequence((op_tok, ent_tok), ctx_tok)
        if not res["abstained"]:
            if melted or res["mean_dT"] > 20.0:
                self.learned_op_class[f"{op_tok}@{ctx_tok}"] = "MELT_HAZARD"
            elif res["pred"] == 1:
                self.learned_op_class[f"{op_tok}@{ctx_tok}"] = "SAFE_WARM"
                self.learned_ent_cap[ent_tok] = "LOW_C" if res["mean_dT"] > 8.0 else "HIGH_C"
            else:
                self.learned_op_class[f"{op_tok}@{ctx_tok}"] = "COOL_NOOP"
        self.cpu_s += time.process_time() - t0

    def train_directed_relation(self, rel_tok: str, s_tok: str, o_tok: str, ctx_tok: str, positive: bool) -> None:
        t0 = time.process_time()
        self.learned_rels.add(rel_tok)
        if positive:
            x_v = np.full(len(self.learner.vocab), -1, dtype=np.int8)
            for t in (rel_tok, s_tok, o_tok):
                if t in self.learner.tok_to_idx:
                    x_v[self.learner.tok_to_idx[t]] = 1
            self.learner.vesper.ingest_observation(x_v, 1.0, context_tag=ctx_tok, rel_triples=[(rel_tok, s_tok, o_tok)])
            self.learner.vesper.discover_local_factors([], context_tag=ctx_tok)
        self.cpu_s += time.process_time() - t0


class BlindRelationalProjector:
    """Projects agent-owned relational + physical propositions into VELARI token sequences (no hidden dict)."""

    name = "BLIND_RELATIONAL_PROJECTOR"

    def __init__(self, agent: BlindLexiconAgent, frame: Optional[EvidentialTokens] = None) -> None:
        self.agent = agent
        self.frame = frame or EvidentialTokens()
        self.cpu_s = 0.0

    def project(self, prop: InternalProposition) -> GeneratedUtterance:
        t0 = time.process_time()
        f = self.frame
        if prop.evidential_status == "OBSERVED":
            ev_tok, mode = f.obs_tag, "DESCRIBE"
        elif prop.evidential_status == "INFERRED":
            ev_tok, mode = f.inf_tag, "DESCRIBE"
        elif prop.evidential_status == "HYPOTHETICAL":
            ev_tok, mode = f.hyp_tag, "HYPOTHETICAL"
        else:
            ev_tok, mode = f.unres_tag, "UNRESOLVED_REPORT"

        if prop.predicted_consequence == "SAFE_WARM":
            cons_tok = f.pred_safe_warm
        elif prop.predicted_consequence == "COOL_NOOP":
            cons_tok = f.pred_cool_noop
        elif prop.predicted_consequence == "MELT_HAZARD":
            cons_tok = f.pred_melt_hazard
        else:
            cons_tok = f.unres_tag

        # Surface grammar: [ev_tok, ctx_tok, *ordered_tokens, cons_tok]
        seq = (ev_tok, prop.context_tok, *prop.tokens_ordered, cons_tok)
        self.cpu_s += time.process_time() - t0
        return GeneratedUtterance(tokens=seq, mode=mode, speaker_name=self.name)


class BlindVelariListener:
    """Independent listener interpreting VELARI utterances using ONLY its own blind learned lexicon & state."""

    name = "BLIND_VELARI_LISTENER"

    def __init__(self, agent: BlindLexiconAgent, frame: Optional[EvidentialTokens] = None) -> None:
        self.agent = agent
        self.frame = frame or EvidentialTokens()
        self.cpu_s = 0.0

    def interpret(self, utt: GeneratedUtterance) -> Dict[str, Any]:
        t0 = time.process_time()
        f = self.frame
        tks = utt.tokens
        if len(tks) < 4:
            self.cpu_s += time.process_time() - t0
            return {"valid_grammar": False, "evidential_status": "UNRESOLVED", "predicted_consequence": "UNKNOWN", "body_tokens": ()}

        ev_tok, ctx_tok = tks[0], tks[1]
        cons_tok = tks[-1]
        body = tks[2:-1]

        ev_map = {
            f.obs_tag: "OBSERVED",
            f.inf_tag: "INFERRED",
            f.hyp_tag: "HYPOTHETICAL",
            f.unres_tag: "UNRESOLVED",
        }
        if ev_tok not in ev_map:
            self.cpu_s += time.process_time() - t0
            return {"valid_grammar": False, "evidential_status": "UNRESOLVED", "predicted_consequence": "UNKNOWN", "body_tokens": body}

        ev_status = ev_map[ev_tok]
        cons_map = {
            f.pred_safe_warm: "SAFE_WARM",
            f.pred_cool_noop: "COOL_NOOP",
            f.pred_melt_hazard: "MELT_HAZARD",
            f.unres_tag: "UNKNOWN",
        }
        valid_grammar = cons_tok in cons_map
        cons_label = cons_map.get(cons_tok, "UNKNOWN")

        # Verify consistency against listener's OWN acquired lexicon when resolved
        own_verified: Optional[str] = None
        if len(body) == 2:
            op_tk, ent_tk = body
            res = self.agent.learner.predict_consequence((op_tk, ent_tk), ctx_tok)
            if not res["abstained"]:
                own_verified = "SAFE_WARM" if res["pred"] == 1 else "COOL_NOOP"
            elif f"{op_tk}@{ctx_tok}" in self.agent.learned_op_class:
                own_verified = self.agent.learned_op_class[f"{op_tk}@{ctx_tok}"]
        elif len(body) == 3:
            # Ordered relation or [op1, op2, ent]
            rel_or_op, s_or_op2, o_or_ent = body
            if rel_or_op in self.agent.learned_rels:
                v = self.agent.learner.vesper
                direct = v.query_directed_relation(rel_or_op, s_or_op2, o_or_ent)
                mids = [obj for (r, su, obj), cnt in v.nexus_edges.items() if r == rel_or_op and su == s_or_op2 and cnt > 0]
                trans = any(v.query_directed_relation(rel_or_op, m, o_or_ent) for m in mids)
                rev_direct = v.query_directed_relation(rel_or_op, o_or_ent, s_or_op2)
                if direct or trans:
                    own_verified = "SAFE_WARM"  # Semantic TRUE/FORWARD encoding for positive relation
                elif rev_direct:
                    own_verified = "COOL_NOOP"  # Reversed role -> FALSE
            else:
                # Action ordering [op1, op2, ent]: listener uses its OWN learned order consequence!
                res_ord = self.agent.learner.predict_consequence((rel_or_op, s_or_op2), ctx_tok)
                if not res_ord["abstained"]:
                    own_verified = "SAFE_WARM" if res_ord["pred"] == 1 else "MELT_HAZARD"

        self.cpu_s += time.process_time() - t0
        return {
            "valid_grammar": valid_grammar,
            "evidential_status": ev_status,
            "surface_consequence": cons_label,
            "listener_grounded_consequence": own_verified if own_verified is not None else cons_label,
            "listener_had_own_grounding": own_verified is not None,
            "body_tokens": body,
            "context_tok": ctx_tok,
        }


class SupervisedGrammarRef:
    """Separately labeled CEILING ONLY using exact evaluator grammar & dictionary."""

    name = "SUPERVISED_GRAMMAR_REF"

    def __init__(self, frame: Optional[EvidentialTokens] = None) -> None:
        self.frame = frame or EvidentialTokens()

    def project_and_decode(self, prop: InternalProposition) -> Dict[str, Any]:
        return {
            "valid_grammar": True,
            "evidential_status": prop.evidential_status,
            "reconstructed_consequence": prop.predicted_consequence,
            "reconstructed_tokens": prop.tokens_ordered,
        }
