#!/usr/bin/env python3
"""Writes the dependency manifest and exposure ledger for GR-00 SISA-K0 v02 (standard library only)."""
import hashlib
import json
import os
import sys
import tomllib

ROOT = sys.argv[1]
WS = os.path.join(ROOT, "workspace")
with open(os.path.join(WS, "Cargo.lock"), "rb") as fh:
    lock = tomllib.load(fh)

packages = []
for p in lock.get("package", []):
    entry = {"name": p["name"], "version": p["version"], "source": p.get("source", "path (workspace)")}
    if "checksum" in p:
        entry["checksum_sha256"] = p["checksum"]
    if "dependencies" in p:
        entry["dependencies"] = p["dependencies"]
    packages.append(entry)

external = [p for p in packages if p["source"].startswith("registry")]
dependency = {
    "schema": "grimoire.gr00.v02.dependency-manifest.v01",
    "scope": "grimoire-k0 crate and its workspace members, as resolved in workspace/Cargo.lock",
    "direct_dependencies": {"grimoire-k0": ["sha2 = 0.10"]},
    "cross_project_dependencies": [],
    "external_packages": external,
    "workspace_packages": [p["name"] for p in packages if p["source"].startswith("path")],
    "all_packages": packages,
    "build_mode": "cargo --offline; no network required once locked",
}
with open(os.path.join(ROOT, "manifests", "GR00-DEPENDENCY-MANIFEST-V01.json"), "w", encoding="utf-8", newline="\n") as fh:
    json.dump(dependency, fh, indent=2)
    fh.write("\n")

with open(os.path.join(ROOT, "manifests", "GR00-V02-SOURCE-MANIFEST.json"), "rb") as fh:
    src_sha = hashlib.sha256(fh.read()).hexdigest()

ledger = {
    "schema": "grimoire.gr00.v02.exposure-ledger.v01",
    "scope": "effects of the GR-00 SISA-K0 v02 implementation run, as observed in this experiment",
    "network": "none; no crate or script opens a socket; cargo runs --offline",
    "credentials": "none read, written, printed or stored by any file in this experiment",
    "push_merge_tag": "none performed",
    "production_integration": "none",
    "cross_project_runtime_dependency": "none; see dependency manifest",
    "custody_or_phoenix_writes": "none",
    "library_writes": "four v02 attempts registered through the local V03 CLI in the research namespace, metadata-only, proposed_research_only: two failed defect-injection attempts, one incomplete gate attempt (attempt 1) and its complete retry (attempt 2). Recorded in manifests/library/LIBRARY-REGISTRATION-SANITIZED-V02.json. No custody or Phoenix write.",
    "machine_identity_fields": "excluded from every receipt and manifest",
    "filesystem_writes": {
        "inside_experiment": "contracts/, reference/, scripts/, fixtures/, receipts/, artifacts/ (git-ignored), manifests/, workspace/ (excluding target/)",
        "scratch_outside_repo": "session scratchpad only (defect-injection copies, replay outputs)",
    },
    "kernel_source_scan": {
        "method": "ripgrep over workspace/crates/grimoire-k0/src and examples for network, process, env, file-write and unsafe APIs",
        "findings": "only std::process::ExitCode in examples/k0_fixture_run.rs (exit status); no network, no env reads, no file writes, no unsafe; crate declares #![forbid(unsafe_code)]",
    },
    "source_manifest_sha256": src_sha,
    "external_package_count": len(external),
}
with open(os.path.join(ROOT, "manifests", "GR00-EXPOSURE-LEDGER-V01.json"), "w", encoding="utf-8", newline="\n") as fh:
    json.dump(ledger, fh, indent=2)
    fh.write("\n")

print("packages:", len(packages), "external:", len(external))
for p in external:
    print(" ", p["name"], p["version"], p.get("checksum_sha256", "")[:16])
