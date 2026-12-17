"""Write first-light execution identity with native-extractor lineage bound."""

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
    "crates/chimera-perception/Cargo.toml",
    "crates/chimera-perception/src/lib.rs",
    "crates/chimera-perception/src/bin/extract_entities.rs",
    "python/chimera_neural/first_light.py",
    "python/chimera_neural/gfm_loader.py",
    "python/chimera_neural/graph_adapter.py",
    "python/chimera_neural/qwen_encoder.py",
    "scripts/compare_native_jointie_v01.py",
    "scripts/write_execution_identity_v02.py",
    "contracts/FIRST-LIGHT-INPUT.md",
    "examples/first-light-synthetic-v02.json",
)


def sha256_file(path: Path) -> dict[str, Any]:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return {"bytes": path.stat().st_size, "sha256": digest.hexdigest()}


def git_value(root: Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(root), *args], check=True, capture_output=True, text=True
    ).stdout.strip()


def bind(path: Path) -> dict[str, Any]:
    return {"path": str(path.resolve()), **sha256_file(path.resolve())}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", type=Path, required=True)
    parser.add_argument("--result", type=Path, required=True)
    parser.add_argument("--native-extraction", type=Path, required=True)
    parser.add_argument("--native-attempt-receipt", type=Path, required=True)
    parser.add_argument("--native-comparison", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    workspace = args.workspace.resolve()
    repo_root = workspace.parents[1]
    result_path = args.result.resolve()
    stage_path = result_path.with_name(result_path.stem + ".jointie-stage.json")
    input_path = workspace / "examples" / "first-light-synthetic-v02.json"
    result = json.loads(result_path.read_text(encoding="utf-8"))
    source_hashes = {
        relative: sha256_file(workspace / relative)
        for relative in SOURCE_FILES
    }
    identity: dict[str, Any] = {
        "format": "CHIMERA_EXECUTION_IDENTITY_V02",
        "run_id": f"chimera-first-light-cpu-{result_path.parent.name.removeprefix('first-light-smoke-')}",
        "campaign": "ff-ub-greenfield-ii-chimera-v01",
        "classification": "synthetic developmental CPU integration smoke",
        "qualification": "HOLD",
        "status": result.get("status"),
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "repository": {
            "root": str(repo_root),
            "head_observed": git_value(repo_root, "rev-parse", "HEAD"),
            "campaign_status": git_value(
                repo_root, "status", "--short", "--", str(workspace.relative_to(repo_root))
            ),
            "source_identity_rule": "campaign files are untracked; executed local source, input, model and output artifacts are bound by direct SHA-256",
        },
        "input": bind(input_path),
        "result": bind(result_path),
        "jointie_stage": bind(stage_path),
        "native_extraction": bind(args.native_extraction),
        "native_attempt_receipt": bind(args.native_attempt_receipt),
        "native_comparison": bind(args.native_comparison),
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
            "The input and prior synthetic reference are developmental, not prospective evaluation data.",
            "No model update, fitting, training, or CUDA initialization occurred.",
        ],
    }
    canonical = json.dumps(
        identity, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    ).encode("utf-8")
    identity["identity_sha256"] = hashlib.sha256(canonical).hexdigest()
    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(identity, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"identity_sha256": identity["identity_sha256"], "output": str(output)}))


if __name__ == "__main__":
    main()
