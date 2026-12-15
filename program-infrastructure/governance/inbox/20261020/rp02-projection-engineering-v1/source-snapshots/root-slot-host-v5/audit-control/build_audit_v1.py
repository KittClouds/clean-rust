"""Chief SOURCE-ONLY independent audit build helper.

CLI: build_audit_v1.py C:\rp02-independent-audit-build-evidence-20261020-v1
Requires a separate exact Chief stage grant. No audit executable is run here. Imports
the frozen V2 role harness for sanitized environment and complete pre/post source checks.
"""
from __future__ import annotations

from pathlib import Path
import shutil
import sys
import time
import tomllib

sys.dont_write_bytecode = True
REPO = Path(r"C:\code land\clean-rust")
CONTROL = REPO / "program-infrastructure/governance/rp02_projection_engineering_v1"
sys.path.insert(0, str(CONTROL))
try:
    import role_build_v2 as roles
except Exception:
    sys.stderr.write("STAGE_REFUSED_OR_FAILED\n")
    raise SystemExit(2)

v1 = roles.v1
h = v1.h
h.SCRATCH = Path(r"C:\rp02-audit-build-scratch-20261020-v1")
OUTPUT = Path(r"C:\rp02-independent-audit-build-evidence-20261020-v1")
AUDIT = h.CRATE / "audit/independent-v1"
NAME = "rp02-independent-audit-v1"
EXPECTED = {
    "README.txt", "ROOT-SOURCE-BINDING.json", "DEPENDENCY-SOURCE-BINDING.json",
    "BINARY-MANIFEST.json", "STEP-RECEIPTS.json", "RUN-RECEIPT.json", "FILE-INVENTORY.json",
    "cargo-build-audit.stdout.txt", "cargo-build-audit.stderr.txt", "bins/" + NAME + ".exe",
}


def audit_lock_uses_frozen_packages() -> None:
    """Audit may add its root package, never a new unbound dependency version/source."""
    source = tomllib.loads((h.CRATE / "Cargo.lock").read_text(encoding="utf-8"))
    audit = tomllib.loads((AUDIT / "Cargo.lock").read_text(encoding="utf-8"))
    allowed = {(p["name"], p["version"], p.get("source")): p for p in source["package"]}
    seen = set()
    own = []
    for package in audit["package"]:
        key = package["name"], package["version"], package.get("source")
        h.require(key not in seen, "AUDIT_LOCK_DUPLICATE_PACKAGE")
        seen.add(key)
        if package["name"] == NAME and package.get("source") is None:
            own.append(package)
        else:
            h.require(key in allowed and package == allowed[key], "AUDIT_DEPENDENCY_NOT_FROZEN")
    h.require(len(own) == 1 and own[0]["version"] == "0.1.0", "AUDIT_ROOT_LOCK_MISMATCH")


def verify_sources() -> None:
    # This includes home/config checks, V3 dependency/toolchain closure and root V3
    # complete membership. The outer exact grant separately binds this new helper file.
    v1.verify_sources()
    audit_lock_uses_frozen_packages()


def build(root: Path, env: dict, steps: list) -> None:
    verify_sources()
    command = [str(h.CARGO), "build", "--offline", "--frozen", "--no-default-features",
               "--manifest-path", str(AUDIT / "Cargo.toml"), "--bin", NAME, "-j2"]
    h.run(root, env, steps, "cargo-build-audit", command)
    verify_sources()
    source = h.TARGET / "debug" / (NAME + ".exe")
    h.no_reparse(source)
    original = h.digest_file(source)
    (root / "bins").mkdir(exist_ok=False)
    destination = root / "bins" / (NAME + ".exe")
    with source.open("rb") as src, destination.open("xb") as dst:
        shutil.copyfileobj(src, dst, 1024 * 1024)
        dst.flush()
        import os
        os.fsync(dst.fileno())
    staged = h.digest_file(destination)
    h.require(staged["sha256"] == original["sha256"] and staged["bytes"] == original["bytes"],
              "AUDIT_BINARY_COPY_CHANGED")
    h.save(root / "BINARY-MANIFEST.json", {
        "schema": "RP02_INDEPENDENT_AUDIT_BINARY_V1", "synthetic_only": True,
        "historical_access": False, "executable_ran": False,
        "binaries": [{**staged, "name": NAME, "default_features": False, "features": [],
                      "build_argv": command, "source_target_identity": original}],
        "root_source_closure": h.digest_file(v1.SOURCE_CLOSURE),
        "dependency_closure": h.digest_file(h.RESOLVE_ROOT / "DEPENDENCY-CLOSURE.json"),
        "audit_lock": h.digest_file(AUDIT / "Cargo.lock"),
        "helper": h.digest_file(Path(__file__)),
    })
    verify_sources()
    h.require(h.digest_file(destination) == staged, "AUDIT_STAGED_BINARY_CHANGED")


def main() -> int:
    h.require(len(sys.argv) == 2 and Path(sys.argv[1]) == OUTPUT, "ARGUMENT_REFUSED")
    h.checked_parent(OUTPUT)
    h.require(not OUTPUT.exists(), "OUTPUT_SLOT_ALREADY_EXISTS")
    OUTPUT.mkdir(exist_ok=False)
    steps, env, code = [], {}, "STAGE_FAILED"
    started = time.time_ns() // 1_000_000
    try:
        (OUTPUT / "README.txt").write_text(
            "Chief-controlled synthetic independent-audit build evidence. Separate exact grant required.\n"
            "Only the offline frozen no-default-features audit binary build is invoked; executable is never run.\n"
            "Complete frozen root V3 and dependency/toolchain sources checked before and after build and copy.\n"
            "Outputs: README.txt, ROOT-SOURCE-BINDING.json, DEPENDENCY-SOURCE-BINDING.json, BINARY-MANIFEST.json,\n"
            "STEP-RECEIPTS.json, RUN-RECEIPT.json, FILE-INVENTORY.json, cargo-build-audit.stdout.txt,\n"
            "cargo-build-audit.stderr.txt, bins/rp02-independent-audit-v1.exe. Partial failures preserved.\n"
            "Scratch: C:\\rp02-audit-build-scratch-20261020-v1\\audit-build; private Windows profile lives there.\n"
            "No historical collection, signing, model access or scientific authority.\n", encoding="utf-8")
        h.attach_job()
        env = roles.environment(OUTPUT, "audit-build")
        verify_sources()
        h.save(OUTPUT / "ROOT-SOURCE-BINDING.json", h.digest_file(v1.SOURCE_CLOSURE))
        h.save(OUTPUT / "DEPENDENCY-SOURCE-BINDING.json", h.digest_file(h.RESOLVE_ROOT / "DEPENDENCY-CLOSURE.json"))
        build(OUTPUT, env, steps)
        h.require(h.output_size(OUTPUT) <= h.MAX_OUTPUT, "OUTPUT_LIMIT")
        code = "STAGE_COMPLETE"
    except h.Refusal as error:
        code = str(error)
    except BaseException:
        code = "INTERNAL_STAGE_FAILURE"
    finally:
        h.save(OUTPUT / "STEP-RECEIPTS.json", {"schema": "RP02_INDEPENDENT_AUDIT_BUILD_STEPS_V1", "steps": steps})
        h.save(OUTPUT / "RUN-RECEIPT.json", {"schema": "RP02_INDEPENDENT_AUDIT_BUILD_STAGE_V1",
               "status": "COMPLETE" if code == "STAGE_COMPLETE" else "REFUSED_OR_FAILED", "code": code,
               "synthetic_only": True, "historical_access": False, "executable_ran": False,
               "started_unix_ms": started, "finished_unix_ms": time.time_ns() // 1_000_000,
               "environment": env, "cwd": str(h.ACTIVE_CWD),
               "root_source_closure": v1.PINNED_ROOT_CLOSURE})
        current = {path.relative_to(OUTPUT).as_posix() for path in OUTPUT.rglob("*") if path.is_file()}
        if code == "STAGE_COMPLETE":
            h.require(current == EXPECTED - {"FILE-INVENTORY.json"}, "OUTPUT_INVENTORY_MISMATCH")
        h.save(OUTPUT / "FILE-INVENTORY.json", {"schema": "RP02_INDEPENDENT_AUDIT_BUILD_INVENTORY_V1",
               "files": [h.digest_file(path) for path in sorted(OUTPUT.rglob("*"), key=str) if path.is_file()],
               "inventory_excludes_itself": True, "scratch_directory": str(h.SCRATCH / "audit-build")})
    sys.stdout.write("STAGE_COMPLETE\n" if code == "STAGE_COMPLETE" else "STAGE_REFUSED_OR_FAILED\n")
    return 0 if code == "STAGE_COMPLETE" else 2


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except h.Refusal:
        sys.stderr.write("STAGE_REFUSED_OR_FAILED\n")
        raise SystemExit(2)
    except Exception:
        sys.stderr.write("INTERNAL_STAGE_FAILURE\n")
        raise SystemExit(2)
