"""Fresh, closed source/binary/fixture binding for V3 synthetic roles."""
from pathlib import Path
import importlib.util
import sys

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
CONTROL = GOV / "rp02_projection_engineering_v1"
BOUNDARY_CONTROL = GOV / "rp02_projection_boundary_v2"
BOUNDARY_INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
RUNTIME_BINDING_PATH = BOUNDARY_CONTROL / "python_runtime_binding_v3.py"
DISPATCH_GUARD_PATH = CONTROL / "rp02_local_dispatch_guard_v1.py"
APPLICATION_IMPORT_ROOTS = (CONTROL,)
host = None
binary_contract = None
SOURCE_CLOSURE = BOUNDARY_INBOX / "RUST-V3-SOURCE-CLOSURE-v1.json"
DEPENDENCIES = Path(r"C:\rp02-v3-resolve-evidence-20261021-v1\DEPENDENCY-CLOSURE.json")
EXPECTED_BINARIES = {"collector", "signer", "verifier", "consumer-probe", "boundary", "synthetic-fixtures"}
EXPECTED_ROOTS = (
    REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3",
    REPO / "program-infrastructure/governance/rp02_projection_engineering_v1",
    REPO / "program-infrastructure/governance/rp02_projection_audit_control_v1",
    REPO / "program-infrastructure/governance/rp02_projection_boundary_v2",
    REPO / "program-infrastructure/governance/rp02_projection_completion_v1",
)
def verify_root_closure():
    host.b.no_reparse(SOURCE_CLOSURE)
    closure_id = host.b.digest_file(SOURCE_CLOSURE)
    closure = host.b.load(SOURCE_CLOSURE)
    host.b.require(closure.get("schema") == "RP02_ROOT_SOURCE_CLOSURE_V2"
                   and len(closure.get("roots", [])) == len(EXPECTED_ROOTS), "ROOT_SOURCE_SCHEMA")
    for root, expected_root in zip(closure["roots"], EXPECTED_ROOTS, strict=True):
        path = Path(root["path"])
        host.b.require(path.resolve(strict=True) == expected_root.resolve(strict=True), "ROOT_PATH_BINDING")
        expected = {r["path"] for r in root["files"]}
        host.b.require(len(expected) == len(root["files"]), "ROOT_SOURCE_DUPLICATE")
        actual = {str(p.resolve()) for p in host.b.tree_files(path, set())}
        host.b.require(actual == expected, "ROOT_SOURCE_MEMBERSHIP")
        for record in root["files"]:
            host.b.require(host.b.digest_file(Path(record["path"])) == record, "ROOT_SOURCE_CHANGED")
    return closure_id


def binaries():
    closure_id = verify_root_closure()
    dependency_id = host.b.digest_file(DEPENDENCIES)
    manifest_path = host.BUILD / "BINARY-MANIFEST.json"
    host.b.no_reparse(manifest_path)
    manifest = host.b.load(manifest_path)
    records = binary_contract.validate_manifest(
        manifest, bins_directory=host.BUILD / "bins", dependency_closure=dependency_id,
        root_source_closure=closure_id, digest_file=host.b.digest_file)
    actual_paths = {str(p.resolve()) for p in host.b.tree_files(host.BUILD / "bins", set())}
    expected_paths = {str(Path(row["path"]).resolve()) for row in records.values()}
    host.b.require(actual_paths == expected_paths, "BINARY_DIRECTORY_MEMBERSHIP")
    return records


def setup(root, records, env):
    h = host
    h.b.require(not h.ROOT.exists(), "SYNTHETIC_ROOT_ALREADY_EXISTS")
    fixture_root = Path(r"C:\rp02-v3-fixture-evidence-20261021-v1")
    h.b.no_reparse(fixture_root / "FIXTURE-MANIFEST.json")
    fixture_manifest = h.b.load(fixture_root / "FIXTURE-MANIFEST.json")
    h.b.require(fixture_manifest.get("root") == str(h.FIXTURES), "FIXTURE_ROOT_CHANGED")
    expected = {x["path"] for x in fixture_manifest["files"]}
    h.b.require(len(expected) == len(fixture_manifest["files"]), "FIXTURE_DUPLICATE_PATH")
    actual = {str(p.resolve()) for p in h.b.tree_files(h.FIXTURES, set())}
    h.b.require(expected == actual, "FIXTURE_MEMBERSHIP_CHANGED")
    for item in fixture_manifest["files"]:
        h.b.require(h.b.digest_file(Path(item["path"])) == item, "FIXTURE_CHANGED")
    allowlist = h.runtime_allowlist(root)
    argv = [records["boundary"]["path"], "setup", "--root", str(h.ROOT),
            "--fixture-root", str(h.FIXTURES), "--runtime-allowlist", str(allowlist)]
    for flag, role in (("collector", "collector"), ("signer", "signer"),
                       ("verifier", "verifier"), ("consumer", "consumer-probe")):
        argv.extend(["--" + flag + "-exe", records[role]["path"]])
    code = h.run(root, argv, env)
    if code == 0:
        receipt = h.copy_exact(h.ROOT / "setup-receipt.json", root / "SETUP-RECEIPT.json")
        h.b.require((root / "boundary.stdout.txt").read_bytes()
                    == ("SETUP_SEALED " + receipt["sha256"] + "\n").encode(), "SETUP_RECEIPT_MISMATCH")
    return code, {"argv": argv, "setup_only_no_role_launches": True,
                  "root_source_closure": verify_root_closure(),
                  "dependency_closure": h.b.digest_file(DEPENDENCIES),
                  "binary_manifest": h.b.digest_file(h.BUILD / "BINARY-MANIFEST.json"),
                  "fixture_manifest": h.b.digest_file(fixture_root / "FIXTURE-MANIFEST.json")}


def _load_exact_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path.resolve(strict=True))
    if spec is None or spec.loader is None:
        raise RuntimeError("RP02_BOOTSTRAP_MODULE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main() -> int:
    if len(sys.argv) != 3:
        raise SystemExit("BOUNDARY_REFUSED")
    mode, registration_root = sys.argv[1:]

    # Validate the baseline interpreter and live Library capability before
    # importing the prior host implementation or reading synthetic fixtures.
    runtime = _load_exact_module("rp02_python_runtime_binding_v3", RUNTIME_BINDING_PATH)
    dispatch_guard = _load_exact_module("rp02_local_dispatch_guard_v1", DISPATCH_GUARD_PATH)
    runtime.verify_current_runtime()
    dispatch_guard.verify_dispatch(mode, registration_root, Path(__file__))
    global binary_contract
    binary_contract = _load_exact_module(
        "rp02_binary_manifest_contract_v1", CONTROL / "binary_manifest_contract_v1.py")

    sys.path.insert(0, str(CONTROL.resolve(strict=True)))
    import boundary_runner_v4 as prior

    global host
    host = prior.host
    host.BUILD = Path(r"C:\rp02-v3-build-evidence-20261021-v1")
    host.ROOT = Path(r"C:\rp02-synthetic-20261021-v4")
    host.FIXTURES = Path(r"C:\rp02-v3-fixtures-20261021-v1")
    host.SETUP = Path(r"C:\rp02-v3-boundary-setup-evidence-20261021-v1")
    host.EXERCISE = Path(r"C:\rp02-v3-boundary-exercise-evidence-20261021-v1")
    host.CONTROL = BOUNDARY_INBOX
    host.BINDING = host.CONTROL / "BOUNDARY-EXERCISE-BINDING-v1.json"
    host.RUNTIME_PLAN = (GOV / "inbox/20261020/rp02-projection-engineering-v1"
                         / "RUNTIME-PLAN-v1.json")
    runtime.normalize_approved_import_paths(allowed_import_roots=APPLICATION_IMPORT_ROOTS)
    runtime.verify_current_runtime(allowed_import_roots=APPLICATION_IMPORT_ROOTS)
    host.binaries = binaries
    host.setup = setup
    sys.argv = [sys.argv[0], mode]
    return host.main()


if __name__ == "__main__":
    raise SystemExit(main())
