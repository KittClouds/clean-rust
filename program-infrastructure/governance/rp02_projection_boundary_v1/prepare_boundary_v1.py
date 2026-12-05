"""Create-only exact bindings for synthetic V2 setup and role-exercise stages."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261020/rp02-projection-boundary-v1"
CONTROL = REPO / "program-infrastructure/governance/rp02_projection_boundary_v1"
V2_CLOSURE = INBOX.parent / "rp02-projection-completion-v1/RUST-V2-SOURCE-CLOSURE-v1.json"
V2_SNAPSHOT = INBOX.parent / "rp02-projection-completion-v1/RUST-V2-SOURCE-SNAPSHOT-v1.zip"
V2_DEPS = Path(r"C:\rp02-v2-resolve-evidence-20261020-v1\DEPENDENCY-CLOSURE.json")
V2_BUILD = Path(r"C:\rp02-v2-build-evidence-20261020-v1")
V2_FIXTURE_EVIDENCE = Path(r"C:\rp02-v2-fixture-evidence-20261020-v1")
FIXTURES = Path(r"C:\rp02-v2-fixtures-20261020-v1")
ROOT = Path(r"C:\rp02-synthetic-20261020-v3")
SETUP_OUT = Path(r"C:\rp02-v2-boundary-setup-evidence-20261021-v1")
EXERCISE_OUT = Path(r"C:\rp02-v2-boundary-exercise-evidence-20261021-v1")
RUNNER = CONTROL / "boundary_runner_v5.py"
BASE_OP = (GOV / "inbox/20261020/rp02-projection-completion-v1/LPAC-ACCESSCHECK-OPERATION-v2.json")
SOURCE_SCOPE = "sha256:12a563fc0b6fef02033c2605eddb7e58706d8d2f856a656c0b7e8e6a7b264baa"


def digest(path: Path) -> dict:
    h = hashlib.sha256()
    size = 0
    with path.open("rb") as f:
        while chunk := f.read(1024 * 1024):
            h.update(chunk)
            size += len(chunk)
    return {"path": str(path.resolve()), "bytes": size, "sha256": "sha256:" + h.hexdigest()}


def save(path: Path, obj: dict) -> None:
    raw = json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("utf-8")
    with path.open("xb") as f:
        f.write(raw)


def files(root: Path) -> list[Path]:
    return sorted((p for p in root.rglob("*") if p.is_file()), key=lambda p: str(p).casefold())


def outputs(mode: str) -> list[str]:
    common = ["boundary.stdout.txt", "boundary.stderr.txt", "RUN-RECEIPT.json", "FILE-INVENTORY.json"]
    if mode == "setup":
        return common + ["SETUP-RECEIPT.json", "RUNTIME-ALLOWLIST.json", "RUNTIME-CANDIDATE-STATUS.json"]
    return common + ["EXECUTION-RECEIPT.json", "CANDIDATE-SIGNER-ACL.json", "CANDIDATE-VERIFIER-ACL.json",
                     "PREPUBLICATION.json", "CONSUMER-PROBE.json", "packet/payload.json",
                     "packet/receipt.json", "packet/signature.bin", "packet/envelope.json"]


def main() -> None:
    assert len(sys.argv) == 2 and sys.argv[1] in {"setup", "exercise"}
    mode = sys.argv[1]
    assert INBOX.is_dir() and not (INBOX / f"{mode.upper()}-OPERATION-v1.json").exists()
    base = json.loads(BASE_OP.read_bytes())
    closure = json.loads(V2_CLOSURE.read_bytes())
    bound = {record["path"] for root in closure["roots"] for record in root["files"]}
    source_files = set(base["source_files"]) | bound
    source_files.update({str(V2_CLOSURE.resolve()), str(V2_SNAPSHOT.resolve()), str(V2_DEPS.resolve()),
                         str(RUNNER.resolve()), str(V2_BUILD.joinpath("BINARY-MANIFEST.json").resolve()),
                         str(V2_FIXTURE_EVIDENCE.joinpath("FIXTURE-MANIFEST.json").resolve()),
                         str((GOV / "inbox/20261020/rp02-projection-engineering-v1/RUNTIME-PLAN-v1.json").resolve())})
    source_files.update(str(p.resolve()) for p in files(V2_BUILD / "bins"))
    source_files.update(str(p.resolve()) for p in files(FIXTURES))
    source_files.update(str(p.resolve()) for p in files(V2_FIXTURE_EVIDENCE))
    runtime_plan = json.loads((GOV / "inbox/20261020/rp02-projection-engineering-v1/RUNTIME-PLAN-v1.json").read_bytes())
    source_files.update(record["path"] for record in runtime_plan["images"])
    source_files = sorted(source_files, key=str.casefold)
    for name in source_files:
        if not Path(name).is_file():
            raise SystemExit("SOURCE_BINDING_MISSING")

    scope = f"Exact synthetic V2 {'setup without role launch' if mode == 'setup' else 'four-role isolation exercise'} using the new Rust V2 binaries, fresh synthetic fixture and frozen runtime allowlist. No historical source, scientific data, model, network capability change, Windows security setting change, or production deployment."
    operation = dict(base)
    operation.update({
        "stage_id": f"RP02_SYNTHETIC_RUST_V2_BOUNDARY_{mode.upper()}_V1",
        "attempt_id": f"rp02.synthetic.rust-v2-boundary-{mode}.v1",
        "request_prefix": f"chief-rp02-rust-v2-boundary-{mode}-20261021-v1",
        "registration_root": str(INBOX / f"rust-v2-boundary-{mode}-v1"),
        "output_root": str(SETUP_OUT if mode == "setup" else EXERCISE_OUT),
        "command": [str(Path(sys.executable).resolve()), "-B", str(RUNNER.resolve()), mode],
        "expected_outputs": outputs(mode),
        "scope": scope,
        "source_files": source_files,
        "timeout_seconds": 360,
        "max_output_bytes": 16777216,
        "operation_limits": {
            "synthetic_only": True, "historical_access": False, "model_execution": False,
            "kernel_or_security_settings_change": False, "network_policy_change": False,
            "loopback_exemptions_change": False, "role_launches": mode == "exercise",
            "allowed_writes": [str(ROOT), str(SETUP_OUT if mode == "setup" else EXERCISE_OUT)],
            "profiles": [f"Kammi.RP02.Synthetic.20261021.v3.{role}" for role in ("collector", "signer", "verifier", "consumer")],
            "fresh_nonproduction_signing_key": mode == "setup", "parent_mechanism_seal": SOURCE_SCOPE,
            "max_processes": 16, "outer_memory_bytes": 8589934592,
            "job_memory_bytes": 134217728, "role_cpu_rate": 2000,
            "role_cpu_seconds": 5, "role_wall_ms": 15000,
            "resource_and_role_access": mode == "exercise"
        }
    })
    save(INBOX / f"{mode.upper()}-OPERATION-v1.json", operation)
    print(json.dumps({"mode": mode, "sources": len(source_files), "outputs": len(operation["expected_outputs"]),
                      "runner": digest(RUNNER)}))


if __name__ == "__main__":
    main()
