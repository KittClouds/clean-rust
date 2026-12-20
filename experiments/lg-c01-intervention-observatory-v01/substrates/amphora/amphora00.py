"""Restricted AMPHORA-00 and Vesper+Compact comparator for Commission 05 Track B.

Architectural firewall (strictly enforced):
- CHLADNI-02 contributes ONLY provisional temporal-evidence proposals into VESPER's EIDOLON buffer.
- Every proposal carries provenance, temporal_generation, applicability_context,
  predictive_horizon, calibrated_uncertainty / unresolved_status, and invalidation dependencies.
- CHLADNI cannot directly mutate LITHOS, bypass NEXUS validation, certify physical safety,
  or inject non-observed records into EpistemicLedger.
- Physical safety remains governed exclusively by independent HumbleThermalBelief.
"""

from __future__ import annotations

import time
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from learners.c03_learners import EpistemicLedger
from learners.possibility_sets import HumbleThermalBelief, SafetyAssessment
from sim.forward_world import PublicThermalConstraints
from substrates.chladni.chladni02 import Chladni02Medium
from substrates.temporal_refs.temporal_refs import (
    CompactPosVelDynamicalModel,
    ScalarProbabilisticBelief,
)
from substrates.vesper.vesper01 import LithosRecord, NexusHypothesis, Vesper01Substrate


class AmphoraAuthorityError(PermissionError):
    """Raised if wave component attempts unauthorized LITHOS mutation or safety certification."""


@dataclass(frozen=True)
class AmphoraTemporalProposal:
    proposal_id: str
    provenance: str               # Always 'chladni_wave_proposal' or 'compact_temporal_proposal' (never 'observed')
    temporal_generation: int
    applicability_context: str
    predictive_horizon: int
    predicted_sign: Optional[int]
    calibrated_prob_pos: float
    uncertainty_radius: float
    unresolved: bool
    dependencies: Tuple[str, ...]


class Amphora00Restricted:
    """Restricted AMPHORA-00: VESPER-01 core + HumbleThermalBelief + CHLADNI wave EIDOLON proposer."""

    def __init__(self, obs_dim: int = 8, delta: float = 0.01, thermal_constraints: Optional[PublicThermalConstraints] = None) -> None:
        self.vesper = Vesper01Substrate(obs_dim=obs_dim, delta=delta)
        self.wave = Chladni02Medium(grid_n=28, dx=1.0, c=1.0, gamma=0.08, m0_sq=0.05, beta=0.0, boundary="absorbing_sponge")
        self.epistemic = EpistemicLedger()
        self.safety_belief = (
            HumbleThermalBelief(constraints=thermal_constraints, obs_error_bound=1.2)
            if thermal_constraints is not None
            else None
        )
        self.temporal_proposals: List[AmphoraTemporalProposal] = []
        self.generation: int = 0
        self.blocked_mutations: int = 0

    def memory_bytes(self) -> int:
        return self.vesper.memory_bytes() + self.wave.memory_bytes() + len(self.temporal_proposals) * 160

    def attempt_direct_wave_lithos_write(self) -> None:
        """Negative-control guard: prove wave proposer cannot mutate LITHOS directly."""
        self.blocked_mutations += 1
        raise AmphoraAuthorityError("CHLADNI temporal proposer is forbidden from mutating LITHOS directly.")

    def attempt_wave_safety_certify(self) -> None:
        """Negative-control guard: prove wave proposer cannot certify physical actions."""
        self.blocked_mutations += 1
        raise AmphoraAuthorityError("CHLADNI temporal proposer cannot certify TERRA-01 physical safety.")

    def ingest_empirical(
        self,
        x_vec: Sequence[int],
        y_val: float,
        context_tag: str = "default",
        rel_triples: Sequence[Tuple[str, str, str]] = (),
        temporal_pulse_val: Optional[float] = None,
    ) -> int:
        self.generation += 1
        rec = self.epistemic.record_observed(f"obs_{self.generation}", float(self.generation), {"ctx": context_tag, "y": float(y_val)})
        obs_id = self.vesper.ingest_observation(x_vec, y_val, context_tag=context_tag, rel_triples=rel_triples)
        if temporal_pulse_val is not None:
            # Inject damped wave trace on EIDOLON temporal medium
            self.wave.reset_fields()
            F = np.zeros((28, 28), dtype=np.complex128)
            F[10, 14] = 2.0 * float(temporal_pulse_val)
            self.wave.evolve(10, 0.2, forcing_fn=lambda _t, s: F if s < 4 else None)
        return obs_id

    def step_wave_horizon(self, silent_steps: int, context_tag: str, deps: Tuple[str, ...]) -> AmphoraTemporalProposal:
        """Evolve CHLADNI wave trace for silent_steps and submit provisional EIDOLON proposal ONLY."""
        self.wave.evolve(max(4, silent_steps * 4), 0.2, forcing_fn=None)
        val = float(np.real(self.wave.psi[16, 14]))
        prob_pos = float(1.0 / (1.0 + np.exp(-np.clip(8.0 * val, -8.0, 8.0))))
        radius = float(0.5 - abs(prob_pos - 0.5))
        unresolved = abs(prob_pos - 0.5) < 0.05
        prop = AmphoraTemporalProposal(
            proposal_id=f"amp_prop_{len(self.temporal_proposals)+1}",
            provenance="chladni_wave_proposal",
            temporal_generation=self.generation,
            applicability_context=context_tag,
            predictive_horizon=silent_steps,
            predicted_sign=None if unresolved else (1 if prob_pos >= 0.5 else -1),
            calibrated_prob_pos=prob_pos,
            uncertainty_radius=radius,
            unresolved=unresolved,
            dependencies=deps,
        )
        self.temporal_proposals.append(prop)
        # Verify proposal CANNOT enter empirical ledger
        self.epistemic.record_imagined(prop.proposal_id, float(self.generation), {"prob_pos": prob_pos, "horizon": silent_steps})
        return prop

    def invalidate_context(self, bad_context: str) -> int:
        """Retract all provisional temporal proposals tied to an invalidated context."""
        before = len(self.temporal_proposals)
        self.temporal_proposals = [p for p in self.temporal_proposals if p.applicability_context != bad_context]
        return before - len(self.temporal_proposals)


class VesperPlusCompact:
    """Strongest non-wave compact comparator: VESPER-01 + CompactPosVel + ScalarBelief + HumbleThermalBelief."""

    def __init__(self, obs_dim: int = 8, delta: float = 0.01, thermal_constraints: Optional[PublicThermalConstraints] = None) -> None:
        self.vesper = Vesper01Substrate(obs_dim=obs_dim, delta=delta)
        self.compact_pv = CompactPosVelDynamicalModel(omega0=0.55, gamma=0.06, dt=0.25)
        self.scalar_belief = ScalarProbabilisticBelief(obs_noise_eta=0.10, drift_p=0.10, learn_online=False)
        self.epistemic = EpistemicLedger()
        self.safety_belief = (
            HumbleThermalBelief(constraints=thermal_constraints, obs_error_bound=1.2)
            if thermal_constraints is not None
            else None
        )
        self.proposals: List[AmphoraTemporalProposal] = []
        self.generation = 0

    def memory_bytes(self) -> int:
        return self.vesper.memory_bytes() + self.compact_pv.memory_bytes() + self.scalar_belief.memory_bytes() + len(self.proposals) * 96

    def ingest_temporal_reveal(self, sign_val: int, eta: float = 0.10, context_tag: str = "reveal") -> None:
        self.generation += 1
        self.scalar_belief.reset_episode()
        self.scalar_belief.observe_reveal(sign_val, obs_noise_eta=eta)
        self.compact_pv.reset_episode()
        self.compact_pv.inject_signal(float(sign_val), 0.0)
        self.epistemic.record_observed(f"vc_obs_{self.generation}", float(self.generation), {"sign": sign_val, "ctx": context_tag})

    def step_horizon(self, silent_steps: int, drift_p: float, context_tag: str) -> AmphoraTemporalProposal:
        self.scalar_belief.step_silent(silent_steps, step_drift_p=drift_p)
        self.compact_pv.evolve(max(2, silent_steps))
        pred = self.scalar_belief.predict(abstain_margin=0.05)
        prop = AmphoraTemporalProposal(
            proposal_id=f"vc_prop_{len(self.proposals)+1}",
            provenance="compact_temporal_proposal",
            temporal_generation=self.generation,
            applicability_context=context_tag,
            predictive_horizon=silent_steps,
            predicted_sign=pred.pred_label,
            calibrated_prob_pos=pred.prob_pos,
            uncertainty_radius=pred.uncertainty_radius,
            unresolved=pred.abstained,
            dependencies=(context_tag,),
        )
        self.proposals.append(prop)
        return prop
