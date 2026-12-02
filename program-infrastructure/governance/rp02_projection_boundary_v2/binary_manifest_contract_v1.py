"""Strict validator for the synthetic V3 role-separated binary manifest."""
from __future__ import annotations

from pathlib import Path
import os
import re
from typing import Callable


CRATE_ROOT = Path(
    r"C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\engineering\rp02-projection-v3"
)
CARGO = Path(
    r"C:\Users\shuga\.rustup\toolchains\1.98.1-x86_64-pc-windows-msvc\bin\cargo.exe"
)
TARGET_DIR = Path(r"G:\codex-runs\rp02-projection-20261021-v1-target")
ROLE_GROUPS = (
    ("default-roles", ("collector", "verifier", "boundary", "consumer-probe"), ()),
    ("signer-role", ("signer",), ("synthetic-signing",)),
    ("fixture-role", ("synthetic-fixtures",), ("synthetic-fixtures",)),
)
ROW_KEYS = {
    "name", "path", "bytes", "sha256", "features", "default_features",
    "build_argv", "source_target_identity",
}
IDENTITY_KEYS = {"path", "bytes", "sha256"}
BUILD_RESULT_KEYS = {
    "schema", "status", "attempt_id", "run_id", "stage_id", "authorization_id",
    "lease_id", "fencing_token", "library_acceptance", "output_root", "outputs",
    "pid_diagnostic_only", "model_launch_contact_event", "exit_code", "stdout", "stderr",
}


def _key(path: Path) -> str:
    return str(path.resolve(strict=False)).casefold()


def _require_plain_file(path: Path) -> None:
    if not path.is_absolute():
        raise ValueError("BINARY_MANIFEST_PATH_ABSOLUTE")
    normalized = Path(os.path.abspath(path))
    try:
        resolved = normalized.resolve(strict=True)
        metadata = normalized.lstat()
    except OSError as error:
        raise ValueError("BINARY_MANIFEST_PATH_UNAVAILABLE") from error
    if (resolved != normalized or normalized.is_symlink()
            or getattr(metadata, "st_file_attributes", 0) & 0x400
            or not normalized.is_file()):
        raise ValueError("BINARY_MANIFEST_PATH_REPARSE")


def _plain_tree_inventory(root: Path) -> tuple[set[str], set[str]]:
    original = root.absolute()
    try:
        metadata = original.lstat()
        resolved = original.resolve(strict=True)
    except OSError as error:
        raise ValueError("BUILD_OUTPUT_ROOT_UNAVAILABLE") from error
    if (resolved != original or original.is_symlink()
            or getattr(metadata, "st_file_attributes", 0) & 0x400 or not original.is_dir()):
        raise ValueError("BUILD_OUTPUT_ROOT_REPARSE")
    files: set[str] = set()
    directories: set[str] = set()
    for current, names, filenames in os.walk(resolved, followlinks=False):
        current_path = Path(current)
        for name in sorted(names):
            path = current_path / name
            info = path.lstat()
            if (path.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400
                    or not path.is_dir()):
                raise ValueError("BUILD_OUTPUT_DIRECTORY_REPARSE")
            directories.add(path.relative_to(resolved).as_posix().casefold())
        for name in sorted(filenames):
            path = current_path / name
            _require_plain_file(path)
            files.add(path.relative_to(resolved).as_posix().casefold())
    return files, directories


def _build_argv(names: tuple[str, ...], features: tuple[str, ...]) -> list[str]:
    command = [str(CARGO), "build", "--offline", "--frozen", "--no-default-features",
               "--manifest-path", str(CRATE_ROOT / "Cargo.toml"), "-j2"]
    for name in names:
        command.extend(("--bin", name))
    if features:
        command.extend(("--features", ",".join(features)))
    return command


def validate_registered_build_result(
    result: object,
    finish: object,
    *,
    registration_root: Path,
    output_root: Path,
    expected_outputs: list[str],
    manifest: dict,
    digest_file: Callable[[Path], dict],
    canonical_id: Callable[[object], str],
) -> str:
    """Bind staged binaries to the Library-committed successful build attempt."""
    if (type(result) is not dict or set(result) != BUILD_RESULT_KEYS
            or result.get("schema") != "KAMMI_LOCAL_EXECUTION_RESULT_V1"
            or result.get("status") != "OUTPUTS_REGISTERED"
            or type(result.get("attempt_id")) is not str
            or type(result.get("run_id")) is not str
            or type(result.get("stage_id")) is not str
            or type(result.get("authorization_id")) is not str
            or type(result.get("lease_id")) is not str
            or type(result.get("fencing_token")) not in (str, int)
            or type(result.get("pid_diagnostic_only")) is not int
            or type(result.get("exit_code")) is not int or result["exit_code"] != 0
            or type(result.get("model_launch_contact_event")) is not str
            or result.get("output_root") != str(output_root.resolve(strict=True))
            or not isinstance(result.get("outputs"), dict)
            or set(result["outputs"]) != set(expected_outputs)
            ):
        raise ValueError("BUILD_EXECUTION_RESULT_SCHEMA_OR_SCOPE")
    if result.get("library_acceptance") is not None and type(result["library_acceptance"]) is not str:
        raise ValueError("BUILD_EXECUTION_ACCEPTANCE_SCHEMA")

    receipt_root = registration_root.resolve(strict=True) / "worker-receipts"
    for stream in ("stdout", "stderr"):
        record = result[stream]
        expected_log = receipt_root / (stream + ".log")
        if (type(record) is not dict or set(record) != {"path", "sha256"}
                or record.get("path") != str(expected_log)
                or type(record.get("sha256")) is not str):
            raise ValueError("BUILD_EXECUTION_LOG_BINDING")
        _require_plain_file(expected_log)
        actual_log = digest_file(expected_log)
        if record["sha256"] != actual_log.get("sha256"):
            raise ValueError("BUILD_EXECUTION_LOG_IDENTITY")

    output_root = output_root.resolve(strict=True)
    actual_outputs, actual_directories = _plain_tree_inventory(output_root)
    expected_files = {name.casefold() for name in expected_outputs}
    expected_directories = {
        parent.casefold()
        for name in expected_outputs
        for parent in Path(name).parts[:-1]
    }
    if (len(actual_outputs) != len(expected_outputs) or actual_outputs != expected_files
            or actual_directories != expected_directories):
        raise ValueError("BUILD_OUTPUT_TREE_INVENTORY")
    for relative in expected_outputs:
        record = result["outputs"].get(relative)
        if (type(record) is not dict or set(record) != {"artifact_id", "event_id", "bytes"}
                or type(record.get("artifact_id")) is not str
                or re.fullmatch(r"sha256:[0-9a-f]{64}", record["artifact_id"]) is None
                or type(record.get("event_id")) is not str
                or type(record.get("bytes")) is not int or record["bytes"] < 0):
            raise ValueError("BUILD_OUTPUT_RECEIPT_SCHEMA")
        path = output_root.joinpath(*relative.split("/"))
        _require_plain_file(path)
        actual = digest_file(path)
        if (record["artifact_id"] != actual.get("sha256")
                or record["bytes"] != actual.get("bytes")):
            raise ValueError("BUILD_OUTPUT_RECEIPT_IDENTITY")

    manifest_output = result["outputs"].get("BINARY-MANIFEST.json")
    manifest_identity = digest_file(output_root / "BINARY-MANIFEST.json")
    if (manifest_output is None or manifest_output["artifact_id"] != manifest_identity.get("sha256")
            or manifest_output["bytes"] != manifest_identity.get("bytes")):
        raise ValueError("BUILD_MANIFEST_NOT_LIBRARY_BOUND")
    binaries = manifest.get("binaries")
    if type(binaries) is not list:
        raise ValueError("BUILD_BINARY_ROWS_MISSING")
    for row in binaries:
        relative = "bins/" + row["name"] + ".exe"
        registered = result["outputs"].get(relative)
        if (registered is None or registered["artifact_id"] != row["sha256"]
                or registered["bytes"] != row["bytes"]):
            raise ValueError("BUILD_BINARY_NOT_LIBRARY_BOUND")

    if (type(finish) is not dict or set(finish) != {"receipt_artifact_id", "event_id", "outcome"}
            or finish.get("outcome") != "COMPLETE"
            or finish.get("receipt_artifact_id") != canonical_id(result)
            or type(finish.get("event_id")) is not str):
        raise ValueError("BUILD_FINISH_RECEIPT_MISMATCH")
    return finish["receipt_artifact_id"]


def validate_registered_attempt(
    attempt: object,
    finish: dict,
    result: dict,
    *,
    expected_attempt_id: str,
    expected_run_id: str,
    expected_stage_id: str,
    expected_actor_id: str,
) -> None:
    """Require the Library's terminal attempt record to commit this exact result."""
    if (type(attempt) is not dict
            or attempt.get("attempt_id") != expected_attempt_id
            or attempt.get("run_id") != expected_run_id
            or attempt.get("stage_id") != expected_stage_id
            or attempt.get("actor_id") != expected_actor_id
            or attempt.get("state") != "COMPLETE"
            or attempt.get("authorization_id") != result.get("authorization_id")
            or attempt.get("evidence_artifact") != finish.get("receipt_artifact_id")
            or not isinstance(attempt.get("events"), list)
            or finish.get("event_id") not in attempt["events"]
            or result.get("attempt_id") != expected_attempt_id
            or result.get("run_id") != expected_run_id
            or result.get("stage_id") != expected_stage_id):
        raise ValueError("BUILD_ATTEMPT_NOT_LIBRARY_COMMITTED")


def validate_build_custody_receipt(
    custody: object,
    release: object,
    result: dict,
    finish: dict,
    *,
    expected_stage_id: str,
) -> None:
    if (type(release) is not dict or set(release) != {"event_id"}
            or type(release.get("event_id")) is not str
            or re.fullmatch(r"sha256:[0-9a-f]{64}", release["event_id"]) is None):
        raise ValueError("BUILD_LEASE_RELEASE_RECEIPT")
    expected = {
        "schema", "stage", "original_outputs_verified", "exact_inventory",
        "released_fence_invalid", "result", "finish", "release",
        "historical_access", "model_execution", "legacy_gateway_telemetry",
    }
    if (type(custody) is not dict or set(custody) != expected
            or custody.get("schema") != "RP02_SYNTHETIC_STAGE_CUSTODY_CHECK_V1"
            or custody.get("stage") != expected_stage_id
            or custody.get("original_outputs_verified") is not True
            or custody.get("exact_inventory") is not True
            or custody.get("released_fence_invalid") is not True
            or custody.get("result") != result or custody.get("finish") != finish
            or custody.get("release") != release
            or custody.get("historical_access") is not False
            or custody.get("model_execution") is not False
            or custody.get("legacy_gateway_telemetry") != (
                "Existing local executor uses a generic MODEL launch-contact marker; "
                "these CPU-only engineering commands execute no model.")):
        raise ValueError("BUILD_CUSTODY_CHECK_MISMATCH")


def validate_manifest(
    manifest: object,
    *,
    bins_directory: Path,
    dependency_closure: dict,
    root_source_closure: dict,
    digest_file: Callable[[Path], dict],
) -> dict[str, dict]:
    """Validate all identity and provenance fields; return records by role name."""
    if (type(manifest) is not dict
            or set(manifest) != {"schema", "binaries", "dependency_closure",
                                 "root_source_closure", "synthetic_only"}
            or manifest.get("schema") != "RP02_ROLE_SEPARATED_BINARIES_V1"
            or manifest.get("synthetic_only") is not True
            or manifest.get("dependency_closure") != dependency_closure
            or manifest.get("root_source_closure") != root_source_closure):
        raise ValueError("BINARY_MANIFEST_CLOSURE")

    expected: dict[str, tuple[tuple[str, ...], tuple[str, ...]]] = {}
    for _, names, features in ROLE_GROUPS:
        for name in names:
            expected[name] = (names, features)
    rows = manifest.get("binaries")
    if type(rows) is not list or len(rows) != len(expected):
        raise ValueError("BINARY_MANIFEST_COUNT")

    result: dict[str, dict] = {}
    seen_paths: set[str] = set()
    if not bins_directory.is_absolute():
        raise ValueError("BINARY_MANIFEST_DIRECTORY_ABSOLUTE")
    staged_dir = bins_directory.resolve(strict=True)
    if staged_dir != bins_directory.absolute() or bins_directory.is_symlink():
        raise ValueError("BINARY_MANIFEST_DIRECTORY_REPARSE")
    for row in rows:
        if type(row) is not dict or set(row) != ROW_KEYS:
            raise ValueError("BINARY_MANIFEST_ROW_SCHEMA")
        name = row.get("name")
        if type(name) is not str or name not in expected or name in result:
            raise ValueError("BINARY_MANIFEST_ROLE")
        names, features = expected[name]
        if (row.get("features") != list(features)
                or row.get("default_features") is not False
                or row.get("build_argv") != _build_argv(names, features)):
            raise ValueError("BINARY_MANIFEST_BUILD_PROVENANCE")

        staged_identity = {key: row[key] for key in ("path", "bytes", "sha256")}
        if (type(staged_identity["path"]) is not str
                or type(staged_identity["bytes"]) is not int or staged_identity["bytes"] <= 0
                or type(staged_identity["sha256"]) is not str
                or re.fullmatch(r"sha256:[0-9a-f]{64}", staged_identity["sha256"]) is None):
            raise ValueError("BINARY_MANIFEST_IDENTITY_SCHEMA")
        expected_path = staged_dir / (name + ".exe")
        staged_path = Path(staged_identity["path"])
        _require_plain_file(staged_path)
        actual = digest_file(staged_path)
        if actual != staged_identity or _key(Path(staged_identity["path"])) != _key(expected_path):
            raise ValueError("BINARY_MANIFEST_STAGED_IDENTITY")

        source_identity = row.get("source_target_identity")
        expected_source = TARGET_DIR / "debug" / (name + ".exe")
        if (type(source_identity) is not dict or set(source_identity) != IDENTITY_KEYS
                or source_identity.get("path") != str(expected_source)
                or type(source_identity.get("bytes")) is not int
                or source_identity.get("bytes") != staged_identity["bytes"]
                or type(source_identity.get("sha256")) is not str
                or source_identity.get("sha256") != staged_identity["sha256"]):
            raise ValueError("BINARY_MANIFEST_SOURCE_PROVENANCE")

        path_key = _key(Path(staged_identity["path"]))
        if path_key in seen_paths:
            raise ValueError("BINARY_MANIFEST_DUPLICATE_PATH")
        seen_paths.add(path_key)
        result[name] = row

    if set(result) != set(expected):
        raise ValueError("BINARY_MANIFEST_ROLE_SET")
    return result
