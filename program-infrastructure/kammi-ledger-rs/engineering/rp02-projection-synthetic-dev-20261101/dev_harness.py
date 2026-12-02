"""Run the isolated synthetic boundary with direct, private development logs.

This harness is engineering evidence only. It does not authorize historical
collection or claim the old Library-governed attempt succeeded.
"""
from __future__ import annotations

import hashlib
import json
import subprocess
import sys
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
BIN = Path(r"D:\codex-runs\rp02-synthetic-dev-20261101-static-target\release")
WORK = Path(r"C:\rp02-synthetic-dev-work-20261101-v26")
ROOT = Path(r"C:\rp02-synthetic-dev-20261101-v26")
PLAN = REPO / "program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/RUNTIME-PLAN-v3.json"


def encoded(value: object) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"),
                      ensure_ascii=False, allow_nan=False).encode("utf-8")


def digest(raw: bytes) -> str:
    return "sha256:" + hashlib.sha256(raw).hexdigest()


def write_new(path: Path, raw: bytes) -> None:
    with path.open("xb") as handle:
        handle.write(raw)


def run(stage: str, args: list[str]) -> None:
    print(f"START {stage}", flush=True)
    result = subprocess.run(args, cwd=WORK, stdin=subprocess.DEVNULL,
                            capture_output=True, timeout=300, check=False)
    write_new(WORK / f"{stage}.stdout", result.stdout)
    write_new(WORK / f"{stage}.stderr", result.stderr)
    print(f"{stage}: exit={result.returncode}", flush=True)
    if result.stdout:
        print(result.stdout.decode("utf-8", errors="replace"), flush=True)
    if result.stderr:
        print(result.stderr.decode("utf-8", errors="replace"), file=sys.stderr, flush=True)
    if result.returncode:
        raise RuntimeError(f"{stage} failed with exit {result.returncode}")


def main() -> None:
    if WORK.exists() or ROOT.exists():
        raise RuntimeError("development destination already exists")
    WORK.mkdir()
    fixtures = WORK / "fixtures"
    run("fixtures", [str(BIN / "synthetic-fixtures.exe"), str(fixtures)])
    plan = json.loads(PLAN.read_bytes())
    images = []
    for old in plan["images"]:
        path = Path(old["path"])
        raw = path.read_bytes()
        images.append({"path": str(path), "bytes": len(raw), "sha256": digest(raw)})
    for path in (Path(r"C:\Windows\System32\apphelp.dll"),
                 Path(r"C:\Windows\System32\profext.dll")):
        if str(path).casefold() not in {row["path"].casefold() for row in images}:
            raw = path.read_bytes()
            images.append({"path": str(path), "bytes": len(raw), "sha256": digest(raw)})
    allowlist = WORK / "runtime-allowlist.json"
    write_new(allowlist, encoded({"schema": "RP02_SYNTHETIC_RUNTIME_ALLOWLIST_V1", "images": images}))
    run("setup", [str(BIN / "boundary.exe"), "setup", "--root", str(ROOT),
                  "--fixture-root", str(fixtures), "--collector-exe", str(BIN / "collector.exe"),
                  "--signer-exe", str(BIN / "signer.exe"), "--verifier-exe", str(BIN / "verifier.exe"),
                  "--consumer-exe", str(BIN / "consumer-probe.exe"), "--runtime-allowlist", str(allowlist)])
    setup_raw = (ROOT / "setup-receipt.json").read_bytes()
    setup_id = digest(setup_raw)
    scope_id = digest(b"RP02_SYNTHETIC_DEVELOPMENT_ONLY_20261101_V1")
    grant = WORK / "synthetic-transport.json"
    grant_raw = encoded({"schema": "RP02_SYNTHETIC_WINDOWS_EXECUTION_TRANSPORT_V1",
                         "engineering_scope_id": scope_id, "setup_id": setup_id,
                         "synthetic_execution_authorized": True})
    write_new(grant, grant_raw)
    run("exercise", [str(BIN / "boundary.exe"), "exercise", "--root", str(ROOT),
                     "--setup-id", setup_id, "--grant", str(grant),
                     "--grant-id", digest(grant_raw), "--engineering-scope-id", scope_id])
    receipt = json.loads((ROOT / "execution-receipt.json").read_bytes())
    report = json.loads((ROOT / "reports/probe.json").read_bytes())
    print(json.dumps({"status": receipt.get("code"), "probe": report.get("code"),
                      "synthetic_only": True, "historical_access": False,
                      "production_authority": False}, sort_keys=True))


if __name__ == "__main__":
    main()
