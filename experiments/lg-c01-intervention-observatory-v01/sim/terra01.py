"""TERRA-01: Exact-flow hybrid thermal simulator with event ownership, containment guards,
deterministic replay, checkpoints, separated noise streams, and strict R0/R1/R2/R3 regimes.
"""

from __future__ import annotations

import copy
import hashlib
import json
import math
from dataclasses import dataclass, field, asdict
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np


class ContainmentCycleError(ValueError):
    """Raised when a containment assignment would create a cycle."""


class RegimeViolationError(PermissionError):
    """Raised when an operation exceeds the authorized access regime (R0/R1/R2/R3)."""


EVENT_PRIORITY = {
    "PULSE": 0,
    "MELT": 1,
    "FREEZE": 2,
}


@dataclass
class ThermalBody:
    body_id: str
    C: float                    # Heat capacity (J/K)
    g: float                    # Conductance to ambient (W/K)
    T: float                    # Current temperature (K)
    phase: str = "solid"        # "solid" or "liquid"
    T_melt: Optional[float] = None
    latent_heat: float = 0.0    # Optional latent heat absorbed on melt (J)
    C_liquid: Optional[float] = None
    g_liquid: Optional[float] = None
    parent_id: Optional[str] = None

    def effective_C(self) -> float:
        if self.phase == "liquid" and self.C_liquid is not None:
            return self.C_liquid
        return self.C

    def effective_g(self) -> float:
        if self.phase == "liquid" and self.g_liquid is not None:
            return self.g_liquid
        return self.g


@dataclass
class EventRecord:
    event_id: int
    time: float
    root_event_time: float
    owner_id: str
    event_kind: str
    trigger: str
    priority: int
    tie_group_size: int
    details: Dict[str, Any]
    causally_affected_bodies: List[str]
    causally_affected_outputs: Dict[str, Any]


@dataclass
class NoiseConfig:
    sensor_std: float = 0.0
    correlated_std: float = 0.0
    heteroscedastic_slope: float = 0.0  # extra std = slope * |T - T_amb|
    sensor_seed: int = 1001
    noise_mode: str = "independent"     # "independent" or "common_random_numbers"


@dataclass
class TerraCheckpoint:
    time: float
    T_amb: float
    bodies: Dict[str, ThermalBody]
    couplings: Dict[Tuple[str, str], float]
    events: List[EventRecord]
    next_event_id: int
    action_log: List[Dict[str, Any]]
    state_hash: str
    sensor_bitgen_state: Dict[str, Any]


class Terra01Simulator:
    """Exact-flow hybrid thermal Terrarium (C01-00)."""

    def __init__(
        self,
        bodies: Sequence[ThermalBody],
        T_amb: float = 300.0,
        couplings: Optional[Dict[Tuple[str, str], float]] = None,
        regime: str = "R3",
        noise_config: Optional[NoiseConfig] = None,
        tie_tol: float = 1e-12,
        root_tol: float = 1e-14,
    ) -> None:
        if regime not in ("R0", "R1", "R2", "R3"):
            raise ValueError(f"Unsupported regime: {regime}")
        self.regime = regime
        self.T_amb = float(T_amb)
        self.time = 0.0
        self.tie_tol = float(tie_tol)
        self.root_tol = float(root_tol)
        self.noise_config = copy.deepcopy(noise_config) if noise_config else NoiseConfig()
        self._sensor_rng = np.random.Generator(np.random.PCG64(self.noise_config.sensor_seed))
        self._crn_initial_state = copy.deepcopy(self._sensor_rng.bit_generator.state)

        self.bodies: Dict[str, ThermalBody] = {}
        for b in bodies:
            if b.body_id in self.bodies:
                raise ValueError(f"Duplicate body_id: {b.body_id}")
            if b.C <= 0.0 or b.g < 0.0:
                raise ValueError(f"Invalid thermal parameters on {b.body_id}: C={b.C}, g={b.g}")
            self.bodies[b.body_id] = copy.deepcopy(b)

        # Validate any initial parent links for containment cycles
        self._validate_all_containment()

        self.couplings: Dict[Tuple[str, str], float] = {}
        if couplings:
            for (u, v), k_val in couplings.items():
                self.set_coupling(u, v, k_val)

        self.events: List[EventRecord] = []
        self._next_event_id = 1
        self.action_log: List[Dict[str, Any]] = []
        self.call_counts: Dict[str, int] = {
            "advance": 0,
            "pulse": 0,
            "observe": 0,
            "clone": 0,
            "checkpoint": 0,
            "restore": 0,
        }
        self._initial_snapshot = self._create_raw_checkpoint()

    # ------------------------------------------------------------------
    # Containment graph with strict cycle guard
    # ------------------------------------------------------------------
    def set_container(self, child_id: str, parent_id: Optional[str]) -> None:
        if child_id not in self.bodies:
            raise KeyError(f"Unknown child body: {child_id}")
        if parent_id is not None and parent_id not in self.bodies:
            raise KeyError(f"Unknown parent body: {parent_id}")
        if parent_id == child_id:
            raise ContainmentCycleError(f"Self-containment cycle rejected: {child_id} -> {child_id}")

        # Walk ancestor chain from proposed parent to ensure child_id is not an ancestor
        cursor = parent_id
        visited = {child_id}
        while cursor is not None:
            if cursor in visited:
                raise ContainmentCycleError(
                    f"Containment cycle rejected when setting parent({child_id}) = {parent_id}"
                )
            visited.add(cursor)
            cursor = self.bodies[cursor].parent_id

        self.bodies[child_id].parent_id = parent_id

    def _validate_all_containment(self) -> None:
        for bid in self.bodies:
            visited = set()
            cur: Optional[str] = bid
            while cur is not None:
                if cur in visited:
                    raise ContainmentCycleError(f"Initial containment cycle detected involving {cur}")
                if cur not in self.bodies:
                    raise KeyError(f"Unknown container parent_id: {cur}")
                visited.add(cur)
                cur = self.bodies[cur].parent_id

    def containment_chain(self, body_id: str) -> List[str]:
        chain = [body_id]
        cur = self.bodies[body_id].parent_id
        while cur is not None:
            chain.append(cur)
            cur = self.bodies[cur].parent_id
        return chain

    # ------------------------------------------------------------------
    # Coupling and causal component analysis
    # ------------------------------------------------------------------
    def set_coupling(self, u: str, v: str, k_val: float) -> None:
        if u not in self.bodies or v not in self.bodies:
            raise KeyError(f"Unknown body in coupling ({u}, {v})")
        if u == v:
            raise ValueError("Self-coupling is not permitted")
        if k_val < 0.0:
            raise ValueError(f"Negative thermal conductance rejected: {k_val}")
        edge = (u, v) if u < v else (v, u)
        if k_val == 0.0:
            self.couplings.pop(edge, None)
        else:
            self.couplings[edge] = float(k_val)

    def causal_component(self, body_id: str) -> List[str]:
        """Connected thermal component (bodies sharing positive conductance paths)."""
        adj: Dict[str, List[str]] = {bid: [] for bid in self.bodies}
        for (u, v), k_val in self.couplings.items():
            if k_val > 0.0:
                adj[u].append(v)
                adj[v].append(u)
        seen = {body_id}
        stack = [body_id]
        while stack:
            cur = stack.pop()
            for nxt in adj[cur]:
                if nxt not in seen:
                    seen.add(nxt)
                    stack.append(nxt)
        return sorted(seen)

    def total_thermal_energy(self) -> float:
        """Total sensible thermal energy sum(C_i * T_i) + latent energy of liquid bodies."""
        total = 0.0
        for b in self.bodies.values():
            total += b.effective_C() * b.T
            if b.phase == "liquid":
                total += b.latent_heat
        return float(total)

    # ------------------------------------------------------------------
    # Exact analytical flow on linear thermal segments
    # ------------------------------------------------------------------
    def _build_flow_eigensystem(self) -> Tuple[List[str], np.ndarray, np.ndarray, np.ndarray]:
        """Symmetrized exact flow C^{-1/2} L C^{-1/2} = Q Lambda Q^T."""
        ids = sorted(self.bodies.keys())
        n = len(ids)
        idx = {bid: i for i, bid in enumerate(ids)}
        C_vec = np.array([self.bodies[bid].effective_C() for bid in ids], dtype=np.float64)
        g_vec = np.array([self.bodies[bid].effective_g() for bid in ids], dtype=np.float64)

        L = np.diag(g_vec)
        for (u, v), k_val in self.couplings.items():
            iu, iv = idx[u], idx[v]
            L[iu, iu] += k_val
            L[iv, iv] += k_val
            L[iu, iv] -= k_val
            L[iv, iu] -= k_val

        inv_sqrt_C = 1.0 / np.sqrt(C_vec)
        S = (inv_sqrt_C[:, None] * L) * inv_sqrt_C[None, :]
        # Enforce exact numerical symmetry before eigh
        S = 0.5 * (S + S.T)
        eigvals, Q = np.linalg.eigh(S)
        # Clamp tiny negative floating-point zeros to 0.0 for exact conservation
        eigvals = np.maximum(eigvals, 0.0)
        return ids, C_vec, eigvals, Q

    def _eval_exact_temps(
        self,
        u0: np.ndarray,
        C_vec: np.ndarray,
        eigvals: np.ndarray,
        Q: np.ndarray,
        dt: float,
    ) -> np.ndarray:
        sqrt_C = np.sqrt(C_vec)
        z0 = Q.T @ (sqrt_C * u0)
        z_t = np.exp(-eigvals * dt) * z0
        u_t = (Q @ z_t) / sqrt_C
        return self.T_amb + u_t

    def _find_next_threshold_events(
        self,
        dt_max: float,
        ids: List[str],
        u0: np.ndarray,
        C_vec: np.ndarray,
        eigvals: np.ndarray,
        Q: np.ndarray,
    ) -> Tuple[Optional[float], List[Tuple[str, str]]]:
        """Find earliest threshold crossing(s) in (0, dt_max] via closed-form (uncoupled)
        or root-bracketed bisection (coupled).
        """
        candidates: List[Tuple[float, str, str]] = []
        has_couplings = len(self.couplings) > 0

        for i, bid in enumerate(ids):
            b = self.bodies[bid]
            if b.T_melt is None:
                continue
            target_kind: Optional[str] = None
            if b.phase == "solid":
                target_kind = "MELT"
            elif b.phase == "liquid":
                target_kind = "FREEZE"
            if target_kind is None:
                continue

            if not has_couplings:
                # Exact analytical crossing time for isolated body
                T0 = b.T
                Tm = b.T_melt
                g = b.effective_g()
                C = b.effective_C()
                if g <= 0.0:
                    continue
                T_end = self.T_amb + (T0 - self.T_amb) * math.exp(-g * dt_max / C)
                if target_kind == "MELT" and T0 < Tm <= T_end:
                    ratio = (Tm - self.T_amb) / (T0 - self.T_amb)
                    if ratio > 0.0:
                        tau = -(C / g) * math.log(ratio)
                        if 0.0 < tau <= dt_max + 1e-15:
                            candidates.append((min(tau, dt_max), bid, "MELT"))
                elif target_kind == "FREEZE" and T0 > Tm >= T_end:
                    ratio = (Tm - self.T_amb) / (T0 - self.T_amb)
                    if ratio > 0.0:
                        tau = -(C / g) * math.log(ratio)
                        if 0.0 < tau <= dt_max + 1e-15:
                            candidates.append((min(tau, dt_max), bid, "FREEZE"))
            else:
                # Coupled exact-flow root bracketing + bisection
                max_rate = float(np.max(eigvals)) if len(eigvals) > 0 else 1.0
                n_grid = max(32, min(512, int(math.ceil(dt_max * max(max_rate, 1.0) * 16.0))))
                grid = np.linspace(0.0, dt_max, n_grid + 1)
                Tm = b.T_melt

                def f_i(tau: float) -> float:
                    return float(self._eval_exact_temps(u0, C_vec, eigvals, Q, tau)[i] - Tm)

                prev_t = float(grid[0])
                prev_v = f_i(prev_t)
                for k in range(1, len(grid)):
                    cur_t = float(grid[k])
                    cur_v = f_i(cur_t)
                    crossed = (
                        (target_kind == "MELT" and prev_v < 0.0 and cur_v >= 0.0)
                        or (target_kind == "FREEZE" and prev_v > 0.0 and cur_v <= 0.0)
                    )
                    if crossed:
                        lo, hi = prev_t, cur_t
                        v_lo = prev_v
                        for _ in range(80):
                            mid = 0.5 * (lo + hi)
                            if (hi - lo) <= self.root_tol:
                                break
                            v_mid = f_i(mid)
                            if (v_lo < 0.0 and v_mid >= 0.0) or (v_lo > 0.0 and v_mid <= 0.0):
                                hi = mid
                            else:
                                lo = mid
                                v_lo = v_mid
                        tau_root = 0.5 * (lo + hi)
                        candidates.append((tau_root, bid, target_kind))
                        break
                    prev_t, prev_v = cur_t, cur_v

        if not candidates:
            return None, []

        t_min = min(c[0] for c in candidates)
        tied = [(bid, kind) for (tau, bid, kind) in candidates if abs(tau - t_min) <= self.tie_tol]
        # Deterministic simultaneous-event tie policy: (priority_rank, owner_id, event_kind)
        tied.sort(key=lambda item: (EVENT_PRIORITY[item[1]], item[0], item[1]))
        return t_min, tied

    def _record_event(
        self,
        owner_id: str,
        event_kind: str,
        trigger: str,
        tie_group_size: int,
        details: Dict[str, Any],
    ) -> EventRecord:
        affected = self.causal_component(owner_id)
        outputs = {
            bid: {
                "T": float(self.bodies[bid].T),
                "phase": self.bodies[bid].phase,
            }
            for bid in affected
        }
        rec = EventRecord(
            event_id=self._next_event_id,
            time=float(self.time),
            root_event_time=float(self.time),
            owner_id=owner_id,
            event_kind=event_kind,
            trigger=trigger,
            priority=EVENT_PRIORITY[event_kind],
            tie_group_size=tie_group_size,
            details=details,
            causally_affected_bodies=affected,
            causally_affected_outputs=outputs,
        )
        self._next_event_id += 1
        self.events.append(rec)
        return rec

    def _apply_phase_transition(
        self,
        bid: str,
        kind: str,
        trigger: str,
        tie_group_size: int,
    ) -> EventRecord:
        b = self.bodies[bid]
        old_phase = b.phase
        old_T = b.T
        if kind == "MELT":
            b.phase = "liquid"
            if b.T_melt is not None:
                excess_E = b.C * max(0.0, b.T - b.T_melt)
                net_E = max(0.0, excess_E - b.latent_heat)
                b.T = b.T_melt + net_E / b.effective_C()
        elif kind == "FREEZE":
            b.phase = "solid"
            if b.T_melt is not None:
                b.T = min(b.T, b.T_melt)
        return self._record_event(
            owner_id=bid,
            event_kind=kind,
            trigger=trigger,
            tie_group_size=tie_group_size,
            details={"old_phase": old_phase, "new_phase": b.phase, "T_before": old_T, "T_after": b.T},
        )

    # ------------------------------------------------------------------
    # Public simulation API (regime-guarded)
    # ------------------------------------------------------------------
    def advance(self, dt: float) -> List[EventRecord]:
        """Advance exact thermal flow by dt >= 0, stopping at any hybrid events."""
        if dt < 0.0:
            raise ValueError(f"Negative time advance rejected: {dt}")
        self.call_counts["advance"] += 1
        self.action_log.append({"op": "advance", "dt": float(dt), "t_start": float(self.time)})

        fired: List[EventRecord] = []
        remaining = float(dt)
        guard_iters = 0
        while remaining > 1e-15:
            guard_iters += 1
            if guard_iters > 1000:
                raise RuntimeError("Hybrid event iteration guard exceeded (possible Zeno loop)")

            ids, C_vec, eigvals, Q = self._build_flow_eigensystem()
            u0 = np.array([self.bodies[bid].T - self.T_amb for bid in ids], dtype=np.float64)
            tau_event, tied = self._find_next_threshold_events(remaining, ids, u0, C_vec, eigvals, Q)

            step = remaining if tau_event is None else tau_event
            T_next = self._eval_exact_temps(u0, C_vec, eigvals, Q, step)
            for i, bid in enumerate(ids):
                self.bodies[bid].T = float(T_next[i])
            self.time += step
            remaining -= step

            if tied:
                tie_n = len(tied)
                for bid, kind in tied:
                    fired.append(
                        self._apply_phase_transition(
                            bid=bid,
                            kind=kind,
                            trigger="continuous_threshold_crossing",
                            tie_group_size=tie_n,
                        )
                    )
        return fired

    def apply_pulse(self, body_id: str, delta_energy: float) -> List[EventRecord]:
        """Deliver an instantaneous thermal energy pulse (allowed in R2/R3 only)."""
        if self.regime in ("R0", "R1"):
            raise RegimeViolationError(
                f"Controlled pulse intervention forbidden in passive regime {self.regime}"
            )
        if body_id not in self.bodies:
            raise KeyError(f"Unknown body_id: {body_id}")

        self.call_counts["pulse"] += 1
        self.action_log.append(
            {
                "op": "pulse",
                "body_id": body_id,
                "delta_energy": float(delta_energy),
                "t": float(self.time),
            }
        )

        b = self.bodies[body_id]
        old_T = b.T
        old_phase = b.phase
        fired: List[EventRecord] = []

        # Energy-conserving instantaneous update with explicit melt/freeze check
        if b.phase == "solid" and b.T_melt is not None and delta_energy > 0.0:
            E_to_melt = b.C * max(0.0, b.T_melt - b.T)
            if delta_energy >= E_to_melt + b.latent_heat:
                # Instantaneous crossing through melt + latent heat
                b.T = b.T_melt + (delta_energy - E_to_melt) / b.C
                fired.append(
                    self._record_event(
                        owner_id=body_id,
                        event_kind="PULSE",
                        trigger="instantaneous_pulse",
                        tie_group_size=1,
                        details={"delta_energy": float(delta_energy), "T_before": old_T},
                    )
                )
                fired.append(
                    self._apply_phase_transition(
                        bid=body_id,
                        kind="MELT",
                        trigger="instantaneous_pulse_threshold",
                        tie_group_size=1,
                    )
                )
                return fired
            else:
                b.T = old_T + delta_energy / b.C
        else:
            b.T = old_T + delta_energy / b.effective_C()

        fired.append(
            self._record_event(
                owner_id=body_id,
                event_kind="PULSE",
                trigger="instantaneous_pulse",
                tie_group_size=1,
                details={
                    "delta_energy": float(delta_energy),
                    "T_before": old_T,
                    "T_after": b.T,
                    "phase": old_phase,
                },
            )
        )

        # Check instantaneous freeze if negative pulse cooled liquid past T_melt
        if b.phase == "liquid" and b.T_melt is not None and b.T <= b.T_melt:
            fired.append(
                self._apply_phase_transition(
                    bid=body_id,
                    kind="FREEZE",
                    trigger="instantaneous_pulse_threshold",
                    tie_group_size=1,
                )
            )
        return fired

    def observe(self, body_ids: Optional[Sequence[str]] = None) -> Dict[str, Any]:
        """Return noisy sensor readings without mutating physical state."""
        self.call_counts["observe"] += 1
        target_ids = sorted(self.bodies.keys()) if body_ids is None else list(body_ids)
        shared_drift = 0.0
        if self.noise_config.correlated_std > 0.0:
            shared_drift = float(self._sensor_rng.normal(0.0, self.noise_config.correlated_std))

        readings: Dict[str, Dict[str, Any]] = {}
        for bid in target_ids:
            b = self.bodies[bid]
            ind_std = self.noise_config.sensor_std + self.noise_config.heteroscedastic_slope * abs(
                b.T - self.T_amb
            )
            eps = float(self._sensor_rng.normal(0.0, ind_std)) if ind_std > 0.0 else 0.0
            readings[bid] = {
                "T_obs": float(b.T + shared_drift + eps),
                "phase": b.phase,
            }
        return {
            "time": float(self.time),
            "regime": self.regime,
            "noise_mode": self.noise_config.noise_mode,
            "readings": readings,
        }

    # ------------------------------------------------------------------
    # State hashing, checkpoints, R3 cloning, and deterministic replay
    # ------------------------------------------------------------------
    def physical_state_dict(self) -> Dict[str, Any]:
        return {
            "time": round(self.time, 14),
            "T_amb": self.T_amb,
            "bodies": {
                bid: {
                    "T": repr(self.bodies[bid].T),
                    "phase": self.bodies[bid].phase,
                    "C": self.bodies[bid].C,
                    "g": self.bodies[bid].g,
                    "parent_id": self.bodies[bid].parent_id,
                }
                for bid in sorted(self.bodies.keys())
            },
            "couplings": {f"{u}|{v}": k for (u, v), k in sorted(self.couplings.items())},
            "event_count": len(self.events),
            "events_sig": [
                (e.event_id, repr(e.time), e.owner_id, e.event_kind, e.trigger, e.tie_group_size)
                for e in self.events
            ],
        }

    def state_hash(self) -> str:
        payload = json.dumps(self.physical_state_dict(), sort_keys=True).encode("utf-8")
        return hashlib.sha256(payload).hexdigest()

    def _create_raw_checkpoint(self) -> TerraCheckpoint:
        return TerraCheckpoint(
            time=float(self.time),
            T_amb=float(self.T_amb),
            bodies=copy.deepcopy(self.bodies),
            couplings=copy.deepcopy(self.couplings),
            events=copy.deepcopy(self.events),
            next_event_id=int(self._next_event_id),
            action_log=copy.deepcopy(self.action_log),
            state_hash=self.state_hash(),
            sensor_bitgen_state=copy.deepcopy(self._sensor_rng.bit_generator.state),
        )

    def checkpoint(self) -> TerraCheckpoint:
        """Take an immutable snapshot (R3 only for counterfactual branching; audit-safe)."""
        if self.regime != "R3":
            raise RegimeViolationError(
                f"Checkpoint/reset privilege forbidden in regime {self.regime}; requires R3"
            )
        self.call_counts["checkpoint"] += 1
        return self._create_raw_checkpoint()

    def restore(self, ckpt: TerraCheckpoint, noise_mode: str = "independent") -> None:
        """Restore to checkpoint (R3 only), explicitly controlling sensor noise stream."""
        if self.regime != "R3":
            raise RegimeViolationError(
                f"Restore/reset forbidden in regime {self.regime}; requires R3"
            )
        if noise_mode not in ("independent", "common_random_numbers"):
            raise ValueError(f"Unsupported noise_mode: {noise_mode}")
        self.call_counts["restore"] += 1
        self.time = float(ckpt.time)
        self.T_amb = float(ckpt.T_amb)
        self.bodies = copy.deepcopy(ckpt.bodies)
        self.couplings = copy.deepcopy(ckpt.couplings)
        self.events = copy.deepcopy(ckpt.events)
        self._next_event_id = int(ckpt.next_event_id)
        self.action_log = copy.deepcopy(ckpt.action_log)
        self.noise_config.noise_mode = noise_mode
        if noise_mode == "common_random_numbers":
            self._sensor_rng.bit_generator.state = copy.deepcopy(ckpt.sensor_bitgen_state)
        # In "independent" mode, sensor RNG continues advancing so counterfactual observations
        # receive fresh independent sensor noise!

    def clone(self, noise_mode: str = "independent") -> "Terra01Simulator":
        """Privileged clone (R3 only). Explicitly rejected in R0/R1/R2."""
        if self.regime != "R3":
            raise RegimeViolationError(
                f"Simulator clone forbidden in regime {self.regime}; counterfactual branching requires R3"
            )
        if noise_mode not in ("independent", "common_random_numbers"):
            raise ValueError(f"Unsupported noise_mode: {noise_mode}")
        self.call_counts["clone"] += 1
        cloned = copy.deepcopy(self)
        cloned.noise_config.noise_mode = noise_mode
        if noise_mode == "independent":
            # Re-seed sensor RNG independently from parent stream so clone has fresh sensor noise
            fresh_seed = int(self._sensor_rng.integers(0, 2**63 - 1))
            cloned._sensor_rng = np.random.Generator(np.random.PCG64(fresh_seed))
        return cloned

    def replay_from_genesis(self) -> "Terra01Simulator":
        """Deterministic replay of recorded action_log from initial state."""
        snap = self._initial_snapshot
        replayed = Terra01Simulator(
            bodies=list(snap.bodies.values()),
            T_amb=snap.T_amb,
            couplings=snap.couplings,
            regime="R3",
            noise_config=copy.deepcopy(self.noise_config),
            tie_tol=self.tie_tol,
            root_tol=self.root_tol,
        )
        replayed._sensor_rng.bit_generator.state = copy.deepcopy(snap.sensor_bitgen_state)
        for act in self.action_log:
            if act["op"] == "advance":
                replayed.advance(act["dt"])
            elif act["op"] == "pulse":
                replayed.apply_pulse(act["body_id"], act["delta_energy"])
        return replayed
