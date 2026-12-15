"""Write an execution-identity receipt for a completed local first-light run."""

from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


SOURCE_FILES = (
    "Cargo.toml",
    ".cargo/config.toml",
    "crates/chimera-core/Cargo.toml",
    "crates/chimera-core/src/graph.rs",
    "crates/chimera-core/src/ids.rs",
    "crates/chimera-core/src/jsonl.rs",
    "crates/chimera-core/src/lib.rs",
    "crates/chimera-core/src/state.rs",
    "crates/chimera-core/src/bin/project.rs",
    "crates/chimera-perception/Cargo.toml",
    "crates/chimera-perception/src/lib.rs",
    "crates/chimera-perception/src/bin/extract_entities.rs",
    "python/chimera_neural/first_light.py",
    "python/chimera_neural/gfm_loader.py",
    "python/chimera_neural/graph_adapter.py",
    "python/chimera_neural/qwen_encoder.py",
    "python/requirements-local-runtime.txt",
    "contracts/FIRST-LIGHT-INPUT.md",
    "examples/first-light-synthetic-v02.json",
)


def sha256_file(path: Path) -> dict[str, Any]:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return {"bytes": path.stat().st_size, "sha256": digest.hexdigest()}


def repo_value(root: Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(root), *args], check=True, capture_output=True, text=True
    ).stdout.strip()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", type=Path, required=True)
    parser.add_argument("--result", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    workspace = args.workspace.resolve()
    repo_root = workspace.parents[1]
    result_path = args.result.resolve()
    result = json.loads(result_path.read_text(encoding="utf-8"))
    attempt_suffix = result_path.parent.name.removeprefix("first-light-smoke-")
    stage_path = result_path.with_name(result_path.stem + ".jointie-stage.json")
    input_path = workspace / "examples" / "first-light-synthetic-v02.json"
    source_hashes = {
        relative: sha256_file(workspace / relative)
        for relative in SOURCE_FILES
    }
    status = repo_value(repo_root, "status", "--short", "--", str(workspace.relative_to(repo_root)))
    identity: dict[str, Any] = {
        "format": "CHIMERA_EXECUTION_IDENTITY_V01",
        "run_id": f"chimera-first-light-cpu-v{attempt_suffix}",
        "campaign": "ff-ub-greenfield-ii-chimera-v01",
        "classification": "synthetic developmental CPU smoke",
        "qualification": "HOLD",
        "status": result.get("status"),
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "repository": {
            "root": str(repo_root),
            "head_observed_when_receipt_generated": repo_value(repo_root, "rev-parse", "HEAD"),
            "head_observed_at_task_intake": "200e350c937b03b2e738e175d5ab7bf5ef81cd62",
            "head_change_during_task": "f4a07da3693078c670267e058cbecbd020bc1dfa; unrelated GR-04R checkpoint Library commit",
            "source_identity_rule": "the campaign was untracked; actual executed Python files, inputs, models and outputs are bound by direct SHA-256 below",
            "campaign_status": status,
        },
        "input": {"path": str(input_path), **sha256_file(input_path)},
        "result": {"path": str(result_path), **sha256_file(result_path)},
        "jointie_stage": {"path": str(stage_path), **sha256_file(stage_path)},
        "source_files": source_hashes,
        "model_artifacts": result.get("identity", {}).get("model_artifacts"),
        "model_revisions": {
            key: result.get("identity", {}).get(key)
            for key in ("gliner_model", "qwen_model", "greasoner_model", "gfm_source_commit")
        },
        "runtime": result.get("runtime"),
        "timings_ms": result.get("timings_ms"),
        "resource": result.get("resource"),
        "nonclaims": [
            "No task-accuracy estimate or qualification claim.",
            "No protected, historical or terminal evaluation population was accessed.",
            "No CUDA initialization, model updates, fitting or training occurred.",
        ],
    }
    canonical = json.dumps(identity, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
    identity["identity_sha256"] = hashlib.sha256(canonical).hexdigest()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(identity, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"identity_sha256": identity["identity_sha256"], "output": str(args.output)}, indent=2))


if __name__ == "__main__":
    main()
