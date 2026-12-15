"""Chief SOURCE-ONLY role-separated build/functional harness.

CLI: role_build_v1.py build|functional NEW_C_EVIDENCE_ROOT
Execution requires a separate exact grant. The resolved V3 dependency closure and the
ROOT-SOURCE-CLOSURE-v2 root membership are verified before and after every subprocess.
All-feature test artifacts stay on D; staged C role binaries retain separate feature sets.
"""
from __future__ import annotations

import importlib.util
from pathlib import Path
import shutil
import sys
import time

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("rp02_build_runner_v3", HERE / "build_runner_v3.py")
if SPEC is None or SPEC.loader is None:
    raise SystemExit("STAGE_REFUSED_OR_FAILED")
h = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(h)
h.SCRATCH = Path(r"C:\rp02-role-build-scratch-20261020-v1")
SOURCE_CLOSURE = (h.REPO / "program-infrastructure/governance/inbox/20261020/"
                  "rp02-projection-engineering-v1/ROOT-SOURCE-CLOSURE-v2.json")
BUILD_ROOT = Path(r"C:\rp02-build-evidence-20261020-v1")
DEFAULT_BINS = ("collector", "verifier", "boundary", "consumer-probe")
ROLE_GROUPS = (("default-roles", DEFAULT_BINS, ()),
               ("signer-role", ("signer",), ("synthetic-signing",)),
               ("fixture-role", ("synthetic-fixtures",), ("synthetic-fixtures",)))
PINNED_ROOT_CLOSURE: dict | None = None


def verify_root_closure() -> None:
    global PINNED_ROOT_CLOSURE
    h.no_reparse(SOURCE_CLOSURE)
    actual_identity = h.digest_file(SOURCE_CLOSURE)
    if PINNED_ROOT_CLOSURE is None:
        PINNED_ROOT_CLOSURE = actual_identity
    h.require(actual_identity == PINNED_ROOT_CLOSURE, "ROOT_CLOSURE_MANIFEST_CHANGED")
    closure = h.load(SOURCE_CLOSURE)
    h.require(closure.get("schema") == "RP02_ROOT_SOURCE_CLOSURE_V2"
              and isinstance(closure.get("roots"), list) and bool(closure["roots"]), "ROOT_CLOSURE_SCHEMA")
    roots_seen: set[str] = set()
    crate_seen = False
    for root in closure["roots"]:
        h.require(set(root) == {"path", "files"} and isinstance(root["files"], list), "ROOT_CLOSURE_SCHEMA")
        path = Path(root["path"])
        h.no_reparse(path)
        h.require(path.is_absolute() and path.is_dir() and str(path.resolve()) not in roots_seen,
                  "ROOT_CLOSURE_DUPLICATE_OR_INVALID_ROOT")
        roots_seen.add(str(path.resolve()))
        crate_seen |= path.resolve() == h.CRATE.resolve()
        expected: dict[str, dict] = {}
        for record in root["files"]:
            h.require(set(record) == {"path", "bytes", "sha256"}, "ROOT_CLOSURE_SCHEMA")
            file_path = Path(record["path"])
            h.require(file_path.is_absolute() and file_path.resolve().is_relative_to(path.resolve()),
                      "ROOT_CLOSURE_PATH_ESCAPE")
            h.require(record["path"] not in expected, "ROOT_CLOSURE_DUPLICATE_FILE")
            expected[record["path"]] = record
        actual = {str(file_path.resolve()): h.digest_file(file_path) for file_path in h.tree_files(path, set())}
        h.require(actual == expected, "ROOT_SOURCE_MEMBERSHIP_OR_HASH_CHANGED")
    h.require(crate_seen, "ROOT_CRATE_CLOSURE_MISSING")


def verify_sources() -> None:
    h.home_policy()
    h.verify_closure()
    verify_root_closure()


def checked_run(root: Path, env: dict, steps: list, name: str, command: list[str]) -> None:
    verify_sources()
    h.run(root, env, steps, name, command)
    verify_sources()


def copy_role(root: Path, name: str, features: tuple[str, ...], command: list[str]) -> dict:
    source = h.TARGET / "debug" / (name + ".exe")
    h.no_reparse(source)
    source_identity = h.digest_file(source)
    destination = root / "bins" / source.name
    with source.open("rb") as src, destination.open("xb") as dst:
        shutil.copyfileobj(src, dst, 1024 * 1024)
    staged = h.digest_file(destination)
    h.require(staged["sha256"] == source_identity["sha256"] and staged["bytes"] == source_identity["bytes"],
              "BINARY_COPY_CHANGED")
    return {**staged, "name": name, "features": list(features), "default_features": False,
            "build_argv": command, "source_target_identity": source_identity}


def verify_staged_manifest(root: Path) -> tuple[dict, list[dict]]:
    manifest = h.load(root / "BINARY-MANIFEST.json")
    h.require(manifest.get("schema") == "RP02_ROLE_SEPARATED_BINARIES_V1", "ROLE_BINARY_MANIFEST_SCHEMA")
    records = manifest.get("binaries")
    h.require(isinstance(records, list) and len(records) == 6, "ROLE_BINARY_COUNT")
    expected = {name: list(features) for _, names, features in ROLE_GROUPS for name in names}
    h.require({record["name"] for record in records} == set(expected), "ROLE_BINARY_INVENTORY")
    h.require(len({record["path"] for record in records}) == 6, "ROLE_BINARY_DUPLICATE")
    for record in records:
        path = Path(record["path"])
        h.require(path == root / "bins" / (record["name"] + ".exe")
                  and record["features"] == expected[record["name"]]
                  and record.get("default_features") is False, "ROLE_FEATURE_BINDING_MISMATCH")
        h.no_reparse(path)
        identity = {key: record[key] for key in ("path", "bytes", "sha256")}
        h.require(h.digest_file(path) == identity, "STAGED_ROLE_BINARY_CHANGED")
    actual_names = {path.name for path in (root / "bins").iterdir()}
    h.require(actual_names == {name + ".exe" for name in expected}, "STAGED_ROLE_EXTRA_FILE")
    return manifest, records


def build(root: Path, env: dict, steps: list) -> None:
    (root / "bins").mkdir(exist_ok=False)
    records = []
    for label, names, features in ROLE_GROUPS:
        command = [str(h.CARGO), "build", "--offline", "--frozen", "--no-default-features",
                   "--manifest-path", str(h.CRATE / "Cargo.toml"), "-j2"]
        for name in names:
            command.extend(("--bin", name))
        if features:
            command.extend(("--features", ",".join(features)))
        checked_run(root, env, steps, "cargo-build-" + label, command)
        # Freeze/copy before another feature combination can replace D target executables.
        for name in names:
            records.append(copy_role(root, name, features, command))
    h.save(root / "BINARY-MANIFEST.json", {"schema": "RP02_ROLE_SEPARATED_BINARIES_V1",
           "binaries": records, "dependency_closure": h.digest_file(h.RESOLVE_ROOT / "DEPENDENCY-CLOSURE.json"),
           "root_source_closure": h.digest_file(SOURCE_CLOSURE), "synthetic_only": True})
    verify_staged_manifest(root)
    verify_sources()


def functional(root: Path, env: dict, steps: list) -> None:
    _, records = verify_staged_manifest(BUILD_ROOT)
    initial_manifest_identity = h.digest_file(BUILD_ROOT / "BINARY-MANIFEST.json")
    h.require(not h.FIXTURES.exists(), "FIXTURE_SLOT_ALREADY_EXISTS")
    command = [str(h.CARGO), "test", "--offline", "--frozen", "--no-default-features",
               "--manifest-path", str(h.CRATE / "Cargo.toml"), "--lib", "--test", "synthetic",
               "--features", "synthetic-signing,synthetic-fixtures", "-j2"]
    checked_run(root, env, steps, "cargo-test", command)
    verify_staged_manifest(BUILD_ROOT)
    generator = next(record for record in records if record["name"] == "synthetic-fixtures")
    identity = {key: generator[key] for key in ("path", "bytes", "sha256")}
    h.save(root / "GENERATOR-IDENTITY.json", identity)
    checked_run(root, env, steps, "fixture-generator", [generator["path"], str(h.FIXTURES)])
    h.save(root / "FIXTURE-MANIFEST.json", {"schema": "RP02_SYNTHETIC_FIXTURE_INVENTORY_V1",
           "root": str(h.FIXTURES), "files": [h.digest_file(path) for path in h.tree_files(h.FIXTURES, set())]})
    verify_staged_manifest(BUILD_ROOT)
    h.require(h.digest_file(BUILD_ROOT / "BINARY-MANIFEST.json") == initial_manifest_identity,
              "ROLE_BINARY_MANIFEST_CHANGED")


def main() -> int:
    h.require(len(sys.argv) == 3 and sys.argv[1] in {"build", "functional"}, "ARGUMENT_REFUSED")
    mode, root = sys.argv[1], Path(sys.argv[2])
    h.checked_parent(root)
    h.require(not root.exists(), "OUTPUT_SLOT_ALREADY_EXISTS")
    if mode == "build":
        h.require(root == BUILD_ROOT, "ROLE_BUILD_STAGING_ROOT_MISMATCH")
    root.mkdir(exist_ok=False)
    steps, env, code = [], {}, "STAGE_FAILED"
    started = time.time_ns() // 1_000_000
    try:
        (root / "README.txt").write_text(
            "Chief synthetic role-separated source build evidence. Separate exact grant required.\n"
            "Default collector/verifier/boundary/consumer-probe copied before signer/generator feature builds.\n"
            "Build outputs: cargo-build-{default-roles,signer-role,fixture-role} stdout/stderr logs; bins/ six exes; BINARY-MANIFEST.json.\n"
            "Functional outputs: cargo-test + fixture-generator logs; GENERATOR-IDENTITY.json; FIXTURE-MANIFEST.json.\n"
            "Common: tool-cargo/tool-rustc logs; ROOT-SOURCE-BINDING.json; STEP-RECEIPTS.json; RUN-RECEIPT.json; FILE-INVENTORY.json.\n"
            "Only C staged fixture generator executes. Test all-feature D artifacts never replace staged role bins.\n"
            "Scratch stays at C:\\rp02-role-build-scratch-20261020-v1\\MODE.\n", encoding="utf-8")
        h.attach_job()
        env = h.environment(root, mode)
        verify_sources()
        h.save(root / "ROOT-SOURCE-BINDING.json", h.digest_file(SOURCE_CLOSURE))
        checked_run(root, env, steps, "tool-cargo", [str(h.CARGO), "--version", "--verbose"])
        checked_run(root, env, steps, "tool-rustc", [str(h.RUSTC), "--version", "--verbose"])
        {"build": build, "functional": functional}[mode](root, env, steps)
        h.require(h.output_size(root) <= h.MAX_OUTPUT, "OUTPUT_LIMIT")
        code = "STAGE_COMPLETE"
    except h.Refusal as error:
        code = str(error)
    except BaseException:
        code = "INTERNAL_STAGE_FAILURE"
    finally:
        h.save(root / "STEP-RECEIPTS.json", {"schema": "RP02_CHIEF_ROLE_BUILD_STEPS_V1", "steps": steps})
        h.save(root / "RUN-RECEIPT.json", {"schema": "RP02_CHIEF_ROLE_BUILD_STAGE_V1", "mode": mode,
               "status": "COMPLETE" if code == "STAGE_COMPLETE" else "REFUSED_OR_FAILED", "code": code,
               "synthetic_only": True, "historical_access": False, "environment": env,
               "started_unix_ms": started, "finished_unix_ms": time.time_ns() // 1_000_000,
               "root_source_closure": PINNED_ROOT_CLOSURE, "cwd": str(h.ACTIVE_CWD)})
        h.save(root / "FILE-INVENTORY.json", {"schema": "RP02_CHIEF_ROLE_BUILD_INVENTORY_V1",
               "files": [h.digest_file(path) for path in sorted(root.rglob("*"), key=str) if path.is_file()],
               "inventory_excludes_itself": True, "scratch_directory": str(h.SCRATCH / mode)})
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
