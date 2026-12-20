"""Run the production-shaped relay against synthetic panels using the frozen runner."""

import argparse
from copy import deepcopy
import json
import os
from pathlib import Path
import subprocess
import sys

from generate_synthetic_rehearsal import generate_bundle
from stage5_relay import acquire_panels, create_file, digest_file, encode_json, prepare_worker_binding, read_json
from stage5_relay_receipts import seal_worker_result, worker_invocation
from test_stage5_relay import TOKEN, SYNTHETIC_RUN, SyntheticGateway, fixtures


HERE = Path(__file__).resolve().parent


def offline_environment(tools, work, cargo_home):
    root = Path(os.environ["SystemRoot"])
    tmp = work / "tmp"
    tmp.mkdir()
    return {
        "SystemRoot": str(root), "WINDIR": str(root), "SystemDrive": root.drive,
        "ComSpec": str(root / "System32" / "cmd.exe"),
        "PATH": os.pathsep.join(str(path) for path in (
            tools / "cargo/bin", tools / "msvc/bin", tools / "sdk/bin",
            root / "System32", root,
        )),
        "LIB": ";".join(str(tools / entry) for entry in ("msvc/lib", "sdk/lib/ucrt", "sdk/lib/um")),
        "INCLUDE": ";".join(str(tools / entry) for entry in (
            "msvc/include", "sdk/include/ucrt", "sdk/include/um", "sdk/include/shared")),
        "RUSTUP_HOME": str(tools / "rustup"), "CARGO_HOME": str(cargo_home),
        "CARGO_NET_OFFLINE": "true", "CARGO_BUILD_JOBS": "1", "TEMP": str(tmp), "TMP": str(tmp),
    }


def prepare_synthetic_bundle(source, tools, cargo_home):
    paths = {"python": tools / "python/python.exe", "cargo": tools / "cargo/bin/cargo.exe",
             "git": tools / "git/cmd/git.exe"}
    paths = {key: str(path.resolve(strict=True)) for key, path in paths.items()}
    meta = generate_bundle(source, python_path=paths["python"], cargo_path=paths["cargo"],
                           git_path=paths["git"], rustup_home=str(tools / "rustup"), cargo_home=str(cargo_home))
    binding = read_json(Path(meta["binding_path"]).read_bytes())
    template = deepcopy(binding)
    hidden = {}
    for task in template["tasks"]:
        hidden_path = Path(task.pop("hidden")["path"])
        hidden[task["task_id"]] = hidden_path.read_bytes()
        # This directory contains only generated synthetic files under the fresh run root.
        hidden_path.unlink()
    panels, scope = fixtures(hidden)
    with SyntheticGateway(panels, hidden) as gateway:
        panel_bytes, exposures = acquire_panels(scope, SYNTHETIC_RUN, panels, gateway.client())
        if len(gateway.calls) != 4 or any(not entry[2] for entry in gateway.calls):
            raise ValueError("SYNTHETIC_SCOPE_CONTACT_MISMATCH")
    binding_path = prepare_worker_binding(template, panels, panel_bytes, source)
    return binding_path, paths, exposures, meta["expected_valid_sets"]


def run(root, tools):
    root.mkdir()
    tools = tools.resolve(strict=True)
    work, result, sealed, source = (root / name for name in ("work", "worker-result", "sealed", "input"))
    for path in (work, result, sealed):
        path.mkdir()
    cargo_home = work / "cargo-home"
    cargo_home.mkdir()
    binding_path, paths, exposures, expected = prepare_synthetic_bundle(source, tools, cargo_home)
    env = offline_environment(tools, work, cargo_home)
    argv = worker_invocation(Path(paths["python"]), HERE, source, work, result, timeout_seconds=480)
    if any(TOKEN in argument for argument in argv) or TOKEN in encode_json(env).decode():
        raise ValueError("CREDENTIAL_FOUND_IN_WORKER_LAUNCH")
    if TOKEN.encode() in binding_path.read_bytes():
        raise ValueError("CREDENTIAL_FOUND_IN_WORKER_BINDING")
    with (root / "worker-launch.log").open("xb") as log:
        worker = subprocess.run(argv, env=env, cwd=work, stdout=log, stderr=subprocess.STDOUT,
                                timeout=495, stdin=subprocess.DEVNULL, check=False)
    if worker.returncode != 0:
        raise ValueError("SYNTHETIC_WORKER_EXIT_FAILURE")

    powershell = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    report = subprocess.run(
        [str(powershell), "-NoProfile", "-NonInteractive", "-File",
         str(HERE / "Copy-E012RelayResultWindows-v01.ps1"), "-WorkerResultRoot", str(result),
         "-PrivateSealRoot", str(sealed)],
        check=True, capture_output=True, timeout=45,
    )
    pinned = read_json(report.stdout)
    for path, record in pinned.items():
        if digest_file(sealed / path) != record["sha256"] or record["link_count"] != 1:
            raise ValueError("PINNED_COPY_DIGEST_MISMATCH")
    receipt = seal_worker_result(sealed, binding_path, argv, exposures, synthetic=True, run_id=SYNTHETIC_RUN)
    if read_json((sealed / "label-matrix.json").read_bytes())["derived_valid_sets"] != expected:
        raise ValueError("SYNTHETIC_VALID_SET_ORACLE_MISMATCH")
    try:
        seal_worker_result(sealed, binding_path, argv, exposures, synthetic=True, run_id=SYNTHETIC_RUN)
    except FileExistsError:
        pass
    else:
        raise ValueError("RELAY_RECEIPT_OVERWRITE_ALLOWED")
    summary = {
        "status": receipt["status"], "stage5_executed": False, "live_library_contact": False,
        "windows_worker_isolation_qualified_by_this_run": False, "panel_requests_verified": len(exposures),
        "checks_verified": receipt["checks_verified"], "synthetic_valid_sets_matched": True,
        "credential_excluded_from_child": True, "receipt_overwrite_denied": True,
        "relay_receipt_sha256": digest_file(sealed / "relay-receipt.json"),
        "handle_pinned_copies": pinned,
    }
    create_file(root / "qualification.json", encode_json(summary))
    return summary


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("offline_tools_payload", type=Path)
    arguments = parser.parse_args()
    try:
        print(json.dumps(run(arguments.root.resolve(), arguments.offline_tools_payload), indent=2))
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        print(f"Synthetic relay qualification failed: {type(exc).__name__}: {exc}", file=sys.stderr)
        sys.exit(1)
