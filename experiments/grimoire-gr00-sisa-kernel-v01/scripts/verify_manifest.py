#!/usr/bin/env python3
"""Recomputes SHA-256 for every entry of the v02 source manifest and checks the file set (standard library only)."""
import hashlib
import json
import os
import sys

ROOT = sys.argv[1]
manifest_path = os.path.join(ROOT, "manifests", "GR00-V02-SOURCE-MANIFEST.json")
with open(manifest_path, encoding="utf-8") as fh:
    manifest = json.load(fh)

mismatch, missing = [], []
for e in manifest["files"]:
    full = os.path.join(ROOT, e["path"].replace("/", os.sep))
    if not os.path.isfile(full):
        missing.append(e["path"])
        continue
    with open(full, "rb") as fh:
        data = fh.read()
    if hashlib.sha256(data).hexdigest() != e["sha256"] or len(data) != e["bytes"]:
        mismatch.append(e["path"])

# Current file set in scope must equal the manifest's file set.
scope = ["contracts", "reference", "scripts", "receipts", "fixtures", "workspace"]
EXCLUDE_DIRS = {"target", "artifacts", ".git"}
EXCLUDE_NAMES = {"scratchpad_ref.txt", "scratchpad_rows.txt", "ref.err"}
current = set()
for top in scope:
    base = os.path.join(ROOT, top)
    for dirpath, dirnames, filenames in os.walk(base):
        dirnames[:] = [d for d in dirnames if d not in EXCLUDE_DIRS]
        for n in filenames:
            if n in EXCLUDE_NAMES:
                continue
            current.add(os.path.relpath(os.path.join(dirpath, n), ROOT).replace("\\", "/"))
listed = {e["path"] for e in manifest["files"]}
extra = sorted(current - listed)
absent = sorted(listed - current)

result = {
    "schema": "grimoire.gr00.v02.source-manifest-verify.v01",
    "manifest": "manifests/GR00-V02-SOURCE-MANIFEST.json",
    "manifest_file_count": len(manifest["files"]),
    "hash_mismatches": mismatch,
    "missing_files": missing,
    "files_not_in_manifest": extra,
    "manifest_entries_not_on_disk": absent,
    "pass": not mismatch and not missing and not extra and not absent,
}
out = os.path.join(ROOT, "manifests", "GR00-V02-SOURCE-MANIFEST-VERIFY.json")
with open(out, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(result, fh, indent=2)
    fh.write("\n")
print("pass=%s files=%d mismatches=%d missing=%d extra=%d absent=%d" % (
    result["pass"], len(manifest["files"]), len(mismatch), len(missing), len(extra), len(absent)))
