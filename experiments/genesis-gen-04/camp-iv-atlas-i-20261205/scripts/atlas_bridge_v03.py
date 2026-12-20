#!/usr/bin/env python3
"""Run only the frozen SCALE100K bridge and its separately measured controls."""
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
PRIOR = common.RECEIPTS / "ATLAS-HANDOFF-V01-QUALIFICATION-A001-MANIFEST.json"
WORKSPACE = common.ROOT.parents[2]
GOLDEN_INPUTS = (
    "experiments/neon-standalone/instrument/s01_exhaustive_corpus.json",
    "experiments/neon-standalone/instrument/s01_exhaustive_queries.json",
    "experiments/genesis-gen-04/developmental-inputs/gen04-dev-v02-mechanism-discrimination-20261129/track1_bundle.json",
    "experiments/genesis-gen-00/data/gen00-t1-diagnostic-ge-v02.json",
    "experiments/genesis-gen-00/data/gen00-t1-diag-unobservable-v02.json",
    "experiments/genesis-gen-04/gen-engine/results/GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json",
)
PROSE_INPUTS = (
    "experiments/genesis-gen-04/gen-engine/fob-v4/bench-dev/LONGPROSE_DEV_V01_SECTIONS.json",
    "experiments/genesis-gen-04/gen-engine/fob-v4/bench-dev/LONGPROSE_DEV_V01_SMOKE_QUERIES.json",
)
SCALE_SHA = "76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef"
PROTOCOL = common.ROOT / "ATLAS-SCALE100K-BRIDGE-PROTOCOL-V01.md"


def require_result(stem):
    candidates = [common.RECEIPTS / f"ATLAS-BRIDGE-{v}-{stem}-RESULT.json" for v in ("V01", "V02")]
    path = next((p for p in candidates if p.exists() and json.loads(p.read_text(encoding="utf-8"))["gate_exit"] == 0), candidates[0])
    result = json.loads(path.read_text(encoding="utf-8"))
    if result["gate_exit"] != 0:
        raise RuntimeError(f"unqualified prerequisite: {stem}")
    return path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("reference", "compare", "verify-postings", "verify-occurrences",
                        "golden-cv0", "golden-cv3", "timing-cv0", "timing-cv3", "scale250-cv0", "scale250-cv3"))
    parser.add_argument("--review", required=True, type=Path)
    parser.add_argument("--attempt", required=True, type=int)
    parser.add_argument("--block", type=int, default=1)
    args = parser.parse_args()
    if not (1 <= args.attempt <= 999 and 1 <= args.block <= 6):
        raise ValueError("invalid attempt or paired block")
    admission = common.host()
    gate = common.module("atlas_bridge_gate", HERE / "atlas_bound_run_v9.py")
    manifest = json.loads(PRIOR.read_text(encoding="utf-8"))
    review = json.loads(args.review.read_text(encoding="utf-8"))
    if (review.get("decision") != "supportable" or review.get("gate_sha256") != common.digest(HERE / "atlas_bound_run_v9.py")
            or review.get("supervisor_sha256") != common.digest(HERE / "atlas_supervisor_v3_4.py")
            or review.get("qualification_manifest_sha256") != common.digest(PRIOR)):
        raise RuntimeError("exact independently reviewed instrument required")
    inventory, mutable = gate.v4.cache_inventory(Path(manifest["external_cache_root"]).resolve())
    if inventory != manifest["external_cache_snapshot"]:
        raise RuntimeError("non-bookkeeping cache changed")
    bindings = {os.path.normcase(str(Path(b["path"]).resolve())): b for b in manifest["bindings"]}

    def bind(path):
        path = Path(path).resolve(strict=True)
        bindings[os.path.normcase(str(path))] = {"path": str(path), "sha256": common.digest(path)}

    for path in (PRIOR, Path(__file__), args.review, PROTOCOL, HERE / "atlas_bound_run_v9.py",
                 HERE / "atlas_supervisor_handoff_v01.py", HERE / "atlas_dependency_census_v01.py",
                 HERE / "atlas_stream_verify.py"):
        bind(path)
    binaries = {}
    for arm in ("cv0", "cv3"):
        build_attempt = 1 if arm == "cv0" else 2
        receipt = common.RECEIPTS / f"ATLAS-RELEASE-BUILD-V04-{arm.upper()}-A{build_attempt:03}-RESULT.json"
        data = json.loads(receipt.read_text(encoding="utf-8"))
        if data["gate_exit"] != 0:
            raise RuntimeError("unqualified release build")
        bind(receipt)
        for item in data["binaries"]:
            path = Path(item["path"])
            if common.digest(path) != item["sha256"]:
                raise RuntimeError("release binary changed")
            bind(path)
            binaries[arm, path.name.removeprefix(f"atlas-v04-release-{arm}-").removesuffix(".exe")] = path
    name = f"ATLAS-BRIDGE-V03-{args.stage.upper()}-B{args.block:02}-A{args.attempt:03}"
    path = common.RECEIPTS / f"{name}-MANIFEST.json"
    log = common.OUTPUT / f"{name}.log"
    result_path = common.RECEIPTS / f"{name}-RESULT.json"
    out = common.OUTPUT / f"{name}.json"
    ref = common.OUTPUT / "ATLAS-BRIDGE-V01-REFERENCE-B01-A001.json"
    if any(p.exists() for p in (path, log, result_path, out)):
        raise RuntimeError("attempt already exists")
    if args.stage in ("reference", "compare"):
        arm = "cv0" if args.stage == "reference" else "cv3"
        role = args.stage
        if role == "compare":
            bind(require_result("REFERENCE-B01-A001"))
            for kind in ("postings", "occurrences"):
                bind(Path(str(ref) + f".{kind}.ig01m.bin"))
            bind(ref)
        cmd = [str(binaries[arm, "idx_anatomy"]), "mixed", "102", "100000", str(out), name,
               role, str(ref) + ".postings.ig01m.bin", str(ref) + ".occurrences.ig01m.bin", "exact_capacity"]
    elif args.stage.startswith("verify-"):
        bind(require_result("REFERENCE-B01-A001"))
        kind = args.stage.removeprefix("verify-")
        stream = Path(str(ref) + f".{kind}.ig01m.bin")
        bind(stream)
        bind(ref)
        cmd = [sys.executable, "-B", str(HERE / "atlas_stream_verify.py"), "verify", str(stream),
               "--kind", kind, "--source", SCALE_SHA]
    elif args.stage.startswith("golden-"):
        for prerequisite in ("COMPARE-B01-A001", "VERIFY-POSTINGS-B01-A002", "VERIFY-OCCURRENCES-B01-A001"):
            bind(require_result(prerequisite))
        arm = args.stage.removeprefix("golden-")
        for item in GOLDEN_INPUTS:
            bind(WORKSPACE / item)
        cmd = [str(binaries[arm, "gen-golden"]), "verify"]
    elif args.stage.startswith("scale250-"):
        bind(common.ROOT / "ATLAS-PREDICTION-250K-V01.json")
        for block in range(1, 7):
            for arm in ("CV0", "CV3"):
                bind(require_result(f"TIMING-{arm}-B{block:02}-A001"))
        arm = args.stage.removeprefix("scale250-")
        cmd = [str(binaries[arm, "idx_anatomy"]), "mixed", "102", "250000", str(out), name,
               "none", "unused", "unused", "exact_capacity"]
    else:
        for prerequisite in ("GOLDEN-CV0-B01-A001", "GOLDEN-CV3-B01-A001"):
            bind(require_result(prerequisite))
        arm = args.stage.removeprefix("timing-")
        order = ("cv0", "cv3") if args.block % 2 else ("cv3", "cv0")
        if args.block > 1:
            for previous in (("cv0", "cv3") if (args.block - 1) % 2 else ("cv3", "cv0")):
                bind(require_result(f"TIMING-{previous.upper()}-B{args.block - 1:02}-A001"))
        if arm == order[1]:
            bind(require_result(f"TIMING-{order[0].upper()}-B{args.block:02}-A001"))
        cmd = [str(binaries[arm, "cv-native-timing"]), "scale", str(args.block), arm.upper(), str(out)]
    manifest.update({"run_id": name.lower(), "command": cmd, "cwd": str(WORKSPACE),
                     "bindings": [bindings[k] for k in sorted(bindings)],
                     "supervisor_sha256": common.digest(HERE / "atlas_supervisor_v3_4.py"),
                     "environment_fingerprint": gate.base.environment_fingerprint(),
                     "cache_bookkeeping_at_binding": mutable, "execution_class": "SCALE100K frozen bridge"})
    common.write_new(path, manifest)
    sha = common.digest(path)
    common.write_new(common.RECEIPTS / f"{name}-HOST.json", admission)
    start = time.monotonic()
    with log.open("xb") as stream:
        result = subprocess.run([sys.executable, "-B", str(HERE / "atlas_bound_run_v9.py"), str(path),
                                 "--manifest-sha256", sha], cwd=WORKSPACE, stdout=stream,
                                stderr=subprocess.STDOUT, check=False)
    record = {"manifest_sha256": sha, "gate_exit": result.returncode, "log": str(log),
              "log_sha256": common.digest(log), "elapsed_seconds": time.monotonic() - start}
    if out.exists():
        record["output_sha256"] = common.digest(out)
    if result.returncode == 0 and args.stage in ("reference", "compare"):
        report = json.loads(out.read_text(encoding="utf-8"))
        atlas = report["exact_information_atlas"]
        valid = report["source_sha256"] == SCALE_SHA and report["docs"] == 100000
        for kind in ("postings", "occurrences"):
            stream = atlas[kind]["ordered_stream"]
            valid = valid and stream["source_sha256"] == SCALE_SHA and stream["mismatch_count"] == 0
            if args.stage == "compare":
                valid = valid and stream["exact_match"] is True
        record["report_contract_valid"] = valid
        if not valid:
            result.returncode = 5
            record["gate_exit"] = 5
    common.write_new(result_path, record)
    print(json.dumps(record), flush=True)
    return result.returncode


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, RuntimeError, KeyError) as error:
        print(f"REFUSED: {error}", file=sys.stderr)
        raise SystemExit(4)
