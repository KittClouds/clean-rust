"""C03-00 Shared Scientific Instrument Interface for VESPER-01 and CHLADNI-02.

Provides identical chronological R2 observations, permitted actions, and public constraints
to both substrates while isolating hidden truth inside evaluator-only methods.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np


@dataclass
class SubstrateMetrics:
    """Unified shared reporting schema for both VESPER-01 and CHLADNI-02."""

    substrate_name: str
    arena_name: str
    prediction_acc_or_mae: float
    conditional_fidelity: float
    binding_identity_acc: float
    revision_correctness: float
    uncertainty_calibration: float
    abstention_rate: float
    parameter_state_bytes: int
    peak_temp_alloc_bytes: int
    compute_cpu_ms: float
    acquisition_calls: int
    planning_horizon: int
    irreversible_events: int
    status: str  # RESOLVED, PARTIAL, UNRESOLVED_AMBIGUOUS, UNSTABLE_BLOWUP, FAILED


class SharedDuelEnvironment:
    """Strict R2 chronological interface hiding evaluator truth from both substrates."""

    def __init__(self, arena_kind: str, seed: int, config: Dict[str, Any]) -> None:
        self.arena_kind = arena_kind
        self._seed = seed
        self._config = dict(config)
        self.regime = "R2"
        self.acquisition_calls = 0
        self.irreversible_events = 0
        self.step_idx = 0

    def public_spec(self) -> Dict[str, Any]:
        """Publicly observable interface description (never exposes hidden truth/laws)."""
        return {
            "arena_kind": self.arena_kind,
            "regime": self.regime,
            "obs_dim": self._config.get("obs_dim", 1),
            "action_space": self._config.get("action_space", []),
            "public_constraints": self._config.get("public_constraints", {}),
        }
