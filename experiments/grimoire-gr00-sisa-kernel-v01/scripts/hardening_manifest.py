#!/usr/bin/env python3
"""GR-00 SISA-K0 hardening manifest (standard library only).

Usage:
  python -I scripts/hardening_manifest.py make <out-json>
  python -I scripts/hardening_manifest.py verify <manifest-json> <out-json>

`make` writes a snapshot of the hardening scope: contracts, reference, scripts, receipts, fixtures,
workspace (excluding target/), runs (attempt directories) and root-level contract, matrix and
readiness files. It never writes to the v02 manifest files, which are historical custody records.

`verify` recomputes every SHA-256 in the snapshot. Files that changed or went missing fail the check.
Files added after the snapshot (for example a later attempt directory) are reported separately as
`files_added_since_snapshot` and do not fail the check, because attempts are append-only by design.
"""
import hashlib
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EXCLUDE_DIRS = {"target", "artifacts", ".git", "manifests"}
EXCLUDE_NAMES = {"scratchpad_ref.txt", "scratchpad_rows.txt", "ref.err"}
INCLUDE_TOP = ["contracts", "reference", "scripts", "receipts", "fixtures", "workspace", "runs"]
INCLUDE_ROOT_PREFIXES = ("GR00-",)


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        h.update(fh.read())
    return h.hexdigest()


def current_scope():
    found = set()
    for top in INCLUDE_TOP:
        base = os.path.join(ROOT, top)
        if not os.path.isdir(base):
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if d not in EXCLUDE_DIRS)
            for name in filenames:
                if name in EXCLUDE_NAMES:
                    continue
                found.add(os.path.relpath(os.path.join(dirpath, name), ROOT).replace("\\", "/"))
    for name in os.listdir(ROOT):
        full = os.path.join(ROOT, name)
        if os.path.isfile(full) and name.startswith(INCLUDE_ROOT_PREFIXES):
            found.add(name)
    return found


def make(out_path):
    entries = []
    for rel in sorted(current_scope()):
        full = os.path.join(ROOT, rel.replace("/", os.sep))
        entries.append({"path": rel, "bytes": os.path.getsize(full), "sha256": sha256_file(full)})
    snapshot = {
        "schema": "grimoire.gr00.hardening.source-manifest.v01",
        "scope": "GR-00 SISA-K0 experiment tree at the hardening snapshot: contracts, reference, scripts, "
                 "receipts, fixtures, workspace (excluding target/), runs (attempt directories), and root "
                 "GR00-* contract, matrix and readiness files. manifests/ is excluded because it holds "
                 "this manifest and its verification. The v02 manifest is not modified.",
        "file_count": len(entries),
        "files": entries,
    }
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(snapshot, fh, indent=2)
        fh.write("\n")
    print("snapshot files:", len(entries))


def verify(manifest_path, out_path):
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
    listed = {e["path"] for e in manifest["files"]}
    added = sorted(current_scope() - listed)
    result = {
        "schema": "grimoire.gr00.hardening.source-manifest-verify.v01",
        "manifest": os.path.relpath(manifest_path, ROOT).replace("\\", "/"),
        "manifest_file_count": len(manifest["files"]),
        "hash_mismatches": mismatch,
        "missing_files": missing,
        "files_added_since_snapshot": added,
        "pass": not mismatch and not missing,
    }
    with open(out_path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(result, fh, indent=2)
        fh.write("\n")
    print("pass=%s files=%d mismatches=%d missing=%d added_since_snapshot=%d" % (
        result["pass"], len(manifest["files"]), len(mismatch), len(missing), len(added)))
    return 0 if result["pass"] else 1


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "make":
        make(sys.argv[2])
        sys.exit(0)
    if len(sys.argv) == 4 and sys.argv[1] == "verify":
        sys.exit(verify(sys.argv[2], sys.argv[3]))
    sys.stderr.write(__doc__)
    sys.exit(2)
