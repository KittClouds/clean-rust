"""Exact Chief-only synthetic setup/exercise harness. No historical input API.

Execution requires an independently registered Library stage, lease and immutable
source bindings. The local exercise transport carries those bindings; it is not
an authorization source. This host wrapper is trusted, never the test consumer.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time

sys.dont_write_bytecode = True
import build_runner_v3 as b

ROOT = Path(r"C:\rp02-synthetic-20261020-v1")
BUILD = Path(r"C:\rp02-build-evidence-20261020-v1")
FIXTURES = Path(r"C:\rp02-fixtures-20261020-v1")
SETUP = Path(r"C:\rp02-setup-evidence-20261020-v1")
EXERCISE = Path(r"C:\rp02-exercise-evidence-20261020-v1")
CONTROL = Path(__file__).resolve().parent.parent / "inbox/20261020/rp02-projection-engineering-v1"
BINDING = CONTROL / "BOUNDARY-EXERCISE-BINDING-v1.json"
RUNTIME_PLAN = CONTROL / "RUNTIME-PLAN-v1.json"
ROLE_NAMES = ("collector", "signer", "verifier", "consumer-probe", "boundary")
MAX_LOG = 65536
MAX_FILE = 2 * 1024 * 1024
MAX_EVIDENCE = 16 * 1024 * 1024
# Prospective bounded OS-runtime candidates, not discovered from test execution.
# Missing optional OS components are not promoted into the set. Any actual image
# outside the exact registered path/size/hash set is refused by the debug gate.
RUNTIME_NAMES = (
    "ntdll.dll", "kernel32.dll", "kernelbase.dll", "ucrtbase.dll", "vcruntime140.dll",
    "vcruntime140_1.dll", "msvcp_win.dll", "msvcrt.dll", "advapi32.dll", "sechost.dll",
    "rpcrt4.dll", "bcrypt.dll", "bcryptprimitives.dll", "cryptbase.dll", "crypt32.dll",
    "ws2_32.dll", "mswsock.dll", "nsi.dll", "dnsapi.dll", "iphlpapi.dll", "win32u.dll",
    "user32.dll", "gdi32.dll", "gdi32full.dll", "imm32.dll", "shcore.dll", "shlwapi.dll",
    "shell32.dll", "combase.dll", "ole32.dll", "oleaut32.dll", "userenv.dll", "profapi.dll",
    "sspicli.dll", "ntmarta.dll", "version.dll", "powrprof.dll", "umpdc.dll", "wintrust.dll",
    "msasn1.dll", "winhttp.dll", "winnsi.dll", "kernel.appcore.dll", "clbcatq.dll",
    "cfgmgr32.dll", "devobj.dll", "winmmbase.dll", "winmm.dll", "uxtheme.dll", "dwmapi.dll",
    "iertutil.dll", "srvcli.dll", "netutils.dll", "netapi32.dll", "wtsapi32.dll",
    "authz.dll", "cryptsp.dll", "rsaenh.dll", "sspicli.dll",
)


def copy_exact(source: Path, destination: Path, max_bytes: int = MAX_FILE) -> dict:
    b.no_reparse(source)
    raw = source.read_bytes()
    b.require(len(raw) <= max_bytes, "EVIDENCE_LIMIT")
    with destination.open("xb") as stream:
        stream.write(raw)
    b.require(b.digest_file(source)["sha256"] == b.digest_file(destination)["sha256"],
              "EVIDENCE_COPY_CHANGED")
    return b.digest_file(destination)


def binaries() -> dict:
    manifest = b.load(BUILD / "BINARY-MANIFEST.json")
    b.require(manifest.get("schema") == "RP02_ROLE_SEPARATED_BINARIES_V1", "ROLE_BUILD_REQUIRED")
    records = {Path(x["path"]).stem: x for x in manifest["binaries"]}
    b.require(set(records) == set(b.BIN_NAMES), "BINARY_MEMBERSHIP")
    for record in records.values():
        b.require(b.digest_file(Path(record["path"]))
                  == {key: record[key] for key in ("path", "bytes", "sha256")}, "BINARY_CHANGED")
    return records


def run(root: Path, argv: list[str], env: dict) -> int:
    out, err = root / "boundary.stdout.txt", root / "boundary.stderr.txt"
    with out.open("xb") as stdout, err.open("xb") as stderr:
        child = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=stdout, stderr=stderr,
                                 cwd=root, env=env, close_fds=True,
                                 creationflags=subprocess.CREATE_NO_WINDOW)
        started = time.monotonic()
        while child.poll() is None:
            if out.stat().st_size > MAX_LOG or err.stat().st_size > MAX_LOG or time.monotonic() - started > 180:
                child.kill()
                child.wait()
                raise b.Refusal("BOUNDARY_SUPERVISOR_LIMIT")
            time.sleep(0.1)
        b.require(out.stat().st_size <= MAX_LOG and err.stat().st_size <= MAX_LOG,
                  "BOUNDARY_SUPERVISOR_LIMIT")
        return child.returncode


def os_binding() -> dict:
    win = sys.getwindowsversion()
    return {"major": win.major, "minor": win.minor, "build": win.build,
            "platform": win.platform, "service_pack": win.service_pack,
            "python": b.digest_file(Path(sys.executable)),
            "processor_architecture": os.environ.get("PROCESSOR_ARCHITECTURE", "UNKNOWN")}


def runtime_allowlist(root: Path) -> Path:
    plan = b.load(RUNTIME_PLAN)
    b.require(set(plan) == {"schema", "images", "absent_optional_candidates"}
              and plan["schema"] == "RP02_CHIEF_PROSPECTIVE_RUNTIME_PLAN_V1", "RUNTIME_PLAN_SCHEMA")
    images = plan["images"]
    missing = plan["absent_optional_candidates"]
    b.require({Path(x["path"]).name for x in images} | set(missing) == set(RUNTIME_NAMES),
              "RUNTIME_PLAN_MEMBERSHIP")
    for record in images:
        source = Path(record["path"])
        b.require(source.parent == Path(r"C:\Windows\System32")
                  and source.name in RUNTIME_NAMES, "RUNTIME_PLAN_PATH")
        b.no_reparse(source)
        actual = b.digest_file(source)
        actual["path"] = actual["path"].lower()
        b.require(actual == record, "RUNTIME_PLAN_SOURCE_CHANGED")
    for name in missing:
        b.require(not (Path(r"C:\Windows\System32") / name).exists(), "RUNTIME_PLAN_ADDITION")
    destination = root / "RUNTIME-ALLOWLIST.json"
    b.save(destination, {"schema": "RP02_SYNTHETIC_RUNTIME_ALLOWLIST_V1", "images": images})
    b.save(root / "RUNTIME-CANDIDATE-STATUS.json", {
        "schema": "RP02_CHIEF_RUNTIME_CANDIDATE_STATUS_V1", "prospective_names": sorted(set(RUNTIME_NAMES)),
        "absent_optional_candidates": missing, "promotion_from_execution_forbidden": True,
        "actual_unbound_image_must_refuse": True})
    return destination


def setup(root: Path, records: dict, env: dict) -> tuple[int, dict]:
    b.require(not ROOT.exists(), "SYNTHETIC_ROOT_ALREADY_EXISTS")
    fm = b.load(Path(r"C:\rp02-functional-evidence-20261020-v1") / "FIXTURE-MANIFEST.json")
    b.require(fm["root"] == str(FIXTURES), "FIXTURE_ROOT_CHANGED")
    expected = {x["path"] for x in fm["files"]}
    actual = {str(p.resolve()) for p in b.tree_files(FIXTURES, set())}
    b.require(actual == expected, "FIXTURE_MEMBERSHIP_CHANGED")
    for record in fm["files"]:
        b.require(b.digest_file(Path(record["path"])) == record, "FIXTURE_CHANGED")
    allowlist = runtime_allowlist(root)
    argv = [records["boundary"]["path"], "setup", "--root", str(ROOT),
            "--fixture-root", str(FIXTURES), "--runtime-allowlist", str(allowlist)]
    for flag, role in (("collector", "collector"), ("signer", "signer"),
                       ("verifier", "verifier"), ("consumer", "consumer-probe")):
        argv.extend(["--" + flag + "-exe", records[role]["path"]])
    code = run(root, argv, env)
    if code == 0:
        receipt = copy_exact(ROOT / "setup-receipt.json", root / "SETUP-RECEIPT.json")
        b.require((root / "boundary.stdout.txt").read_bytes()
                  == ("SETUP_SEALED " + receipt["sha256"] + "\n").encode(), "SETUP_RECEIPT_MISMATCH")
    return code, {"argv": argv, "setup_only_no_role_launches": True}


def exercise(root: Path, records: dict, env: dict) -> tuple[int, dict]:
    binding = b.load(BINDING)
    b.require(binding.get("schema") == "RP02_CHIEF_BOUNDARY_EXERCISE_BINDING_V1", "BINDING_SCHEMA")
    b.require(binding["synthetic_root"] == str(ROOT), "BINDING_ROOT")
    setup_receipt = b.digest_file(SETUP / "SETUP-RECEIPT.json")
    b.require(setup_receipt["sha256"] == binding["setup_id"], "SETUP_BINDING_CHANGED")
    transport = Path(binding["transport_file"])
    b.require(b.digest_file(transport)["sha256"] == binding["transport_id"], "TRANSPORT_CHANGED")
    argv = [records["boundary"]["path"], "exercise", "--root", str(ROOT),
            "--setup-id", binding["setup_id"], "--grant", str(transport),
            "--grant-id", binding["transport_id"], "--engineering-scope-id", binding["engineering_scope_id"]]
    code = run(root, argv, env)
    if code == 0:
        fixed = {"execution-receipt.json": "EXECUTION-RECEIPT.json",
                 "candidate-signer-acl-v1.json": "CANDIDATE-SIGNER-ACL.json",
                 "candidate-verifier-acl-v1.json": "CANDIDATE-VERIFIER-ACL.json",
                 "reports/prepublication.json": "PREPUBLICATION.json",
                 "reports/probe.json": "CONSUMER-PROBE.json"}
        for src, dst in fixed.items():
            copy_exact(ROOT / src, root / dst)
        (root / "packet").mkdir(exist_ok=False)
        for slot in ("payload.json", "receipt.json", "signature.bin", "envelope.json"):
            copy_exact(ROOT / "public/packet" / slot, root / "packet" / slot)
    # A failed role launch may have written private token evidence. Preserve it
    # at the original root; do not guess a success inventory or publish sources.
    return code, {"argv": argv, "scope_binding": b.digest_file(BINDING),
                  "contains_existing_codex_session": False}


def main() -> int:
    b.require(len(sys.argv) == 2 and sys.argv[1] in {"setup", "exercise"}, "ARGUMENT_REFUSED")
    mode = sys.argv[1]
    root = SETUP if mode == "setup" else EXERCISE
    b.checked_parent(root)
    root.mkdir(exist_ok=False)
    code, detail = "PREPARATION_FAILED", {}
    try:
        b.attach_job()
        records = binaries()
        # No inherited Library credentials, PATH, home, proxies or model setup.
        env = {"SystemRoot": r"C:\Windows", "WINDIR": r"C:\Windows",
               "TEMP": str(root), "TMP": str(root)}
        result, detail = {"setup": setup, "exercise": exercise}[mode](root, records, env)
        code = "COMPLETE" if result == 0 else "BOUNDARY_REFUSED_OR_FAILED"
        binaries()
    except b.Refusal as error:
        code = str(error)
    except BaseException:
        code = "INTERNAL_BOUNDARY_HARNESS_FAILURE"
    finally:
        b.save(root / "RUN-RECEIPT.json", {"schema": "RP02_CHIEF_BOUNDARY_STAGE_V1",
               "mode": mode, "code": code, "synthetic_only": True, "historical_access": False,
               "trusted_host_wrapper": True, "consumer_scope": "ACTUAL_SYNTHETIC_LPAC_ONLY",
               "os": os_binding(), "detail": detail})
        files = [b.digest_file(p) for p in sorted(root.rglob("*"), key=str) if p.is_file()]
        b.require(sum(x["bytes"] for x in files) <= MAX_EVIDENCE, "EVIDENCE_LIMIT")
        b.save(root / "FILE-INVENTORY.json", {"schema": "RP02_CHIEF_BOUNDARY_INVENTORY_V1",
               "files": files, "inventory_excludes_itself": True})
    print("BOUNDARY_STAGE_COMPLETE" if code == "COMPLETE" else "BOUNDARY_STAGE_PRESERVED_FAILURE")
    return 0 if code == "COMPLETE" else 2


if __name__ == "__main__":
    raise SystemExit(main())
