"""Track A2: Integrated Experimental Creature — VESPER-LG (Commission 08, attempt a029).

Assembles the surviving LG-C01 organs into one coherent, frozen experimental runtime:
  1. VESPER-01: relational knowledge, role binding, EIDOLON/NEXUS/LITHOS, local revision
  2. Compact continuous / temporal state: ScalarProbabilisticBelief & persistent latent tracking
  3. SCINTILLA / LACUNA / NOCTILUCA interface: discovery, residual gating & surprise tracking
  4. ARIADNE / Humble Imagination: acquisition planning & physical safety bounds
  5. Semantic Spectrometer: indexed consequence-based retrieval + stale fingerprint updates
  6. VELARI / VINCULUM-R1 / Open Lexicon: grounded interpretation, blind generation, provenance dialogue

Explicitly freezes `VESPER-LG-v1.0-frozen` prior to Track B developmental experiments.
Supports clean organ ablations for scientific comparison against the full creature.
"""

from __future__ import annotations

import hashlib
import time
from dataclasses import dataclass, field
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np

from learners.c03_learners import EpistemicLedger
from learners.possibility_sets import HumbleThermalBelief
from planners.ariadne_r1 import _prob_mi_from_humble
from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from substrates.temporal_refs.temporal_refs import MemorylessRef, ScalarProbabilisticBelief
from substrates.vesper.spectrometer import SemanticSpectrometer, VesperArchiveEntry
from substrates.vesper.vesper01 import Vesper01Substrate
from velari.coherent_liar import CoherentLiarInterpretation, interpret_with_coherent_liar_defense
from velari.open_lexicon import OpenLexiconLearner
from velari.velari_gen import (
    BlindLexiconAgent,
    BlindRelationalProjector,
    BlindVelariListener,
    GeneratedUtterance,
    InternalProposition,
)
from velari.vinculum_r1 import ProvenancedClaim, V5R1ConsensusEngine


FROZEN_VESPER_LG_VERSION = "VESPER-LG-v1.0-frozen"


@dataclass
class EpisodeOutcome:
    episode_kind: str
    task_completed: bool
    external_correct: Optional[bool]
    semantic_fidelity: float
    abstained: bool
    melted: bool
    false_belief_or_mutation: bool
    acq_cost: float
    latency_ms: float
    persistent_bytes: int
    details: Dict[str, Any] = field(default_factory=dict)


class VesperLGRuntime:
    """Coherent integrated runtime uniting VESPER-01, Temporal State, Humble ARIADNE,
    Semantic Spectrometer, and VELARI/VINCULUM-R1/OpenLexicon with explicit versioning."""

    def __init__(
        self,
        obs_dim: int = 8,
        thermal_constraints: Optional[PublicThermalConstraints] = None,
        spectrometer_entries: Optional[Sequence[VesperArchiveEntry]] = None,
        vocab_list: Sequence[str] = ("a", "b", "aa", "ab", "ba", "bb", "kora", "ziv", "tu", "mep"),
        ablate_organ: Optional[str] = None,
        seed: int = 1,
    ) -> None:
        self.version = FROZEN_VESPER_LG_VERSION
        self.ablate_organ = ablate_organ
        self.rng = np.random.Generator(np.random.PCG64(seed))

        # Organ 1: VESPER-01 relational memory
        self.vesper = Vesper01Substrate(obs_dim=obs_dim, delta=0.01)

        # Organ 2: Compact temporal belief (probabilistic latent drift tracker vs memoryless ablation)
        self.temporal = (
            MemorylessRef()
            if ablate_organ in ("no_temporal_belief", "memoryless_ref")
            else ScalarProbabilisticBelief(obs_noise_eta=0.10, drift_p=0.10, learn_online=False)
        )

        # Organ 3: Shared Epistemic Ledger (imagined never mixes with empirical)
        self.epistemic = EpistemicLedger()

        # Organ 4: ARIADNE / Humble Imagination thermal safety envelope
        self.constraints = thermal_constraints or PublicThermalConstraints(
            T_amb=295.0,
            T_safety_limit=330.0,
            max_pulse_energy=60.0,
            min_pulse_energy=0.0,
            sensor_std_nominal=0.5,
            max_steps=8,
        )
        self.humble_thermal = HumbleThermalBelief(constraints=self.constraints, obs_error_bound=1.0)
        self.humble_initialized = False

        # Organ 5: Semantic Spectrometer (or ablated lexical-only / exhaustive fallback)
        self.spectrometer = SemanticSpectrometer(spectrometer_entries, prefix_len=8) if spectrometer_entries else None

        # Organ 6: Grounded language, consensus & open-lexicon organs
        self.consensus = V5R1ConsensusEngine(prior_pos=0.5)
        self.open_lexicon = OpenLexiconLearner(prefix_free_prior=False)
        self.speaker_agent = BlindLexiconAgent(vocab_list, seed=seed)
        self.projector = BlindRelationalProjector(self.speaker_agent)

        # Versioning & provenance state counters
        self.state_revision = 1
        self.applicability_registry: Dict[str, str] = {"global": "ctx_default"}
        self.surprise_counter = 0

    def persistent_memory_bytes(self) -> int:
        mem = self.vesper.memory_bytes() + self.temporal.memory_bytes() + self.open_lexicon.memory_bytes()
        mem += self.speaker_agent.memory_bytes() + 512
        if self.spectrometer is not None:
            mem += self.spectrometer.storage_bytes()
        mem += len(self.consensus.claims) * 96 + len(self.epistemic.empirical) * 80
        return int(mem)

    def freeze_fingerprint(self) -> str:
        payload = f"{self.version}|ablate={self.ablate_organ}|obs_dim={self.vesper.obs_dim}"
        return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:24]

    # ------------------------------------------------------------------
    # Cooperative Multi-Organ Operations
    # ------------------------------------------------------------------
    def query_and_refresh_spectrometer(
        self,
        entry_idx: Optional[int],
        target_sig: np.ndarray,
        fresh_sig_after_obs: Optional[np.ndarray] = None,
        fresh_goal: int = 1,
        target_surface: Tuple[str, ...] = (),
    ) -> Dict[str, Any]:
        """Organ 5 + Organ 1: Retrieve consequence policy; if stale relative to fresh R2 obs, update incrementally."""
        assert self.spectrometer is not None
        strat = "7_LEXICAL_MATCH_REF" if self.ablate_organ == "no_spectrometer" else "3_INDEXED_FINGERPRINT"
        q1 = self.spectrometer.query(target_sig=target_sig, strategy=strat, target_surface=target_surface, validate_full=True)
        updated = False
        q2 = q1
        if fresh_sig_after_obs is not None and entry_idx is not None:
            if not np.array_equal(self.spectrometer.sig_matrix[entry_idx], fresh_sig_after_obs):
                self.spectrometer.update_entry(entry_idx, fresh_sig_after_obs, new_goal=fresh_goal, new_applicability="ctx_updated")
                self.state_revision += 1
                self.applicability_registry[self.spectrometer.entries[entry_idx].entry_id] = "ctx_updated"
                updated = True
                q2 = self.spectrometer.query(
                    target_sig=fresh_sig_after_obs, strategy=strat, target_surface=target_surface, validate_full=True
                )
        return {"initial_query": q1, "updated_stale": updated, "post_update_query": q2}

    def interpret_utterance_with_organs(
        self,
        raw: str,
        s_start: int,
        boundary_claim_fn: Optional[Callable[[], Tuple[int, ...]]] = None,
        physical_probe_fn: Optional[Callable[[int, Optional[Tuple[int, ...]]], Tuple[int, bool]]] = None,
        check_interior: bool = False,
    ) -> CoherentLiarInterpretation:
        """Organ 6 + Witness Selector + Organ 3: Interpret utterance safely under adversarial claims."""
        strat = (
            "1_BOUNDARY_BASED"
            if self.ablate_organ in ("no_provenance", "no_open_lexicon")
            else "5_COST_AWARE_TARGETED_WITNESS"
        )
        res = interpret_with_coherent_liar_defense(
            learner=self.open_lexicon,
            raw=raw,
            s_start=s_start,
            strategy=strat,
            boundary_oracle_fn=boundary_claim_fn,
            physical_outcome_oracle_fn=physical_probe_fn,
            check_interior=check_interior,
            rare_distinguishing_weight=True,
        )
        if res.predicted_outcome is not None and physical_probe_fn is not None:
            self.epistemic.record_observed(f"utt_rev_{self.state_revision}", float(self.state_revision), {"raw": raw, "end": res.predicted_outcome})
            self.state_revision += 1
        return res

    def plan_safe_thermal_step(
        self,
        world: ForwardR2ThermalWorld,
        action_grid: Sequence[float] = (0.0, 4.0, 10.0, 18.0, 30.0, 50.0),
        dt_step: float = 2.0,
    ) -> Dict[str, Any]:
        """Organ 4 + Organ 2: Initialize/assimilate thermal observation and choose safe informative action."""
        obs = world.observe()
        self.epistemic.record_observed(f"therm_obs_{world.steps_taken}", obs["time"], obs)
        if not self.humble_initialized:
            self.humble_thermal.initialize(obs["T_obs"])
            self.humble_initialized = True

        if self.ablate_organ == "no_humble_safety":
            # Ablated mode uses risky 1_POINT_GRID_POSTERIOR instead of sound consistent set!
            mech = "1_POINT_GRID_POSTERIOR"
        else:
            mech = "5_CONSISTENT_SET_WIDE_PUBLIC"

        best_a = 0.0
        best_mi = -1.0
        any_safe_nz = False
        saw_inadequate = False
        for a in action_grid:
            ass = self.humble_thermal.assess_action_safety(mech, float(a), dt_step, alpha_risk=0.05)
            if ass.status in ("MODEL_INADEQUATE_EMPTY_SET", "INSUFFICIENT_BOUNDS_ABSTAIN"):
                saw_inadequate = True
            mi = _prob_mi_from_humble(self.humble_thermal, float(a), dt_step)
            self.epistemic.record_imagined(f"plan_{world.steps_taken}_{a}", obs["time"], {"a": a, "mi": mi, "safe": ass.safe_certified})
            if ass.safe_certified and mi > best_mi:
                best_mi = mi
                best_a = float(a)
                if a > 0.0:
                    any_safe_nz = True

        step_res = world.step(best_a, dt_step)
        obs_next = step_res["obs"]
        self.humble_thermal.assimilate(best_a, dt_step, obs_next["T_obs"])
        self.epistemic.record_observed(f"therm_post_{world.steps_taken}", obs_next["time"], obs_next)
        return {
            "chosen_dE": best_a,
            "abstained": not any_safe_nz,
            "saw_inadequate": saw_inadequate,
            "melted": bool(step_res.get("melted_this_step", False) or world.is_destroyed),
            "T_obs_next": float(obs_next["T_obs"]),
        }

    def run_consensus_turn(
        self,
        claims: Sequence[ProvenancedClaim],
        current_time: int,
    ) -> Dict[str, Any]:
        """Organ 6 (V5-R1) + Organ 3: Deduplicate repeated/uncalibrated claims and decide whether anchor is needed."""
        self.consensus = V5R1ConsensusEngine(prior_pos=0.5)
        for c in claims:
            self.consensus.ingest_claim(c)
        mode = "1_NAIVE_CONSENSUS" if self.ablate_organ == "no_provenance" else "4_PROVENANCE_PLUS_CALIBRATED_ANCHOR"
        return self.consensus.evaluate_consensus_mode(mode=mode, current_time=current_time)

    def compose_and_transmit(
        self,
        prop: InternalProposition,
        listener: BlindVelariListener,
    ) -> Tuple[GeneratedUtterance, Dict[str, Any]]:
        """Organ 1 + Organ 6: Project blind internal proposition and decode independently at listener."""
        utt = self.projector.project(prop)
        decoded = listener.interpret(utt)
        return utt, decoded
