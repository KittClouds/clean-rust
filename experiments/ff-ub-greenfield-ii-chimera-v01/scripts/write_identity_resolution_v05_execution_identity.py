"""Capture scoped source/artifact identity for Identity Resolution v05."""

from __future__ import annotations

import hashlib
import json
import platform
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
RUN = PROJECT / "runs" / "identity-resolution-v05"
REPO = PROJECT.parents[1]


def file_record(path: Path, relative_to: Path) -> dict:
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            size += len(block)
            digest.update(block)
    return {"path": str(path.relative_to(relative_to)), "bytes": size, "sha256": digest.hexdigest()}


def git(*args: str) -> str | None:
    result = subprocess.run(["git", *args], cwd=REPO, capture_output=True, text=True, check=False)
    return result.stdout.strip() if result.returncode == 0 else None


def main() -> None:
    source_paths = [
        PROJECT / "python" / "chimera_neural" / "identity_resolver.py",
        PROJECT / "python" / "chimera_neural" / "resource_metrics.py",
        PROJECT / "python" / "chimera_neural" / "first_light.py",
        PROJECT / "source-snapshots" / "identity-resolution-v02" / "identity_resolver.py",
        PROJECT / "scripts" / "run_identity_resolution_regressions_v03.py",
        PROJECT / "scripts" / "audit_identity_resolution_v03.py",
        PROJECT / "scripts" / "run_first_light_adapter_selftest_v01.py",
        Path(__file__).resolve(),
    ]
    artifact_paths = sorted(path for path in RUN.iterdir() if path.is_file() and path.name != "EXECUTION-IDENTITY.json")
    replay_input = PROJECT / "runs" / "identity-resolution-v02" / "result.json"
    relevant = [*source_paths, *artifact_paths, replay_input]
    pathspecs = [str(path.relative_to(REPO)).replace("\\", "/") for path in relevant]
    scoped_status = git("status", "--short", "--untracked-files=all", "--", *pathspecs)
    identity = {
        "format": "CHIMERA_IDENTITY_RESOLUTION_V05_EXECUTION_IDENTITY",
        "run_id": "ff-ub-greenfield-ii-chimera-v01-identity-resolution-v05-resolver-v03",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "worktree": str(REPO),
        "project_path": str(PROJECT),
        "git": {
            "repository_root": git("rev-parse", "--show-toplevel"),
            "head": git("rev-parse", "HEAD"),
            "branch": git("rev-parse", "--abbrev-ref", "HEAD"),
            "scoped_status": scoped_status,
            "status_scope": "the exact listed source, run, and preserved replay files only",
        },
        "runtime": {
            "python_executable": sys.executable,
            "python_version": platform.python_version(),
            "platform": platform.platform(),
            "resource_backend": "Windows-native APIs because psutil is absent in this interpreter",
        },
        "execution_boundary": {
            "new_model_inference": False,
            "tokenizer_contact": False,
            "truth_access": False,
            "cuda_used": False,
            "fitting": False,
            "model_gate": "NOT_RUN_HOST_AVAILABLE_MEMORY_BELOW_8_GIB",
            "qualification": "HOLD",
        },
        "sources": [file_record(path, PROJECT) for path in source_paths],
        "artifacts": [file_record(path, PROJECT) for path in artifact_paths],
        "preserved_replay_input": file_record(replay_input, PROJECT),
    }
    output = RUN / "EXECUTION-IDENTITY.json"
    output.write_text(json.dumps(identity, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(output), "head": identity["git"]["head"],
                      "scoped_status": scoped_status, "source_count": len(source_paths),
                      "artifact_count": len(artifact_paths)}, indent=2))


if __name__ == "__main__":
    main()
