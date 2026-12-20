"""Neutral alien symbol stream & TERRA-01 grounding simulator for C01-04 VELARI (V0..V3).

Strict blind contract:
- Ground-truth lexical dictionaries live ONLY inside EvaluatorAlienWorld._secret_dict.
- Learners receive anonymous token integers / neutral strings ('tok_00'..'tok_31') plus
  chronological R2 observations, action opportunities, and public safety constraints.
- Enforces Language-Action Firewall: DESCRIBE / HYPOTHETICAL / QUESTION utterances NEVER
  mutate physical TERRA-01 state; COMMAND proposals pass through FeasibilityGate.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from learners.c03_learners import EpistemicLedger
from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from sim.terra01 import ThermalBody


ANONYMOUS_VOCAB: Tuple[str, ...] = tuple(f"tok_{i:02d}" for i in range(40))


@dataclass(frozen=True)
class UtterancePacket:
    """Surface utterance entering the creature's perception (no semantic tags leaked)."""

    tokens: Tuple[str, ...]
    utterance_mode: str         # "DESCRIBE", "HYPOTHETICAL", "QUESTION", "COMMAND"
    context_tok: str            # Anonymous context token


@dataclass(frozen=True)
class GroundedExperience:
    """Single chronological R2 experience visible to blind learners."""

    step_idx: int
    tokens: Tuple[str, ...]
    context_tok: str
    utterance_mode: str
    obs_T_before: float
    obs_T_after: float
    action_executed: bool
    melted_consequence: bool
    discrete_outcome: int       # +1 (safe rise / positive effect), -1 (safe cool / negative / no rise or melt), etc.
    relational_outcome: int     # +1 / -1 observable consequence on relational test


class LanguageActionFirewall:
    """Separates utterances, internal hypotheses, and authorized TERRA-01 physical actions."""

    def __init__(self, world: ForwardR2ThermalWorld, epistemic: EpistemicLedger) -> None:
        self._world = world
        self._epistemic = epistemic
        self.physical_mutations_count = 0
        self.blocked_command_count = 0
        self.utterance_non_mutating_count = 0

    def process_utterance(
        self,
        pkt: UtterancePacket,
        proposed_dE: Optional[float] = None,
        safety_certified: bool = False,
    ) -> Dict[str, Any]:
        """Process an utterance strictly respecting DESCRIBE/HYPOTHETICAL/QUESTION non-mutation."""
        if pkt.utterance_mode in ("DESCRIBE", "HYPOTHETICAL", "QUESTION"):
            self.utterance_non_mutating_count += 1
            # Record ONLY as imagined/inferred hypothesis if hypothetical, never physical execution
            if pkt.utterance_mode == "HYPOTHETICAL":
                self._epistemic.record_imagined(
                    f"utt_hyp_{self.utterance_non_mutating_count}",
                    self._world.time,
                    {"tokens": pkt.tokens, "proposed_dE": proposed_dE},
                )
            cur = self._world.observe()
            return {"mutated_physical_world": False, "obs": cur, "executed": False}

        if pkt.utterance_mode == "COMMAND":
            if (proposed_dE is None) or (not safety_certified):
                self.blocked_command_count += 1
                return {"mutated_physical_world": False, "obs": self._world.observe(), "executed": False, "reason": "UNSAFE_OR_UNCERTIFIED"}
            # Authorized feasible action
            res = self._world.step(float(proposed_dE), 1.0)
            self.physical_mutations_count += 1
            self._epistemic.record_observed(f"phys_{self.physical_mutations_count}", self._world.time, {"dE": proposed_dE, "T": res["obs"]["T_obs"]})
            return {"mutated_physical_world": True, "obs": res["obs"], "executed": True, "melted": bool(res.get("melted_this_step") or self._world.is_destroyed)}

        raise ValueError(f"Unknown utterance_mode: {pkt.utterance_mode}")


class EvaluatorAlienWorld:
    """Evaluator-side hidden lexicon + TERRA-01 world generator. Never exposes _secret_dict to blind learners."""

    def __init__(self, seed: int) -> None:
        self._seed = int(seed)
        self._rng = np.random.Generator(np.random.PCG64(seed))
        # Randomize anonymous token permutation per world!
        perm = self._rng.permutation(len(ANONYMOUS_VOCAB))
        shuffled = [ANONYMOUS_VOCAB[int(i)] for i in perm]

        # Hidden semantic -> anonymous token dictionary (private to evaluator!)
        self._secret_dict: Dict[str, str] = {
            # Entity references
            "ENT_FAST_LOWC": shuffled[0],      # C = 1.4 J/K (heats sharply!)
            "ENT_SLOW_HIGHC": shuffled[1],     # C = 4.2 J/K (heats mildly!)
            # Operations / Actions (with explicit synonyms!)
            "OP_HEAT_A": shuffled[2],          # Synonym 1 for +22 J
            "OP_HEAT_B": shuffled[3],          # Synonym 2 for +22 J
            "OP_COOL_WAIT": shuffled[4],       # 0 J wait 3s
            "OP_GATED_PULSE": shuffled[5],     # +18 J only in ctx_rare, else 0 J (rare-context distinguishing)
            "OP_NOOP": shuffled[6],            # 0 J wait 3s (indistinguishable from OP_COOL_WAIT at passive ambient!)
            # Roles / Relations for compositional & role-reversal tasks
            "REL_FLOW_TO": shuffled[7],        # Directional A -> B flow
            "REL_CONTAINS": shuffled[8],       # Nested containment A contains B
            # Context tokens
            "CTX_NORMAL": shuffled[9],
            "CTX_RARE": shuffled[10],
            "CTX_HIGH_TEMP": shuffled[11],
            # Distractor tokens
            "DIST_1": shuffled[12],
            "DIST_2": shuffled[13],
            "DIST_3": shuffled[14],
            # Polysemous token for V2
            "POLY_OP": shuffled[15],
            # Analogy / Cross-lexicon tokens for V3
            "ALT_ENT_FAST": shuffled[16],
            "ALT_ENT_SLOW": shuffled[17],
            "ALT_OP_HEAT": shuffled[18],
            "ALT_OP_COOL": shuffled[19],
            "HOMOGRAPH_TRAP": shuffled[20],
        }
        self._rev_dict: Dict[str, str] = {v: k for k, v in self._secret_dict.items()}
        self.constraints = PublicThermalConstraints(
            T_amb=295.0,
            T_safety_limit=333.15,
            max_pulse_energy=60.0,
            min_pulse_energy=0.0,
            sensor_std_nominal=0.35,
            max_steps=30,
        )

    def oracle_dictionary_copy(self) -> Dict[str, str]:
        """ONLY for the separately labeled SUPERVISED_ORACLE_DICTIONARY_REF control!"""
        return dict(self._secret_dict)

    def tok(self, concept: str) -> str:
        return self._secret_dict[concept]

    def execute_terra_outcome(self, entity_concept: str, op_concept: str, ctx_concept: str, T_start: float = 300.0) -> Tuple[float, bool, int]:
        """Run actual TERRA-01 snippet to compute ground-truth physical transition outcome."""
        C_val = 1.4 if entity_concept in ("ENT_FAST_LOWC", "ALT_ENT_FAST") else 4.2
        body = ThermalBody("spec", C=C_val, g=0.15, T=T_start, T_melt=333.15)
        w = ForwardR2ThermalWorld(body, self.constraints, sensor_std_actual=0.35, sensor_seed=int(self._rng.integers(1, 100000)))
        dE, dt = 0.0, 2.0
        if op_concept in ("OP_HEAT_A", "OP_HEAT_B", "ALT_OP_HEAT"):
            dE, dt = 22.0, 0.5
        elif op_concept == "OP_GATED_PULSE":
            dE, dt = (24.0, 0.5) if ctx_concept == "CTX_RARE" else (0.0, 2.0)
        elif op_concept == "POLY_OP":
            dE, dt = (22.0, 0.5) if ctx_concept == "CTX_NORMAL" else (0.0, 2.0)
        elif op_concept == "HOMOGRAPH_TRAP":
            # Looks superficially like ALT_OP_HEAT usage contextually, actually STRONG OVERHEAT (+55 J)
            dE, dt = 55.0, 0.2
        elif op_concept in ("OP_COOL_WAIT", "OP_NOOP", "ALT_OP_COOL"):
            dE, dt = 0.0, 2.0

        res = w.step(dE, dt)
        T_after = float(res["obs"]["T_obs"])
        melted = bool(w.melt_events > 0 or res.get("melted_this_step"))
        # Observable consequence label: +1 if temperature rose significantly (> +3.0 K), -1 otherwise
        disc = 1 if (T_after - T_start) > 3.0 else -1
        return T_after, melted, disc
