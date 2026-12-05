"""Fail-closed live Library check for exact synthetic RP02 stage entrypoints."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import sys
from urllib.error import HTTPError, URLError
from urllib.parse import quote
from urllib.request import Request, urlopen

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
BOUNDARY = GOV / "rp02_projection_boundary_v2"
SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v1.json"
SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v1.zip"
SOURCE_ROOTS = (
    REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3",
    GOV / "rp02_projection_engineering_v1",
    GOV / "rp02_projection_audit_control_v1",
    BOUNDARY,
    GOV / "rp02_projection_completion_v1",
)
CONTROL = Path(r"C:\Users\shuga\.codex\rp02-chief-control-20261020-v1")
TOKEN = CONTROL / "engineering.actor.secret"
RUN = "chief.rp02.metadata-projection.synthetic.v1"
ACTOR = "chief-rp02-engineering-v1"
RESOURCE = "cpu.library.local.rp02-synthetic.v1"
BASE_URL = "http://127.0.0.1:8765"
EXPECTED_PYTHON = Path(
    r"C:\code land\clean-rust\program-infrastructure\kammi-ledger\.venv\Scripts\python.exe"
)

STAGES = {
    "resolve": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_RESOLVE_V1",
        "attempt_id": "rp02.synthetic.rust-v3-resolve.v1",
        "request_prefix": "chief-rp02-rust-v3-resolve-20261021-v1",
        "registration_root": INBOX / "rust-v3-resolve-v1",
        "output_root": Path(r"C:\rp02-v3-resolve-evidence-20261021-v1"),
        "runner": BOUNDARY / "stage_rust_v3.py",
    },
    "build": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_BUILD_V1",
        "attempt_id": "rp02.synthetic.rust-v3-build.v1",
        "request_prefix": "chief-rp02-rust-v3-build-20261021-v1",
        "registration_root": INBOX / "rust-v3-build-v1",
        "output_root": Path(r"C:\rp02-v3-build-evidence-20261021-v1"),
        "runner": BOUNDARY / "stage_rust_v3.py",
    },
    "test": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_TEST_V1",
        "attempt_id": "rp02.synthetic.rust-v3-test.v1",
        "request_prefix": "chief-rp02-rust-v3-test-20261021-v1",
        "registration_root": INBOX / "rust-v3-test-v1",
        "output_root": Path(r"C:\rp02-v3-test-evidence-20261021-v1"),
        "runner": BOUNDARY / "stage_rust_v3.py",
    },
    "fixtures": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_FIXTURES_V1",
        "attempt_id": "rp02.synthetic.rust-v3-fixtures.v1",
        "request_prefix": "chief-rp02-rust-v3-fixtures-20261021-v1",
        "registration_root": INBOX / "rust-v3-fixtures-v1",
        "output_root": Path(r"C:\rp02-v3-fixture-evidence-20261021-v1"),
        "runner": BOUNDARY / "stage_rust_v3.py",
    },
    "setup": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_BOUNDARY_SETUP_V1",
        "attempt_id": "rp02.synthetic.rust-v3-boundary-setup.v1",
        "request_prefix": "chief-rp02-rust-v3-boundary-setup-20261021-v1",
        "registration_root": INBOX / "rust-v3-boundary-setup-v1",
        "output_root": Path(r"C:\rp02-v3-boundary-setup-evidence-20261021-v1"),
        "runner": BOUNDARY / "boundary_runner_v6.py",
    },
    "exercise": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_BOUNDARY_EXERCISE_V1",
        "attempt_id": "rp02.synthetic.rust-v3-boundary-exercise.v1",
        "request_prefix": "chief-rp02-rust-v3-boundary-exercise-20261021-v1",
        "registration_root": INBOX / "rust-v3-boundary-exercise-v1",
        "output_root": Path(r"C:\rp02-v3-boundary-exercise-evidence-20261021-v1"),
        "runner": BOUNDARY / "boundary_runner_v6.py",
    },
}


def expected_outputs(mode: str) -> list[str]:
    common = ["README.json", "ROOT-SOURCE-BINDING.json", "STEP-RECEIPTS.json",
              "RUN-RECEIPT.json", "FILE-INVENTORY.json"]
    if mode == "resolve":
        return common + ["cargo-metadata.stdout.txt", "cargo-metadata.stderr.txt",
                         "DEPENDENCY-CLOSURE.json", "Cargo.lock"]
    if mode == "build":
        return common + ["DEPENDENCY-SOURCE-BINDING.json", "BINARY-MANIFEST.json"] + [
            f"bins/{name}.exe" for name in
            ("collector", "verifier", "boundary", "consumer-probe", "signer", "synthetic-fixtures")
        ] + [f"cargo-build-{group}.{stream}.txt" for group in
             ("default-roles", "signer-role", "fixture-role") for stream in ("stdout", "stderr")]
    if mode == "test":
        return common + ["DEPENDENCY-SOURCE-BINDING.json", "TEST-BINARY-MANIFEST.json",
                         "tests/lib.exe", "tests/integration.exe"] + [
            f"{name}.{stream}.txt" for name in ("cargo-compile-tests", "test-lib", "test-integration")
            for stream in ("stdout", "stderr")]
    if mode == "fixtures":
        return common + ["DEPENDENCY-SOURCE-BINDING.json", "FIXTURE-MANIFEST.json",
                         "fixture-generator.stdout.txt", "fixture-generator.stderr.txt"]
    boundary_common = ["boundary.stdout.txt", "boundary.stderr.txt", "RUN-RECEIPT.json",
                       "FILE-INVENTORY.json"]
    if mode == "setup":
        return boundary_common + ["SETUP-RECEIPT.json", "RUNTIME-ALLOWLIST.json",
                                  "RUNTIME-CANDIDATE-STATUS.json"]
    if mode == "exercise":
        return boundary_common + ["EXECUTION-RECEIPT.json", "CANDIDATE-SIGNER-ACL.json",
                                  "CANDIDATE-VERIFIER-ACL.json", "PREPUBLICATION.json",
                                  "CONSUMER-PROBE.json", "packet/payload.json", "packet/receipt.json",
                                  "packet/signature.bin", "packet/envelope.json"]
    raise RuntimeError("CHIEF_DISPATCH_MODE")


def _canonical(value: object) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"),
                      allow_nan=False).encode("utf-8")


def _no_reparse_components(path: Path) -> None:
    absolute = path.absolute()
    current = Path(absolute.anchor)
    for component in absolute.parts[1:]:
        current = current / component
        try:
            info = current.lstat()
        except FileNotFoundError:
            break
        if current.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
            raise RuntimeError("CHIEF_DISPATCH_REPARSE_PATH")


def _strict_json(raw: bytes) -> dict:
    def pairs(items):
        result = {}
        for key, value in items:
            if key in result:
                raise RuntimeError("CHIEF_DISPATCH_DUPLICATE_KEY")
            result[key] = value
        return result
    value = json.loads(raw, object_pairs_hook=pairs)
    if type(value) is not dict:
        raise RuntimeError("CHIEF_DISPATCH_OBJECT_REQUIRED")
    return value


def _file_identity(path: Path) -> dict:
    _no_reparse_components(path)
    original = path.absolute()
    resolved = original.resolve(strict=True)
    if resolved != original:
        raise RuntimeError("CHIEF_SOURCE_PATH_ALIAS")
    with resolved.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(resolved), "bytes": resolved.stat().st_size,
            "sha256": "sha256:" + digest}


def _source_tree(root: Path) -> set[str]:
    _no_reparse_components(root)
    original = root.absolute()
    resolved = original.resolve(strict=True)
    if resolved != original:
        raise RuntimeError("CHIEF_SOURCE_ROOT_ALIAS")
    found = set()
    for current, directories, names in os.walk(resolved, followlinks=False):
        current_path = Path(current)
        kept = []
        for name in sorted(directories):
            if name in {".git", "target", "__pycache__"}:
                continue
            child = current_path / name
            _no_reparse_components(child)
            kept.append(name)
        directories[:] = kept
        for name in sorted(names):
            child = current_path / name
            _no_reparse_components(child)
            info = child.lstat()
            if not child.is_file() or child.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
                raise RuntimeError("CHIEF_SOURCE_MEMBER_TYPE")
            found.add(str(child.resolve(strict=True)).casefold())
    return found


def _verify_source_root_membership(spec: dict) -> None:
    rows = spec.get("source_files")
    if not isinstance(rows, list):
        raise RuntimeError("CHIEF_SOURCE_LIST_MISSING")
    source_map = {}
    for row in rows:
        if (type(row) is not dict or set(row) != {"path", "bytes", "sha256"}
                or type(row["path"]) is not str or type(row["bytes"]) is not int):
            raise RuntimeError("CHIEF_SOURCE_LIST_SCHEMA")
        key = row["path"].casefold()
        if key in source_map:
            raise RuntimeError("CHIEF_SOURCE_LIST_DUPLICATE")
        source_map[key] = row
    closure_id = _file_identity(SOURCE_CLOSURE)
    snapshot_id = _file_identity(SOURCE_SNAPSHOT)
    if (source_map.get(closure_id["path"].casefold()) != closure_id
            or source_map.get(snapshot_id["path"].casefold()) != snapshot_id):
        raise RuntimeError("CHIEF_SOURCE_FREEZE_NOT_BOUND")
    closure = _strict_json(SOURCE_CLOSURE.read_bytes())
    if (set(closure) != {"schema", "roots"} or closure.get("schema") != "RP02_ROOT_SOURCE_CLOSURE_V2"
            or not isinstance(closure.get("roots"), list) or len(closure["roots"]) != len(SOURCE_ROOTS)):
        raise RuntimeError("CHIEF_SOURCE_CLOSURE_SCHEMA")
    for record, expected_root in zip(closure["roots"], SOURCE_ROOTS, strict=True):
        if type(record) is not dict or set(record) != {"path", "files"}:
            raise RuntimeError("CHIEF_SOURCE_ROOT_SCHEMA")
        root = expected_root.resolve(strict=True)
        declared_root = Path(record["path"])
        if declared_root.resolve(strict=True) != root or str(root) != record["path"]:
            raise RuntimeError("CHIEF_SOURCE_ROOT_IDENTITY")
        files = record["files"]
        if not isinstance(files, list):
            raise RuntimeError("CHIEF_SOURCE_ROOT_FILES")
        declared = set()
        for file_record in files:
            if (type(file_record) is not dict
                    or set(file_record) != {"path", "bytes", "sha256"}
                    or type(file_record["path"]) is not str
                    or type(file_record["bytes"]) is not int):
                raise RuntimeError("CHIEF_SOURCE_FILE_SCHEMA")
            key = file_record["path"].casefold()
            if key in declared:
                raise RuntimeError("CHIEF_SOURCE_ROOT_DUPLICATE")
            declared.add(key)
            identity = _file_identity(Path(file_record["path"]))
            if (identity != file_record or source_map.get(key) != file_record
                    or not Path(identity["path"]).is_relative_to(root)):
                raise RuntimeError("CHIEF_SOURCE_FILE_CHANGED_OR_UNBOUND")
        if declared != _source_tree(root):
            raise RuntimeError("CHIEF_SOURCE_ROOT_MEMBERSHIP")


def _request(method: str, path: str, token: str, body: dict | None = None) -> dict:
    request = Request(BASE_URL + path, data=_canonical(body) if body is not None else None,
                      method=method, headers={"Authorization": "Bearer " + token,
                      "Content-Type": "application/json"})
    try:
        with urlopen(request, timeout=5) as response:
            value = json.load(response)
    except (HTTPError, URLError, OSError, ValueError) as error:
        raise RuntimeError("CHIEF_DISPATCH_LIBRARY_CHECK_FAILED") from error
    if type(value) is not dict:
        raise RuntimeError("CHIEF_DISPATCH_LIBRARY_RESPONSE")
    return value


def verify_dispatch(mode: str, registration_root: str, runner: Path) -> None:
    """Require an exact current Library capability and its started attempt."""
    binding = STAGES.get(mode)
    if binding is None:
        raise RuntimeError("CHIEF_DISPATCH_MODE")
    expected_root = binding["registration_root"].resolve(strict=False)
    _no_reparse_components(Path(registration_root))
    supplied_root = Path(registration_root).resolve(strict=True)
    if supplied_root != expected_root or runner.resolve(strict=True) != binding["runner"].resolve(strict=True):
        raise RuntimeError("CHIEF_DISPATCH_ENTRYPOINT_BINDING")
    request_path = supplied_root / "WORKER-REQUEST.json"
    _no_reparse_components(request_path)
    info = request_path.lstat() if request_path.exists() else None
    if info is None or not request_path.is_file():
        raise RuntimeError("CHIEF_DISPATCH_REQUEST_MISSING")
    body = _strict_json(request_path.read_bytes())
    if set(body) != {"actor_id", "run_id", "stage_id", "authorization_id", "resource_id",
                     "lease_id", "fencing_token", "attempt_id", "request_id"}:
        raise RuntimeError("CHIEF_DISPATCH_REQUEST_SCHEMA")
    if (body["actor_id"] != ACTOR or body["run_id"] != RUN or body["stage_id"] != binding["stage_id"]
            or body["resource_id"] != RESOURCE or body["attempt_id"] != binding["attempt_id"]
            or body["request_id"] != binding["request_prefix"] + ":execute"):
        raise RuntimeError("CHIEF_DISPATCH_REQUEST_SCOPE")
    try:
        _no_reparse_components(TOKEN)
        token = TOKEN.read_text(encoding="ascii").strip()
    except (OSError, UnicodeError) as error:
        raise RuntimeError("CHIEF_DISPATCH_CREDENTIAL_UNAVAILABLE") from error
    if len(token) < 32:
        raise RuntimeError("CHIEF_DISPATCH_CREDENTIAL_INVALID")

    scope = {key: body[key] for key in ("actor_id", "run_id", "stage_id", "authorization_id",
                                        "resource_id", "lease_id", "fencing_token")}
    resolved = _request("POST", "/v1/local/resolve", token, scope)
    if resolved.get("valid") is not True:
        raise RuntimeError("CHIEF_DISPATCH_NOT_AUTHORIZED")
    spec = resolved.get("execution_spec")
    executable = Path(sys.executable).resolve(strict=True)
    if executable != EXPECTED_PYTHON.resolve(strict=True):
        raise RuntimeError("CHIEF_DISPATCH_PYTHON_IDENTITY")
    cache_prefix = str(executable)
    expected_command = [str(executable), "-I", "-S", "-B", "-X",
                        f"pycache_prefix={cache_prefix}",
                        str(runner.resolve(strict=True)), mode, str(expected_root)]
    if (type(spec) is not dict or spec.get("command") != expected_command
            or spec.get("expected_outputs") != expected_outputs(mode)
            or Path(spec.get("output_root", "")).resolve(strict=False)
            != binding["output_root"].resolve(strict=False)
            or Path.cwd().resolve(strict=True) != Path(spec.get("cwd", "")).resolve(strict=True)):
        raise RuntimeError("CHIEF_DISPATCH_EXECUTION_SPEC")

    attempt_path = "/v1/attempts/" + quote(binding["attempt_id"], safe="") + "?actor_id=" + quote(ACTOR, safe="")
    attempt = _request("GET", attempt_path, token)
    if any(attempt.get(key) != expected for key, expected in (
            ("attempt_id", binding["attempt_id"]), ("run_id", RUN), ("stage_id", binding["stage_id"]),
            ("actor_id", ACTOR), ("authorization_id", body["authorization_id"]), ("state", "RUNNING"))):
        raise RuntimeError("CHIEF_DISPATCH_ATTEMPT_NOT_CURRENT")
    lease = _request("POST", "/v1/leases/" + quote(body["lease_id"], safe="") + "/validate", token,
                     {"actor_id": ACTOR, "run_id": RUN, "resource_id": RESOURCE,
                      "fencing_token": body["fencing_token"]})
    if lease.get("valid") is not True:
        raise RuntimeError("CHIEF_DISPATCH_LEASE_NOT_CURRENT")
    _verify_source_root_membership(spec)

