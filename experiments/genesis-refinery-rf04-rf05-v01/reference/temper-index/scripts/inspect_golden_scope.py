#!/usr/bin/env python3
"""Count the exact frozen-golden work before any suite is launched."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[3]
WORK = ROOT / "experiments" / "genesis-inspect-v01-a002"
GOLDEN = ROOT / "experiments" / "genesis-gen-04" / "gen-engine" / "results" / "GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json"
V02 = ROOT / "experiments" / "genesis-gen-04" / "developmental-inputs" / "gen04-dev-v02-mechanism-discrimination-20261129" / "track1_bundle.json"
S01_CORPUS = ROOT / "experiments" / "neon-standalone" / "instrument" / "s01_exhaustive_corpus.json"
S01_QUERIES = ROOT / "experiments" / "neon-standalone" / "instrument" / "s01_exhaustive_queries.json"
OUT = WORK / "receipts" / "ge03i-a002" / "GE03I-GOLDEN-PREFLIGHT-V01.json"


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    golden = json.loads(GOLDEN.read_text("utf-8"))
    bundle = json.loads(V02.read_text("utf-8"))
    corpus = json.loads(S01_CORPUS.read_text("utf-8"))
    queries = json.loads(S01_QUERIES.read_text("utf-8"))
    query_counts = {arm: {name: len(items) for name, items in sets.items()} for arm, sets in golden.items()}
    arm_names = sorted(golden)
    queries_per_arm = {arm: sum(query_counts[arm].values()) for arm in arm_names}
    suite_queries = sum(queries_per_arm.values())
    expected_sets = {"S01", "V02", "GE", "UNOBS"}
    if not arm_names or any(set(sets) != expected_sets for sets in query_counts.values()):
        raise SystemExit("Golden set layout differs from the inspected verifier contract")
    worlds = len(bundle["worlds"])
    engines_per_profile = 1 + worlds + 2
    receipt = {
        "schema": "genesis.ge03i.golden-preflight/v1",
        "attempt": "genesis-standalone-ge03i-20261204-a002",
        "status": "preflight_complete_suites_not_run",
        "suite_commands": [
            {"profile": "W1-H / IDX-P1", "features": "o1_compact,w1_active,idx_p1", "cargo_run_commands": 1},
            {"profile": "W1-E / IDX-P1", "features": "o1_compact,w1_active,w1_e,idx_p1", "cargo_run_commands": 1},
        ],
        "golden_bundle_sha256": digest(GOLDEN),
        "v02_fixture_sha256": digest(V02),
        "s01_corpus_sha256": digest(S01_CORPUS),
        "s01_query_sha256": digest(S01_QUERIES),
        "arms": arm_names,
        "query_counts_by_arm_and_set": query_counts,
        "query_invocations_by_arm": queries_per_arm,
        "query_invocations_per_suite": suite_queries,
        "total_query_invocations_two_suites": 2 * suite_queries,
        "fixture_construction_accounting": {
            "v02_world_count": worlds,
            "gen_engine_builds_per_suite": len(arm_names) * engines_per_profile,
            "gen_engine_builds_two_suites": 2 * len(arm_names) * engines_per_profile,
            "s01_passage_records_constructed_per_suite": len(corpus["docs"]),
            "s01_query_records_loaded_per_suite": len(queries["queries"]),
            "meaning": "GenEngine fixture constructions counted separately from query invocations and source fixture records.",
        },
        "frozen_configuration": {
            "test_targets": 2,
            "feature_profiles": ["W1-H / IDX-P1", "W1-E / IDX-P1"],
            "fixture_edits": 0,
            "expected_checks_per_suite": 7120,
            "expected_checks_total": 14240,
        },
    }
    if any(value != 1424 for value in queries_per_arm.values()) or suite_queries != 7120:
        raise SystemExit("The frozen suite is not exactly 7,120 checks per profile")
    if receipt["fixture_construction_accounting"]["gen_engine_builds_per_suite"] != 615:
        raise SystemExit("Unexpected GenEngine fixture construction count")
    OUT.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({key: receipt[key] for key in ("status", "query_invocations_by_arm", "query_invocations_per_suite", "total_query_invocations_two_suites", "fixture_construction_accounting")}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
