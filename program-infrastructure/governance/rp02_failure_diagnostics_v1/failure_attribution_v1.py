"""Read-only, bounded attribution over the preserved RP02 v11 receipts."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
INBOX = REPO / "program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2"
REG = INBOX / "rust-v3-fixture-v11"
RUNNER = REPO / "program-infrastructure/governance/rp02_projection_test_stage_v1/boundary_stage_v11.py"
OP = INBOX / "FIXTURES-OPERATION-v11.json"
PIN = INBOX / "FIXTURES-OPERATION-PIN-v11.json"
OUTPUT_ROOT = Path(r"C:\rp02-v3-fixture-evidence-20261021-v11")
FIXTURE_ROOT = Path(r"C:\rp02-v3-fixtures-20261021-v11")
MAX_BYTES = 3_000_000
GENERIC_REFUSAL = b"BOUNDARY_STAGE_REFUSED\r\n"
ALLOWED_CODES = {"RESOURCE_SETUP", "WORKSPACE_SETUP", "WORKER_POLICY",
                 "FIXTURE_SETUP", "OUTPUT_COMMIT", "UNKNOWN"}


def _no_reparse(path: Path) -> None:
    absolute = path.absolute()
    current = Path(absolute.anchor)
    for part in absolute.parts[1:]:
        current /= part
        try:
            info = current.lstat()
        except FileNotFoundError:
            break
        if current.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
            raise RuntimeError("INPUT_REPARSE_REFUSED")


def _identity(path: Path) -> dict:
    _no_reparse(path)
    absolute = path.absolute()
    resolved = absolute.resolve(strict=True)
    if resolved != absolute:
        raise RuntimeError("INPUT_ALIAS_REFUSED")
    with resolved.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"bytes": resolved.stat().st_size, "sha256": "sha256:" + digest}


def _read(path: Path, limit: int = MAX_BYTES) -> bytes:
    _no_reparse(path)
    size = path.stat().st_size
    if size > limit:
        raise RuntimeError("INPUT_SIZE_LIMIT")
    raw = path.read_bytes()
    if len(raw) != size:
        raise RuntimeError("INPUT_CHANGED_DURING_READ")
    return raw


def _strict_json(raw: bytes):
    def pairs(items):
        result = {}
        for key, value in items:
            if key in result:
                raise RuntimeError("DUPLICATE_JSON_KEY")
            result[key] = value
        return result
    return json.loads(raw, object_pairs_hook=pairs,
                      parse_constant=lambda _: (_ for _ in ()).throw(RuntimeError("NONFINITE_JSON")))


def classify_observation(reported_code: object) -> str:
    """Accept an explicit enum only; never infer a failure stage from symptoms."""
    if type(reported_code) is str and reported_code in ALLOWED_CODES:
        return reported_code
    return "UNKNOWN"


def _self_test() -> dict:
    cases = (
        ("RESOURCE_SETUP", "RESOURCE_SETUP"),
        ("WORKSPACE_SETUP", "WORKSPACE_SETUP"),
        ("WORKER_POLICY", "WORKER_POLICY"),
        ("FIXTURE_SETUP", "FIXTURE_SETUP"),
        ("OUTPUT_COMMIT", "OUTPUT_COMMIT"),
        (None, "UNKNOWN"),
        ("worker_policy", "UNKNOWN"),
        ("SECRET_ROW synthetic-canary", "UNKNOWN"),
        ({"code": "RESOURCE_SETUP"}, "UNKNOWN"),
    )
    if any(classify_observation(value) != expected for value, expected in cases):
        raise RuntimeError("DIAGNOSTIC_SELF_TEST_FAILED")
    if any(expected not in ALLOWED_CODES for _, expected in cases):
        raise RuntimeError("DIAGNOSTIC_CODE_ALLOWLIST_FAILED")
    return {"case_count": len(cases), "status": "PASS", "raw_inputs_used": False}


def diagnose() -> dict:
    self_test = _self_test()
    op_raw = _read(OP)
    op = _strict_json(op_raw)
    pin = _strict_json(_read(PIN))
    op_identity = {"path": str(OP), **_identity(OP)}
    if (pin != {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                "operation": str(OP), "bytes": op_identity["bytes"], "sha256": op_identity["sha256"]}
            or op.get("stage_id") != "RP02_SYNTHETIC_RUST_V3_FIXTURE_V11"
            or op.get("attempt_id") != "rp02.synthetic.rust-v3-fixture.v11"
            or op.get("synthetic_only") is not True
            or op.get("historical_access") is not False
            or op.get("model_execution") is not False):
        raise RuntimeError("V11_OPERATION_BINDING_MISMATCH")

    result_path = REG / "worker-receipts/RESULT.json"
    finish_path = REG / "worker-receipts/FINISH.json"
    release_path = REG / "worker-receipts/RELEASE.json"
    stdout_path = REG / "worker-receipts/stdout.log"
    stderr_path = REG / "worker-receipts/stderr.log"
    supervisor_path = REG / "supervisor.stdout.log"
    grants_path = REG / "GRANTS-AND-BINDINGS.json"
    source_paths = (result_path, finish_path, release_path, stdout_path, stderr_path,
                    supervisor_path, grants_path, RUNNER)
    ids = {path.name + ("." + path.parent.name if path.parent.name == "worker-receipts" else ""):
           _identity(path) for path in source_paths}

    result = _strict_json(_read(result_path))
    finish = _strict_json(_read(finish_path))
    release = _strict_json(_read(release_path))
    grants = _strict_json(_read(grants_path))
    supervisor = _strict_json(_read(supervisor_path))
    stdout = _read(stdout_path, 65_536)
    stderr = _read(stderr_path, 65_536)
    authorization = grants.get("authorization", {}).get("receipt", {})
    lease = grants.get("lease", {}).get("receipt", {})
    invoked = (type(result.get("pid_diagnostic_only")) is int
               and result.get("stop_reason") == "RuntimeError: local process exited nonzero"
               and supervisor.get("status") == "STOPPED")
    outputs = result.get("outputs")
    generic = stderr == GENERIC_REFUSAL and stdout == b""
    code = classify_observation(result.get("diagnostic_code"))

    runner_text = _read(RUNNER).decode("utf-8", errors="strict")
    handler_line = next((index for index, line in enumerate(runner_text.splitlines(), 1)
                         if line.strip() == "except Exception:"), None)
    generic_handler_present = (handler_line is not None
                               and 'sys.stderr.write("BOUNDARY_STAGE_REFUSED\\n")' in runner_text)
    if not generic_handler_present:
        raise RuntimeError("V11_REFUSAL_HANDLER_BINDING_MISMATCH")

    output_absent = not OUTPUT_ROOT.exists() and not FIXTURE_ROOT.exists()
    if (result.get("stage_id") != "RP02_SYNTHETIC_RUST_V3_FIXTURE_V11"
            or result.get("attempt_id") != "rp02.synthetic.rust-v3-fixture.v11"
            or result.get("status") != "STOPPED"
            or result.get("exit_code") != 2
            or finish.get("outcome") != "STOPPED"
            or not isinstance(release, dict)
            or result.get("outputs") != {}
            or not output_absent
            or not invoked or not generic):
        raise RuntimeError("V11_RECEIPT_STATE_UNEXPECTED")

    return {
        "schema": "RP02_V11_FAILURE_ATTRIBUTION_V1",
        "status": "REVIEW_COMPLETE_CAUSE_UNRESOLVED",
        "v11_operation_sha256": op_identity["sha256"],
        "v11_attempt_id": result["attempt_id"],
        "observed": {
            "authorization_recorded": authorization.get("decision") == "AUTHORIZED",
            "lease_recorded": lease.get("decision") == "GRANTED",
            "local_worker_invoked": invoked,
            "worker_exit_code": result["exit_code"],
            "generic_refusal_only": generic,
            "registered_output_count": len(outputs),
            "output_and_fixture_roots_absent": output_absent,
            "catch_all_redaction_handler_present": generic_handler_present,
            "handler_source_line": handler_line,
        },
        "attribution": {
            "code": code,
            "internal_cause": "UNKNOWN",
            "reason": "v11_collapses_all_worker_exceptions_to_one_fixed_refusal",
            "raw_exception_text_available": False,
            "security_audit_pass": False,
        },
        "diagnostic_self_test": self_test,
        "evidence_identities": ids,
        "historical_access": False,
        "model_execution": False,
    }

