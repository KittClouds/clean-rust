#!/usr/bin/env python3
"""Capture or verify GE-03I parent, dependency, freeze, and fixture identities."""

from __future__ import annotations

import argparse
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path


REPO = Path(__file__).resolve().parents[3]
PARENT = REPO / "experiments" / "genesis-standalone-v01"
WORK = REPO / "experiments" / "genesis-inspect-v01"
REFERENCE = WORK / "GE03I-REFERENCE-MANIFEST-V01.json"
VERIFY_OUTPUT = WORK / "receipts" / "GE03I-REFERENCE-VERIFICATION-V01.json"
DEPENDENCY_CRATES = (
    "phoenix-analysis-contract",
    "phoenix-document-producer",
    "phoenix-graph-generation-v2",
    "phoenix-workspace",
    "phoenix-scene-contract",
    "phoenix-scene-archive",
    "phoenix-scene-product-index",
)
DEV_CRATES = ("phoenix-chunker",)
TEST_ENTRYPOINTS = {
    "genesis-compose/tests/composition_pipeline.rs",
    "genesis-compose/tests/ge03c_correspondence.rs",
    "genesis-graph/tests/independent_oracle.rs",
    "genesis-graph/tests/traversal_contract.rs",
    "genesis-verify/tests/rob02a_frozen_conformance.rs",
    "genesis-inspect/tests/cli_controls.rs",
}


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def file_record(path: Path, base: Path) -> dict[str, object]:
    return {
        "path": path.relative_to(base).as_posix(),
        "bytes": path.stat().st_size,
        "sha256": sha256(path),
    }


def rust_inventory() -> tuple[list[dict[str, object]], list[dict[str, object]]]:
    files = sorted((WORK / "crates").rglob("*.rs"))
    records: list[dict[str, object]] = []
    implementation: list[dict[str, object]] = []
    for path in files:
        rel = path.relative_to(WORK / "crates").as_posix()
        if rel == "genesis-inspect/tests/cli_controls.rs":
            category = "inspector_test_target"
        elif rel.startswith("genesis-inspect/"):
            category = "inspector_source"
        elif rel.startswith("genesis-compose/examples/") or rel.startswith(
            "genesis-phoenix-adapter/examples/"
        ):
            category = "example"
        elif rel in TEST_ENTRYPOINTS:
            category = "test_target"
        else:
            category = "parent_source"
            implementation.append(file_record(path, WORK))
        item = file_record(path, WORK)
        item["category"] = category
        records.append(item)
    return records, implementation


def external_inventory() -> tuple[list[dict[str, object]], list[dict[str, object]]]:
    roots = [
        REPO / "phoenix-native" / "crates" / name for name in DEPENDENCY_CRATES
    ] + [REPO / "rust-native" / "phoenix" / "crates" / name for name in DEV_CRATES]
    records: list[dict[str, object]] = []
    rust_records: list[dict[str, object]] = []
    for root in roots:
        if not (root / "Cargo.toml").is_file():
            raise FileNotFoundError(root / "Cargo.toml")
        records.append(file_record(root / "Cargo.toml", REPO))
        for path in sorted(root.rglob("*.rs")):
            item = file_record(path, REPO)
            item["crate"] = root.name
            records.append(item)
            rust_records.append(item)
    return records, rust_records


def freeze_inventory() -> list[dict[str, object]]:
    manifest = json.loads((WORK / "FREEZE_MANIFEST_V01.json").read_text("utf-8"))
    result: list[dict[str, object]] = []
    for row in manifest["modules"]:
        source = REPO / "experiments" / "genesis-gen-04" / "gen-engine-scale-w1" / row["path"]
        extracted = WORK / row["extracted_path"]
        source_hash = sha256(source)
        extracted_hash = sha256(extracted)
        result.append(
            {
                "source_path": source.relative_to(REPO).as_posix(),
                "source_sha256": source_hash,
                "extracted_path": extracted.relative_to(WORK).as_posix(),
                "extracted_sha256": extracted_hash,
                "manifest_sha256": row["source_sha256"],
                "byte_identical": source_hash == extracted_hash == row["source_sha256"],
            }
        )
    return result


def fixture_inventory() -> list[dict[str, object]]:
    root = WORK / "fixtures" / "ge03c" / "paired-r04"
    return [file_record(path, WORK) for path in sorted(root.rglob("*")) if path.is_file()]


def capture() -> dict[str, object]:
    rust_sources, implementation = rust_inventory()
    parent_sources = [
        row for row in rust_sources
        if row["category"] not in ("inspector_source", "inspector_test_target")
    ]
    inspector_sources = [row for row in rust_sources if row["category"] == "inspector_source"]
    inspector_tests = [row for row in rust_sources if row["category"] == "inspector_test_target"]
    parent_equal = []
    for row in parent_sources:
        rel = row["path"]
        original = PARENT / rel
        copied = WORK / rel
        parent_equal.append(
            {
                "path": rel,
                "original_sha256": sha256(original),
                "isolated_sha256": sha256(copied),
                "byte_identical": sha256(original) == sha256(copied),
            }
        )
    dependencies, dependency_sources = external_inventory()
    freeze = freeze_inventory()
    fixture = fixture_inventory()
    manifests = [
        "Cargo.toml",
        "Cargo.lock",
        ".cargo/config.toml",
        "crates/genesis-inspect/Cargo.toml",
        "FREEZE_MANIFEST_V01.json",
        "ci/verify-source-freeze.ps1",
        "ci/verify-goldens.ps1",
        "crates/genesis-compose/Cargo.toml",
        "crates/genesis-compose/src/correspondence.rs",
        "crates/genesis-compose/src/inspection.rs",
        "crates/genesis-compose/src/graph_trace.rs",
        "crates/genesis-compose/src/composition.rs",
        "crates/genesis-phoenix-adapter/Cargo.toml",
        "crates/genesis-phoenix-adapter/src/pgg2.rs",
        "crates/genesis-phoenix-adapter/src/sidecar.rs",
        "crates/genesis-phoenix-adapter/src/source_map.rs",
        "fixtures/ge03c/paired-r04/GE03C-FIXTURE-MANIFEST.json",
        "fixtures/ge03c/paired-r04/genesis-core.idx",
        "requests/ge03i-a001/inspect-doc6-transient.json",
        "requests/ge03i-a001/inspect-doc6-transient-metadata.json",
        "requests/ge03i-a001/inspect-doc6-sidecar.json",
        "schemas/GENESIS-INSPECT-REQUEST-v01.schema.json",
        "schemas/GENESIS-INSPECT-RECEIPT-v01.schema.json",
        "scripts/Invoke-GenesisInspect.ps1",
        "scripts/Invoke-BoundedCargo.ps1",
        "scripts/WinJobRunner.cs",
        "scripts/capture_reference.py",
        "scripts/inspect_golden_scope.py",
        "scripts/build_artifact_inventory.py",
        "GE03I-EXECUTION-CONTRACT-V01.md",
        "GE03I-INTERFACE-CONTRACT-V01.md",
        "GE03I-DEPENDENCY-CLOSURE-AUDIT-V01.md",
        "GE03I-TEST-INVENTORY-RECONCILIATION-V01.json",
        "GE03I-GE05-INHERITANCE-V01.md",
        "GE05-ENGINEERING-PROPOSAL-V01.md",
        "GE03I-CONFLUENCE-HANDOFF-V01.md",
        "GE03I-NEGATIVE-DATA-AND-RESIDUAL-LEDGER-V01.md",
        "GE03I-REFERENCE-MANIFEST-BASELINE-V01.json",
        "GE03I-REFERENCE-VERIFICATION-FAIL-R01.json",
        "GE03I-REFERENCE-VERIFICATION-FAIL-R02.json",
        "GE03I-RESOURCE-ENFORCEMENT-RECEIPT-V01.json",
        "GE03I-BUILD-MANIFEST-V01.json",
        "GE03I-VERIFICATION-STATUS-V01.json",
        "GE03I-ENGINEERING-DISPOSITION-V01.json",
        "GE03I-SUPERVISOR-HARD-CAP-FINDING-V01.md",
        "GE03I-ENGINEERING-CLOSEOUT-V01.md",
        "GE03I-CONNECTED-VERTICAL-SLICE-V01.json",
        "GE03I-DIRECT-API-PARITY-V01.json",
        "GE03I-PROVIDER-PARITY-V01.json",
        "GE03I-INDEPENDENT-TOPOLOGY-VERIFICATION-V01.json",
        "GE03I-IDENTITY-AND-PERMISSION-CONTROLS-V01.json",
        "GE03I-RECEIPT-AND-FAILURE-CONTROLS-V01.json",
        "GE03I-READ-ONLY-INTEGRITY-V01.json",
        "GE03I-WORKSPACE-REGRESSION-RECEIPT-V01.json",
        "GE03I-SCOPED-CLIPPY-RECEIPT-V01.json",
        "GE03I-GOLDEN-STATUS-V01.json",
        "GE03I-OPERATION-ECONOMICS-ATLAS-V01.json",
        "GE03I-FROZEN-MODULE-VERIFICATION-V01.json",
        "GE03I-REPAIR-ATTEMPT-R01.json",
        "receipts/ge03i-a001/supervisor-smoke/GE03I-SUPERVISOR-SMOKE-V01.json",
        "receipts/ge03i-a001/supervisor-smoke/GE03I-SUPERVISOR-MEMORY-CONTROL-V01.json",
        "receipts/ge03i-a001/supervisor-smoke/GE03I-SUPERVISOR-MEMORY-CONTROL-ERRATUM-R01.json",
        "receipts/ge03i-a001/supervisor-smoke/GE03I-SUPERVISOR-MEMORY-CONTROL-R02.json",
        "receipts/ge03i-a001/supervisor-smoke/GE03I-SUPERVISOR-MEMORY-CONTROL-R03.json",
        "receipts/ge03i-a001/supervisor-smoke/GE03I-SUPERVISOR-BASELINE-CONTROL-R03.json",
        "receipts/ge03i-a001/supervisor-smoke/GE03I-SUPERVISOR-BASELINE-CONTROL-R04.json",
        "experiments/genesis-gen-04/gen-engine/results/GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json",
    ]
    pinned = []
    for rel in manifests:
        path = (REPO / rel) if rel.startswith("experiments/genesis-gen-04/") else (WORK / rel)
        pinned.append(file_record(path, REPO))
    for rel in ("Cargo.toml", "Cargo.lock"):
        pinned.append(file_record(PARENT / rel, REPO))
    return {
        "schema": "genesis.ge03i.reference-manifest/v1",
        "captured_at_utc": datetime.now(timezone.utc).isoformat(),
        "attempt": "genesis-standalone-ge03i-20261204-a001",
        "parent_workspace": str(PARENT),
        "isolated_workspace": str(WORK),
        "parent_copy_check": {
            "rust_files_total": len(rust_sources),
            "parent_source_files": len(implementation),
            "inspector_source_files": len(inspector_sources),
            "inspector_test_target_files": len(inspector_tests),
            "expected_parent_source_files": 42,
            "test_target_files": sum(row["category"] == "test_target" for row in parent_sources),
            "example_files": sum(row["category"] == "example" for row in parent_sources),
            "all_parent_files_byte_identical": all(row["byte_identical"] for row in parent_equal),
            "files": parent_equal,
        },
        "parent_rust_inventory": parent_sources,
        "inspector_source_inventory": inspector_sources,
        "inspector_test_inventory": inspector_tests,
        "frozen_modules": {
            "expected": 13,
            "verified": sum(bool(row["byte_identical"]) for row in freeze),
            "files": freeze,
        },
        "path_dependency_sources": {
            "runtime_crates": list(DEPENDENCY_CRATES),
            "development_crates": list(DEV_CRATES),
            "rust_source_file_count": len(dependency_sources),
            "files": dependencies,
        },
        "pinned_reference_files": pinned,
        "paired_r04_fixture_files": fixture,
    }


def verify(reference: dict[str, object]) -> dict[str, object]:
    checks: list[dict[str, object]] = []
    for row in reference["inspector_source_inventory"]:
        path = WORK / row["path"]
        actual = sha256(path)
        checks.append({"path": row["path"], "expected": row["sha256"], "actual": actual, "match": actual == row["sha256"]})
    for row in reference["inspector_test_inventory"]:
        path = WORK / row["path"]
        actual = sha256(path)
        checks.append({"path": row["path"], "expected": row["sha256"], "actual": actual, "match": actual == row["sha256"]})
    for row in reference["parent_copy_check"]["files"]:
        path = WORK / row["path"]
        actual = sha256(path)
        checks.append({"path": row["path"], "expected": row["isolated_sha256"], "actual": actual, "match": actual == row["isolated_sha256"]})
        original = PARENT / row["path"]
        original_actual = sha256(original)
        checks.append({"path": str(original.relative_to(REPO)).replace("\\", "/"), "expected": row["original_sha256"], "actual": original_actual, "match": original_actual == row["original_sha256"]})
    for row in reference["frozen_modules"]["files"]:
        path = REPO / Path(row["source_path"])
        extracted = WORK / row["extracted_path"]
        expected = row["manifest_sha256"]
        checks.append({"path": row["extracted_path"], "expected": expected, "actual": sha256(extracted), "match": sha256(extracted) == expected})
        checks.append({"path": row["source_path"], "expected": expected, "actual": sha256(path), "match": sha256(path) == expected})
    for row in reference["path_dependency_sources"]["files"]:
        path = REPO / row["path"]
        actual = sha256(path)
        checks.append({"path": row["path"], "expected": row["sha256"], "actual": actual, "match": actual == row["sha256"]})
    for row in reference["paired_r04_fixture_files"]:
        path = WORK / row["path"]
        actual = sha256(path)
        checks.append({"path": row["path"], "expected": row["sha256"], "actual": actual, "match": actual == row["sha256"]})
    for row in reference["pinned_reference_files"]:
        path = REPO / row["path"]
        actual = sha256(path)
        checks.append({"path": row["path"], "expected": row["sha256"], "actual": actual, "match": actual == row["sha256"]})
    return {
        "schema": "genesis.ge03i.reference-verification/v1",
        "verified_at_utc": datetime.now(timezone.utc).isoformat(),
        "attempt": reference["attempt"],
        "checks": len(checks),
        "passed": sum(bool(row["match"]) for row in checks),
        "failed": sum(not bool(row["match"]) for row in checks),
        "results": checks,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    if args.verify:
        reference = json.loads(REFERENCE.read_text("utf-8"))
        result = verify(reference)
        VERIFY_OUTPUT.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
        print(json.dumps({key: result[key] for key in ("checks", "passed", "failed")}, indent=2))
        return 0 if result["failed"] == 0 else 1
    result = capture()
    if result["parent_copy_check"]["parent_source_files"] != 42:
        raise SystemExit("Expected 42 parent implementation sources; inventory differs")
    if not result["parent_copy_check"]["all_parent_files_byte_identical"]:
        raise SystemExit("Isolated copy differs from the parent before implementation")
    if result["frozen_modules"]["verified"] != 13:
        raise SystemExit("Frozen module identity verification failed")
    REFERENCE.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "parent_source_files": result["parent_copy_check"]["parent_source_files"],
        "total_rust_files": result["parent_copy_check"]["rust_files_total"],
        "frozen_modules": result["frozen_modules"]["verified"],
        "path_dependency_sources": result["path_dependency_sources"]["rust_source_file_count"],
        "fixture_files": len(result["paired_r04_fixture_files"]),
    }, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
