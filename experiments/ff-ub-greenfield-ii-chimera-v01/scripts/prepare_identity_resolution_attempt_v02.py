"""Hash and preflight one CPU-only Chimera identity-resolution attempt."""

from __future__ import annotations

import argparse
import hashlib
import importlib.metadata
import json
import os
import platform
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import psutil


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def file_identity(path: Path) -> dict[str, Any]:
    return {"path": str(path.resolve()), "bytes": path.stat().st_size, "sha256": sha256_file(path)}


def package_version(name: str) -> str | None:
    try:
        return importlib.metadata.version(name)
    except importlib.metadata.PackageNotFoundError:
        return None


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--campaign", type=Path, required=True)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--predecessor", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args()
    campaign = args.campaign.resolve()
    output_dir = args.output_dir.resolve()
    output_dir.mkdir(parents=True, exist_ok=True)
    if os.environ.get("CUDA_VISIBLE_DEVICES") not in {"", "-1"}:
        raise SystemExit("preflight stop: CUDA_VISIBLE_DEVICES must be empty or -1")

    predecessor = json.loads(args.predecessor.read_text(encoding="utf-8"))
    baseline = predecessor["identity"]["model_artifacts"]
    model_artifacts: dict[str, dict[str, Any]] = {}
    for model_name, components in baseline.items():
        model_artifacts[model_name] = {}
        for component_name, expected in components.items():
            path = Path(expected["path"])
            actual = file_identity(path)
            if actual["bytes"] != expected["bytes"] or actual["sha256"] != expected["sha256"]:
                raise SystemExit(f"preflight stop: changed {model_name}.{component_name}: {path}")
            model_artifacts[model_name][component_name] = actual

    source_paths = [
        campaign / "python/chimera_neural/first_light.py",
        campaign / "python/chimera_neural/identity_resolver.py",
        campaign / "python/chimera_neural/graph_adapter.py",
        campaign / "python/chimera_neural/qwen_encoder.py",
        campaign / "python/chimera_neural/gfm_loader.py",
        campaign / "scripts/run_identity_resolution_stress_v01.py",
        campaign / "scripts/audit_identity_resolution_v02.py",
        campaign / "scripts/prepare_identity_resolution_attempt_v02.py",
        campaign / "runs/identity-resolution-v03/IDENTITY-RESOLUTION-EXECUTION-CONTRACT.md",
    ]
    source_identities = {str(path.relative_to(campaign)): file_identity(path) for path in source_paths}
    input_identity = file_identity(args.input.resolve())
    predecessor_identity = file_identity(args.predecessor.resolve())
    repo = campaign.parents[1]
    try:
        git_head = subprocess.check_output(
            ["git", "-C", str(repo), "rev-parse", "HEAD"], text=True, stderr=subprocess.DEVNULL
        ).strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        git_head = None
    tracked = {}
    for relative in source_identities:
        repo_relative = str((campaign / relative).relative_to(repo))
        probe = subprocess.run(["git", "-C", str(repo), "ls-files", "--error-unmatch", "--", repo_relative],
                               text=True, capture_output=True, check=False)
        tracked[relative] = probe.returncode == 0

    vm = psutil.virtual_memory()
    process = psutil.Process()
    resource = {
        "device": "CPU",
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES"),
        "cuda_initialized": False,
        "host_total_bytes": vm.total,
        "host_available_bytes": vm.available,
        "host_available_gib": round(vm.available / (1024 ** 3), 3),
        "preflight_process_rss_bytes": process.memory_info().rss,
        "physical_cpu_count": psutil.cpu_count(logical=False),
        "logical_cpu_count": psutil.cpu_count(logical=True),
        "interpretation": "OS/process preflight before importing torch or loading any model weights",
    }
    if vm.available < 8 * 1024 ** 3:
        raise SystemExit(f"preflight stop: less than 8 GiB OS-visible available memory: {vm.available}")
    receipt = {
        "format": "CHIMERA_IDENTITY_RESOLUTION_ATTEMPT_START_V01",
        "run_id": "chimera-identity-resolution-v03",
        "campaign": "ff-ub-greenfield-ii-chimera-v01",
        "status": "STARTED",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "scope": "one CPU-only synthetic identity selection integration; no fitting or parameter updates",
        "qualification": "HOLD",
        "git_head": git_head,
        "worktree_identity": "source tree may contain uncommitted files; exact executed sources are SHA-256 bound below",
        "source_files": source_identities,
        "source_files_git_tracked": tracked,
        "input": input_identity,
        "post_run_truth_sidecar_access": False,
        "predecessor_v09_result": predecessor_identity,
        "model_artifacts_verified_against_v09": model_artifacts,
        "model_revisions": predecessor["identity"],
        "runtime_packages": {name: package_version(name) for name in
                              ("torch", "torch-geometric", "transformers", "gliner2", "psutil", "numpy", "tokenizers", "safetensors")},
        "python": platform.python_version(),
        "resource_preflight": resource,
        "training_or_optimizer_updates": False,
        "protected_or_terminal_truth_access": False,
        "cuda_used": False,
    }
    (output_dir / "ATTEMPT-01-START.json").write_text(
        json.dumps(receipt, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    (output_dir / "RESOURCE-PREFLIGHT.json").write_text(
        json.dumps(resource, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    print(json.dumps({"status": "PASS_PREFLIGHT", "run_id": receipt["run_id"],
                      "available_gib": resource["host_available_gib"],
                      "start_receipt": str(output_dir / "ATTEMPT-01-START.json")}, indent=2))


if __name__ == "__main__":
    main()
