"""Bind the ambiguous-identity synthetic First Light run and its exact inputs."""

from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


SOURCE_FILES = (
    "python/chimera_neural/first_light.py",
    "python/chimera_neural/graph_adapter.py",
    "python/chimera_neural/gfm_loader.py",
    "python/chimera_neural/qwen_encoder.py",
    "scripts/write_execution_identity_v03.py",
    "scripts/audit_identity_hypotheses_v01.py",
)


def sha256_file(path: Path) -> dict[str, Any]:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return {"bytes": path.stat().st_size, "sha256": digest.hexdigest()}


def bind(path: Path) -> dict[str, Any]:
    resolved = path.resolve()
    return {"path": str(resolved), **sha256_file(resolved)}


def git_value(root: Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(root), *args], check=True, capture_output=True, text=True
    ).stdout.strip()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", type=Path, required=True)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--result", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    workspace = args.workspace.resolve()
    repo_root = workspace.parents[1]
    result_path = args.result.resolve()
    stage_path = result_path.with_name(result_path.stem + ".jointie-stage.json")
    run_directory = result_path.parent
    result = json.loads(result_path.read_text(encoding="utf-8"))
    attempt_start = json.loads((run_directory / "ATTEMPT-01-START.json").read_text(encoding="utf-8"))
    executed_hashes = attempt_start["input_source_hashes"]
    current_hashes = {relative: sha256_file(workspace / relative) for relative in SOURCE_FILES}
    identity: dict[str, Any] = {
        "format": "CHIMERA_EXECUTION_IDENTITY_V03",
        "run_id": f"chimera-first-light-ambiguous-{result_path.parent.name.removeprefix('first-light-smoke-')}",
        "campaign": "ff-ub-greenfield-ii-chimera-v01",
        "classification": "synthetic developmental CPU identity-ambiguity diagnostic",
        "qualification": "HOLD",
        "status": result.get("status"),
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "repository": {
            "root": str(repo_root),
            "head_observed": git_value(repo_root, "rev-parse", "HEAD"),
            "campaign_status": git_value(
                repo_root, "status", "--short", "--", str(workspace.relative_to(repo_root))
            ),
            "source_identity_rule": "the campaign directory is untracked in Git; executed source, input, model artifacts and outputs are bound by direct SHA-256",
        },
        "input": bind(args.input),
        "result": bind(result_path),
        "jointie_stage": bind(stage_path),
        "run_artifacts": {
            name: bind(run_directory / name)
            for name in (
                "ATTEMPT-01-START.json",
                "ATTEMPT-01-RESULT.json",
                "IDENTITY-AUDIT.json",
                "TEST-RESULTS.json",
                "RESOURCE-LEDGER.jsonl",
                "RESULT-SUMMARY.md",
            )
        },
        "executed_source_hashes": executed_hashes,
        "current_review_source_hashes": current_hashes,
        "post_run_source_change_accounting": {
            "first_light.py_changed_after_execution": current_hashes["python/chimera_neural/first_light.py"]["sha256"]
            != executed_hashes["python/chimera_neural/first_light.py"]["sha256"],
            "graph_adapter.py_changed_after_execution": current_hashes["python/chimera_neural/graph_adapter.py"]["sha256"]
            != executed_hashes["python/chimera_neural/graph_adapter.py"]["sha256"],
            "note": "After model execution, only synthetic self-test assertions were added to first_light.py and graph_adapter.py; runtime functions were unchanged. Exact pre-run hashes are preserved in ATTEMPT-01-START.json.",
        },
        "model_artifacts": result.get("identity", {}).get("model_artifacts"),
        "model_revisions": {
            key: result.get("identity", {}).get(key)
            for key in ("gliner_model", "qwen_model", "greasoner_model", "gfm_source_commit")
        },
        "runtime": result.get("runtime"),
        "timings_ms": result.get("timings_ms"),
        "resource": result.get("resource"),
        "nonclaims": [
            "No task-accuracy or generalization estimate.",
            "Candidate-conditioned scores do not establish entity identity or resolve the ambiguity.",
            "No fitting, parameter updates, CUDA initialization, protected evaluation or terminal evaluation occurred.",
        ],
    }
    canonical = json.dumps(identity, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
    identity["identity_sha256"] = hashlib.sha256(canonical).hexdigest()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(identity, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"identity_sha256": identity["identity_sha256"], "output": str(args.output)}, indent=2))


if __name__ == "__main__":
    main()
