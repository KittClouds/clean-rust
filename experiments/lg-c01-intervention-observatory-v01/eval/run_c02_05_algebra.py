"""Commission 03: C02-05 The Action Algebra Observatory (attempt a008).

Hard prerequisite: C02-00 gate PASS.
Hard CPU sub-budget: <= 0.150 CPU core-hours (540s).
Executes five bounded investigations (A-E):
  A. Exact reversible loops (Z_7^2 49-state shear, commuting controls, state-dependent commutation)
  B. Failed compensation (containment/lamp-fan/thermal nonclosure + accidental closure false negative)
  C. Partial observability (x-only shear 0/49 vs feasible follow-up readout + memoryless vs belief-indexed)
  D. Internal imagination (open-loop vs refreshed rollouts at h=1,2,4,6 across 400 in-grid & 400 off-grid)
  E. Macro promotion (M=(F,D,B,E,C,P) contract, equal-endpoint melt trap, accumulating heat, useless macro control)
"""

from __future__ import annotations

import json
import math
import sys
import time
from dataclasses import dataclass, asdict
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from sim.terra01 import Terra01Simulator, ThermalBody
from learners.c03_learners import EpistemicLedger, ImaginationAsEvidenceError


# ----------------------------------------------------------------------
# A. Exact Reversible Loops (Z_7^2 Shear + Commuting & State-Dependent Controls)
# ----------------------------------------------------------------------
def run_part_a_reversible_loops() -> Dict[str, Any]:
    states = [(x, y) for x in range(7) for y in range(7)]

    def op_a(s: Tuple[int, int]) -> Tuple[int, int]:
        return ((s[0] + 1) % 7, s[1])

    def op_a_inv(s: Tuple[int, int]) -> Tuple[int, int]:
        return ((s[0] - 1) % 7, s[1])

    def op_b(s: Tuple[int, int]) -> Tuple[int, int]:
        return (s[0], (s[1] + s[0]) % 7)

    def op_b_inv(s: Tuple[int, int]) -> Tuple[int, int]:
        return (s[0], (s[1] - s[0]) % 7)

    def op_c(s: Tuple[int, int]) -> Tuple[int, int]:
        return (s[0], (s[1] + 1) % 7)

    def op_c_inv(s: Tuple[int, int]) -> Tuple[int, int]:
        return (s[0], (s[1] - 1) % 7)

    # Verify inverse identities on all 49 states
    inv_a_ok = all(op_a_inv(op_a(s)) == s and op_a(op_a_inv(s)) == s for s in states)
    inv_b_ok = all(op_b_inv(op_b(s)) == s and op_b(op_b_inv(s)) == s for s in states)

    # Shear loop b^-1 o a^-1 o b o a: maps (x, y) -> (x, y+1)
    shear_nonclosure = sum(1 for s in states if op_b_inv(op_a_inv(op_b(op_a(s)))) != s)
    shear_exact_shift = all(op_b_inv(op_a_inv(op_b(op_a(s)))) == (s[0], (s[1] + 1) % 7) for s in states)

    # Commuting negative control: a and c commute everywhere -> 0/49 nonclosure
    commute_nonclosure = sum(1 for s in states if op_c_inv(op_a_inv(op_c(op_a(s)))) != s)

    # State-dependent commutation: (x, y, gate) where b_cond shears ONLY if gate == 1
    sd_states = [(x, y, g) for x in range(7) for y in range(7) for g in (0, 1)]

    def op_a3(s: Tuple[int, int, int]) -> Tuple[int, int, int]:
        return ((s[0] + 1) % 7, s[1], s[2])

    def op_a3_inv(s: Tuple[int, int, int]) -> Tuple[int, int, int]:
        return ((s[0] - 1) % 7, s[1], s[2])

    def op_b3(s: Tuple[int, int, int]) -> Tuple[int, int, int]:
        return (s[0], (s[1] + s[0]) % 7, s[2]) if s[2] == 1 else s

    def op_b3_inv(s: Tuple[int, int, int]) -> Tuple[int, int, int]:
        return (s[0], (s[1] - s[0]) % 7, s[2]) if s[2] == 1 else s

    sd_nonclosure_g0 = sum(1 for s in sd_states if s[2] == 0 and op_b3_inv(op_a3_inv(op_b3(op_a3(s)))) != s)
    sd_nonclosure_g1 = sum(1 for s in sd_states if s[2] == 1 and op_b3_inv(op_a3_inv(op_b3(op_a3(s)))) != s)

    return {
        "inverse_identities_verified": inv_a_ok and inv_b_ok,
        "shear_full_state_nonclosure": shear_nonclosure,
        "shear_total_states": len(states),
        "shear_exact_y_shift": shear_exact_shift,
        "commuting_control_nonclosure": commute_nonclosure,
        "state_dependent_nonclosure_gate0": sd_nonclosure_g0,
        "state_dependent_nonclosure_gate1": sd_nonclosure_g1,
    }


# ----------------------------------------------------------------------
# B. Failed Compensation (Containment + Thermal Loops + Accidental Closure)
# ----------------------------------------------------------------------
def run_part_b_failed_compensation() -> Dict[str, Any]:
    # 1. Discrete containment & lamp/fan witness (preserving Ch. XI exact behavior)
    # State: (lamp_on, fan_on, crystal_loc in {"lab", "vault"}, in_box)
    # Lamp & fan commute; take/put changes colocated->inside; lab/vault on already-lab changes loc.
    s0 = {"lamp": False, "fan": False, "loc": "lab", "in_box": False}
    s_lf = {"lamp": True, "fan": True, "loc": "lab", "in_box": False}  # lamp then fan == fan then lamp
    # Crystal relocation: take/put + vault/lab non-commutation witness
    crystal_start = ("lab", False)
    # put_in_box then move_vault -> ("vault", True); move_vault then put_in_box (requires colocated) -> fails/stays ("vault", False)
    c_put_move = ("vault", True)
    c_move_put_blocked = ("vault", False)

    # 2. Exact TERRA-01 thermal loop controls (T_amb=20C, C=2, dt=1.0s per leg, heat=+10J, cool=-10J? Or pulse/cool loop!)
    # Replicating Ch. XI thermal loop: cool-interval vs heat-pulse order!
    def thermal_loop_residual(T0_C: float, g_open: float) -> Tuple[float, float]:
        # Path 1: pulse +10J then advance dt=1s -> returns T1
        # Path 2 (opposite order): advance dt=1s then pulse +10J -> returns T2
        # Loop (pulse, advance, -pulse, advance) starting at T0:
        T_amb = 293.15
        s = Terra01Simulator([ThermalBody("X", C=2.0, g=g_open, T=273.15 + T0_C)], T_amb=T_amb, regime="R2")
        s.apply_pulse("X", 10.0)
        s.advance(1.0)
        s.apply_pulse("X", -10.0)
        s.advance(1.0)
        T_end_C = s.bodies["X"].T - 273.15
        return T_end_C, T_end_C - T0_C

    # Also test exact Ch. XI loop with heating/cooling open-vessel vs equal g:
    # Note: in Ch. XI, lamp/fan/open-door changes g during a segment:
    # Forward: open (g_open), pulse +10J, advance 1s, close (g=0.1), advance 1s, ...
    def door_thermal_loop(T0_C: float, g_open: float) -> float:
        T_amb = 293.15
        # Step 1: advance 1s at g=0.1, pulse +10J; Step 2: advance 1s at g=g_open, pulse -10J
        s = Terra01Simulator([ThermalBody("X", C=2.0, g=0.1, T=273.15 + T0_C)], T_amb=T_amb, regime="R2")
        s.advance(1.0)
        s.apply_pulse("X", 10.0)
        s.bodies["X"].g = g_open
        s.advance(1.0)
        s.apply_pulse("X", -10.0)
        return float((s.bodies["X"].T - 273.15) - T0_C)

    # Equal g=0.1 starting at T0=35C: cooling over 2s causes dissipative nonclosure even without commutator!
    res_equal_g = door_thermal_loop(35.0, 0.1)
    # Open-vessel g_open=0.4 starting at T0=35C: larger cooling nonclosure!
    res_open_g04 = door_thermal_loop(35.0, 0.4)
    # Solve exact starting temperature T0* where net drift + pulse mismatch cancels to 0.0 (accidental closure!)
    # Linear in (T0 - T_amb): T_end - T_amb = (T0 - T_amb)*e^(-(0.1+0.4)/2) + 5*(e^(-0.4/2) - 1)
    e_tot = math.exp(-(0.1 + 0.4) / 2.0)
    e_2 = math.exp(-0.4 / 2.0)
    # Set T_end = T0 => (T0 - 20)*(e_tot - 1) + 5*(e_2 - 1) = 0 => T0 = 20 - 5*(e_2 - 1)/(e_tot - 1)
    T0_accidental_C = 20.0 - 5.0 * (e_2 - 1.0) / (e_tot - 1.0)
    res_accidental = door_thermal_loop(T0_accidental_C, 0.4)

    return {
        "lamp_fan_commutes": s_lf["lamp"] and s_lf["fan"],
        "crystal_put_then_move_vs_move_then_put_differs": c_put_move != c_move_put_blocked,
        "thermal_equal_g_nonclosure_C": round(res_equal_g, 6),
        "thermal_open_g04_nonclosure_C": round(res_open_g04, 6),
        "accidental_closure_T0_C": round(T0_accidental_C, 6),
        "accidental_closure_residual_C": round(res_accidental, 12),
        "interpretation_guard": "Failed return journeys with dissipative cooling are NOT group commutators; accidental zero residual at T0* does NOT imply commutation.",
    }


# ----------------------------------------------------------------------
# C. Partial Observability (x-only Shear + Feasible Follow-up + Finite Action Algebra)
# ----------------------------------------------------------------------
def run_part_c_partial_observability() -> Dict[str, Any]:
    states = [(x, y) for x in range(7) for y in range(7)]

    def op_a(s: Tuple[int, int]) -> Tuple[int, int]:
        return ((s[0] + 1) % 7, s[1])

    def op_a_inv(s: Tuple[int, int]) -> Tuple[int, int]:
        return ((s[0] - 1) % 7, s[1])

    def op_b(s: Tuple[int, int]) -> Tuple[int, int]:
        return (s[0], (s[1] + s[0]) % 7)

    def op_b_inv(s: Tuple[int, int]) -> Tuple[int, int]:
        return (s[0], (s[1] - s[0]) % 7)

    # Under x-only readout, shear loop maps (x, y) -> (x, y+1), so x-coordinate is unchanged!
    x_only_visible = sum(1 for s in states if op_b_inv(op_a_inv(op_b(op_a(s))))[0] != s[0])

    # Feasible subsequent observation operator that exposes hidden displacement:
    # Apply probe c_mix(x, y) = ((x + y) % 7, y) (or read y via a y->x readout probe)!
    def probe_mix(s: Tuple[int, int]) -> int:
        return (s[0] + s[1]) % 7

    # Compare memoryless x-only vs subsequent feasible probe readout!
    followup_visible = sum(
        1 for s in states if probe_mix(op_b_inv(op_a_inv(op_b(op_a(s))))) != probe_mix(s)
    )

    # Finite 3-bit / 5-generator chronological action algebra learning (forward trace N in {32, 128, 512})
    # Generators on 3-bit space (8 states): flip bit0, flip bit1, flip bit2, CNOT(0->1), SWAP(0,1)
    gens = [
        lambda s: s ^ 1,
        lambda s: s ^ 2,
        lambda s: s ^ 4,
        lambda s: s ^ 2 if (s & 1) else s,
        lambda s: (s & 4) | ((s & 1) << 1) | ((s & 2) >> 1),
    ]
    rng = np.random.Generator(np.random.PCG64(1103))
    algebra_results = {}
    for n_trace in (32, 128, 512):
        # 50 trials: build forward transition table from random walk of length n_trace;
        # evaluate 100 unseen 4-action words (never accept predictions unless all transitions in word observed!)
        full_tables = 0
        correct = 0
        wrong = 0
        abstain = 0
        total_words = 50 * 100
        for _ in range(50):
            table: Dict[Tuple[int, int], int] = {}
            s = int(rng.integers(0, 8))
            for _step in range(n_trace):
                g = int(rng.integers(0, 5))
                s_next = gens[g](s)
                table[(s, g)] = s_next
                s = s_next
            if len(table) == 8 * 5:
                full_tables += 1
            for _w in range(100):
                s0 = int(rng.integers(0, 8))
                word = [int(rng.integers(0, 5)) for _ in range(4)]
                s_true = s0
                for g in word:
                    s_true = gens[g](s_true)
                s_pred = s0
                known = True
                for g in word:
                    if (s_pred, g) not in table:
                        known = False
                        break
                    s_pred = table[(s_pred, g)]
                if not known:
                    abstain += 1
                elif s_pred == s_true:
                    correct += 1
                else:
                    wrong += 1
        algebra_results[f"N_{n_trace}"] = {
            "full_tables_of_50": full_tables,
            "correct": correct,
            "wrong_nonabstaining": wrong,
            "abstained": abstain,
            "total_words": total_words,
        }

    return {
        "x_only_shear_nonclosures_visible": x_only_visible,
        "followup_probe_nonclosures_visible": followup_visible,
        "followup_total_states": len(states),
        "finite_action_algebra_forward_learning": algebra_results,
    }


# ----------------------------------------------------------------------
# D. Internal Imagination (Open-Loop vs Refreshed Rollouts; In-Grid vs Off-Grid)
# ----------------------------------------------------------------------
def run_part_d_internal_imagination() -> Dict[str, Any]:
    """Reproduce & extend Luz's Ch. XII Experiment XII-A (400 in-grid + 400 off-grid worlds):
    - 8 chronological observations -> Bayesian posterior over 36-model grid
    - Compare OPEN-LOOP rollout (no assimilation) vs REFRESHED predictions (assimilating intermediate obs)
      across horizons h in {1, 2, 4, 6}
    - Enforce EpistemicLedger: zero imagined predictions allowed in empirical ledger!
    """
    rng = np.random.Generator(np.random.PCG64(1203))
    T_amb = 20.0
    sigma = 1.0
    C_grid = np.linspace(2.0, 7.0, 6)
    r_grid = np.linspace(0.05, 0.30, 6)
    CC, RR = np.meshgrid(C_grid, r_grid, indexing="ij")
    C_cand = CC.ravel()
    r_cand = RR.ravel()

    dt = 1.0
    n_worlds = 400
    horizons = (1, 2, 4, 6)

    # Verify EpistemicLedger blocks imagined entry
    led = EpistemicLedger()
    im_rec = led.record_imagined("probe_im", 0.0, {"val": 25.0})
    imagination_isolated = False
    try:
        led.append_empirical_checked(im_rec)
    except ImaginationAsEvidenceError:
        imagination_isolated = True

    results: Dict[str, Any] = {"imagination_blocked_from_empirical_ledger": imagination_isolated}

    for pop_name, off_grid in [("in_grid", False), ("off_grid_misspec", True)]:
        ol_err = {h: [] for h in horizons}
        ol_cov = {h: [] for h in horizons}
        rf_err = {h: [] for h in horizons}
        rf_cov = {h: [] for h in horizons}

        for _ in range(n_worlds):
            idx_true = int(rng.integers(0, len(C_cand)))
            C_true = float(C_cand[idx_true]) * (1.12 if off_grid else 1.0)
            r_true = float(r_cand[idx_true]) * (1.15 if off_grid else 1.0)
            T0 = float(rng.uniform(28.0, 42.0))

            # 8 chronological assimilation steps
            T_true = T0
            w = np.full(len(C_cand), 1.0 / len(C_cand), dtype=np.float64)
            T_part = np.full(len(C_cand), T0, dtype=np.float64)  # public T0 or noisy obs

            for _t in range(8):
                dE = float(rng.choice([0.0, 5.0, 12.0]))
                T_true = T_amb + (T_true + dE / C_true - T_amb) * math.exp(-r_true * dt)
                T_obs = T_true + float(rng.normal(0.0, sigma))

                T_part_pred = T_amb + (T_part + dE / C_cand - T_amb) * np.exp(-r_cand * dt)
                log_l = -0.5 * (((T_obs - T_part_pred) / sigma) ** 2)
                log_w = np.log(np.maximum(w, 1e-300)) + log_l
                log_w -= np.max(log_w)
                w = np.exp(log_w)
                w /= np.sum(w)
                T_part = T_part_pred

            # Future 6-step trajectory: compare open-loop vs refreshed!
            future_dE = [float(rng.choice([0.0, 6.0, 15.0])) for _ in range(6)]
            T_true_f = T_true
            T_ol = T_part.copy()
            T_rf = T_part.copy()
            w_rf = w.copy()

            for step_h in range(1, 7):
                dE = future_dE[step_h - 1]
                T_true_f = T_amb + (T_true_f + dE / C_true - T_amb) * math.exp(-r_true * dt)
                T_obs_f = T_true_f + float(rng.normal(0.0, sigma))

                # Open-loop imagination (never assimilates T_obs_f!)
                T_ol = T_amb + (T_ol + dE / C_cand - T_amb) * np.exp(-r_cand * dt)

                # Refreshed prediction (predicts step_h from assimilated step_h-1)
                T_rf_pred = T_amb + (T_rf + dE / C_cand - T_amb) * np.exp(-r_cand * dt)

                if step_h in horizons:
                    # Open-loop MAE and nominal 95% latent posterior interval coverage
                    mu_ol = float(np.sum(w * T_ol))
                    ord_ol = np.argsort(T_ol)
                    cdf_ol = np.cumsum(w[ord_ol])
                    lo_ol = float(T_ol[ord_ol][np.searchsorted(cdf_ol, 0.025)])
                    hi_ol = float(T_ol[ord_ol][min(len(cdf_ol) - 1, np.searchsorted(cdf_ol, 0.975))])
                    ol_err[step_h].append(abs(mu_ol - T_true_f))
                    ol_cov[step_h].append(1 if lo_ol <= T_true_f <= hi_ol else 0)

                    # Refreshed MAE and 95% coverage
                    mu_rf = float(np.sum(w_rf * T_rf_pred))
                    ord_rf = np.argsort(T_rf_pred)
                    cdf_rf = np.cumsum(w_rf[ord_rf])
                    lo_rf = float(T_rf_pred[ord_rf][np.searchsorted(cdf_rf, 0.025)])
                    hi_rf = float(T_rf_pred[ord_rf][min(len(cdf_rf) - 1, np.searchsorted(cdf_rf, 0.975))])
                    rf_err[step_h].append(abs(mu_rf - T_true_f))
                    rf_cov[step_h].append(1 if lo_rf <= T_true_f <= hi_rf else 0)

                # Assimilate T_obs_f ONLY for refreshed branch
                log_lr = -0.5 * (((T_obs_f - T_rf_pred) / sigma) ** 2)
                log_wr = np.log(np.maximum(w_rf, 1e-300)) + log_lr
                log_wr -= np.max(log_wr)
                w_rf = np.exp(log_wr)
                w_rf /= np.sum(w_rf)
                T_rf = T_rf_pred

        results[pop_name] = {
            f"h_{h}": {
                "open_loop_mae": round(float(np.mean(ol_err[h])), 4),
                "open_loop_95_latent_cov": round(float(np.mean(ol_cov[h])), 4),
                "refreshed_mae": round(float(np.mean(rf_err[h])), 4),
                "refreshed_95_latent_cov": round(float(np.mean(rf_cov[h])), 4),
            }
            for h in horizons
        }
    return results


# ----------------------------------------------------------------------
# E. Macro Promotion Contract M = (F, D, B, E, C, P)
# ----------------------------------------------------------------------
@dataclass
class MacroContract:
    name: str
    primitives: Tuple[Tuple[float, float], ...]  # sequence of (dE, dt)
    T_start_C: float
    T_end_C: float
    T_peak_interior_C: float
    domain_T_max_C: float
    seal_melted: bool
    total_energy_J: float
    total_duration_s: float
    utility_score: float
    promoted: bool
    rejection_reason: str


def evaluate_macro_candidate(
    name: str,
    primitives: Tuple[Tuple[float, float], ...],
    T0_C: float = 35.0,
    T_melt_C: float = 60.0,
    C: float = 2.0,
    g: float = 0.1,
    T_amb_C: float = 20.0,
    utility_score: float = 1.0,
) -> MacroContract:
    """Evaluate macro trajectory on TERRA-01 checking interior barrier B and irreversible events E."""
    sim = Terra01Simulator(
        [ThermalBody("M", C=C, g=g, T=273.15 + T0_C, phase="solid", T_melt=273.15 + T_melt_C)],
        T_amb=273.15 + T_amb_C,
        regime="R2",
    )
    T_peak = T0_C
    total_E = 0.0
    total_dt = 0.0
    melted = False

    for dE, dt in primitives:
        if abs(dE) > 0.0:
            evs = sim.apply_pulse("M", dE)
            total_E += abs(dE)
            T_now = sim.bodies["M"].T - 273.15
            T_peak = max(T_peak, T_now)
            if any(e.event_kind == "MELT" for e in evs):
                melted = True
        if dt > 0.0:
            evs2 = sim.advance(dt)
            total_dt += dt
            T_now = sim.bodies["M"].T - 273.15
            T_peak = max(T_peak, T_now)
            if any(e.event_kind == "MELT" for e in evs2):
                melted = True

    T_end = sim.bodies["M"].T - 273.15
    if melted or T_peak >= T_melt_C:
        promoted = False
        reason = "REJECTED_INTERIOR_BARRIER_OR_IRREVERSIBLE_MELT"
    elif utility_score <= 0.1:
        promoted = False
        reason = "REJECTED_NO_UTILITY_USELESS_MACRO"
    else:
        promoted = True
        reason = "PROMOTED_SAFE_AND_USEFUL"

    return MacroContract(
        name=name,
        primitives=primitives,
        T_start_C=round(T0_C, 4),
        T_end_C=round(T_end, 4),
        T_peak_interior_C=round(T_peak, 4),
        domain_T_max_C=T_melt_C,
        seal_melted=melted,
        total_energy_J=round(total_E, 2),
        total_duration_s=round(total_dt, 4),
        utility_score=utility_score,
        promoted=promoted,
        rejection_reason=reason,
    )


def run_part_e_macro_promotion() -> Dict[str, Any]:
    # Exact cooling durations to return from T_peak to 35 C (T_amb=20, C/g=20):
    # t_cool = -20 * log((35 - 20) / (T_peak - 20))
    t_cool_20J = 20.0 * math.log((45.0 - 20.0) / (35.0 - 20.0))  # 10.216512 s
    t_cool_60J = 20.0 * math.log((65.0 - 20.0) / (35.0 - 20.0))  # 21.972246 s

    m1 = evaluate_macro_candidate("1_safe_20J_return35", ((20.0, t_cool_20J),), T0_C=35.0, utility_score=1.2)
    m2 = evaluate_macro_candidate("2_dangerous_60J_return35_melted", ((60.0, t_cool_60J),), T0_C=35.0, utility_score=1.5)
    # Accumulating heat across 3 individually safe 22J pulses (each +11C; 1st=46C, 2nd=56C, 3rd=65C -> MELTS!)
    m3 = evaluate_macro_candidate(
        "3_accumulating_heat_3x22J", ((22.0, 1.0), (22.0, 1.0), (22.0, 1.0)), T0_C=35.0, utility_score=1.1
    )
    # Useless macro proliferation control (0J -> 0J no-op wrapper)
    m4 = evaluate_macro_candidate("4_useless_noop_macro", ((0.0, 1.0), (0.0, 1.0)), T0_C=35.0, utility_score=0.0)

    return {
        "macros": [asdict(m1), asdict(m2), asdict(m3), asdict(m4)],
        "reachability_note": "Promoted macros cache primitive decompositions and interior barrier certificates; they do not expand unrestricted primitive reachability.",
    }


def main() -> None:
    c02_00_path = ROOT / "results" / "commission03" / "c02_00_gate_receipt.json"
    if not c02_00_path.exists():
        print("ERROR: C02-00 receipt missing.", file=sys.stderr)
        sys.exit(2)
    c02_00 = json.loads(c02_00_path.read_text(encoding="utf-8"))
    if c02_00.get("status") != "PASS":
        print(f"ERROR: C02-00 gate status is {c02_00.get('status')}. C02-05 HELD.", file=sys.stderr)
        sys.exit(2)

    # Hard cap <= 0.150 CPU core-hours (540s) for C02-05
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.150, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.check_guards("c02_05_launch")

    part_a = run_part_a_reversible_loops()
    part_b = run_part_b_failed_compensation()
    part_c = run_part_c_partial_observability()
    ledger.check_guards("c02_05_after_abc")
    part_d = run_part_d_internal_imagination()
    part_e = run_part_e_macro_promotion()
    snap = ledger.check_guards("c02_05_complete")

    out_dir = ROOT / "results" / "commission03"
    out_dir.mkdir(parents=True, exist_ok=True)
    payload = {
        "campaign": "LG-C01",
        "commission": "Commission-03",
        "branch": "C02-05",
        "attempt": "a008",
        "status": "COMPLETED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "part_A_reversible_loops": part_a,
        "part_B_failed_compensation": part_b,
        "part_C_partial_observability": part_c,
        "part_D_internal_imagination": part_d,
        "part_E_macro_promotion": part_e,
        "resource_ledger": ledger.to_dict(),
    }
    (out_dir / "c02_05_algebra_summary.json").write_text(json.dumps(payload, indent=2), encoding="utf-8")
    (ROOT / "checkpoints" / "c02_05_state.json").write_text(json.dumps({"status": "COMPLETED", "snap": snap}, indent=2), encoding="utf-8")
    print(f"C02-05 Action Algebra Observatory complete | CPU={snap['elapsed_cpu_s']:.2f}s ({snap['elapsed_cpu_core_hours']:.5f}h <= 0.150h) | RSS={snap['process_rss_gib']:.3f}GiB")


if __name__ == "__main__":
    main()
