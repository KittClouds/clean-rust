"""Create-only preparation for a read-only diagnosis of preserved v11 receipts."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261022/rp02-v11-failure-diagnostics-v1"
V11 = GOV / "inbox/20261021/rp02-projection-boundary-v2"
STAGE = GOV / "rp02_projection_test_stage_v1"
DIAG = GOV / "rp02_failure_diagnostics_v1"
OP_IN = V11 / "FIXTURES-OPERATION-v11.json"
PIN_IN = V11 / "FIXTURES-OPERATION-PIN-v11.json"
V11_REG = V11 / "rust-v3-fixture-v11"
OP = INBOX / "FAILURE-ATTRIBUTION-OPERATION-v1.json"
PIN = INBOX / "FAILURE-ATTRIBUTION-OPERATION-PIN-v1.json"
REG = INBOX / "failure-diagnostic-v1"
OUT = Path(r"C:\rp02-v11-failure-attribution-20261022-v1")
RUN = "chief.rp02.v11-failure-diagnostic.v1"
ACTOR = "chief-rp02-failure-diagnostic-v1"
RESOURCE = "cpu.library.local.rp02-diagnostic.v1"
PYTHON_EXE = Path(r"C:\code land\clean-rust\program-infrastructure\kammi-ledger\.venv\Scripts\python.exe")
PREFIX = "chief-rp02-failure-diagnostic-20261022-v1"
STAGE_ID = "RP02_SYNTHETIC_FAILURE_DIAGNOSTIC_V1"
ATTEMPT = "rp02.synthetic.failure-diagnostic.v1"
MODE = "diagnose"

IMPLEMENTATION = (
    STAGE / "dispatch_guard_v21.py",
    STAGE / "failure_attribution_stage_v1.py",
    DIAG / "failure_attribution_v1.py",
    DIAG / "diagnostic_contract_v1.json",
    INBOX / "prepare_failure_attribution_v1.py",
    INBOX / "register_failure_attribution_v1.py",
)
V11_EVIDENCE = (
    OP_IN, PIN_IN,
    V11_REG / "CHIEF-EXACT-SCOPE.json", V11_REG / "EXECUTION-SPEC.json",
    V11_REG / "GRANTS-AND-BINDINGS.json", V11_REG / "WORKER-REQUEST.json",
    V11_REG / "supervisor.stdout.log", V11_REG / "supervisor.stderr.log",
    V11_REG / "worker-receipts/RESULT.json", V11_REG / "worker-receipts/FINISH.json",
    V11_REG / "worker-receipts/RELEASE.json", V11_REG / "worker-receipts/stdout.log",
    V11_REG / "worker-receipts/stderr.log",
    STAGE / "boundary_stage_v11.py",
)


def canonical(value) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"),
                      ensure_ascii=False, allow_nan=False).encode("utf-8")


def file_id(path: Path) -> dict:
    original = path.absolute()
    info = original.lstat()
    if original.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
        raise RuntimeError("SOURCE_REPARSE_REFUSED")
    resolved = original.resolve(strict=True)
    if resolved != original:
        raise RuntimeError("SOURCE_ALIAS_REFUSED")
    with resolved.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(resolved), "bytes": resolved.stat().st_size,
            "sha256": "sha256:" + digest}


def write_new(path: Path, payload: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as stream:
        stream.write(payload)
        stream.flush()
        os.fsync(stream.fileno())


def main() -> None:
    if any(path.exists() or path.is_symlink() for path in (OP, PIN, REG, OUT)):
        raise RuntimeError("CREATE_ONLY_SLOT_NOT_ABSENT")
    prior = json.loads(OP_IN.read_text(encoding="utf-8"))
    old_identity = file_id(OP_IN)
    old_pin = json.loads(PIN_IN.read_text(encoding="utf-8"))
    if (old_pin.get("sha256") != old_identity["sha256"]
            or old_identity["sha256"] != "sha256:6a96948fa621e4a8dae2cd1fa54b45cef46d99e9b47fb7db6c359cd3107c7e88"
            or prior.get("attempt_id") != "rp02.synthetic.rust-v3-fixture.v11"):
        raise RuntimeError("V11_OPERATION_IDENTITY_MISMATCH")

    v11_ids = [file_id(path) for path in V11_EVIDENCE]
    implementation_ids = [file_id(path) for path in IMPLEMENTATION]
    new = dict(prior)
    new.update({
        "stage_id": STAGE_ID,
        "attempt_id": ATTEMPT,
        "request_prefix": PREFIX,
        "registration_root": str(REG),
        "output_root": str(OUT),
        "command": [str(PYTHON_EXE), "-I", "-S", "-B", "-X",
                    "pycache_prefix=" + str(PYTHON_EXE),
                    str(STAGE / "failure_attribution_stage_v1.py"), MODE, str(REG)],
        "expected_outputs": ["ATTRIBUTION-RECEIPT.json", "FILE-INVENTORY.json"],
        "chief_scope": {"run_id": RUN, "actor_id": ACTOR, "resource_id": RESOURCE,
                        "required_actions": ["bind_spec", "authorize_stage", "acquire_lease", "execute_local"]},
        "scope": "RP02_V11_EXISTING_RECEIPTS_ONLY_FAILURE_ATTRIBUTION_V1",
        "synthetic_only": True,
        "historical_access": False,
        "model_execution": False,
        "max_output_bytes": 65_536,
        "timeout_seconds": 120,
    })
    new["operation_limits"] = dict(prior["operation_limits"])
    new["operation_limits"].update({
        "stage_mode": MODE,
        "role_launches": False,
        "historical_access": False,
        "model_execution": False,
        "diagnostic_contract_sha256": file_id(DIAG / "diagnostic_contract_v1.json")["sha256"],
        "implementation_source_identities": implementation_ids,
        "v11_receipt_and_source_identities": v11_ids,
        "diagnostic_behavior": "read-existing-v11-receipts-only; no-v11-reexecution; no-fixture-generation",
    })
    source_set = set(prior["source_files"])
    source_set.update(row["path"] for row in (*implementation_ids, *v11_ids))
    new["source_files"] = sorted(source_set, key=str.casefold)
    payload = canonical(new)
    opid = {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": MODE,
            "operation": str(OP), "bytes": len(payload),
            "sha256": "sha256:" + hashlib.sha256(payload).hexdigest()}
    write_new(OP, payload)
    write_new(PIN, canonical(opid))
    print(json.dumps({"status": "DIAGNOSTIC_OPERATION_PREPARED",
                      "operation_sha256": opid["sha256"],
                      "v11_evidence_count": len(v11_ids),
                      "implementation_count": len(implementation_ids),
                      "source_count": len(new["source_files"]),
                      "historical_access": False, "model_execution": False}, sort_keys=True))


if __name__ == "__main__":
    main()
