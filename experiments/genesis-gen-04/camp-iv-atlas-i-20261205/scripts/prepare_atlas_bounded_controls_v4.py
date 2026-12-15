#!/usr/bin/env python3
"""Bind the test-fixture-only source revision to the existing ATLAS policy/ledger.

Run from the x64 Visual Studio developer environment. The failed V03 invocation
and its original source and manifests are never rewritten.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
RECEIPTS = ROOT / "receipts"
OLD = ROOT / "source-atlas-i-v01"
NEW = ROOT / "source-atlas-i-v02"


def prepare():
    import prepare_atlas_bounded_controls_v3 as common
    gate = common.module("atlas_gate_v2_prepare", HERE / "atlas_bound_run_v2.py")
    tree = common.module("atlas_tree_prepare", HERE / "atlas_source_manifest.py")
    if not common.LEDGER.is_file() or Path(str(common.LEDGER) + ".lock").exists():
        raise RuntimeError("the existing campaign ledger must be present and unlocked")
    _, rows = common.module("atlas_supervisor_read", HERE / "atlas_supervisor.py").load_ledger(common.LEDGER)
    completions = [r for r in rows if r.get("record_type") == "invocation"]
    if len(completions) != 1 or completions[0].get("stop_reason") != "root_failed_with_descendants_active":
        raise RuntimeError("unexpected prior invocation; inspect the ledger before continuing")
    common.host()
    before, after = tree.build_manifest(OLD), tree.build_manifest(NEW)
    diff = tree.compare(after, before)
    if diff["changed_paths"] != ["src/direct_runtime.rs"] or diff["only_in_first"] or diff["only_in_second"]:
        raise RuntimeError(f"unexpected source differences: {diff}")
    tree_path = RECEIPTS / "ATLAS-SOURCE-TREE-MANIFEST-V03.json"
    common.write_new(tree_path, after)
    common.write_new(RECEIPTS / "ATLAS-SOURCE-TREE-V03-FIXTURE-DIFF.json", {
        "comparison": diff, "old_tree_sha256": before["tree_digest_sha256"],
        "new_tree_sha256": after["tree_digest_sha256"],
        "scope": "test-only raw DensePosting fixture constructors; no runtime changes",
    })
    fingerprint = gate.environment_fingerprint()
    results = []
    for label, _, _ in common.CONTROLS:
        prior = RECEIPTS / f"ATLAS-BOUNDED-{label.upper()}-MANIFEST-V03.json"
        manifest = json.loads(prior.read_text(encoding="utf-8"))
        old_root = os.path.normcase(str(OLD.resolve())) + os.sep
        bindings = {}
        for item in manifest["bindings"]:
            path = Path(item["path"]).resolve()
            if os.path.normcase(str(path)).startswith(old_root):
                path = NEW / path.relative_to(OLD)
            bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}
        for path in (prior, tree_path, HERE / "atlas_source_manifest.py", Path(__file__).resolve()):
            bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}
        manifest["bindings"] = [bindings[k] for k in sorted(bindings)]
        manifest["command"] = [str(x).replace(str(OLD), str(NEW)) for x in manifest["command"]]
        manifest["cwd"] = str(NEW)
        manifest["run_id"] = f"atlas-bounded-{label}-v04"
        manifest["source_tree"] = {"path": str(NEW), **{k: after[k] for k in
            ("identifier", "file_count", "total_bytes", "tree_digest_sha256")}}
        manifest["environment_fingerprint"] = fingerprint
        manifest["external_cache_snapshot"] = gate.tree_inventory(Path(manifest["external_cache_root"]))
        manifest["supersedes_manifest_sha256"] = common.digest(prior)
        path = RECEIPTS / f"ATLAS-BOUNDED-{label.upper()}-MANIFEST-V04.json"
        common.write_new(path, manifest)
        results.append((path, common.digest(path)))
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--execute", action="store_true")
    args = parser.parse_args()
    import prepare_atlas_bounded_controls_v3 as common
    manifests = prepare()
    print(json.dumps({"manifests": [(str(p), h) for p, h in manifests]}), flush=True)
    if args.execute:
        common.execute(manifests)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, KeyError) as exc:
        print(f"REFUSED: {exc}", file=sys.stderr)
        raise SystemExit(4)
