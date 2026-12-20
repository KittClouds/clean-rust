#!/usr/bin/env python3
"""Writes the v02 source manifest and fixture manifest for GR-00 SISA-K0 (standard library only)."""
import hashlib
import json
import os
import sys

ROOT = sys.argv[1]
MANIFESTS = os.path.join(ROOT, "manifests")
EXCLUDE_DIRS = {"target", "artifacts", ".git"}
EXCLUDE_NAMES = {"scratchpad_ref.txt", "scratchpad_rows.txt", "ref.err"}
INCLUDE_TOP = ["contracts", "reference", "scripts", "receipts", "fixtures", "workspace"]
INCLUDE_V01_SHARED = []  # reconciliation outputs (matrix, readiness note, manifests) are verified separately


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        h.update(fh.read())
    return h.hexdigest()


def walk(base):
    out = []
    for dirpath, dirnames, filenames in os.walk(base):
        dirnames[:] = sorted(d for d in dirnames if d not in EXCLUDE_DIRS)
        for name in sorted(filenames):
            if name in EXCLUDE_NAMES:
                continue
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, ROOT).replace("\\", "/")
            out.append(rel)
    return out


files = []
for top in INCLUDE_TOP:
    base = os.path.join(ROOT, top)
    if os.path.isdir(base):
        files.extend(walk(base))
files.extend(INCLUDE_V01_SHARED)
files = sorted(set(files))

entries = []
for rel in files:
    full = os.path.join(ROOT, rel)
    entries.append({"path": rel, "bytes": os.path.getsize(full), "sha256": sha256_file(full)})

source = {
    "schema": "grimoire.gr00.v02.source-manifest.v01",
    "scope": "GR-00 SISA-K0 v02 experiment tree; excludes workspace/target, artifacts (git-ignored), and scratch outputs",
    "file_count": len(entries),
    "files": entries,
}
with open(os.path.join(MANIFESTS, "GR00-V02-SOURCE-MANIFEST.json"), "w", encoding="utf-8", newline="\n") as fh:
    json.dump(source, fh, indent=2)
    fh.write("\n")

fixture_path = os.path.join(ROOT, "fixtures", "dev-population-v02.gr00")
with open(fixture_path, "r", encoding="utf-8") as fh:
    fixture_text = fh.read()
fixture_count = sum(1 for line in fixture_text.splitlines() if line.startswith("FIXTURE "))
fixture = {
    "schema": "grimoire.gr00.v02.fixture-manifest.v01",
    "class": "DEVELOPMENT evidence; the terminal population is sealed and not generated here",
    "fixture": "fixtures/dev-population-v02.gr00",
    "fixture_sha256": sha256_file(fixture_path),
    "fixture_bytes": os.path.getsize(fixture_path),
    "fixture_count": fixture_count,
    "generator": "scripts/gen_population_v02.py",
    "generator_sha256": sha256_file(os.path.join(ROOT, "scripts", "gen_population_v02.py")),
    "generator_command": "python -I scripts/gen_population_v02.py fixtures/dev-population-v02.gr00 60 20261207",
    "seed": 20261207,
}
with open(os.path.join(MANIFESTS, "GR00-V02-FIXTURE-MANIFEST.json"), "w", encoding="utf-8", newline="\n") as fh:
    json.dump(fixture, fh, indent=2)
    fh.write("\n")

print("source files:", len(entries))
print("fixtures:", fixture_count, fixture["fixture_sha256"])
