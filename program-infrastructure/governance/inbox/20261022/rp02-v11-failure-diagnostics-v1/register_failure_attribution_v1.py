"""Preflight or issue the exact Chief grant for the v11 receipt-only diagnosis."""
from __future__ import annotations

import importlib.util
import json
import sys
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261022/rp02-v11-failure-diagnostics-v1"
STAGE = GOV / "rp02_projection_test_stage_v1"
ENGINEERING = GOV / "rp02_projection_engineering_v1"
OP = INBOX / "FAILURE-ATTRIBUTION-OPERATION-v1.json"
PIN = INBOX / "FAILURE-ATTRIBUTION-OPERATION-PIN-v1.json"
MODE = "diagnose"
RUN = "chief.rp02.v11-failure-diagnostic.v1"
ACTOR = "chief-rp02-failure-diagnostic-v1"
RESOURCE = "cpu.library.local.rp02-diagnostic.v1"
CONTROL = Path.home() / ".codex/rp02-failure-diagnostic-control-v1"
TOKEN = CONTROL / "diagnostic.actor.secret"


def load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path.resolve(strict=True))
    if spec is None or spec.loader is None:
        raise RuntimeError("MODULE_UNAVAILABLE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


dispatch = load("rp02_dispatch_guard_v21_register", STAGE / "dispatch_guard_v21.py")
sys.path.insert(0, str(ENGINEERING))
import register_stage as registrar  # noqa: E402

registrar.dispatch_guard = dispatch
registrar.RUN = RUN
registrar.ACTOR = ACTOR
registrar.RESOURCE = RESOURCE
registrar.CONTROL = CONTROL
registrar.TOKEN = TOKEN
registrar.SOURCE_CLOSURE = dispatch.SOURCE_CLOSURE
registrar.SOURCE_SNAPSHOT = dispatch.SOURCE_SNAPSHOT
registrar.SOURCE_ROOTS = dispatch.SOURCE_ROOTS
registrar.BOUNDARY_INBOX = INBOX
registrar.PYTHON_RUNTIME_MANIFEST = (GOV / "inbox/20261021/rp02-projection-boundary-v2"
                                     / "PYTHON-RUNTIME-CLOSURE-v4.json")
registrar.RUNTIME_PLAN = (GOV / "inbox/20261021/rp02-projection-boundary-v2"
                          / "RUNTIME-PLAN-v3.json")
registrar.BOUNDARY_BUILD = Path(r"C:\rp02-v3-build-evidence-20261021-v4")
registrar.BUILD_DEPENDENCY = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3\DEPENDENCY-CLOSURE.json")
registrar.BOUNDARY_FIXTURE_EVIDENCE = Path(r"C:\rp02-v3-fixture-evidence-20261021-v11")
registrar.BOUNDARY_FIXTURES = Path(r"C:\rp02-v3-fixtures-20261021-v11")
registrar.BOUNDARY_SETUP = Path(r"C:\rp02-v3-boundary-setup-evidence-20261021-v11")


def require(ok: bool, code: str) -> None:
    registrar.m.require(ok, code)


def configure() -> tuple[dict, list[dict]]:
    operation_raw = OP.read_bytes()
    operation = registrar.m.strict_json(operation_raw)
    operation_identity = registrar.file_id(OP)
    pin = registrar.m.strict_json(PIN.read_bytes())
    binding = dispatch.STAGES[MODE]
    require(registrar.m.canonical(operation) == operation_raw, "OPERATION_NOT_CANONICAL")
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": MODE,
                    "operation": str(OP), "bytes": operation_identity["bytes"],
                    "sha256": operation_identity["sha256"]}, "OPERATION_PIN_MISMATCH")
    require(operation.get("stage_id") == binding["stage_id"]
            and operation.get("attempt_id") == binding["attempt_id"]
            and operation.get("request_prefix") == binding["request_prefix"]
            and operation.get("registration_root") == str(binding["registration_root"])
            and operation.get("output_root") == str(binding["output_root"])
            and operation.get("expected_outputs") == dispatch.expected_outputs(MODE),
            "EXACT_OPERATION_SCOPE")
    require(operation.get("synthetic_only") is True
            and operation.get("historical_access") is False
            and operation.get("model_execution") is False,
            "OPERATION_AUTHORITY_BOUNDARY")
    sources = [registrar.file_id(Path(value)) for value in operation["source_files"]]
    require(len({row["path"].casefold() for row in sources}) == len(sources),
            "SOURCE_IDENTITY_DUPLICATE")
    source_map = {row["path"].casefold(): row for row in sources}
    expected_implementation = [registrar.file_id(path) for path in (
        STAGE / "dispatch_guard_v21.py", STAGE / "failure_attribution_stage_v1.py",
        GOV / "rp02_failure_diagnostics_v1/failure_attribution_v1.py",
        GOV / "rp02_failure_diagnostics_v1/diagnostic_contract_v1.json",
        INBOX / "prepare_failure_attribution_v1.py", INBOX / "register_failure_attribution_v1.py")]
    expected_inputs = [registrar.file_id(path) for path in (
        GOV / "inbox/20261021/rp02-projection-boundary-v2/FIXTURES-OPERATION-v11.json",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/FIXTURES-OPERATION-PIN-v11.json",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/CHIEF-EXACT-SCOPE.json",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/EXECUTION-SPEC.json",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/GRANTS-AND-BINDINGS.json",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/WORKER-REQUEST.json",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/supervisor.stdout.log",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/supervisor.stderr.log",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/worker-receipts/RESULT.json",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/worker-receipts/FINISH.json",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/worker-receipts/RELEASE.json",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/worker-receipts/stdout.log",
        GOV / "inbox/20261021/rp02-projection-boundary-v2/rust-v3-fixture-v11/worker-receipts/stderr.log",
        STAGE / "boundary_stage_v11.py")]
    limits = operation.get("operation_limits", {})
    require(limits.get("implementation_source_identities") == expected_implementation
            and limits.get("v11_receipt_and_source_identities") == expected_inputs,
            "DIAGNOSTIC_SOURCE_BINDINGS_MISMATCH")
    for row in (*expected_implementation, *expected_inputs):
        require(source_map.get(row["path"].casefold()) == row, "DIAGNOSTIC_SOURCE_NOT_REGISTERED")
    require(limits.get("diagnostic_contract_sha256") == expected_implementation[3]["sha256"],
            "DIAGNOSTIC_CONTRACT_BINDING")
    require(not Path(operation["registration_root"]).exists()
            and not Path(operation["output_root"]).exists(), "CREATE_ONLY_SLOT_EXISTS")
    registrar.validate_source_closure(operation, sources)
    registrar.validate_python_runtime_binding(operation, sources)
    registrar.validate_build_predecessor(operation, sources)
    status = registrar.m.settled_status(registrar.m.KammiClient(
        "http://127.0.0.1:8765", (registrar.m.old.OP / "admin.secret").read_text().strip()))
    require(status["flight_gate"] == "OPEN"
            and status["acceptance_identity"] == registrar.m.ACCEPTANCE
            and status["journal_head"] == status["projection_head"]
            and status["active_lease_resources"] == [], "LIVE_ACCEPTANCE_NOT_SETTLED")
    return operation, sources


def main() -> None:
    if len(sys.argv) != 2 or sys.argv[1] not in {"--check-only", "--authorize"}:
        raise RuntimeError("EXPLICIT_MODE_REQUIRED")
    operation, _sources = configure()
    if sys.argv[1] == "--check-only":
        print(json.dumps({"status": "DIAGNOSTIC_PREFLIGHT_PASS",
                          "operation_sha256": registrar.file_id(OP)["sha256"],
                          "stage_id": operation["stage_id"],
                          "attempt_id": operation["attempt_id"],
                          "source_count": len(operation["source_files"]),
                          "historical_access": False, "model_execution": False}, sort_keys=True))
        return
    sys.argv = [str(ENGINEERING / "register_stage.py"), "--operation", str(OP)]
    registrar.main()


if __name__ == "__main__":
    try:
        main()
    except Exception:
        # Never expose input-derived exception text in a preflight record.
        sys.stderr.write(json.dumps({"status": "DIAGNOSTIC_REGISTRATION_REFUSED",
                                     "error": "PREFLIGHT_OR_REGISTRATION_REFUSED"}) + "\n")
        raise SystemExit(2)
