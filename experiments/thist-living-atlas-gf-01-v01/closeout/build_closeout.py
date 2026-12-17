"""Builds the crosswalk and the final closeout manifest. Reads and hashes only; scores nothing.

Usage (from anywhere): python -I -B closeout/build_closeout.py
Never rewrites the original campaign, data or dependency manifests.
"""
import hashlib
import json
import re
from pathlib import Path

C = Path(__file__).resolve().parents[1]
P = "experiments/thist-living-atlas-gf-01-v01/"
ORIGINAL = "manifests/THIST-GF01-CAMPAIGN-MANIFEST-V01.json"
OUT = "closeout/THIST-GF01-CLOSEOUT-MANIFEST-V01.json"
CROSS = "closeout/THIST-GF01-CROSSWALK-V01.json"


def digest(rel):
    b = (C / rel).read_bytes()
    return {"path": rel, "bytes": len(b), "sha256": hashlib.sha256(b).hexdigest()}


def main():
    original = json.loads((C / ORIGINAL).read_text())
    drift = [(f, digest(f["path"])) for f in original["files"] if digest(f["path"])["sha256"] != f["sha256"]]
    assert [f["path"] for f, _ in drift] == ["scripts/t99_register.py"], drift

    now = (C / "scripts/t99_register.py").read_bytes()
    before = now.replace(b'"arguments": {"domain": "notebook", "reference"', b'"arguments": {"reference"')
    before = before.replace(b'c.get("created_commit_id")', b'c.get("current_commit_id")')
    registered = drift[0][0]["sha256"]
    assert hashlib.sha256(before).hexdigest() == registered

    refs = []
    for p in json.loads((C / "manifests/library/REGISTRATION-PLAN.json").read_text(encoding="utf-8")):
        for path, size, sha in re.findall(r": (experiments/\S+) \| (\d+) bytes \| sha256 ([0-9a-f]{64})", p["text"]):
            d = digest(path[len(P):])
            refs.append((p["attempt"], d["path"], d["sha256"] == sha and d["bytes"] == int(size)))
    assert all(ok for _, _, ok in refs), [r for r in refs if not r[2]]

    (C / CROSS).write_text(json.dumps({
        "schema": "thist-crosswalk/v1",
        "original_campaign_manifest": {**digest(ORIGINAL), "preserved_unchanged": True, "files": len(original["files"])},
        "changed_since_original_manifest": [{
            "path": "scripts/t99_register.py",
            "registered_sha256": registered,
            "registered_bytes": len(before),
            "committed_sha256": hashlib.sha256(now).hexdigest(),
            "committed_bytes": len(now),
            "registered_version_reconstructed_and_hash_matched": True,
            "substitutions_registered_to_committed": [
                {"from": '"arguments": {"reference"', "to": '"arguments": {"domain": "notebook", "reference"',
                 "why": "source_read requires the domain argument"},
                {"from": 'c.get("current_commit_id")', "to": 'c.get("created_commit_id")',
                 "why": "record_current has no current_commit_id field"},
            ],
        }],
        "registered_record_artifact_references": {"checked": len(refs), "mismatched": 0},
    }, indent=1), encoding="utf-8", newline="\n")

    files = sorted(str(p.relative_to(C)).replace("\\", "/") for p in C.rglob("*")
                   if p.is_file() and "__pycache__" not in p.parts)
    files = [f for f in files if f != OUT and not f.startswith("closeout/library/") and "ISOLATION-RECEIPT" not in f]
    (C / OUT).write_text(json.dumps({
        "schema": "thist-manifest/v1",
        "kind": "final closeout manifest",
        "digest": "sha256 of the file bytes (client-computed)",
        "root": "experiments/thist-living-atlas-gf-01-v01",
        "excludes_itself": True,
        "files": [digest(f) for f in files],
    }, indent=1), encoding="utf-8", newline="\n")
    print("files", len(files), "record refs", len(refs), "manifest sha256", digest(OUT)["sha256"])


if __name__ == "__main__":
    main()
