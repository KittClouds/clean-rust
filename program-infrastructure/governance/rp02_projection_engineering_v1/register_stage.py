"""Register exact synthetic engineering stages using the existing live Library.

This is Chief control-plane code, never part of a collector/consumer closure.
It cannot grant historical access. The existing local executor owns launch,
attempt/output custody and lease release; stage payloads are create-only.
"""
from __future__ import annotations

import argparse
import getpass
import hashlib
import importlib.util
import json
import os
import secrets
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import quote
import zipfile

HERE = Path(__file__).resolve().parent
GOVERNANCE = HERE.parent
sys.path.insert(0, str(GOVERNANCE))
_BINARY_CONTRACT_SPEC = importlib.util.spec_from_file_location(
    "rp02_binary_manifest_contract_v1",
    GOVERNANCE / "rp02_projection_boundary_v2" / "binary_manifest_contract_v1.py")
if _BINARY_CONTRACT_SPEC is None or _BINARY_CONTRACT_SPEC.loader is None:
    raise RuntimeError("BINARY_MANIFEST_CONTRACT_MODULE")
binary_contract = importlib.util.module_from_spec(_BINARY_CONTRACT_SPEC)
_BINARY_CONTRACT_SPEC.loader.exec_module(binary_contract)
import reconcile_e4_scoring_authority_v2 as m
import rp02_local_dispatch_guard_v1 as dispatch_guard

RUN = "chief.rp02.metadata-projection.synthetic.v1"
ACTOR = "chief-rp02-engineering-v1"
RESOURCE = "cpu.library.local.rp02-synthetic.v1"
CONTROL = Path.home() / ".codex/rp02-chief-control-20261020-v1"
TOKEN = CONTROL / "engineering.actor.secret"
PARENT = "sha256:89a0842905f5a845eca1ae4103651c7209761e4506803e14e7d2c93ae5ae7eb6"
PYTHON_RUNTIME_MANIFEST = Path(
    r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261021\rp02-projection-boundary-v2\PYTHON-RUNTIME-CLOSURE-v3.json"
)
PYTHON_BASE = Path(r"C:\Users\shuga\AppData\Local\Programs\Python\Python313")
PYTHON_VENV = Path(r"C:\code land\clean-rust\program-infrastructure\kammi-ledger\.venv\Scripts\python.exe")
RUNTIME_PLAN = Path(
    r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261020\rp02-projection-engineering-v1\RUNTIME-PLAN-v1.json"
)
SOURCE_CLOSURE = Path(
    r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261021\rp02-projection-boundary-v2\RUST-V3-SOURCE-CLOSURE-v1.json"
)
SOURCE_SNAPSHOT = Path(
    r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261021\rp02-projection-boundary-v2\RUST-V3-SOURCE-SNAPSHOT-v1.zip"
)
SOURCE_ROOTS = (
    Path(r"C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\engineering\rp02-projection-v3"),
    Path(r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_engineering_v1"),
    Path(r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_audit_control_v1"),
    Path(r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_boundary_v2"),
    Path(r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_completion_v1"),
)
BOUNDARY_INBOX = Path(
    r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261021\rp02-projection-boundary-v2"
)
BOUNDARY_BUILD = Path(r"C:\rp02-v3-build-evidence-20261021-v1")
BUILD_DEPENDENCY = Path(r"C:\rp02-v3-resolve-evidence-20261021-v1\DEPENDENCY-CLOSURE.json")
BOUNDARY_FIXTURE_EVIDENCE = Path(r"C:\rp02-v3-fixture-evidence-20261021-v1")
BOUNDARY_FIXTURES = Path(r"C:\rp02-v3-fixtures-20261021-v1")
BOUNDARY_SETUP = Path(r"C:\rp02-v3-boundary-setup-evidence-20261021-v1")
BOUNDARY_SCOPE = "sha256:12a563fc0b6fef02033c2605eddb7e58706d8d2f856a656c0b7e8e6a7b264baa"


def save(path: Path, value: dict) -> None:
    with path.open("xb") as f:
        f.write(m.canonical(value))


def file_id(path: Path) -> dict:
    original = path.absolute()
    m.require(not original.is_symlink()
              and not (getattr(original.lstat(), "st_file_attributes", 0) & 0x400),
              "source reparse point refused")
    path = original.resolve(strict=True)
    m.require(path == original, "source path alias refused")
    with path.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": "sha256:" + digest}


def _runtime_tree(base: Path, excluded: Path) -> tuple[set[str], set[str]]:
    original_base = base.absolute()
    base_info = original_base.lstat()
    m.require(not original_base.is_symlink()
              and not (getattr(base_info, "st_file_attributes", 0) & 0x400),
              "runtime root reparse refused")
    base = original_base.resolve(strict=True)
    m.require(base == original_base, "runtime root alias refused")
    excluded_key = str(excluded.absolute()).casefold()
    file_paths: set[str] = set()
    directory_paths: set[str] = set()
    for current, directories, names in os.walk(base, followlinks=False):
        current_path = Path(current)
        current_key = str(current_path.resolve(strict=True)).casefold()
        if current_key == excluded_key:
            directories[:] = []
            continue
        current_info = current_path.lstat()
        m.require(not current_path.is_symlink()
                  and not (getattr(current_info, "st_file_attributes", 0) & 0x400),
                  "runtime directory reparse refused")
        directory_paths.add(str(current_path.resolve(strict=True)).casefold())
        kept = []
        for name in sorted(directories):
            child = current_path / name
            if str(child.absolute()).casefold() == excluded_key:
                continue
            info = child.lstat()
            m.require(not child.is_symlink()
                      and not (getattr(info, "st_file_attributes", 0) & 0x400),
                      "runtime directory reparse refused")
            kept.append(name)
        directories[:] = kept
        for name in sorted(names):
            child = current_path / name
            info = child.lstat()
            m.require(not child.is_symlink()
                      and not (getattr(info, "st_file_attributes", 0) & 0x400)
                      and child.is_file(), "runtime file reparse or type refused")
            file_paths.add(str(child.resolve(strict=True)).casefold())
    return file_paths, directory_paths


def _source_tree(root: Path) -> set[str]:
    original = root.absolute()
    info = original.lstat()
    m.require(not original.is_symlink()
              and not (getattr(info, "st_file_attributes", 0) & 0x400),
              "source root reparse refused")
    root = original.resolve(strict=True)
    m.require(root == original, "source root alias refused")
    found = set()
    for current, directories, names in os.walk(root, followlinks=False):
        current_path = Path(current)
        kept = []
        for name in sorted(directories):
            if name in {".git", "target", "__pycache__"}:
                continue
            child = current_path / name
            info = child.lstat()
            m.require(not child.is_symlink()
                      and not (getattr(info, "st_file_attributes", 0) & 0x400),
                      "source directory reparse refused")
            kept.append(name)
        directories[:] = kept
        for name in sorted(names):
            child = current_path / name
            info = child.lstat()
            m.require(not child.is_symlink()
                      and not (getattr(info, "st_file_attributes", 0) & 0x400)
                      and child.is_file(), "source file reparse or type refused")
            found.add(str(child.resolve(strict=True)).casefold())
    return found


def _complete_tree(root: Path) -> set[str]:
    original = root.absolute()
    info = original.lstat()
    m.require(not original.is_symlink()
              and not (getattr(info, "st_file_attributes", 0) & 0x400),
              "inventory root reparse refused")
    root = original.resolve(strict=True)
    m.require(root == original, "inventory root alias refused")
    found = set()
    for current, directories, names in os.walk(root, followlinks=False):
        current_path = Path(current)
        kept = []
        for name in sorted(directories):
            child = current_path / name
            info = child.lstat()
            m.require(not child.is_symlink()
                      and not (getattr(info, "st_file_attributes", 0) & 0x400),
                      "inventory directory reparse refused")
            kept.append(name)
        directories[:] = kept
        for name in sorted(names):
            child = current_path / name
            info = child.lstat()
            m.require(not child.is_symlink()
                      and not (getattr(info, "st_file_attributes", 0) & 0x400)
                      and child.is_file(), "inventory file reparse or type refused")
            found.add(str(child.resolve(strict=True)).casefold())
    return found


def validate_source_closure(operation: dict, sources: list[dict]) -> None:
    source_map = {item["path"].casefold(): item for item in sources}
    closure_id = file_id(SOURCE_CLOSURE)
    snapshot_id = file_id(SOURCE_SNAPSHOT)
    m.require(source_map.get(closure_id["path"].casefold()) == closure_id
              and source_map.get(snapshot_id["path"].casefold()) == snapshot_id,
              "frozen source closure or snapshot is not registered")
    closure = m.strict_json(SOURCE_CLOSURE.read_bytes())
    m.require(closure.get("schema") == "RP02_ROOT_SOURCE_CLOSURE_V2"
              and isinstance(closure.get("roots"), list)
              and len(closure["roots"]) == len(SOURCE_ROOTS),
              "frozen source closure schema mismatch")
    m.require(operation.get("operation_limits", {}).get("source_closure") == closure_id["sha256"],
              "operation source closure identity mismatch")
    expected_archive = set()
    with zipfile.ZipFile(SOURCE_SNAPSHOT, "r") as archive:
        names = archive.namelist()
        m.require(len(names) == len(set(names)), "source snapshot duplicate entries")
        for index, (root_record, expected_root) in enumerate(zip(closure["roots"], SOURCE_ROOTS, strict=True)):
            root = Path(root_record.get("path", ""))
            m.require(root.resolve(strict=True) == expected_root.resolve(strict=True),
                      "source closure root identity mismatch")
            rows = root_record.get("files")
            m.require(isinstance(rows, list), "source closure files missing")
            row_paths = [row.get("path", "").casefold() for row in rows]
            m.require(len(row_paths) == len(set(row_paths)), "source closure duplicate file identity")
            m.require(set(row_paths) == _source_tree(expected_root), "source root membership mismatch")
            for row in rows:
                m.require(isinstance(row, dict) and set(row) == {"path", "bytes", "sha256"}
                          and file_id(Path(row["path"])) == row
                          and source_map.get(row["path"].casefold()) == row,
                          "source closure member is missing or changed")
                archive_name = f"root-{index}/" + Path(row["path"]).relative_to(root).as_posix()
                raw = archive.read(archive_name)
                m.require(len(raw) == row["bytes"]
                          and "sha256:" + hashlib.sha256(raw).hexdigest() == row["sha256"],
                          "source snapshot file content mismatch")
                expected_archive.add(archive_name)
    m.require(set(names) == expected_archive, "source snapshot membership mismatch")


def validate_boundary_inputs(operation: dict, sources: list[dict]) -> None:
    if not operation["stage_id"].startswith("RP02_SYNTHETIC_RUST_V3_BOUNDARY_"):
        return
    source_map = {item["path"].casefold(): item for item in sources}
    limits = operation["operation_limits"]
    binary_manifest_path = BOUNDARY_BUILD / "BINARY-MANIFEST.json"
    fixture_manifest_path = BOUNDARY_FIXTURE_EVIDENCE / "FIXTURE-MANIFEST.json"
    dependency_path = Path(r"C:\rp02-v3-resolve-evidence-20261021-v1\DEPENDENCY-CLOSURE.json")
    binary_identity = file_id(binary_manifest_path)
    fixture_identity = file_id(fixture_manifest_path)
    dependency_identity = file_id(dependency_path)
    for identity in (binary_identity, fixture_identity, dependency_identity):
        m.require(source_map.get(identity["path"].casefold()) == identity,
                  "boundary prerequisite is not exactly source-bound")
    m.require(limits.get("binary_manifest") == binary_identity["sha256"]
              and limits.get("fixture_manifest") == fixture_identity["sha256"]
              and limits.get("dependency_closure") == dependency_identity["sha256"],
              "boundary prerequisite identity mismatch")
    dependency = m.strict_json(dependency_path.read_bytes())
    m.require(dependency.get("schema") == "RP02_SYNTHETIC_DEPENDENCY_CLOSURE_V1"
              and dependency.get("synthetic_only") is True
              and dependency.get("historical_access") is False
              and dependency.get("crate") == str(SOURCE_ROOTS[0]),
              "boundary dependency closure is not synthetic-only")

    manifest = m.strict_json(binary_manifest_path.read_bytes())
    binary_records = binary_contract.validate_manifest(
        manifest, bins_directory=BOUNDARY_BUILD / "bins",
        dependency_closure=dependency_identity,
        root_source_closure=file_id(SOURCE_CLOSURE), digest_file=file_id)
    for row in binary_records.values():
        actual = {key: row[key] for key in ("path", "bytes", "sha256")}
        m.require(source_map.get(actual["path"].casefold()) == actual,
                  "boundary binary source identity mismatch")
    binary_paths = {row["path"].casefold() for row in binary_records.values()}
    m.require(binary_paths == _complete_tree(BOUNDARY_BUILD / "bins"),
              "boundary binary directory membership mismatch")

    fixture_manifest = m.strict_json(fixture_manifest_path.read_bytes())
    m.require(set(fixture_manifest) == {"schema", "root", "files"}
              and fixture_manifest.get("schema") == "RP02_SYNTHETIC_FIXTURE_INVENTORY_V1"
              and fixture_manifest.get("root") == str(BOUNDARY_FIXTURES),
              "synthetic fixture manifest schema mismatch")
    fixture_rows = fixture_manifest.get("files")
    m.require(isinstance(fixture_rows, list), "synthetic fixture inventory missing")
    fixture_paths = set()
    for row in fixture_rows:
        m.require(isinstance(row, dict) and set(row) == {"path", "bytes", "sha256"},
                  "synthetic fixture record schema mismatch")
        actual = file_id(Path(row["path"]))
        m.require(actual == row and source_map.get(actual["path"].casefold()) == actual,
                  "synthetic fixture source identity mismatch")
        fixture_paths.add(actual["path"].casefold())
    m.require(len(fixture_paths) == len(fixture_rows)
              and fixture_paths == _complete_tree(BOUNDARY_FIXTURES),
              "synthetic fixture directory membership mismatch")

    if operation["stage_id"].endswith("_EXERCISE_V1"):
        binding_path = BOUNDARY_INBOX / "BOUNDARY-EXERCISE-BINDING-v1.json"
        transport_path = BOUNDARY_INBOX / "SYNTHETIC-EXERCISE-TRANSPORT-v1.json"
        setup_receipt = BOUNDARY_SETUP / "SETUP-RECEIPT.json"
        binding_identity, transport_identity, setup_identity = (
            file_id(binding_path), file_id(transport_path), file_id(setup_receipt))
        for identity in (binding_identity, transport_identity, setup_identity):
            m.require(source_map.get(identity["path"].casefold()) == identity,
                      "boundary exercise predecessor is not source-bound")
        body = m.strict_json(binding_path.read_bytes())
        m.require(set(body) == {"schema", "synthetic_root", "setup_id", "transport_file",
                                "transport_id", "engineering_scope_id"}
                  and body.get("schema") == "RP02_CHIEF_BOUNDARY_EXERCISE_BINDING_V1"
                  and body.get("synthetic_root") == r"C:\rp02-synthetic-20261021-v4"
                  and body.get("setup_id") == setup_identity["sha256"]
                  and Path(body.get("transport_file", "")).resolve(strict=True) == transport_path.resolve(strict=True)
                  and body.get("transport_id") == transport_identity["sha256"]
                  and body.get("engineering_scope_id") == BOUNDARY_SCOPE,
                  "boundary exercise predecessor binding mismatch")


def validate_build_predecessor(operation: dict, sources: list[dict]) -> tuple[dict, dict, dict] | None:
    stage = operation["stage_id"]
    if stage in {"RP02_SYNTHETIC_RUST_V3_RESOLVE_V1", "RP02_SYNTHETIC_RUST_V3_BUILD_V1"}:
        return None
    source_map = {item["path"].casefold(): item for item in sources}
    build = dispatch_guard.STAGES["build"]["output_root"]
    registration = dispatch_guard.STAGES["build"]["registration_root"]
    result_path = registration / "worker-receipts/RESULT.json"
    finish_path = registration / "worker-receipts/FINISH.json"
    release_path = registration / "worker-receipts/RELEASE.json"
    custody_path = registration / "CHIEF-CUSTODY-CHECK.json"
    for path in (build, registration, result_path, finish_path, release_path, custody_path):
        dispatch_guard._no_reparse_components(path)
    manifest_path = build / "BINARY-MANIFEST.json"
    dependency_identity = file_id(BUILD_DEPENDENCY)
    closure_identity = file_id(SOURCE_CLOSURE)
    manifest_identity = file_id(manifest_path)
    result = m.strict_json(result_path.read_bytes())
    receipt_root = registration / "worker-receipts"
    for path in (*[Path(item) for item in _complete_tree(build)], result_path, finish_path,
                  release_path, custody_path,
                  receipt_root / "stdout.log", receipt_root / "stderr.log"):
        actual = file_id(path)
        m.require(source_map.get(actual["path"].casefold()) == actual,
                  "build output or Library receipt is not source-bound")
    dependency = m.strict_json(BUILD_DEPENDENCY.read_bytes())
    m.require(dependency.get("schema") == "RP02_SYNTHETIC_DEPENDENCY_CLOSURE_V1"
              and dependency.get("synthetic_only") is True
              and dependency.get("historical_access") is False
              and dependency.get("crate") == str(SOURCE_ROOTS[0]),
              "build predecessor dependency closure is not synthetic-only")
    manifest = m.strict_json(manifest_path.read_bytes())
    records = binary_contract.validate_manifest(
        manifest, bins_directory=build / "bins", dependency_closure=dependency_identity,
        root_source_closure=closure_identity, digest_file=file_id)
    expected_tree = {str((build / relative).resolve(strict=True)).casefold()
                     for relative in dispatch_guard.expected_outputs("build")}
    m.require(_complete_tree(build) == expected_tree,
              "build predecessor output inventory is incomplete or has extras")
    for row in records.values():
        actual = {key: row[key] for key in ("path", "bytes", "sha256")}
        m.require(source_map.get(actual["path"].casefold()) == actual,
                  "build predecessor binary is not source-bound")
    finish = m.strict_json(finish_path.read_bytes())
    release = m.strict_json(release_path.read_bytes())
    custody = m.strict_json(custody_path.read_bytes())
    receipt_artifact = binary_contract.validate_registered_build_result(
        result, finish, registration_root=registration, output_root=build,
        expected_outputs=dispatch_guard.expected_outputs("build"),
        manifest=manifest, digest_file=file_id,
        canonical_id=lambda value: m.raw_id(m.canonical(value)))
    binary_contract.validate_build_custody_receipt(
        custody, release, result, finish, expected_stage_id=dispatch_guard.STAGES["build"]["stage_id"])
    binding = {"attempt_id": result["attempt_id"], "stage_id": result["stage_id"],
               "receipt_artifact_id": receipt_artifact,
               "result_file": file_id(result_path), "finish_file": file_id(finish_path),
               "release_file": file_id(release_path), "custody_file": file_id(custody_path)}
    m.require(operation.get("operation_limits", {}).get("build_predecessor") == binding,
              "operation does not bind the exact successful build predecessor")
    m.require(source_map.get(manifest_identity["path"].casefold()) == manifest_identity,
              "build manifest is not source-bound")
    return binding, result, finish


def validate_python_runtime_binding(operation: dict, sources: list[dict]) -> None:
    binding = operation.get("python_runtime_binding")
    m.require(isinstance(binding, dict) and set(binding) == {"path", "bytes", "sha256"},
              "exact Python runtime manifest binding required")
    m.require(Path(binding["path"]).resolve(strict=True) == PYTHON_RUNTIME_MANIFEST.resolve(strict=True),
              "unexpected Python runtime manifest path")
    source_map = {item["path"].casefold(): item for item in sources}
    m.require(len(source_map) == len(sources), "duplicate source path identity")
    m.require(source_map.get(binding["path"].casefold()) == binding,
              "Python runtime manifest is not an exact registered source")
    manifest = m.strict_json(Path(binding["path"]).read_bytes())
    m.require(manifest.get("schema") == "RP02_ISOLATED_PYTHON_RUNTIME_CLOSURE_V3"
              and set(manifest) == {"schema", "executable", "venv_configuration", "base_prefix",
                  "python_version", "implementation", "flags", "sys_path", "python_zip",
                  "system_root", "windows_version", "role_runtime_plan", "system_dlls",
                  "absent_optional_system_dlls", "pycache_prefix", "pycache_prefix_mode",
                  "base_directories", "files",
                  "excluded_unreachable_subtree"},
              "Python runtime closure schema mismatch")
    base = PYTHON_BASE.resolve(strict=True)
    excluded = base / "Lib" / "site-packages"
    executable = PYTHON_VENV.resolve(strict=True)
    venv_cfg = executable.parent.parent / "pyvenv.cfg"
    version_zip = base / "python313.zip"
    cache_prefix = executable
    m.require(manifest["base_prefix"] == str(base)
              and manifest["executable"] == file_id(executable)
              and manifest["venv_configuration"] == file_id(venv_cfg)
              and manifest["excluded_unreachable_subtree"] == str(excluded),
              "Python runtime root or executable identity mismatch")
    m.require(manifest["python_version"].startswith("3.13.")
              and manifest["implementation"] == {"name": "cpython", "cache_tag": "cpython-313"}
              and manifest["flags"] == {"isolated": 1, "no_site": 1,
                                         "dont_write_bytecode": 1, "optimize": 0},
              "Python runtime version or flags mismatch")
    expected_sys_path = [str(version_zip), str(base / "DLLs"), str(base / "Lib"), str(base)]
    m.require(manifest["sys_path"] == expected_sys_path
              and manifest["python_zip"] == {"path": str(version_zip), "expected_absent": True}
              and not version_zip.exists()
              and manifest["pycache_prefix"] == str(cache_prefix)
              and manifest["pycache_prefix_mode"] == "EXECUTABLE_FILE_NON_DIRECTORY_SENTINEL_V1"
              and cache_prefix.is_file(), "Python import search path/cache policy mismatch")
    system_root = Path(os.environ.get("SystemRoot", "")).resolve(strict=True)
    m.require(manifest["system_root"] == str(system_root), "Windows system root mismatch")
    version = sys.getwindowsversion()
    expected_windows = {"major": version.major, "minor": version.minor, "build": version.build,
                        "platform": version.platform, "service_pack": version.service_pack}
    m.require(manifest["windows_version"] == expected_windows, "Windows runtime version mismatch")

    plan_identity = file_id(RUNTIME_PLAN)
    m.require(manifest["role_runtime_plan"] == plan_identity
              and source_map.get(plan_identity["path"].casefold()) == plan_identity,
              "role runtime plan is not source-bound")
    plan = m.strict_json(RUNTIME_PLAN.read_bytes())
    m.require(set(plan) == {"schema", "images", "absent_optional_candidates"}
              and plan["schema"] == "RP02_CHIEF_PROSPECTIVE_RUNTIME_PLAN_V1"
              and isinstance(plan["images"], list)
              and isinstance(plan["absent_optional_candidates"], list),
              "role runtime plan schema mismatch")
    planned_images, runtime_images = plan["images"], manifest["system_dlls"]
    m.require(len(planned_images) == len(runtime_images),
              "system DLL closure count differs from the registered plan")
    for planned, runtime_image in zip(planned_images, runtime_images, strict=True):
        m.require(type(planned) is dict and set(planned) == {"path", "bytes", "sha256"}
                  and type(runtime_image) is dict
                  and set(runtime_image) == {"path", "bytes", "sha256"}
                  and os.path.normcase(runtime_image["path"]) == os.path.normcase(planned["path"])
                  and runtime_image["bytes"] == planned["bytes"]
                  and runtime_image["sha256"] == planned["sha256"],
                  "system DLL identity differs from the registered plan")
    m.require(manifest["absent_optional_system_dlls"] == plan["absent_optional_candidates"],
              "absent system DLL inventory differs from the registered plan")
    m.require(all(isinstance(item, str) for item in plan["absent_optional_candidates"])
              and len(plan["absent_optional_candidates"])
              == len(set(item.casefold() for item in plan["absent_optional_candidates"])),
              "invalid absent system-DLL inventory")

    file_rows = manifest["files"]
    m.require(isinstance(file_rows, list), "runtime file list required")
    file_records = {}
    for record in file_rows:
        m.require(isinstance(record, dict) and set(record) == {"path", "bytes", "sha256"}
                  and Path(record["path"]).is_absolute()
                  and type(record["bytes"]) is int and record["bytes"] >= 0,
                  "invalid runtime file record")
        key = record["path"].casefold()
        m.require(key not in file_records, "duplicate runtime file record")
        file_records[key] = record
        m.require(source_map.get(key) == record, "runtime member is not exactly registered")
    required_runtime = [manifest["executable"], manifest["venv_configuration"],
                        file_id(base / "python.exe"), file_id(base / "python3.dll"),
                        file_id(base / "python313.dll"), *manifest["system_dlls"]]
    for record in required_runtime:
        m.require(file_records.get(record["path"].casefold()) == record,
                  "required runtime member missing from complete file closure")

    base_prefix = str(base).rstrip("\\").casefold() + "\\"
    manifest_base_files = {path for path in file_records if path.startswith(base_prefix)}
    actual_base_files, actual_base_directories = _runtime_tree(base, excluded)
    m.require(manifest_base_files == actual_base_files,
              "Python base search root file membership mismatch")
    directories = manifest["base_directories"]
    m.require(isinstance(directories, list)
              and len(directories) == len({str(path).casefold() for path in directories})
              and {str(path).casefold() for path in directories} == actual_base_directories,
              "Python base search root directory membership mismatch")
    excluded_key = str(excluded).casefold()
    m.require(all(path != excluded_key and not path.startswith(excluded_key + "\\")
                  for path in actual_base_directories),
              "excluded site-packages became reachable")
    outside_base = set(file_records) - manifest_base_files
    allowed_outside = {manifest["executable"]["path"].casefold(),
                       manifest["venv_configuration"]["path"].casefold(),
                       *(record["path"].casefold() for record in manifest["system_dlls"])}
    m.require(outside_base == allowed_outside, "unclassified Python runtime file outside base root")
    m.require(operation.get("operation_limits", {}).get("python_runtime_closure") == binding["sha256"],
              "runtime closure limit binding mismatch")
    m.require(operation.get("operation_limits", {}).get("python_runtime_flags")
              == {"isolated": 1, "no_site": 1, "dont_write_bytecode": 1},
              "Python runtime flags are not bound in operation limits")
    if operation["stage_id"].startswith("RP02_SYNTHETIC_RUST_V3_BOUNDARY_"):
        expected_roots = [str((GOVERNANCE / "rp02_projection_engineering_v1").resolve(strict=True))]
    else:
        expected_roots = [str((GOVERNANCE / name).resolve(strict=True)) for name in (
            "rp02_projection_audit_control_v1", "rp02_projection_engineering_v1",
            "rp02_projection_completion_v1")]
    m.require(operation.get("python_application_import_roots") == expected_roots,
              "application import path is not the reviewed closed set")
    for root in expected_roots:
        prefix = root.rstrip("\\").casefold() + "\\"
        m.require(any(path == root.casefold() or path.startswith(prefix) for path in source_map),
                  "application import root has no registered source members")
    _validate_exact_stage_command(operation, source_map, manifest)


def _validate_exact_stage_command(operation: dict, source_map: dict, manifest: dict) -> None:
    stage = operation.get("stage_id")
    modes = {value["stage_id"]: (mode, value) for mode, value in dispatch_guard.STAGES.items()}
    m.require(stage in modes, "unregistered synthetic stage identity")
    mode, binding = modes[stage]
    runner = binding["runner"].resolve(strict=True)
    registration_root = binding["registration_root"].resolve(strict=False)
    cache_prefix = str(PYTHON_VENV.resolve(strict=True))
    expected = [manifest["executable"]["path"], "-I", "-S", "-B", "-X",
                f"pycache_prefix={cache_prefix}", str(runner), mode,
                str(registration_root)]
    m.require(operation.get("command") == expected
              and operation.get("registration_root") == str(registration_root)
              and operation.get("output_root") == str(binding["output_root"])
              and operation.get("attempt_id") == binding["attempt_id"]
              and operation.get("request_prefix") == binding["request_prefix"],
              "stage entrypoint or mode differs from exact registration")
    m.require(operation.get("expected_outputs") == dispatch_guard.expected_outputs(mode),
              "stage output inventory differs from exact registration")
    m.require(runner.as_posix().casefold() in {Path(path).as_posix().casefold()
              for path in source_map}, "exact stage entrypoint is not a registered source")
    limits = operation.get("operation_limits", {})
    m.require(operation.get("chief_scope") == {
        "run_id": RUN, "actor_id": ACTOR, "resource_id": RESOURCE,
        "required_actions": ["bind_spec", "authorize_stage", "acquire_lease", "execute_local"]},
        "Chief principal/resource/action scope differs")
    m.require(operation.get("synthetic_only") is True and operation.get("historical_access") is False
              and operation.get("model_execution") is False
              and limits.get("role_launches") is (mode == "exercise"),
              "stage operation scope differs from exact registration")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--operation", type=Path, required=True)
    args = parser.parse_args()
    operation = m.strict_json(args.operation.read_bytes())
    m.require(operation["synthetic_only"] is True and operation["historical_access"] is False,
              "operation scope is not synthetic-only")
    stage = operation["stage_id"]
    m.require(stage.startswith("RP02_SYNTHETIC_"), "stage is outside engineering namespace")
    prefix = operation["request_prefix"]
    out = Path(operation["registration_root"])
    m.require(not out.exists(), "registration identity already exists")
    command = operation["command"]
    m.require(isinstance(command, list) and command, "exact argv required")
    m.require(all(isinstance(path, str) and Path(path).is_absolute()
                  for path in operation["source_files"]), "absolute source paths required")
    sources = [file_id(Path(p)) for p in operation["source_files"]]
    m.require(len({s["path"].casefold() for s in sources}) == len(sources), "duplicate source binding")
    validate_source_closure(operation, sources)
    validate_boundary_inputs(operation, sources)
    validate_python_runtime_binding(operation, sources)
    build_predecessor = validate_build_predecessor(operation, sources)
    admin = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(admin)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE
              and status["journal_head"] == status["projection_head"], "live acceptance mismatch")
    if build_predecessor is not None:
        _, result, finish = build_predecessor
        dispatch_guard._no_reparse_components(CONTROL)
        dispatch_guard._no_reparse_components(TOKEN)
        token = TOKEN.read_text(encoding="ascii").strip()
        m.require(len(token) >= 32, "prior synthetic actor credential unavailable")
        actor = m.KammiClient(admin.base_url, token)
        attempt_id = dispatch_guard.STAGES["build"]["attempt_id"]
        attempt_path = ("/v1/attempts/" + quote(attempt_id, safe="")
                        + "?actor_id=" + quote(ACTOR, safe=""))
        attempt = actor.call("GET", attempt_path)
        binary_contract.validate_registered_attempt(
            attempt, finish, result, expected_attempt_id=attempt_id,
            expected_run_id=RUN, expected_stage_id=dispatch_guard.STAGES["build"]["stage_id"],
            expected_actor_id=ACTOR)
        lease_check = actor.call(
            "POST", "/v1/leases/" + quote(result["lease_id"], safe="") + "/validate", {
                "actor_id": ACTOR, "run_id": RUN, "resource_id": RESOURCE,
                "fencing_token": result["fencing_token"]})
        m.require(type(lease_check) is dict and lease_check.get("valid") is False,
                  "build predecessor lease fence remains valid")
    out.mkdir(parents=True, exist_ok=False)
    CONTROL.mkdir(parents=True, exist_ok=True)
    m.require(not CONTROL.is_symlink() and not TOKEN.is_symlink(), "control credential reparse refused")
    acl = subprocess.run([str(Path(os.environ["SystemRoot"]) / "System32/icacls.exe"),
                          str(CONTROL), "/inheritance:r", "/grant:r",
                          getpass.getuser() + ":(OI)(CI)F", "*S-1-5-18:(OI)(CI)F"],
                         capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW)
    m.require(acl.returncode == 0, "Chief control credential ACL failed")
    if not TOKEN.exists():
        with TOKEN.open("x", encoding="ascii") as f:
            f.write(secrets.token_urlsafe(48))
    token = TOKEN.read_text().strip()
    admin.create_run(RUN, "program-infrastructure", "chief-kammi", "chief-rp02-synthetic-v1:run")
    admin.call("POST", "/v1/actors", {
        "actor_id": ACTOR, "kind": "service", "lab": "program-infrastructure",
        "credential_sha256": hashlib.sha256(token.encode()).hexdigest(),
        "request_id": "chief-rp02-synthetic-v1:actor"})
    admin.call("POST", "/v1/resources", {
        "resource_id": RESOURCE, "kind": "CPU_POOL", "host": "local",
        "constraints": {"role": "synthetic-security-engineering", "max_concurrent_leases": "1",
                        "cuda": "forbidden", "historical_access": "forbidden",
                        "build_parallelism": "2", "test_principals": "distinct zero-capability AppContainers",
                        "execution": "exact stage manifest and local gateway only",
                        "resource_limits": "stage-bound; OS job hard limits required for isolated test roles"},
        "request_id": "chief-rp02-synthetic-v1:resource"})
    policy = {"schema": "KAMMI_POLICY_V1", "stage_id": stage, "version": "v1",
              "requires": {"scientific_spec": "SEALED", "execution_spec": "SEALED",
                           "predecessor_seal": "VERIFIED", "actor": "AUTHORIZED"},
              "forbids": {"truth_label_contact": True, "eval_panel_opened": True}}
    ph = admin.call("POST", "/v1/policies", {"policy": policy, "request_id": prefix + ":policy"})["policy_hash"]
    expiry = (datetime.now(timezone.utc) + timedelta(hours=4)).isoformat()
    grants = {}
    for action in ("bind_spec", "authorize_stage", "acquire_lease", "execute_local"):
        body = {"grant_id": prefix + "-" + action, "actor_id": ACTOR, "action": action,
                "run_id": RUN, "stage_id": stage, "policy_hash": ph,
                "expires_utc": expiry, "request_id": prefix + ":grant:" + action}
        grants[action] = {"request": body, "response": admin.call("POST", "/v1/grants", body)}
    spec = {"schema": "KAMMI_LOCAL_EXECUTION_V1", "run_id": RUN, "stage_id": stage,
            "actor_id": ACTOR, "command": command, "cwd": operation["cwd"],
            "output_root": operation["output_root"], "expected_outputs": operation["expected_outputs"],
            "max_output_bytes": operation["max_output_bytes"],
            "timeout_seconds": operation["timeout_seconds"], "poll_seconds": 2, "source_files": sources}
    save(out / "EXECUTION-SPEC.json", spec)
    save(out / "CHIEF-EXACT-SCOPE.json", operation)
    records = {}
    for name, path in (("owner", HERE / "owner_scope.json"), ("scope", out / "CHIEF-EXACT-SCOPE.json"),
                       ("execution", out / "EXECUTION-SPEC.json"), ("issuer", Path(__file__))):
        records[name] = admin.register_file(path, "rp02-synthetic-engineering-control", "chief-kammi", prefix + ":artifact:" + name)["artifact_id"]
    seal = admin.create_seal(list(records.values()), [PARENT], "chief-kammi", prefix + ":spec-seal")
    actor = m.KammiClient(admin.base_url, token)
    # SCIENTIFIC is the existing Library contract slot; its payload is engineering-only scope.
    for kind, identity in (("SCIENTIFIC", records["scope"]), ("EXECUTION", records["execution"])):
        actor.call("POST", "/v1/specs/bind", {"run_id": RUN, "stage_id": stage,
            "spec_kind": kind, "artifact_id": identity, "seal_root": seal["root"],
            "actor_id": ACTOR, "request_id": prefix + ":bind:" + kind})
    actor.call("POST", f"/v1/seals/{seal['root']}/verify-for-run", {
        "run_id": RUN, "stage_id": stage, "actor_id": ACTOR, "request_id": prefix + ":verify"})
    auth = actor.authorization_request({"run_id": RUN, "stage_id": stage, "actor_id": ACTOR,
                                       "expires_utc": expiry, "request_id": prefix + ":authorize"})
    m.require(auth["receipt"]["decision"] == "AUTHORIZED", "stage authorization denied")
    lease = actor.acquire_lease({"resource_id": RESOURCE, "run_id": RUN, "stage_id": stage,
        "actor_id": ACTOR, "purpose": "rp02_synthetic_engineering", "ttl_seconds": 1800,
        "request_id": prefix + ":lease"})
    m.require(lease["receipt"]["decision"] == "GRANTED", "lease denied")
    lr = lease["receipt"]
    request = {"actor_id": ACTOR, "run_id": RUN, "stage_id": stage,
               "authorization_id": auth["event_id"], "resource_id": RESOURCE,
               "lease_id": lr["lease_id"], "fencing_token": lr["fencing_token"],
               "attempt_id": operation["attempt_id"], "request_id": prefix + ":execute"}
    save(out / "WORKER-REQUEST.json", request)
    save(out / "GRANTS-AND-BINDINGS.json", {"grants": grants, "authorization": auth,
         "lease": lease, "spec_seal": seal, "artifacts": records,
         "library_acceptance": status["acceptance_identity"], "historical_access": False})
    print(json.dumps({"stage": stage, "status": "SYNTHETIC_STAGE_AUTHORIZED",
                      "execution_spec": records["execution"], "scope": records["scope"],
                      "authorization": auth["event_id"], "lease_id": lr["lease_id"],
                      "worker_request": str(out / "WORKER-REQUEST.json")}))


if __name__ == "__main__":
    main()
