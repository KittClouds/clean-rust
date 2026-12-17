"""ATLAS-I fail-closed continuation supervisor (v3).

V3 keeps the V2 ledger implementation, adds a digest-pinned immutable campaign policy,
uses strict resource walks, waits for the entire Job Object to empty, and performs
postflight qualification before returning success. V1/V2 sources and ledgers remain intact.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import sys
import stat
import time

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))
import atlas_supervisor as base

SUPERVISOR_VERSION = "atlas-supervisor/v3.4"
SUPERVISOR_SHA256 = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
OWNER_LIMITS = {
    "output_ceiling": base.DEFAULT_OUTPUT_CEILING,
    "commit_limit": base.DEFAULT_COMMIT_LIMIT,
    "disk_growth_limit": base.DEFAULT_DISK_GROWTH_LIMIT,
    "cumulative_seconds": base.DEFAULT_CUMULATIVE_SECONDS,
}
CURRENT_POLICY: dict | None = None
CURRENT_POLICY_SHA256: str | None = None
ORIGINAL_APPEND_ROW = base.append_row
ORIGINAL_RUN_LOCKED = base.run_locked


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


SNAPSHOT_RACES: dict[str, int] = {}
SNAPSHOT_COUNT = 0


def strict_dir_bytes(root: Path) -> int:
    """Sample retained sizes; record races, never claim an atomic peak."""
    global SNAPSHOT_COUNT
    SNAPSHOT_COUNT += 1
    pending = [root]
    total = vanished = 0
    while pending:
        directory = pending.pop()
        try:
            with os.scandir(directory) as entries:
                for entry in entries:
                    try:
                        info = entry.stat(follow_symlinks=False)
                    except FileNotFoundError:
                        vanished += 1
                        continue
                    if stat.S_ISLNK(info.st_mode) or getattr(info, "st_file_attributes", 0) & 0x400:
                        raise OSError(f"unaccounted reparse point: {entry.path}")
                    if stat.S_ISDIR(info.st_mode):
                        pending.append(Path(entry.path))
                    elif stat.S_ISREG(info.st_mode):
                        total += info.st_size
                    else:
                        raise OSError(f"unsupported accounting entry: {entry.path}")
        except FileNotFoundError:
            if directory == root:
                raise
            vanished += 1
    if vanished:
        key = str(root.resolve())
        SNAPSHOT_RACES[key] = SNAPSHOT_RACES.get(key, 0) + vanished
    return total


def strict_roots_bytes(roots: list[Path]) -> int:
    return sum(strict_dir_bytes(root) for root in roots)


def cli_limits(args) -> dict:
    return {
        "output_ceiling": args.output_ceiling,
        "commit_limit": args.commit_limit,
        "disk_growth_limit": args.disk_growth_limit,
        "cumulative_seconds": float(args.cumulative_seconds),
        "write_transfer_limit_bytes": args.write_transfer_limit,
    }


def validate_policy(args) -> tuple[dict, str]:
    path = Path(args.campaign_policy).resolve()
    observed = sha256_file(path)
    if observed != args.policy_sha256:
        raise ValueError("campaign policy SHA-256 mismatch")
    policy = json.loads(path.read_text(encoding="utf-8"))
    required = {"schema", "campaign_id", "ledger", "output_root", "accounting_roots", "limits"}
    if not isinstance(policy, dict) or not required.issubset(policy):
        raise ValueError("campaign policy is missing required fields")
    if policy["schema"] != "genesis.atlas.campaign-policy/v1":
        raise ValueError("unsupported campaign policy schema")
    if policy["campaign_id"] != args.campaign_id:
        raise ValueError("campaign id differs from the pinned policy")
    limits = policy["limits"]
    if limits != cli_limits(args):
        raise ValueError("invocation limits differ from the immutable campaign policy")
    for key, ceiling in OWNER_LIMITS.items():
        value = limits[key]
        if isinstance(value, bool) or not isinstance(value, (int, float)) or value <= 0 or value > ceiling:
            raise ValueError(f"policy limit {key} is invalid or exceeds the Owner ceiling")
    if int(limits["write_transfer_limit_bytes"]) < 0:
        raise ValueError("write-transfer limit must be nonnegative")
    if base.canonical_root(policy["ledger"]) != base.canonical_root(args.ledger):
        raise ValueError("ledger path differs from the immutable campaign policy")
    if base.canonical_root(policy["output_root"]) != base.canonical_root(args.output_root):
        raise ValueError("output root differs from the immutable campaign policy")
    policy_roots = {str(base.canonical_root(item)).casefold() for item in policy["accounting_roots"]}
    requested_roots = {str(base.canonical_root(item)).casefold()
                       for item in [args.output_root, *args.accounting_root]}
    if policy_roots != requested_roots:
        raise ValueError("accounting roots differ from the immutable campaign policy")
    return policy, observed


def _enrich_header(row: dict) -> dict:
    result = dict(row)
    if result.get("record_type") in {"campaign_header", "invocation_start", "invocation"}:
        assert CURRENT_POLICY is not None and CURRENT_POLICY_SHA256 is not None
        result.update({
            "campaign_id": CURRENT_POLICY["campaign_id"],
            "campaign_policy_sha256": CURRENT_POLICY_SHA256,
            "campaign_limits": CURRENT_POLICY["limits"],
        })
    if result.get("record_type") == "campaign_header":
        result["supervisor_version"] = SUPERVISOR_VERSION
        result["supervisor_sha256"] = SUPERVISOR_SHA256
    return result


def append_row(path: Path, row: dict) -> None:
    ORIGINAL_APPEND_ROW(path, _enrich_header(row))


def _policy_pin_row(rows: list[dict]) -> list[dict]:
    return [row for row in rows if row.get("record_type") == "campaign_policy_bind"]


def _verify_previous_usage(rows: list[dict], limits: dict) -> None:
    starts = {row.get("invocation_index") for row in rows if row.get("record_type") == "invocation_start"}
    completed = {row.get("invocation_index") for row in rows if row.get("record_type") == "invocation"}
    if starts - completed:
        raise ValueError("cannot pin a new policy while prior invocations are incomplete")
    for row in rows:
        if row.get("record_type") != "invocation" or row.get("child_launched") is not True:
            continue
        for field, limit_key in (
            ("output_ceiling_bytes", "output_ceiling"),
            ("disk_growth_limit_bytes", "disk_growth_limit"),
            ("commit_limit_bytes", "commit_limit"),
            ("cumulative_seconds_limit", "cumulative_seconds"),
        ):
            value = row.get(field)
            if isinstance(value, bool) or not isinstance(value, (int, float)):
                raise ValueError(f"historical invocation has unknown {field}")
            if value > OWNER_LIMITS[limit_key]:
                raise ValueError(f"historical invocation exceeded Owner ceiling for {field}")
    # The inherited unknown-write count remains explicit in the pinned policy and ledger.
    offsets = CURRENT_POLICY.get("resource_offsets", {}) if CURRENT_POLICY else {}
    unknown = offsets.get("unknown_write_invocations")
    if isinstance(unknown, bool) or not isinstance(unknown, int) or unknown < 0:
        raise ValueError("policy must preserve the known count of historical unknown write measurements")


def run_locked_v3(args, command, ledger_path: Path, output_root: Path, roots: list[Path]) -> int:
    assert CURRENT_POLICY is not None and CURRENT_POLICY_SHA256 is not None
    header, rows = base.load_ledger(ledger_path)
    policy = CURRENT_POLICY
    # This function is entered while the exclusive ledger lock is held. The
    # mutable Cargo bookkeeping file has a separately bounded 16 MiB reserve.
    args.sampled_disk_stop_limit = args.disk_growth_limit - (16 << 20)
    if args.sampled_disk_stop_limit <= 0:
        print("REFUSED: insufficient disk reserve", file=sys.stderr)
        return base.EXIT_BINDING_REFUSED
    if header is not None:
        current = max(0, strict_roots_bytes(roots) - int(header["disk_baseline_bytes"]))
        prior_high = max([int(r.get("disk_growth_high_water_bytes") or 0) for r in rows
                          if r.get("record_type") == "invocation"] or [0])
        if max(current, prior_high) >= args.sampled_disk_stop_limit:
            print("REFUSED: locked disk reserve exhausted", file=sys.stderr)
            return base.EXIT_BINDING_REFUSED
    if header is not None:
        if base.canonical_root(header.get("output_root", "")) != base.canonical_root(policy["output_root"]):
            print("REFUSED: existing ledger output root differs from policy", file=sys.stderr)
            return base.EXIT_BINDING_REFUSED
        if {str(base.canonical_root(p)).casefold() for p in header.get("accounting_roots", [])} != {
                str(base.canonical_root(p)).casefold() for p in policy["accounting_roots"]}:
            print("REFUSED: existing ledger accounting roots differ from policy", file=sys.stderr)
            return base.EXIT_BINDING_REFUSED
        pins = _policy_pin_row(rows)
        header_pin = header.get("campaign_policy_sha256")
        if len(pins) > 1:
            print("REFUSED: duplicate campaign policy pins", file=sys.stderr)
            return base.EXIT_BINDING_REFUSED
        if header_pin is not None:
            if (header_pin != CURRENT_POLICY_SHA256 or header.get("campaign_id") != policy["campaign_id"]
                    or header.get("campaign_limits") != policy["limits"]):
                print("REFUSED: existing campaign header policy is immutable and does not match", file=sys.stderr)
                return base.EXIT_BINDING_REFUSED
        elif pins:
            pin = pins[0]
            if (pin.get("policy_sha256") != CURRENT_POLICY_SHA256
                    or pin.get("campaign_id") != policy["campaign_id"]
                    or pin.get("limits") != policy["limits"]):
                print("REFUSED: append-only campaign policy pin does not match", file=sys.stderr)
                return base.EXIT_BINDING_REFUSED
        else:
            try:
                _verify_previous_usage(rows, policy["limits"])
            except (ValueError, TypeError) as exc:
                print(f"REFUSED: {exc}", file=sys.stderr)
                return base.EXIT_BINDING_REFUSED
            ORIGINAL_APPEND_ROW(ledger_path, {
                "record_type": "campaign_policy_bind",
                "schema": "genesis.atlas.campaign-policy-bind/v1",
                "campaign_id": policy["campaign_id"],
                "policy_sha256": CURRENT_POLICY_SHA256,
                "limits": policy["limits"],
                "utc_bound": base.utc_now(),
                "prior_unknown_write_invocations": policy["resource_offsets"]["unknown_write_invocations"],
            })
    result = ORIGINAL_RUN_LOCKED(args, command, ledger_path, output_root, roots)
    try:
        _, after = base.load_ledger(ledger_path)
    except Exception:
        return base.EXIT_SUPERVISOR_ERROR
    launched = [row for row in after if row.get("record_type") == "invocation" and row.get("child_launched") is True]
    if launched:
        latest = max(launched, key=lambda row: int(row.get("invocation_index", 0)))
        violations = latest.get("postflight_violations", [])
        if (latest.get("stop_reason") is not None or latest.get("output_ceiling_crossed") is not False
                or latest.get("disk_growth_ceiling_crossed") is not False
                or latest.get("write_measurement_complete") is not True
                or latest.get("job_empty_confirmed") is not True or violations):
            return base.EXIT_STOPPED
    return result


def write_delete_bound(write_high: int, complete: bool) -> int | None:
    # Job-wide writes bound deleted diagnostic writes; subtracting unrelated
    # retained output does not. Unknown accounting remains unknown.
    return write_high if complete else None


def launch_and_supervise(command: list[str], output_root: Path, roots: list[Path],
                         header: dict, state: dict, args, progress: dict) -> dict:
    if os.name != "nt":
        raise RuntimeError("Windows Job Objects are required")
    executable = __import__("shutil").which(command[0]) or command[0]
    command_line = __import__("subprocess").list2cmdline([executable, *command[1:]])
    env = os.environ.copy()
    env_block = "\0".join(f"{k}={v}" for k, v in sorted(env.items(), key=lambda x: x[0].casefold())) + "\0\0"
    env_buffer = base.ctypes.create_unicode_buffer(env_block)
    startup = base.STARTUPINFO()
    startup.cb = base.ctypes.sizeof(base.STARTUPINFO)
    proc = base.PROCESS_INFORMATION()
    kernel32 = base.kernel32
    job = kernel32.CreateJobObjectW(None, None)
    base.wincheck(bool(job), "CreateJobObjectW")
    assigned = False
    thread_closed = False
    root_exit = None
    stop_reason = None
    job_empty_confirmed = False
    measurement_complete = True
    peak_job_commit = 0
    peak_active = 0
    write_high = 0
    output_high = state["output_bytes_cumulative"]
    disk_high = state["disk_growth_cumulative"]
    progress["monotonic_start"] = time.monotonic()
    try:
        limits = base.EXTENDED_LIMIT()
        flags = (base.JOB_OBJECT_LIMIT_JOB_MEMORY | base.JOB_OBJECT_LIMIT_PROCESS_MEMORY
                 | base.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE)
        limits.BasicLimitInformation.LimitFlags = flags
        limits.ProcessMemoryLimit = args.commit_limit
        limits.JobMemoryLimit = args.commit_limit
        base.wincheck(bool(kernel32.SetInformationJobObject(
            job, base.JOB_OBJECT_EXTENDED_LIMIT_INFORMATION, base.ctypes.byref(limits),
            base.ctypes.sizeof(limits))), "SetInformationJobObject(commit limit)")
        readback = base.EXTENDED_LIMIT()
        base.wincheck(bool(kernel32.QueryInformationJobObject(
            job, base.JOB_OBJECT_EXTENDED_LIMIT_INFORMATION, base.ctypes.byref(readback),
            base.ctypes.sizeof(readback), None)), "QueryInformationJobObject(verify limits)")
        if ((readback.BasicLimitInformation.LimitFlags & flags) != flags
                or int(readback.JobMemoryLimit) != args.commit_limit
                or int(readback.ProcessMemoryLimit) != args.commit_limit):
            raise RuntimeError("Windows did not retain the requested job/process commit limits")
        base.wincheck(bool(kernel32.CreateProcessW(
            executable, base.ctypes.create_unicode_buffer(command_line), None, None, False,
            base.CREATE_SUSPENDED | base.CREATE_UNICODE_ENVIRONMENT,
            base.ctypes.cast(env_buffer, base.ctypes.c_void_p), os.getcwd(),
            base.ctypes.byref(startup), base.ctypes.byref(proc))), "CreateProcessW(suspended)")
        progress["root_pid"] = int(proc.dwProcessId)
        base.wincheck(bool(kernel32.AssignProcessToJobObject(job, proc.hProcess)), "AssignProcessToJobObject")
        assigned = True
        base.wincheck(kernel32.ResumeThread(proc.hThread) != 0xFFFFFFFF, "ResumeThread")
        progress["launched"] = True
        kernel32.CloseHandle(proc.hThread)
        thread_closed = True
        output_baseline = int(header["output_baseline_bytes"])
        disk_baseline = int(header["disk_baseline_bytes"])
        started = time.monotonic()
        remaining = float(args.cumulative_seconds) - float(state["cumulative_seconds"])
        last_sample = -base.SAMPLE_SECONDS
        last_write = 0
        root_done_at = None
        while True:
            elapsed = time.monotonic() - started
            accounting = base.BASIC_AND_IO_ACCOUNTING()
            if not kernel32.QueryInformationJobObject(
                    job, base.JOB_OBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION,
                    base.ctypes.byref(accounting), base.ctypes.sizeof(accounting), None):
                measurement_complete = False
                stop_reason = "job_accounting_unavailable"
                break
            ext = base.EXTENDED_LIMIT()
            if not kernel32.QueryInformationJobObject(
                    job, base.JOB_OBJECT_EXTENDED_LIMIT_INFORMATION,
                    base.ctypes.byref(ext), base.ctypes.sizeof(ext), None):
                measurement_complete = False
                stop_reason = "job_memory_measurement_unavailable"
                break
            active = int(accounting.Basic.ActiveProcesses)
            peak_active = max(peak_active, active)
            peak_job_commit = max(peak_job_commit, int(ext.PeakJobMemoryUsed))
            write_high = max(write_high, int(accounting.Io.WriteTransferCount))
            code = base.wintypes.DWORD()
            base.wincheck(bool(kernel32.GetExitCodeProcess(proc.hProcess, base.ctypes.byref(code))),
                          "GetExitCodeProcess")
            if code.value != base.STILL_ACTIVE:
                root_exit = int(code.value)
                if root_done_at is None:
                    root_done_at = time.monotonic()
            if elapsed - last_sample >= base.SAMPLE_SECONDS:
                last_sample = elapsed
                try:
                    output_now = max(0, strict_dir_bytes(output_root) - output_baseline)
                    disk_now = max(0, strict_roots_bytes(roots) - disk_baseline)
                except OSError as exc:
                    measurement_complete = False
                    stop_reason = f"resource_walk_failed:{type(exc).__name__}"
                    break
                output_high = max(output_high, output_now)
                disk_high = max(disk_high, disk_now)
                if elapsed >= remaining:
                    stop_reason = "cumulative_elapsed_limit"
                elif output_high >= args.output_ceiling:
                    stop_reason = "cumulative_output_ceiling"
                elif disk_high >= args.sampled_disk_stop_limit:
                    stop_reason = "disk_growth_limit"
                elif args.write_transfer_limit and write_high >= args.write_transfer_limit:
                    stop_reason = "write_transfer_limit"
            # A zero exit of the root is not completion while descendants remain in the Job Object.
            if root_exit is not None and active == 0:
                job_empty_confirmed = True
                break
            if root_exit not in (None, 0) and active > 0:
                stop_reason = "root_failed_with_descendants_active"
                break
            if root_done_at is not None and (time.monotonic() - root_done_at) > 30:
                stop_reason = "descendant_completion_timeout"
                break
            if stop_reason is not None:
                break
            time.sleep(base.POLL_SECONDS)

        if stop_reason is not None:
            kernel32.TerminateJobObject(job, base.EXIT_STOPPED)
            kernel32.WaitForSingleObject(proc.hProcess, 10_000)
            end_wait = time.monotonic() + 10.0
            while time.monotonic() < end_wait:
                accounting = base.BASIC_AND_IO_ACCOUNTING()
                if not kernel32.QueryInformationJobObject(
                        job, base.JOB_OBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION,
                        base.ctypes.byref(accounting), base.ctypes.sizeof(accounting), None):
                    measurement_complete = False
                    break
                if int(accounting.Basic.ActiveProcesses) == 0:
                    job_empty_confirmed = True
                    break
                time.sleep(0.05)

        # Postflight is part of the decision, not an informational afterthought.
        final_accounting = base.BASIC_AND_IO_ACCOUNTING()
        if not kernel32.QueryInformationJobObject(
                job, base.JOB_OBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION,
                base.ctypes.byref(final_accounting), base.ctypes.sizeof(final_accounting), None):
            measurement_complete = False
        else:
            write_high = max(write_high, int(final_accounting.Io.WriteTransferCount))
            final_active = int(final_accounting.Basic.ActiveProcesses)
            job_empty_confirmed = final_active == 0
        final_ext = base.EXTENDED_LIMIT()
        if not kernel32.QueryInformationJobObject(
                job, base.JOB_OBJECT_EXTENDED_LIMIT_INFORMATION,
                base.ctypes.byref(final_ext), base.ctypes.sizeof(final_ext), None):
            measurement_complete = False
        else:
            peak_job_commit = max(peak_job_commit, int(final_ext.PeakJobMemoryUsed))
        races_before_postflight = sum(SNAPSHOT_RACES.values())
        output_after = max(0, strict_dir_bytes(output_root) - output_baseline)
        disk_after = max(0, strict_roots_bytes(roots) - disk_baseline)
        output_high = max(output_high, output_after)
        disk_high = max(disk_high, disk_after)
        wall = time.monotonic() - started
        postflight_clean = sum(SNAPSHOT_RACES.values()) == races_before_postflight
        if not postflight_clean:
            measurement_complete = False
        postflight = []
        if not postflight_clean:
            postflight.append("retained_snapshot_postflight_race")
        if output_high >= args.output_ceiling:
            postflight.append("output_ceiling_crossed")
        if disk_high >= args.sampled_disk_stop_limit:
            postflight.append("disk_growth_limit_crossed")
        if wall + float(state["cumulative_seconds"]) >= float(args.cumulative_seconds):
            postflight.append("cumulative_time_limit_reached")
        if args.write_transfer_limit and write_high >= args.write_transfer_limit:
            postflight.append("write_transfer_limit_reached")
        if not measurement_complete:
            postflight.append("resource_measurement_incomplete")
        if not job_empty_confirmed:
            postflight.append("job_completion_unconfirmed")
        if stop_reason is None and postflight:
            stop_reason = postflight[0]
        if not job_empty_confirmed and stop_reason is None:
            stop_reason = "job_empty_not_confirmed"
        result_code = base.EXIT_STOPPED if stop_reason is not None else root_exit
        if result_code is None:
            result_code = base.EXIT_SUPERVISOR_ERROR
        return {
            "root_pid": int(proc.dwProcessId), "exit_code": int(result_code),
            "root_exit_code": root_exit, "stop_reason": stop_reason,
            "wall_seconds": wall, "output_bytes_after_cumulative": output_high,
            "output_high_water_bytes": output_high,
            "output_ceiling_crossed": output_high >= args.output_ceiling,
            "output_overshoot_bytes": max(0, output_high - args.output_ceiling),
            "retained_sample_seconds": base.SAMPLE_SECONDS,
            "disk_growth_after_bytes": disk_after,
            "disk_growth_high_water_bytes": disk_high,
            "disk_growth_ceiling_crossed": disk_high >= args.disk_growth_limit,
            "retained_snapshot_atomic": False, "retained_snapshot_count": SNAPSHOT_COUNT,
            "retained_snapshot_vanished_by_root": dict(SNAPSHOT_RACES),
            "retained_snapshot_postflight_clean": postflight_clean,
            "write_transfer_bytes": write_high if measurement_complete else None,
            "write_transfer_high_water_bytes": write_high,
            "write_transfer_limit_bytes": args.write_transfer_limit,
            "write_measurement_complete": measurement_complete,
            "write_delete_exposure_bytes": write_delete_bound(write_high, measurement_complete),
            "job_peak_commit_bytes": peak_job_commit,
            "job_peak_active_process_count": peak_active,
            "job_active_processes_final": 0 if job_empty_confirmed else None,
            "job_empty_confirmed": job_empty_confirmed,
            "job_limit_flags_readback": int(readback.BasicLimitInformation.LimitFlags),
            "job_commit_limit_readback_bytes": int(readback.JobMemoryLimit),
            "postflight_violations": postflight,
        }
    finally:
        if proc.hProcess:
            if not assigned:
                # A suspended process not in the job cannot be killed by closing it.
                kernel32.TerminateProcess.argtypes = [base.wintypes.HANDLE, base.wintypes.UINT]
                kernel32.TerminateProcess.restype = base.wintypes.BOOL
                kernel32.TerminateProcess(proc.hProcess, 125)
                kernel32.WaitForSingleObject(proc.hProcess, 10_000)
            else:
                code = base.wintypes.DWORD()
                if kernel32.GetExitCodeProcess(proc.hProcess, base.ctypes.byref(code)) and code.value == base.STILL_ACTIVE:
                    kernel32.TerminateJobObject(job, 125)
                    kernel32.WaitForSingleObject(proc.hProcess, 10_000)
            if proc.hThread and not thread_closed:
                kernel32.CloseHandle(proc.hThread)
            kernel32.CloseHandle(proc.hProcess)
        kernel32.CloseHandle(job)


def build_parser() -> argparse.ArgumentParser:
    parser = base.build_parser()
    parser.description = "ATLAS-I immutable-policy Job Object supervisor (v3)"
    parser.add_argument("--campaign-id", required=True)
    parser.add_argument("--campaign-policy", required=True)
    parser.add_argument("--policy-sha256", required=True)
    return parser


def run(args) -> int:
    global CURRENT_POLICY, CURRENT_POLICY_SHA256
    try:
        CURRENT_POLICY, CURRENT_POLICY_SHA256 = validate_policy(args)
    except (OSError, ValueError, KeyError, TypeError, json.JSONDecodeError) as exc:
        print(f"REFUSED: campaign policy invalid: {exc}", file=sys.stderr)
        return base.EXIT_BINDING_REFUSED
    original_state = base.campaign_state
    def complete_state(header, invocations, output_root, roots):
        state = original_state(header, invocations, output_root, roots)
        launched = [r for r in invocations if r.get("child_launched") is True or r.get("reconciled") is True]
        valid = [r["write_transfer_bytes"] for r in launched if r.get("write_measurement_complete") is True
                 and type(r.get("write_transfer_bytes")) is int and r["write_transfer_bytes"] >= 0]
        state["write_transfer_known_cumulative"] = sum(valid)
        state["write_transfer_unknown_invocations"] = len(launched) - len(valid)
        return state
    base.campaign_state = complete_state
    base.SUPERVISOR_VERSION = SUPERVISOR_VERSION
    base.SUPERVISOR_SHA256 = SUPERVISOR_SHA256
    base.append_row = append_row
    base.launch_and_supervise = launch_and_supervise
    base.run_locked = run_locked_v3
    base.dir_bytes = strict_dir_bytes
    base.roots_bytes = strict_roots_bytes
    return base.run(args)


def main(argv: list[str] | None = None) -> int:
    return run(build_parser().parse_args(argv))


if __name__ == "__main__":
    if os.name != "nt":
        raise SystemExit("Windows Job Objects are required")
    raise SystemExit(main())
