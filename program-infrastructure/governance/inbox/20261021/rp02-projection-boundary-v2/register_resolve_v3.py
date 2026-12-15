"""Preflight and register the v2 synthetic resolve attempt; never launches it."""
from __future__ import annotations

import copy
import hashlib
import importlib.util
import json
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

GOV = Path(r"C:\code land\clean-rust\program-infrastructure\governance")
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENGINEERING_V1 = GOV / "rp02_projection_engineering_v1"
ENGINEERING_V2 = GOV / "rp02_projection_engineering_v2"
ENGINEERING_V3 = GOV / "rp02_projection_engineering_v3"
REGISTRATION = INBOX / "rust-v3-resolve-v3"
OPERATION_PATH = INBOX / "RUST-V3-RESOLVE-OPERATION-v4.json"
OLD_OPERATION_PATH = INBOX / "RUST-V3-RESOLVE-OPERATION-v2.json"
FAILURE_413 = INBOX / "RUST-V3-RESOLVE-REGISTRATION-FAILURE-v1.json"
PRIOR = INBOX / "rust-v3-resolve-v1"
PRIOR_V2 = INBOX / "rust-v3-resolve-v2"
PRIOR_OUTPUT_V2 = Path(r"C:\rp02-v3-resolve-evidence-20261021-v2")
CONTROL = Path.home() / ".codex/rp02-chief-control-20261020-v1"
TOKEN = CONTROL / "engineering.actor.secret"
EXPECTED_OPERATION_SHA256 = "b0843747b4d63b61d4b0775c5337349f002de8ff1250abb549ebadbe46ca542d"
EXPECTED_OPERATION_V2_SHA256 = "184282d9cfeb492acaa53c4ea94a8b3bea3c50e5d75c4568a601465475da6dfa"
EXPECTED_FAILURE_413_SHA256 = "c008bd3b0ea72b95ea0d0417733f5442b13334b9caab385b8ff20e9850f48c7a"
EXPECTED_PRIOR = {
    "RESULT.json": ("bc62acd361f2f96d189c03b10b3c1ae3aa7b31a87707a47004fdb69a5a586b00", 0),
    "stdout.log": ("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", 0),
    "stderr.log": ("320477b7ece563b7c519749cd7a2fdf43bccc97c310b5587d7339892c878f174", 0),
    "FINISH.json": ("df5e0e235051ca666ddb0ef56b1e0e52e86f9f7ce4939c59f9cb973b17019665", 0),
    "RELEASE.json": ("9ffc006461955820670d1d3ea48eb5592633526aaacb9e3ea05451981a600211", 0),
}
PARENT = "sha256:89a0842905f5a845eca1ae4103651c7209761e4506803e14e7d2c93ae5ae7eb6"

sys.path.insert(0, str(ENGINEERING_V1))
import register_stage as registrar  # noqa: E402

_guard_spec = importlib.util.spec_from_file_location(
    "rp02_local_dispatch_guard_v3",
    ENGINEERING_V3 / "rp02_local_dispatch_guard_v3.py")
if _guard_spec is None or _guard_spec.loader is None:
    raise RuntimeError("V3_GUARD_MODULE")
dispatch = importlib.util.module_from_spec(_guard_spec)
_guard_spec.loader.exec_module(dispatch)
registrar.dispatch_guard = dispatch
registrar.SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v3.json"
registrar.SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v3.zip"
registrar.SOURCE_ROOTS = (
    Path(r"C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\engineering\rp02-projection-v3"),
    ENGINEERING_V1,
    GOV / "rp02_projection_audit_control_v1",
    GOV / "rp02_projection_boundary_v2",
    GOV / "rp02_projection_completion_v1",
    ENGINEERING_V2,
    ENGINEERING_V3,
)


def require(condition: bool, code: str) -> None:
    registrar.m.require(condition, code)


def create_json(path: Path, value: dict) -> None:
    with path.open("xb") as stream:
        stream.write(registrar.m.canonical(value))


def verify_exact_operation(operation: dict, operation_raw: bytes) -> list[dict]:
    require(hashlib.sha256(operation_raw).hexdigest() == EXPECTED_OPERATION_SHA256,
            "OPERATION_IDENTITY_CHANGED")
    require(OLD_OPERATION_PATH.is_file(), "PRESERVED_V1_OPERATION_MISSING")
    old_raw = OLD_OPERATION_PATH.read_bytes()
    require(hashlib.sha256(old_raw).hexdigest()
            == "d85d0d85d7022e61b089fc696efba704d149be5c5b02c1329c01d5968e094a62",
            "PRESERVED_V1_OPERATION_CHANGED")
    expected = copy.deepcopy(registrar.m.strict_json(old_raw))
    expected["attempt_id"] = dispatch.STAGES["resolve"]["attempt_id"]
    expected["request_prefix"] = dispatch.STAGES["resolve"]["request_prefix"]
    expected["registration_root"] = str(dispatch.STAGES["resolve"]["registration_root"])
    expected["output_root"] = str(dispatch.STAGES["resolve"]["output_root"])
    command = expected["command"]
    expected["command"] = [command[0], *command[1:6],
                           str(dispatch.STAGES["resolve"]["runner"]), "resolve",
                           str(dispatch.STAGES["resolve"]["registration_root"])]
    expected["scope"] = (
        "Exact offline synthetic Rust V3 resolve stage, new attempt v3. The resolver "
        "uses a bounded 120-second timeout for full-source verification. Its versioned "
        "adapter checks the historical V1 dependency closure with that receipt's exact "
        "D-drive target binding, then restores the original G-drive stage target before "
        "Cargo metadata. A new attempt-specific scratch path is used. No historical data, "
        "model, network, deployment or role-isolation execution."
    )
    expected["operation_limits"]["source_closure"] = registrar.file_id(
        registrar.SOURCE_CLOSURE)["sha256"]
    old_closure = str(INBOX / "RUST-V3-SOURCE-CLOSURE-v1.json").casefold()
    old_snapshot = str(INBOX / "RUST-V3-SOURCE-SNAPSHOT-v1.zip").casefold()
    inherited = [path for path in expected["source_files"]
                 if path.casefold() not in {old_closure, old_snapshot}]
    inherited.extend((str(registrar.SOURCE_CLOSURE), str(registrar.SOURCE_SNAPSHOT)))
    inherited.extend(row["path"] for root in registrar.m.strict_json(
        registrar.SOURCE_CLOSURE.read_bytes())["roots"][5:]
                   for row in root["files"])
    expected["source_files"] = inherited
    require(operation == expected, "OPERATION_HAS_UNAPPROVED_DIFFERENCE")
    require(operation.get("stage_id") == dispatch.STAGES["resolve"]["stage_id"]
            and operation.get("synthetic_only") is True
            and operation.get("historical_access") is False
            and operation.get("model_execution") is False
            and operation.get("operation_limits", {}).get("network") is False
            and operation.get("operation_limits", {}).get("model_execution") is False,
            "SYNTHETIC_ONLY_SCOPE_MISMATCH")
    require(operation.get("chief_scope") == {
        "run_id": registrar.RUN, "actor_id": registrar.ACTOR,
        "resource_id": registrar.RESOURCE,
        "required_actions": ["bind_spec", "authorize_stage", "acquire_lease", "execute_local"]},
        "CHIEF_SCOPE_MISMATCH")
    require(operation.get("expected_outputs") == dispatch.expected_outputs("resolve"),
            "OUTPUT_INVENTORY_MISMATCH")
    require(not Path(operation["output_root"]).exists()
            and not Path(operation["registration_root"]).exists(),
            "NEW_ATTEMPT_PATH_NOT_ABSENT")
    sources = [registrar.file_id(Path(path)) for path in operation["source_files"]]
    require(len({item["path"].casefold() for item in sources}) == len(sources),
            "SOURCE_IDENTITY_DUPLICATE")
    registrar.validate_source_closure(operation, sources)
    registrar.validate_boundary_inputs(operation, sources)
    registrar.validate_python_runtime_binding(operation, sources)
    require(registrar.validate_build_predecessor(operation, sources) is None,
            "UNEXPECTED_BUILD_PREDECESSOR")
    return sources


def verify_prior_failure() -> dict:
    failure_identity = registrar.file_id(FAILURE_413)
    require(failure_identity["sha256"] == "sha256:" + EXPECTED_FAILURE_413_SHA256
            and failure_identity["bytes"] == 2309, "PRESERVED_413_REFUSAL_CHANGED")
    result_root = PRIOR / "worker-receipts"
    dispatch._no_reparse_components(result_root)
    identities = {}
    for name, (digest, expected_bytes) in EXPECTED_PRIOR.items():
        path = result_root / name
        identity = registrar.file_id(path)
        require(identity["sha256"] == "sha256:" + digest, "PRESERVED_PRIOR_RECEIPT_CHANGED")
        if expected_bytes:
            require(identity["bytes"] == expected_bytes, "PRESERVED_PRIOR_RECEIPT_SIZE")
        identities[name] = identity
    result = registrar.m.strict_json((result_root / "RESULT.json").read_bytes())
    require(result.get("status") == "STOPPED"
            and result.get("attempt_id") == "rp02.synthetic.rust-v3-resolve.v1",
            "PRIOR_ATTEMPT_NOT_STOPPED")
    stderr = (result_root / "stderr.log").read_text(encoding="utf-8")
    require("TimeoutError: timed out" in stderr
            and "CHIEF_DISPATCH_LIBRARY_CHECK_FAILED" in stderr
            and (result_root / "stdout.log").stat().st_size == 0,
            "PRIOR_TIMEOUT_DIAGNOSIS_CHANGED")
    first_attempt = {"failed_attempt": result["attempt_id"], "status": result["status"],
            "receipts": identities, "generic_model_contact_marker":
            result.get("model_launch_contact_event") is not None,
            "interpretation": "The launched process was the stage wrapper; its dispatch guard timed out before Cargo metadata. The generic MODEL contact marker records process launch conservatively and is not evidence that a model was loaded."}
    operation_v2 = INBOX / "RUST-V3-RESOLVE-OPERATION-v3.json"
    require(registrar.file_id(operation_v2)["sha256"] == "sha256:" + EXPECTED_OPERATION_V2_SHA256,
            "PRESERVED_V2_OPERATION_CHANGED")
    result_root_v2 = PRIOR_V2 / "worker-receipts"
    expected_receipts_v2 = {
        "RESULT.json": ("8ff798fed7f20a0f70444c929b1abea94b819475ee30614873474cad4b81a542", 1422),
        "stdout.log": ("d5b4d3249f67d0a4a315808e5f22fdb41b69cef8442b95306f505559b5a9f3a8", 25),
        "stderr.log": ("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", 0),
        "FINISH.json": ("2f2d71632333ded28a562d4468fd8bd2540b35a719947b65eaf6f05fac279fee", 219),
        "RELEASE.json": ("73e6ed94fd9749df6a85b641c02b5d3f3c25fcf5f54cded74d79d07504ff0019", 93),
    }
    receipts_v2 = {}
    for name, (digest, size) in expected_receipts_v2.items():
        identity = registrar.file_id(result_root_v2 / name)
        require(identity["sha256"] == "sha256:" + digest and identity["bytes"] == size,
                "PRESERVED_V2_RECEIPT_CHANGED")
        receipts_v2[name] = identity
    result_v2 = registrar.m.strict_json((result_root_v2 / "RESULT.json").read_bytes())
    require(result_v2.get("status") == "STOPPED"
            and result_v2.get("attempt_id") == "rp02.synthetic.rust-v3-resolve.v2"
            and result_v2.get("exit_code") == 2 and result_v2.get("outputs") == {},
            "PRESERVED_V2_STOP_STATE_CHANGED")
    require((result_root_v2 / "stdout.log").read_text(encoding="utf-8") == "STAGE_PRESERVED_FAILURE\n"
            and (result_root_v2 / "stderr.log").stat().st_size == 0,
            "PRESERVED_V2_LOGS_CHANGED")
    output_files_v2 = {
        "FILE-INVENTORY.json": ("d595da8c077ae1f8bd3369753d24a41843e84cda40bae42991874fb908242f3b", 744),
        "README.json": ("83ee67aa45730bb27891a8ff633c2ba18e998bc798ebfa3bd99c84d594944d5d", 217),
        "ROOT-SOURCE-BINDING.json": ("a9cce8d88725b41082ceb0edd0e2cdba26cdcaa980e66c12a0f9c187caf5d0c6", 247),
        "RUN-RECEIPT.json": ("1e4bfeb0536befdf90e56acc52cf2b0944653eb6aab12576600e91d3131ef4c5", 2732),
        "STEP-RECEIPTS.json": ("d1333282a78928b344a4955115804fee9ea6187e36f9632a87ef3b2c10d94f38", 45),
    }
    actual_output_names = {path.name for path in PRIOR_OUTPUT_V2.iterdir() if path.is_file()}
    require(actual_output_names == set(output_files_v2), "PRESERVED_V2_PARTIAL_OUTPUT_INVENTORY_CHANGED")
    output_identities_v2 = {}
    for name, (digest, size) in output_files_v2.items():
        identity = registrar.file_id(PRIOR_OUTPUT_V2 / name)
        require(identity["sha256"] == "sha256:" + digest and identity["bytes"] == size,
                "PRESERVED_V2_PARTIAL_OUTPUT_CHANGED")
        output_identities_v2[name] = identity
    run_receipt_v2 = registrar.m.strict_json((PRIOR_OUTPUT_V2 / "RUN-RECEIPT.json").read_bytes())
    steps_v2 = registrar.m.strict_json((PRIOR_OUTPUT_V2 / "STEP-RECEIPTS.json").read_bytes())
    require(run_receipt_v2.get("code") == "CLOSURE_TOOL_BINDING_MISMATCH"
            and steps_v2.get("steps") == [], "PRESERVED_V2_FAILURE_STAGE_CHANGED")
    return {"attempts": [first_attempt,
            {"failed_attempt": result_v2["attempt_id"], "status": result_v2["status"],
             "worker_receipts": receipts_v2, "partial_output_identities": output_identities_v2,
             "generic_model_contact_marker": result_v2.get("model_launch_contact_event") is not None,
             "interpretation": "The guard passed, but the stage rejected a mismatch in the historical V1 dependency target binding before any Cargo metadata step. The partial receipts are preserved."}]}


def main() -> None:
    require(OPERATION_PATH.is_file(), "VERSIONED_OPERATION_MISSING")
    operation_raw = OPERATION_PATH.read_bytes()
    operation = registrar.m.strict_json(operation_raw)
    sources = verify_exact_operation(operation, operation_raw)
    prior = verify_prior_failure()

    admin = registrar.m.KammiClient("http://127.0.0.1:8765",
                                    (registrar.m.old.OP / "admin.secret").read_text().strip())
    status = registrar.m.settled_status(admin)
    require(status["flight_gate"] == "OPEN"
            and status["acceptance_identity"] == registrar.m.ACCEPTANCE
            and status["journal_head"] == status["projection_head"],
            "LIVE_ACCEPTANCE_NOT_SETTLED")
    require(status["active_lease_resources"] == [], "ACTIVE_RESOURCE_LEASE_PRESENT")
    dispatch._no_reparse_components(CONTROL)
    dispatch._no_reparse_components(TOKEN)
    token = TOKEN.read_text(encoding="ascii").strip()
    require(len(token) >= 32, "EXACT_ACTOR_CREDENTIAL_UNAVAILABLE")

    # No Library writes occur before the complete source, runtime, prior-failure,
    # scope and live-acceptance preflight above succeeds.
    REGISTRATION.mkdir(parents=True, exist_ok=False)
    kind, actor_name = "rp02-synthetic-engineering-control", "chief-kammi"
    prefix = operation["request_prefix"]
    scope_path = REGISTRATION / "CHIEF-EXACT-SCOPE.json"
    execution_path = REGISTRATION / "EXECUTION-SPEC.json"
    with scope_path.open("xb") as stream:
        stream.write(operation_raw)
    execution = {
        "schema": "KAMMI_LOCAL_EXECUTION_V1", "run_id": registrar.RUN,
        "stage_id": operation["stage_id"], "actor_id": registrar.ACTOR,
        "command": operation["command"], "cwd": operation["cwd"],
        "output_root": operation["output_root"],
        "expected_outputs": operation["expected_outputs"],
        "max_output_bytes": operation["max_output_bytes"],
        "timeout_seconds": operation["timeout_seconds"], "poll_seconds": 2,
        "source_files": sources,
    }
    create_json(execution_path, execution)
    execution_identity = registrar.file_id(execution_path)

    admin.create_run(registrar.RUN, "program-infrastructure", "chief-kammi",
                     "chief-rp02-synthetic-v1:run")
    admin.call("POST", "/v1/actors", {
        "actor_id": registrar.ACTOR, "kind": "service", "lab": "program-infrastructure",
        "credential_sha256": hashlib.sha256(token.encode()).hexdigest(),
        "request_id": "chief-rp02-synthetic-v1:actor"})
    admin.call("POST", "/v1/resources", {
        "resource_id": registrar.RESOURCE, "kind": "CPU_POOL", "host": "local",
        "constraints": {"role": "synthetic-security-engineering", "max_concurrent_leases": "1",
                        "cuda": "forbidden", "historical_access": "forbidden",
                        "build_parallelism": "2",
                        "test_principals": "distinct zero-capability AppContainers",
                        "execution": "exact stage manifest and local gateway only",
                        "resource_limits": "stage-bound; OS job hard limits required for isolated test roles"},
        "request_id": "chief-rp02-synthetic-v1:resource"})
    policy = {"schema": "KAMMI_POLICY_V1", "stage_id": operation["stage_id"], "version": "v1",
              "requires": {"scientific_spec": "SEALED", "execution_spec": "SEALED",
                           "predecessor_seal": "VERIFIED", "actor": "AUTHORIZED"},
              "forbids": {"truth_label_contact": True, "eval_panel_opened": True}}
    policy_hash = admin.call("POST", "/v1/policies", {
        "policy": policy, "request_id": prefix + ":policy"})["policy_hash"]
    expires = (datetime.now(timezone.utc) + timedelta(hours=2)).isoformat()
    grants = {}
    for action in ("bind_spec", "authorize_stage", "acquire_lease", "execute_local"):
        body = {"grant_id": prefix + "-" + action, "actor_id": registrar.ACTOR,
                "action": action, "run_id": registrar.RUN, "stage_id": operation["stage_id"],
                "policy_hash": policy_hash, "expires_utc": expires,
                "request_id": prefix + ":grant:" + action}
        grants[action] = {"request": body, "response": admin.call("POST", "/v1/grants", body)}

    records = {}
    records["owner"] = admin.register_file(
        ENGINEERING_V1 / "owner_scope.json", kind, actor_name, prefix + ":artifact:owner")["artifact_id"]
    records["scope"] = admin.register_file(
        scope_path, kind, actor_name, prefix + ":artifact:scope")["artifact_id"]
    imported = admin.import_local_file(
        execution_path, expected_sha256=execution_identity["sha256"],
        expected_bytes=execution_identity["bytes"], kind=kind, actor=actor_name,
        request_id=prefix + ":artifact:execution")
    require(imported.get("artifact_id") == execution_identity["sha256"]
            and imported.get("byte_count") == execution_identity["bytes"],
            "EXECUTION_SPEC_IMPORT_IDENTITY")
    records["execution"] = imported["artifact_id"]
    records["issuer"] = admin.register_file(
        ENGINEERING_V1 / "register_stage.py", kind, actor_name,
        prefix + ":artifact:issuer")["artifact_id"]
    recovery_identity = admin.register_file(
        Path(__file__).resolve(strict=True), kind, actor_name,
        prefix + ":artifact:issuer-recovery")["artifact_id"]
    records["issuer_recovery"] = recovery_identity

    seal = admin.create_seal(list(records.values()), [PARENT], actor_name, prefix + ":spec-seal")
    actor = registrar.m.KammiClient(admin.base_url, token)
    for spec_kind, artifact_id in (("SCIENTIFIC", records["scope"]),
                                   ("EXECUTION", records["execution"])):
        actor.call("POST", "/v1/specs/bind", {
            "run_id": registrar.RUN, "stage_id": operation["stage_id"],
            "spec_kind": spec_kind, "artifact_id": artifact_id, "seal_root": seal["root"],
            "actor_id": registrar.ACTOR, "request_id": prefix + ":bind:" + spec_kind})
    actor.call("POST", f"/v1/seals/{seal['root']}/verify-for-run", {
        "run_id": registrar.RUN, "stage_id": operation["stage_id"],
        "actor_id": registrar.ACTOR, "request_id": prefix + ":verify"})
    authorization = actor.authorization_request({
        "run_id": registrar.RUN, "stage_id": operation["stage_id"],
        "actor_id": registrar.ACTOR, "expires_utc": expires,
        "request_id": prefix + ":authorize"})
    require(authorization["receipt"]["decision"] == "AUTHORIZED", "STAGE_AUTHORIZATION_REFUSED")
    lease = actor.acquire_lease({
        "resource_id": registrar.RESOURCE, "run_id": registrar.RUN,
        "stage_id": operation["stage_id"], "actor_id": registrar.ACTOR,
        "purpose": "rp02_synthetic_engineering", "ttl_seconds": 1800,
        "request_id": prefix + ":lease"})
    require(lease["receipt"]["decision"] == "GRANTED", "STAGE_LEASE_REFUSED")
    lease_receipt = lease["receipt"]
    worker_request = {
        "actor_id": registrar.ACTOR, "run_id": registrar.RUN,
        "stage_id": operation["stage_id"], "authorization_id": authorization["event_id"],
        "resource_id": registrar.RESOURCE, "lease_id": lease_receipt["lease_id"],
        "fencing_token": lease_receipt["fencing_token"], "attempt_id": operation["attempt_id"],
        "request_id": prefix + ":execute",
    }
    create_json(REGISTRATION / "WORKER-REQUEST.json", worker_request)
    create_json(REGISTRATION / "GRANTS-AND-BINDINGS.json", {
        "schema": "RP02_SYNTHETIC_STAGE_REGISTRATION_V2",
        "grants": {action: {"grant_id": prefix + "-" + action, "status": "ISSUED"}
                   for action in grants},
        "grant_responses": grants, "authorization": authorization, "lease": lease,
        "spec_seal": seal, "artifacts": records,
        "library_acceptance": status["acceptance_identity"],
        "pre_registration_head": status["journal_head"], "historical_access": False,
        "model_execution": False, "prior_failure": prior,
        "operation": registrar.file_id(OPERATION_PATH),
        "closure": registrar.file_id(registrar.SOURCE_CLOSURE),
        "snapshot": registrar.file_id(registrar.SOURCE_SNAPSHOT),
        "execution_spec": execution_identity,
    })
    print(json.dumps({
        "status": "SYNTHETIC_STAGE_AUTHORIZED",
        "stage_id": operation["stage_id"], "attempt_id": operation["attempt_id"],
        "operation": registrar.file_id(OPERATION_PATH), "authorization": authorization["event_id"],
        "lease_id": lease_receipt["lease_id"], "fencing_token": lease_receipt["fencing_token"],
        "execution_spec": execution_identity, "registration_root": str(REGISTRATION),
        "prior_failure_preserved": True, "historical_access": False, "model_execution": False,
    }, sort_keys=True))


if __name__ == "__main__":
    main()
