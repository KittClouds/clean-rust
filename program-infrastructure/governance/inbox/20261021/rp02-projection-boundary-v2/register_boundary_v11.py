"""Independent preflight and exact-grant issuance for RP02 synthetic stages."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import re
import sys
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENGINEERING = GOV / "rp02_projection_engineering_v1"
HERE = GOV / "rp02_projection_test_stage_v1"
DISPATCH_PATH = HERE / "dispatch_guard_v20.py"
ALIAS_PATH = HERE / "manifest_alias_compat_v3.py"
PREPARER = INBOX / "prepare_boundary_v11.py"
TEST_OPERATION = INBOX / "RUST-V3-TEST-OPERATION-v9.json"
TEST_OUTPUT = Path(r"C:\rp02-v3-test-evidence-20261021-v9")
TEST_REGISTRATION = INBOX / "rust-v3-test-v9"
BUILD_OUTPUT = Path(r"C:\rp02-v3-build-evidence-20261021-v4")
RESOLVE_OUTPUT = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")
BASE_DISPATCH = GOV / "rp02_projection_engineering_v3/rp02_local_dispatch_guard_v3.py"
STAGE_REGISTRAR = GOV / "rp02_projection_engineering_v1/register_stage.py"
BINARY_CONTRACT = GOV / "rp02_projection_boundary_v2/binary_manifest_contract_v1.py"
RUNTIME_BINDING = GOV / "rp02_projection_boundary_v2/python_runtime_binding_v4.py"
BINARY_BUILD_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v6.json"
CURRENT_SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v7.json"
CURRENT_SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v7.zip"
SOURCE_CLOSURE_PROVENANCE = INBOX / "RUST-V3-SOURCE-CLOSURE-REFRESH-v1.json"
SOURCE_CLOSURE_REFRESHER = INBOX / "refresh_root_source_closure_v7.py"
PRIOR_ATTEMPT_PATHS = (
    INBOX / "FIXTURES-OPERATION-v1.json",
    INBOX / "FIXTURES-OPERATION-PIN-v1.json",
    INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v1.json",
    INBOX / "FIXTURES-OPERATION-v2.json",
    INBOX / "FIXTURES-OPERATION-PIN-v2.json",
    INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v2.json",
    INBOX / "FIXTURES-OPERATION-v3.json",
    INBOX / "FIXTURES-OPERATION-PIN-v3.json",
    INBOX / "FIXTURES-AUTHORIZATION-INTERRUPTION-v3.json",
    INBOX / "rust-v3-fixture-v3/CHIEF-EXACT-SCOPE.json",
    INBOX / "rust-v3-fixture-v3/EXECUTION-SPEC.json",
    INBOX / "FIXTURES-OPERATION-v4.json",
    INBOX / "FIXTURES-OPERATION-PIN-v4.json",
    INBOX / "FIXTURES-REGISTRATION-INTERRUPTION-v4.json",
    INBOX / "rust-v3-fixture-v4/CHIEF-EXACT-SCOPE.json",
    INBOX / "rust-v3-fixture-v4/EXECUTION-SPEC.json",
    INBOX / "FIXTURES-OPERATION-v5.json",
    INBOX / "FIXTURES-OPERATION-PIN-v5.json",
    INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v5.json",
    INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v5-SUPPLEMENT-v1.json",
    INBOX / "FIXTURES-OPERATION-v6.json",
    INBOX / "FIXTURES-OPERATION-PIN-v6.json",
    INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v6.json",
    INBOX / "FIXTURES-OPERATION-v7.json",
    INBOX / "FIXTURES-OPERATION-PIN-v7.json",
    INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v7.json",
    INBOX / "FIXTURES-OPERATION-v8.json",
    INBOX / "FIXTURES-OPERATION-PIN-v8.json",
    INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v8.json",
    INBOX / "FIXTURES-OPERATION-v9.json",
    INBOX / "FIXTURES-OPERATION-PIN-v9.json",
    INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v9.json",
    INBOX / "FIXTURES-EXECUTION-DIAGNOSTIC-v9.json",
    INBOX / "FIXTURES-EXECUTION-DIAGNOSTIC-v9-SUPPLEMENT-v1.json",
    INBOX / "FIXTURES-OPERATION-v10.json", INBOX / "FIXTURES-OPERATION-PIN-v10.json",
    INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v10.json",
    HERE / "dispatch_guard_v19.py", HERE / "boundary_stage_v10.py",
    INBOX / "prepare_boundary_v10.py", INBOX / "register_boundary_v10.py",
)
V3_REGISTRATION = INBOX / "rust-v3-fixture-v3"
V4_REGISTRATION = INBOX / "rust-v3-fixture-v4"
V5_REGISTRATION = INBOX / "rust-v3-fixture-v5"
V6_REGISTRATION = INBOX / "rust-v3-fixture-v6"
V7_REGISTRATION = INBOX / "rust-v3-fixture-v7"
V8_REGISTRATION = INBOX / "rust-v3-fixture-v8"
V9_FIXTURE_REGISTRATION = INBOX / "rust-v3-fixture-v9"
V10_REGISTRATION = INBOX / "rust-v3-fixture-v10"
V4_REGISTRATION_FILES = (V4_REGISTRATION / "CHIEF-EXACT-SCOPE.json",
                         V4_REGISTRATION / "EXECUTION-SPEC.json")
FIXTURE_ROOT = Path(r"C:\rp02-v3-fixtures-20261021-v11")
FIXTURE_OUTPUT = Path(r"C:\rp02-v3-fixture-evidence-20261021-v11")
BOUNDARY_ROOT = Path(r"C:\rp02-synthetic-20261021-v11")
SETUP_OUTPUT = Path(r"C:\rp02-v3-boundary-setup-evidence-20261021-v11")
PREVIOUS_RUNTIME_PLAN = GOV / "inbox/20261020/rp02-projection-engineering-v1/RUNTIME-PLAN-v1.json"
INTERMEDIATE_RUNTIME_PLAN = INBOX / "RUNTIME-PLAN-v2.json"
RUNTIME_PLAN = INBOX / "RUNTIME-PLAN-v3.json"
RUNTIME_PLAN_PROVENANCE = INBOX / "RUNTIME-PLAN-REFRESH-PROVENANCE-v1.json"
RUNTIME_MANIFEST = INBOX / "PYTHON-RUNTIME-CLOSURE-v4.json"
PHASE = "startup"

sys.path.insert(0, str(ENGINEERING))
import register_stage as registrar  # noqa: E402
registrar.PYTHON_RUNTIME_MANIFEST = RUNTIME_MANIFEST
registrar.RUNTIME_PLAN = RUNTIME_PLAN


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path.resolve(strict=True))
    if spec is None or spec.loader is None:
        raise RuntimeError("EXACT_MODULE_UNAVAILABLE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


dispatch = load_module("rp02_boundary_dispatch_v20_register", DISPATCH_PATH)
alias = load_module("rp02_target_alias_compat_v3_register", ALIAS_PATH)
registrar.dispatch_guard = dispatch
registrar.SOURCE_CLOSURE = dispatch.SOURCE_CLOSURE
registrar.SOURCE_SNAPSHOT = dispatch.SOURCE_SNAPSHOT
registrar.SOURCE_ROOTS = dispatch.SOURCE_ROOTS
registrar.BUILD_DEPENDENCY = RESOLVE_OUTPUT / "DEPENDENCY-CLOSURE.json"
registrar.BOUNDARY_BUILD = BUILD_OUTPUT
registrar.BOUNDARY_FIXTURE_EVIDENCE = FIXTURE_OUTPUT
registrar.BOUNDARY_FIXTURES = FIXTURE_ROOT
registrar.BOUNDARY_SETUP = SETUP_OUTPUT
registrar.BOUNDARY_INBOX = INBOX

_ORIGINAL_VALIDATE_MANIFEST = registrar.binary_contract.validate_manifest
_ORIGINAL_VALIDATE_BOUNDARY = registrar.validate_boundary_inputs
_ORIGINAL_VALIDATE_BUILD_PREDECESSOR = registrar.validate_build_predecessor


def require(ok: bool, code: str) -> None:
    registrar.m.require(ok, code)


def install_large_artifact_import() -> None:
    original = registrar.m.KammiClient.register_file

    def bounded_register_file(self, path, kind, actor, request_id):
        path = Path(path)
        identity = registrar.file_id(path)
        if identity["bytes"] <= 1_000_000:
            return original(self, path, kind, actor, request_id)
        result = self.import_local_file(path, expected_sha256=identity["sha256"],
                                       expected_bytes=identity["bytes"], kind=kind,
                                       actor=actor, request_id=request_id)
        require(result.get("artifact_id") == identity["sha256"]
                and result.get("byte_count") == identity["bytes"],
                "LARGE_ARTIFACT_IMPORT_IDENTITY")
        return result

    registrar.m.KammiClient.register_file = bounded_register_file


def install_alias_validator(mapping: dict):
    def validate(manifest, *, bins_directory, dependency_closure,
                 root_source_closure, digest_file):
        records, _audit = alias.validate_manifest(
            registrar.binary_contract, manifest,
            target_mapping=mapping, bins_directory=bins_directory,
            dependency_closure=dependency_closure,
            root_source_closure=root_source_closure,
            digest_file=digest_file,
            validator=_ORIGINAL_VALIDATE_MANIFEST,
        )
        return records
    registrar.binary_contract.validate_manifest = validate
    return validate


def complete_tree(root: Path) -> set[str]:
    return registrar._complete_tree(root)


def verify_binary_and_fixture_inputs(operation: dict, sources: list[dict]) -> None:
    mode = next(name for name, binding in dispatch.STAGES.items()
                if binding["stage_id"] == operation["stage_id"])
    if mode == "fixtures":
        require(not FIXTURE_ROOT.exists() and not FIXTURE_ROOT.is_symlink(),
                "FIXTURE_CREATE_ONLY_SLOT")
        return
    source_map = {row["path"].casefold(): row for row in sources}
    limits = operation["operation_limits"]
    binary_path = BUILD_OUTPUT / "BINARY-MANIFEST.json"
    fixture_path = FIXTURE_OUTPUT / "FIXTURE-MANIFEST.json"
    dependency_path = registrar.BUILD_DEPENDENCY
    binary_id, fixture_id, dependency_id = map(registrar.file_id,
                                                (binary_path, fixture_path, dependency_path))
    for row in (binary_id, fixture_id, dependency_id):
        require(source_map.get(row["path"].casefold()) == row, "BOUNDARY_INPUT_NOT_SOURCE_BOUND")
    require(limits.get("binary_manifest") == binary_id["sha256"]
            and limits.get("fixture_manifest") == fixture_id["sha256"]
            and limits.get("dependency_closure") == dependency_id["sha256"],
            "BOUNDARY_INPUT_IDENTITY_MISMATCH")
    plan = registrar.m.strict_json(RUNTIME_PLAN.read_bytes())
    plan_provenance = registrar.m.strict_json(RUNTIME_PLAN_PROVENANCE.read_bytes())
    require(plan.get("schema") == "RP02_CHIEF_PROSPECTIVE_RUNTIME_PLAN_V1"
            and plan_provenance.get("schema") == "RP02_RUNTIME_PLAN_REFRESH_PROVENANCE_V1"
            and plan_provenance.get("prior_plan") == registrar.file_id(PREVIOUS_RUNTIME_PLAN)
            and plan_provenance.get("intermediate_plan") == registrar.file_id(INTERMEDIATE_RUNTIME_PLAN)
            and plan_provenance.get("current_plan") == registrar.file_id(RUNTIME_PLAN)
            and limits.get("runtime_plan") == registrar.file_id(RUNTIME_PLAN)["sha256"]
            and limits.get("runtime_image_count") == len(plan.get("images", [])),
            "RUNTIME_PLAN_BINDING")
    for row in plan["images"]:
        actual = registrar.file_id(Path(row["path"]))
        require(set(row) == {"path", "bytes", "sha256"}
                and row["path"].casefold() == actual["path"].casefold()
                and row["bytes"] == actual["bytes"] and row["sha256"] == actual["sha256"]
                and source_map.get(actual["path"].casefold()) == actual,
                "RUNTIME_IMAGE_NOT_SOURCE_BOUND")
    dependency = registrar.m.strict_json(dependency_path.read_bytes())
    require(dependency.get("schema") == "RP02_SYNTHETIC_DEPENDENCY_CLOSURE_V1"
            and dependency.get("synthetic_only") is True
            and dependency.get("historical_access") is False
            and dependency.get("crate") == str(registrar.SOURCE_ROOTS[0]),
            "DEPENDENCY_CLOSURE_SCOPE")
    manifest = registrar.m.strict_json(binary_path.read_bytes())
    records = registrar.binary_contract.validate_manifest(
        manifest, bins_directory=BUILD_OUTPUT / "bins", dependency_closure=dependency_id,
        root_source_closure=registrar.file_id(BINARY_BUILD_CLOSURE), digest_file=registrar.file_id)
    require(set(records) == {"collector", "verifier", "boundary", "consumer-probe", "signer", "synthetic-fixtures"},
            "BINARY_ROLE_MEMBERSHIP")
    for record in records.values():
        actual = {key: record[key] for key in ("path", "bytes", "sha256")}
        require(source_map.get(actual["path"].casefold()) == actual, "BINARY_NOT_SOURCE_BOUND")
    require({row["path"].casefold() for row in records.values()} == complete_tree(BUILD_OUTPUT / "bins"),
            "BINARY_DIRECTORY_MEMBERSHIP")

    fixture = registrar.m.strict_json(fixture_path.read_bytes())
    require(set(fixture) == {"schema", "root", "files"}
            and fixture.get("schema") == "RP02_SYNTHETIC_FIXTURE_INVENTORY_V1"
            and fixture.get("root") == str(FIXTURE_ROOT)
            and isinstance(fixture.get("files"), list), "FIXTURE_MANIFEST_SCHEMA")
    fixture_paths = set()
    for row in fixture["files"]:
        require(isinstance(row, dict) and set(row) == {"path", "bytes", "sha256"},
                "FIXTURE_ROW_SCHEMA")
        actual = registrar.file_id(Path(row["path"]))
        require(actual == row and source_map.get(actual["path"].casefold()) == actual,
                "FIXTURE_NOT_SOURCE_BOUND")
        fixture_paths.add(actual["path"].casefold())
    require(len(fixture_paths) == len(fixture["files"])
            and fixture_paths == complete_tree(FIXTURE_ROOT), "FIXTURE_DIRECTORY_MEMBERSHIP")

    if mode == "setup":
        require(not BOUNDARY_ROOT.exists() and not BOUNDARY_ROOT.is_symlink(),
                "BOUNDARY_ROOT_CREATE_ONLY_SLOT")
        return
    verify_exercise_inputs(operation, source_map, limits)


def validate_build_predecessor(operation: dict, sources: list[dict]):
    expected = registrar.file_id(BINARY_BUILD_CLOSURE)
    source_map = {row["path"].casefold(): row for row in sources}
    limits = operation.get("operation_limits", {})
    require(limits.get("binary_build_source_closure") == expected["sha256"]
            and source_map.get(expected["path"].casefold()) == expected,
            "BINARY_BUILD_SOURCE_CLOSURE_BINDING")
    current = registrar.SOURCE_CLOSURE
    registrar.SOURCE_CLOSURE = BINARY_BUILD_CLOSURE
    try:
        return _ORIGINAL_VALIDATE_BUILD_PREDECESSOR(operation, sources)
    finally:
        registrar.SOURCE_CLOSURE = current


registrar.validate_build_predecessor = validate_build_predecessor


def verify_exercise_inputs(operation: dict, source_map: dict, limits: dict) -> None:
    setup_path = SETUP_OUTPUT / "SETUP-RECEIPT.json"
    binding_path = INBOX / "BOUNDARY-EXERCISE-BINDING-v9.json"
    transport_path = INBOX / "SYNTHETIC-EXERCISE-TRANSPORT-v9.json"
    scope_path = INBOX / "BOUNDARY-EXERCISE-SCOPE-v9.json"
    setup_id = registrar.file_id(setup_path)["sha256"]
    transport_id = registrar.file_id(transport_path)["sha256"]
    for path in (setup_path, binding_path, transport_path, scope_path):
        identity = registrar.file_id(path)
        require(source_map.get(identity["path"].casefold()) == identity, "EXERCISE_BINDING_NOT_SOURCE_BOUND")
    setup = registrar.m.strict_json(setup_path.read_bytes())
    setup_raw = setup_path.read_bytes()
    binding_raw = binding_path.read_bytes()
    transport_raw = transport_path.read_bytes()
    binding = registrar.m.strict_json(binding_raw)
    transport = registrar.m.strict_json(transport_raw)
    scope = registrar.m.strict_json(scope_path.read_bytes())
    scope_id = scope.get("scope_id")
    scope_body = dict(scope)
    scope_body.pop("scope_id", None)
    computed_scope = "sha256:" + hashlib.sha256(registrar.m.canonical(scope_body)).hexdigest()
    require(scope_id == computed_scope and scope.get("schema") == "RP02_SYNTHETIC_BOUNDARY_EXERCISE_SCOPE_V1"
            and scope.get("synthetic_root") == str(BOUNDARY_ROOT)
            and scope.get("setup_id") == setup_id
            and scope.get("synthetic_only") is True and scope.get("historical_access") is False
            and scope.get("model_execution") is False, "ENGINEERING_SCOPE_IDENTITY")
    require(binding == {"schema": "RP02_CHIEF_BOUNDARY_EXERCISE_BINDING_V1",
                        "synthetic_root": str(BOUNDARY_ROOT), "setup_id": setup_id,
                        "transport_file": str(transport_path), "transport_id": transport_id,
                        "engineering_scope_id": scope_id}, "EXERCISE_BINDING_SCHEMA")
    require(transport == {"schema": "RP02_SYNTHETIC_WINDOWS_EXECUTION_TRANSPORT_V1",
                          "engineering_scope_id": scope_id, "setup_id": setup_id,
                          "synthetic_execution_authorized": True}
            and registrar.m.canonical(transport) == transport_raw, "TRANSPORT_CONTRACT")
    require(registrar.m.canonical(binding) == binding_raw
            and registrar.m.canonical(scope) == scope_path.read_bytes(), "CANONICAL_BINDING_BYTES")
    require(setup.get("schema") == "RP02_SYNTHETIC_WINDOWS_SETUP_V1"
            and setup.get("synthetic_root") == str(BOUNDARY_ROOT)
            and setup.get("setup_only_no_process_launches") is True
            and setup.get("loopback_exemptions_absent") is True, "SETUP_RECEIPT_SCOPE")
    require(limits.get("engineering_scope_id") == scope_id
            and limits.get("setup_id") == setup_id and limits.get("transport_id") == transport_id,
            "OPERATION_EXERCISE_BINDING")
    require(operation.get("operation_limits", {}).get("role_launches") is True,
            "ROLE_LAUNCH_SCOPE_REQUIRED")
    registrar.BOUNDARY_SCOPE = scope_id
    require(BOUNDARY_ROOT.exists() and BOUNDARY_ROOT.is_dir() and not BOUNDARY_ROOT.is_symlink(),
            "SETUP_ROOT_MISSING")


def validate_boundary_inputs(operation: dict, sources: list[dict]) -> None:
    verify_binary_and_fixture_inputs(operation, sources)


def verify_v9_predecessor(operation: dict) -> None:
    test_operation = registrar.m.strict_json(TEST_OPERATION.read_bytes())
    pin = operation["operation_limits"].get("test_predecessor", {})
    expected = {"stage_id": test_operation["stage_id"], "attempt_id": test_operation["attempt_id"],
                "run_receipt": registrar.file_id(TEST_OUTPUT / "RUN-RECEIPT.json"),
                "custody_receipt": registrar.file_id(TEST_REGISTRATION / "CHIEF-CUSTODY-CHECK.json")}
    require(pin == expected, "V9_PREDECESSOR_BINDING")
    run = registrar.m.strict_json(Path(expected["run_receipt"]["path"]).read_bytes())
    custody = registrar.m.strict_json(Path(expected["custody_receipt"]["path"]).read_bytes())
    require(run.get("code") == "COMPLETE" and run.get("mode") == "test"
            and run.get("synthetic_only") is True and run.get("historical_access") is False,
            "V9_PREDECESSOR_SCOPE")
    require(custody.get("model_execution") is False
            and custody.get("original_outputs_verified") is True and custody.get("exact_inventory") is True
            and custody.get("released_fence_invalid") is True, "V9_PREDECESSOR_CUSTODY")


def verify_operation_source_bindings(operation: dict, source_map: dict[str, dict]) -> None:
    implementation_paths = (
        DISPATCH_PATH, dispatch.STAGES["fixtures"]["runner"], ALIAS_PATH,
        INBOX / "register_boundary_v11.py", PREPARER, RUNTIME_BINDING,
        PREVIOUS_RUNTIME_PLAN, INTERMEDIATE_RUNTIME_PLAN, RUNTIME_PLAN,
        RUNTIME_PLAN_PROVENANCE, RUNTIME_MANIFEST, CURRENT_SOURCE_CLOSURE,
        CURRENT_SOURCE_SNAPSHOT, SOURCE_CLOSURE_PROVENANCE, SOURCE_CLOSURE_REFRESHER,
        BINARY_BUILD_CLOSURE, INBOX / "RUST-V3-SOURCE-SNAPSHOT-v6.zip",
        BASE_DISPATCH, STAGE_REGISTRAR, BINARY_CONTRACT,
    )
    implementation = [registrar.file_id(path) for path in implementation_paths]
    prior_attempts = [registrar.file_id(path) for path in PRIOR_ATTEMPT_PATHS]
    limits = operation.get("operation_limits", {})
    require(limits.get("implementation_source_identities") == implementation,
            "IMPLEMENTATION_SOURCE_IDENTITY_MISMATCH")
    require(limits.get("prior_attempt_artifact_identities") == prior_attempts,
            "PRIOR_ATTEMPT_IDENTITY_MISMATCH")
    for identity in (*implementation, *prior_attempts):
        require(source_map.get(identity["path"].casefold()) == identity,
                "BOUND_IMPLEMENTATION_OR_PRIOR_ATTEMPT_MISSING")


def verify_v8_preflight_refusal() -> None:
    operation_path = INBOX / "FIXTURES-OPERATION-v8.json"
    pin_path = INBOX / "FIXTURES-OPERATION-PIN-v8.json"
    refusal_path = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v8.json"
    operation = registrar.m.strict_json(operation_path.read_bytes())
    refusal = registrar.m.strict_json(refusal_path.read_bytes())
    operation_id = registrar.file_id(operation_path)
    pin = registrar.m.strict_json(pin_path.read_bytes())
    expected_pin = {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(operation_path), "bytes": operation_id["bytes"],
                    "sha256": operation_id["sha256"]}
    expected_registrar = next(row for row in operation["operation_limits"]["implementation_source_identities"]
                              if row["path"].casefold().endswith("register_boundary_v8.py"))
    require(pin == expected_pin
            and refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and refusal.get("operation") == operation_id
            and refusal.get("operation_pin") == registrar.file_id(pin_path)
            and refusal.get("registrar_identity") == expected_registrar
            and refusal.get("mode") == "check-only"
            and refusal.get("phase") == "complete_source_closure"
            and refusal.get("error") == "ValueError"
            and refusal.get("library_calls_made") is False
            and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False
            and refusal.get("worker_request_created") is False
            and refusal.get("output_root_created") is False
            and refusal.get("fixture_root_created") is False,
            "V8_PREFLIGHT_REFUSAL_CUSTODY")
    require(not V8_REGISTRATION.exists() and not V8_REGISTRATION.is_symlink()
            and not Path(operation["output_root"]).exists()
            and not Path(operation["output_root"]).is_symlink()
            and not Path(r"C:\rp02-v3-fixtures-20261021-v8").exists(),
            "V8_REFUSAL_OUTPUT_SLOT")



def verify_fixture_v9_failure(source_map: dict[str, dict]) -> None:
    operation_path = INBOX / "FIXTURES-OPERATION-v9.json"
    pin_path = INBOX / "FIXTURES-OPERATION-PIN-v9.json"
    refusal_path = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v9.json"
    diagnostic_path = INBOX / "FIXTURES-EXECUTION-DIAGNOSTIC-v9.json"
    supplement_path = INBOX / "FIXTURES-EXECUTION-DIAGNOSTIC-v9-SUPPLEMENT-v1.json"
    operation = registrar.m.strict_json(operation_path.read_bytes())
    operation_id = registrar.file_id(operation_path)
    pin = registrar.m.strict_json(pin_path.read_bytes())
    refusal = registrar.m.strict_json(refusal_path.read_bytes())
    diagnostic = registrar.m.strict_json(diagnostic_path.read_bytes())
    supplement = registrar.m.strict_json(supplement_path.read_bytes())
    receipts = V9_FIXTURE_REGISTRATION / "worker-receipts"
    result = registrar.m.strict_json((receipts / "RESULT.json").read_bytes())
    finish = registrar.m.strict_json((receipts / "FINISH.json").read_bytes())
    release = registrar.m.strict_json((receipts / "RELEASE.json").read_bytes())
    require(operation_id["sha256"] == "sha256:fa77be66d435a56722082153809d325929ab21119458c43e539da8897aa03a3f"
            and operation.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_FIXTURE_V9"
            and operation.get("synthetic_only") is True and operation.get("historical_access") is False
            and operation.get("model_execution") is False, "V9_OPERATION_IDENTITY")
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(operation_path), "bytes": operation_id["bytes"],
                    "sha256": operation_id["sha256"]}, "V9_OPERATION_PIN")
    require(refusal.get("operation") == operation_id and refusal.get("mode") == "check-only"
            and refusal.get("error") == "TARGET_CACHE_NOT_DIRECTORY"
            and refusal.get("library_calls_made") is False
            and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False
            and refusal.get("worker_request_created") is False, "V9_REFUSAL_CUSTODY")
    require(diagnostic.get("schema") == "RP02_SYNTHETIC_STAGE_FAILURE_DIAGNOSTIC_V1"
            and supplement.get("schema") == "RP02_SYNTHETIC_STAGE_FAILURE_DIAGNOSTIC_SUPPLEMENT_V1"
            and supplement.get("prior_diagnostic") == registrar.file_id(diagnostic_path)
            and supplement.get("corrected_cause") == "OUTPUT_ROOT_UNAVAILABLE_GUARD_PREVENTED_STAGE_BODY"
            and supplement.get("retry_authorized_under_v9_identity") is False, "V9_DIAGNOSTIC_CUSTODY")
    require(result.get("status") == "STOPPED" and result.get("exit_code") == 2
            and result.get("outputs") == {} and finish.get("outcome") == "STOPPED"
            and isinstance(release.get("event_id"), str), "V9_RESULT_CUSTODY")
    require((receipts / "stdout.log").read_bytes() == b""
            and (receipts / "stderr.log").read_bytes() == b"BOUNDARY_STAGE_REFUSED\r\n",
            "V9_LOG_IDENTITY")
    require(not Path(operation["output_root"]).exists()
            and not Path(r"C:\rp02-v3-fixtures-20261021-v9").exists(), "V9_OUTPUT_ABSENT")
    for folded in complete_tree(V9_FIXTURE_REGISTRATION):
        require(folded in source_map, "V9_REGISTRATION_MEMBER_UNBOUND")


def verify_v10_preflight_refusal(source_map: dict[str, dict]) -> None:
    operation_path = INBOX / "FIXTURES-OPERATION-v10.json"
    pin_path = INBOX / "FIXTURES-OPERATION-PIN-v10.json"
    refusal_path = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v10.json"
    operation = registrar.m.strict_json(operation_path.read_bytes())
    op_id = registrar.file_id(operation_path)
    pin = registrar.m.strict_json(pin_path.read_bytes())
    refusal = registrar.m.strict_json(refusal_path.read_bytes())
    registrar_identity = next(row for row in operation["operation_limits"]["implementation_source_identities"]
                              if row["path"].casefold().endswith("register_boundary_v10.py"))
    require(op_id["sha256"] == "sha256:0426aff174deaff229cd47e5057af507141efbe362305b74a3cfa50405bfc57c"
            and operation.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_FIXTURE_V10"
            and pin == {"schema":"RP02_CHIEF_EXACT_OPERATION_PIN_V1","mode":"fixtures","operation":str(operation_path),"bytes":op_id["bytes"],"sha256":op_id["sha256"]}
            and refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and refusal.get("operation") == op_id and refusal.get("operation_pin") == registrar.file_id(pin_path)
            and refusal.get("registrar_identity") == registrar_identity and refusal.get("mode") == "check-only"
            and refusal.get("phase") == "operation_and_pin" and refusal.get("error") == "UnboundLocalError"
            and refusal.get("library_calls_made") is False and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False and refusal.get("worker_request_created") is False
            and refusal.get("output_root_created") is False and refusal.get("fixture_root_created") is False,
            "V10_PREFLIGHT_REFUSAL_IDENTITY")
    require(not V10_REGISTRATION.exists() and not Path(operation["output_root"]).exists()
            and not Path(r"C:\rp02-v3-fixtures-20261021-v10").exists(), "V10_REFUSAL_LEFT_OUTPUTS")
    for row in operation.get("operation_limits", {}).get("implementation_source_identities", []):
        require(source_map.get(row["path"].casefold()) == row, "V10_IMPLEMENTATION_IDENTITY_UNBOUND")

def verify_source_closure_refresh(operation: dict, source_map: dict[str, dict]) -> None:
    current = registrar.file_id(CURRENT_SOURCE_CLOSURE)
    snapshot = registrar.file_id(CURRENT_SOURCE_SNAPSHOT)
    build = registrar.file_id(BINARY_BUILD_CLOSURE)
    provenance = registrar.m.strict_json(SOURCE_CLOSURE_PROVENANCE.read_bytes())
    require(source_map.get(current["path"].casefold()) == current
            and source_map.get(snapshot["path"].casefold()) == snapshot
            and source_map.get(build["path"].casefold()) == build
            and operation["operation_limits"].get("source_closure") == current["sha256"]
            and operation["operation_limits"].get("binary_build_source_closure") == build["sha256"]
            and provenance.get("schema") == "RP02_ROOT_SOURCE_CLOSURE_REFRESH_V1"
            and provenance.get("prior_closure") == build
            and provenance.get("prior_snapshot") == registrar.file_id(
                INBOX / "RUST-V3-SOURCE-SNAPSHOT-v6.zip")
            and provenance.get("current_closure") == current
            and provenance.get("current_snapshot") == snapshot
            and provenance.get("binary_build_source_closure") == build
            and provenance.get("root_count") == 8
            and provenance.get("current_source_count") == 78
            and provenance.get("added_source_members") == [registrar.file_id(RUNTIME_BINDING)]
            and provenance.get("removed_source_member_count") == 0
            and provenance.get("synthetic_only") is True
            and provenance.get("historical_access") is False
            and provenance.get("model_execution") is False,
            "SOURCE_CLOSURE_REFRESH_BINDING")


def verify_v7_preflight_refusal() -> None:
    operation_path = INBOX / "FIXTURES-OPERATION-v7.json"
    pin_path = INBOX / "FIXTURES-OPERATION-PIN-v7.json"
    refusal_path = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v7.json"
    operation = registrar.m.strict_json(operation_path.read_bytes())
    refusal = registrar.m.strict_json(refusal_path.read_bytes())
    operation_id = registrar.file_id(operation_path)
    pin = registrar.m.strict_json(pin_path.read_bytes())
    expected_pin = {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(operation_path), "bytes": operation_id["bytes"],
                    "sha256": operation_id["sha256"]}
    expected_registrar = next(row for row in operation["operation_limits"]["implementation_source_identities"]
                              if row["path"].casefold().endswith("register_boundary_v7.py"))
    require(pin == expected_pin
            and refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and refusal.get("operation") == operation_id
            and refusal.get("operation_pin") == registrar.file_id(pin_path)
            and refusal.get("registrar_identity") == expected_registrar
            and refusal.get("mode") == "check-only"
            and refusal.get("phase") == "complete_source_closure"
            and refusal.get("error") == "FileNotFoundError"
            and refusal.get("library_calls_made") is False
            and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False
            and refusal.get("worker_request_created") is False
            and refusal.get("output_root_created") is False
            and refusal.get("fixture_root_created") is False,
            "V7_PREFLIGHT_REFUSAL_CUSTODY")
    require(not V7_REGISTRATION.exists() and not V7_REGISTRATION.is_symlink()
            and not Path(operation["output_root"]).exists()
            and not Path(operation["output_root"]).is_symlink()
            and not Path(r"C:\rp02-v3-fixtures-20261021-v7").exists(),
            "V7_REFUSAL_OUTPUT_SLOT")
    expected_v3_files = {str(path.resolve(strict=True)).casefold()
                         for path in V3_REGISTRATION.iterdir() if path.is_file()}
    require(complete_tree(V3_REGISTRATION) == expected_v3_files,
            "V3_INTERRUPTED_REGISTRATION_MEMBERSHIP")
    expected_v4_files = {str(path.resolve(strict=True)).casefold()
                         for path in V4_REGISTRATION_FILES}
    require(complete_tree(V4_REGISTRATION) == expected_v4_files,
            "V4_INTERRUPTED_REGISTRATION_MEMBERSHIP")
    v4_receipt = registrar.m.strict_json(
        (INBOX / "FIXTURES-REGISTRATION-INTERRUPTION-v4.json").read_bytes())
    require(v4_receipt.get("schema") == "RP02_SYNTHETIC_STAGE_REGISTRATION_INTERRUPTION_V1"
            and v4_receipt.get("operation") == registrar.file_id(INBOX / "FIXTURES-OPERATION-v4.json")
            and v4_receipt.get("operation_pin") == registrar.file_id(INBOX / "FIXTURES-OPERATION-PIN-v4.json")
            and v4_receipt.get("fixture_root_exists") is False
            and v4_receipt.get("output_root_exists") is False
            and v4_receipt.get("lease") == "NO_ACTIVE_LEASE_OBSERVED"
            and v4_receipt.get("worker_execution", "").startswith("NOT_STARTED:"),
            "V4_INTERRUPTION_CUSTODY")
    v5_operation_path = INBOX / "FIXTURES-OPERATION-v5.json"
    v5_pin_path = INBOX / "FIXTURES-OPERATION-PIN-v5.json"
    v5_refusal_path = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v5.json"
    v5_supplement_path = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v5-SUPPLEMENT-v1.json"
    v5_operation = registrar.m.strict_json(v5_operation_path.read_bytes())
    v5_refusal = registrar.m.strict_json(v5_refusal_path.read_bytes())
    v5_supplement = registrar.m.strict_json(v5_supplement_path.read_bytes())
    expected_v5_registrar = next(row for row in v5_operation["operation_limits"]["implementation_source_identities"]
                                 if row["path"].casefold().endswith("register_boundary_v5.py"))
    require(v5_refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and v5_refusal.get("operation") == registrar.file_id(v5_operation_path)
            and v5_refusal.get("operation_pin") == registrar.file_id(v5_pin_path)
            and v5_refusal.get("mode") == "check-only"
            and v5_refusal.get("phase") == "implementation_and_prior_attempt_binding"
            and v5_refusal.get("error") == "V3_INTERRUPTED_REGISTRATION_MEMBERSHIP"
            and v5_refusal.get("library_calls_made") is False
            and v5_refusal.get("stage_authorization_issued") is False
            and v5_refusal.get("resource_lease_acquired") is False
            and v5_refusal.get("worker_request_created") is False
            and v5_refusal.get("output_root_created") is False
            and v5_refusal.get("fixture_root_created") is False
            and v5_supplement.get("schema") == "RP02_SYNTHETIC_PREFLIGHT_REFUSAL_SUPPLEMENT_V1"
            and v5_supplement.get("prior_receipt") == registrar.file_id(v5_refusal_path)
            and v5_supplement.get("checked_registrar_identity") == expected_v5_registrar,
            "V5_PREFLIGHT_REFUSAL_CUSTODY")
    require(not V5_REGISTRATION.exists() and not V5_REGISTRATION.is_symlink()
            and not Path(v5_operation["output_root"]).exists()
            and not Path(v5_operation["output_root"]).is_symlink(),
            "V5_REFUSAL_OUTPUT_SLOT")
    v6_operation_path = INBOX / "FIXTURES-OPERATION-v6.json"
    v6_pin_path = INBOX / "FIXTURES-OPERATION-PIN-v6.json"
    v6_refusal_path = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v6.json"
    v6_operation = registrar.m.strict_json(v6_operation_path.read_bytes())
    v6_refusal = registrar.m.strict_json(v6_refusal_path.read_bytes())
    v6_registrar = next(row for row in v6_operation["operation_limits"]["implementation_source_identities"]
                        if row["path"].casefold().endswith("register_boundary_v6.py"))
    require(v6_refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and v6_refusal.get("operation") == registrar.file_id(v6_operation_path)
            and v6_refusal.get("operation_pin") == registrar.file_id(v6_pin_path)
            and v6_refusal.get("registrar_identity") == v6_registrar
            and v6_refusal.get("mode") == "check-only"
            and v6_refusal.get("phase") == "stage_dependencies_and_runtime"
            and v6_refusal.get("error") == "PYTHON_RUNTIME_CLOSURE_SOURCE_SET_MISMATCH"
            and v6_refusal.get("library_calls_made") is False
            and v6_refusal.get("stage_authorization_issued") is False
            and v6_refusal.get("resource_lease_acquired") is False
            and v6_refusal.get("worker_request_created") is False
            and v6_refusal.get("output_root_created") is False
            and v6_refusal.get("fixture_root_created") is False,
            "V6_PREFLIGHT_REFUSAL_CUSTODY")
    require(not V6_REGISTRATION.exists() and not V6_REGISTRATION.is_symlink()
            and not Path(v6_operation["output_root"]).exists()
            and not Path(v6_operation["output_root"]).is_symlink(),
            "V6_REFUSAL_OUTPUT_SLOT")


def preflight(mode: str) -> tuple[dict, list[dict], Path, Path]:
    global PHASE
    global PHASE
    PHASE = "operation_and_pin"
    binding = dispatch.STAGES.get(mode)
    require(binding is not None, "STAGE_MODE")
    operation_path = INBOX / (mode.upper() + "-OPERATION-v11.json")
    pin_path = INBOX / (mode.upper() + "-OPERATION-PIN-v11.json")
    operation_raw = operation_path.read_bytes()
    operation = registrar.m.strict_json(operation_raw)
    pin_id = registrar.file_id(pin_path)
    pin = registrar.m.strict_json(pin_path.read_bytes())
    require(pin_id["path"] == str(pin_path.resolve(strict=True)), "OPERATION_PIN_PATH")
    identity = registrar.file_id(operation_path)
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": mode,
                    "operation": str(operation_path), "bytes": identity["bytes"],
                    "sha256": identity["sha256"]}, "OPERATION_PIN_MISMATCH")
    require(registrar.m.canonical(operation) == operation_raw, "OPERATION_CANONICAL_BYTES")
    require(operation.get("stage_id") == binding["stage_id"]
            and operation.get("attempt_id") == binding["attempt_id"]
            and operation.get("request_prefix") == binding["request_prefix"]
            and operation.get("registration_root") == str(binding["registration_root"])
            and operation.get("output_root") == str(binding["output_root"]), "EXACT_OPERATION_SCOPE")
    require(operation.get("synthetic_only") is True and operation.get("historical_access") is False
            and operation.get("model_execution") is False, "OPERATION_AUTHORITY_BOUNDARY")
    verify_v7_preflight_refusal()
    verify_v8_preflight_refusal()
    output = Path(operation["output_root"])
    registration = Path(operation["registration_root"])
    require(not output.exists() and not output.is_symlink()
            and not registration.exists() and not registration.is_symlink(), "CREATE_ONLY_SLOT_EXISTS")
    sources = [registrar.file_id(Path(value)) for value in operation["source_files"]]
    require(len({row["path"].casefold() for row in sources}) == len(sources), "SOURCE_IDENTITY_DUPLICATE")
    source_map = {row["path"].casefold(): row for row in sources}
    require(source_map.get(identity["path"].casefold()) is None, "SELF_REFERENTIAL_OPERATION_SOURCE")
    verify_fixture_v9_failure(source_map)
    verify_v10_preflight_refusal(source_map)
    PHASE = "implementation_and_prior_attempt_binding"
    verify_operation_source_bindings(operation, source_map)
    verify_source_closure_refresh(operation, source_map)
    PHASE = "complete_source_closure"
    registrar.validate_source_closure(operation, sources)
    original_boundary_validator = registrar.validate_boundary_inputs
    registrar.validate_boundary_inputs = validate_boundary_inputs
    mapping = operation.get("operation_limits", {}).get("target_drive_mapping")
    require(mapping == alias.EXPECTED_MAPPING, "TARGET_ALIAS_MAPPING_NOT_EXACT")
    install_alias_validator(mapping)
    try:
        PHASE = "stage_dependencies_and_runtime"
        registrar.validate_boundary_inputs(operation, sources)
        registrar.validate_python_runtime_binding(operation, sources)
        registrar.validate_build_predecessor(operation, sources)
    finally:
        registrar.validate_boundary_inputs = original_boundary_validator
        registrar.binary_contract.validate_manifest = _ORIGINAL_VALIDATE_MANIFEST
    verify_v9_predecessor(operation)
    PHASE = "live_library_acceptance"
    status = registrar.m.settled_status(registrar.m.KammiClient(
        "http://127.0.0.1:8765", (registrar.m.old.OP / "admin.secret").read_text().strip()))
    require(status["flight_gate"] == "OPEN"
            and status["acceptance_identity"] == registrar.m.ACCEPTANCE
            and status["journal_head"] == status["projection_head"]
            and status["active_lease_resources"] == [], "LIVE_ACCEPTANCE_NOT_SETTLED")
    return operation, sources, operation_path, pin_path


def main() -> None:
    global PHASE
    require(len(sys.argv) == 3 and sys.argv[1] in {"fixtures", "setup", "exercise"}
            and sys.argv[2] in {"--check-only", "--authorize"}, "EXPLICIT_MODE_REQUIRED")
    mode, action = sys.argv[1:]
    operation, _sources, operation_path, _pin_path = preflight(mode)
    operation_sha = registrar.file_id(operation_path)["sha256"]
    if action == "--check-only":
        print(json.dumps({"status": "BOUNDARY_PREFLIGHT_PASS", "mode": mode,
                          "stage_id": operation["stage_id"], "attempt_id": operation["attempt_id"],
                          "operation_sha256": operation_sha, "source_count": len(operation["source_files"]),
                          "historical_access": False, "model_execution": False}, sort_keys=True))
        return
    PHASE = "large_artifact_import_and_exact_registration"
    install_large_artifact_import()
    registrar.validate_boundary_inputs = validate_boundary_inputs
    install_alias_validator(operation["operation_limits"]["target_drive_mapping"])
    sys.argv = [str(ENGINEERING / "register_stage.py"), "--operation", str(operation_path)]
    registrar.main()
    registrar.binary_contract.validate_manifest = _ORIGINAL_VALIDATE_MANIFEST
    print(json.dumps({"status": "BOUNDARY_STAGE_EXACT_GRANT_REGISTERED", "mode": mode,
                      "stage_id": operation["stage_id"], "attempt_id": operation["attempt_id"],
                      "operation_sha256": operation_sha, "historical_access": False,
                      "model_execution": False}, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        detail = str(exc)
        code = detail if re.fullmatch(r"[A-Z][A-Z0-9_]{2,80}", detail) else type(exc).__name__
        sys.stderr.write(json.dumps({"status": "BOUNDARY_STAGE_REGISTRATION_REFUSED",
                                     "phase": PHASE, "error": code}, sort_keys=True) + "\n")
        raise SystemExit(2)
