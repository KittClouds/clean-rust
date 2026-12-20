#!/usr/bin/env python3
"""V6 continuation with explicit source, policy and prelaunch reserve checks."""
from __future__ import annotations

import copy
import importlib.util
import os
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("atlas_gate_v4_preserved", HERE / "atlas_bound_run_v4.py")
if spec is None or spec.loader is None:
    raise RuntimeError("cannot load V4 gate")
v4 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(v4)
base = v4.v3.base
SUPERVISOR = HERE / "atlas_supervisor_v3_4.py"
base.SUPERVISOR = SUPERVISOR
tree_spec = importlib.util.spec_from_file_location("atlas_tree_v9", HERE / "atlas_source_manifest.py")
tree = importlib.util.module_from_spec(tree_spec)
tree_spec.loader.exec_module(tree)
dep_spec = importlib.util.spec_from_file_location("atlas_deps_v9", HERE / "atlas_dependency_census_v01.py")
deps = importlib.util.module_from_spec(dep_spec)
dep_spec.loader.exec_module(deps)
original_bindings = base.verify_bindings
original_assert = v4.v3.assert_row_qualified_v3


def verify_bindings(manifest, path, sha):
    checked = original_bindings(manifest, path, sha)
    present = {base.canonical(item["path"]) for item in checked}
    required = (Path(__file__), HERE / "atlas_bound_run_v4.py", HERE / "atlas_bound_run_v3.py",
                HERE / "atlas_bound_run_v2.py", HERE / "atlas_supervisor.py", SUPERVISOR,
                HERE / "atlas_source_manifest.py", HERE / "atlas_dependency_census_v01.py",
                HERE / "atlas_supervisor_handoff_v01.py", deps.RECEIPT)
    missing = [str(p) for p in required if base.canonical(p) not in present]
    if missing:
        raise base.GateRefusal(f"missing transitive source bindings: {missing}")
    return checked


def assert_qualified(manifest, rows, expected_index, process_exit):
    selected = [r for r in rows if r.get("record_type") == "invocation" and r.get("invocation_index") == expected_index]
    if len(selected) != 1:
        raise base.GateRefusal("expected one invocation")
    row = selected[0]
    if (row.get("supervisor_version") != "atlas-supervisor/v3.4"
            or row.get("campaign_policy_sha256") != manifest["campaign_policy_sha256"]
            or row.get("retained_snapshot_atomic") is not False
            or row.get("retained_snapshot_postflight_clean") is not True
            or not isinstance(row.get("retained_snapshot_vanished_by_root"), dict)):
        raise base.GateRefusal("V3.4 identity, policy or snapshot qualification missing")
    shadow = copy.deepcopy(rows)
    for r in shadow:
        if r.get("record_type") == "invocation" and r.get("invocation_index") == expected_index:
            r["supervisor_version"] = "atlas-supervisor/v3"
    result = original_assert(manifest, shadow, expected_index, process_exit)
    known = manifest["resource_offsets"]["known_write_bytes"]
    unknown = manifest["resource_offsets"]["unknown_write_invocations"]
    for r in rows:
        if r.get("record_type") != "invocation":
            continue
        if not (r.get("child_launched") is True or r.get("reconciled") is True):
            continue
        value = r.get("write_transfer_bytes")
        if r.get("write_measurement_complete") is True and type(value) is int and value >= 0:
            known += value
        else:
            unknown += 1
    result.update(supervisor_version="atlas-supervisor/v3.4",
                  known_job_write_transfer_cumulative_bytes=known, unknown_prior_write_invocations=unknown,
                  retained_snapshot_atomic=False,
                  retained_snapshot_vanished_by_root=row["retained_snapshot_vanished_by_root"])
    return result


def reserve_cache(manifest):
    header, rows = base.load_ledger(Path(manifest["ledger"]))
    if header is None:
        raise base.GateRefusal("existing campaign ledger required")
    def fail(exc):
        raise exc
    total = 0
    for root in [manifest["output_root"], *manifest["accounting_roots"]]:
        if not Path(root).is_dir():
            raise base.GateRefusal(f"accounting root unavailable: {root}")
        for directory, dirs, files in os.walk(root, followlinks=False, onerror=fail):
            for name in dirs + files:
                p = Path(directory) / name
                info = p.lstat()
                if p.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
                    raise base.GateRefusal(f"unaccounted reparse point: {p}")
            total += sum((Path(directory) / name).stat().st_size for name in files)
    current = max(0, total - int(header["disk_baseline_bytes"]))
    high = max([int(r.get("disk_growth_high_water_bytes") or 0) for r in rows
                if r.get("record_type") == "invocation"] or [0])
    if max(current, high) + v4.POLICY["max_bytes"] >= manifest["limits"]["disk_growth_limit"]:
        raise base.GateRefusal("prelaunch disk reserve for mutable Cargo cache unavailable")


def verify_tree(manifest):
    expected = manifest["source_tree"]
    closure = manifest["dependency_census"]
    if (Path(closure["path"]).resolve() != deps.RECEIPT.resolve()
            or tree.sha256_file(deps.RECEIPT) != closure["sha256"]):
        raise base.GateRefusal("dependency census identity mismatch")
    if deps.census() != __import__("json").loads(deps.RECEIPT.read_text(encoding="utf-8")):
        raise base.GateRefusal("path dependency or workspace manifest changed")
    command = manifest["command"]
    if len(command) > 1 and command[1] == "build":
        bound_manifest = Path(command[command.index("--manifest-path") + 1]).resolve()
        if bound_manifest != Path(expected["path"]).resolve() / "Cargo.toml":
            raise base.GateRefusal("build manifest outside censused source tree")
    actual = tree.build_manifest(Path(expected["path"]))
    for field in ("identifier", "file_count", "total_bytes", "tree_digest_sha256"):
        if actual[field] != expected[field]:
            raise base.GateRefusal(f"source tree census mismatch: {field}")


def compact_supervisor_args(manifest, manifest_path, sha):
    return [manifest["python_executable"], str(HERE / "atlas_supervisor_handoff_v01.py"), str(manifest_path), sha]


def main(argv=None):
    args = sys.argv[1:] if argv is None else argv
    try:
        path = Path(args[0]).resolve()
        sha = args[args.index("--manifest-sha256") + 1]
        manifest = base.read_manifest(path, sha)
        v4.v3.verify_campaign_policy(manifest)
        reserve_cache(manifest)
        verify_tree(manifest)
    except (OSError, ValueError, KeyError, IndexError, base.GateRefusal) as exc:
        print(f"REFUSED: prelaunch reserve or policy: {exc}", file=sys.stderr)
        return 4
    base.verify_bindings = verify_bindings
    v4.v3.assert_row_qualified_v3 = assert_qualified
    v4.v3.build_supervisor_args_v3 = compact_supervisor_args
    result = v4.main(args)
    try:
        verify_tree(manifest)
    except (OSError, ValueError, KeyError, tree.TreeRefusal, base.GateRefusal) as exc:
        print(f"REFUSED: postflight source tree: {exc}", file=sys.stderr)
        return 5
    return result


if __name__ == "__main__":
    raise SystemExit(main())
