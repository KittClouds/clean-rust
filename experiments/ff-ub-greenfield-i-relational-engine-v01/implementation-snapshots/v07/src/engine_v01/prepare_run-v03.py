"""Model-free preparation and row/resource forecast for one-flight execution."""
from __future__ import annotations

import hashlib
import json
import time
from pathlib import Path
from typing import Any

CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
import sys
V02_SOURCE = CAMPAIGN_DIR / "src" / "v02"
if str(V02_SOURCE) not in sys.path:
    sys.path.insert(0, str(V02_SOURCE))

from observer_inputs import feature_abi_hash
from surface_plan import build_state_views


POPULATION_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/population-v02")
RUN_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01")
RUN_PLAN = RUN_DIR / "RUN-PLAN-v02.json"
FEATURE_CAP = 1_310_720
HEAD_CAP = 4_194_304
HEAD_BLOCK = 64
DECISION_CAP = 8


def sha(raw: bytes) -> str:
    return hashlib.sha256(raw).hexdigest()


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def read_rows(path: Path) -> list[dict[str, Any]]:
    with path.open("r", encoding="utf-8") as stream:
        return [json.loads(line) for line in stream if line.strip()]


def choose(rows: list[dict[str, Any]], namespace: str, count: int) -> list[dict[str, Any]]:
    return sorted(rows, key=lambda row: hashlib.sha256(
        namespace.encode("utf-8") + b"\0" + bytes.fromhex(row["request_id"])).digest())[:count]


def main() -> dict[str, Any]:
    started_cpu = time.process_time()
    started_wall = time.perf_counter()
    source_map_path = CAMPAIGN_DIR / "SOURCE-MAP-v01.json"
    source_map = json.loads(source_map_path.read_text(encoding="utf-8"))
    population_manifest_path = POPULATION_DIR / "POPULATION-MANIFEST-v02.json"
    population_manifest = json.loads(population_manifest_path.read_text(encoding="utf-8"))
    aliases_path = Path(source_map["native_release"]["path"]) / "ALIAS-SELECTION.json"
    aliases = json.loads(aliases_path.read_text(encoding="utf-8"))
    abi = feature_abi_hash(source_map)

    roots: dict[str, list[dict[str, Any]]] = {}
    for root in ("DEV-A", "DEV-B"):
        path = POPULATION_DIR / "public" / (root + ".jsonl")
        entry = population_manifest["files"]["public/" + root + ".jsonl"]
        if path.stat().st_size != entry["bytes"] or sha_file(path) != entry["sha256"]:
            raise ValueError("PUBLIC_ROOT_HASH_MISMATCH:" + root)
        roots[root] = read_rows(path)
        if len(roots[root]) != 128:
            raise ValueError("PUBLIC_ROOT_ROW_COUNT:" + root)

    first_light = choose(roots["DEV-A"], "FFG1-FIRST-LIGHT-v01", 32)
    rollouts = {root: choose(rows, "FFG1-ROLLOUT-START-v01:" + root, 32)
                for root, rows in roots.items()}
    static_features: dict[str, dict[str, str]] = {}
    first_light_features: dict[str, dict[str, str]] = {}
    for public in first_light:
        _, texts = build_state_views(public, aliases, abi)
        first_light_features.update(texts)
    static_views: dict[str, int] = {}
    candidates = 0
    for root, rows in roots.items():
        view_count = 0
        for public in rows:
            views, texts = build_state_views(public, aliases, abi)
            view_count += len(views)
            candidates += sum(len(menu["candidates"]) for menu in views)
            for key, packet in texts.items():
                prior = static_features.get(key)
                if prior is not None and prior != packet:
                    raise ValueError("FEATURE_KEY_COLLISION")
                static_features[key] = packet
        static_views[root] = view_count

    parity_keys = sorted(first_light_features, key=lambda key: hashlib.sha256(
        b"FFG1-FEATURE-PARITY-PANEL-v01\0" + bytes.fromhex(key)).digest())[:256]
    if len(parity_keys) != 256:
        raise ValueError("FIRST_LIGHT_PARITY_PANEL_SUPPORT")
    parity_rows = ((len(parity_keys) + 3) // 4) * 4
    static_encoder_rows = ((len(static_features) + 3) // 4) * 4
    parity_extra_rows = 3 * parity_rows  # native, independent, and repeat passes precede the cache extraction.
    first_light_menus = 32 * 9
    static_menu_count = sum(static_views.values())
    initial_head_rows = static_menu_count * 6 * HEAD_BLOCK
    first_light_parity_head_rows = first_light_menus * 6 * HEAD_BLOCK
    rollout_trajectories_ab = 64 * 5
    max_followup_contexts_ab = rollout_trajectories_ab * (DECISION_CAP - 1)
    rollout_head_rows_ab = max_followup_contexts_ab * 6 * HEAD_BLOCK
    rollout_feature_rows_ab = max_followup_contexts_ab * 36 * 6

    # DEV-C is intentionally excluded from this preparation read and forecast.
    conservative_feature_bound = static_encoder_rows + parity_extra_rows + rollout_feature_rows_ab
    conservative_head_bound = initial_head_rows + first_light_parity_head_rows + rollout_head_rows_ab
    if conservative_feature_bound > FEATURE_CAP:
        raise ValueError("CONSERVATIVE_ENCODER_ROW_FORECAST_EXCEEDS_CAP")
    if conservative_head_bound > HEAD_CAP:
        raise ValueError("CONSERVATIVE_HEAD_ROW_FORECAST_EXCEEDS_CAP")

    plan = {
        "schema": "ff-greenfield-i-run-plan-v1", "campaign": "ff-ub-greenfield-i-relational-engine-v01",
        "contract_root": "22ddb16ab66e1a604d38797b216d515c16a1469a5a66a720ca1038d36cb99454",
        "population_manifest_sha256": sha_file(population_manifest_path),
        "source_map_sha256": sha_file(source_map_path), "feature_abi_sha256": abi,
        "information_policy": {"runtime_reads_public_only": True, "historical_truth_opened": False,
                                "dev_c_rows_opened": False, "truth_evaluation_opened": False},
        "initial_surfaces": ["BASE_MIXED_12", "BASE_MIXED_24", "BASE_MIXED_36",
                             "PERMUTED_MIXED_36", "IDENTITY_SUBSTITUTED_MIXED_36",
                             "FORM_ORIGINAL_36", "FORM_CONTAINS_36", "FORM_PASSIVE_36",
                             "DUPLICATE_OCCURRENCE_37"],
        "first_light_request_ids": [row["request_id"] for row in first_light],
        "parity_panel_root": "DEV-A", "parity_panel_request_ids": [row["request_id"] for row in first_light],
        "parity_feature_keys": parity_keys,
        "rollout_start_request_ids": {root: [row["request_id"] for row in chosen_rows]
                                      for root, chosen_rows in rollouts.items()},
        "static_menu_counts": static_views, "static_initial_menu_count": static_menu_count,
        "static_initial_candidate_occurrences": candidates,
        "static_unique_feature_rows": len(static_features),
        "parity_feature_sample_rows": len(parity_keys),
        "encoder_forecast": {
            "static_cache_rows_padded_to_four": static_encoder_rows,
            "parity_extra_rows_including_repeat": parity_extra_rows,
            "ab_trajectory_upper_bound_rows": rollout_feature_rows_ab,
            "conservative_dev_ab_upper_bound": conservative_feature_bound,
            "hard_cap": FEATURE_CAP,
        },
        "head_forecast": {
            "static_initial_rows_with_64_row_head_blocks": initial_head_rows,
            "first_light_independent_selector_parity_rows": first_light_parity_head_rows,
            "ab_trajectory_upper_bound_rows": rollout_head_rows_ab,
            "conservative_dev_ab_upper_bound": conservative_head_bound,
            "hard_cap": HEAD_CAP,
        },
        "trajectory_bound": {"roots_in_development": ["DEV-A", "DEV-B"],
                             "starts_per_root": 32, "policies": 5,
                             "max_decisions_including_initial": DECISION_CAP,
                             "dev_c_deferred_until_selected_implementation_freeze": True},
        "feature_cache_max_bytes": FEATURE_CAP * 1536 * 4,
        "resource_inputs": {"population_manifest_sha256": sha_file(population_manifest_path),
                            "source_map_sha256": sha_file(source_map_path)},
        "created_cpu_seconds": time.process_time() - started_cpu,
        "created_wall_seconds": time.perf_counter() - started_wall,
        "model_contact": False, "tokenizer_contact": False, "cuda_initialized": False,
        "truth_scoring_opened": False,
    }
    RUN_DIR.mkdir(parents=True, exist_ok=True)
    if RUN_PLAN.exists():
        raise FileExistsError("RUN_PLAN_EXISTS; preserve and version forward")
    RUN_PLAN.write_text(json.dumps(plan, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return plan


if __name__ == "__main__":
    print(json.dumps(main(), indent=2, sort_keys=True))
