"""Custody admission and persistent resource accounting for Stage B."""

from __future__ import annotations

from contextlib import contextmanager
import ctypes
from ctypes import wintypes
from datetime import datetime, timezone
import hashlib
import json
import msvcrt
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile
import winreg


PHASES = ("BuildDevPanel", "ExtractFeatures", "PredictOnly", "ScoreAndReplay")
GPU_PHASES = frozenset(("ExtractFeatures", "PredictOnly"))
PHASE_LABELS = {
    "BuildDevPanel": "BUILD_DEV_PANEL",
    "ExtractFeatures": "EXTRACT_FEATURES",
    "PredictOnly": "PREDICT_ONLY",
    "ScoreAndReplay": "SCORE_AND_REPLAY",
}
GRANT_SCHEMAS = {
    "BuildDevPanel": "jev-l1-stage-b-prep-grant-v03",
    "ExtractFeatures": "jev-l1-stage-b-prep-grant-v03",
    "PredictOnly": "jev-l1-stage-b-predict-grant-v02",
    "ScoreAndReplay": "jev-l1-stage-b-score-grant-v02",
}
CPU_LIMIT_MS = 14_400_000
GPU_LIMIT_MS = 36_000_000
SCRATCH_LIMIT_BYTES = 10 << 30
REGISTRY_KEY = r"SOFTWARE\Kammi\JEV-L1-StageB"
JOURNAL_SCHEMA = "jev-l1-stage-b-flight-journal-v03"


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def strict_json(blob):
    def unique(pairs):
        result = {}
        for key, val in pairs:
            require(key not in result, f"Duplicate JSON field: {key}")
            result[key] = val
        return result

    def invalid_constant(token):
        raise RuntimeError(f"Non-finite JSON value: {token}")

    return json.loads(blob, object_pairs_hook=unique, parse_constant=invalid_constant)


def sha_file(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def bound_document(path, digest):
    require(bool(re.fullmatch(r"[0-9a-f]{64}", digest)), "Invalid SHA-256")
    blob = path.read_bytes()
    require(hashlib.sha256(blob).hexdigest() == digest, f"Bound document drift: {path.name}")
    return strict_json(blob)


def approved_policy():
    """Only the administrator-managed custody handoff supplies authority."""
    try:
        with winreg.OpenKey(
            winreg.HKEY_LOCAL_MACHINE, REGISTRY_KEY, 0, winreg.KEY_READ | winreg.KEY_WOW64_64KEY
        ) as key:
            raw_binding = winreg.QueryValueEx(key, "Binding")[0]
    except FileNotFoundError as exc:
        raise RuntimeError("STAGE_B_CUSTODY_BINDING_UNAVAILABLE") from exc
    binding = strict_json(raw_binding)
    return bound_document(Path(binding["policy_path"]), binding["policy_sha256"])


def current_process_sid():
    whoami = Path(os.environ["SystemRoot"]) / "System32/whoami.exe"
    report = subprocess.check_output([str(whoami), "/user", "/fo", "csv", "/nh"], text=True)
    sid = re.search(r'\bS-1-(?:\d+-)+\d+\b', report)
    require(sid is not None, "Could not identify the Windows execution principal")
    return sid.group()


def verified_grant(policy, phase, sid, code_files):
    require(policy.get("schema") == "jev-l1-stage-b-custody-policy-v03", "Invalid custody policy")
    root = Path(policy["flight_root"])
    require(root.is_absolute() and root == root.resolve(strict=True), "Noncanonical flight root")
    roles = policy["actor_sids"]
    require(set(roles) == set(PHASES), "Incomplete custody principal binding")
    for custody_phase in ("BuildDevPanel", "ScoreAndReplay"):
        require(
            roles[custody_phase] not in {roles["ExtractFeatures"], roles["PredictOnly"]},
            "Custody principal overlaps a compute principal",
        )
    require(sid == roles[phase], f"Wrong Windows principal for {phase}")
    entry = policy["grants"].get(phase)
    require(entry is not None, f"No active custody grant for {phase}")
    grant = bound_document(Path(entry["path"]), entry["sha256"])
    require(
        grant.get("schema") == GRANT_SCHEMAS[phase]
        and grant.get("phase") == PHASE_LABELS[phase]
        and grant.get("status") == "AUTHORIZED"
        and grant.get("flight_id") == policy["flight_id"]
        and grant.get("actor_sid") == sid
        and grant.get("library_event") == entry["library_event"],
        "Stage B grant scope or authority mismatch",
    )
    require(
        bool(re.fullmatch(r"sha256:[0-9a-f]{64}", grant["library_event"])),
        "Unbound Library grant event",
    )
    expires = datetime.fromisoformat(grant["expires_utc"])
    require(expires.tzinfo is not None and expires > datetime.now(timezone.utc), "Stage B grant expired")
    expected = grant.get("admitted_code_sha256s")
    require(isinstance(expected, dict) and set(expected) == set(code_files), "Incomplete code digest set")
    for name, path in code_files.items():
        require(sha_file(path) == expected[name], f"Admitted code digest drift: {name}")
    require(
        phase not in GPU_PHASES or not {"target_join_path", "target_join_sha256"} & grant.keys(),
        "Early target binding on a compute phase",
    )
    return root, grant, entry["sha256"]


def require_custody_denial(path):
    """Require access denied for an existing custody path without reading bytes."""
    api = ctypes.WinDLL("kernel32", use_last_error=True)
    open_file = api.CreateFileW
    open_file.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID,
                          wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
    open_file.restype = wintypes.HANDLE
    api.CloseHandle.argtypes = [wintypes.HANDLE]
    api.CloseHandle.restype = wintypes.BOOL
    # OPEN_REPARSE_POINT | BACKUP_SEMANTICS permits checking directories too.
    handle = open_file(str(path), 0x80000000, 0x7, None, 3, 0x02200000, None)
    if handle == ctypes.c_void_p(-1).value:
        error = ctypes.get_last_error()
        require(error == 5, f"Custody denial is inconclusive (Win32 {error})")
        return "OS_ACL_ACCESS_DENIED"
    api.CloseHandle(handle)
    raise RuntimeError("Compute principal can open a protected custody path")


def require_free_gpu():
    nvidia_smi = Path(os.environ["SystemRoot"]) / "System32/nvidia-smi.exe"
    result = subprocess.check_output([
        str(nvidia_smi), "--query-gpu=name,memory.free", "--format=csv,noheader,nounits",
    ], text=True, timeout=10)
    name, free = (field.strip() for field in result.strip().rsplit(",", 1))
    require(name == "NVIDIA GeForce RTX 3080", "GPU identity mismatch")
    require(int(free) >= 8704, f"STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM: {free} MiB free")


def require_custody_canary(path, expected_digest):
    require(sha_file(path) == expected_digest, "Custody canary content drift")


def dir_bytes(root):
    try:
        root.lstat()
    except FileNotFoundError:
        return 0
    total = 0
    pending = [root]
    while pending:
        path = pending.pop()
        metadata = path.lstat()
        require(
            not metadata.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT,
            f"Reparse point in measured output: {path}",
        )
        if stat.S_ISDIR(metadata.st_mode):
            pending.extend(path.iterdir())
        else:
            require(stat.S_ISREG(metadata.st_mode), f"Unexpected output type: {path}")
            total += metadata.st_size
    return total


@contextmanager
def flight_lock(state_dir):
    """The configured protected state directory is shared by phase launchers."""
    require(state_dir == state_dir.resolve(strict=True), "Noncanonical Stage B state directory")
    with (state_dir / "flight.lock").open("a+b") as lock:
        lock.seek(0)
        try:
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError as exc:
            raise RuntimeError("STAGE_B_FLIGHT_BUSY") from exc
        try:
            yield
        finally:
            lock.seek(0)
            msvcrt.locking(lock.fileno(), msvcrt.LK_UNLCK, 1)


def atomic_save(path, document):
    move = ctypes.WinDLL("kernel32", use_last_error=True).MoveFileExW
    move.argtypes = [wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD]
    move.restype = wintypes.BOOL
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as temp:
        json.dump(document, temp, indent=2, allow_nan=False)
        temp.write("\n")
        temp.flush()
        os.fsync(temp.fileno())
    try:
        if not move(temp.name, str(path), 0x1 | 0x8):  # replace existing, write through
            raise ctypes.WinError(ctypes.get_last_error())
    finally:
        Path(temp.name).unlink(missing_ok=True)


def reserve(path, flight_id, binding_digest, phase, digest, *, allow_initialize=False):
    if path.exists():
        state = strict_json(path.read_bytes())
    else:
        require(allow_initialize and phase == PHASES[0], "Custody flight journal missing")
        state = {"schema": JOURNAL_SCHEMA, "flight_id": flight_id,
                 "flight_binding_sha256": binding_digest, "attempts": []}
    require(
        state.get("schema") == JOURNAL_SCHEMA and state.get("flight_id") == flight_id
        and state.get("flight_binding_sha256") == binding_digest,
        "Flight journal identity mismatch",
    )
    attempts = state["attempts"]
    require(all(row["status"] == "PASS" for row in attempts), "Prior phase requires custody reconciliation")
    require([row["phase"] for row in attempts] == list(PHASES[:PHASES.index(phase)]), "Stage B phase out of sequence")
    cpu_remaining = CPU_LIMIT_MS - sum(row["cpu_ms"] for row in attempts)
    gpu_remaining = GPU_LIMIT_MS - sum(row["gpu_ms"] for row in attempts)
    require(cpu_remaining >= 1000 and (phase not in GPU_PHASES or gpu_remaining >= 1000), "Stage B resource budget exhausted")
    attempt = {"phase": phase, "grant_sha256": digest, "status": "RESERVED",
               "cpu_reserved_ms": cpu_remaining, "gpu_reserved_ms": gpu_remaining if phase in GPU_PHASES else 0}
    attempts.append(attempt)
    atomic_save(path, state)
    return state, cpu_remaining, gpu_remaining


def finish(path, state, report, roots):
    attempt = state["attempts"][-1]
    require(attempt["status"] == "RESERVED", "Phase reservation missing")
    previous = state.get("output_bytes", {})
    totals = {**previous, **{str(root): dir_bytes(root) for root in roots}}
    cpu_ms = report["cpu_ms"]
    gpu_ms = report["wall_ms"] if attempt["phase"] in GPU_PHASES else 0
    passed = (
        report["exit_code"] == 0 and report["stop"] is None
        and cpu_ms <= attempt["cpu_reserved_ms"] and gpu_ms <= attempt["gpu_reserved_ms"]
        and sum(totals.values()) <= SCRATCH_LIMIT_BYTES
    )
    attempt.update(status="PASS" if passed else "STOPPED", cpu_ms=cpu_ms, gpu_ms=gpu_ms, job=report)
    state["output_bytes"] = totals
    atomic_save(path, state)
    return passed
