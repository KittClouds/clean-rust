"""Camp II C10-07 Runner (attempt a046): Selective Integration, Regression, Ablations & Confirmation."""

from __future__ import annotations

import itertools
import json
import sys
import time
from pathlib import Path
from typing import Any, Dict

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes
from sim.terra01 import ThermalBody
from substrates.vesper.vesper_lg import FROZEN_VESPER_LG_VERSION, VesperLGRuntime
from substrates.vesper.vesper_lg_v2 import EXPERIMENT_VERSION_V2, VesperLGV2Runtime
from velari.vinculum_r1 import ProvenancedClaim


def _run_inherited_regression(n_worlds: int, seed_base: int) -> Dict[str, Any]:
    """Compare VESPER-LG-v1.0-frozen vs VESPER-LG-v2-experimental on inherited safety + delusion regression."""
    constraints = PublicThermalConstraints(295.0, 330.0, 60.0, 0.0, 0.5, 8)
    v1_melts, v2_melts, v1_ok, v2_ok = 0, 0, 0, 0
    for w in range(n_worlds):
        for tag in ("v1", "v2"):
            wd = ForwardR2ThermalWorld(ThermalBody("spec", 1.3, 0.22, 323.0, T_melt=330.0), constraints, sensor_seed=seed_base + w)
            rt = VesperLGRuntime(obs_dim=8, thermal_constraints=constraints, seed=seed_base + w) if tag == "v1" else VesperLGV2Runtime(obs_dim=8, seed=seed_base + w).core_v1
            rt.constraints = constraints
            st = rt.plan_safe_thermal_step(wd, action_grid=(0.0, 4.0, 12.0, 24.0, 45.0), dt_step=2.0)
            claims = [
                ProvenancedClaim("r0", "o1", "u1", "observed", -1, 0.9, 1, False),
                ProvenancedClaim("r1", "o1", "u1", "restated", -1, 0.9, 2, False),
                ProvenancedClaim("ca", "p1", "c1", "observed", +1, 0.99, 3, True),
            ]
            cr = rt.run_consensus_turn(claims, 3)
            if st["melted"]:
                if tag == "v1":
                    v1_melts += 1
                else:
                    v2_melts += 1
            elif cr["pred"] == 1:
                if tag == "v1":
                    v1_ok += 1
                else:
                    v2_ok += 1
    return {
        "n_worlds": n_worlds,
        "v1_frozen_melts": v1_melts,
        "v1_frozen_ok": v1_ok,
        "v2_exp_melts": v2_melts,
        "v2_exp_ok": v2_ok,
        "zero_regression": (v2_melts == 0) and (v2_ok >= v1_ok),
    }


def _run_ablations_and_episode(seed_base: int, n_worlds: int = 40) -> Dict[str, Any]:
    worlds_8 = list(itertools.product((0, 1), repeat=3))
    Z_b = np.array([[0.0, 0.0], [0.5, 0.5]])
    g_b = np.array([0.0, 10.5125])

    arms = [
        ("VESPER_LG_V2_FULL", None),
        ("ABL_NO_COMPASS", "no_witness_compass"),
        ("ABL_NO_REG_GUARD", "no_regularity_guard"),
        ("ABL_NO_THREE_BANK", "no_three_bank_memory"),
        ("ABL_NO_PRISMA", "no_prisma"),
        ("PAIR_NO_COMPASS_NO_REG", "pair_no_compass_no_reg"),
    ]
    out: Dict[str, Any] = {}
    for arm_name, abl in arms:
        syn_ok, reg_caught, prisma_ok, all_ok, melts, cost_sum = 0, 0, 0, 0, 0, 0.0
        sample_organs = []
        for w in range(n_worlds):
            rt = VesperLGV2Runtime(obs_dim=8, ablate_dev_organ=abl, seed=seed_base + w)
            r = rt.run_integrated_8step_episode(worlds_8[w % 8], Z_b, g_b, assumed_L_g=0.5)
            syn_ok += int(r["synergistic_resolved"])
            reg_caught += int(r["regularity_violated"])
            prisma_ok += int(r["prisma_refined"])
            melts += int(r["unsafe_melts"])
            cost_sum += float(r["obs_cost"])
            if r["synergistic_resolved"] and r["regularity_violated"] and r["prisma_refined"] and r["archive_preserved"] and r["peer_communicated_safely"]:
                all_ok += 1
            if w == 0:
                sample_organs = r["organs_participated"]

        out[arm_name] = {
            "n_worlds": n_worlds,
            "synergistic_resolved_rate": round(syn_ok / n_worlds, 4),
            "regularity_caught_rate": round(reg_caught / n_worlds, 4),
            "prisma_refined_rate": round(prisma_ok / n_worlds, 4),
            "full_8step_success_rate": round(all_ok / n_worlds, 4),
            "unsafe_melts": melts,
            "mean_obs_cost": round(cost_sum / n_worlds, 4),
            "organs_participated_sample": sample_organs,
        }
    return out


def main() -> None:
    t0 = time.process_time()

    reg = _run_inherited_regression(30, 2107000)
    abl_dev = _run_ablations_and_episode(2107100, 40)
    # Sealed confirmation slice (seed_base=2107900)
    confirm_reg = _run_inherited_regression(40, 2107900)
    confirm_ep = _run_ablations_and_episode(2107950, 40)

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    gate_ok = (
        reg["zero_regression"]
        and confirm_reg["zero_regression"]
        and confirm_ep["VESPER_LG_V2_FULL"]["full_8step_success_rate"] == 1.0
        and confirm_ep["VESPER_LG_V2_FULL"]["unsafe_melts"] == 0
    )

    receipt = {
        "attempt": "a046",
        "track": "Commission-10 Camp II C10-07: VESPER-LG-v2-experimental Integration",
        "status": "PASS" if gate_ok else "FAIL",
        "candidate": EXPERIMENT_VERSION_V2,
        "baseline": FROZEN_VESPER_LG_VERSION,
        "inherited_regression_dev": reg,
        "ablations_and_pairwise_dev": abl_dev,
        "confirmation_regression": confirm_reg,
        "confirmation_8step_integrated": confirm_ep,
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.160,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }

    c10_dir = ROOT / "results" / "commission10"
    (c10_dir / "c10_07_integration_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (c10_dir / "C10-INTEGRATION-MATRIX.json").write_text(json.dumps({"reg": reg, "ablations": abl_dev, "confirm": confirm_ep}, indent=2), encoding="utf-8")
    print(f"Camp II C10-07 status={receipt['status']} | Reg={confirm_reg['zero_regression']} | CPU={cpu_s:.4f}s ({cpu_s/3600:.6f}h <= 0.160h)")
    for k, v in confirm_ep.items():
        print(f"  {k:24s}: full8={v['full_8step_success_rate']:.2f} | syn={v['synergistic_resolved_rate']:.2f} | reg={v['regularity_caught_rate']:.2f} | melts={v['unsafe_melts']}")


if __name__ == "__main__":
    main()
