#!/usr/bin/env python3
"""Bounded native stream control using the V3.2 snapshot supervisor."""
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
PRIOR = common.RECEIPTS / "ATLAS-BOUNDED-CV3-CACHED-MANIFEST-V07.json"
SOURCE = common.ROOT / "source-atlas-i-v03"
STEM = "ATLAS-SMALL-STREAM-V03"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("build-cv0", "build-cv3", "run-cv0", "run-cv3",
                                            "compare-postings", "compare-occurrences"))
    parser.add_argument("--attempt", type=int, required=True)
    parser.add_argument("--build-attempt", type=int, default=1)
    args = parser.parse_args()
    if not (1 <= args.attempt <= 999 and 1 <= args.build_attempt <= 999):
        raise ValueError("attempt must be 1..999")
    admission = common.host()
    if shutil.disk_usage(common.TARGET).free < 2 << 30:
        raise RuntimeError("insufficient target-volume headroom")
    gate = common.module("atlas_gate_small_v03", HERE / "atlas_bound_run_v6.py")
    base = common.module("atlas_base_small_v03", HERE / "atlas_bound_run_v2.py")
    manifest = json.loads(PRIOR.read_text(encoding="utf-8"))
    inventory, mutable = gate.v4.cache_inventory(Path(manifest["external_cache_root"]).resolve())
    if inventory != manifest["external_cache_snapshot"]:
        raise RuntimeError("non-bookkeeping cache changed")
    bindings = {os.path.normcase(str(Path(b["path"]).resolve())): b for b in manifest["bindings"]}

    def bind(path: Path):
        path = path.resolve(strict=True)
        bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}

    for path in (PRIOR, Path(__file__), HERE / "atlas_small_stream_control_v01.py",
                 HERE / "atlas_stream_verify.py", HERE / "atlas_supervisor_v3.py",
                 HERE / "atlas_bound_run_v6.py", HERE / "atlas_bound_run_v5.py",
                 HERE / "atlas_small_stream_control_v02.py", HERE / "atlas_supervisor_v3_1.py"):
        bind(path)
    supervisor = HERE / "atlas_supervisor_v3_2.py"
    # The gate binds its supervisor separately; avoid a duplicate binding.
    bindings.pop(os.path.normcase(str(supervisor.resolve())), None)
    stage = args.stage
    name = f"{STEM}-{stage.upper()}-A{args.attempt:03}"
    path = common.RECEIPTS / f"{name}-MANIFEST.json"
    log = common.OUTPUT / f"{name}.log"
    receipt = common.RECEIPTS / f"{name}-RESULT.json"
    if any(p.exists() for p in (path, log, receipt)):
        raise RuntimeError("attempt already exists")
    cmd = manifest["command"]
    if stage.startswith("build-"):
        features = "idx_p2,ig01m_instrument" if stage.endswith("cv0") else "ct1_ef,idx_p2_alchemist,ig01m_instrument"
        cmd = [cmd[0], "build", "--manifest-path", str(SOURCE / "Cargo.toml"),
               "--offline", "--locked", "--jobs", "1", "--no-default-features",
               "--features", features, "--bin", "idx_anatomy"]
    elif stage.startswith("run-"):
        arm = stage.removeprefix("run-")
        exe = common.TARGET / f"atlas-small-{arm}.exe"
        build = common.RECEIPTS / f"{STEM}-BUILD-{arm.upper()}-A{args.build_attempt:03}-RESULT.json"
        built = json.loads(build.read_text(encoding="utf-8"))
        if built["gate_exit"] or common.digest(exe) != built["binary_sha256"]:
            raise RuntimeError("unqualified binary")
        bind(exe)
        bind(build)
        out = common.OUTPUT / f"atlas-small-{arm}.json"
        if any(common.OUTPUT.glob(f"atlas-small-{arm}.json*")):
            raise RuntimeError("native output already exists")
        cmd = [str(exe), "mixed", "102", "64", str(out), f"atlas-small-{arm}-v03",
               "reference", "unused", "unused", "exact_capacity"]
    else:
        kind = stage.removeprefix("compare-")
        a = common.OUTPUT / f"atlas-small-cv0.json.{kind}.ig01m.bin"
        b = common.OUTPUT / f"atlas-small-cv3.json.{kind}.ig01m.bin"
        bind(a)
        bind(b)
        cmd = [sys.executable, "-B", str(HERE / "atlas_stream_verify.py"),
               "compare", str(a), str(b), "--kind", kind]
    manifest.update({"run_id": name.lower(), "command": cmd, "cwd": str(SOURCE),
                     "bindings": [bindings[k] for k in sorted(bindings)],
                     "supervisor_sha256": common.digest(supervisor),
                     "environment_fingerprint": base.environment_fingerprint(),
                     "cache_bookkeeping_at_binding": mutable,
                     "supersedes_manifest_sha256": common.digest(PRIOR),
                     "execution_class": "bounded synthetic native stream control; no scale admission"})
    common.write_new(path, manifest)
    sha = common.digest(path)
    common.write_new(common.RECEIPTS / f"{name}-HOST.json", admission)
    start = time.monotonic()
    with log.open("xb") as stream:
        result = subprocess.run([sys.executable, "-B", str(HERE / "atlas_bound_run_v6.py"),
                                 str(path), "--manifest-sha256", sha], cwd=common.ROOT,
                                stdout=stream, stderr=subprocess.STDOUT, check=False)
    record = {"manifest_sha256": sha, "gate_exit": result.returncode, "log": str(log),
              "log_sha256": common.digest(log), "elapsed_seconds": time.monotonic() - start}
    if stage.startswith("build-") and result.returncode == 0:
        arm = stage.removeprefix("build-")
        built = common.TARGET / "debug" / "idx_anatomy.exe"
        saved = common.TARGET / f"atlas-small-{arm}.exe"
        with built.open("rb") as src, saved.open("xb") as dst:
            shutil.copyfileobj(src, dst)
        record.update({"binary": str(saved), "binary_sha256": common.digest(saved)})
    common.write_new(receipt, record)
    print(json.dumps(record), flush=True)
    return result.returncode


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, RuntimeError, KeyError) as error:
        print(f"REFUSED: {error}", file=sys.stderr)
        raise SystemExit(4)
