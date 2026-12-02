"""Preflight and issue one exact-grant synthetic Rust V3 build attempt."""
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
REGISTRATION = INBOX / "rust-v3-build-v3"
OPERATION = INBOX / "RUST-V3-BUILD-OPERATION-v2.json"
RESOLVE = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")
RESOLVE_REG = INBOX / "rust-v3-resolve-v3"
RESOLVE_OPERATION = INBOX / "RUST-V3-RESOLVE-OPERATION-v4.json"
RESOLVE_RESULT_SHA256 = "94fb3279646630d3488c07a4d54b0287af0497547ae9cbabff94d516cf0ad351"
RESOLVE_CUSTODY_SHA256 = "eef0f44cb02aeb9e5486a4fc37fdbd51d39e3ce0d55472b290163eaa4f1761ce"
EXPECTED_OPERATION_SHA256 = "c4e04a368dac52dbea4cd431d3c67d09e100a59e30bc272c539ceedd58047554"

sys.path.insert(0, str(ENGINEERING_V1))
import register_stage as registrar  # noqa: E402

guard_spec = importlib.util.spec_from_file_location(
    "rp02_local_dispatch_guard_v4", ENGINEERING_V4 / "rp02_local_dispatch_guard_v4.py")
if guard_spec is None or guard_spec.loader is None:
    raise RuntimeError("V4_GUARD_MODULE")
dispatch = importlib.util.module_from_spec(guard_spec)
guard_spec.loader.exec_module(dispatch)
registrar.dispatch_guard = dispatch
registrar.SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v5.json"
registrar.SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v5.zip"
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


def preflight() -> tuple[dict, list[dict]]:
    operation_raw = OPERATION.read_bytes()
    require(hashlib.sha256(operation_raw).hexdigest() == EXPECTED_OPERATION_SHA256,
            "OPERATION_IDENTITY_CHANGED")
    operation = registrar.m.strict_json(operation_raw)
    require(operation.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_BUILD_V1"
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
    previous = operation["operation_limits"].get("preflight_predecessor")
    failure_path = INBOX / "BUILD-PREFLIGHT-FAILURE-v1.json"
    require(type(previous) is dict
            and previous.get("attempt_id") == "rp02.synthetic.rust-v3-build.v2"
            and previous.get("status") == "STOPPED_BEFORE_LIBRARY_WRITE"
            and previous.get("failure_receipt") == identity(failure_path)
            and previous.get("operation") == identity(INBOX / "RUST-V3-BUILD-OPERATION-v1.json")
            and previous.get("source_closure") == identity(INBOX / "RUST-V3-SOURCE-CLOSURE-v4.json")
            and previous.get("snapshot") == identity(INBOX / "RUST-V3-SOURCE-SNAPSHOT-v4.zip"),
            "PRIOR_PREFLIGHT_REFUSAL_NOT_BOUND")
    prior_failure = registrar.m.strict_json(failure_path.read_bytes())
    require(prior_failure.get("status") == "STOPPED_BEFORE_LIBRARY_WRITE"
            and prior_failure.get("grant_issued") is False
            and prior_failure.get("lease_acquired") is False
            and prior_failure.get("execution_started") is False,
            "PRIOR_PREFLIGHT_REFUSAL_INVALID")
    sources = [identity(Path(path)) for path in operation["source_files"]]
    require(len({row["path"].casefold() for row in sources}) == len(sources),
            "SOURCE_IDENTITY_DUPLICATE")
    registrar.validate_source_closure(operation, sources)
    registrar.validate_boundary_inputs(operation, sources)
    registrar.validate_python_runtime_binding(operation, sources)
    require(registrar.validate_build_predecessor(operation, sources) is None,
            "UNEXPECTED_PREVIOUS_BUILD")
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
        print(json.dumps({"status": "BUILD_V2_PREFLIGHT_PASS",
            "attempt_id": operation["attempt_id"], "stage_id": operation["stage_id"],
            "operation_sha256": "sha256:" + hashlib.sha256(OPERATION.read_bytes()).hexdigest(),
            "dependency_closure": operation["operation_limits"]["dependency_closure"],
            "historical_access": False, "model_execution": False}, sort_keys=True))
        return

    # The existing reviewed registrar issues only the four required stage actions.
    sys.argv = [str(ENGINEERING_V1 / "register_stage.py"), "--operation", str(OPERATION)]
    registrar.main()
    print(json.dumps({"status": "BUILD_V2_EXACT_GRANT_REGISTERED",
        "attempt_id": operation["attempt_id"], "stage_id": operation["stage_id"],
        "operation_sha256": "sha256:" + hashlib.sha256(operation_raw).hexdigest(),
        "dependency_closure": operation["operation_limits"]["dependency_closure"],
        "historical_access": False, "model_execution": False}, sort_keys=True))


if __name__ == "__main__":
    main()
