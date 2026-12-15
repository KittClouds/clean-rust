"""Chief-only metadata binding preparation; does not launch the diagnostic."""
from pathlib import Path
import hashlib
import json
import re
import sys

sys.dont_write_bytecode = True
REPO = Path(r"C:\code land\clean-rust")
HERE = Path(__file__).resolve().parent
INBOX = REPO / "program-infrastructure/governance/inbox/20261020/rp02-projection-completion-v1"
OLD = REPO / "program-infrastructure/governance/inbox/20261020/rp02-projection-engineering-v1"
SETUP = Path(r"C:\rp02-setup-evidence-20261020-v2\SETUP-RECEIPT.json")
COLLECTOR = Path(r"C:\rp02-synthetic-20261020-v2\bin\collector.exe")
PYTHON = REPO / "program-infrastructure/kammi-ledger/.venv/Scripts/python.exe"


def raw_id(raw: bytes) -> str:
    return "sha256:" + hashlib.sha256(raw).hexdigest()


def canonical(obj: dict) -> bytes:
    return json.dumps(obj, sort_keys=True, separators=(",", ":")).encode()


def save(path: Path, value: dict) -> str:
    data = canonical(value)
    with path.open("xb") as stream:
        stream.write(data)
    return raw_id(data)


def main() -> None:
    INBOX.mkdir(exist_ok=True)
    original = json.loads((OLD / "EXERCISE-OPERATION-v3.json").read_bytes())
    setup_raw = SETUP.read_bytes()
    assert raw_id(setup_raw) == "sha256:b578aa3becb60ff037f1af71424cea4b66dbb69082696da9cf5ba1d8f5a07dc0"
    setup = json.loads(setup_raw)
    binary = next(item for item in setup["objects"] if item["slot"] == "bin/collector.exe")
    broker = re.search(r"O:(S-[0-9-]+)G:", binary["acl"]).group(1)
    script = HERE / "token_diagnostic_v1.py"
    binding = {
        "schema": "RP02_TOKEN_DIAGNOSTIC_BINDING_V1",
        "script_sha256": raw_id(script.read_bytes()),
        "setup_receipt_sha256": raw_id(setup_raw),
        "collector_sha256": binary["sha256"], "collector_bytes": binary["bytes"],
        "collector_appcontainer_sid": next(p["sid"] for p in setup["principals"] if p["role"] == "collector"),
        "broker_user_sid": broker,
    }
    binding_path = INBOX / "TOKEN-DIAGNOSTIC-BINDING-v1.json"
    binding_id = save(binding_path, binding)
    # Exact public host/runtime closure; no private root contents or signing slot.
    sources = {Path(p) for p in original["source_files"] if (
        str(p).lower().startswith(str(Path(sys.base_prefix)).lower() + "\\")
        or "\\kammi-ledger\\ledgerd\\" in str(p)
        or str(p).lower().startswith("c:\\windows\\system32\\")
    )}
    lib = Path(sys.base_prefix) / "Lib"
    for p in lib.rglob("*.py"):
        if "site-packages" not in p.parts and "__pycache__" not in p.parts:
            assert not p.is_symlink() and not (p.lstat().st_file_attributes & 0x400)
            sources.add(p)
    for name in ("python.exe", "python313.dll", "python3.dll"):
        p = Path(sys.base_prefix) / name
        if p.is_file():
            sources.add(p)
    sources.update(p for p in HERE.iterdir() if p.suffix in {".py", ".json"})
    sources.update({binding_path, SETUP, COLLECTOR, PYTHON, PYTHON.parent.parent / "pyvenv.cfg"})
    sources.update(Path(p) for p in [
        str(REPO / "program-infrastructure/governance/rp02_projection_engineering_v1/register_stage.py"),
        str(REPO / "program-infrastructure/governance/rp02_projection_engineering_v1/execute_stage.py"),
        str(REPO / "program-infrastructure/governance/reconcile_e4_scoring_authority_v2.py"),
    ])
    for p in sources:
        assert p.is_file() and not p.is_symlink()
        assert "\\rp02-synthetic-20261020-v2\\private\\" not in str(p).lower()
    operation = {
        "schema": "RP02_CHIEF_EXACT_SYNTHETIC_OPERATION_V1",
        "synthetic_only": True, "historical_access": False,
        "stage_id": "RP02_SYNTHETIC_TOKEN_DIAGNOSTIC_V1",
        "attempt_id": "rp02.synthetic.token-diagnostic.v1",
        "request_prefix": "chief-rp02-token-diagnostic-20261020-v1",
        "registration_root": str(INBOX / "token-diagnostic-v1"),
        "output_root": r"C:\rp02-token-diagnostic-20261020-v1",
        "command": [str(PYTHON), "-B", str(script), str(binding_path), binding_id],
        "cwd": str(REPO / "program-infrastructure"),
        "expected_outputs": ["REPORT.json", "RUN-RECEIPT.json", "FILE-INVENTORY.json"],
        "timeout_seconds": 120, "max_output_bytes": 262144,
        "scope": "One suspended-only synthetic collector token diagnostic. No ResumeThread, role work, debug continuation, raw source/fixture/key reads, or arbitrary target. Same LPAC attributes, process DACL and bounded child job. Independent numeric/boolean queries, confirmed exact owned termination, create-only bounded evidence. Owner bundle artifact sha256:b8dae24a0a7c020a2037540936ffb0f28333162e0c7e247553ed300e42214d4a.",
        "source_files": sorted(map(str, sources)),
        "operation_limits": {"child_never_resumed": True, "max_children": 1,
            "memory_bytes": 134217728, "cpu_rate": 2000, "cpu_seconds": 5,
            "wall_ms": 15000, "network": False, "model_execution": False,
            "signing_keys": False, "historical_access": False},
    }
    identity = save(INBOX / "TOKEN-DIAGNOSTIC-OPERATION-v1.json", operation)
    print(json.dumps({"operation": identity, "binding": binding_id, "source_files": len(sources)}))


if __name__ == "__main__":
    main()
