"""Relay controller invoked from an elevated, identity-bound Windows custody root."""

import argparse
import ctypes
from hashlib import sha256
import os
from pathlib import Path
import stat
import subprocess
import sys

# The protected host uses -I. Only the already hash-pinned runtime directory is imported.
sys.path.insert(0, str(Path(__file__).resolve().parent))

from qualify_stage5_relay import prepare_synthetic_bundle
from stage5_relay import (
    HEX, IDENTITY, PRODUCTION_PANELS, PRODUCTION_RUN, Gateway, RelayDenied,
    acquire_panels, create_file, digest_file, encode_json, parse_scope, prepare_worker_binding, read_json,
)
from stage5_relay_public_v02 import stage_public_inputs
from stage5_relay_receipts import private_file, seal_worker_result, worker_invocation
from test_stage5_relay import SYNTHETIC_RUN


HERE = Path(__file__).resolve().parent
LIBRARY = Path("C:/ProgramData/Kammi-Library-Custody-v03")
LIBRARY_ACCEPTANCE = "sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7"
WRITER_SHA256 = "407129cb327e4776f1a0d7f66f0f9774b243f17796e6422c26a7c848188451fc"


def load_pinned_json(path, digest):
    data = private_file(path, 1024 * 1024)
    if sha256(data).hexdigest() != digest:
        raise RelayDenied("PRIVATE_HANDOFF_DIGEST_MISMATCH")
    return read_json(data)


def approved_paths(tools):
    return {key: str((tools / relative).resolve(strict=True)) for key, relative in (
        ("python", "python/python.exe"), ("cargo", "cargo/bin/cargo.exe"), ("git", "git/cmd/git.exe")
    )}


def windows_live_gateway(token, *, powershell):
    """Use the accepted local writer and check the live endpoint before sending a bearer."""
    writer = LIBRARY / "runtime/bin/kammi-ledgerd.exe"
    if digest_file(writer) != WRITER_SHA256:
        raise RelayDenied("LIVE_LIBRARY_WRITER_IMAGE_MISMATCH")
    health = read_json((LIBRARY / "review/live-health-v01.json").read_bytes())
    if (
        health["status"] != "HEALTHY" or health["acceptance_identity"] != LIBRARY_ACCEPTANCE or
        health["projection_lag"] != 0 or type(health["writer_pid"]) is not int or health["writer_pid"] < 1
    ):
        raise RelayDenied("LIVE_LIBRARY_WRITER_NOT_ACCEPTED")
    expected_pid = health["writer_pid"]
    system = os.environ["SystemRoot"]
    verifier_env = {"SystemRoot": system, "WINDIR": system, "PATH": str(Path(system) / "System32")}

    def verify_peer(sock):
        address, port = sock.getsockname()
        if address != "127.0.0.1" or sock.getpeername() != ("127.0.0.1", 8765):
            return False
        command = (
            "$ErrorActionPreference='Stop';"
            "$r=@(Get-NetTCPConnection -LocalAddress 127.0.0.1 -RemoteAddress 127.0.0.1 "
            f"-LocalPort 8765 -RemotePort {port} -State Established);"
            f"if($r.Count -ne 1 -or $r[0].OwningProcess -ne {expected_pid}){{exit 1}};"
            f"$p=Get-CimInstance Win32_Process -Filter 'ProcessId = {expected_pid}';"
            "if($null -eq $p -or $p.ExecutablePath -ne "
            "'C:\\ProgramData\\Kammi-Library-Custody-v03\\runtime\\bin\\kammi-ledgerd.exe'){exit 1};"
            "$o=Invoke-CimMethod -InputObject $p -MethodName GetOwnerSid;"
            "if($o.ReturnValue -ne 0 -or $o.Sid -ne 'S-1-5-18'){exit 1}; exit 0"
        )
        try:
            checked = subprocess.run(
                [str(powershell), "-NoProfile", "-NonInteractive", "-Command", command],
                env=verifier_env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL, timeout=12, check=False,
            )
        except subprocess.TimeoutExpired:
            return False
        return checked.returncode == 0

    return Gateway(8765, token, verify_peer)


def assert_plain_root(root):
    for path in (root, *root.parents):
        info = path.lstat()
        if not stat.S_ISDIR(info.st_mode) or (
            getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
        ):
            raise RelayDenied("CUSTODY_PATH_REPARSE_OR_NOT_DIRECTORY")


def prepare_production(root, tools, work_root, public_binding, approval_sha):
    custody = root / "custody"
    approved = load_pinned_json(custody / "production-handoff.json", approval_sha)
    if set(approved) != {
        "schema", "scope", "worker_sid", "worker_task_xml_sha256", "writer_appointment",
        "evaluator_clearance_seal", "worker_qualification_seal", "timeout_seconds",
    } or approved["schema"] != "kammi.e012.stage5-approved-production-handoff.v1":
        raise RelayDenied("PRODUCTION_HANDOFF_SCHEMA_MISMATCH")
    for key in ("writer_appointment", "evaluator_clearance_seal", "worker_qualification_seal"):
        if type(approved[key]) is not str or not IDENTITY.fullmatch(approved[key]):
            raise RelayDenied("PRODUCTION_HANDOFF_IDENTITY_MISMATCH")
    parse_scope(approved["scope"], PRODUCTION_RUN, PRODUCTION_PANELS)
    bundle = root / "input"
    scratch = custody / "public-staging"
    bundle.mkdir()
    scratch.mkdir()
    template, count = stage_public_inputs(
        public_binding, bundle, scratch, tools=approved_paths(tools),
        rustup_home=tools / "rustup", cargo_home=work_root / "cargo-home",
    )
    # The host wrapper verifies the exclusive token-file ACL before this entry point.
    token = private_file(custody / "actor.secret", 1024).decode("ascii").strip()
    powershell = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    gateway = windows_live_gateway(token, powershell=powershell)
    try:
        panel_bytes, exposures = acquire_panels(
            approved["scope"], PRODUCTION_RUN, PRODUCTION_PANELS, gateway,
        )
    finally:
        del gateway, token
    binding = prepare_worker_binding(template, PRODUCTION_PANELS, panel_bytes, bundle)
    proof = {
        "synthetic": False, "run_id": PRODUCTION_RUN, "binding_sha256": digest_file(binding),
        "exposures": exposures, "public_source_files": count, "approval_sha256": approval_sha,
    }
    create_file(custody / "bundle-proof.json", encode_json(proof))


def prepare_synthetic(root, tools, work_root):
    binding, _, exposures, expected = prepare_synthetic_bundle(
        root / "input", tools, work_root / "cargo-home",
    )
    proof = {
        "synthetic": True, "run_id": SYNTHETIC_RUN, "binding_sha256": digest_file(binding),
        "exposures": exposures, "expected_valid_sets": expected,
    }
    create_file(root / "custody/bundle-proof.json", encode_json(proof))


def seal(root, tools, work_root, timeout_seconds):
    proof = read_json(private_file(root / "custody/bundle-proof.json", 128 * 1024))
    binding_path = root / "input/relay-binding.json"
    if digest_file(binding_path) != proof["binding_sha256"]:
        raise RelayDenied("RELEASED_BINDING_DIGEST_MISMATCH")
    sealed = root / "sealed"
    if proof["synthetic"] is True:
        matrix = read_json(private_file(sealed / "label-matrix.json", 4 * 1024 * 1024))
        if matrix["derived_valid_sets"] != proof["expected_valid_sets"]:
            raise RelayDenied("SYNTHETIC_VALID_SET_ORACLE_MISMATCH")
    command = worker_invocation(
        Path(approved_paths(tools)["python"]), HERE, root / "input", work_root,
        root / "worker-result", timeout_seconds=timeout_seconds,
    )
    seal_worker_result(
        sealed, binding_path, command, proof["exposures"],
        synthetic=proof["synthetic"], run_id=proof["run_id"],
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("prepare-synthetic", "prepare-production", "seal"))
    parser.add_argument("root", type=Path)
    parser.add_argument("tools", type=Path)
    parser.add_argument("--work-root", type=Path, required=True)
    parser.add_argument("--public-binding", type=Path)
    parser.add_argument("--approval-sha")
    parser.add_argument("--timeout-seconds", type=int, default=480)
    args = parser.parse_args()
    if os.name != "nt" or not ctypes.windll.shell32.IsUserAnAdmin():
        raise RelayDenied("PROTECTED_RELAY_REQUIRES_ELEVATION")
    assert_plain_root(args.root)
    assert_plain_root(args.root / "custody")
    assert_plain_root(args.work_root)
    if args.work_root.drive.upper() != "D:":
        raise RelayDenied("WORK_ROOT_DRIVE_MISMATCH")
    if args.action == "prepare-synthetic":
        prepare_synthetic(args.root, args.tools, args.work_root)
    elif args.action == "prepare-production":
        if args.public_binding is None or args.approval_sha is None or not HEX.fullmatch(args.approval_sha):
            raise RelayDenied("MISSING_PRODUCTION_APPROVAL_IDENTITY")
        prepare_production(args.root, args.tools, args.work_root, args.public_binding, args.approval_sha)
    else:
        seal(args.root, args.tools, args.work_root, args.timeout_seconds)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, KeyError, TypeError, subprocess.SubprocessError) as exc:
        code = str(exc) if isinstance(exc, RelayDenied) else type(exc).__name__
        print(f"PROTECTED_RELAY_STOP:{code}", file=sys.stderr)
        sys.exit(1)
