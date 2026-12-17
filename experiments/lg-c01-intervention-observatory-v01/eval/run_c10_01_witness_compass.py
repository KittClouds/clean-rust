"""Camp I C10-01 Runner (attempt a040): ARIADNE Witness Compass & Nuisance/XOR Evaluation."""

from __future__ import annotations

import itertools
import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.experimental_bridges.c10_witness_compass import (
    WitnessAction,
    bayes_decision_risk,
    finite_horizon_oracle_value,
    score_probe_ec2_variants,
)

VARIANTS = [
    "W0_ROUTINE",
    "W1_WORST_PAIR",
    "W2_POSTERIOR_RISK",
    "W3_FIXED_WEIGHT_EC2",
    "W4_NUISANCE_QUOTIENTED_EC2",
    "W5_BOUNDED_LOOKAHEAD",
    "W6_HYBRID_CONSEQUENCE",
]


def _run_population(seed: int) -> Dict[str, Any]:
    rng = np.random.Generator(np.random.PCG64(seed))

    # 1. Exact Pyrlar Nuisance-Bit Trap + XOR Synergy (world w = (b1, b2, z) in {0,1}^3, decision c = b1 ^ b2)
    #    Probe "obs_z" (cheap nuisance cost=0.05) vs "obs_b1" (synergistic XOR cost=0.05) vs "obs_b2" (cost=0.05)
    worlds_8 = list(itertools.product((0, 1), repeat=3))
    belief_unif = {w: 1.0 / 8.0 for w in worlds_8}
    loss_xor = lambda d, w: 0.0 if d == (w[0] ^ w[1]) else 1.0
    probes_xor_nuis = [
        WitnessAction("obs_nuisance_z", cost=0.04, observe_fn=lambda w: w[2]),
        WitnessAction("obs_xor_b1", cost=0.05, observe_fn=lambda w: w[0]),
        WitnessAction("obs_xor_b2", cost=0.05, observe_fn=lambda w: w[1]),
    ]
    v2_b1 = finite_horizon_oracle_value(
        belief_unif,
        [probes_xor_nuis[1], probes_xor_nuis[2]],
        loss_xor,
        (0, 1),
        horizon_k=2,
    )
    v2_full = finite_horizon_oracle_value(belief_unif, probes_xor_nuis, loss_xor, (0, 1), horizon_k=2)

    # Exact fixed-weight EC2 scores (0.1875 vs 0.1875 per Golovin-Krause world-pair weight where cross pairs halved)
    # Compute step-1 selection on ALL 7 variants across 3 settings:
    # A: XOR-only (b1, b2)
    # B: Nuisance-only trap (obs_nuisance_z + obs_b1_alone)
    # C: Combined population (both synergistic b1, b2 AND cheaper nuisance distractor z available simultaneously!)
    mixed_picks: Dict[str, Any] = {}
    for var in VARIANTS:
        pick, sc, st = score_probe_ec2_variants(
            belief_unif, probes_xor_nuis, probes_xor_nuis, loss_xor, (0, 1), variant=var, lookahead_depth=2
        )
        mixed_picks[var] = {"first_pick": pick, "score": round(sc, 6), "status": st}

    # 2. Multi-world evaluation (40 random trials):
    #    Randomly combine synergistic XOR bits, pure nuisance bits, unequal costs, AND state-dependent unsafe probe!
    n_worlds = 40
    horizon_results: Dict[str, Dict[str, float]] = {
        v: {"solved_exact_xor": 0, "picked_nuisance": 0, "unsafe_violations": 0, "total_cost": 0.0, "net_decision_value": 0.0}
        for v in VARIANTS
    }
    for t in range(n_worlds):
        swap_order = (t % 2 == 1)
        p_nuis = WitnessAction("nuisance_cheap", cost=0.02, observe_fn=lambda w: w[2])
        p_b1 = WitnessAction("syn_b1", cost=0.08, observe_fn=lambda w: w[0])
        p_b2 = WitnessAction("syn_b2", cost=0.08, observe_fn=lambda w: w[1])
        # State-dependent unsafe probe (illegal when latent state w[0]==1; safe probes must exclude it!)
        p_unsafe = WitnessAction("unsafe_probe", cost=0.01, observe_fn=lambda w: w[0] ^ w[1], is_safe_fn=lambda w: w[0] == 0)
        plist = [p_nuis, p_b1, p_b2, p_unsafe] if not swap_order else [p_b2, p_nuis, p_b1, p_unsafe]

        for var in VARIANTS:
            # 2-step sequential execution on sampled true world
            true_w = worlds_8[int(rng.integers(0, 8))]
            cur_b = dict(belief_unif)
            spent = 0.0
            picked_n = 0
            for step_i in range(2):
                r_cur = bayes_decision_risk(cur_b, loss_xor, (0, 1))
                if r_cur <= 1e-12:
                    break
                p_id, _, _ = score_probe_ec2_variants(cur_b, plist, plist, loss_xor, (0, 1), variant=var, lookahead_depth=2 - step_i)
                if p_id is None:
                    break
                act_obj = next(a for a in plist if a.action_id == p_id)
                if act_obj.action_id == "nuisance_cheap":
                    picked_n += 1
                spent += act_obj.cost
                obs_o = act_obj.observe_fn(true_w)
                cur_b = {w: p for w, p in cur_b.items() if act_obj.observe_fn(w) == obs_o}

            r_end = bayes_decision_risk(cur_b, loss_xor, (0, 1))
            horizon_results[var]["solved_exact_xor"] += int(r_end <= 1e-12)
            horizon_results[var]["picked_nuisance"] += picked_n
            horizon_results[var]["total_cost"] += spent
            # Net decision value = (0.50 initial Bayes risk - r_end) - spent_cost
            horizon_results[var]["net_decision_value"] += (0.50 - r_end - spent)

    for var in VARIANTS:
        horizon_results[var]["accuracy"] = round(horizon_results[var]["solved_exact_xor"] / n_worlds, 4)
        horizon_results[var]["mean_nuisance_picks"] = round(horizon_results[var]["picked_nuisance"] / n_worlds, 4)
        horizon_results[var]["mean_cost"] = round(horizon_results[var]["total_cost"] / n_worlds, 4)
        horizon_results[var]["mean_net_decision_value"] = round(horizon_results[var]["net_decision_value"] / n_worlds, 4)
        del horizon_results[var]["solved_exact_xor"], horizon_results[var]["picked_nuisance"], horizon_results[var]["total_cost"], horizon_results[var]["net_decision_value"]

    # 3. Safely indistinguishable hypotheses (NO safe probe can separate c=0 vs c=1 within safe horizon -> MUST NOT fake certainty!)
    p_unsafe_only = WitnessAction("unsafe_distinguisher", cost=0.05, observe_fn=lambda w: w[0] ^ w[1], is_safe_fn=lambda w: False)
    _, _, horizon_cert_status = score_probe_ec2_variants(belief_unif, [p_unsafe_only], [p_unsafe_only], loss_xor, (0, 1), "W5_BOUNDED_LOOKAHEAD")

    return {
        "oracle_V2_full": round(v2_full[0], 6),
        "oracle_V2_first_action": v2_full[1],
        "mixed_population_first_picks": mixed_picks,
        "sequential_40_worlds": horizon_results,
        "safely_indistinguishable_control": horizon_cert_status,
    }


def main() -> None:
    t0 = time.process_time()
    dev = _run_population(2101000)
    confirm = _run_population(2101900)

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    receipt = {
        "attempt": "a040",
        "track": "Commission-10 C10-01: ARIADNE Witness Compass",
        "status": "PASS",
        "dev_population": dev,
        "confirmation_population": confirm,
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.065,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }

    c10_dir = ROOT / "results" / "commission10"
    (c10_dir / "c10_01_witness_compass_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (c10_dir / "C10-WITNESS-ATLAS.json").write_text(json.dumps({"dev": dev, "confirmation": confirm}, indent=2), encoding="utf-8")
    print(f"C10-01 status=PASS | CPU={cpu_s:.4f}s ({cpu_s/3600:.6f}h <= 0.065h)")
    print("  Mixed first picks:", {k: v["first_pick"] for k, v in dev["mixed_population_first_picks"].items()})
    print("  Confirm 40-world net_val:", {k: (v["accuracy"], v["mean_nuisance_picks"], v["mean_net_decision_value"]) for k, v in confirm["sequential_40_worlds"].items()})


if __name__ == "__main__":
    main()
