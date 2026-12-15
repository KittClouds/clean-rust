#!/usr/bin/env python3
"""Build a metadata-only inventory of GE-03I artifacts, excluding fixture payloads."""

from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "GE03I-ARTIFACT-INVENTORY-V01.json"


def digest(path: Path) -> str:
    value = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            value.update(block)
    return value.hexdigest()


def eligible_paths() -> list[Path]:
    paths: set[Path] = set()
    for pattern in ("GE03I-*", "GE05-ENGINEERING-PROPOSAL-V01.md"):
        paths.update(path for path in ROOT.glob(pattern) if path.is_file())
    for relative in (
        "Cargo.toml",
        "Cargo.lock",
        ".cargo/config.toml",
        "FREEZE_MANIFEST_V01.json",
        "crates/genesis-inspect/Cargo.toml",
        "schemas/GENESIS-INSPECT-REQUEST-v01.schema.json",
        "schemas/GENESIS-INSPECT-RECEIPT-v01.schema.json",
    ):
        path = ROOT / relative
        if path.is_file():
            paths.add(path)
    paths.update((ROOT / "crates/genesis-inspect").rglob("*.rs"))
    paths.update((ROOT / "requests/ge03i-a001").rglob("*.json"))
    for name in (
        "Invoke-BoundedCargo.ps1",
        "Invoke-GenesisInspect.ps1",
        "WinJobRunner.cs",
        "capture_reference.py",
        "inspect_golden_scope.py",
        "build_artifact_inventory.py",
    ):
        path = ROOT / "scripts" / name
        if path.is_file():
            paths.add(path)
    paths.update((ROOT / "receipts/ge03i-a001").rglob("*"))
    return sorted(path for path in paths if path.is_file())


def artifact_class(path: Path) -> str:
    suffix = path.suffix.lower()
    if suffix in (".rs", ".ps1", ".py", ".cs"):
        return "source"
    if suffix == ".md":
        return "design_or_report"
    if suffix in (".toml", ".lock"):
        return "build_configuration"
    if "schema" in path.name.lower() or "request" in path.name.lower():
        return "interface_contract"
    if suffix == ".json":
        return "receipt_or_manifest"
    if suffix == ".log" or suffix == ".txt":
        return "diagnostic_record"
    return "artifact"


def main() -> int:
    files = [
        {
            "path": path.relative_to(ROOT).as_posix(),
            "bytes": path.stat().st_size,
            "sha256": digest(path),
            "artifact_class": artifact_class(path),
            "retention_class": "metadata_only",
            "library_eligible": path != OUTPUT,
        }
        for path in eligible_paths()
        if path != OUTPUT
    ]
    report = {
        "schema": "genesis.ge03i.artifact-inventory/v1",
        "attempt": "genesis-standalone-ge03i-20261204-a001",
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "inventory_file_self_hash": "omitted_to_avoid_self_reference",
        "library_registration_receipts": "append_only_submission_records_created_after_this_inventory; not included in this hash set",
        "fixture_payloads_included": False,
        "excluded_prefixes": ["fixtures/", "target/", "CARGO_HOME/", "environment_credentials/"],
        "retention": "metadata_only; files are hashed in place; no source or fixture payload is submitted by this inventory",
        "file_count": len(files),
        "files": files,
    }
    OUTPUT.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"file_count": len(files), "inventory_sha256": digest(OUTPUT)}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
