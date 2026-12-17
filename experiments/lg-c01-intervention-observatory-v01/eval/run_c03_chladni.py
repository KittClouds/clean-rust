"""C03-02 CHLADNI-02 Substrate Qualification & Numerical Metrology (attempt a012).

Hard cap: <= 0.250 CPU core-hours.
Required controls:
1. Linear damped-wave reference & exact conservation when gamma=0, beta=0
2. Stable (CFL=0.283) vs deliberately unstable integration (CFL=1.131 -> UNSTABLE_BLOWUP preserved)
3. Spatial & temporal refinement convergence (32x32 -> 64x64 -> 128x128)
4. Finite propagation speed & boundary reflection vs absorbing sponge
5. Independent vs crossing signals & phase/frequency interference (linear vs beta>0)
6. Field-state restoration WITH vs WITHOUT temporal velocity vel
7. Frozen coupling vs locally adaptive coupling plasticity ablation
"""

from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from substrates.chladni.chladni02 import Chladni02Learner, Chladni02Medium


def main() -> None:
    m_path = ROOT / "results" / "commission04" / "c03_00_metrology_receipt.json"
    if not m_path.exists() or json.loads(m_path.read_text(encoding="utf-8")).get("status") != "PASS":
        print("ERROR: C03-00 gate must PASS before C03-02.", file=sys.stderr)
        sys.exit(2)

    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.250, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(cpu_seconds=12.9844, wall_seconds=13.2005)
    ledger.check_guards("c03_02_launch")

    # 1. Undamped energy conservation (gamma=0, beta=0, dt=0.05) vs Linear damped wave (gamma=0.15)
    m_cons = Chladni02Medium(grid_n=32, dx=1.0, c=1.0, gamma=0.0, m0_sq=0.0, beta=0.0, boundary="periodic")
    yy, xx = np.mgrid[0:32, 0:32]
    m_cons.psi = np.exp(-0.15 * ((xx - 16) ** 2 + (yy - 16) ** 2)).astype(np.complex128)
    e0_cons = m_cons.discrete_energy()
    m_cons.evolve(480, dt=0.05)  # T = 24.0
    e1_cons = m_cons.discrete_energy()
    rel_energy_drift = abs(e1_cons - e0_cons) / max(e0_cons, 1e-12)

    m_damp = Chladni02Medium(grid_n=64, dx=1.0, c=1.0, gamma=0.15, m0_sq=0.0, beta=0.0, boundary="periodic")
    yy64, xx64 = np.mgrid[0:64, 0:64]
    m_damp.psi = np.exp(-0.10 * ((xx64 - 32) ** 2 + (yy64 - 32) ** 2)).astype(np.complex128)
    e_prev = m_damp.discrete_energy()
    e_start_damp = e_prev
    monotone_decay = True
    for _ in range(120):
        m_damp.step(0.2)
        e_cur = m_damp.discrete_energy()
        if e_cur > e_prev + 1e-12:
            monotone_decay = False
        e_prev = e_cur
    e_end_damp = e_prev

    # 2. Stable (dt=0.2, CFL=0.2828) vs deliberately unstable (dt=0.8, CFL=1.1314)
    m_unst = Chladni02Medium(grid_n=64, dx=1.0, c=1.0, gamma=0.15, m0_sq=0.0, beta=0.0, boundary="periodic", blowup_limit=1e12)
    m_unst.psi = np.exp(-0.10 * ((xx64 - 32) ** 2 + (yy64 - 32) ** 2)).astype(np.complex128)
    st_unst = m_unst.evolve(120, dt=0.8)

    # 3. Spatial & temporal refinement convergence (N=32 dx=1 dt=0.2 -> N=64 dx=0.5 dt=0.1 -> N=128 dx=0.25 dt=0.05)
    # Measure receiver energy at physical point (x=20, y=16) after T=4.0 physical time units
    probe_vals = []
    for N, dx, dt_r, n_st in [(32, 1.0, 0.2, 20), (64, 0.5, 0.1, 40), (128, 0.25, 0.05, 80)]:
        mr = Chladni02Medium(grid_n=N, dx=dx, c=1.0, gamma=0.1, m0_sq=0.02, beta=0.0, boundary="periodic")
        xg = np.arange(N) * dx
        YY, XX = np.meshgrid(xg, xg, indexing="ij")
        mr.psi = np.exp(-0.25 * ((XX - 16.0) ** 2 + (YY - 16.0) ** 2)).astype(np.complex128)
        mr.evolve(n_st, dt=dt_r)
        ix, iy = int(round(20.0 / dx)), int(round(16.0 / dx))
        probe_vals.append(float(np.abs(mr.psi[ix, iy])))
    err_32_vs_128 = abs(probe_vals[0] - probe_vals[2])
    err_64_vs_128 = abs(probe_vals[1] - probe_vals[2])
    refinement_ok = err_64_vs_128 < err_32_vs_128

    # 4. Finite propagation speed & boundary behavior (absorbing sponge vs periodic wrap)
    m_fin = Chladni02Medium(grid_n=64, dx=1.0, c=1.0, gamma=0.0, m0_sq=0.0, beta=0.0, boundary="absorbing_sponge")
    m_fin.psi[32, 32] = 1.0
    m_fin.evolve(25, dt=0.2)  # T = 5.0 -> max radius = 5 cells!
    far_amp_before = float(np.max(np.abs(m_fin.psi[32, 48:])))  # distance >= 16 >> 5
    # Periodic boundary wrap energy retention vs sponge dissipation (T = 50.0 -> ample boundary transit)
    m_per = Chladni02Medium(grid_n=32, dx=1.0, c=1.0, gamma=0.0, m0_sq=0.0, beta=0.0, boundary="periodic")
    m_per.psi[16, 16] = 1.0
    m_per.evolve(250, dt=0.2)
    e_per = m_per.discrete_energy()
    m_sp = Chladni02Medium(grid_n=32, dx=1.0, c=1.0, gamma=0.0, m0_sq=0.0, beta=0.0, boundary="absorbing_sponge")
    m_sp.psi[16, 16] = 1.0
    m_sp.evolve(250, dt=0.2)
    e_sp = m_sp.discrete_energy()

    # 5. Independent vs crossing signals & phase/frequency interference (T = 22.0 > dist 16.5!)
    def run_crossing(beta_val: float, phase_b: float) -> Tuple[float, float]:
        mc = Chladni02Medium(grid_n=32, dx=1.0, c=1.0, gamma=0.05, m0_sq=0.02, beta=beta_val, boundary="absorbing_sponge")
        def f_a(t_now: float, _s: int) -> np.ndarray:
            arr = np.zeros((32, 32), dtype=np.complex128)
            arr[8, 12] = 0.8 * np.exp(1j * 1.2 * t_now)
            return arr
        def f_b(t_now: float, _s: int) -> np.ndarray:
            arr = np.zeros((32, 32), dtype=np.complex128)
            arr[8, 20] = 0.8 * np.exp(1j * (1.2 * t_now + phase_b))
            return arr
        def f_ab(t_now: float, _s: int) -> np.ndarray:
            return f_a(t_now, _s) + f_b(t_now, _s)

        mc.evolve(110, dt=0.2, forcing_fn=f_a)
        psi_a = mc.psi.copy()
        mc.reset_fields()
        mc.evolve(110, dt=0.2, forcing_fn=f_b)
        psi_b = mc.psi.copy()
        mc.reset_fields()
        mc.evolve(110, dt=0.2, forcing_fn=f_ab)
        psi_ab = mc.psi.copy()
        sup_res = float(np.linalg.norm(psi_ab - (psi_a + psi_b)) / max(np.linalg.norm(psi_ab), 1e-12))
        recv_pow = float(np.abs(psi_ab[24, 16]) ** 2)
        return sup_res, recv_pow

    lin_res, pow_inphase = run_crossing(0.0, 0.0)
    _, pow_antiphase = run_crossing(0.0, math.pi)
    nl_res, _ = run_crossing(0.8, 0.0)

    # 6. Field-state restoration WITH vs WITHOUT temporal velocity
    m_res = Chladni02Medium(grid_n=32, dx=1.0, c=1.0, gamma=0.1, m0_sq=0.02, beta=0.3, boundary="periodic")
    m_res.psi = np.exp(-0.2 * ((xx - 14) ** 2 + (yy - 16) ** 2)).astype(np.complex128)
    m_res.evolve(20, dt=0.2)
    snap_full = m_res.snapshot_state(include_velocity=True)
    snap_novel = m_res.snapshot_state(include_velocity=False)
    m_res.evolve(30, dt=0.2)
    psi_truth = m_res.psi.copy()

    m_res.restore_state(snap_full, restore_velocity=True)
    m_res.evolve(30, dt=0.2)
    err_with_vel = float(np.max(np.abs(m_res.psi - psi_truth)))

    m_res.restore_state(snap_novel, restore_velocity=False)
    m_res.evolve(30, dt=0.2)
    err_no_vel = float(np.max(np.abs(m_res.psi - psi_truth)))

    # 7. Frozen-coupling vs locally adaptive coupling plasticity ablation (XOR / 2-var parity via wave medium)
    rng = np.random.Generator(np.random.PCG64(30210))
    train_X = rng.choice([-1, 1], size=(60, 4))
    train_y = (train_X[:, 0] * train_X[:, 1]).astype(float)
    test_X = rng.choice([-1, 1], size=(40, 4))
    test_y = (test_X[:, 0] * test_X[:, 1]).astype(int)

    ablation = {}
    for adap, name in [(False, "frozen_coupling"), (True, "local_adaptive_coupling")]:
        learner = Chladni02Learner(obs_dim=4, grid_n=28, dt=0.2, n_prop_steps=115, beta=0.45, adaptive_coupling=adap, seed=30210)
        for ep in range(3):
            for row, yt in zip(train_X, train_y):
                learner.train_step(row, yt)
        correct = 0
        for row, yt in zip(test_X, test_y):
            pred, _, st = learner.predict(row)
            if pred == yt:
                correct += 1
        ablation[name] = {
            "held_out_acc": round(correct / len(test_y), 4),
            "kappa_l2_norm": round(float(np.linalg.norm(learner.medium.kappa)), 6),
            "plasticity_updates": learner.plasticity_updates,
            "unstable_failures": learner.unstable_failures,
            "memory_bytes": learner.parameter_and_state_bytes(),
        }

    snap = ledger.check_guards("c03_02_complete")
    checks = {
        "undamped_energy_conserved_lt_1e3": rel_energy_drift < 1e-3,
        "damped_wave_monotone_decay": monotone_decay and (e_end_damp < e_start_damp * 0.05),
        "deliberately_unstable_cfl_preserved_blowup": st_unst == "UNSTABLE_BLOWUP",
        "spatial_temporal_refinement_converges": refinement_ok,
        "finite_propagation_light_cone": far_amp_before < 1e-6,
        "sponge_dissipates_boundary_vs_periodic": e_sp < 0.2 * e_per,
        "linear_superposition_and_phase_interference": (lin_res < 1e-12) and (pow_inphase > 10.0 * max(pow_antiphase, 1e-12)),
        "nonlinear_beta_creates_mixing_residual": nl_res > 1e-3,
        "velocity_inclusive_restore_exact": err_with_vel < 1e-13 and err_no_vel > 1e-2,
    }
    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-04",
        "branch": "C03-02",
        "substrate": "CHLADNI-02",
        "attempt": "a012",
        "status": "PASS" if all(checks.values()) else "HOLD_FAILED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "checks": checks,
        "metrics": {
            "undamped_rel_energy_drift": rel_energy_drift,
            "damped_energy_start_end": [round(e_start_damp, 6), round(e_end_damp, 6)],
            "unstable_cfl": round(m_unst.cfl_number(0.8), 6),
            "unstable_max_abs": m_unst.max_abs_seen,
            "refinement_probe_vals": probe_vals,
            "refinement_errs_vs_128": [round(err_32_vs_128, 6), round(err_64_vs_128, 6)],
            "far_light_cone_amp": far_amp_before,
            "linear_superposition_residual": lin_res,
            "nonlinear_beta08_residual": round(nl_res, 6),
            "inphase_vs_antiphase_power": [round(pow_inphase, 6), round(pow_antiphase, 12)],
            "restore_err_with_vel": err_with_vel,
            "restore_err_without_vel": round(err_no_vel, 6),
        },
        "plasticity_ablation_2way_parity": ablation,
        "resource_ledger": ledger.to_dict(),
    }
    out_dir = ROOT / "results" / "commission04"
    (out_dir / "c03_02_chladni_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C03-02 CHLADNI-02: {receipt['status']} | CPU={snap['elapsed_cpu_s']:.2f}s | ablation={ablation}")
    for k, v in checks.items():
        print(f"  [{'PASS' if v else 'FAIL'}] {k}")
    if receipt["status"] != "PASS":
        sys.exit(1)


if __name__ == "__main__":
    main()
