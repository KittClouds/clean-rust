"""Preflight and issue the fresh exact-grant synthetic Rust V3 build attempt."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import sys
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENGINEERING_V1 = GOV / "rp02_projection_engineering_v1"
ENGINEERING_V3 = GOV / "rp02_projection_engineering_v3"
ENGINEERING_V4 = GOV / "rp02_projection_engineering_v4"
REGISTRATION = INBOX / "rust-v3-build-v4"
OPERATION = INBOX / "RUST-V3-BUILD-OPERATION-v3.json"
RESOLVE = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")
RESOLVE_REG = INBOX / "rust-v3-resolve-v3"
RESOLVE_OPERATION = INBOX / "RUST-V3-RESOLVE-OPERATION-v4.json"
RESOLVE_RESULT_SHA256 = "94fb3279646630d3488c07a4d54b0287af0497547ae9cbabff94d516cf0ad351"
RESOLVE_CUSTODY_SHA256 = "eef0f44cb02aeb9e5486a4fc37fdbd51d39e3ce0d55472b290163eaa4f1761ce"
EXPECTED_OPERATION_SHA256 = "54da04f3e98c0f7791f2ba9bfd9c50663b15f044def3fcdeb930ec085b6d3d88"

sys.path.insert(0, str(ENGINEERING_V1))
import register_stage as registrar  # noqa: E402

guard_spec = importlib.util.spec_from_file_location(
    "rp02_local_dispatch_guard_v5", ENGINEERING_V4 / "rp02_local_dispatch_guard_v5.py")
if guard_spec is None or guard_spec.loader is None:
    raise RuntimeError("V4_GUARD_MODULE")
dispatch = importlib.util.module_from_spec(guard_spec)
guard_spec.loader.exec_module(dispatch)
registrar.dispatch_guard = dispatch
registrar.SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v6.json"
registrar.SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v6.zip"
registrar.SOURCE_ROOTS = (
    REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3",
    ENGINEERING_V1,
    GOV / "rp02_projection_audit_control_v1",
    GOV / "rp02_projection_boundary_v2",
    GOV / "rp02_projection_completion_v1",
    GOV / "rp02_projection_engineering_v2",
    ENGINEERING_V3,
    ENGINEERING_V4,
)
registrar.BUILD_DEPENDENCY = RESOLVE / "DEPENDENCY-CLOSURE.json"


def require(ok: bool, code: str) -> None:
    registrar.m.require(ok, code)


def identity(path: Path) -> dict:
    return registrar.file_id(path)


def verify_resolve_predecessor(operation: dict, sources: list[dict]) -> None:
    require(identity(RESOLVE_OPERATION)["sha256"] == operation["operation_limits"][
        "resolve_predecessor"]["operation"]["sha256"], "RESOLVE_OPERATION_IDENTITY")
    result_path = RESOLVE_REG / "worker-receipts/RESULT.json"
    finish_path = RESOLVE_REG / "worker-receipts/FINISH.json"
    release_path = RESOLVE_REG / "worker-receipts/RELEASE.json"
    custody_path = RESOLVE_REG / "CHIEF-CUSTODY-CHECK.json"
    result = registrar.m.strict_json(result_path.read_bytes())
    finish = registrar.m.strict_json(finish_path.read_bytes())
    release = registrar.m.strict_json(release_path.read_bytes())
    custody = registrar.m.strict_json(custody_path.read_bytes())
    require(identity(result_path)["sha256"] == "sha256:" + RESOLVE_RESULT_SHA256
            and result.get("attempt_id") == "rp02.synthetic.rust-v3-resolve.v3"
            and result.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_RESOLVE_V1"
            and result.get("status") == "OUTPUTS_REGISTERED"
            and result.get("exit_code") == 0,
            "RESOLVE_ATTEMPT_NOT_SUCCESSFUL")
    require(finish.get("outcome") == "COMPLETE"
            and finish == custody.get("finish")
            and release == custody.get("release"),
            "RESOLVE_CUSTODY_CHAIN_MISMATCH")
    require(identity(custody_path)["sha256"] == "sha256:" + RESOLVE_CUSTODY_SHA256
            and custody.get("original_outputs_verified") is True
            and custody.get("exact_inventory") is True
            and custody.get("released_fence_invalid") is True
            and custody.get("historical_access") is False
            and custody.get("model_execution") is False,
            "RESOLVE_CUSTODY_CHECK_FAILED")
    receipt = registrar.m.strict_json((RESOLVE / "RUN-RECEIPT.json").read_bytes())
    require(receipt.get("mode") == "resolve" and receipt.get("code") == "COMPLETE"
            and receipt.get("synthetic_only") is True
            and receipt.get("historical_access") is False,
            "RESOLVE_STAGE_RECEIPT_FAILED")

    expected = set(dispatch._BASE.expected_outputs("resolve"))
    actual = {str(path.relative_to(RESOLVE)).replace("\\", "/")
              for path in RESOLVE.rglob("*") if path.is_file()}
    require(actual == expected, "RESOLVE_OUTPUT_INVENTORY_MISMATCH")
    inventory = registrar.m.strict_json((RESOLVE / "FILE-INVENTORY.json").read_bytes())
    require(inventory.get("schema") == "RP02_RUST_V2_INVENTORY_V1"
            and inventory.get("inventory_excludes_self") is True,
            "RESOLVE_FILE_INVENTORY_SCHEMA")
    expected_records = {row["path"].casefold(): row for row in inventory.get("files", [])}
    for path in RESOLVE.rglob("*"):
        if path.is_file() and path.name != "FILE-INVENTORY.json":
            actual_id = identity(path)
            require(expected_records.get(actual_id["path"].casefold()) == actual_id,
                    "RESOLVE_OUTPUT_HASH_MISMATCH")
    listed_sources = {row["path"].casefold(): row for row in sources}
    for path in (*RESOLVE.rglob("*"), *RESOLVE_REG.rglob("*")):
        if path.is_file():
            actual_id = identity(path)
            require(listed_sources.get(actual_id["path"].casefold()) == actual_id,
                    "RESOLVE_PREDECESSOR_NOT_SOURCE_BOUND")

    dependency_path = RESOLVE / "DEPENDENCY-CLOSURE.json"
    dependency_id = identity(dependency_path)
    dependency = registrar.m.strict_json(dependency_path.read_bytes())
    dependency_keys = {
        "schema", "synthetic_only", "historical_access", "crate", "cargo_home", "target_dir",
        "packages", "roots", "root_implementation_binding", "root_resolver_files", "files",
        "config_slots", "config_probe_policy", "resolver_cwd", "lock", "python",
        "resource_limits", "environment_keys",
    }
    require(dependency_id["sha256"] == operation["operation_limits"]["dependency_closure"]
            and set(dependency) == dependency_keys
            and dependency.get("schema") == "RP02_SYNTHETIC_DEPENDENCY_CLOSURE_V1"
            and dependency.get("synthetic_only") is True
            and dependency.get("historical_access") is False
            and dependency.get("root_implementation_binding") == "SEPARATE_COMPLETE_BUILD_STAGE_SOURCE_FILES"
            and dependency.get("target_dir") == r"G:\codex-runs\rp02-projection-20261021-v1-target",
            "RESOLVE_DEPENDENCY_IDENTITY")
    lock_source = identity(Path(dependency["crate"]) / "Cargo.lock")
    lock_copy = identity(RESOLVE / "Cargo.lock")
    require(dependency.get("lock") == lock_source
            and lock_source["bytes"] == lock_copy["bytes"]
            and lock_source["sha256"] == lock_copy["sha256"], "RESOLVE_LOCK_IDENTITY")
    require(Path(dependency["crate"]).resolve(strict=True)
            == (REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3")
            .resolve(strict=True), "RESOLVE_CRATE_BINDING")


def verify_previous_build_attempts(operation: dict) -> None:
    attempts = operation.get("operation_limits", {}).get("prior_build_attempts")
    require(type(attempts) is dict and set(attempts) == {
        "preflight_failures", "partial_registration_failure"}, "PRIOR_BUILD_ATTEMPT_SCHEMA")
    failures = attempts["preflight_failures"]
    require(type(failures) is list and len(failures) == 5, "PRIOR_PREFLIGHT_COUNT")
    for version, row in enumerate(failures, start=1):
        op_name = "RUST-V3-BUILD-OPERATION-v1.json" if version == 1 else "RUST-V3-BUILD-OPERATION-v2.json"
        closure_name = "RUST-V3-SOURCE-CLOSURE-v4.json" if version == 1 else "RUST-V3-SOURCE-CLOSURE-v5.json"
        snapshot_name = "RUST-V3-SOURCE-SNAPSHOT-v4.zip" if version == 1 else "RUST-V3-SOURCE-SNAPSHOT-v5.zip"
        receipt_path = INBOX / f"BUILD-PREFLIGHT-FAILURE-v{version}.json"
        require(row == {"receipt": identity(receipt_path), "operation": identity(INBOX / op_name),
                        "source_closure": identity(INBOX / closure_name),
                        "snapshot": identity(INBOX / snapshot_name)}, "PRIOR_PREFLIGHT_IDENTITY")
        failure = registrar.m.strict_json(receipt_path.read_bytes())
        require(failure.get("schema") == "RP02_SYNTHETIC_BUILD_PREFLIGHT_FAILURE_V1"
                and failure.get("status") == "STOPPED_BEFORE_LIBRARY_WRITE"
                and failure.get("grant_issued") is False and failure.get("lease_acquired") is False
                and failure.get("execution_started") is False, "PRIOR_PREFLIGHT_NOT_CLOSED")
    partial = attempts["partial_registration_failure"]
    receipt_path = INBOX / "BUILD-REGISTRATION-FAILURE-v1.json"
    old_reg = INBOX / "rust-v3-build-v3"
    scope_path, spec_path = old_reg / "CHIEF-EXACT-SCOPE.json", old_reg / "EXECUTION-SPEC.json"
    expected_partial = {
        "receipt": identity(receipt_path),
        "operation": identity(INBOX / "RUST-V3-BUILD-OPERATION-v2.json"),
        "scope": identity(scope_path), "execution_spec": identity(spec_path),
        "quarantined_stage_id": "RP02_SYNTHETIC_RUST_V3_BUILD_V1",
        "quarantined_attempt_id": "rp02.synthetic.rust-v3-build.v3",
        "quarantined_request_prefix": "chief-rp02-rust-v3-build-20261021-v3",
    }
    require(partial == expected_partial, "PARTIAL_REGISTRATION_IDENTITY")
    receipt = registrar.m.strict_json(receipt_path.read_bytes())
    require(receipt.get("status") == "PARTIAL_GRANTS_ISSUED_REGISTRATION_STOPPED"
            and receipt.get("not_completed", {}).get("spec_seal_created") is False
            and receipt.get("not_completed", {}).get("stage_authorization_event_created") is False
            and receipt.get("not_completed", {}).get("lease_acquired") is False
            and receipt.get("not_completed", {}).get("execution_started") is False,
            "PARTIAL_REGISTRATION_NOT_CLOSED")
    require({path.name for path in old_reg.iterdir()} == {
        "CHIEF-EXACT-SCOPE.json", "EXECUTION-SPEC.json"}, "PARTIAL_REGISTRATION_ROOT_CHANGED")
    old_operation = registrar.m.strict_json(
        (INBOX / "RUST-V3-BUILD-OPERATION-v2.json").read_bytes())
    old_output_root = Path(old_operation["output_root"])
    require(not (old_reg / "WORKER-REQUEST.json").exists()
            and not (old_reg / "worker-receipts").exists()
            and not old_output_root.exists(),
            "QUARANTINED_BUILD_ATTEMPT_HAS_EXECUTION_ARTIFACTS")


def preflight() -> tuple[dict, list[dict]]:
    operation_raw = OPERATION.read_bytes()
    require(hashlib.sha256(operation_raw).hexdigest() == EXPECTED_OPERATION_SHA256,
            "OPERATION_IDENTITY_CHANGED")
    operation = registrar.m.strict_json(operation_raw)
    require(operation.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_BUILD_V2"
            and operation.get("attempt_id") == dispatch.STAGES["build"]["attempt_id"]
            and operation.get("output_root") == str(dispatch.STAGES["build"]["output_root"])
            and operation.get("synthetic_only") is True
            and operation.get("historical_access") is False
            and operation.get("model_execution") is False,
            "EXACT_BUILD_SCOPE_MISMATCH")
    require(operation.get("operation_limits", {}).get("network") is False
            and operation["operation_limits"].get("role_launches") is False
            and operation["operation_limits"].get("role_process_execution") is False,
            "BUILD_SCOPE_LIMIT_MISMATCH")
    verify_previous_build_attempts(operation)
    sources = [identity(Path(path)) for path in operation["source_files"]]
    require(len({row["path"].casefold() for row in sources}) == len(sources),
            "SOURCE_IDENTITY_DUPLICATE")
    registrar.validate_source_closure(operation, sources)
    registrar.validate_boundary_inputs(operation, sources)
    registrar.validate_python_runtime_binding(operation, sources)
    require(operation["operation_limits"].get("prior_build_attempts") is not None,
            "PRIOR_BUILD_ATTEMPTS_UNBOUND")
    verify_resolve_predecessor(operation, sources)
    mapping = operation["operation_limits"].get("target_drive_mapping")
    require(mapping == {
        "schema": "RP02_TARGET_DRIVE_ALIAS_V1", "logical_root": "G:\\",
        "physical_root": "D:\\", "target_logical": r"G:\codex-runs\rp02-projection-20261021-v1-target",
        "target_physical": r"D:\codex-runs\rp02-projection-20261021-v1-target", "mechanism": "SUBST",
    } and Path("G:\\").resolve(strict=True) == Path("D:\\").resolve(strict=True)
            and Path(mapping["target_logical"]).resolve(strict=False)
            == Path(mapping["target_physical"]).resolve(strict=False),
            "TARGET_DRIVE_ALIAS_MISMATCH")

    status = registrar.m.settled_status(registrar.m.KammiClient(
        "http://127.0.0.1:8765", (registrar.m.old.OP / "admin.secret").read_text().strip()))
    require(status["flight_gate"] == "OPEN"
            and status["acceptance_identity"] == registrar.m.ACCEPTANCE
            and status["journal_head"] == status["projection_head"]
            and status["active_lease_resources"] == [], "LIVE_ACCEPTANCE_NOT_SETTLED")
    if REGISTRATION.exists() or REGISTRATION.is_symlink():
        raise RuntimeError("CREATE_ONLY_REGISTRATION_EXISTS")
    return operation, sources


def main() -> None:
    if sys.argv[1:] not in (["--check-only"], ["--authorize"]):
        raise RuntimeError("EXPLICIT_MODE_REQUIRED")
    operation, _sources = preflight()
    if sys.argv[1] == "--check-only":
        print(json.dumps({"status": "BUILD_V3_PREFLIGHT_PASS",
            "attempt_id": operation["attempt_id"], "stage_id": operation["stage_id"],
            "operation_sha256": "sha256:" + hashlib.sha256(OPERATION.read_bytes()).hexdigest(),
            "dependency_closure": operation["operation_limits"]["dependency_closure"],
            "historical_access": False, "model_execution": False}, sort_keys=True))
        return

    # Large JSON controls use the Library's exact-byte local import path rather than
    # register_file's 1 MiB inline request body.
    original_register_file = registrar.m.KammiClient.register_file
    def bounded_register_file(self, path, kind, actor, request_id):
        path = Path(path)
        source = identity(path)
        if source["bytes"] <= 1_000_000:
            return original_register_file(self, path, kind, actor, request_id)
        imported = self.import_local_file(path, expected_sha256=source["sha256"],
            expected_bytes=source["bytes"], kind=kind, actor=actor, request_id=request_id)
        require(imported.get("artifact_id") == source["sha256"]
                and imported.get("byte_count") == source["bytes"], "LARGE_ARTIFACT_IMPORT_IDENTITY")
        return imported
    registrar.m.KammiClient.register_file = bounded_register_file

    # This is the first successful build stage. Earlier attempts are bound failures.
    original_predecessor = registrar.validate_build_predecessor
    def first_build_predecessor(op, source_records):
        if op.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_BUILD_V2":
            require(op.get("attempt_id") == "rp02.synthetic.rust-v3-build.v4",
                    "FIRST_BUILD_STAGE_IDENTITY")
            verify_previous_build_attempts(op)
            return None
        return original_predecessor(op, source_records)
    registrar.validate_build_predecessor = first_build_predecessor
    sys.argv = [str(ENGINEERING_V1 / "register_stage.py"), "--operation", str(OPERATION)]
    registrar.main()
    print(json.dumps({"status": "BUILD_V3_EXACT_GRANT_REGISTERED",
        "attempt_id": operation["attempt_id"], "stage_id": operation["stage_id"],
        "operation_sha256": "sha256:" + hashlib.sha256(operation_raw).hexdigest(),
        "dependency_closure": operation["operation_limits"]["dependency_closure"],
        "historical_access": False, "model_execution": False}, sort_keys=True))


if __name__ == "__main__":
    main()
