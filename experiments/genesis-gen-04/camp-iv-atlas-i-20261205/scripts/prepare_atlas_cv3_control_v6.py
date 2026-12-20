#!/usr/bin/env python3
"""Rebind only the failed CV3 test after a test-fixture-only source correction."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import sys

import prepare_atlas_bounded_controls_v3 as common
from prepare_atlas_bounded_controls_v5 import execute

HERE = Path(__file__).resolve().parent
OLD = common.ROOT / "source-atlas-i-v02"
NEW = common.ROOT / "source-atlas-i-v03"


def prepare():
    tree = common.module("atlas_tree_v6", HERE / "atlas_source_manifest.py")
    supervisor = common.module("atlas_supervisor_v6", HERE / "atlas_supervisor.py")
    gate = common.module("atlas_gate_v6", HERE / "atlas_bound_run_v4.py")
    base = common.module("atlas_base_v6", HERE / "atlas_bound_run_v2.py")
    _, rows = supervisor.load_ledger(common.LEDGER)
    done = [r for r in rows if r.get("record_type") == "invocation"]
    if len(done) != 6 or done[-1].get("exit_code") != 101:
        raise RuntimeError("unexpected ledger; inspect the prior CV3 failure")
    common.host()
    before, after = tree.build_manifest(OLD), tree.build_manifest(NEW)
    diff = tree.compare(after, before)
    if diff["changed_paths"] != ["src/direct_runtime.rs"] or diff["only_in_first"] or diff["only_in_second"]:
        raise RuntimeError(f"unexpected source differences: {diff}")
    marker = "    fn atlas_cv3_channel_boundary_control_preserves_ids_and_exact_palette_bits()"
    following = "    #[test]\n    fn ig01m_runtime_query_path"
    old = (OLD / "src/direct_runtime.rs").read_text(encoding="utf-8")
    new = (NEW / "src/direct_runtime.rs").read_text(encoding="utf-8")
    def outside_fixture(text):
        prefix, separator, rest = text.partition(marker)
        _, end, suffix = rest.partition(following)
        if not separator or not end:
            raise RuntimeError("cannot isolate CV3 fixture")
        return prefix, suffix
    if outside_fixture(old) != outside_fixture(new):
        raise RuntimeError("changes outside the CV3 test fixture")
    tree_path = common.RECEIPTS / "ATLAS-SOURCE-TREE-MANIFEST-V04.json"
    common.write_new(tree_path, after)
    common.write_new(common.RECEIPTS / "ATLAS-SOURCE-TREE-V04-FIXTURE-DIFF.json", {
        "comparison": diff, "old_tree_sha256": before["tree_digest_sha256"],
        "new_tree_sha256": after["tree_digest_sha256"], "scope": "CV3 test fixture only"})
    prior = common.RECEIPTS / "ATLAS-BOUNDED-CV3-CHANNELS-MANIFEST-V05.json"
    manifest = json.loads(prior.read_text(encoding="utf-8"))
    bindings = {}
    old_root = os.path.normcase(str(OLD.resolve())) + os.sep
    for item in manifest["bindings"]:
        path = Path(item["path"]).resolve()
        if os.path.normcase(str(path)).startswith(old_root):
            path = NEW / path.relative_to(OLD)
        bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}
    for path in (prior, tree_path, HERE / "atlas_source_manifest.py", Path(__file__).resolve()):
        bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}
    inventory, mutable = gate.cache_inventory(Path(manifest["external_cache_root"]).resolve())
    manifest.update({"run_id": "atlas-bounded-cv3-channels-v06", "cwd": str(NEW),
                     "bindings": [bindings[k] for k in sorted(bindings)],
                     "command": [str(x).replace(str(OLD), str(NEW)) for x in manifest["command"]],
                     "source_tree": {"path": str(NEW), **{k: after[k] for k in
                         ("identifier", "file_count", "total_bytes", "tree_digest_sha256")}},
                     "environment_fingerprint": base.environment_fingerprint(),
                     "external_cache_snapshot": inventory, "cache_bookkeeping_at_binding": mutable,
                     "supersedes_manifest_sha256": common.digest(prior)})
    path = common.RECEIPTS / "ATLAS-BOUNDED-CV3-CHANNELS-MANIFEST-V06.json"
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
