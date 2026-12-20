"""Chief SOURCE-ONLY host-boundary repair build and staged-test runner.

CLI: build_host_v1.py C:\rp02-host-boundary-build-evidence-20261020-v1
Requires an exact separate grant. Existing setup, role binaries and attempts are preserved.
Builds boundary alone without features; compiles exactly two test executables without
running Cargo tests; copies to C and executes only the identity-checked staged copies.
"""
from __future__ import annotations

import json
from pathlib import Path
import shutil
import sys
import time

sys.dont_write_bytecode = True
REPO = Path(r"C:\code land\clean-rust")
sys.path.insert(0, str(REPO / "program-infrastructure/governance/rp02_projection_engineering_v1"))
try:
    import role_build_v3 as roles
except Exception:
    sys.stderr.write("STAGE_REFUSED_OR_FAILED\n")
    raise SystemExit(2)

v1 = roles.v2.v1
h = v1.h
h.SCRATCH = Path(r"C:\rp02-host-build-scratch-20261020-v1")
v1.SOURCE_CLOSURE = (REPO / "program-infrastructure/governance/inbox/20261020/"
                      "rp02-projection-engineering-v1/ROOT-SOURCE-CLOSURE-v5.json")
OUTPUT = Path(r"C:\rp02-host-boundary-build-evidence-20261020-v1")
EXPECTED = {
    "README.txt", "ROOT-SOURCE-BINDING.json", "DEPENDENCY-SOURCE-BINDING.json",
    "HOST-BINARY-MANIFEST.json", "TEST-BINARY-MANIFEST.json", "STEP-RECEIPTS.json",
    "RUN-RECEIPT.json", "FILE-INVENTORY.json", "bins/boundary.exe", "tests/lib.exe",
    "tests/integration.exe", "cargo-build-host.stdout.txt", "cargo-build-host.stderr.txt",
    "cargo-compile-tests.stdout.txt", "cargo-compile-tests.stderr.txt",
    "test-lib.stdout.txt", "test-lib.stderr.txt", "test-integration.stdout.txt", "test-integration.stderr.txt",
}


def verify_sources() -> None:
    v1.verify_sources()


def checked_run(env: dict, steps: list, label: str, command: list[str]) -> None:
    verify_sources()
    h.run(OUTPUT, env, steps, label, command)
    verify_sources()


def identity_fields(record: dict) -> dict:
    return {key: record[key] for key in ("path", "bytes", "sha256")}


def require_identity(record: dict) -> None:
    path = Path(record["path"])
    h.no_reparse(path)
    h.require(h.digest_file(path) == identity_fields(record), "BINARY_IDENTITY_CHANGED")


def copy_executable(source: Path, destination: Path) -> tuple[dict, dict]:
    h.no_reparse(source)
    original = h.digest_file(source)
    with source.open("rb") as src, destination.open("xb") as dst:
        shutil.copyfileobj(src, dst, 1024 * 1024)
        dst.flush()
        import os
        os.fsync(dst.fileno())
    staged = h.digest_file(destination)
    h.require((original["sha256"], original["bytes"]) == (staged["sha256"], staged["bytes"]),
              "BINARY_COPY_CHANGED")
    require_identity(original)
    return original, staged


def build_boundary(env: dict, steps: list) -> dict:
    command = [str(h.CARGO), "build", "--offline", "--frozen", "--no-default-features",
               "--manifest-path", str(h.CRATE / "Cargo.toml"), "--bin", "boundary", "-j2"]
    checked_run(env, steps, "cargo-build-host", command)
    (OUTPUT / "bins").mkdir(exist_ok=False)
    original, staged = copy_executable(h.TARGET / "debug/boundary.exe", OUTPUT / "bins/boundary.exe")
    h.save(OUTPUT / "HOST-BINARY-MANIFEST.json", {"schema": "RP02_HOST_ONLY_BINARY_V1",
           "binary": staged, "source_closure": h.digest_file(v1.SOURCE_CLOSURE),
           "source_target_identity": original, "default_features": False, "features": [],
           "build_argv": command, "synthetic_only": True, "host_executable_ran": False})
    return staged


def json_line(raw: bytes) -> dict:
    def pairs(items):
        result = {}
        for key, value in items:
            h.require(key not in result, "DUPLICATE_COMPILER_MESSAGE_KEY")
            result[key] = value
        return result
    value = json.loads(raw, object_pairs_hook=pairs)
    h.require(type(value) is dict, "INVALID_COMPILER_MESSAGE")
    return value


def test_artifacts() -> dict[str, Path]:
    expected_sources = {"lib": h.CRATE / "src/lib.rs", "integration": h.CRATE / "tests/synthetic.rs"}
    found: dict[str, Path] = {}
    path = OUTPUT / "cargo-compile-tests.stdout.txt"
    h.require(path.stat().st_size <= h.MAX_LOG, "COMPILER_MESSAGE_LIMIT")
    with path.open("rb") as stream:
        for line in stream:
            h.require(len(line) <= h.MAX_LOG, "COMPILER_MESSAGE_LIMIT")
            value = json_line(line)
            if value.get("reason") != "compiler-artifact" or not value.get("profile", {}).get("test"):
                continue
            executable = value.get("executable")
            if executable is None:
                continue
            target = value.get("target", {})
            kinds, name = target.get("kind"), target.get("name")
            if kinds == ["lib"] and name == "rp02_projection_synthetic":
                label = "lib"
            elif kinds == ["test"] and name == "synthetic":
                label = "integration"
            else:
                raise h.Refusal("UNEXPECTED_TEST_EXECUTABLE")
            source = Path(target.get("src_path", ""))
            h.require(source.resolve(strict=True) == expected_sources[label].resolve(strict=True), "TEST_SOURCE_MISMATCH")
            exe = Path(executable)
            h.require(exe.is_absolute() and exe.suffix.lower() == ".exe"
                      and exe.resolve(strict=True).is_relative_to((h.TARGET / "debug/deps").resolve(strict=True)),
                      "TEST_EXECUTABLE_ESCAPE")
            h.require(label not in found, "DUPLICATE_TEST_EXECUTABLE")
            h.no_reparse(exe)
            found[label] = exe
    h.require(set(found) == {"lib", "integration"} and len({str(path.resolve()) for path in found.values()}) == 2,
              "TEST_EXECUTABLE_INVENTORY_MISMATCH")
    return found


def compile_and_run_tests(env: dict, steps: list, host: dict) -> None:
    command = [str(h.CARGO), "test", "--no-run", "--message-format=json", "--lib", "--test", "synthetic",
               "--no-default-features", "--features", "synthetic-signing,synthetic-fixtures",
               "--offline", "--frozen", "--manifest-path", str(h.CRATE / "Cargo.toml"), "-j2"]
    source_records = [h.digest_file(h.CRATE / name) for name in ("src/lib.rs", "tests/synthetic.rs")]
    checked_run(env, steps, "cargo-compile-tests", command)
    artifacts = test_artifacts()
    (OUTPUT / "tests").mkdir(exist_ok=False)
    records = []
    for label in ("lib", "integration"):
        original, staged = copy_executable(artifacts[label], OUTPUT / "tests" / (label + ".exe"))
        records.append({"label": label, "source_target_identity": original, "staged_identity": staged,
                        "run_argv": [staged["path"], "--test-threads=2"]})
    h.save(OUTPUT / "TEST-BINARY-MANIFEST.json", {"schema": "RP02_STAGED_TEST_BINARIES_V1",
           "compile_argv": command, "default_features": False,
           "features": ["synthetic-signing", "synthetic-fixtures"], "test_sources": source_records,
           "source_closure": h.digest_file(v1.SOURCE_CLOSURE), "tests": records,
           "execution_policy": "C_STAGED_COPIES_ONLY"})
    for test in records:
        for record in records:
            require_identity(record["source_target_identity"])
            require_identity(record["staged_identity"])
        for source in source_records:
            require_identity(source)
        require_identity(host)
        checked_run(env, steps, "test-" + test["label"], test["run_argv"])
        for record in records:
            require_identity(record["source_target_identity"])
            require_identity(record["staged_identity"])
        for source in source_records:
            require_identity(source)
        require_identity(host)


def main() -> int:
    h.require(len(sys.argv) == 2 and Path(sys.argv[1]) == OUTPUT, "ARGUMENT_REFUSED")
    h.checked_parent(OUTPUT)
    h.require(not OUTPUT.exists(), "OUTPUT_SLOT_ALREADY_EXISTS")
    OUTPUT.mkdir(exist_ok=False)
    steps, env, code = [], {}, "STAGE_FAILED"
    started = time.time_ns() // 1_000_000
    try:
        (OUTPUT / "README.txt").write_text(
            "Chief synthetic host-only repair build and staged test evidence. Exact separate grant required.\n"
            "Existing setup/profiles/deployed role binaries are preserved; no setup/exercise is invoked.\n"
            "Builds boundary default-features-disabled, copies C host executable before test compilation.\n"
            "Cargo test uses --no-run JSON; exactly lib/integration executables are copied and run only from C.\n"
            "Outputs: HOST-BINARY-MANIFEST.json, TEST-BINARY-MANIFEST.json, ROOT-SOURCE-BINDING.json,\n"
            "DEPENDENCY-SOURCE-BINDING.json, STEP-RECEIPTS.json, RUN-RECEIPT.json, FILE-INVENTORY.json, README.txt,\n"
            "cargo-build-host/cargo-compile-tests/test-lib/test-integration stdout/stderr logs,\n"
            "bins/boundary.exe, tests/lib.exe, tests/integration.exe. Partial failures preserved.\n"
            "Scratch: C:\\rp02-host-build-scratch-20261020-v1\\host-build with private Windows profile.\n", encoding="utf-8")
        h.attach_job()
        env = roles.v2.environment(OUTPUT, "host-build")
        verify_sources()
        h.save(OUTPUT / "ROOT-SOURCE-BINDING.json", h.digest_file(v1.SOURCE_CLOSURE))
        h.save(OUTPUT / "DEPENDENCY-SOURCE-BINDING.json", h.digest_file(h.RESOLVE_ROOT / "DEPENDENCY-CLOSURE.json"))
        host = build_boundary(env, steps)
        compile_and_run_tests(env, steps, host)
        verify_sources()
        h.require(h.output_size(OUTPUT) <= h.MAX_OUTPUT, "OUTPUT_LIMIT")
        code = "STAGE_COMPLETE"
    except h.Refusal as error:
        code = str(error)
    except BaseException:
        code = "INTERNAL_STAGE_FAILURE"
    finally:
        h.save(OUTPUT / "STEP-RECEIPTS.json", {"schema": "RP02_HOST_BUILD_STEPS_V1", "steps": steps})
        h.save(OUTPUT / "RUN-RECEIPT.json", {"schema": "RP02_HOST_BUILD_STAGE_V1",
               "status": "COMPLETE" if code == "STAGE_COMPLETE" else "REFUSED_OR_FAILED", "code": code,
               "synthetic_only": True, "historical_access": False, "host_executable_ran": False,
               "started_unix_ms": started, "finished_unix_ms": time.time_ns() // 1_000_000,
               "environment": env, "cwd": str(h.ACTIVE_CWD), "root_source_closure": v1.PINNED_ROOT_CLOSURE})
        current = {path.relative_to(OUTPUT).as_posix() for path in OUTPUT.rglob("*") if path.is_file()}
        if code == "STAGE_COMPLETE":
            h.require(current == EXPECTED - {"FILE-INVENTORY.json"}, "OUTPUT_INVENTORY_MISMATCH")
        h.save(OUTPUT / "FILE-INVENTORY.json", {"schema": "RP02_HOST_BUILD_INVENTORY_V1",
               "files": [h.digest_file(path) for path in sorted(OUTPUT.rglob("*"), key=str) if path.is_file()],
               "inventory_excludes_itself": True, "scratch_directory": str(h.SCRATCH / "host-build")})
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
