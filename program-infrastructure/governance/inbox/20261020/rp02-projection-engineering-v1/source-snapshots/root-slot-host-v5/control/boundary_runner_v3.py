"""New synthetic root/principals after preserved V1 path-check refusal."""
from pathlib import Path
import sys
sys.dont_write_bytecode = True
import boundary_runner_v2 as v2
v2.v1.BUILD = Path(r"C:\rp02-build-evidence-20261020-v3")
v2.v1.ROOT = Path(r"C:\rp02-synthetic-20261020-v2")
v2.v1.FIXTURES = Path(r"C:\rp02-fixtures-20261020-v2")
v2.v1.SETUP = Path(r"C:\rp02-setup-evidence-20261020-v2")
v2.v1.EXERCISE = Path(r"C:\rp02-exercise-evidence-20261020-v2")
v2.v1.BINDING = v2.v1.CONTROL / "BOUNDARY-EXERCISE-BINDING-v2.json"
def setup(root, records, env):
    host = v2.v1
    host.b.require(not host.ROOT.exists(), "SYNTHETIC_ROOT_ALREADY_EXISTS")
    fixture = host.b.load(Path(r"C:\rp02-functional-evidence-20261020-v2") / "FIXTURE-MANIFEST.json")
    host.b.require(fixture["root"] == str(host.FIXTURES), "FIXTURE_ROOT_CHANGED")
    host.b.require({x["path"] for x in fixture["files"]}
                   == {str(p.resolve()) for p in host.b.tree_files(host.FIXTURES, set())},
                   "FIXTURE_MEMBERSHIP_CHANGED")
    for record in fixture["files"]:
        host.b.require(host.b.digest_file(Path(record["path"])) == record, "FIXTURE_CHANGED")
    allowlist = host.runtime_allowlist(root)
    argv = [records["boundary"]["path"], "setup", "--root", str(host.ROOT),
            "--fixture-root", str(host.FIXTURES), "--runtime-allowlist", str(allowlist)]
    for flag, role in (("collector", "collector"), ("signer", "signer"),
                       ("verifier", "verifier"), ("consumer", "consumer-probe")):
        argv.extend(["--" + flag + "-exe", records[role]["path"]])
    code = host.run(root, argv, env)
    if code == 0:
        receipt = host.copy_exact(host.ROOT / "setup-receipt.json", root / "SETUP-RECEIPT.json")
        host.b.require((root / "boundary.stdout.txt").read_bytes()
                       == ("SETUP_SEALED " + receipt["sha256"] + "\n").encode(), "SETUP_RECEIPT_MISMATCH")
    return code, {"argv": argv, "setup_only_no_role_launches": True,
                  "preserved_predecessor": "RP02_SYNTHETIC_ISOLATION_SETUP_V1"}


v2.v1.setup = setup
if __name__ == "__main__":
    raise SystemExit(v2.v1.main())
