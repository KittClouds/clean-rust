#!/usr/bin/env python3
"""Bind and run the three exact controls with scoped Cargo cache accounting.

The earlier attempts remain in the same campaign ledger. The V04 gate rejected
the Cargo bookkeeping change; V05 separately pins all other cache metadata.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import prepare_atlas_bounded_controls_v3 as common
from observe_atlas_bounded_control import snapshot

HERE = Path(__file__).resolve().parent


def prepare():
    gate = common.module("atlas_gate_v4_prepare", HERE / "atlas_bound_run_v4.py")
    base = common.module("atlas_gate_v2_prepare", HERE / "atlas_bound_run_v2.py")
    supervisor = common.module("atlas_supervisor_read", HERE / "atlas_supervisor.py")
    _, rows = supervisor.load_ledger(common.LEDGER)
    done = [r for r in rows if r.get("record_type") == "invocation"]
    if len(done) != 3 or [r.get("invocation_index") for r in done] != [1, 2, 3]:
        raise RuntimeError("unexpected campaign ledger; inspect before resuming")
    common.host()
    fingerprint = base.environment_fingerprint()
    results = []
    for label, _, _ in common.CONTROLS:
        prior = common.RECEIPTS / f"ATLAS-BOUNDED-{label.upper()}-MANIFEST-V04.json"
        manifest = json.loads(prior.read_text(encoding="utf-8"))
        inventory, mutable = gate.cache_inventory(Path(manifest["external_cache_root"]).resolve())
        bindings = {os.path.normcase(str(Path(b["path"]).resolve())): b for b in manifest["bindings"]}
        for path in (prior, HERE / "atlas_bound_run_v4.py", Path(__file__).resolve(),
                     HERE / "observe_atlas_bounded_control.py"):
            path = path.resolve()
            bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}
        manifest.update({"run_id": f"atlas-bounded-{label}-v05", "bindings": [bindings[k] for k in sorted(bindings)],
                         "environment_fingerprint": fingerprint, "external_cache_snapshot": inventory,
                         "cargo_cache_metadata_policy": gate.POLICY, "cache_bookkeeping_at_binding": mutable,
                         "supersedes_manifest_sha256": common.digest(prior)})
        path = common.RECEIPTS / f"ATLAS-BOUNDED-{label.upper()}-MANIFEST-V05.json"
        common.write_new(path, manifest)
        results.append((path, common.digest(path)))
    return results


def execute(manifests):
    gate = common.module("atlas_gate_v4_observe", HERE / "atlas_bound_run_v4.py")
    for path, sha in manifests:
        admission = common.host()
        manifest = json.loads(path.read_text(encoding="utf-8"))
        cache_root = Path(manifest["external_cache_root"]).resolve()
        _, cache_before = gate.cache_inventory(cache_root)
        admission.update({"manifest_sha256": sha, "unix_time": time.time()})
        common.write_new(common.RECEIPTS / f"{path.stem}-HOST.json", admission)
        log = common.OUTPUT / f"{path.stem}.log"
        trace = common.OUTPUT / f"{path.stem}-PROCESS-TRACE.jsonl"
        started = time.monotonic()
        truncated = False
        with log.open("xb") as out, trace.open("x", encoding="utf-8", newline="\n") as events:
            proc = subprocess.Popen([sys.executable, "-B", str(HERE / "atlas_bound_run_v4.py"), str(path),
                                     "--manifest-sha256", sha], cwd=common.ROOT,
                                    stdout=out, stderr=subprocess.STDOUT)
            known, previous = {os.getpid(), proc.pid}, None
            while True:
                processes = snapshot()
                while True:
                    new = {pid for pid, (parent, _) in processes.items() if parent in known} - known
                    if not new:
                        break
                    known.update(new)
                live = sorted((pid, *processes[pid]) for pid in known if pid in processes)
                if live != previous and not truncated:
                    events.write(json.dumps({"elapsed_seconds": round(time.monotonic() - started, 3),
                                             "processes": live}, separators=(",", ":")) + "\n")
                    events.flush()
                    truncated = events.tell() >= 1 << 20
                    previous = live
                code = proc.poll()
                if code is not None:
                    break
                time.sleep(0.2)
        _, cache_after = gate.cache_inventory(cache_root)
        with log.open("rb") as stream:
            matched = any(b"test result: ok. 1 passed; 0 failed;" in line for line in stream)
        receipt = {"manifest_sha256": sha, "gate_exit": code, "one_test_passed": matched,
                   "log": str(log), "log_sha256": common.digest(log), "process_trace": str(trace),
                   "process_trace_sha256": common.digest(trace), "trace_truncated": truncated,
                   "cache_bookkeeping_before": cache_before, "cache_bookkeeping_after": cache_after,
                   "observer_sha256": common.digest(Path(__file__).resolve())}
        common.write_new(common.RECEIPTS / f"{path.stem}-RESULT.json", receipt)
        print(json.dumps(receipt), flush=True)
        if code or not matched:
            raise RuntimeError("control or gate failed; preserve the ledger and inspect")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--execute", action="store_true")
    args = parser.parse_args()
    manifests = prepare()
    print(json.dumps({"manifests": [(str(p), h) for p, h in manifests]}), flush=True)
    if args.execute:
        execute(manifests)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, KeyError) as exc:
        print(f"REFUSED: {exc}", file=sys.stderr)
        raise SystemExit(4)
