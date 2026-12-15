"""Create-only output wrapper for the read-only v11 receipt attribution."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
from pathlib import Path
import sys

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261022/rp02-v11-failure-diagnostics-v1"
HERE = GOV / "rp02_projection_test_stage_v1"
DISPATCH = HERE / "dispatch_guard_v21.py"
DIAGNOSTIC = GOV / "rp02_failure_diagnostics_v1/failure_attribution_v1.py"
CONTRACT = GOV / "rp02_failure_diagnostics_v1/diagnostic_contract_v1.json"
RUNTIME_BINDING = GOV / "rp02_projection_boundary_v2/python_runtime_binding_v4.py"


def load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path.resolve(strict=True))
    if spec is None or spec.loader is None:
        raise RuntimeError("MODULE_UNAVAILABLE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def no_reparse(path: Path) -> None:
    current = Path(path.absolute().anchor)
    for part in path.absolute().parts[1:]:
        current /= part
        try:
            info = current.lstat()
        except FileNotFoundError:
            break
        if current.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
            raise RuntimeError("PATH_REPARSE_REFUSED")


def canonical(value) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"),
                      ensure_ascii=False, allow_nan=False).encode("utf-8")


def write_new(path: Path, raw: bytes) -> None:
    no_reparse(path.parent)
    with path.open("xb") as stream:
        stream.write(raw)
        stream.flush()
        os.fsync(stream.fileno())


def identity(path: Path) -> dict:
    no_reparse(path)
    raw = path.read_bytes()
    return {"name": path.name, "bytes": len(raw),
            "sha256": "sha256:" + hashlib.sha256(raw).hexdigest()}


def main() -> int:
    if len(sys.argv) != 3 or sys.argv[1] != "diagnose":
        raise RuntimeError("ARGUMENT_SCOPE")
    registration = Path(sys.argv[2])
    runtime = load("rp02_failure_runtime_binding_v4", RUNTIME_BINDING)
    runtime.verify_current_runtime()
    dispatch = load("rp02_dispatch_guard_v21", DISPATCH)
    dispatch.verify_dispatch("diagnose", str(registration), Path(__file__))
    no_reparse(registration)
    scope = dispatch._BASE._strict_json((registration / "CHIEF-EXACT-SCOPE.json").read_bytes())
    binding = dispatch.STAGES["diagnose"]
    if (scope.get("stage_id") != binding["stage_id"]
            or scope.get("attempt_id") != binding["attempt_id"]
            or scope.get("output_root") != str(binding["output_root"])
            or scope.get("expected_outputs") != dispatch.expected_outputs("diagnose")
            or scope.get("synthetic_only") is not True
            or scope.get("historical_access") is not False
            or scope.get("model_execution") is not False):
        raise RuntimeError("CHIEF_SCOPE_MISMATCH")
    output = binding["output_root"]
    no_reparse(output)
    output.mkdir(parents=False, exist_ok=False)
    no_reparse(output)
    diagnostic = load("rp02_failure_attribution_v1", DIAGNOSTIC)
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if (contract.get("schema") != "RP02_BOUNDED_FAILURE_DIAGNOSTIC_CONTRACT_V1"
            or contract.get("rules", {}).get("unknown_or_unparseable_failure_maps_to") != "UNKNOWN"):
        raise RuntimeError("DIAGNOSTIC_CONTRACT_MISMATCH")
    receipt = diagnostic.diagnose()
    receipt["diagnostic_contract_sha256"] = identity(CONTRACT)["sha256"]
    receipt["diagnostic_runner_sha256"] = identity(Path(__file__))["sha256"]
    receipt["dispatch_sha256"] = identity(DISPATCH)["sha256"]
    receipt_raw = canonical(receipt)
    write_new(output / "ATTRIBUTION-RECEIPT.json", receipt_raw)
    members = [identity(output / "ATTRIBUTION-RECEIPT.json")]
    inventory = {"schema": "RP02_FAILURE_DIAGNOSTIC_FILE_INVENTORY_V1",
                 "inventory_excludes_self": True, "files": members}
    write_new(output / "FILE-INVENTORY.json", canonical(inventory))
    actual = {path.name for path in output.iterdir() if path.is_file()}
    if actual != set(dispatch.expected_outputs("diagnose")):
        raise RuntimeError("OUTPUT_INVENTORY_MISMATCH")
    print(json.dumps({"status": "ATTRIBUTION_COMPLETE", "code": receipt["attribution"]["code"],
                      "historical_access": False, "model_execution": False}, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except SystemExit:
        raise
    except Exception:
        sys.stderr.write("FAILURE_DIAGNOSTIC_REFUSED\n")
        raise SystemExit(2)
