#!/usr/bin/env python3
"""Prepare or run only the three predeclared native ATLAS exactness controls.

Run in the x64 Visual Studio developer environment. No population is built or
queried. Existing manifests, source, target artifacts and ledgers are preserved.
"""
from __future__ import annotations

import argparse
import ctypes
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
RECEIPTS = ROOT / "receipts"
TARGET = Path(r"D:\atlas-i-target-00")
OUTPUT = Path(r"D:\atlas-i-output-atlas-i-v01")
LEDGER = Path(r"D:\atlas-i-ledger-atlas-i-v01.jsonl")
POLICY = RECEIPTS / "ATLAS-BOUNDED-CONTROLS-CAMPAIGN-POLICY-V03.json"
GIB = 1 << 30
COMMIT_CAP = 3 * GIB // 2
RESERVE = 4 * GIB

CONTROLS = (
    ("external-identity", "CV0", "atlas_external_identity_lookup_preserves_sparse_ids_and_unknowns"),
    ("cv0-channels", "CV0", "ig01m_posting_export_preserves_channels_ids_gaps_df_and_exact_impact_bits"),
    ("cv3-channels", "CV3", "atlas_cv3_channel_boundary_control_preserves_ids_and_exact_palette_bits"),
)


def module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot import {path}")
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def size(root: Path) -> int:
    total = 0
    def fail(exc):
        raise exc
    for directory, dirs, files in os.walk(root, followlinks=False, onerror=fail):
        for name in dirs + files:
            path = Path(directory) / name
            info = path.lstat()
            if path.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
                raise RuntimeError(f"unaccounted reparse point: {path}")
        total += sum((Path(directory) / name).stat().st_size for name in files)
    return total


def write_new(path: Path, obj: dict) -> None:
    with path.open("x", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, ensure_ascii=False, sort_keys=True, indent=2)
        f.write("\n")


def host() -> dict:
    class MemoryStatus(ctypes.Structure):
        _fields_ = [("length", ctypes.c_ulong), ("load", ctypes.c_ulong)] + [
            (name, ctypes.c_ulonglong) for name in
            ("total_phys", "avail_phys", "total_page", "avail_page", "total_virtual",
             "avail_virtual", "avail_extended")
        ]
    status = MemoryStatus()
    status.length = ctypes.sizeof(status)
    if not ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status)):
        raise RuntimeError("physical/commit headroom unavailable")
    result = {"available_physical_bytes": status.avail_phys,
              "available_commit_bytes": status.avail_page,
              "job_cap_bytes": COMMIT_CAP, "physical_reserve_bytes": RESERVE}
    if status.avail_phys < RESERVE + COMMIT_CAP or status.avail_page < COMMIT_CAP:
        raise RuntimeError(f"host admission refused: {result}")
    return result


def prepare() -> list[tuple[Path, str]]:
    if LEDGER.exists() or Path(str(LEDGER) + ".lock").exists() or POLICY.exists():
        raise RuntimeError("continuation already exists; do not overwrite or reset its ledger")
    if not TARGET.is_dir() or not OUTPUT.is_dir() or any(OUTPUT.iterdir()):
        raise RuntimeError("expected existing ATLAS target and empty output root")
    host()
    gate = module("atlas_gate_v2_prepare", HERE / "atlas_bound_run_v2.py")
    tree = module("atlas_tree_prepare", HERE / "atlas_source_manifest.py")
    actual = tree.build_manifest(ROOT / "source-atlas-i-v01")
    expected = json.loads((RECEIPTS / "ATLAS-SOURCE-TREE-MANIFEST-V02.json").read_text(encoding="utf-8"))
    if actual["tree_digest_sha256"] != expected["tree_digest_sha256"]:
        raise RuntimeError("source tree changed since V02 binding")
    # Prior offsets are conservative. Charge the existing target again because its
    # overlap with the older accounting is not established; never reset the budget.
    campaign_bytes = size(ROOT)
    target_bytes = size(TARGET)
    offsets = {
        "output_bytes": 68_115_326 + 65_536,
        "disk_bytes": 2_631_447_525 + campaign_bytes + target_bytes + 1_000_000,
        "supervised_seconds": 257.50332529950816 + 4.02601050026715,
        "known_write_bytes": 200_311_392 + 65_536,
        "unknown_write_invocations": 21,
    }
    limits = {"commit_limit": COMMIT_CAP, "output_ceiling": GIB - offsets["output_bytes"],
              "disk_growth_limit": 8 * GIB - offsets["disk_bytes"],
              "cumulative_seconds": 5000, "write_transfer_limit_bytes": GIB}
    if min(limits["output_ceiling"], limits["disk_growth_limit"]) <= 0:
        raise RuntimeError("inherited accounting leaves no budget")
    policy = {"schema": "genesis.atlas.campaign-policy/v1", "campaign_id": "monolith-iv-atlas-i-v01",
              "ledger": str(LEDGER), "output_root": str(OUTPUT),
              "accounting_roots": [str(OUTPUT), str(TARGET), str(ROOT)], "limits": limits,
              "resource_offsets": offsets,
              "accounting_note": "Existing target bytes conservatively charged again; prior unknown writes remain unknown."}
    write_new(POLICY, policy)
    policy_hash = digest(POLICY)
    fingerprint = gate.environment_fingerprint()
    templates = {arm: json.loads((RECEIPTS / f"ATLAS-{arm}-BOUND-CONTROLS-MANIFEST-V01.json").read_text(encoding="utf-8"))
                 for arm in ("CV0", "CV3")}
    snapshot = gate.tree_inventory(Path(templates["CV0"]["external_cache_root"]))
    results = []
    for label, arm, test in CONTROLS:
        manifest = templates[arm].copy()
        manifest.update({"run_id": f"atlas-bounded-{label}-v03", "campaign_id": policy["campaign_id"],
                         "campaign_policy_path": str(POLICY), "campaign_policy_sha256": policy_hash,
                         "limits": limits, "resource_offsets": offsets,
                         "environment_fingerprint": fingerprint, "external_cache_snapshot": snapshot,
                         "supervisor_sha256": digest(HERE / "atlas_supervisor_v3.py"),
                         "gate_sha256": digest(HERE / "atlas_bound_run_v2.py"),
                         "execution_class": "bounded native exactness control; no population workload"})
        manifest["command"] = [*manifest["command"],
            f"direct_runtime::ig01m_census_controls::{test}", "--", "--exact"]
        bindings = {os.path.normcase(str(Path(b["path"]).resolve())): b for b in manifest["bindings"]}
        auto = {os.path.normcase(str(p.resolve())) for p in
                (HERE / "atlas_supervisor_v3.py", HERE / "atlas_bound_run_v2.py")}
        for path in (POLICY, Path(__file__).resolve(), HERE / "atlas_supervisor.py", HERE / "atlas_bound_run_v3.py",
                     RECEIPTS / f"ATLAS-{arm}-BOUND-CONTROLS-MANIFEST-V01.json"):
            path = path.resolve()
            bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": digest(path)}
        manifest["bindings"] = [bindings[k] for k in sorted(bindings) if k not in auto]
        path = RECEIPTS / f"ATLAS-BOUNDED-{label.upper()}-MANIFEST-V03.json"
        write_new(path, manifest)
        results.append((path, digest(path)))
    return results


def execute(manifests: list[tuple[Path, str]]) -> None:
    for path, sha in manifests:
        admission = host()
        admission.update({"manifest": str(path), "manifest_sha256": sha, "unix_time": time.time()})
        write_new(RECEIPTS / f"{path.stem}-HOST.json", admission)
        log = OUTPUT / f"{path.stem}.log"
        with log.open("xb") as stream:
            proc = subprocess.run([sys.executable, "-B", str(HERE / "atlas_bound_run_v3.py"),
                                   str(path), "--manifest-sha256", sha],
                                  cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT)
        # A successful process without exactly one matched test is not qualification.
        with log.open("rb") as stream:
            matched = any(b"test result: ok. 1 passed; 0 failed;" in line for line in stream)
        receipt = {"manifest_sha256": sha, "gate_exit": proc.returncode,
                   "one_test_passed": matched, "log": str(log), "log_sha256": digest(log)}
        write_new(RECEIPTS / f"{path.stem}-RESULT.json", receipt)
        print(json.dumps(receipt), flush=True)
        if proc.returncode or not matched:
            raise RuntimeError("bounded control failed; preserve the ledger and log")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--execute", action="store_true", help="run the three exact-filter controls after preparation")
    args = parser.parse_args()
    manifests = prepare()
    print(json.dumps({"manifests": [(str(p), h) for p, h in manifests]}), flush=True)
    if args.execute:
        execute(manifests)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError, ValueError, KeyError) as exc:
        print(f"REFUSED: {exc}", file=sys.stderr)
        raise SystemExit(4)
