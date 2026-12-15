#!/usr/bin/env python3
"""Supervise only V3.3 synthetic failure-path controls; no corpus execution."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import prepare_atlas_bounded_controls_v3 as common

HERE = Path(__file__).resolve().parent
PRIOR = common.RECEIPTS / "ATLAS-V33-R02-QUALIFICATION-A001-MANIFEST.json"
TEST = common.ROOT / "qualification" / "test_atlas_handoff_v01.py"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--attempt", type=int, required=True)
    args = parser.parse_args()
    if not 1 <= args.attempt <= 999:
        raise ValueError("invalid attempt")
    admission = common.host()
    gate = common.module("atlas_gate_handoff_qual", HERE / "atlas_bound_run_v9.py")
    manifest = json.loads(PRIOR.read_text(encoding="utf-8"))
    inventory, mutable = gate.v4.cache_inventory(Path(manifest["external_cache_root"]).resolve())
    if inventory != manifest["external_cache_snapshot"]:
        raise RuntimeError("non-bookkeeping cache changed")
    bindings = {os.path.normcase(str(Path(b["path"]).resolve())): b for b in manifest["bindings"]}
    for path in (PRIOR, Path(__file__), TEST, HERE / "atlas_bound_run_v9.py", HERE / "atlas_source_manifest.py",
                 HERE / "atlas_supervisor_handoff_v01.py", HERE / "atlas_dependency_census_v01.py", gate.deps.RECEIPT,
                 HERE / "atlas_supervisor_v3_2.py", HERE / "atlas_supervisor_v3.py"):
        path = path.resolve(strict=True)
        bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}
    supervisor = HERE / "atlas_supervisor_v3_4.py"
    bindings.pop(os.path.normcase(str(supervisor.resolve())), None)
    name = f"ATLAS-HANDOFF-V01-QUALIFICATION-A{args.attempt:03}"
    path = common.RECEIPTS / f"{name}-MANIFEST.json"
    log = common.OUTPUT / f"{name}.log"
    receipt = common.RECEIPTS / f"{name}-RESULT.json"
    if any(p.exists() for p in (path, log, receipt)):
        raise RuntimeError("attempt already exists")
    manifest.update({"run_id": name.lower(), "command": [sys.executable, "-B", str(TEST)],
                     "bindings": [bindings[k] for k in sorted(bindings)],
                     "supervisor_sha256": common.digest(supervisor),
                     "environment_fingerprint": gate.base.environment_fingerprint(),
                     "cache_bookkeeping_at_binding": mutable,
                     "supersedes_manifest_sha256": common.digest(PRIOR),
                     "dependency_census": {"path": str(gate.deps.RECEIPT), "sha256": common.digest(gate.deps.RECEIPT)},
                     "execution_class": "synthetic compact transport and dependency closure controls only"})
    common.write_new(path, manifest)
    sha = common.digest(path)
    common.write_new(common.RECEIPTS / f"{name}-HOST.json", admission)
    start = time.monotonic()
    with log.open("xb") as stream:
        result = subprocess.run([sys.executable, "-B", str(HERE / "atlas_bound_run_v9.py"),
                                 str(path), "--manifest-sha256", sha], cwd=common.ROOT,
                                stdout=stream, stderr=subprocess.STDOUT, check=False)
    record = {"manifest_sha256": sha, "gate_exit": result.returncode, "log": str(log),
              "log_sha256": common.digest(log), "elapsed_seconds": time.monotonic() - start}
    common.write_new(receipt, record)
    print(json.dumps(record), flush=True)
    return result.returncode


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, RuntimeError, KeyError) as error:
        print(f"REFUSED: {error}", file=sys.stderr)
        raise SystemExit(4)
