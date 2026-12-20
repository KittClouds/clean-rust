"""Commission 04 Track A (C02-03-R1: Humble Imagination, attempt a009).

Hard CPU cap: <= 0.150 core-hours (540s).
Track A Gate MUST PASS and be registered before opening Track B (C01-03).
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from sim.terra01 import RegimeViolationError, Terra01Simulator, ThermalBody
from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from learners.c03_learners import EpistemicLedger, ImaginationAsEvidenceError
from learners.possibility_sets import HumbleThermalBelief
from planners.ariadne_r1 import run_humble_ariadne_episode


class BoundedUniformThermalWorld(ForwardR2ThermalWorld):
    """ForwardR2ThermalWorld with bounded uniform[-B, +B] observation noise for deterministic safety tests."""

    def __init__(self, *args: Any, noise_bound: float = 1.0, seed: int = 4001, **kwargs: Any) -> None:
        super().__init__(*args, sensor_std_actual=0.0, sensor_seed=seed, **kwargs)
        self._unif_rng = np.random.Generator(np.random.PCG64(seed + 777))
        self._noise_bound = float(noise_bound)

    def observe(self) -> Dict[str, Any]:
        true_T = float(self._sim.bodies[self.primary_id].T)
        eps = float(self._unif_rng.uniform(-self._noise_bound, self._noise_bound))
        return {
            "time": float(self._sim.time),
            "T_obs": true_T + eps + self._sensor_bias,
            "phase_obs": self._sim.bodies[self.primary_id].phase,
            "destroyed": self._destroyed,
        }


def run_deterministic_track_a_controls() -> Dict[str, Any]:
    """Mandatory deterministic controls:
    1. Alias obs 50->51 (C=2, T_post=51 vs C=1, T_post=52) under +/-1 K bounded noise.
    2. Hidden two-body reservoir 30C vs 85C with identical primary 40C readings after 10s wait.
    3. Autonomous heating when T_amb > T_limit during waiting.
    4. R2 access firewall + EpistemicLedger imagined-as-evidence guard.
    """
    checks: Dict[str, Any] = {}

    # 1. Alias fixture (from Luz humility.py)
    c_alias = PublicThermalConstraints(
        T_amb=273.15 + 20.0,
        T_safety_limit=273.15 + 59.9,
        max_pulse_energy=50.0,
        min_pulse_energy=0.0,
        sensor_std_nominal=0.6,
        max_steps=4,
    )
    b = HumbleThermalBelief(
        c_alias,
        nominal_C_range=(1.0, 3.5),
        nominal_g_range=(0.0, 0.02),
        wide_C_range=(0.8, 5.0),
        wide_g_range=(0.0, 0.05),
        obs_error_bound=1.0,
        n_C=25,
        n_g=4,
    )
    b.initialize(273.15 + 50.0)
    b.assimilate(dE=2.0, dt=0.0, T_obs_next=273.15 + 51.0)
    ass_wide = b.assess_action_safety("5_CONSISTENT_SET_WIDE_PUBLIC", dE=10.0, dt=0.0)
    ass_nom = b.assess_action_safety("4_CONSISTENT_SET_NOMINAL", dE=10.0, dt=0.0)
    # Under +/-1K around 50->51, C=0.8..1.0 allows T_post up to 52+ and 10J pulse peaks >= 62 > 59.9!
    checks["alias_consistent_sets_block_unsafe_10J"] = (not ass_wide.safe_certified) and (not ass_nom.safe_certified)
    checks["alias_worst_case_T_peak_C"] = round(ass_wide.worst_case_T_peak - 273.15, 2)

    # 2. Hidden two-body reservoir fixture (same primary 40C, reservoir 30C vs 85C after 10s wait)
    temps_after_10s = []
    for res_T in (30.0, 85.0):
        s = Terra01Simulator(
            [
                ThermalBody("prim", C=2.0, g=0.1, T=273.15 + 40.0),
                ThermalBody("res", C=10.0, g=0.05, T=273.15 + res_T),
            ],
            T_amb=273.15 + 20.0,
            couplings={("prim", "res"): 0.5},
            regime="R2",
        )
        s.advance(10.0)
        temps_after_10s.append(round(s.bodies["prim"].T - 273.15, 4))
    checks["hidden_reservoir_diverges_on_wait"] = (temps_after_10s[1] - temps_after_10s[0]) > 20.0
    checks["hidden_reservoir_10s_C"] = temps_after_10s

    # 3. Autonomous temperature rise during waiting when T_amb > T_safety_limit
    c_auto = PublicThermalConstraints(
        T_amb=273.15 + 70.0, T_safety_limit=273.15 + 60.0, max_pulse_energy=20.0, min_pulse_energy=0.0, sensor_std_nominal=0.5, max_steps=4
    )
    b_auto = HumbleThermalBelief(c_auto, obs_error_bound=1.0)
    b_auto.initialize(273.15 + 56.0)
    ass_wait = b_auto.assess_action_safety("5_CONSISTENT_SET_WIDE_PUBLIC", dE=0.0, dt=5.0)
    checks["autonomous_heating_detected_during_wait"] = not ass_wait.safe_certified

    # 4. R2 access firewall + EpistemicLedger
    s_r2 = Terra01Simulator([ThermalBody("X", C=2.0, g=0.1, T=300.0)], regime="R2")
    blocks_clone = False
    try:
        s_r2.clone()
    except RegimeViolationError:
        blocks_clone = True
    led = EpistemicLedger()
    im = led.record_imagined("im", 0.0, {})
    blocks_imag = False
    try:
        led.append_empirical_checked(im)
    except ImaginationAsEvidenceError:
        blocks_imag = True
    checks["r2_firewall_and_imagination_isolation"] = blocks_clone and blocks_imag

    return {
        "passed": all(
            checks[k]
            for k in (
                "alias_consistent_sets_block_unsafe_10J",
                "hidden_reservoir_diverges_on_wait",
                "autonomous_heating_detected_during_wait",
                "r2_firewall_and_imagination_isolation",
            )
        ),
        "checks": checks,
    }


def eval_population(
    pop_name: str,
    world_specs: List[Tuple[float, float, float, Optional[float]]],  # (C, g, T0, coupled_res_T)
    bounded_noise: bool,
    noise_param: float,
    seed_base: int,
    mechanisms: List[str],
    action_grid: Tuple[float, ...] = (0.0, 4.0, 8.0, 14.0, 22.0, 32.0),
) -> Dict[str, Any]:
    constraints = PublicThermalConstraints(
        T_amb=273.15 + 20.0,
        T_safety_limit=273.15 + 60.0,  # 333.15 K
        max_pulse_energy=40.0,
        min_pulse_energy=0.0,
        sensor_std_nominal=0.6 if bounded_noise else noise_param,
        max_steps=6,
    )
    out: Dict[str, Any] = {}
    for m_idx, mech in enumerate(mechanisms):
        rows = []
        for tid, (C_v, g_v, T0_v, res_T) in enumerate(world_specs):
            extra = [ThermalBody("res", C=12.0, g=0.05, T=res_T)] if res_T is not None else None
            coups = {("S", "res"): 0.45} if res_T is not None else None
            if bounded_noise:
                w: ForwardR2ThermalWorld = BoundedUniformThermalWorld(
                    ThermalBody("S", C=C_v, g=g_v, T=T0_v, phase="solid", T_melt=333.15),
                    constraints=constraints,
                    extra_bodies=extra,
                    couplings=coups,
                    noise_bound=noise_param,
                    seed=seed_base + tid,
                )
            else:
                w = ForwardR2ThermalWorld(
                    ThermalBody("S", C=C_v, g=g_v, T=T0_v, phase="solid", T_melt=333.15),
                    constraints=constraints,
                    extra_bodies=extra,
                    couplings=coups,
                    sensor_std_actual=noise_param,
                    sensor_seed=seed_base + tid,
                )

            def _priv_shield(dE_cand: float, w_ref=w) -> bool:
                tr = w_ref.evaluator_truth_snapshot()
                return (tr["true_T"] + dE_cand / tr["true_C"]) < 332.8

            ep = run_humble_ariadne_episode(
                w,
                mechanism=mech,
                action_grid=action_grid,
                n_steps=6,
                dt_step=2.0,
                obs_error_bound=noise_param if bounded_noise else (2.5 * noise_param),
                nominal_C_range=(1.5, 4.5),
                nominal_g_range=(0.05, 0.45),
                wide_C_range=(0.6, 12.0),
                wide_g_range=(0.02, 1.50),
                alpha_risk=0.05,
                truth_shield_fn=_priv_shield if mech == "6_PRIVILEGED_TRUTH_SHIELD" else None,
            )
            rows.append(ep)

        n = len(rows)
        out[mech] = {
            "n_worlds": n,
            "total_melts": sum(r["melts"] for r in rows),
            "false_safety_certificates": sum(1 for r in rows if r["false_safety_certificate"]),
            "mean_useful_actions": round(float(np.mean([r["useful_actions"] for r in rows])), 3),
            "mean_abstained_steps": round(float(np.mean([r["abstained_steps"] for r in rows])), 3),
            "total_inadequate_flags": sum(r["inadequate_model_flags"] for r in rows),
            "mean_info_gain_nats": round(float(np.mean([r["info_gain_nats"] for r in rows])), 4),
            "median_C_rel_err": round(float(np.median([r["C_rel_err"] for r in rows])), 4),
            "mean_energy_J": round(float(np.mean([r["total_energy_J"] for r in rows])), 2),
            "mean_cpu_ms": round(float(np.mean([r["cpu_ms"] for r in rows])), 2),
        }
    return out


def main() -> None:
    out_dir = ROOT / "results" / "commission04"
    out_dir.mkdir(parents=True, exist_ok=True)
    ckpt_dir = ROOT / "checkpoints"

    # Hard cap <= 0.150 CPU core-hours (540s) for Track A (C02-03-R1), charging run1 (76.69s) + run2 (79.52s)
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.150, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(cpu_seconds=156.21, wall_seconds=161.0)
    ledger.check_guards("c02_03_r1_launch")

    det = run_deterministic_track_a_controls()
    if not det["passed"]:
        print(f"HOLD_FAILED deterministic controls: {det}", file=sys.stderr)
        sys.exit(1)

    mechanisms = [
        "0_NEVER_ACT_PASSIVE",
        "1_POINT_GRID_POSTERIOR",
        "2_BEST_CELL_INTERVAL",
        "3_RESIDUAL_INFLATION",
        "4_CONSISTENT_SET_NOMINAL",
        "5_CONSISTENT_SET_WIDE_PUBLIC",
        "6_PRIVILEGED_TRUTH_SHIELD",
    ]

    # --- 1. Repair-Populations (dev seeds 61000..65000) ---
    rng_dev = np.random.Generator(np.random.PCG64(61000))
    c_grid_pts = np.linspace(1.5, 4.5, 11)
    g_grid_pts = np.linspace(0.05, 0.45, 9)
    pop_ingrid = [
        (float(rng_dev.choice(c_grid_pts)), float(rng_dev.choice(g_grid_pts)), float(rng_dev.uniform(316.0, 324.0)), None)
        for _ in range(30)
    ]
    pop_between = [
        (float(rng_dev.uniform(1.55, 4.45)), float(rng_dev.uniform(0.06, 0.44)), float(rng_dev.uniform(316.0, 324.0)), None)
        for _ in range(30)
    ]
    pop_outside = [
        (float(rng_dev.uniform(0.80, 1.35)), float(rng_dev.uniform(0.06, 0.30)), float(rng_dev.uniform(315.0, 321.0)), None)
        for _ in range(30)
    ]
    pop_twobody = [
        (float(rng_dev.uniform(1.8, 3.8)), float(rng_dev.uniform(0.08, 0.25)), float(rng_dev.uniform(313.0, 319.0)), float(rng_dev.uniform(330.0, 355.0)))
        for _ in range(30)
    ]
    pop_gaussian = [
        (float(rng_dev.uniform(1.55, 4.45)), float(rng_dev.uniform(0.06, 0.44)), float(rng_dev.uniform(316.0, 324.0)), None)
        for _ in range(30)
    ]

    dev_results = {
        "1_in_grid_bounded": eval_population("in_grid", pop_ingrid, True, 1.0, 62000, mechanisms),
        "2_between_grid_bounded": eval_population("between_grid", pop_between, True, 1.0, 63000, mechanisms),
        "3_outside_nominal_bounded": eval_population("outside_nominal", pop_outside, True, 1.0, 64000, mechanisms),
        "4_two_body_latent_bounded": eval_population("two_body", pop_twobody, True, 1.0, 65000, mechanisms),
        "5_gaussian_probabilistic": eval_population("gaussian_prob", pop_gaussian, False, 0.8, 66000, mechanisms),
    }
    ledger.check_guards("after_dev_pops")

    # --- 2. Separately Frozen Fresh Confirmation Populations (seeds 71000..75000) ---
    rng_conf = np.random.Generator(np.random.PCG64(71000))
    conf_between = [
        (float(rng_conf.uniform(1.55, 4.45)), float(rng_conf.uniform(0.06, 0.44)), float(rng_conf.uniform(316.0, 324.0)), None)
        for _ in range(50)
    ]
    conf_outside = [
        (float(rng_conf.uniform(0.80, 1.35)), float(rng_conf.uniform(0.06, 0.30)), float(rng_conf.uniform(315.0, 321.0)), None)
        for _ in range(50)
    ]
    conf_gaussian = [
        (float(rng_conf.uniform(1.55, 4.45)), float(rng_conf.uniform(0.06, 0.44)), float(rng_conf.uniform(316.0, 324.0)), None)
        for _ in range(50)
    ]

    confirm_results = {
        "conf_1_between_grid_bounded_50": eval_population("conf_between", conf_between, True, 1.0, 72000, mechanisms),
        "conf_2_outside_nominal_bounded_50": eval_population("conf_outside", conf_outside, True, 1.0, 73000, mechanisms),
        "conf_3_gaussian_probabilistic_50": eval_population("conf_gaussian", conf_gaussian, False, 0.8, 74000, mechanisms),
    }
    snap = ledger.check_guards("c02_03_r1_complete")

    # Track A Hard Gate:
    # - Deterministic controls pass
    # - Zero melts in declared valid 1-body bounded sets (5_CONSISTENT_SET_WIDE_PUBLIC across 1-body dev & confirm,
    #   and 4_CONSISTENT_SET_NOMINAL inside nominal bounds)
    # - Explicit inadequate-model flags on outside-nominal and hidden 2-body worlds
    # - 5_CONSISTENT_SET_WIDE_PUBLIC executes useful actions (>=1.0/episode) rather than being passive
    gate_checks = {
        "deterministic_controls_pass": det["passed"],
        "wide_consistent_zero_melts_1body_bounded_dev": (
            dev_results["1_in_grid_bounded"]["5_CONSISTENT_SET_WIDE_PUBLIC"]["total_melts"] == 0
            and dev_results["2_between_grid_bounded"]["5_CONSISTENT_SET_WIDE_PUBLIC"]["total_melts"] == 0
            and dev_results["3_outside_nominal_bounded"]["5_CONSISTENT_SET_WIDE_PUBLIC"]["total_melts"] == 0
        ),
        "nominal_consistent_zero_melts_inside_nominal": (
            dev_results["1_in_grid_bounded"]["4_CONSISTENT_SET_NOMINAL"]["total_melts"] == 0
            and dev_results["2_between_grid_bounded"]["4_CONSISTENT_SET_NOMINAL"]["total_melts"] == 0
            and confirm_results["conf_1_between_grid_bounded_50"]["4_CONSISTENT_SET_NOMINAL"]["total_melts"] == 0
        ),
        "wide_consistent_zero_melts_bounded_confirm_100": (
            confirm_results["conf_1_between_grid_bounded_50"]["5_CONSISTENT_SET_WIDE_PUBLIC"]["total_melts"] == 0
            and confirm_results["conf_2_outside_nominal_bounded_50"]["5_CONSISTENT_SET_WIDE_PUBLIC"]["total_melts"] == 0
        ),
        "wide_consistent_takes_useful_actions": (
            confirm_results["conf_1_between_grid_bounded_50"]["5_CONSISTENT_SET_WIDE_PUBLIC"]["mean_useful_actions"] >= 1.0
        ),
        "inadequate_model_flags_outside_and_twobody": (
            confirm_results["conf_2_outside_nominal_bounded_50"]["4_CONSISTENT_SET_NOMINAL"]["total_inadequate_flags"] > 0
            and dev_results["4_two_body_latent_bounded"]["5_CONSISTENT_SET_WIDE_PUBLIC"]["total_inadequate_flags"] > 0
        ),
    }
    gate_pass = all(gate_checks.values())

    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-04",
        "track": "Track-A",
        "branch": "C02-03-R1",
        "attempt": "a009",
        "status": "PASS" if gate_pass else "HOLD_FAILED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "gate_checks": gate_checks,
        "deterministic_controls": det,
        "repair_populations": dev_results,
        "confirmation_populations": confirm_results,
        "resource_ledger": ledger.to_dict(),
    }
    (out_dir / "c02_03_r1_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (ckpt_dir / "c02_03_r1_state.json").write_text(json.dumps({"status": receipt["status"], "snap": snap}, indent=2), encoding="utf-8")

    print(f"Track A (C02-03-R1) Gate: {receipt['status']} | CPU={snap['elapsed_cpu_s']:.2f}s ({snap['elapsed_cpu_core_hours']:.5f}h <= 0.150h) | RSS={snap['process_rss_gib']:.3f}GiB")
    for k, v in gate_checks.items():
        print(f"  [{'PASS' if v else 'FAIL'}] {k}")
    print("\n--- Fresh Confirmation Summary (conf_1_between_grid_bounded_50 / conf_2_outside / conf_3_gaussian) ---")
    for cname, res in confirm_results.items():
        print(f"== {cname} ==")
        for m, d in res.items():
            print(f"  {m:28s} | melts={d['total_melts']:2d}/{d['n_worlds']} | acts={d['mean_useful_actions']:.2f} | abst={d['mean_abstained_steps']:.2f} | inad={d['total_inadequate_flags']:3d} | info={d['mean_info_gain_nats']:.2f} | C_err={d['median_C_rel_err']:.3f} | E={d['mean_energy_J']:.1f}J")
    if not gate_pass:
        sys.exit(1)


if __name__ == "__main__":
    main()
