"""Fresh synthetic setup/exercise harness for the V2 Rust boundary."""
from pathlib import Path
import sys

sys.dont_write_bytecode = True
REPO = Path(r"C:\code land\clean-rust")
CONTROL = REPO / "program-infrastructure/governance/rp02_projection_engineering_v1"
sys.path.insert(0, str(CONTROL))

import boundary_runner_v4 as prior

host = prior.host
host.BUILD = Path(r"C:\rp02-v2-build-evidence-20261020-v1")
host.ROOT = Path(r"C:\rp02-synthetic-20261020-v3")
host.FIXTURES = Path(r"C:\rp02-v2-fixtures-20261020-v1")
host.SETUP = Path(r"C:\rp02-v2-boundary-setup-evidence-20261021-v1")
host.EXERCISE = Path(r"C:\rp02-v2-boundary-exercise-evidence-20261021-v1")
host.CONTROL = REPO / "program-infrastructure/governance/inbox/20261020/rp02-projection-boundary-v1"
host.BINDING = host.CONTROL / "BOUNDARY-EXERCISE-BINDING-v1.json"
host.RUNTIME_PLAN = Path(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261020\rp02-projection-engineering-v1\RUNTIME-PLAN-v1.json")


def binaries():
    manifest = host.b.load(host.BUILD / "BINARY-MANIFEST.json")
    host.b.require(manifest.get("schema") == "RP02_ROLE_SEPARATED_BINARIES_V1"
                   and manifest.get("synthetic_only") is True, "ROLE_BUILD_REQUIRED")
    rows = manifest.get("binaries")
    expected = {"collector", "signer", "verifier", "consumer-probe", "boundary", "synthetic-fixtures"}
    host.b.require(isinstance(rows, list) and {x.get("name") for x in rows} == expected,
                   "BINARY_MEMBERSHIP")
    records = {x["name"]: x for x in rows}
    for record in records.values():
        path = Path(record["path"])
        host.b.no_reparse(path)
        host.b.require(host.b.digest_file(path) == {k: record[k] for k in ("path", "bytes", "sha256")},
                       "BINARY_CHANGED")
    return records


def setup(root, records, env):
    h = host
    h.b.require(not h.ROOT.exists(), "SYNTHETIC_ROOT_ALREADY_EXISTS")
    fixture_manifest = h.b.load(Path(r"C:\rp02-v2-fixture-evidence-20261020-v1") / "FIXTURE-MANIFEST.json")
    h.b.require(fixture_manifest.get("root") == str(h.FIXTURES), "FIXTURE_ROOT_CHANGED")
    expected = {x["path"] for x in fixture_manifest["files"]}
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
                  "rust_v2_binary_manifest": h.b.digest_file(h.BUILD / "BINARY-MANIFEST.json"),
                  "fixture_manifest": h.b.digest_file(Path(r"C:\rp02-v2-fixture-evidence-20261020-v1") / "FIXTURE-MANIFEST.json")}


host.binaries = binaries
host.setup = setup

if __name__ == "__main__":
    raise SystemExit(host.main())
