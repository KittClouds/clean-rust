"""Exact granted V2 Rust metadata/build/C-staged-test/fixture stages only."""
from pathlib import Path
import json
import sys
import time

sys.dont_write_bytecode = True
REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
sys.path.insert(0, str(GOV / "rp02_projection_engineering_v1"))
sys.path.insert(0, str(GOV / "rp02_projection_audit_control_v1"))
import role_build_v2 as roles
import build_host_v1 as staged_tests

v = roles.v1
h = v.h
CRATE = REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v2"
INBOX = GOV / "inbox/20261020/rp02-projection-completion-v1"
OLD_RESOLVE = Path(r"C:\rp02-resolve-evidence-20261020-v3")
RESOLVE = Path(r"C:\rp02-v2-resolve-evidence-20261020-v1")
BUILD = Path(r"C:\rp02-v2-build-evidence-20261020-v1")
TESTS = Path(r"C:\rp02-v2-test-evidence-20261020-v1")
FIXTURE_EVIDENCE = Path(r"C:\rp02-v2-fixture-evidence-20261020-v1")
h.CRATE = CRATE
h.RESOLVE_ROOT = RESOLVE
h.SCRATCH = Path(r"C:\rp02-v2-build-scratch-20261020-v1")
h.FIXTURES = Path(r"C:\rp02-v2-fixtures-20261020-v1")
v.BUILD_ROOT = BUILD
v.SOURCE_CLOSURE = INBOX / "RUST-V2-SOURCE-CLOSURE-v1.json"
staged_tests.OUTPUT = TESTS


def verify_old_dependencies():
    current_crate, current_resolve = h.CRATE, h.RESOLVE_ROOT
    try:
        h.CRATE = REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v1"
        h.RESOLVE_ROOT = OLD_RESOLVE
        return h.verify_closure()
    finally:
        h.CRATE, h.RESOLVE_ROOT = current_crate, current_resolve


def checked(root, env, steps, label, command):
    v.verify_sources()
    h.run(root, env, steps, label, command)
    v.verify_sources()


def resolve(root, env, steps):
    h.home_policy()
    v.verify_root_closure()
    old = verify_old_dependencies()
    h.run(root, env, steps, "cargo-metadata", [str(h.CARGO), "metadata", "--offline",
        "--frozen", "--format-version=1", "--manifest-path", str(CRATE / "Cargo.toml")])
    metadata = h.load(root / "cargo-metadata.stdout.txt")
    closure = h.source_closure(root, metadata)
    h.require(set(closure["roots"]) == set(old["roots"]), "DEPENDENCY_ROOT_SET_CHANGED")
    prior = sorted((p["name"], p["version"], p["source"]) for p in old["packages"])
    now = sorted((p["name"], p["version"], p["source"]) for p in closure["packages"])
    h.require(prior == now, "LOCKED_DEPENDENCY_GRAPH_CHANGED")
    h.save(root / "DEPENDENCY-CLOSURE.json", closure)
    with (root / "Cargo.lock").open("xb") as stream:
        stream.write((CRATE / "Cargo.lock").read_bytes())
    v.verify_sources()


def build(root, env, steps):
    v.verify_sources()
    v.build(root, env, steps)


def test(root, env, steps):
    _, binaries = v.verify_staged_manifest(BUILD)
    host = next(b for b in binaries if b["name"] == "boundary")
    staged_tests.compile_and_run_tests(env, steps, host)
    v.verify_staged_manifest(BUILD)


def fixtures(root, env, steps):
    _, binaries = v.verify_staged_manifest(BUILD)
    generator = next(b for b in binaries if b["name"] == "synthetic-fixtures")
    h.require(not h.FIXTURES.exists(), "FIXTURE_SLOT_EXISTS")
    checked(root, env, steps, "fixture-generator", [generator["path"], str(h.FIXTURES)])
    h.save(root / "FIXTURE-MANIFEST.json", {"schema": "RP02_SYNTHETIC_FIXTURE_INVENTORY_V1",
        "root": str(h.FIXTURES), "files": [h.digest_file(p) for p in h.tree_files(h.FIXTURES, set())]})
    v.verify_staged_manifest(BUILD)


def main():
    h.require(len(sys.argv) == 2, "ARGUMENT_REFUSED")
    mode = sys.argv[1]
    roots = {"resolve": RESOLVE, "build": BUILD, "test": TESTS, "fixtures": FIXTURE_EVIDENCE}
    h.require(mode in roots, "MODE_REFUSED")
    root = roots[mode]
    h.checked_parent(root)
    h.require(not root.exists(), "OUTPUT_SLOT_EXISTS")
    root.mkdir(exist_ok=False)
    steps, code, env = [], "STAGE_FAILED", {}
    started = time.time_ns() // 1_000_000
    try:
        h.attach_job()
        env = roles.environment(root, mode)
        h.save(root / "README.json", {"schema": "RP02_RUST_V2_STAGE_V1", "mode": mode,
            "synthetic_only": True, "historical_access": False,
            "build_target": str(h.TARGET), "test_policy": "C_STAGED_HASH_BOUND_BINARIES_ONLY"})
        v.verify_root_closure()
        h.save(root / "ROOT-SOURCE-BINDING.json", h.digest_file(v.SOURCE_CLOSURE))
        if mode != "resolve":
            v.verify_sources()
            h.save(root / "DEPENDENCY-SOURCE-BINDING.json", h.digest_file(RESOLVE / "DEPENDENCY-CLOSURE.json"))
        {"resolve": resolve, "build": build, "test": test, "fixtures": fixtures}[mode](root, env, steps)
        h.require(h.output_size(root) <= h.MAX_OUTPUT, "OUTPUT_LIMIT")
        code = "COMPLETE"
    except h.Refusal as error:
        code = str(error)
    except BaseException:
        code = "INTERNAL_STAGE_FAILURE"
    finally:
        h.save(root / "STEP-RECEIPTS.json", {"schema": "RP02_RUST_V2_STEPS_V1", "steps": steps})
        h.save(root / "RUN-RECEIPT.json", {"schema": "RP02_RUST_V2_STAGE_RECEIPT_V1",
            "mode": mode, "code": code, "synthetic_only": True, "historical_access": False,
            "environment": env, "started_unix_ms": started, "finished_unix_ms": time.time_ns() // 1_000_000})
        h.save(root / "FILE-INVENTORY.json", {"schema": "RP02_RUST_V2_INVENTORY_V1",
            "files": [h.digest_file(p) for p in sorted(root.rglob("*"), key=str) if p.is_file()],
            "inventory_excludes_self": True})
    print("STAGE_COMPLETE" if code == "COMPLETE" else "STAGE_PRESERVED_FAILURE")
    return 0 if code == "COMPLETE" else 2


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception:
        print("STAGE_REFUSED")
        raise SystemExit(2)
