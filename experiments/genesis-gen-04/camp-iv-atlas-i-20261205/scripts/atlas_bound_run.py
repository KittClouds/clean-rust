#!/usr/bin/env python3
"""ATLAS-I mandatory execution gate: bound manifest -> digest verification -> supervised run.

Every ATLAS native execution must go through this gate. It:
  1. requires a binding manifest that names the supervisor, the child executable and every
     file the run depends on, each with an expected SHA-256 (64 lowercase hex);
  2. recomputes each digest from file bytes and refuses to launch on any mismatch;
  3. refuses if the command's first token (the executable) is not one of the bound files;
  4. hands the run to scripts/atlas_supervisor.py with the same bindings, so the supervisor
     re-verifies them and the ledger records them.

Limitation: this is procedural enforcement. Nothing stops a person launching a binary
directly outside the gate, and no audit tool yet compares the ledger against other activity.

Manifest keys: ledger, output_root, accounting_roots (list), limits {output_ceiling,
commit_limit, disk_growth_limit, cumulative_seconds}, bindings [{path, sha256}], command (list),
optional cwd.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
SUPERVISOR = HERE / "atlas_supervisor.py"
HEX64 = re.compile(r"^[0-9a-f]{64}$")


class GateRefusal(Exception):
    pass


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def load_manifest(path: Path) -> dict:
    manifest = json.loads(path.read_text(encoding="utf-8"))
    for key in ("ledger", "output_root", "limits", "bindings", "command"):
        if key not in manifest:
            raise GateRefusal(f"manifest missing '{key}'")
    if not manifest["bindings"]:
        raise GateRefusal("manifest has no bindings")
    return manifest


def verify_bindings(manifest: dict) -> list[dict]:
    checks = []
    for binding in manifest["bindings"]:
        expected = str(binding.get("sha256", "")).lower()
        if not HEX64.match(expected):
            raise GateRefusal(f"binding {binding.get('path')} has malformed digest length {len(expected)}")
        path = Path(binding["path"])
        if not path.is_file():
            raise GateRefusal(f"bound file missing: {path}")
        observed = sha256_file(path)
        if observed != expected:
            raise GateRefusal(f"digest mismatch for {path}: expected {expected}, observed {observed}")
        checks.append({"path": str(path), "sha256": observed, "match": True})
    return checks


def executable_is_bound(manifest: dict) -> None:
    exe = Path(manifest["command"][0]).resolve()
    bound = {Path(b["path"]).resolve() for b in manifest["bindings"]}
    if exe not in bound:
        raise GateRefusal(f"command executable {exe} is not a bound file")


def build_supervisor_args(manifest: dict) -> list[str]:
    limits = manifest["limits"]
    args = [sys.executable, str(SUPERVISOR), "--ledger", manifest["ledger"],
            "--output-root", manifest["output_root"],
            "--output-ceiling", str(limits["output_ceiling"]),
            "--commit-limit", str(limits["commit_limit"]),
            "--disk-growth-limit", str(limits["disk_growth_limit"]),
            "--cumulative-seconds", str(limits["cumulative_seconds"])]
    for root in manifest.get("accounting_roots", []):
        args += ["--accounting-root", root]
    for binding in manifest["bindings"]:
        args += ["--expect-sha256", f"{binding['path']}={binding['sha256'].lower()}"]
    args += ["--", *manifest["command"]]
    return args


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--dry-run", action="store_true", help="verify bindings and print the supervisor call only")
    args = parser.parse_args(argv)
    try:
        manifest = load_manifest(args.manifest)
        checks = verify_bindings(manifest)
        executable_is_bound(manifest)
    except (GateRefusal, OSError, json.JSONDecodeError) as exc:
        print(f"GATE REFUSED: {exc}", file=sys.stderr)
        return 4
    call = build_supervisor_args(manifest)
    print(f"gate: {len(checks)} bindings verified from bytes")
    if args.dry_run:
        print(json.dumps(call, indent=2))
        return 0
    proc = subprocess.run(call, cwd=manifest.get("cwd"))
    return proc.returncode


if __name__ == "__main__":
    raise SystemExit(main())
