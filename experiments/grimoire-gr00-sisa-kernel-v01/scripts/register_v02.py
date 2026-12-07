#!/usr/bin/env python3
"""Registers the v02 attempt manifests with the local Library CLI and reads each back.

Prints only run keys, statuses, counts and errors. Raw CLI output (which may carry machine identity fields)
is kept in scratch and never printed or written to the experiment. Standard library only.
"""
import json
import os
import re
import subprocess
import sys

EXE = "C:/Program Files/KammiV3/local-agent-v03/kammi.exe"
ROOT = sys.argv[1]
SCRATCH = sys.argv[2]
OUT = os.path.join(ROOT, "manifests", "library", "LIBRARY-REGISTRATION-SANITIZED-V02.json")
MANIFESTS = sys.argv[3:] or [
    "LIBRARY-MANIFEST-V02-DEFECT-A001-FAILED.json",
    "LIBRARY-MANIFEST-V02-DEFECT-A002-FAILED.json",
    "LIBRARY-MANIFEST-V02-GATE-E-A001-SUCCEEDED.json",
]
os.makedirs(SCRATCH, exist_ok=True)


def run(args):
    p = subprocess.run([EXE] + args, capture_output=True, text=True)
    return p.returncode, p.stdout, p.stderr


def key_from(text):
    m = re.search(r"research:run:[A-Za-z0-9:_.\-]+", text)
    return m.group(0) if m else None


results = []
for name in MANIFESTS:
    path = os.path.join(ROOT, "manifests", "library", name).replace("\\", "/")
    rc, out, err = run(["library", "register", "--manifest", path])
    with open(os.path.join(SCRATCH, name + ".register.raw.txt"), "w", encoding="utf-8") as fh:
        fh.write(out + "\n--stderr--\n" + err)
    key = key_from(out) or key_from(err)
    entry = {"manifest": "manifests/library/" + name, "register_exit": rc, "run_key": key}
    if key:
        rrc, rout, rerr = run(["library", "receipt", key])
        with open(os.path.join(SCRATCH, name + ".receipt.raw.txt"), "w", encoding="utf-8") as fh:
            fh.write(rout + "\n--stderr--\n" + rerr)
        entry["receipt_exit"] = rrc
        try:
            body = json.loads(rout)
            entry["readback"] = {k: body[k] for k in body if k in (
                "status", "attempt_status", "artifact_count", "artifacts", "run_key", "durable",
                "final_status_receipt_present", "retention", "review", "authority_scope")}
        except (ValueError, TypeError):
            entry["readback_parse"] = "non-JSON receipt output; see scratch"
    results.append(entry)

prior = []
if os.path.exists(OUT):
    with open(OUT, encoding="utf-8") as fh:
        prior = json.load(fh).get("runs", [])
by_manifest = {r["manifest"]: r for r in prior}
for r in results:
    by_manifest[r["manifest"]] = r
sanitized = {
    "schema": "grimoire.gr00.v02.library-registration-sanitized.v01",
    "campaign": "grimoire-gr00-sisa-kernel-v01",
    "note": "Sanitized from the local CLI output. Machine identity fields omitted by design. Metadata only. A failed registration attempt is kept here until a later attempt succeeds; each attempt has its own run key.",
    "runs": list(by_manifest.values()),
}
with open(OUT, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(sanitized, fh, indent=2)
    fh.write("\n")
for r in results:
    print("%s exit=%s key=%s readback=%s" % (
        os.path.basename(r["manifest"]), r["register_exit"], r.get("run_key"),
        "yes" if "readback" in r else ("parse-fail" if "readback_parse" in r else "no")))
