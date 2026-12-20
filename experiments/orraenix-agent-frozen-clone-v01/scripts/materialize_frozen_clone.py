"""One-time, non-destructive materializer for the FDR-11 R2 agent clone."""

from __future__ import annotations

import ast
import hashlib
import json
import os
import subprocess
from pathlib import Path
from typing import Any


CLONE = Path(__file__).resolve().parents[1]
WORKSPACE = CLONE.parents[1]
FDR11_V1 = WORKSPACE / "experiments" / "orraenix-foundry-fdr11-v01"
FDR11_R2 = WORKSPACE / "experiments" / "orraenix-foundry-fdr11-v02"
R2_HOST = Path(r"C:\foundry-fdr11-v02-target\release\foundry-host-v11.exe")
EXPECTED_V1_FREEZE = "f8ca49beefb4def57cf1ee0149fdb680b831e57f9a59f19ea64bcaa76a2f6f2f"
EXPECTED_R2_FREEZE = "3887af06fbc9df0480ce9fae60f80f2aa62b2c71642ba8e3822cc1eb0f8cb69e"
EXPECTED_R2_HOST = "84d6cc139ad0c9819e85a02afa2498e51302c070e4da6c8e2201895e400632ae"

ROOT_SPECS = [
    {
        "name": "clean-rust",
        "repo": WORKSPACE,
        "commit": "4667d3288845dd25d4801b3f8658744cb4cbdb51",
        "prefix": "rust",
        "expected_files": 120,
        "max_files": 120,
        "require_head": False,
    },
    {
        "name": "orraea",
        "repo": Path(r"C:\code land\orraea-grand-foundation-v01"),
        "commit": "546bc2cc38bfc3f4963b1ded6c8b7c4127994b8f",
        "prefix": "experiments/orraea-grand-foundation-v01/crates",
        "expected_files": 29,
        "max_files": 120,
        "require_head": True,
    },
    {
        "name": "phoenix",
        "repo": Path(r"C:\code land\orraenix-r11-fdr11-v02-rc"),
        "commit": "bd2e13c07869987c884b4813080aaa7c91dc131b",
        "prefix": "apps/phoenix-shell-proof/src",
        "expected_files": 59,
        "max_files": 120,
        "require_head": True,
    },
]


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def write_exact(path: Path, payload: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        if path.read_bytes() != payload:
            raise RuntimeError(f"refusing to overwrite non-matching frozen file: {path}")
        return
    path.write_bytes(payload)


def git(repo: Path, *args: str, input_bytes: bytes | None = None) -> bytes:
    proc = subprocess.run(
        ["git", "-C", str(repo), *args],
        input=input_bytes,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if proc.returncode != 0:
        raise RuntimeError(
            f"git {args[0]} failed at {repo}: "
            f"{proc.stderr.decode('utf-8', errors='replace').strip()}"
        )
    return proc.stdout


def protected(rel_path: str) -> bool:
    low = rel_path.lower().replace("\\", "/")
    blocked = (
        ".env", ".pem", ".key", ".dpapi", "worker.token", "antigravity.token",
        "custody.token", "scorer.token", "reader.token", ".token", "secrets/",
        "/secrets", "kammiv3", "sealed", "confirmatory", "holdout", "stage-b",
        "stage_b", "stageb", "custody-v0", "blind-key", "blind_key",
        "protected-label", "protected_label", "owner-hello", "local-owner.json",
    )
    return any(marker in low for marker in blocked)


def status_map(repo: Path, prefix: str) -> dict[str, str]:
    raw = git(repo, "status", "--porcelain=v1", "-z", "--untracked-files=all", "--", prefix)
    records = raw.split(b"\0")
    dirty: dict[str, str] = {}
    skip_next = False
    for record in records:
        if not record:
            continue
        if skip_next:
            skip_next = False
            continue
        if len(record) < 4:
            continue
        state = record[:2].decode("ascii", errors="replace")
        rel = record[3:].decode("utf-8", errors="replace").replace("\\", "/")
        dirty[rel] = state
        if "R" in state or "C" in state:
            skip_next = True
    return dirty


def tree_paths(repo: Path, commit: str, prefix: str) -> set[str]:
    raw = git(repo, "ls-tree", "-r", "-z", "--name-only", commit, "--", prefix)
    return {
        item.decode("utf-8", errors="strict").replace("\\", "/")
        for item in raw.split(b"\0")
        if item
    }


def runtime_ordered_candidates(root: Path, prefix: str, tracked: set[str], dirty: dict[str, str], limit: int) -> list[str]:
    found: list[str] = []
    skipped_dirs = {
        ".git", "target", "node_modules", "__pycache__", ".venv", "venv",
        ".pytest_cache", "dist", "build",
    }

    def visit(directory: Path) -> None:
        if len(found) >= limit:
            return
        try:
            entries = sorted(directory.iterdir(), key=lambda path: path.name)
        except OSError:
            return
        for path in entries:
            if len(found) >= limit:
                break
            if path.is_symlink():
                continue
            name = path.name
            if path.is_dir():
                if name not in skipped_dirs:
                    visit(path)
                continue
            if not path.is_file() or path.suffix.lower() not in {".rs", ".py"}:
                continue
            relative = path.relative_to(root).as_posix()
            repo_relative = f"{prefix}/{relative}".strip("/")
            if repo_relative not in tracked or repo_relative in dirty or protected(relative):
                continue
            found.append(repo_relative)

    visit(root)
    return found


def runtime_ordered_tree_candidates(prefix: str, tracked: set[str], limit: int) -> list[str]:
    tree: dict[str, Any] = {"children": {}, "file": False}
    prefix = prefix.rstrip("/")
    for repo_path in tracked:
        relative = repo_path[len(prefix) + 1:]
        parts = relative.split("/")
        node = tree
        for part in parts[:-1]:
            node = node["children"].setdefault(part, {"children": {}, "file": False})
        node["children"].setdefault(parts[-1], {"children": {}, "file": True})["file"] = True

    found: list[str] = []
    skipped_dirs = {
        ".git", "target", "node_modules", "__pycache__", ".venv", "venv",
        ".pytest_cache", "dist", "build",
    }

    def visit(node: dict[str, Any], relative_parts: list[str]) -> None:
        for name, child in sorted(node["children"].items()):
            if len(found) >= limit:
                return
            current = relative_parts + [name]
            if child["children"] and not child["file"]:
                if name not in skipped_dirs:
                    visit(child, current)
                continue
            relative = "/".join(current)
            if Path(name).suffix.lower() not in {".rs", ".py"} or protected(relative):
                continue
            found.append(f"{prefix}/{relative}")

    visit(tree, [])
    return found


def verify_upstream_freeze(folder: Path, expected_manifest_sha: str) -> tuple[dict[str, Any], str]:
    manifest_path = folder / "manifests" / (
        "RELEASE-FREEZE-V11-R2.json" if "v02" in folder.name else "RELEASE-FREEZE-V11.json"
    )
    raw = manifest_path.read_bytes()
    actual_manifest_sha = sha256(raw)
    if actual_manifest_sha != expected_manifest_sha:
        raise RuntimeError(f"upstream freeze manifest hash changed: {manifest_path}")
    manifest = json.loads(raw)
    for artifact in manifest["artifacts"]:
        path = Path(artifact["path"])
        payload = path.read_bytes()
        expected_sha = artifact.get("sha256") or artifact.get("client_sha256")
        if not expected_sha:
            raise RuntimeError(f"upstream artifact has no SHA-256 field: {path}")
        if len(payload) != artifact["bytes"] or sha256(payload) != expected_sha.lower():
            raise RuntimeError(f"upstream artifact changed or missing: {path}")
    return manifest, actual_manifest_sha


def copy_reference_artifacts(folder: Path, manifest: dict[str, Any], destination: Path) -> list[dict[str, Any]]:
    copied: list[dict[str, Any]] = []
    allowed_roots = ("reports\\", "results\\", "receipts\\", "manifests\\", "crates\\")
    for artifact in manifest["artifacts"]:
        role = artifact.get("role") or artifact.get("rel_path")
        if not role:
            raise RuntimeError("upstream artifact has neither role nor rel_path")
        normalized_role = role.replace("/", "\\")
        if not normalized_role.lower().startswith(allowed_roots):
            continue
        source = Path(artifact["path"])
        relative = Path(*normalized_role.split("\\"))
        target = destination / relative
        payload = source.read_bytes()
        write_exact(target, payload)
        copied.append(
            {
                "path": target.relative_to(CLONE).as_posix(),
                "source_path": str(source),
                "bytes": len(payload),
                "sha256": sha256(payload),
            }
        )
    manifest_name = "RELEASE-FREEZE-V11-R2.json" if "v02" in folder.name else "RELEASE-FREEZE-V11.json"
    target_manifest = destination / "manifests" / manifest_name
    manifest_source = folder / "manifests" / manifest_name
    write_exact(target_manifest, manifest_source.read_bytes())
    copied.append(
        {
            "path": target_manifest.relative_to(CLONE).as_posix(),
            "source_path": str(manifest_source),
            "bytes": target_manifest.stat().st_size,
            "sha256": sha256(target_manifest.read_bytes()),
        }
    )
    return copied


def extract_tool_catalog(wrapper: Path, destination: Path) -> int:
    tree = ast.parse(wrapper.read_text(encoding="utf-8"), filename=str(wrapper))
    assignment = next(
        node for node in tree.body
        if isinstance(node, ast.Assign)
        and any(isinstance(target, ast.Name) and target.id == "FOUNDRY_TOOLS" for target in node.targets)
    )
    tools = ast.literal_eval(assignment.value)
    normalized = [
        {"name": name, "description": description, "inputSchema": schema}
        for name, description, schema in tools
    ]
    payload = (json.dumps(normalized, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    write_exact(destination, payload)
    return len(normalized)


def create_snapshot_repo(root: Path, files: list[dict[str, Any]]) -> str:
    root.mkdir(parents=True, exist_ok=True)
    if not (root / ".git").exists():
        subprocess.run(["git", "init", "--quiet", str(root)], check=True)
        git(root, "config", "user.name", "ORRAENIX Frozen Snapshot")
        git(root, "config", "user.email", "frozen-snapshot@local.invalid")
        git(root, "config", "core.autocrlf", "false")
        git(root, "config", "core.filemode", "false")
        git(root, "add", "-A")
        git(root, "commit", "--quiet", "-m", "Freeze remote-visible FDR-11 R2 source snapshot")
    if git(root, "status", "--porcelain").strip():
        raise RuntimeError(f"snapshot repository is not clean: {root}")
    commit = git(root, "rev-parse", "HEAD").decode("ascii").strip()
    indexed = [
        name for name in git(root, "ls-files", "-z").decode("utf-8").split("\0")
        if name.endswith((".rs", ".py"))
    ]
    if len(files) != len(indexed):
        raise RuntimeError(f"snapshot source count mismatch: {root}")
    return commit


def main() -> None:
    v1, v1_sha = verify_upstream_freeze(FDR11_V1, EXPECTED_V1_FREEZE)
    r2, r2_sha = verify_upstream_freeze(FDR11_R2, EXPECTED_R2_FREEZE)
    if sha256(R2_HOST.read_bytes()) != EXPECTED_R2_HOST:
        raise RuntimeError("FDR-11 R2 host binary hash does not match the frozen release")

    selections: dict[str, tuple[dict[str, Any], list[tuple[str, bytes, str]]]] = {}
    for spec in ROOT_SPECS:
        repo = spec["repo"]
        resolved_commit = git(repo, "rev-parse", "--verify", f"{spec['commit']}^{{commit}}").decode("ascii").strip()
        if resolved_commit != spec["commit"]:
            raise RuntimeError(f"pinned commit resolution mismatch for {spec['name']}: {resolved_commit}")
        head = git(repo, "rev-parse", "HEAD").decode("ascii").strip()
        if spec["require_head"] and head != spec["commit"]:
            raise RuntimeError(f"source HEAD drift for {spec['name']}: {head}")
        tracked = tree_paths(repo, spec["commit"], spec["prefix"])
        if spec["require_head"]:
            dirty = status_map(repo, spec["prefix"])
            physical_root = repo / Path(*spec["prefix"].split("/"))
            ordered = runtime_ordered_candidates(
                physical_root, spec["prefix"], tracked, dirty, spec["max_files"]
            )
        else:
            ordered = runtime_ordered_tree_candidates(
                spec["prefix"], tracked, spec["max_files"]
            )
        if len(ordered) != spec["expected_files"]:
            raise RuntimeError(
                f"remote-visible source count changed for {spec['name']}: "
                f"{len(ordered)} != {spec['expected_files']}"
            )
        files: list[tuple[str, bytes, str]] = []
        for repo_path in ordered:
            relative = repo_path[len(spec["prefix"].rstrip("/")) + 1:]
            payload = git(repo, "show", f"{spec['commit']}:{repo_path}")
            destination = CLONE / "snapshots" / spec["name"] / Path(*relative.split("/"))
            write_exact(destination, payload)
            blob = git(repo, "rev-parse", f"{spec['commit']}:{repo_path}").decode("ascii").strip()
            files.append((relative, payload, blob))
        selections[spec["name"]] = (spec, files)

    bin_dir = CLONE / "bin"
    host_target = bin_dir / "foundry-host-v11.exe"
    write_exact(host_target, R2_HOST.read_bytes())

    reference_files: list[dict[str, Any]] = []
    reference_files += copy_reference_artifacts(
        FDR11_V1, v1, CLONE / "reference" / "FDR11-v01"
    )
    reference_files += copy_reference_artifacts(
        FDR11_R2, r2, CLONE / "reference" / "FDR11-R2"
    )
    for version, folder, filename in (
        ("FDR11-v01", FDR11_V1, "LIBRARY-REGISTRATION-RECEIPT-V11.json"),
        ("FDR11-R2", FDR11_R2, "LIBRARY-REGISTRATION-RECEIPT-V11-R2.json"),
    ):
        source = folder / "receipts" / filename
        if source.is_file():
            target = CLONE / "reference" / version / "receipts" / filename
            write_exact(target, source.read_bytes())
            reference_files.append(
                {
                    "path": target.relative_to(CLONE).as_posix(),
                    "source_path": str(source),
                    "bytes": target.stat().st_size,
                    "sha256": sha256(target.read_bytes()),
                }
            )

    tool_count = extract_tool_catalog(
        FDR11_R2 / "workbench-rc" / "workbench_fdr11_rc.py",
        CLONE / "mcp" / "FOUNDRY-TOOLS-V11-R2.json",
    )
    if tool_count != 14:
        raise RuntimeError(f"unexpected frozen MCP tool count: {tool_count}")

    root_records = []
    for name, (spec, files) in selections.items():
        snapshot_root = CLONE / "snapshots" / name
        local_commit = create_snapshot_repo(snapshot_root, files)
        root_records.append(
            {
                "repo_name": name,
                "original_repo_root": str(spec["repo"]),
                "original_commit": spec["commit"],
                "original_subroot": spec["prefix"],
                "snapshot_git_commit": local_commit,
                "file_count": len(files),
                "files": [
                    {
                        "path": relative,
                        "original_blob": blob,
                        "bytes": len(payload),
                        "sha256": sha256(payload),
                    }
                    for relative, payload, blob in files
                ],
            }
        )

    all_files = []
    clone_manifest_path = CLONE / "manifests" / "FROZEN-CLONE-MANIFEST-V01.json"
    for path in sorted(CLONE.rglob("*")):
        if not path.is_file() or ".git" in path.parts or path == clone_manifest_path:
            continue
        payload = path.read_bytes()
        all_files.append(
            {
                "path": path.relative_to(CLONE).as_posix(),
                "bytes": len(payload),
                "sha256": sha256(payload),
            }
        )

    manifest = {
        "clone_id": "orraenix-agent-frozen-clone-v01",
        "base_candidate": "FDR-11-R2",
        "staged_utc_date": "2026-12-16",
        "clone_state": "STAGED_NOT_LAUNCHED",
        "qualification": "HOLD",
        "authority": "proposed",
        "review_kind": "exploratory_ai_only",
        "upstream": {
            "v01_freeze_manifest_sha256": v1_sha,
            "r2_freeze_manifest_sha256": r2_sha,
            "r2_host_sha256": EXPECTED_R2_HOST,
            "v01_library_run": "research:run:orraenix-foundry:fdr11-v01-a001:c98c162d71c3d0455f82",
            "r2_library_run": "research:run:orraenix-foundry-fdr11-v02:a001:2bd694303323e5cd67aa",
            "benchmarks_rerun": False,
            "r2_open_gates": ["24-hour wall-clock soak", "owner visual GUI sign-off"],
        },
        "interface": {
            "mcp_tool_count": 14,
            "includes_live_workbench_tools": False,
            "stdio_bound_principal": "remote_scientific_agent",
            "published_tools_are_read_only": True,
            "maintenance_admin_telemetry_shutdown_exposed": False,
            "watcher_enabled": False,
            "state_isolation": "clone-only per MCP process",
            "embedding_dependency": "pinned local 768D Jina pipe; not bundled",
        },
        "source_scope": {
            "indexed_remote_visible_files": sum(record["file_count"] for record in root_records),
            "excluded_modified_or_untracked": True,
            "excluded_foundry_archive_untracked_files": 12,
            "benchmark_corpus_note": "R2's reported 267-file owner-visible corpus is not the clone's 208-file remote-agent snapshot.",
            "original_file_set_parity": "NOT_ESTABLISHED: the R2 release freeze records root revisions and counts, but has no per-file benchmark input manifest",
            "roots": root_records,
        },
        "reference_evidence_files": reference_files,
        "artifacts": all_files,
        "materialization_failures": [
            "attempt 01 stopped before copying payload: v01 release manifest uses client_sha256 while R2 uses sha256; verifier corrected and retried",
            "attempt 02 stopped before copying payload: local R2 manifest pin omitted the final hexadecimal e; digest re-read from the unchanged manifest and corrected",
            "attempt 03 stopped before copying payload: the live clean-rust worktree HEAD had advanced beyond the R2-pinned commit; source selection changed to the pinned Git tree, while ORRÆA and Phoenix still require exact recorded HEADs",
            "attempt 04 stopped during v01 evidence copying: v01 entries use rel_path while R2 entries use role; copy logic now accepts both names",
            "attempt 05 found README and materializer hashes stale after a documentation edit; source payload remained intact and the manifest was regenerated",
            "attempt 06 found the existing clone manifest listed itself after a regeneration, causing one inevitable hash mismatch; the self-reference is now excluded",
        ],
        "manifest_self_hash_excluded": True,
    }
    manifest_path = CLONE / "manifests" / "FROZEN-CLONE-MANIFEST-V01.json"
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(
        json.dumps(
            {
                "clone": str(CLONE),
                "roots": {item["repo_name"]: item["file_count"] for item in root_records},
                "total_remote_visible_source_files": manifest["source_scope"]["indexed_remote_visible_files"],
                "mcp_tools": tool_count,
                "reference_evidence_files": len(reference_files),
                "upstream_frozen_manifests_verified": [v1_sha, r2_sha],
                "manifest": str(manifest_path),
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
