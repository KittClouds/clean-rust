"""Hypothetical operating-characteristic sensitivity for Path B.

No corpus, model predictions, references, or evaluation files are accepted.
Operations are treated as a fixed finite suite; this script does not bootstrap
or make population claims about unseen grammatical constructions.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent
OPERATION_COUNTS = (2, 3, 4, 6, 8)
SCENARIOS = ("null", "distributed_15pp", "distributed_20pp",
             "single_operation_40pp")
WORLD_COUNT = 8
NAME_PAIR_COUNT = 4
SEED_COUNT = 2
SHARED_CASE_PROBABILITY = 0.75


def _operation_effects(rng: np.random.Generator, reps: int, operations: int,
                       scenario: str) -> np.ndarray:
    if scenario == "null":
        return np.zeros((reps, operations), dtype=np.float64)
    if scenario == "distributed_15pp":
        center = 0.15
        return np.clip(rng.normal(center, 0.07, (reps, operations)), -0.15, 0.40)
    if scenario == "distributed_20pp":
        return np.clip(rng.normal(0.20, 0.07, (reps, operations)), -0.15, 0.40)
    if scenario == "single_operation_40pp":
        effects = np.zeros((reps, operations), dtype=np.float64)
        chosen = rng.integers(0, operations, size=reps)
        effects[np.arange(reps), chosen] = 0.40
        return effects
    raise ValueError("UNKNOWN_SCENARIO")


def evaluate_gate(case_delta: np.ndarray) -> dict:
    """Evaluate the fixed-suite candidate rule on [operation,seed,world,name]."""
    if case_delta.ndim != 4 or case_delta.shape[1:] != (
            SEED_COUNT, WORLD_COUNT, NAME_PAIR_COUNT):
        raise ValueError("CASE_DELTA_SHAPE")
    operations = case_delta.shape[0]
    if operations < 2:
        raise ValueError("NEED_AT_LEAST_TWO_HELDOUT_OPERATIONS")
    operation_seed = case_delta.mean(axis=(2, 3))
    seed_effects = operation_seed.mean(axis=0)
    aggregate = float(seed_effects.mean())
    operation_effects = operation_seed.mean(axis=1)
    breadth = int(np.count_nonzero(operation_effects > 0.0))
    name_panels = case_delta.mean(axis=(0, 1, 2))
    world_panels = np.stack([
        case_delta[:, :, start:start + 2, :].mean()
        for start in range(0, WORLD_COUNT, 2)
    ])
    name_count = int(np.count_nonzero(name_panels > 0.0))
    world_count = int(np.count_nonzero(world_panels > 0.0))
    breadth_needed = int(np.ceil(0.75 * operations))
    passes = (aggregate >= 0.15 and np.all(seed_effects > 0.0) and
              breadth >= breadth_needed and name_count >= 3 and world_count >= 3)
    return {
        "aggregate_effect_pp": aggregate * 100.0,
        "effect_pp_by_seed": (seed_effects * 100.0).tolist(),
        "operation_effect_pp_mean_over_seeds": (operation_effects * 100.0).tolist(),
        "positive_operation_count": breadth,
        "positive_operation_count_required": breadth_needed,
        "positive_name_panels": name_count,
        "positive_world_panels": world_count,
        "passes_candidate_gate": bool(passes),
    }


def simulate_case(*, rng: np.random.Generator, reps: int, operations: int,
                  scenario: str) -> dict:
    """Simulate crossed world/name dependence, paired arms, and two fixed seeds."""
    baseline = rng.beta(6.0, 12.0, size=(reps, operations, 1, 1))
    world_shift = rng.normal(0.0, 0.04, size=(reps, operations, WORLD_COUNT, 1))
    name_shift = rng.normal(0.0, 0.04, size=(reps, operations, 1, NAME_PAIR_COUNT))
    p_control = np.clip(baseline + world_shift + name_shift, 0.02, 0.98)
    effect = _operation_effects(rng, reps, operations, scenario)
    seed_shift = rng.normal(0.0, 0.025, size=(reps, operations, SEED_COUNT))
    p_treatment = np.clip(
        p_control[:, :, None, :, :] + effect[:, :, None, None, None] +
        seed_shift[:, :, :, None, None], 0.0, 1.0)

    shape = (reps, operations, SEED_COUNT, WORLD_COUNT, NAME_PAIR_COUNT)
    control_uniform = rng.random(shape)
    independent_treatment_uniform = rng.random(shape)
    share = rng.random(shape) < SHARED_CASE_PROBABILITY
    treatment_uniform = np.where(share, control_uniform, independent_treatment_uniform)
    control = control_uniform < p_control[:, :, None, :, :]
    treatment = treatment_uniform < p_treatment
    case_delta = treatment.astype(np.float32) - control.astype(np.float32)

    aggregate = case_delta.mean(axis=(1, 2, 3, 4))
    seed_effects = case_delta.mean(axis=(1, 3, 4))
    operation_effects = case_delta.mean(axis=(2, 3, 4))
    breadth_needed = int(np.ceil(0.75 * operations))
    breadth = (operation_effects > 0.0).sum(axis=1)
    name_panels = case_delta.mean(axis=(1, 2, 3))
    world_panels = np.stack([
        case_delta[:, :, :, start:start + 2, :].mean(axis=(1, 2, 3, 4))
        for start in range(0, WORLD_COUNT, 2)
    ], axis=1)
    passes = ((aggregate >= 0.15) & (seed_effects > 0.0).all(axis=1) &
              (breadth >= breadth_needed) &
              ((name_panels > 0.0).sum(axis=1) >= 3) &
              ((world_panels > 0.0).sum(axis=1) >= 3))
    return {
        "scenario": scenario,
        "heldout_operations": operations,
        "worlds_per_operation": WORLD_COUNT,
        "name_pairs_per_operation": NAME_PAIR_COUNT,
        "squares_per_operation": WORLD_COUNT * NAME_PAIR_COUNT,
        "breadth_rule": f">= {breadth_needed}/{operations} operations positive",
        "simulated_mean_effect_pp": float(aggregate.mean() * 100.0),
        "simulated_seed_effect_pp": (seed_effects.mean(axis=0) * 100.0).tolist(),
        "candidate_gate_pass_rate": float(passes.mean()),
        "monte_carlo_se_pass_rate": float(np.sqrt(passes.mean() * (1.0 - passes.mean()) / reps)),
        "name_panel_positive_fraction_mean": float((name_panels > 0.0).mean()),
        "world_panel_positive_fraction_mean": float((world_panels > 0.0).mean()),
    }


def run(*, reps: int = 1200, seed: int = 20261019) -> dict:
    if reps < 500:
        raise ValueError("USE_AT_LEAST_500_REPLICATES")
    rng = np.random.default_rng(seed)
    results = [simulate_case(rng=rng, reps=reps, operations=count, scenario=scenario)
               for count in OPERATION_COUNTS for scenario in SCENARIOS]
    return {
        "identity": "SSA-D09-PATH-B-DESIGN-SENSITIVITY-v01",
        "status": "HYPOTHETICAL_DESIGN_SENSITIVITY_ONLY",
        "corpus_or_model_inputs_read": False,
        "evaluation_or_reference_inputs_read": False,
        "inferential_target": "A fixed, prospectively adjudicated operation suite; no superpopulation claim over unseen grammatical operations.",
        "candidate_rule": {
            "equal_operation_weighted_effect_at_least_pp": 15,
            "both_fixed_seed_effects_positive": True,
            "positive_operation_breadth": "ceil(75% of fixed held-out operation count)",
            "positive_name_panels_required": 3,
            "positive_world_panels_required": 3,
            "confidence_interval_gate": False,
            "note": "The finite-suite effect is directly enumerated. These criteria are illustrative candidates, not an approved policy."
        },
        "assumptions": {
            "baseline_operation_accuracy": "Beta(6,12), mean 1/3",
            "crossed_world_and_name_pair_logit_approximated_by_additive_probability_shifts_sd": 0.04,
            "per_seed_operation_effect_sd": 0.025,
            "distributed_operation_effect_sd": 0.07,
            "matched_case_outcome_sharing_probability": SHARED_CASE_PROBABILITY,
            "worlds_per_operation": WORLD_COUNT,
            "name_pairs_per_operation": NAME_PAIR_COUNT,
            "world_panels": "Four disjoint panels of two worlds, each crossed with all name pairs",
            "name_panels": "Four individual name-pair panels, each crossed with all worlds",
            "interpretation": "Operating-characteristic sensitivity under invented outcome distributions, not empirical power, a significance test, or an estimate of real model performance."
        },
        "simulation": {"seed": seed, "replicates_per_condition": reps},
        "results": results,
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--replicates", type=int, default=1200)
    parser.add_argument("--seed", type=int, default=20261019)
    parser.add_argument("--output", type=Path,
                        default=ROOT / "PATH-B-DESIGN-SENSITIVITY-RESULTS-v01.json")
    args = parser.parse_args()
    result = run(reps=args.replicates, seed=args.seed)
    result["script_sha256"] = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"identity": result["identity"], "results": result["results"],
                      "output": str(args.output), "script_sha256": result["script_sha256"]},
                     indent=2))


if __name__ == "__main__":
    main()
