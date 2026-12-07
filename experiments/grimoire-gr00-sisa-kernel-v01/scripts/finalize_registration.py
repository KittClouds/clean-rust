#!/usr/bin/env python3
"""Reads back every v02 Library attempt, checks artifact hashes against local files, and writes the sanitized record.

Only run keys, statuses, lineage, byte counts and SHA-256 values are recorded. Local paths, principal and
installation fields from the CLI are not copied. Standard library only.
"""
import hashlib
import json
import os
import subprocess
import sys

EXE = "C:/Program Files/KammiV3/local-agent-v03/kammi.exe"
ROOT = sys.argv[1]
OUT = os.path.join(ROOT, "manifests", "library", "LIBRARY-REGISTRATION-SANITIZED-V02.json")
PREFIX = "research:run:grimoire-gr00-sisa-kernel-v01:"

ATTEMPTS = [
    {"key": PREFIX + "gr00-sisa-k0-v02-defect-injection-a001:a001", "manifest": "LIBRARY-MANIFEST-V02-DEFECT-A001-FAILED.json",
     "attempt_status": "failed", "note": "control failed on a shared target directory; kept as evidence"},
    {"key": PREFIX + "gr00-sisa-k0-v02-defect-injection-a002:a001", "manifest": "LIBRARY-MANIFEST-V02-DEFECT-A002-FAILED.json",
     "attempt_status": "failed", "note": "D04 not detected before the negation test was added; kept as evidence"},
    {"key": PREFIX + "gr00-sisa-k0-v02-development-gate-a001:a001", "manifest": "LIBRARY-MANIFEST-V02-GATE-E-A001-SUCCEEDED.json",
     "attempt_status": "incomplete", "note": "call failed with an invalid artifact class after three of ten artifacts were linked; the record is retained unchanged and its title says SUCCEEDED, which is wrong for this partial record"},
    {"key": PREFIX + "gr00-sisa-k0-v02-development-gate-a001:a002", "manifest": "LIBRARY-MANIFEST-V02-GATE-E-A001-SUCCEEDED.json",
     "attempt_status": "succeeded", "note": "complete registration, retry of attempt 1"},
]


def readback(key):
    p = subprocess.run([EXE, "library", "receipt", key], capture_output=True, text=True)
    if p.returncode != 0:
        return None, p.returncode
    return json.loads(p.stdout[p.stdout.find("{"):]), 0


def local_manifest_artifacts(name):
    with open(os.path.join(ROOT, "manifests", "library", name), encoding="utf-8") as fh:
        return json.load(fh)["artifacts"]


def sha256_file(path):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


runs = []
all_match = True
for a in ATTEMPTS:
    body, rc = readback(a["key"])
    entry = {"run_key": a["key"], "manifest": "manifests/library/" + a["manifest"],
             "attempt_status": a["attempt_status"], "note": a["note"], "readback_exit": rc}
    if body is None:
        entry["readback"] = "not found"
        all_match = False
        runs.append(entry)
        continue
    arts = body.get("artifacts", [])
    entry["retry_of"] = body.get("retry_of", [])
    entry["attempts_in_series"] = body.get("attempts_in_series", [])
    entry["artifact_count"] = len(arts)
    entry["artifacts"] = [{"artifact_class": x.get("artifact_class"), "media_type": x.get("media_type"),
                           "bytes": x.get("bytes"), "sha256": x.get("sha256"), "label": x.get("label")} for x in arts]
    # Compare each registered artifact with the local file the manifest names (complete attempts only).
    if a["attempt_status"] == "succeeded":
        local = local_manifest_artifacts(a["manifest"])
        checks = []
        for loc in local:
            digest = sha256_file(loc["path"].replace("/", os.sep))
            match = any(x.get("sha256") == digest for x in arts)
            checks.append({"label": loc["label"], "local_sha256_matches_library": match})
            all_match = all_match and match
        entry["hash_check"] = checks
    runs.append(entry)

record = {
    "schema": "grimoire.gr00.v02.library-registration-sanitized.v01",
    "campaign": "grimoire-gr00-sisa-kernel-v01",
    "route": "local V03 CLI (library register / library receipt), research namespace, proposed_research_only, metadata_only",
    "note": "Machine identity and local path fields omitted by design. Failed and incomplete attempts are kept; none is overwritten.",
    "all_complete_hashes_match_local_files": all_match,
    "runs": runs,
}
with open(OUT, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(record, fh, indent=2)
    fh.write("\n")
for r in runs:
    print("%-10s artifacts=%s readback_exit=%s %s" % (r["attempt_status"], r.get("artifact_count"), r["readback_exit"], r["run_key"].split(":")[-2] + ":" + r["run_key"].split(":")[-1]))
print("all_complete_hashes_match_local_files=%s" % all_match)
