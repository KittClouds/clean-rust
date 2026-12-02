"""Bounded source-only fixture, LPAC setup, and LPAC exercise stages."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import subprocess
import sys
import time
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
HERE = GOV / "rp02_projection_test_stage_v1"
RUNTIME_BINDING = GOV / "rp02_projection_boundary_v2/python_runtime_binding_v4.py"
PREVIOUS_RUNTIME_PLAN = Path(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261020\rp02-projection-engineering-v1\RUNTIME-PLAN-v1.json")
INTERMEDIATE_RUNTIME_PLAN = INBOX / "RUNTIME-PLAN-v2.json"
RUNTIME_PLAN = Path(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261021\rp02-projection-boundary-v2\RUNTIME-PLAN-v3.json")
RUNTIME_PLAN_PROVENANCE = INBOX / "RUNTIME-PLAN-REFRESH-PROVENANCE-v1.json"
BUILD_OUT = Path(r"C:\rp02-v3-build-evidence-20261021-v4")
BUILD_MANIFEST = BUILD_OUT / "BINARY-MANIFEST.json"
FIXTURES = Path(r"C:\rp02-v3-fixtures-20261021-v11")
FIXTURE_EVIDENCE = Path(r"C:\rp02-v3-fixture-evidence-20261021-v11")
BOUNDARY_ROOT = Path(r"C:\rp02-synthetic-20261021-v11")
SETUP_EVIDENCE = Path(r"C:\rp02-v3-boundary-setup-evidence-20261021-v11")
EXERCISE_EVIDENCE = Path(r"C:\rp02-v3-boundary-exercise-evidence-20261021-v11")
BINDING_PATH = INBOX / "BOUNDARY-EXERCISE-BINDING-v11.json"
TRANSPORT_PATH = INBOX / "SYNTHETIC-EXERCISE-TRANSPORT-v11.json"
SCOPE_PATH = INBOX / "BOUNDARY-EXERCISE-SCOPE-v11.json"
SYNTHETIC_CANARIES = (
    b"SYNTHETIC_FORBIDDEN_TERM",
    b"SECRET_ROW",
    b"C:\\synthetic\\exception-canary",
)
MAX_LOG_BYTES = 65_536
MAX_EVIDENCE_BYTES = 4 * 1024 * 1024
PROCESS_RESULTS: list[dict] = []


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path.resolve(strict=True))
    if spec is None or spec.loader is None:
        raise RuntimeError("EXACT_MODULE_UNAVAILABLE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def fail_if(ok: bool, code: str) -> None:
    if not ok:
        raise RuntimeError(code)


def no_reparse(path: Path) -> None:
    absolute = path.absolute()
    current = Path(absolute.anchor)
    for part in absolute.parts[1:]:
        current = current / part
        try:
            info = current.lstat()
        except FileNotFoundError:
            break
        if current.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
            raise RuntimeError("REPARSE_PATH_REFUSED")


def identity(path: Path) -> dict:
    no_reparse(path)
    absolute = path.absolute()
    resolved = absolute.resolve(strict=True)
    fail_if(resolved == absolute, "PATH_ALIAS_REFUSED")
    with resolved.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(resolved), "bytes": resolved.stat().st_size, "sha256": "sha256:" + digest}


def canonical(value) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False,
                      allow_nan=False).encode("utf-8")


def strict_bytes(raw: bytes):
    def pairs(items):
        result = {}
        for key, value in items:
            if key in result:
                raise RuntimeError("DUPLICATE_JSON_KEY")
            result[key] = value
        return result
    return json.loads(raw, object_pairs_hook=pairs,
                      parse_constant=lambda _: (_ for _ in ()).throw(RuntimeError("NONFINITE_JSON")))


def strict(path: Path):
    no_reparse(path)
    raw = path.read_bytes()
    if len(raw) > MAX_EVIDENCE_BYTES:
        raise RuntimeError("EVIDENCE_LIMIT")
    return strict_bytes(raw)


def write_new(path: Path, raw: bytes) -> None:
    fail_if(len(raw) <= MAX_EVIDENCE_BYTES, "EVIDENCE_LIMIT")
    path.parent.mkdir(parents=True, exist_ok=True)
    no_reparse(path.parent)
    with path.open("xb") as stream:
        stream.write(raw)
        stream.flush()
        os.fsync(stream.fileno())


def write_json(path: Path, value) -> None:
    write_new(path, canonical(value))


def require_empty_output(root: Path) -> None:
    no_reparse(root)
    fail_if(root.is_dir() and not any(root.iterdir()), "OUTPUT_ROOT_NOT_EMPTY")


def write_process_results(root: Path) -> None:
    write_json(root / "PROCESS-RESULTS.json", {
        "schema": "RP02_SYNTHETIC_CHILD_PROCESS_RESULTS_V1",
        "processes": PROCESS_RESULTS,
        "raw_stdout_or_stderr_published": False,
    })


def tree_files(root: Path, limit: int = 32) -> list[Path]:
    no_reparse(root)
    result = []
    for current, directories, names in os.walk(root, followlinks=False):
        current_path = Path(current)
        retained = []
        for name in sorted(directories):
            child = current_path / name
            no_reparse(child)
            retained.append(name)
        directories[:] = retained
        for name in sorted(names):
            child = current_path / name
            no_reparse(child)
            if not child.is_file():
                raise RuntimeError("NONFILE_TREE_MEMBER")
            result.append(child.resolve(strict=True))
            if len(result) > limit:
                raise RuntimeError("TREE_MEMBER_LIMIT")
    return sorted(result, key=lambda item: str(item).casefold())


def save_inventory(root: Path, expected: list[str]) -> dict:
    rows = []
    for path in tree_files(root, len(expected) + 1):
        relative = path.relative_to(root.resolve(strict=True)).as_posix()
        if relative == "FILE-INVENTORY.json":
            continue
        rows.append({"path": str(path), "bytes": path.stat().st_size,
                     "sha256": "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()})
    actual_names = {Path(row["path"]).relative_to(root.resolve(strict=True)).as_posix() for row in rows}
    fail_if(actual_names == set(expected) - {"FILE-INVENTORY.json"}, "OUTPUT_MEMBERSHIP_MISMATCH")
    inventory = {"schema": "RP02_SYNTHETIC_STAGE_FILE_INVENTORY_V1",
                 "inventory_excludes_self": True, "files": rows}
    write_json(root / "FILE-INVENTORY.json", inventory)
    return inventory


def scan_output_canaries(root: Path) -> dict:
    hits = []
    for path in tree_files(root, 64):
        if path.name == "OUTPUT-CANARY-AUDIT.json":
            continue
        raw = path.read_bytes()
        for canary in SYNTHETIC_CANARIES:
            if canary in raw:
                hits.append({"file": path.name, "canary_sha256": hashlib.sha256(canary).hexdigest()})
    return {"schema": "RP02_SYNTHETIC_OUTPUT_CANARY_AUDIT_V1",
            "status": "PASS" if not hits else "FAIL", "canary_hits": hits,
            "consumer_packet_only": False, "historical_access": False}


def run_bounded(root: Path, name: str, argv: list[str], timeout: float = 180.0) -> tuple[int, bytes, bytes]:
    scratch = root / "work"
    scratch.mkdir(exist_ok=True)
    no_reparse(scratch)
    out = scratch / (name + ".stdout.private")
    err = scratch / (name + ".stderr.private")
    no_reparse(Path(argv[0]))
    system_root = os.environ.get("SystemRoot", r"C:\Windows")
    env = {"SystemRoot": system_root, "WINDIR": system_root,
           "TEMP": str(scratch), "TMP": str(scratch), "LOCALAPPDATA": str(scratch)}
    child = None
    try:
        with out.open("xb") as stdout, err.open("xb") as stderr:
            child = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=stdout, stderr=stderr,
                                     cwd=str(root), env=env, close_fds=True,
                                     creationflags=subprocess.CREATE_NO_WINDOW)
            deadline = time.monotonic() + timeout
            while child.poll() is None:
                if (out.stat().st_size > MAX_LOG_BYTES or err.stat().st_size > MAX_LOG_BYTES
                        or time.monotonic() > deadline):
                    child.kill()
                    child.wait(timeout=5)
                    raise RuntimeError("BOUNDED_CHILD_LIMIT")
                time.sleep(0.05)
        fail_if(out.stat().st_size <= MAX_LOG_BYTES and err.stat().st_size <= MAX_LOG_BYTES,
                "BOUNDED_CHILD_OUTPUT_LIMIT")
        stdout_bytes, stderr_bytes = out.read_bytes(), err.read_bytes()
        result = (child.returncode, stdout_bytes, stderr_bytes)
        PROCESS_RESULTS.append({
            "program": Path(argv[0]).name,
            "returncode": child.returncode,
            "stdout_bytes": len(stdout_bytes),
            "stdout_sha256": "sha256:" + hashlib.sha256(stdout_bytes).hexdigest(),
            "stderr_bytes": len(stderr_bytes),
            "stderr_sha256": "sha256:" + hashlib.sha256(stderr_bytes).hexdigest(),
            "raw_output_published": False,
        })
        return result
    finally:
        if child is not None and child.poll() is None:
            child.kill()
            child.wait(timeout=5)
        for private_file in (out, err):
            try:
                private_file.unlink()
            except FileNotFoundError:
                pass


def exact_scope(mode: str, registration: Path, dispatch) -> tuple[dict, Path, Path]:
    scope_path = registration / "CHIEF-EXACT-SCOPE.json"
    operation = strict(scope_path)
    binding = dispatch.STAGES[mode]
    fail_if(operation.get("stage_id") == binding["stage_id"]
            and operation.get("attempt_id") == binding["attempt_id"]
            and operation.get("registration_root") == str(binding["registration_root"])
            and operation.get("output_root") == str(binding["output_root"])
            and operation.get("expected_outputs") == dispatch.expected_outputs(mode)
            and operation.get("synthetic_only") is True
            and operation.get("historical_access") is False
            and operation.get("model_execution") is False,
            "CHIEF_SCOPE_MISMATCH")
    return operation, scope_path, binding["output_root"]


def binary_map() -> tuple[dict, dict]:
    manifest = strict(BUILD_MANIFEST)
    fail_if(manifest.get("schema") == "RP02_ROLE_SEPARATED_BINARIES_V1"
            and manifest.get("synthetic_only") is True, "BINARY_MANIFEST_SCOPE")
    records = {Path(row.get("path", "")).stem: row for row in manifest.get("binaries", [])}
    fail_if(set(records) == {"boundary", "collector", "consumer-probe", "signer", "synthetic-fixtures", "verifier"},
            "BINARY_MEMBERSHIP")
    for name, row in records.items():
        actual = identity(Path(row["path"]))
        fail_if({key: row.get(key) for key in ("path", "bytes", "sha256")} == actual
                and Path(row["path"]).parent == BUILD_OUT / "bins", "BINARY_IDENTITY")
    fail_if({row["path"].casefold() for row in records.values()} ==
            {str(path).casefold() for path in tree_files(BUILD_OUT / "bins", 16)}, "BINARY_DIRECTORY_MEMBERSHIP")
    return manifest, records


def fixture_stage(root: Path, operation: dict, dispatch) -> dict:
    require_empty_output(root)
    fail_if(not FIXTURES.exists(), "FIXTURE_CREATE_ONLY_SLOT")
    _, binaries = binary_map()
    rc, stdout, stderr = run_bounded(root, "fixture-generator",
                                     [binaries["synthetic-fixtures"]["path"], str(FIXTURES)], timeout=60.0)
    fail_if(rc == 0 and stdout == b"SYNTHETIC_FIXTURES_CREATED\n" and not stderr,
            "FIXTURE_GENERATOR_FAILED")
    expected = {"manifest-id.txt", "synthetic-input/manifest.json",
                "synthetic-input/synthetic-source-00000001.json"}
    files = tree_files(FIXTURES, 8)
    actual = {path.relative_to(FIXTURES.resolve(strict=True)).as_posix() for path in files}
    fail_if(actual == expected, "FIXTURE_MEMBERSHIP")
    rows = [identity(path) for path in files]
    fixture_manifest = {"schema": "RP02_SYNTHETIC_FIXTURE_INVENTORY_V1",
                        "root": str(FIXTURES), "files": rows}
    output_manifest = root / "FIXTURE-MANIFEST.json"
    write_json(output_manifest, fixture_manifest)
    write_process_results(root)
    receipt = {"schema": "RP02_SYNTHETIC_FIXTURE_STAGE_RECEIPT_V1", "status": "COMPLETE",
               "fixture_manifest": identity(output_manifest), "fixture_root_file_count": len(rows),
               "synthetic_only": True, "historical_access": False, "model_execution": False}
    write_json(root / "RUN-RECEIPT.json", receipt)
    save_inventory(root, dispatch.expected_outputs("fixtures"))
    return receipt


def runtime_allowlist(root: Path) -> dict:
    plan = strict(RUNTIME_PLAN)
    provenance = strict(RUNTIME_PLAN_PROVENANCE)
    fail_if(set(plan) == {"schema", "images", "absent_optional_candidates"}
            and plan.get("schema") == "RP02_CHIEF_PROSPECTIVE_RUNTIME_PLAN_V1"
            and isinstance(plan.get("images"), list) and len(plan["images"]) == 58
            and provenance.get("schema") == "RP02_RUNTIME_PLAN_REFRESH_PROVENANCE_V1"
            and provenance.get("prior_plan") == identity(PREVIOUS_RUNTIME_PLAN)
            and provenance.get("intermediate_plan") == identity(INTERMEDIATE_RUNTIME_PLAN)
            and provenance.get("current_plan") == identity(RUNTIME_PLAN)
            and provenance.get("changed_images_from_prior") == 44
            and provenance.get("image_count") == len(plan["images"])
            and provenance.get("synthetic_only") is True
            and provenance.get("historical_access") is False
            and provenance.get("model_execution") is False,
            "RUNTIME_PLAN_SCHEMA")
    case_only_differences = 0
    for row in plan["images"]:
        actual = identity(Path(row["path"]))
        fail_if(set(row) == {"path", "bytes", "sha256"}
                and row["path"].casefold() == actual["path"].casefold()
                and row["bytes"] == actual["bytes"] and row["sha256"] == actual["sha256"],
                "RUNTIME_DLL_IDENTITY")
        case_only_differences += int(row["path"] != actual["path"])
    allowlist = {"schema": "RP02_SYNTHETIC_RUNTIME_ALLOWLIST_V1", "images": plan["images"]}
    path = root / "RUNTIME-ALLOWLIST.json"
    write_json(path, allowlist)
    return {"path": str(path), "identity": identity(path), "image_count": len(plan["images"]),
            "path_comparison": "Windows case-insensitive exact path; byte count and SHA-256 exact",
            "case_only_path_differences": case_only_differences,
            "plan_identity": identity(RUNTIME_PLAN)}


def setup_stage(root: Path, operation: dict, dispatch) -> dict:
    require_empty_output(root)
    fail_if(not BOUNDARY_ROOT.exists(), "BOUNDARY_SETUP_CREATE_ONLY_SLOT")
    _, binaries = binary_map()
    fixture_manifest_path = FIXTURE_EVIDENCE / "FIXTURE-MANIFEST.json"
    fixture_manifest = strict(fixture_manifest_path)
    fail_if(fixture_manifest.get("schema") == "RP02_SYNTHETIC_FIXTURE_INVENTORY_V1"
            and fixture_manifest.get("root") == str(FIXTURES), "FIXTURE_MANIFEST_BINDING")
    expected = {row["path"].casefold(): row for row in fixture_manifest["files"]}
    actual = {str(path).casefold(): identity(path) for path in tree_files(FIXTURES, 8)}
    fail_if(actual == expected, "FIXTURE_BYTES_CHANGED")
    runtime = runtime_allowlist(root)
    argv = [binaries["boundary"]["path"], "setup", "--root", str(BOUNDARY_ROOT),
            "--fixture-root", str(FIXTURES), "--collector-exe", binaries["collector"]["path"],
            "--signer-exe", binaries["signer"]["path"], "--verifier-exe", binaries["verifier"]["path"],
            "--consumer-exe", binaries["consumer-probe"]["path"],
            "--runtime-allowlist", runtime["path"]]
    rc, stdout, stderr = run_bounded(root, "boundary-setup", argv, timeout=240.0)
    fail_if(rc == 0 and not stderr and stdout.startswith(b"SETUP_SEALED sha256:"), "BOUNDARY_SETUP_FAILED")
    setup_receipt_path = BOUNDARY_ROOT / "setup-receipt.json"
    receipt_raw = setup_receipt_path.read_bytes()
    receipt = strict_bytes(receipt_raw)
    fail_if(canonical(receipt) == receipt_raw, "SETUP_RECEIPT_CANONICAL")
    setup_id = "sha256:" + hashlib.sha256(receipt_raw).hexdigest()
    fail_if(stdout == f"SETUP_SEALED {setup_id}\n".encode("ascii"), "SETUP_ID_MISMATCH")
    fail_if(receipt.get("schema") == "RP02_SYNTHETIC_WINDOWS_SETUP_V1"
            and receipt.get("synthetic_root") == str(BOUNDARY_ROOT)
            and receipt.get("setup_only_no_process_launches") is True
            and receipt.get("loopback_exemptions_absent") is True, "SETUP_RECEIPT_SCOPE")
    principals = receipt.get("principals", [])
    fail_if(len(principals) == 4
            and {row.get("role") for row in principals} == {"collector", "signer", "verifier", "consumer"}
            and len({row.get("sid") for row in principals}) == 4, "PRINCIPAL_SEPARATION")
    fail_if(receipt.get("runtime_allowlist_sha256") == runtime["identity"]["sha256"], "RUNTIME_ALLOWLIST_BINDING")
    write_new(root / "SETUP-RECEIPT.json", receipt_raw)
    write_process_results(root)
    run_receipt = {"schema": "RP02_SYNTHETIC_BOUNDARY_SETUP_STAGE_RECEIPT_V1",
                   "status": "COMPLETE", "setup_id": setup_id,
                   "setup_receipt": identity(root / "SETUP-RECEIPT.json"),
                   "runtime_allowlist": runtime, "fixture_manifest": identity(fixture_manifest_path),
                   "roles_created": sorted(row["role"] for row in principals),
                   "role_launches": False, "synthetic_only": True,
                   "historical_access": False, "model_execution": False}
    write_json(root / "RUN-RECEIPT.json", run_receipt)
    save_inventory(root, dispatch.expected_outputs("setup"))
    return run_receipt


def exercise_stage(root: Path, operation: dict, dispatch) -> dict:
    require_empty_output(root)
    _, binaries = binary_map()
    setup_receipt_path = SETUP_EVIDENCE / "SETUP-RECEIPT.json"
    setup_raw = setup_receipt_path.read_bytes()
    setup_id = "sha256:" + hashlib.sha256(setup_raw).hexdigest()
    setup = strict_bytes(setup_raw)
    binding = strict(BINDING_PATH)
    transport_raw = TRANSPORT_PATH.read_bytes()
    transport_id = "sha256:" + hashlib.sha256(transport_raw).hexdigest()
    transport = strict_bytes(transport_raw)
    scope = strict(SCOPE_PATH)
    scope_id = scope.get("scope_id")
    fail_if(setup.get("schema") == "RP02_SYNTHETIC_WINDOWS_SETUP_V1"
            and binding.get("setup_id") == setup_id
            and binding.get("transport_id") == transport_id
            and binding.get("transport_file") == str(TRANSPORT_PATH)
            and binding.get("engineering_scope_id") == scope_id
            and transport.get("setup_id") == setup_id
            and transport.get("engineering_scope_id") == scope_id
            and transport.get("synthetic_execution_authorized") is True
            and operation.get("operation_limits", {}).get("engineering_scope_id") == scope_id,
            "EXERCISE_BINDING_MISMATCH")
    fail_if(scope.get("schema") == "RP02_SYNTHETIC_BOUNDARY_EXERCISE_SCOPE_V1"
            and scope.get("scope_id", "").startswith("sha256:"), "EXERCISE_SCOPE_SCHEMA")
    argv = [binaries["boundary"]["path"], "exercise", "--root", str(BOUNDARY_ROOT),
            "--setup-id", setup_id, "--grant", str(TRANSPORT_PATH),
            "--grant-id", transport_id, "--engineering-scope-id", scope_id]
    rc, stdout, stderr = run_bounded(root, "boundary-exercise", argv, timeout=300.0)
    fail_if(rc == 0 and stdout == b"SYNTHETIC_BOUNDARY_PASS\n" and not stderr,
            "BOUNDARY_EXERCISE_FAILED")
    write_process_results(root)

    private_receipt_path = BOUNDARY_ROOT / "execution-receipt.json"
    private_receipt_raw = private_receipt_path.read_bytes()
    private_receipt = strict_bytes(private_receipt_raw)
    fail_if(canonical(private_receipt) == private_receipt_raw, "PRIVATE_RECEIPT_CANONICAL")
    required_true = (
        "collector_lpac_token_validated", "signer_lpac_token_validated",
        "verifier_lpac_token_validated", "consumer_lpac_token_validated",
        "independent_verifier_passed", "broker_packet_verification_passed",
        "executing_roles_runtime_debug_closure_complete", "memory_target_created_suspended_never_resumed",
        "consumer_candidate_denied_before_verification", "create_only_publication_completed",
        "synthetic_consumer_probes_passed", "owned_suspended_collector_terminated",
        "inert_loopback_endpoint_confirmed", "inert_ipv9_tcp_udp4_udp6_endpoints_confirmed",
    )
    fail_if(private_receipt.get("schema") == "RP02_SYNTHETIC_WINDOWS_EXECUTION_RECEIPT_V1"
            and private_receipt.get("code") == "SYNTHETIC_BOUNDARY_PASS"
            and private_receipt.get("engineering_scope_id") == scope_id
            and all(private_receipt.get(key) is True for key in required_true)
            and private_receipt.get("historical_access_authorized") is False
            and private_receipt.get("contains_existing_codex_session") is False,
            "PRIVATE_EXECUTION_RECEIPT_INVALID")
    token_evidence = private_receipt.get("private_token_evidence")
    fail_if(isinstance(token_evidence, list) and len(token_evidence) == 6
            and all(row.get("schema") == "RP02_SYNTHETIC_PRIVATE_TOKEN_EVIDENCE_V1"
                    and row.get("token", {}).get("lpac_access_semantics_verified") is True
                    and row.get("token", {}).get("primary_duplicate_consistent") is True
                    for row in token_evidence), "ROLE_TOKEN_EVIDENCE")

    private_files = {
        "candidate-signer-acl-v1.json": "CANDIDATE-SIGNER-ACL.json",
        "candidate-verifier-acl-v1.json": "CANDIDATE-VERIFIER-ACL.json",
        "reports/prepublication.json": "PREPUBLICATION.json",
        "reports/probe.json": "CONSUMER-PROBE.json",
    }
    for source, destination in private_files.items():
        raw = (BOUNDARY_ROOT / source).read_bytes()
        parsed = strict_bytes(raw)
        fail_if(canonical(parsed) == raw, "PRIVATE_OUTPUT_CANONICAL")
        if destination == "PREPUBLICATION.json":
            fail_if(parsed == {"code": "PREPUBLICATION_DENIED", "token_validated": True,
                               "candidate_read_denied": True, "public_packet_absent": True},
                    "PREPUBLICATION_PROBE")
        if destination == "CONSUMER-PROBE.json":
            expected_keys = {"code", "token_validated", "public_metadata_read", "direct_denied",
                             "traversal_denied", "junction_denied", "cas_denied", "log_denied",
                             "admin_denied", "key_denied", "process_memory_denied", "network_denied",
                             "ipv9_network_denied", "udp4_denied", "udp6_denied", "child_shell_denied"}
            fail_if(set(parsed) == expected_keys and parsed.get("code") == "SYNTHETIC_PROBES_PASS"
                    and all(parsed.get(key) is True for key in expected_keys - {"code"}),
                    "CONSUMER_PROBE")
        if destination.startswith("CANDIDATE-"):
            fail_if(parsed.get("schema") == "RP02_SYNTHETIC_CANDIDATE_ACL_STAGE_V1",
                    "CANDIDATE_ACL_SCHEMA")
        write_new(root / destination, raw)

    packet_root = BOUNDARY_ROOT / "public/packet"
    (root / "packet").mkdir(exist_ok=False)
    for name in ("payload.json", "receipt.json", "signature.bin", "envelope.json"):
        raw = (packet_root / name).read_bytes()
        fail_if(len(raw) <= 1_048_576, "PUBLIC_PACKET_LIMIT")
        write_new(root / "packet" / name, raw)

    canary_audit = scan_output_canaries(root)
    fail_if(canary_audit["status"] == "PASS", "PUBLIC_OUTPUT_CANARY_DETECTED")
    write_json(root / "OUTPUT-CANARY-AUDIT.json", canary_audit)
    redacted_execution = {
        "schema": "RP02_SYNTHETIC_BOUNDARY_EXECUTION_SUMMARY_V1",
        "status": "PASS", "setup_id": setup_id, "engineering_scope_id": scope_id,
        "private_execution_receipt_sha256": "sha256:" + hashlib.sha256(private_receipt_raw).hexdigest(),
        "private_token_evidence_sha256": "sha256:" + hashlib.sha256(canonical(token_evidence)).hexdigest(),
        "validated_role_token_count": len(token_evidence),
        "role_tokens_validated": True, "consumer_probes_passed": True,
        "historical_access": False, "model_execution": False,
    }
    write_json(root / "EXECUTION-RECEIPT.json", redacted_execution)
    receipt = {"schema": "RP02_SYNTHETIC_BOUNDARY_EXERCISE_STAGE_RECEIPT_V1",
               "status": "COMPLETE", "scope_id": scope_id, "setup_id": setup_id,
               "transport_identity": identity(TRANSPORT_PATH),
               "private_execution_receipt_sha256": redacted_execution["private_execution_receipt_sha256"],
               "consumer_probe": strict(root / "CONSUMER-PROBE.json"),
               "output_canary_audit": canary_audit,
               "role_launches": True, "external_network": False,
               "only_inert_loopback_endpoints": True,
               "synthetic_only": True, "historical_access": False, "model_execution": False}
    write_json(root / "RUN-RECEIPT.json", receipt)
    scan = scan_output_canaries(root)
    fail_if(scan["status"] == "PASS", "RECEIPT_CANARY_DETECTED")
    inventory = save_inventory(root, dispatch.expected_outputs("exercise"))
    return {"receipt": receipt, "inventory_count": len(inventory["files"])}


def main() -> int:
    if len(sys.argv) != 3:
        raise SystemExit("BOUNDARY_STAGE_REFUSED")
    mode, registration_text = sys.argv[1:]
    dispatch = load_module("rp02_boundary_dispatch_v20", HERE / "dispatch_guard_v20.py")
    runtime = load_module("rp02_boundary_python_runtime_v4", RUNTIME_BINDING)
    runtime.verify_current_runtime()
    registration = Path(registration_text)
    operation, _, output_root = exact_scope(mode, registration, dispatch)
    dispatch.verify_dispatch(mode, str(registration), Path(__file__))
    # Grant/dispatch bind an absent create-only destination before its creation.
    no_reparse(output_root)
    fail_if(output_root.exists(), "OUTPUT_ROOT_ALREADY_EXISTS")
    output_root.mkdir(parents=True, exist_ok=False)
    no_reparse(output_root)
    if mode == "fixtures":
        result = fixture_stage(output_root, operation, dispatch)
    elif mode == "setup":
        result = setup_stage(output_root, operation, dispatch)
    elif mode == "exercise":
        result = exercise_stage(output_root, operation, dispatch)
    else:
        raise RuntimeError("BOUNDARY_STAGE_MODE")
    # Recheck exact output membership after the terminal receipt is written.
    all_files = tree_files(output_root, len(dispatch.expected_outputs(mode)) + 1)
    names = {path.relative_to(output_root.resolve(strict=True)).as_posix() for path in all_files}
    fail_if(names == set(dispatch.expected_outputs(mode)), "FINAL_OUTPUT_INVENTORY_MISMATCH")
    print(json.dumps({"stage": mode, "status": "STAGE_COMPLETE",
                      "output_count": len(all_files), "historical_access": False,
                      "model_execution": False}, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        exit_code = main()
    except Exception:
        # The outer local executor captures this fixed code; no exception text
        # or input-derived value can flow into logs, receipts, or consumer output.
        sys.stderr.write("BOUNDARY_STAGE_REFUSED\n")
        exit_code = 2
    raise SystemExit(exit_code)
