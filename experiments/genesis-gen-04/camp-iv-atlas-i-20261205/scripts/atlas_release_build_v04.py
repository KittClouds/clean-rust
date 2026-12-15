#!/usr/bin/env python3
"""Build only the frozen ATLAS bridge instruments; never run a population."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

import prepare_atlas_bounded_controls_v3 as common

HERE = Path(__file__).resolve().parent
PRIOR = common.RECEIPTS / "ATLAS-HANDOFF-V01-QUALIFICATION-A001-MANIFEST.json"
SOURCE = common.ROOT / "source-atlas-i-v03"
BINS = ("idx_anatomy", "cv-native-timing", "gen-golden")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arm", choices=("cv0", "cv3"))
    parser.add_argument("--attempt", type=int, required=True)
    args = parser.parse_args()
    if not 1 <= args.attempt <= 999:
        raise ValueError("invalid attempt")
    admission = common.host()
    if shutil.disk_usage(common.TARGET).free < 2 << 30:
        raise RuntimeError("insufficient target-volume headroom")
    gate = common.module("atlas_gate_release", HERE / "atlas_bound_run_v9.py")
    base = common.module("atlas_base_release", HERE / "atlas_bound_run_v2.py")
    manifest = json.loads(PRIOR.read_text(encoding="utf-8"))
    inventory, mutable = gate.v4.cache_inventory(Path(manifest["external_cache_root"]).resolve())
    if inventory != manifest["external_cache_snapshot"]:
        raise RuntimeError("non-bookkeeping cache changed")
    bindings = {os.path.normcase(str(Path(b["path"]).resolve())): b for b in manifest["bindings"]}
    for path in (PRIOR, Path(__file__), HERE / "atlas_supervisor_v3.py",
                 HERE / "atlas_bound_run_v6.py", HERE / "atlas_bound_run_v9.py",
                 HERE / "atlas_small_stream_control_v03.py"):
        path = path.resolve(strict=True)
        bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}
    supervisor = HERE / "atlas_supervisor_v3_4.py"
    bindings.pop(os.path.normcase(str(supervisor.resolve())), None)
    name = f"ATLAS-RELEASE-BUILD-V04-{args.arm.upper()}-A{args.attempt:03}"
    path = common.RECEIPTS / f"{name}-MANIFEST.json"
    log = common.OUTPUT / f"{name}.log"
    receipt = common.RECEIPTS / f"{name}-RESULT.json"
    saved = {b: common.TARGET / f"atlas-v04-release-{args.arm}-{b}.exe" for b in BINS}
    if any(p.exists() for p in (path, log, receipt, *saved.values())):
        raise RuntimeError("existing attempt or saved binary; preserve and inspect")
    features = "idx_p2,ig01m_instrument" if args.arm == "cv0" else "ct1_ef,idx_p2_alchemist,ig01m_instrument"
    cargo_manifest = common.RECEIPTS / "ATLAS-RELEASE-BUILD-V01-CV0-A002-MANIFEST.json"
    bindings[os.path.normcase(str(cargo_manifest.resolve(strict=True)))] = {
        "path": str(cargo_manifest.resolve()), "sha256": common.digest(cargo_manifest)}
    cargo = json.loads(cargo_manifest.read_text(encoding="utf-8"))["command"][0]
    command = [cargo, "build", "--release", "--manifest-path", str(SOURCE / "Cargo.toml"),
               "--offline", "--locked", "--jobs", "1", "--no-default-features", "--features", features]
    for binary in BINS:
        command.extend(("--bin", binary))
    manifest.update({"run_id": name.lower(), "command": command, "cwd": str(SOURCE),
                     "bindings": [bindings[k] for k in sorted(bindings)],
                     "supervisor_sha256": common.digest(supervisor),
                     "environment_fingerprint": base.environment_fingerprint(),
                     "cache_bookkeeping_at_binding": mutable,
                     "supersedes_manifest_sha256": common.digest(PRIOR),
                     "execution_class": "release instrument build only; no research population execution"})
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
    if result.returncode == 0:
        record["binaries"] = []
        for binary, destination in saved.items():
            with (common.TARGET / "release" / f"{binary}.exe").open("rb") as src, destination.open("xb") as dst:
                shutil.copyfileobj(src, dst)
            record["binaries"].append({"path": str(destination), "sha256": common.digest(destination)})
    common.write_new(receipt, record)
    print(json.dumps(record), flush=True)
    return result.returncode


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, RuntimeError, KeyError) as error:
        print(f"REFUSED: {error}", file=sys.stderr)
        raise SystemExit(4)
