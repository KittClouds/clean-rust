"""C01-00 Hard Metrology Gate & Independent Oracle Cross-Check for TERRA-01.

Exits 0 ONLY if every deterministic control and independent oracle cross-check passes.
Otherwise writes HOLD receipt and exits non-zero.
"""

from __future__ import annotations

import json
import math
import os
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, ResourceLedger

configure_single_thread_blas()

import numpy as np

from sim.terra01 import (
    ContainmentCycleError,
    NoiseConfig,
    RegimeViolationError,
    Terra01Simulator,
    ThermalBody,
)
from oracles.independent_oracle import (
    analytical_isolated_cooling,
    analytical_isolated_crossing_time,
    analytical_pulse_then_recool,
    analytical_thermal_jacobian_log_params,
    independent_rk4_coupled_thermal,
)


def run_all_controls() -> Dict[str, Any]:
    ledger = ResourceLedger()
    ledger.check_guards("c01_00_launch")

    controls: List[Dict[str, Any]] = []

    def record(name: str, passed: bool, metrics: Dict[str, Any]) -> None:
        controls.append({"control": name, "passed": bool(passed), "metrics": metrics})

    # 1. Exact passive-equivalent thermal A/B (g/C equal)
    sim_ab = Terra01Simulator(
        bodies=[
            ThermalBody("A", C=2.0, g=0.4, T=400.0),
            ThermalBody("B", C=8.0, g=1.6, T=400.0),
        ],
        T_amb=300.0,
        regime="R1",
    )
    times = [0.5, 1.5, 3.0, 6.0, 12.0]
    max_ab_diff = 0.0
    max_oracle_err = 0.0
    t_prev = 0.0
    for t in times:
        sim_ab.advance(t - t_prev)
        t_prev = t
        ta = sim_ab.bodies["A"].T
        tb = sim_ab.bodies["B"].T
        t_ref = analytical_isolated_cooling(400.0, 300.0, 2.0, 0.4, t)
        max_ab_diff = max(max_ab_diff, abs(ta - tb))
        max_oracle_err = max(max_oracle_err, abs(ta - t_ref), abs(tb - t_ref))
    record(
        "passive_equivalent_AB_equal_g_over_C",
        max_ab_diff < 1e-13 and max_oracle_err < 1e-13,
        {"max_ab_diff": max_ab_diff, "max_oracle_err": max_oracle_err},
    )

    # 2. Pulse separation & Jacobian rank restoration (finite-diff sim vs analytical oracle)
    sample_times = [1.0, 2.0, 3.0, 4.0, 5.0]
    t_pulse = 2.0
    delta_E = 100.0

    def sim_curve(C_val: float, g_val: float, with_pulse: bool) -> np.ndarray:
        s = Terra01Simulator(
            bodies=[ThermalBody("X", C=C_val, g=g_val, T=400.0)],
            T_amb=300.0,
            regime="R2",
        )
        out = []
        t_cur = 0.0
        pulsed = False
        for t in sample_times:
            if with_pulse and (not pulsed) and t >= t_pulse:
                if t_pulse > t_cur:
                    s.advance(t_pulse - t_cur)
                    t_cur = t_pulse
                s.apply_pulse("X", delta_E)
                pulsed = True
            if t > t_cur:
                s.advance(t - t_cur)
                t_cur = t
            out.append(s.bodies["X"].T)
        return np.array(out, dtype=np.float64)

    curve_A = sim_curve(2.0, 0.4, True)
    curve_B = sim_curve(8.0, 1.6, True)
    pulse_sep_at_tp = abs(curve_A[1] - curve_B[1])
    expected_sep = delta_E * (1.0 / 2.0 - 1.0 / 8.0)

    eps = 1e-5
    J_pass_sim = np.column_stack(
        [
            (sim_curve(2.0 * math.exp(eps), 0.4, False) - sim_curve(2.0 * math.exp(-eps), 0.4, False))
            / (2 * eps),
            (sim_curve(2.0, 0.4 * math.exp(eps), False) - sim_curve(2.0, 0.4 * math.exp(-eps), False))
            / (2 * eps),
        ]
    )
    J_act_sim = np.column_stack(
        [
            (sim_curve(2.0 * math.exp(eps), 0.4, True) - sim_curve(2.0 * math.exp(-eps), 0.4, True))
            / (2 * eps),
            (sim_curve(2.0, 0.4 * math.exp(eps), True) - sim_curve(2.0, 0.4 * math.exp(-eps), True))
            / (2 * eps),
        ]
    )
    J_pass_ana, sv_pass_ana = analytical_thermal_jacobian_log_params(400.0, 300.0, 2.0, 0.4, sample_times)
    J_act_ana, sv_act_ana = analytical_thermal_jacobian_log_params(
        400.0, 300.0, 2.0, 0.4, sample_times, pulse_time=t_pulse, delta_E=delta_E
    )
    sv_pass_sim = np.linalg.svd(J_pass_sim, compute_uv=False)
    sv_act_sim = np.linalg.svd(J_act_sim, compute_uv=False)
    jac_pass_err = float(np.max(np.abs(J_pass_sim - J_pass_ana)))
    jac_act_err = float(np.max(np.abs(J_act_sim - J_act_ana)))
    record(
        "pulse_separation_and_jacobian_rank_restoration",
        (
            abs(pulse_sep_at_tp - expected_sep) < 1e-12
            and (sv_pass_sim[1] / sv_pass_sim[0]) < 1e-9
            and sv_act_sim[1] > 1.0
            and jac_pass_err < 1e-6
            and jac_act_err < 1e-6
        ),
        {
            "pulse_sep_at_tp": pulse_sep_at_tp,
            "expected_sep": expected_sep,
            "passive_svals_sim": [float(x) for x in sv_pass_sim],
            "passive_svals_oracle": [float(x) for x in sv_pass_ana],
            "active_svals_sim": [float(x) for x in sv_act_sim],
            "active_svals_oracle": [float(x) for x in sv_act_ana],
            "jacobian_passive_max_err": jac_pass_err,
            "jacobian_active_max_err": jac_act_err,
        },
    )

    # 3. Continuous threshold crossing (unrelated melt isolation & exact root event time)
    sim_melt = Terra01Simulator(
        bodies=[
            ThermalBody("A", C=2.0, g=0.5, T=280.0, phase="solid", T_melt=330.0, latent_heat=0.0),
            ThermalBody("B", C=3.0, g=0.3, T=290.0, phase="solid", T_melt=380.0, latent_heat=0.0),
        ],
        T_amb=400.0,
        regime="R1",
    )
    t_melt_oracle = analytical_isolated_crossing_time(280.0, 400.0, 2.0, 0.5, 330.0)
    fired = sim_melt.advance(5.0)
    b_oracle_T = analytical_isolated_cooling(290.0, 400.0, 3.0, 0.3, 5.0)
    melt_ev = [e for e in fired if e.event_kind == "MELT"]
    record(
        "unrelated_melt_isolation_and_exact_root_time",
        (
            len(melt_ev) == 1
            and melt_ev[0].owner_id == "A"
            and abs(melt_ev[0].root_event_time - t_melt_oracle) < 1e-13
            and melt_ev[0].causally_affected_bodies == ["A"]
            and "B" not in melt_ev[0].causally_affected_outputs
            and sim_melt.bodies["B"].phase == "solid"
            and abs(sim_melt.bodies["B"].T - b_oracle_T) < 1e-13
        ),
        {
            "sim_melt_time": melt_ev[0].root_event_time if melt_ev else None,
            "oracle_melt_time": t_melt_oracle,
            "root_time_err": abs(melt_ev[0].root_event_time - t_melt_oracle) if melt_ev else None,
            "causally_affected_bodies": melt_ev[0].causally_affected_bodies if melt_ev else None,
            "B_temp_err": abs(sim_melt.bodies["B"].T - b_oracle_T),
        },
    )

    # 4. Instantaneous pulse melt crossing + latent heat + recooling after pulse vs analytical oracle
    sim_pr = Terra01Simulator(
        bodies=[
            ThermalBody(
                "S",
                C=2.0,
                g=0.4,
                T=320.0,
                phase="solid",
                T_melt=350.0,
                latent_heat=20.0,
                C_liquid=2.5,
                g_liquid=0.5,
            )
        ],
        T_amb=300.0,
        regime="R2",
    )
    sim_pr.advance(1.5)
    pulse_events = sim_pr.apply_pulse("S", 200.0)
    sim_pr.advance(1.5)  # total t=3.0 (note: liquid cools down; verify whether it stays above T_melt)
    T_ref_pr, phase_ref_pr, melt_t_ref = analytical_pulse_then_recool(
        T0=320.0,
        T_amb=300.0,
        C=2.0,
        g=0.4,
        t_pulse=1.5,
        delta_E=200.0,
        t_eval=3.0,
        T_melt=350.0,
        latent_heat=20.0,
        C_liquid=2.5,
        g_liquid=0.5,
    )
    melt_ev_pr = [e for e in pulse_events if e.event_kind == "MELT"]
    record(
        "instantaneous_pulse_melt_and_recooling",
        (
            len(melt_ev_pr) == 1
            and abs(melt_ev_pr[0].root_event_time - 1.5) < 1e-14
            and sim_pr.bodies["S"].phase == phase_ref_pr
            and abs(sim_pr.bodies["S"].T - T_ref_pr) < 1e-13
        ),
        {
            "sim_T_final": sim_pr.bodies["S"].T,
            "oracle_T_final": T_ref_pr,
            "abs_err": abs(sim_pr.bodies["S"].T - T_ref_pr),
            "sim_phase": sim_pr.bodies["S"].phase,
            "oracle_phase": phase_ref_pr,
            "melt_time": melt_ev_pr[0].root_event_time if melt_ev_pr else None,
        },
    )

    # 5. Nested containment & cycle rejection (zero state mutation on rejection)
    sim_c = Terra01Simulator(
        bodies=[
            ThermalBody("room", C=100.0, g=1.0, T=300.0),
            ThermalBody("box", C=10.0, g=0.5, T=300.0),
            ThermalBody("vial", C=1.0, g=0.1, T=300.0),
        ],
        regime="R2",
    )
    sim_c.set_container("box", "room")
    sim_c.set_container("vial", "box")
    chain_before = sim_c.containment_chain("vial")
    self_rejected = False
    cycle_rejected = False
    try:
        sim_c.set_container("vial", "vial")
    except ContainmentCycleError:
        self_rejected = True
    try:
        sim_c.set_container("room", "vial")
    except ContainmentCycleError:
        cycle_rejected = True
    chain_after = sim_c.containment_chain("vial")
    record(
        "nested_containment_and_cycle_rejection",
        (
            chain_before == ["vial", "box", "room"]
            and self_rejected
            and cycle_rejected
            and chain_after == chain_before
            and sim_c.bodies["room"].parent_id is None
        ),
        {
            "chain": chain_after,
            "self_cycle_rejected": self_rejected,
            "indirect_cycle_rejected": cycle_rejected,
        },
    )

    # 6. Simultaneous-event tie policy (insertion-order invariant)
    sim_tie1 = Terra01Simulator(
        bodies=[
            ThermalBody("B_second", C=2.0, g=0.5, T=280.0, phase="solid", T_melt=330.0),
            ThermalBody("A_first", C=2.0, g=0.5, T=280.0, phase="solid", T_melt=330.0),
        ],
        T_amb=400.0,
        regime="R1",
    )
    sim_tie2 = Terra01Simulator(
        bodies=[
            ThermalBody("A_first", C=2.0, g=0.5, T=280.0, phase="solid", T_melt=330.0),
            ThermalBody("B_second", C=2.0, g=0.5, T=280.0, phase="solid", T_melt=330.0),
        ],
        T_amb=400.0,
        regime="R1",
    )
    ev1 = sim_tie1.advance(5.0)
    ev2 = sim_tie2.advance(5.0)
    order1 = [(e.owner_id, e.event_kind, e.tie_group_size) for e in ev1]
    order2 = [(e.owner_id, e.event_kind, e.tie_group_size) for e in ev2]
    record(
        "simultaneous_event_tie_policy",
        (
            order1 == [("A_first", "MELT", 2), ("B_second", "MELT", 2)]
            and order1 == order2
            and abs(ev1[0].time - ev1[1].time) < 1e-14
        ),
        {"order_run1": order1, "order_run2": order2},
    )

    # 7. Conservation in closed adiabatic coupled system (g_amb = 0)
    sim_cons = Terra01Simulator(
        bodies=[
            ThermalBody("V1", C=2.5, g=0.0, T=450.0),
            ThermalBody("V2", C=7.5, g=0.0, T=300.0),
            ThermalBody("V3", C=5.0, g=0.0, T=360.0),
        ],
        T_amb=300.0,
        couplings={("V1", "V2"): 0.8, ("V2", "V3"): 0.4},
        regime="R1",
    )
    E0 = sim_cons.total_thermal_energy()
    T_eq_expected = E0 / (2.5 + 7.5 + 5.0)
    max_E_err = 0.0
    for dt in [0.5, 1.5, 5.0, 20.0, 100.0, 150.0]:
        sim_cons.advance(dt)
        max_E_err = max(max_E_err, abs(sim_cons.total_thermal_energy() - E0))
    eq_err = max(abs(b.T - T_eq_expected) for b in sim_cons.bodies.values())
    record(
        "adiabatic_coupled_energy_conservation",
        max_E_err < 1e-11 and eq_err < 1e-9,
        {
            "E0": E0,
            "max_energy_err": max_E_err,
            "equilibrium_T_expected": T_eq_expected,
            "final_equilibrium_err": eq_err,
        },
    )

    # 8. dt refinement convergence vs independent RK4 oracle on coupled open-vessel system
    C_vec = np.array([2.0, 5.0, 3.0], dtype=np.float64)
    g_vec = np.array([0.4, 0.25, 0.6], dtype=np.float64)
    T0_vec = np.array([420.0, 310.0, 375.0], dtype=np.float64)
    K_mat = np.array([[0.0, 0.7, 0.2], [0.7, 0.0, 0.5], [0.2, 0.5, 0.0]], dtype=np.float64)
    sim_coupled = Terra01Simulator(
        bodies=[
            ThermalBody("B0", C=2.0, g=0.4, T=420.0),
            ThermalBody("B1", C=5.0, g=0.25, T=310.0),
            ThermalBody("B2", C=3.0, g=0.6, T=375.0),
        ],
        T_amb=300.0,
        couplings={("B0", "B1"): 0.7, ("B0", "B2"): 0.2, ("B1", "B2"): 0.5},
        regime="R1",
    )
    t_horizon = 4.0
    sim_coupled.advance(t_horizon)
    T_exact = np.array([sim_coupled.bodies[f"B{i}"].T for i in range(3)], dtype=np.float64)

    dts = [0.2, 0.05, 0.01, 0.002]
    rk4_errs = []
    for dt in dts:
        T_rk4 = independent_rk4_coupled_thermal(T0_vec, C_vec, g_vec, 300.0, K_mat, t_horizon, dt)
        rk4_errs.append(float(np.max(np.abs(T_rk4 - T_exact))))
    monotone = all(rk4_errs[i + 1] < rk4_errs[i] for i in range(len(rk4_errs) - 1))
    record(
        "coupled_dt_refinement_independent_rk4_oracle",
        monotone and rk4_errs[-1] < 1e-10,
        {"dts": dts, "max_abs_errors": rk4_errs, "monotone_convergence": monotone},
    )

    # 9. Deterministic replay & checkpoint parity (bit-for-bit hash match)
    sim_rep = Terra01Simulator(
        bodies=[
            ThermalBody("A", C=2.0, g=0.4, T=320.0, phase="solid", T_melt=350.0, latent_heat=10.0),
            ThermalBody("B", C=4.0, g=0.3, T=310.0),
        ],
        T_amb=300.0,
        couplings={("A", "B"): 0.5},
        regime="R3",
        noise_config=NoiseConfig(sensor_std=0.25, sensor_seed=777),
    )
    sim_rep.advance(1.0)
    ckpt = sim_rep.checkpoint()
    sim_rep.apply_pulse("A", 140.0)
    sim_rep.advance(2.5)
    hash_orig = sim_rep.state_hash()

    replayed = sim_rep.replay_from_genesis()
    hash_replay = replayed.state_hash()

    sim_rep.restore(ckpt, noise_mode="independent")
    sim_rep.apply_pulse("A", 140.0)
    sim_rep.advance(2.5)
    hash_restored = sim_rep.state_hash()
    record(
        "deterministic_replay_and_checkpoint_parity",
        hash_orig == hash_replay and hash_orig == hash_restored,
        {
            "hash_orig": hash_orig,
            "hash_replay": hash_replay,
            "hash_restored": hash_restored,
        },
    )

    # 10. Access-regime isolation (R0/R1/R2/R3) & separate noise streams (independent vs CRN)
    regime_checks = {}
    for reg in ("R0", "R1"):
        s = Terra01Simulator([ThermalBody("A", C=2.0, g=0.4, T=350.0)], regime=reg)
        try:
            s.apply_pulse("A", 10.0)
            regime_checks[f"{reg}_blocks_pulse"] = False
        except RegimeViolationError:
            regime_checks[f"{reg}_blocks_pulse"] = True

    s_r2 = Terra01Simulator([ThermalBody("A", C=2.0, g=0.4, T=350.0)], regime="R2")
    s_r2.apply_pulse("A", 10.0)
    regime_checks["R2_allows_pulse"] = True
    for op_name, fn in (
        ("R2_blocks_clone", lambda: s_r2.clone()),
        ("R2_blocks_checkpoint", lambda: s_r2.checkpoint()),
    ):
        try:
            fn()
            regime_checks[op_name] = False
        except RegimeViolationError:
            regime_checks[op_name] = True

    # R3 sensor stream separation: independent vs CRN, and physics invariance to observations
    s_r3 = Terra01Simulator(
        [ThermalBody("A", C=2.0, g=0.4, T=350.0)],
        regime="R3",
        noise_config=NoiseConfig(sensor_std=1.0, correlated_std=0.5, sensor_seed=4242),
    )
    h_before_obs = s_r3.state_hash()
    c_crn1 = s_r3.clone(noise_mode="common_random_numbers")
    c_crn2 = s_r3.clone(noise_mode="common_random_numbers")
    c_ind1 = s_r3.clone(noise_mode="independent")
    c_ind2 = s_r3.clone(noise_mode="independent")
    o_crn1 = c_crn1.observe()["readings"]["A"]["T_obs"]
    o_crn2 = c_crn2.observe()["readings"]["A"]["T_obs"]
    o_ind1 = c_ind1.observe()["readings"]["A"]["T_obs"]
    o_ind2 = c_ind2.observe()["readings"]["A"]["T_obs"]
    h_after_obs = s_r3.state_hash()

    regime_checks["R3_crn_exact_match"] = abs(o_crn1 - o_crn2) < 1e-15
    regime_checks["R3_independent_differs"] = abs(o_ind1 - o_ind2) > 1e-6
    regime_checks["sensor_obs_physics_invariant"] = h_before_obs == h_after_obs

    record(
        "access_regime_isolation_and_noise_streams",
        all(regime_checks.values()),
        regime_checks,
    )

    ledger.check_guards("c01_00_complete")
    all_passed = all(c["passed"] for c in controls)

    receipt = {
        "campaign": "LG-C01",
        "camp": "C01-00",
        "status": "PASS" if all_passed else "HOLD_FAILED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "controls_total": len(controls),
        "controls_passed": sum(1 for c in controls if c["passed"]),
        "controls": controls,
        "resource_ledger": ledger.to_dict(),
    }

    out_dir = ROOT / "results"
    out_dir.mkdir(parents=True, exist_ok=True)
    out_path = out_dir / "c01_00_receipt.json"
    out_path.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    return receipt


if __name__ == "__main__":
    rec = run_all_controls()
    print(f"C01-00 Gate Status: {rec['status']} ({rec['controls_passed']}/{rec['controls_total']} controls passed)")
    for c in rec["controls"]:
        mark = "PASS" if c["passed"] else "FAIL"
        print(f"  [{mark}] {c['control']}")
    if rec["status"] != "PASS":
        sys.exit(1)
