"""Fixed SSA-D09 analysis over precommitted predictions and frozen targets.

This module performs no inference and opens no files. The future Chief-controlled
caller must verify prediction-file hashes and commit status before loading
reference targets, then pass the frozen records here.
"""
from __future__ import annotations

import math
import hashlib
import json
import random
import re
from collections import defaultdict
from pathlib import Path
from typing import Any

ARMS = ("frozen", "adapted")
SEEDS = (101, 211)
CELLS = {
    "active_forward": 0,
    "active_reversed": 1,
    "passive_forward": 0,
    "passive_reversed": 1,
}
PRIMARY = "construction_heldout"
MODEL_KEYS = {f"{arm}_seed_{seed}": (arm, seed)
              for arm in ARMS for seed in SEEDS}


def _need(condition: bool, code: str) -> None:
    if not condition:
        raise ValueError(code)


def _unique_index(rows: list[dict], key: str, error: str) -> dict[str, dict]:
    result: dict[str, dict] = {}
    for row in rows:
        value = row.get(key)
        _need(isinstance(value, str) and value not in result, error)
        result[value] = row
    return result


def validate_evaluation_records(freeze: dict, groups: list[dict],
                                targets: list[dict]) -> tuple[dict, dict]:
    """Validate all fixed strata, family clusters, names, worlds, and squares."""
    _need(freeze.get("identity") == "SSA-D09-EVAL-FREEZE-v01", "FREEZE_IDENTITY")
    _need(freeze.get("status") == "CHIEF_LIBRARY_REGISTERED_PRECONTACT",
          "FREEZE_NOT_REGISTERED_PRECONTACT")
    _need(freeze.get("sequence_token_cap") == 64 and
          freeze.get("silent_truncation") is False, "FREEZE_TOKEN_CONTRACT")
    for field in ("tokenizer_sha256", "model_assembly_sha256"):
        _need(isinstance(freeze.get(field), str) and
              re.fullmatch(r"[0-9a-f]{64}", freeze[field]) is not None,
              "FREEZE_MISSING_" + field.upper())
    _need(freeze.get("individual_names_disjoint_across_families") is True,
          "FREEZE_NAME_INDEPENDENCE")
    strata = freeze.get("strata")
    _need(isinstance(strata, dict) and PRIMARY in strata and
          "familiar_retention" in strata, "FREEZE_STRATA")

    group_by_id = _unique_index(groups, "id", "GROUP_ID_DUPLICATE")
    target_by_id = _unique_index(targets, "id", "TARGET_ID_DUPLICATE")
    _need(set(group_by_id) == set(target_by_id), "GROUP_TARGET_ID_SET")
    for row_id, target in target_by_id.items():
        _need(set(target) == {"id", "target_class"} and
              target.get("target_class") in (0, 1), "TARGET_ROW_ABI")
        group = group_by_id[row_id]
        required = {"id", "square_id", "stratum", "family_id", "world_id",
                    "name_pair_id", "name_a_id", "name_b_id", "cell"}
        _need(set(group) == required, "GROUP_ROW_ABI")
        _need(group.get("cell") in CELLS and
              target["target_class"] == CELLS[group["cell"]], "CELL_TARGET_MISMATCH")
        _need(group["name_a_id"] != group["name_b_id"], "NAME_PAIR_IDENTITY")

    # Worlds and individual entity names may repeat inside one family cluster,
    # but must not be shared across distinct evaluation-family clusters.
    world_owner: dict[str, str] = {}
    entity_owner: dict[str, str] = {}
    pair_owner: dict[str, tuple[str, str, str]] = {}
    family_stratum: dict[str, str] = {}
    by_stratum: dict[str, list[dict]] = defaultdict(list)
    by_square: dict[str, list[str]] = defaultdict(list)
    for group in groups:
        family = group["family_id"]
        previous_stratum = family_stratum.setdefault(family, group["stratum"])
        _need(previous_stratum == group["stratum"], "FAMILY_REUSED_ACROSS_STRATA")
        for mapping, value, error in (
            (world_owner, group["world_id"], "WORLD_REUSED_ACROSS_FAMILIES"),
            (entity_owner, group["name_a_id"], "NAME_REUSED_ACROSS_FAMILIES"),
            (entity_owner, group["name_b_id"], "NAME_REUSED_ACROSS_FAMILIES"),
        ):
            previous = mapping.setdefault(value, family)
            _need(previous == family, error)
        pair_value = (family, group["name_a_id"], group["name_b_id"])
        previous_pair = pair_owner.setdefault(group["name_pair_id"], pair_value)
        _need(previous_pair == pair_value, "NAME_PAIR_IDENTITY_REUSED")
        by_stratum[group["stratum"]].append(group)
        by_square[group["square_id"]].append(group["id"])

    _need(set(by_stratum) == set(strata), "STRATUM_SET")
    for square_id, row_ids in by_square.items():
        cells = [group_by_id[row_id]["cell"] for row_id in row_ids]
        _need(len(cells) == 4 and set(cells) == set(CELLS),
              "SQUARE_CELL_COMPLETENESS")
        identity = [{group_by_id[row_id][field] for row_id in row_ids}
                    for field in ("stratum", "family_id", "world_id", "name_pair_id")]
        _need(all(len(values) == 1 for values in identity), "SQUARE_GROUP_MIX")

    for stratum, contract in strata.items():
        rows = by_stratum[stratum]
        expected_families = contract.get("family_ids")
        _need(isinstance(expected_families, list) and
              len(expected_families) == len(set(expected_families)),
              "STRATUM_FAMILY_MANIFEST")
        family_ids = {row["family_id"] for row in rows}
        _need(family_ids == set(expected_families), "STRATUM_FAMILY_SET")
        expected_worlds = contract.get("worlds_per_family")
        expected_pairs = contract.get("name_pairs_per_family")
        _need(isinstance(expected_worlds, int) and expected_worlds > 0 and
              isinstance(expected_pairs, int) and expected_pairs > 0,
              "STRATUM_SUPPORT_CONTRACT")
        for family in expected_families:
            family_rows = [row for row in rows if row["family_id"] == family]
            worlds = {row["world_id"] for row in family_rows}
            pairs = {row["name_pair_id"] for row in family_rows}
            squares = {row["square_id"] for row in family_rows}
            _need(len(worlds) == expected_worlds and len(pairs) == expected_pairs and
                  len(squares) == expected_worlds * expected_pairs,
                  "STRATUM_FAMILY_SUPPORT")
            observed_pairs = {(row["world_id"], row["name_pair_id"]) for row in family_rows}
            _need(len(observed_pairs) == expected_worlds * expected_pairs,
                  "STRATUM_WORLD_PAIR_CROSS")
    _need(len(strata[PRIMARY]["family_ids"]) == 24, "PRIMARY_FAMILY_COUNT")
    return group_by_id, target_by_id


def _percentile(sorted_values: list[float], q: float) -> float:
    position = (len(sorted_values) - 1) * q
    low = math.floor(position)
    high = math.ceil(position)
    if low == high:
        return sorted_values[low]
    weight = position - low
    return sorted_values[low] * (1.0 - weight) + sorted_values[high] * weight


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()
            if line]


def score_frozen_files(freeze_dir: Path, prediction_dir: Path,
                       prediction_manifest_path: Path) -> dict:
    """Verify committed predictions before opening Chief-owned reference files.

    The freeze manifest contains only hashes and relative filenames for
    references. The reference files are not opened until all four prediction
    files have passed their declared hashes and the prediction manifest binds
    to the exact freeze-manifest hash.
    """
    freeze_path = freeze_dir / "EVAL-FREEZE-MANIFEST.json"
    freeze_bytes = freeze_path.read_bytes()
    freeze = json.loads(freeze_bytes)
    freeze_hash = hashlib.sha256(freeze_bytes).hexdigest()
    _need(freeze.get("identity") == "SSA-D09-EVAL-FREEZE-v01" and
          freeze.get("status") == "CHIEF_LIBRARY_REGISTERED_PRECONTACT",
          "FREEZE_NOT_REGISTERED")

    commit_bytes = prediction_manifest_path.read_bytes()
    commit = json.loads(commit_bytes)
    _need(commit.get("status") == "ALL_FOUR_PREDICTIONS_COMMITTED" and
          commit.get("freeze_manifest_sha256") == freeze_hash,
          "PREDICTIONS_NOT_COMMITTED_TO_FREEZE")
    declared = commit.get("prediction_files_sha256")
    _need(isinstance(declared, dict) and set(declared) == set(MODEL_KEYS),
          "PREDICTION_COMMIT_FILE_SET")

    # First pass: verify every prediction artifact and parse its rows.
    predictions: dict[tuple[str, int], list[dict]] = {}
    for key, model_key in MODEL_KEYS.items():
        record = declared[key]
        _need(isinstance(record, dict) and set(record) == {"filename", "sha256"},
              "PREDICTION_COMMIT_RECORD")
        filename = record["filename"]
        _need(isinstance(filename, str) and Path(filename).name == filename,
              "PREDICTION_FILENAME")
        path = prediction_dir / filename
        _need(_sha256(path) == record["sha256"], "PREDICTION_FILE_HASH:" + key)
        predictions[model_key] = _read_jsonl(path)

    # Only after all predictions are complete and hash-verified do we read refs.
    ref_files = freeze.get("reference_files")
    _need(isinstance(ref_files, dict) and
          set(ref_files) == {"targets", "groups"}, "REFERENCE_FILE_MANIFEST")
    loaded_refs = {}
    for key in ("targets", "groups"):
        record = ref_files[key]
        _need(isinstance(record, dict) and set(record) == {"filename", "sha256"},
              "REFERENCE_FILE_RECORD")
        filename = record["filename"]
        _need(isinstance(filename, str) and Path(filename).name == filename,
              "REFERENCE_FILENAME")
        path = freeze_dir / filename
        _need(_sha256(path) == record["sha256"], "REFERENCE_FILE_HASH:" + key)
        loaded_refs[key] = _read_jsonl(path)

    result = score_d09(freeze, freeze_hash, loaded_refs["groups"],
                       loaded_refs["targets"], predictions)
    result["prediction_manifest_sha256"] = hashlib.sha256(commit_bytes).hexdigest()
    return result


def _prediction_index(rows: list[dict], expected_ids: set[str]) -> dict[str, int | None]:
    result: dict[str, int | None] = {}
    for row in rows:
        _need(isinstance(row, dict) and isinstance(row.get("id"), str),
              "PREDICTION_ROW_ID")
        row_id = row["id"]
        _need(row_id in expected_ids and row_id not in result, "PREDICTION_ID_SET")
        value = row.get("predicted_class")
        shape_ok = set(row) == {"id", "predicted_class"}
        result[row_id] = value if shape_ok and type(value) is int and value in (0, 1) else None
    return result


def score_d09(freeze: dict, freeze_sha256: str, groups: list[dict],
              targets: list[dict], predictions: dict[tuple[str, int], list[dict]],
              *, bootstrap_seed: int = 20261019,
              bootstrap_replicates: int = 10_000) -> dict:
    """Run the fixed paired family-cluster analysis; this function reads no files."""
    _need(re.fullmatch(r"[0-9a-f]{64}", freeze_sha256) is not None,
          "FREEZE_SHA256")
    _need(bootstrap_seed == 20261019 and bootstrap_replicates == 10_000,
          "ANALYSIS_DOSE_CHANGED")
    group_by_id, target_by_id = validate_evaluation_records(freeze, groups, targets)
    expected_ids = set(target_by_id)
    required_models = {(arm, seed) for arm in ARMS for seed in SEEDS}
    _need(set(predictions) == required_models, "PREDICTION_MODEL_SET")
    pred_by_model = {
        key: _prediction_index(rows, expected_ids)
        for key, rows in predictions.items()
    }
    square_rows: dict[str, list[str]] = defaultdict(list)
    for group in groups:
        square_rows[group["square_id"]].append(group["id"])

    metrics: dict[tuple[str, int, str], dict] = {}
    family_rates: dict[tuple[str, int, str], dict[str, float]] = {}
    for arm, seed in sorted(required_models):
        predicted = pred_by_model[(arm, seed)]
        # Missing rows are fixed-denominator malformed outputs, not exclusions.
        for stratum in freeze["strata"]:
            row_ids = [row_id for row_id, group in group_by_id.items()
                       if group["stratum"] == stratum]
            correct_rows = sum(predicted.get(row_id) == target_by_id[row_id]["target_class"]
                               for row_id in row_ids)
            valid_rows = sum(predicted.get(row_id) is not None for row_id in row_ids)
            malformed = len(row_ids) - valid_rows
            stratum_squares = [square for square, ids in square_rows.items()
                               if group_by_id[ids[0]]["stratum"] == stratum]
            exact_by_family: dict[str, list[bool]] = defaultdict(list)
            exact_total = 0
            for square in stratum_squares:
                ids = square_rows[square]
                exact = all(predicted.get(row_id) is not None and
                            predicted[row_id] == target_by_id[row_id]["target_class"]
                            for row_id in ids)
                exact_total += exact
                exact_by_family[group_by_id[ids[0]]["family_id"]].append(exact)
            rates = {family: sum(values) / len(values)
                     for family, values in exact_by_family.items()}
            family_rates[(arm, seed, stratum)] = rates
            metrics[(arm, seed, stratum)] = {
                "rows": len(row_ids), "row_exact": correct_rows,
                "row_accuracy": correct_rows / len(row_ids),
                "malformed_or_missing": malformed,
                "malformed_rate": malformed / len(row_ids),
                "squares": len(stratum_squares), "square_exact": exact_total,
                "square_accuracy": exact_total / len(stratum_squares),
                "family_square_accuracy": rates,
            }

    primary_families = list(freeze["strata"][PRIMARY]["family_ids"])
    seed_effects: dict[int, float] = {}
    family_effect: dict[str, float] = {}
    per_family_seed_effects: dict[str, dict[str, float]] = {}
    for seed in SEEDS:
        diffs = {
            family: family_rates[("adapted", seed, PRIMARY)][family] -
                    family_rates[("frozen", seed, PRIMARY)][family]
            for family in primary_families
        }
        seed_effects[seed] = sum(diffs.values()) / len(diffs)
        per_family_seed_effects[str(seed)] = diffs
    for family in primary_families:
        family_effect[family] = sum(per_family_seed_effects[str(seed)][family]
                                    for seed in SEEDS) / len(SEEDS)
    aggregate = sum(seed_effects.values()) / len(seed_effects)

    rng = random.Random(bootstrap_seed)
    bootstrap = []
    for _ in range(bootstrap_replicates):
        sampled = [primary_families[rng.randrange(len(primary_families))]
                   for _ in primary_families]
        bootstrap.append(sum(
            sum(per_family_seed_effects[str(seed)][family] for family in sampled) /
            len(sampled) for seed in SEEDS) / len(SEEDS))
    bootstrap.sort()
    interval = [_percentile(bootstrap, 0.025) * 100,
                _percentile(bootstrap, 0.975) * 100]
    breadth = sum(value > 0 for value in family_effect.values())
    retention = "familiar_retention"
    retention_effects = {
        seed: sum(family_rates[("adapted", seed, retention)][family] -
                  family_rates[("frozen", seed, retention)][family]
                  for family in freeze["strata"][retention]["family_ids"]) /
        len(freeze["strata"][retention]["family_ids"])
        for seed in SEEDS
    }
    retention_aggregate = sum(retention_effects.values()) / len(retention_effects)
    malformed_nonincrease = all(
        metrics[("adapted", seed, stratum)]["malformed_rate"] <=
        metrics[("frozen", seed, stratum)]["malformed_rate"]
        for seed in SEEDS for stratum in freeze["strata"])
    primary_pass = (aggregate * 100 >= 15 and all(value > 0 for value in seed_effects.values())
                    and interval[0] > 0 and breadth >= math.ceil(0.75 * len(primary_families)))
    retention_pass = (retention_aggregate * 100 >= -5 and
                       all(value * 100 >= -5 for value in retention_effects.values()))
    return {
        "identity": "SSA-D09-SCORE-v01",
        "freeze_sha256": freeze_sha256,
        "analysis": {"bootstrap_seed": bootstrap_seed,
                     "bootstrap_replicates": bootstrap_replicates,
                     "cluster_unit": "construction_family",
                     "family_resampling_carries_both_arms_both_seeds_all_worlds_names_and_cells": True},
        "metrics": {
            f"{arm}/seed-{seed}/{stratum}": metrics[(arm, seed, stratum)]
            for arm, seed in sorted(required_models) for stratum in freeze["strata"]
        },
        "primary": {
            "effect_pp_by_seed": {str(seed): value * 100 for seed, value in seed_effects.items()},
            "aggregate_effect_pp": aggregate * 100,
            "aggregate_cluster_bootstrap_95ci_pp": interval,
            "families_with_positive_two_seed_mean_effect": breadth,
            "family_effects_pp": {family: value * 100 for family, value in family_effect.items()},
            "passes_proposed_primary_gate": primary_pass,
        },
        "familiar_retention": {
            "effect_pp_by_seed": {str(seed): value * 100
                                  for seed, value in retention_effects.items()},
            "aggregate_effect_pp": retention_aggregate * 100,
            "passes_no_more_than_5pp_regression": retention_pass,
        },
        "malformed_output_nonincrease_all_strata_and_seeds": malformed_nonincrease,
        "passes_all_proposed_gates": primary_pass and retention_pass and malformed_nonincrease,
        "interpretation_boundary": "A pass qualifies only the registered gold-span synthetic binding task; it is not end-to-end language acquisition or operational promotion.",
    }
