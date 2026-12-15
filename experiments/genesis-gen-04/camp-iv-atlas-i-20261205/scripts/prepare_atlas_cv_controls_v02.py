#!/usr/bin/env python3
"""Supersede unlaunched CV-control manifests with a host-admitted lower commit cap."""
from __future__ import annotations

import importlib.util
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
RECEIPTS = ROOT / "receipts"
V01 = [
    ("ATLAS-CV0-BOUND-CONTROLS-MANIFEST-V01.json", "ATLAS-CV0-BOUND-CONTROLS-MANIFEST-V02.json",
     "atlas-cv0-native-controls-v02"),
    ("ATLAS-CV3-BOUND-CONTROLS-MANIFEST-V01.json", "ATLAS-CV3-BOUND-CONTROLS-MANIFEST-V02.json",
     "atlas-cv3-native-controls-v02"),
]
GIB = 1 << 30
COMMIT_CAP = (3 * GIB) // 2


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main() -> int:
    source_tool = load_module("atlas_cv_prepare_v01", HERE / "prepare_atlas_cv_controls_v01.py")
    gate = load_module("atlas_bound_gate", HERE / "atlas_bound_run_v2.py")
    environment = gate.environment_fingerprint()
    cargo_home = Path(source_tool.CARGO_HOME)
    cache_snapshot = gate.tree_inventory(cargo_home)
    ledger = Path(source_tool.LEDGER)
    output = Path(source_tool.OUTPUT)
    if ledger.exists() or Path(str(ledger) + ".lock").exists():
        raise RuntimeError("the V01 ledger has started; do not supersede it")
    if not output.is_dir() or any(output.iterdir()):
        raise RuntimeError("the V01 output root is not empty; do not supersede it")
    for old_name, new_name, run_id in V01:
        old_path = RECEIPTS / old_name
        new_path = RECEIPTS / new_name
        if new_path.exists():
            raise RuntimeError(f"append-only V02 manifest already exists: {new_path}")
        old = json.loads(old_path.read_text(encoding="utf-8"))
        old_digest = source_tool.digest_file(old_path)
        old["supersedes_manifest_sha256"] = old_digest
        old["run_id"] = run_id
        old["limits"]["commit_limit"] = COMMIT_CAP
        old["host_admission_policy"] = {
            "minimum_physical_free_bytes": COMMIT_CAP + (4 * GIB),
            "reserved_physical_bytes": 4 * GIB,
            "admitted_process_commit_cap_bytes": COMMIT_CAP,
            "minimum_commit_headroom_bytes": COMMIT_CAP,
            "measurement": "re-read immediately before each supervised invocation",
        }
        old["environment_fingerprint"] = environment
        old["external_cache_snapshot"] = cache_snapshot
        bindings = {str(item["path"]).casefold(): item for item in old["bindings"]}
        for path in (old_path, Path(__file__).resolve()):
            entry = source_tool.binding(path)
            bindings[entry["path"].casefold()] = entry
        old["bindings"] = [bindings[key] for key in sorted(bindings)]
        source_tool.atomic_json(new_path, old)
        print(json.dumps({
            "manifest": str(new_path),
            "sha256": source_tool.digest_file(new_path),
            "run_id": run_id,
            "supersedes_manifest_sha256": old_digest,
            "commit_limit_bytes": COMMIT_CAP,
            "bound_file_count": len(old["bindings"]),
            "environment_fingerprint_sha256": environment["sha256"],
        }, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError, ValueError, KeyError, TypeError) as error:
        print(f"REFUSED: {error}", file=sys.stderr)
        raise SystemExit(4)
