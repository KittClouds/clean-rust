"""Design-only simulation for the proposed SSA-CB-01 family-cluster rule.

This script accepts no model predictions or evaluation files. It simulates
hypothetical paired square outcomes, with worlds and name renderings nested
inside construction families, then resamples whole families.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np


SCENARIOS = ("null", "distributed_15pp", "distributed_20pp", "sparse_15pp")
ROOT = Path(__file__).resolve().parent


def _effects(rng: np.random.Generator, reps: int, families: int,
             scenario: str) -> np.ndarray:
    if scenario == "null":
        return np.zeros((reps, families), dtype=np.float64)
    if scenario.startswith("distributed"):
        center = 0.15 if scenario == "distributed_15pp" else 0.20
        return np.clip(rng.normal(center, 0.07, (reps, families)), -0.15, 0.40)
    if scenario == "sparse_15pp":
        active = max(1, int(np.ceil(families * 0.20)))
        effect = 0.15 * families / active
        selected = np.argpartition(rng.random((reps, families)), active - 1, axis=1)[:, :active]
        values = np.zeros((reps, families), dtype=np.float64)
        np.put_along_axis(values, selected, effect, axis=1)
        return values
    raise ValueError(f"unknown scenario: {scenario}")


def _cluster_bootstrap(deltas: np.ndarray, rng: np.random.Generator,
                       bootstraps: int, block_size: int = 64) -> tuple[np.ndarray, np.ndarray]:
    """Percentile 95% CI of mean family delta; deltas are [rep,family,seed]."""
    reps, family_count, seed_count = deltas.shape
    if seed_count != 2:
        raise ValueError("expected exactly two matched seeds")
    family_average = deltas.mean(axis=2)
    low = np.empty(reps, dtype=np.float64)
    high = np.empty(reps, dtype=np.float64)
    for start in range(0, reps, block_size):
        stop = min(reps, start + block_size)
        count = stop - start
        indexes = rng.integers(0, family_count, size=(count, bootstraps, family_count))
        sampled = family_average[np.arange(start, stop)[:, None, None], indexes]
        means = sampled.mean(axis=2)
        low[start:stop] = np.quantile(means, 0.025, axis=1)
        high[start:stop] = np.quantile(means, 0.975, axis=1)
    return low, high


def simulate_case(*, scenario: str, families: int, worlds_per_family: int,
                  name_renderings_per_world: int, reps: int, bootstraps: int,
                  rng: np.random.Generator) -> dict:
    observations = worlds_per_family * name_renderings_per_world
    base = rng.beta(6.0, 12.0, size=(reps, families, 1, 1, 1))
    effect = _effects(rng, reps, families, scenario)[:, :, None, None, None]
    seed_deviation = rng.normal(0.0, 0.025, size=(reps, families, 2, 1, 1))
    delta = effect + seed_deviation
    p_treatment = np.clip(base + delta, 0.0, 1.0)
    uniforms = rng.random((reps, families, 2, worlds_per_family,
                           name_renderings_per_world))
    control = uniforms < base
    treatment = uniforms < p_treatment
    # Paired treatment-control outcomes are first averaged over repeated
    # worlds/renderings within each family. Families remain the inferential unit.
    family_seed_delta = (treatment.astype(np.float32) - control.astype(np.float32)).mean(axis=(3, 4))
    lower, upper = _cluster_bootstrap(family_seed_delta, rng, bootstraps)
    seed_effects = family_seed_delta.mean(axis=1)
    aggregate = seed_effects.mean(axis=1)
    family_means = family_seed_delta.mean(axis=2)
    breadth_needed = int(np.ceil(0.75 * families))
    breadth = (family_means > 0.0).sum(axis=1)
    seed_breadths = (family_seed_delta > 0.0).sum(axis=1)
    pass_rule = ((aggregate >= 0.15) & (seed_effects[:, 0] > 0.0) &
                 (seed_effects[:, 1] > 0.0) & (lower > 0.0) &
                 (breadth >= breadth_needed))
    return {
        "scenario": scenario,
        "families": families,
        "worlds_per_family": worlds_per_family,
        "name_renderings_per_world": name_renderings_per_world,
        "observations_per_seed_per_family": observations,
        "breadth_rule": f"positive mean paired effect in >= {breadth_needed}/{families} families",
        "mean_aggregate_effect_pp": round(float(100.0 * aggregate.mean()), 3),
        "median_aggregate_ci_low_pp": round(float(100.0 * np.median(lower)), 3),
        "median_aggregate_ci_high_pp": round(float(100.0 * np.median(upper)), 3),
        "seed_1_mean_effect_pp": round(float(100.0 * seed_effects[:, 0].mean()), 3),
        "seed_2_mean_effect_pp": round(float(100.0 * seed_effects[:, 1].mean()), 3),
        "mean_positive_family_count": round(float(breadth.mean()), 3),
        "seed_1_mean_positive_family_count": round(float(seed_breadths[:, 0].mean()), 3),
        "seed_2_mean_positive_family_count": round(float(seed_breadths[:, 1].mean()), 3),
        "probability_ci_excludes_zero": round(float((lower > 0.0).mean()), 4),
        "probability_both_seed_effects_positive": round(float(((seed_effects > 0).all(axis=1)).mean()), 4),
        "probability_breadth_rule": round(float((breadth >= breadth_needed).mean()), 4),
        "probability_all_proposed_success_gates": round(float(pass_rule.mean()), 4),
        "replicates": reps,
        "bootstrap_resamples_per_replicate": bootstraps,
    }


def run(reps: int = 1200, bootstraps: int = 499, seed: int = 260619) -> dict:
    if reps < 200 or bootstraps < 199:
        raise ValueError("use >=200 simulation replicates and >=199 bootstrap resamples")
    rng = np.random.default_rng(seed)
    cases = []
    for family_count in (16, 24):
        for name_repeats in (1, 4):
            for scenario in SCENARIOS:
                cases.append(simulate_case(
                    scenario=scenario, families=family_count, worlds_per_family=8,
                    name_renderings_per_world=name_repeats, reps=reps,
                    bootstraps=bootstraps, rng=rng))
    return {
        "identity": "SSA-CB-01-DESIGN-PRECISION-SIM-v01",
        "status": "DESIGN_ONLY_HYPOTHETICAL_OUTCOMES",
        "prediction_or_evaluation_inputs_read": False,
        "assumptions": {
            "primary_outcome": "binary exact four-cell commuting-square correctness",
            "pairing": "same hypothetical square outcome uniform is shared by matched frozen and adapted arms within seed",
            "baseline_family_accuracy": "Beta(6,12), mean 1/3; one latent baseline rate per family and simulation replicate",
            "seed_effect_sd_pp": 2.5,
            "distributed_effect": "normal family effect centered at +15 or +20 pp, SD 7 pp, clipped to [-15,+40] pp",
            "sparse_effect": "positive effect in ceil(20% of families), scaled to aggregate +15 pp before binary sampling; zero elsewhere",
            "nesting": "worlds and repeated name renderings are nested within construction family; primary interval resamples families, not rows",
            "family_breadth_candidate": "at least 75% of held-out families have positive mean paired effect, rounded up",
            "success_rule_candidate": "aggregate >=+15 pp; both seed means positive; percentile family bootstrap 95% CI lower bound >0; breadth rule passes",
            "caveat": "This is a sensitivity illustration under explicit hypothetical distributions, not a power guarantee or empirical estimate.",
        },
        "simulation": {"seed": seed, "replicates": reps, "bootstrap_resamples": bootstraps,
                       "bootstrap_ci": "percentile 2.5th and 97.5th quantiles of family-cluster bootstrap mean"},
        "results": cases,
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--replicates", type=int, default=1200)
    parser.add_argument("--bootstraps", type=int, default=499)
    parser.add_argument("--seed", type=int, default=260619)
    parser.add_argument("--output", type=Path, default=ROOT / "PRECISION-SIM-RESULTS-v01.json")
    args = parser.parse_args()
    result = run(args.replicates, args.bootstraps, args.seed)
    result["script_sha256"] = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"identity": result["identity"], "results": result["results"],
                      "output": str(args.output), "script_sha256": result["script_sha256"]}, indent=2))


if __name__ == "__main__":
    main()
