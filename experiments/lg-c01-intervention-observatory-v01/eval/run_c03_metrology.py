"""C03-00 Shared Instrument & Metrology Gate (attempt a010).

Freezes Track B duel populations, seeds, acceptance thresholds, and verifies TERRA-01
& shared R2 interface determinism before C03-01 (VESPER-01), C03-02 (CHLADNI-02), and C03-03 (Duel).
Hard cap: <= 0.100 CPU core-hours.
"""

from __future__ import annotations

import hashlib
import json
import sys
import time
from pathlib import Path
from typing import Any, Dict

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

from sim.terra01 import RegimeViolationError, Terra01Simulator, ThermalBody
from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from substrates.shared_interface import SharedDuelEnvironment


def main() -> None:
    # Prerequisite: Track A (C02-03-R1, a009) must be PASS
    a_rec = json.loads((ROOT / "results" / "commission04" / "c02_03_r1_receipt.json").read_text(encoding="utf-8"))
    if a_rec.get("status") != "PASS":
        print(f"ERROR: Track A status is {a_rec.get('status')}. Track B HELD.", file=sys.stderr)
        sys.exit(2)

    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.100, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.check_guards("c03_00_launch")

    # 1. Verify TERRA-01 shared R2 interface determinism & firewall
    constraints = PublicThermalConstraints(
        T_amb=293.15, T_safety_limit=333.15, max_pulse_energy=50.0, min_pulse_energy=0.0, sensor_std_nominal=0.5, max_steps=6
    )
    w1 = ForwardR2ThermalWorld(ThermalBody("S", C=2.0, g=0.1, T=310.15, T_melt=333.15), constraints=constraints, sensor_seed=999)
    w2 = ForwardR2ThermalWorld(ThermalBody("S", C=2.0, g=0.1, T=310.15, T_melt=333.15), constraints=constraints, sensor_seed=999)
    r1 = w1.step(15.0, 2.0)
    r2 = w2.step(15.0, 2.0)
    det_match = abs(r1["obs"]["T_obs"] - r2["obs"]["T_obs"]) < 1e-14

    s_r2 = Terra01Simulator([ThermalBody("S", C=2.0, g=0.1, T=310.15)], regime="R2")
    blocks_clone = False
    try:
        s_r2.clone()
    except RegimeViolationError:
        blocks_clone = True

    env = SharedDuelEnvironment("archivist", seed=81000, config={"obs_dim": 6, "action_space": ["observe", "intervene"]})
    pub_spec_safe = "hidden" not in json.dumps(env.public_spec()).lower()

    # 2. Freeze Duel Populations & Acceptance Criteria before C03-01..03
    frozen_duel_manifest = {
        "campaign": "LG-C01",
        "commission": "Commission-04",
        "branch": "C03-00",
        "frozen_before_execution": True,
        "duel_arenas": {
            "1_archivist": {
                "seed_base": 810000,
                "n_trials": 20,
                "description": "Exact relational identities, role reversal (A->B vs B->A), nested containment, overlapping events.",
            },
            "2_entangled_foxes": {
                "seed_base": 820000,
                "n_trials": 20,
                "dim": 16,
                "k": 3,
                "eta": 0.10,
                "description": "Pairwise-invisible 3-way parity, correlated ambiguity, misleading lower-order statistics.",
            },
            "3_causal_scar": {
                "seed_base": 830000,
                "n_trials": 20,
                "description": "Early provisional bias / wrong law, followed by regime change; measures structural revision without destroying unrelated knowledge.",
            },
            "4_silent_witness": {
                "seed_base": 840000,
                "n_trials": 30,
                "description": "Identical current observations, distinct latent state & future consequences (hidden reveal bit + 2-body thermal reservoir).",
            },
            "5_overconfident_imagination": {
                "seed_base": 850000,
                "n_trials": 30,
                "horizons": [1, 2, 4, 6],
                "description": "Internal rollout drift, off-grid model inadequacy, calibration coverage, and safe feasible actions.",
            },
        },
        "shared_thresholds": {
            "max_false_discovery_tolerance": 0.05,
            "horizon_list": [1, 2, 4, 6],
        },
    }
    manifest_bytes = json.dumps(frozen_duel_manifest, sort_keys=True).encode("utf-8")
    manifest_sha = hashlib.sha256(manifest_bytes).hexdigest()

    snap = ledger.check_guards("c03_00_complete")
    checks = {
        "track_a_pass_prerequisite": True,
        "shared_r2_thermal_deterministic": det_match,
        "r2_firewall_blocks_clone": blocks_clone,
        "public_spec_no_truth_leak": pub_spec_safe,
    }
    gate_pass = all(checks.values())

    out_dir = ROOT / "results" / "commission04"
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "c03_00_frozen_manifest.json").write_text(json.dumps(frozen_duel_manifest, indent=2), encoding="utf-8")
    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-04",
        "branch": "C03-00",
        "attempt": "a010",
        "status": "PASS" if gate_pass else "HOLD_FAILED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "checks": checks,
        "frozen_manifest_sha256": manifest_sha,
        "resource_ledger": ledger.to_dict(),
    }
    (out_dir / "c03_00_metrology_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C03-00 Metrology Gate: {receipt['status']} | manifest_sha={manifest_sha[:16]}... | CPU={snap['elapsed_cpu_s']:.2f}s")
    if not gate_pass:
        sys.exit(1)


if __name__ == "__main__":
    main()
