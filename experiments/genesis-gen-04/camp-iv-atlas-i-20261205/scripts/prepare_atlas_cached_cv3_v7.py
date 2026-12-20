#!/usr/bin/env python3
"""Qualify the unchanged CV3 control from its already-built test artifact.

The V06 test passed, but linker-spawned vctip remained in the job and the
supervisor correctly refused completion. No source or policy is changed.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import sys

import prepare_atlas_bounded_controls_v3 as common
from prepare_atlas_bounded_controls_v5 import execute

HERE = Path(__file__).resolve().parent


def prepare():
    supervisor = common.module("atlas_supervisor_v7", HERE / "atlas_supervisor.py")
    gate = common.module("atlas_gate_v7", HERE / "atlas_bound_run_v4.py")
    base = common.module("atlas_base_v7", HERE / "atlas_bound_run_v2.py")
    _, rows = supervisor.load_ledger(common.LEDGER)
    done = [r for r in rows if r.get("record_type") == "invocation"]
    if len(done) != 7 or done[-1].get("stop_reason") != "descendant_completion_timeout":
        raise RuntimeError("unexpected ledger; inspect the CV3 stop")
    common.host()
    prior = common.RECEIPTS / "ATLAS-BOUNDED-CV3-CHANNELS-MANIFEST-V06.json"
    result = common.RECEIPTS / "ATLAS-BOUNDED-CV3-CHANNELS-MANIFEST-V06-RESULT.json"
    receipt = json.loads(result.read_text(encoding="utf-8"))
    trace = Path(receipt["process_trace"])
    if (not receipt["one_test_passed"] or receipt["gate_exit"] != 5
            or common.digest(trace) != receipt["process_trace_sha256"]
            or "vctip.exe" not in trace.read_text(encoding="utf-8")):
        raise RuntimeError("prior CV3 evidence does not establish the linker-descendant stop")
    manifest = json.loads(prior.read_text(encoding="utf-8"))
    bindings = {os.path.normcase(str(Path(b["path"]).resolve())): b for b in manifest["bindings"]}
    for path in (prior, result, trace, Path(__file__).resolve()):
        path = path.resolve()
        bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}
    inventory, mutable = gate.cache_inventory(Path(manifest["external_cache_root"]).resolve())
    if inventory != manifest["external_cache_snapshot"]:
        raise RuntimeError("non-bookkeeping cache changed since V06")
    manifest.update({"run_id": "atlas-bounded-cv3-cached-v07", "bindings": [bindings[k] for k in sorted(bindings)],
                     "environment_fingerprint": base.environment_fingerprint(),
                     "cache_bookkeeping_at_binding": mutable, "supersedes_manifest_sha256": common.digest(prior),
                     "repeat_reason": "V06 native test passed but job did not drain; qualify cached execution only",
                     "environment_note": "Process-local VS developer-shell telemetry opt-out; no machine settings changed"})
    path = common.RECEIPTS / "ATLAS-BOUNDED-CV3-CACHED-MANIFEST-V07.json"
    common.write_new(path, manifest)
    return [(path, common.digest(path))]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--execute", action="store_true")
    args = parser.parse_args()
    try:
        manifests = prepare()
        print(json.dumps({"manifests": [(str(p), h) for p, h in manifests]}), flush=True)
        if args.execute:
            execute(manifests)
    except (OSError, RuntimeError, ValueError, KeyError) as exc:
        print(f"REFUSED: {exc}", file=sys.stderr)
        raise SystemExit(4)
