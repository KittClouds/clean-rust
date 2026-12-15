"""Complete the exact RP02 resolve registration after a pre-execution upload refusal.

Chief-only control-plane continuation. It reuses the already issued exact stage
grants, imports the oversized local execution-spec file by declared hash/size,
then seals and binds the unchanged operation. It never launches the stage.
"""
from __future__ import annotations

import hashlib
import json
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

GOV = Path(r"C:\code land\clean-rust\program-infrastructure\governance")
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENGINEERING = GOV / "rp02_projection_engineering_v1"
REGISTRATION = INBOX / "rust-v3-resolve-v1"
OPERATION = INBOX / "RUST-V3-RESOLVE-OPERATION-v2.json"
FAILURE = INBOX / "RUST-V3-RESOLVE-REGISTRATION-FAILURE-v1.json"
CONTROL = Path.home() / ".codex/rp02-chief-control-20261020-v1"
TOKEN = CONTROL / "engineering.actor.secret"
sys.path.insert(0, str(ENGINEERING))
import register_stage as r  # noqa: E402


def save_create(path: Path, value: dict) -> None:
    with path.open("xb") as stream:
        stream.write(r.m.canonical(value))


def require(condition: bool, code: str) -> None:
    r.m.require(condition, code)


def main() -> None:
    require(OPERATION.is_file() and FAILURE.is_file(), "PRESERVED_OPERATION_OR_FAILURE_MISSING")
    operation_raw = OPERATION.read_bytes()
    operation = r.m.strict_json(operation_raw)
    require(hashlib.sha256(operation_raw).hexdigest()
            == "d85d0d85d7022e61b089fc696efba704d149be5c5b02c1329c01d5968e094a62",
            "CORRECTED_OPERATION_IDENTITY_CHANGED")
    require(operation.get("stage_id") == r.dispatch_guard.STAGES["resolve"]["stage_id"]
            and operation.get("attempt_id") == r.dispatch_guard.STAGES["resolve"]["attempt_id"]
            and operation.get("synthetic_only") is True
            and operation.get("historical_access") is False
            and operation.get("model_execution") is False
            and operation.get("operation_limits", {}).get("network") is False
            and operation.get("operation_limits", {}).get("model_execution") is False,
            "OPERATION_SCOPE_CHANGED")
    require(operation.get("chief_scope") == {
        "run_id": r.RUN, "actor_id": r.ACTOR, "resource_id": r.RESOURCE,
        "required_actions": ["bind_spec", "authorize_stage", "acquire_lease", "execute_local"]},
        "CHIEF_SCOPE_CHANGED")
    require(REGISTRATION.is_dir(), "PARTIAL_REGISTRATION_MISSING")
    r.dispatch_guard._no_reparse_components(REGISTRATION)
    expected_local = {"CHIEF-EXACT-SCOPE.json", "EXECUTION-SPEC.json"}
    actual_local = {path.name for path in REGISTRATION.iterdir()}
    require(actual_local == expected_local, "PARTIAL_REGISTRATION_CONTENTS_CHANGED")
    scope_path = REGISTRATION / "CHIEF-EXACT-SCOPE.json"
    execution_path = REGISTRATION / "EXECUTION-SPEC.json"
    require(scope_path.read_bytes() == operation_raw, "SCOPE_FILE_DIFFERS_FROM_CORRECTED_OPERATION")
    execution_identity = r.file_id(execution_path)
    require(execution_identity == {
        "path": str(execution_path.resolve(strict=True)),
        "bytes": 2719922,
        "sha256": "sha256:f9551f7aad058ee74ca2125972d943658ac1ce09a93fb4e1bb717175aa2a0f7b",
    }, "EXECUTION_SPEC_CHANGED_AFTER_REFUSAL")
    require(not (REGISTRATION / "WORKER-REQUEST.json").exists()
            and not (REGISTRATION / "GRANTS-AND-BINDINGS.json").exists()
            and not (REGISTRATION / "worker-receipts").exists()
            and not Path(operation["output_root"]).exists(), "STAGE_MAY_ALREADY_HAVE_STARTED")

    # The original registrar completed source/runtime validation before issuing
    # the exact grants. Recheck the frozen top-level identities before binding.
    source_map = {item["path"].casefold(): item for item in operation["source_files"]}
    for path in (r.SOURCE_CLOSURE, r.SOURCE_SNAPSHOT,
                 ENGINEERING / "register_stage.py",
                 ENGINEERING / "rp02_local_dispatch_guard_v1.py",
                 GOV / "rp02_projection_boundary_v2" / "stage_rust_v3.py"):
        identity = r.file_id(path)
        require(source_map.get(identity["path"].casefold()) == identity,
                "FROZEN_SOURCE_MEMBER_CHANGED")
    closure = r.m.strict_json(r.SOURCE_CLOSURE.read_bytes())
    require(operation["operation_limits"]["source_closure"]
            == r.file_id(r.SOURCE_CLOSURE)["sha256"]
            and operation["operation_limits"]["python_runtime_closure"]
            == r.file_id(r.PYTHON_RUNTIME_MANIFEST)["sha256"]
            and closure.get("schema") == "RP02_ROOT_SOURCE_CLOSURE_V2",
            "FROZEN_CLOSURE_BINDING_CHANGED")

    admin = r.m.KammiClient("http://127.0.0.1:8765",
                            (r.m.old.OP / "admin.secret").read_text().strip())
    status = r.m.settled_status(admin)
    require(status["flight_gate"] == "OPEN"
            and status["acceptance_identity"] == r.m.ACCEPTANCE
            and status["journal_head"] == status["projection_head"], "LIVE_ACCEPTANCE_CHANGED")
    require(status["active_lease_resources"] == [], "UNRELATED_OR_STALE_LEASE_PRESENT")
    r.dispatch_guard._no_reparse_components(CONTROL)
    r.dispatch_guard._no_reparse_components(TOKEN)
    token = TOKEN.read_text(encoding="ascii").strip()
    require(len(token) >= 32, "EXACT_ACTOR_CREDENTIAL_UNAVAILABLE")

    prefix = operation["request_prefix"]
    kind, actor_name = "rp02-synthetic-engineering-control", "chief-kammi"
    identities: dict[str, str] = {}
    for name, path in (("owner", ENGINEERING / "owner_scope.json"),
                       ("scope", scope_path)):
        response = admin.register_file(path, kind, actor_name, prefix + ":artifact:" + name)
        identities[name] = response["artifact_id"]

    # Exact local import avoids the HTTP body cap; the daemon rechecks the
    # ordinary-file type, declared byte count, and SHA-256 before registration.
    imported = admin.import_local_file(
        execution_path, expected_sha256=execution_identity["sha256"],
        expected_bytes=execution_identity["bytes"], kind=kind, actor=actor_name,
        request_id=prefix + ":artifact:execution")
    require(imported.get("artifact_id") == execution_identity["sha256"]
            and imported.get("byte_count") == execution_identity["bytes"],
            "LOCAL_IMPORT_IDENTITY_MISMATCH")
    identities["execution"] = imported["artifact_id"]
    issuer_path = ENGINEERING / "register_stage.py"
    recovery_identity = admin.register_file(
        Path(__file__).resolve(strict=True), kind, actor_name,
        prefix + ":artifact:issuer-recovery")
    identities["issuer"] = admin.register_file(
        issuer_path, kind, actor_name, prefix + ":artifact:issuer")["artifact_id"]
    identities["issuer_recovery"] = recovery_identity["artifact_id"]

    seal = admin.create_seal(list(identities.values()), [r.PARENT], actor_name,
                             prefix + ":spec-seal")
    actor = r.m.KammiClient(admin.base_url, token)
    for spec_kind, artifact_id in (("SCIENTIFIC", identities["scope"]),
                                   ("EXECUTION", identities["execution"])):
        actor.call("POST", "/v1/specs/bind", {
            "run_id": r.RUN, "stage_id": operation["stage_id"],
            "spec_kind": spec_kind, "artifact_id": artifact_id,
            "seal_root": seal["root"], "actor_id": r.ACTOR,
            "request_id": prefix + ":bind:" + spec_kind})
    actor.call("POST", f"/v1/seals/{seal['root']}/verify-for-run", {
        "run_id": r.RUN, "stage_id": operation["stage_id"],
        "actor_id": r.ACTOR, "request_id": prefix + ":verify"})
    expires = (datetime.now(timezone.utc) + timedelta(hours=2)).isoformat()
    auth = actor.authorization_request({
        "run_id": r.RUN, "stage_id": operation["stage_id"], "actor_id": r.ACTOR,
        "expires_utc": expires, "request_id": prefix + ":authorize"})
    require(auth["receipt"]["decision"] == "AUTHORIZED", "STAGE_AUTHORIZATION_REFUSED")
    lease = actor.acquire_lease({
        "resource_id": r.RESOURCE, "run_id": r.RUN, "stage_id": operation["stage_id"],
        "actor_id": r.ACTOR, "purpose": "rp02_synthetic_engineering",
        "ttl_seconds": 1800, "request_id": prefix + ":lease"})
    require(lease["receipt"]["decision"] == "GRANTED", "STAGE_LEASE_REFUSED")
    lease_receipt = lease["receipt"]
    worker_request = {
        "actor_id": r.ACTOR, "run_id": r.RUN, "stage_id": operation["stage_id"],
        "authorization_id": auth["event_id"], "resource_id": r.RESOURCE,
        "lease_id": lease_receipt["lease_id"],
        "fencing_token": lease_receipt["fencing_token"],
        "attempt_id": operation["attempt_id"], "request_id": prefix + ":execute"}
    save_create(REGISTRATION / "WORKER-REQUEST.json", worker_request)
    grants = {action: {"grant_id": prefix + "-" + action,
                       "status": "ISSUED_BEFORE_PRESERVED_413_REFUSAL"}
              for action in ("bind_spec", "authorize_stage", "acquire_lease", "execute_local")}
    save_create(REGISTRATION / "GRANTS-AND-BINDINGS.json", {
        "grants": grants, "authorization": auth, "lease": lease,
        "spec_seal": seal, "artifacts": identities,
        "library_acceptance": status["acceptance_identity"],
        "historical_access": False, "model_execution": False,
        "partial_registration_failure": "sha256:c008bd3b0ea72b95ea0d0417733f5442b13334b9caab385b8ff20e9850f48c7a"})
    print(json.dumps({"stage": operation["stage_id"],
                      "status": "SYNTHETIC_STAGE_AUTHORIZED",
                      "spec_seal": seal["root"],
                      "authorization": auth["event_id"],
                      "lease_id": lease_receipt["lease_id"],
                      "execution_spec_artifact": identities["execution"],
                      "execution_spec_bytes": execution_identity["bytes"],
                      "execution_spec_transport": "hash-checked local import",
                      "historical_access": False, "model_execution": False}, sort_keys=True))


if __name__ == "__main__":
    main()
