"""Replay the exact two compiled synthetic test binaries from staged C copies.

No compilation, model, source data collection or OS-principal setup. Exact
binary source identities are Chief-bound in the separate Library operation.
"""
from __future__ import annotations
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

OUTPUT = Path(r"C:\rp02-c-test-replay-evidence-20261020-v1")
SCRATCH = Path(r"C:\rp02-c-test-replay-scratch-20261020-v1")
TESTS = (
    ("lib", Path(r"D:\codex-runs\rp02-projection-20261020-v1-target\debug\deps\rp02_projection_synthetic-9701bf905b1e41b0.exe")),
    ("integration", Path(r"D:\codex-runs\rp02-projection-20261020-v1-target\debug\deps\synthetic-45599a2ea4c8f1a6.exe")),
)


def identity(path: Path) -> dict:
    with path.open("rb") as stream:
        sha = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(path), "sha256": "sha256:" + sha, "bytes": path.stat().st_size}


def main() -> int:
    if len(sys.argv) != 1 or OUTPUT.exists() or SCRATCH.exists():
        raise RuntimeError("TEST_REPLAY_SCOPE_REFUSED")
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "rp02_projection_engineering_v1"))
    import build_runner_v3 as reviewed_host
    reviewed_host.attach_job()
    OUTPUT.mkdir(exist_ok=False)
    local = SCRATCH / "windows-profile/AppData/Local"
    roaming = SCRATCH / "windows-profile/AppData/Roaming"
    local.mkdir(parents=True, exist_ok=False)
    roaming.mkdir(parents=True, exist_ok=False)
    env = {"SystemRoot": r"C:\Windows", "WINDIR": r"C:\Windows", "TEMP": str(SCRATCH), "TMP": str(SCRATCH),
           "USERPROFILE": str(SCRATCH / "windows-profile"), "LOCALAPPDATA": str(local), "APPDATA": str(roaming),
           "RUST_BACKTRACE": "0", "RUST_TEST_THREADS": "2"}
    records = []
    for label, source in TESTS:
        if source.is_symlink() or source.lstat().st_file_attributes & 0x400:
            raise RuntimeError("TEST_SOURCE_REPARSE")
        before = identity(source)
        destination = OUTPUT / (label + ".exe")
        with source.open("rb") as src, destination.open("xb") as dst:
            while chunk := src.read(1024 * 1024):
                dst.write(chunk)
        staged = identity(destination)
        if (staged["sha256"], staged["bytes"]) != (before["sha256"], before["bytes"]):
            raise RuntimeError("TEST_COPY_CHANGED")
        argv = [str(destination), "--test-threads=2"]
        with (OUTPUT / (label + ".stdout.txt")).open("xb") as stdout, (OUTPUT / (label + ".stderr.txt")).open("xb") as stderr:
            result = subprocess.run(argv, cwd=SCRATCH, env=env, stdin=subprocess.DEVNULL,
                                    stdout=stdout, stderr=stderr, timeout=60,
                                    creationflags=subprocess.CREATE_NO_WINDOW)
        records.append({"source": before, "staged": staged, "argv": argv, "returncode": result.returncode})
        if identity(source) != before or identity(destination) != staged or result.returncode != 0:
            break
    passed = len(records) == 2 and all(r["returncode"] == 0 for r in records)
    receipt = {"schema": "RP02_C_STAGED_SYNTHETIC_TEST_REPLAY_V1", "passed": passed,
               "synthetic_only": True, "historical_access": False, "model_execution": False,
               "actual_os_isolation_claim": False, "records": records}
    with (OUTPUT / "RECEIPT.json").open("xb") as stream:
        stream.write(json.dumps(receipt, sort_keys=True, separators=(",", ":")).encode())
    print("C_STAGED_TESTS_PASS" if passed else "C_STAGED_TESTS_FAILED")
    return 0 if passed else 2


if __name__ == "__main__":
    raise SystemExit(main())
