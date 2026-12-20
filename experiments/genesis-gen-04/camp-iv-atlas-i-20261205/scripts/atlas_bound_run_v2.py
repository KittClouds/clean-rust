#!/usr/bin/env python3
"""ATLAS-I ledger-qualified launch gate (v2).

This gate preserves the V03 supervisor and its ledger format. It binds the manifest itself,
the supervisor, this gate, the child launcher, the command executable, and every declared source
file; then it decides run qualification from the completed supervisor-ledger row. A child exit
code of zero is insufficient when the ledger records a stop reason or a resource-limit crossing.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

HERE = Path(__file__).resolve().parent
SUPERVISOR = HERE / "atlas_supervisor.py"
HEX64 = re.compile(r"^[0-9a-f]{64}$")
GIB = 1 << 30
AUTHORIZED = {
    "output_ceiling": GIB,
    "disk_growth_limit": 8 * GIB,
    "commit_limit": 4 * GIB,
    "cumulative_seconds": 5400.0,
}
ENV_ALLOWLIST = {"CARGO_NET_OFFLINE", "CARGO_TARGET_DIR", "RUSTC", "TEMP", "TMP"}
ENV_FINGERPRINT_EXACT = {
    "PATH", "PATHEXT", "SYSTEMROOT", "USERPROFILE", "COMSPEC", "VSINSTALLDIR",
    "WindowsSdkDir", "WindowsSDKVersion", "TEMP", "TMP",
}
ENV_FINGERPRINT_PREFIXES = (
    "CARGO_", "RUST", "CL", "LINK", "LIB", "INCLUDE", "MSVC", "VS", "VC",
    "WINDOWS", "UCRT", "VSCMD", "VCTOOLS", "PYTHON", "CC", "CXX", "AR", "CFLAGS", "CXXFLAGS",
)


class GateRefusal(Exception):
    pass


def canonical(path: str | Path) -> str:
    return os.path.normcase(os.path.realpath(os.fspath(path)))


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_manifest(path: Path, expected_sha256: str) -> dict:
    if not HEX64.fullmatch(expected_sha256):
        raise GateRefusal("expected manifest digest must be 64 lowercase hexadecimal characters")
    if not path.is_file():
        raise GateRefusal(f"manifest missing: {path}")
    observed = sha256_file(path)
    if observed != expected_sha256:
        raise GateRefusal(f"manifest digest mismatch: expected {expected_sha256}, observed {observed}")
    try:
        manifest = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise GateRefusal(f"cannot read manifest: {exc}") from exc
    for key in ("run_id", "ledger", "output_root", "accounting_roots", "limits", "bindings", "command",
                "python_executable", "environment_fingerprint", "external_cache_root", "external_cache_snapshot"):
        if key not in manifest:
            raise GateRefusal(f"manifest missing '{key}'")
    if (not isinstance(manifest["command"], list) or not manifest["command"]
            or not all(isinstance(item, str) and item for item in manifest["command"])):
        raise GateRefusal("manifest command must be a nonempty argument list")
    if not isinstance(manifest["bindings"], list) or not manifest["bindings"]:
        raise GateRefusal("manifest has no source bindings")
    if not isinstance(manifest["accounting_roots"], list):
        raise GateRefusal("accounting_roots must be a list")
    return manifest


def validate_limits(manifest: dict) -> dict:
    limits = manifest["limits"]
    offsets = manifest.get("resource_offsets", {})
    offset_keys = {
        "output_bytes": 0,
        "disk_bytes": 0,
        "supervised_seconds": 0.0,
        "known_write_bytes": 0,
        "unknown_write_invocations": 0,
    }
    if not isinstance(offsets, dict):
        raise GateRefusal("resource_offsets must be an object")
    parsed_offsets = {}
    for key, default in offset_keys.items():
        value = offsets.get(key, default)
        integer_offset = key != "supervised_seconds"
        if (isinstance(value, bool) or not isinstance(value, (int, float)) or value < 0
                or (integer_offset and not isinstance(value, int))):
            expected = "nonnegative integer" if integer_offset else "nonnegative number"
            raise GateRefusal(f"resource_offsets.{key} must be a {expected}")
        if not math.isfinite(float(value)):
            raise GateRefusal(f"resource_offsets.{key} must be finite")
        parsed_offsets[key] = value
    limits = manifest["limits"]
    if not isinstance(limits, dict):
        raise GateRefusal("limits must be an object")
    effective = {}
    for key, ceiling in AUTHORIZED.items():
        value = limits.get(key)
        if isinstance(value, bool) or not isinstance(value, (int, float)) or value <= 0:
            raise GateRefusal(f"limits.{key} must be a positive number")
        if key != "cumulative_seconds" and not isinstance(value, int):
            raise GateRefusal(f"limits.{key} must be an integer byte count")
        if not math.isfinite(float(value)) or value > ceiling:
            raise GateRefusal(f"limits.{key} exceeds the Owner-authorized ceiling {ceiling}")
        effective[key] = value
    for resource_key, limit_key in (
        ("output_bytes", "output_ceiling"),
        ("disk_bytes", "disk_growth_limit"),
        ("supervised_seconds", "cumulative_seconds"),
    ):
        if effective[limit_key] + parsed_offsets[resource_key] > AUTHORIZED[limit_key]:
            raise GateRefusal(
                f"effective {limit_key} plus inherited resource offset exceeds the Owner ceiling"
            )
    write_limit = limits.get("write_transfer_limit_bytes")
    if isinstance(write_limit, bool) or not isinstance(write_limit, int) or write_limit < 0:
        raise GateRefusal("limits.write_transfer_limit_bytes must be a nonnegative integer")
    if write_limit > AUTHORIZED["disk_growth_limit"]:
        raise GateRefusal("per-invocation write-transfer limit exceeds the 8 GiB envelope")
    manifest["resource_offsets"] = parsed_offsets
    manifest["limits"] = effective | {"write_transfer_limit_bytes": write_limit}
    return manifest


def verify_bindings(manifest: dict, manifest_path: Path, manifest_sha256: str) -> list[dict]:
    bindings = list(manifest["bindings"])
    bindings.extend([
        {"path": str(SUPERVISOR), "sha256": manifest.get("supervisor_sha256", "")},
        {"path": str(Path(__file__).resolve()), "sha256": manifest.get("gate_sha256", "")},
        {"path": str(manifest_path.resolve()), "sha256": manifest_sha256},
    ])
    seen = set()
    checks = []
    for binding in bindings:
        expected = str(binding.get("sha256", ""))
        if not HEX64.fullmatch(expected):
            raise GateRefusal(f"binding for {binding.get('path')} has malformed SHA-256")
        path = Path(binding["path"]).resolve()
        key = canonical(path)
        if key in seen:
            raise GateRefusal(f"duplicate binding path: {path}")
        seen.add(key)
        if not path.is_file():
            raise GateRefusal(f"bound file missing: {path}")
        observed = sha256_file(path)
        if observed != expected:
            raise GateRefusal(f"digest mismatch for {path}: expected {expected}, observed {observed}")
        checks.append({"path": str(path), "sha256": observed, "match": True})
    command_exe = Path(manifest["command"][0]).resolve()
    if canonical(command_exe) not in seen:
        raise GateRefusal(f"command executable is not bound: {command_exe}")
    python_exe = Path(manifest["python_executable"]).resolve()
    if canonical(python_exe) != canonical(sys.executable):
        raise GateRefusal("python_executable does not match the interpreter running the bound gate")
    if canonical(python_exe) not in seen:
        raise GateRefusal(f"Python supervisor interpreter is not bound: {python_exe}")
    return checks


def validate_environment(manifest: dict) -> dict[str, str]:
    environment = manifest.get("environment", {})
    if not isinstance(environment, dict):
        raise GateRefusal("environment must be an object")
    result = {}
    roots = [manifest["output_root"], *manifest["accounting_roots"]]
    canonical_roots = [canonical(root) for root in roots]
    binding_paths = {canonical(item["path"]) for item in manifest["bindings"]}
    for key, value in environment.items():
        if key not in ENV_ALLOWLIST:
            raise GateRefusal(f"environment variable is not permitted by the ATLAS gate: {key}")
        if not isinstance(value, str) or not value:
            raise GateRefusal(f"environment.{key} must be a nonempty string")
        if key == "CARGO_NET_OFFLINE" and value.lower() != "true":
            raise GateRefusal("CARGO_NET_OFFLINE must be true for this no-network research flight")
        if key in {"CARGO_TARGET_DIR", "TEMP", "TMP"}:
            resolved = canonical(value)
            if not any(resolved == root or resolved.startswith(root + os.sep) for root in canonical_roots):
                raise GateRefusal(f"environment.{key} must resolve inside an accounted root")
        elif key == "RUSTC":
            resolved = canonical(value)
            if resolved not in binding_paths:
                raise GateRefusal("environment.RUSTC must point to an exactly bound executable")
        result[key] = value
    return result


def environment_fingerprint() -> dict:
    names = sorted(
        key for key in os.environ
        if key in ENV_FINGERPRINT_EXACT or key.startswith(ENV_FINGERPRINT_PREFIXES)
    )
    material = json.dumps(
        {key: os.environ[key] for key in names},
        ensure_ascii=False, separators=(",", ":"), sort_keys=True,
    ).encode("utf-8")
    return {"names": names, "sha256": hashlib.sha256(material).hexdigest()}


def verify_environment_fingerprint(manifest: dict) -> None:
    expected = manifest["environment_fingerprint"]
    if (not isinstance(expected, dict)
            or not isinstance(expected.get("names"), list)
            or not isinstance(expected.get("sha256"), str)
            or not HEX64.fullmatch(expected["sha256"])):
        raise GateRefusal("environment_fingerprint must contain names and a SHA-256 digest")
    observed = environment_fingerprint()
    if observed != expected:
        raise GateRefusal("build-relevant inherited environment fingerprint differs from the frozen manifest")


def tree_inventory(root: Path) -> dict:
    if not root.is_dir():
        raise GateRefusal(f"external build cache root is missing: {root}")
    entries = []
    total = 0
    for directory, dirnames, filenames in os.walk(root, followlinks=False):
        base = Path(directory)
        for name in list(dirnames):
            path = base / name
            info = os.lstat(path)
            if stat.S_ISLNK(info.st_mode) or getattr(info, "st_file_attributes", 0) & 0x400:
                raise GateRefusal(f"external build cache contains an unsupported reparse directory: {path}")
        for name in filenames:
            path = base / name
            info = os.lstat(path)
            if not stat.S_ISREG(info.st_mode):
                raise GateRefusal(f"external build cache contains a non-regular file: {path}")
            relative = path.relative_to(root).as_posix()
            entries.append((relative, info.st_size, info.st_mtime_ns))
            total += info.st_size
    entries.sort(key=lambda item: item[0].encode("utf-8"))
    payload = json.dumps(entries, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return {"file_count": len(entries), "bytes": total, "metadata_sha256": hashlib.sha256(payload).hexdigest()}


def verify_external_cache(manifest: dict) -> dict:
    root = Path(manifest["external_cache_root"]).resolve()
    expected = manifest["external_cache_snapshot"]
    observed = tree_inventory(root)
    if observed != expected:
        raise GateRefusal("offline Cargo cache inventory changed; external writes are not silently ignored")
    return observed


def load_ledger(path: Path) -> tuple[dict | None, list[dict]]:
    if not path.exists():
        return None, []
    rows = []
    for line_no, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip():
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError as exc:
            raise GateRefusal(f"ledger line {line_no} is malformed; preserve and inspect it") from exc
        if not isinstance(row, dict):
            raise GateRefusal(f"ledger line {line_no} is not an object")
        rows.append(row)
    headers = [row for row in rows if row.get("record_type") == "campaign_header"]
    if len(headers) > 1 or (rows and rows[0].get("record_type") != "campaign_header"):
        raise GateRefusal("ledger header is missing, duplicated or not first")
    header = headers[0] if headers else None
    if header is None and any(row.get("record_type") in {"invocation", "invocation_start"} for row in rows):
        raise GateRefusal("ledger contains invocations without a campaign header")
    return header, rows


def root_set(values: list[str]) -> set[str]:
    return {canonical(value) for value in values}


def elapsed_seconds(value: object, label: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise GateRefusal(f"{label} must be a known nonnegative number")
    result = float(value)
    if not math.isfinite(result) or result < 0:
        raise GateRefusal(f"{label} must be a known nonnegative finite number")
    return result


def nonnegative_integer(value: object, label: str) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value < 0:
        raise GateRefusal(f"{label} must be a known nonnegative integer")
    return value


def preflight(manifest: dict) -> tuple[int, dict | None, list[dict]]:
    ledger = Path(manifest["ledger"]).resolve()
    lock = Path(str(ledger) + ".lock")
    if lock.exists():
        raise GateRefusal(f"supervisor lock exists; confirm no live run before recovery: {lock}")
    header, rows = load_ledger(ledger)
    starts = [row for row in rows if row.get("record_type") == "invocation_start"]
    completions = [row for row in rows if row.get("record_type") == "invocation"]
    start_ids = [row.get("invocation_index") for row in starts]
    done_ids = [row.get("invocation_index") for row in completions]
    if len(start_ids) != len(set(start_ids)) or len(done_ids) != len(set(done_ids)):
        raise GateRefusal("ledger has duplicate invocation indexes")
    if set(start_ids) - set(done_ids):
        raise GateRefusal("ledger has incomplete invocations; reconcile before admission")
    roots = [manifest["output_root"], *manifest["accounting_roots"]]
    if header is not None:
        if canonical(header.get("output_root", "")) != canonical(manifest["output_root"]):
            raise GateRefusal("manifest output root differs from the campaign ledger")
        if root_set(header.get("accounting_roots", [])) != root_set(roots):
            raise GateRefusal("manifest accounting roots differ from the campaign ledger")
    seen = [row.get("invocation_index", 0) for row in starts + completions]
    next_index = max(seen, default=0) + 1
    prior_seconds = 0.0
    for row in completions:
        launched = row.get("child_launched")
        if launched is True or launched == "assumed_launched" or row.get("reconciled") is True:
            prior_seconds += elapsed_seconds(row.get("wall_seconds"), "prior invocation wall_seconds")
        elif launched is False:
            measured = row.get("wall_seconds")
            if measured is not None:
                prior_seconds += elapsed_seconds(measured, "unlaunched invocation wall_seconds")
        else:
            raise GateRefusal("prior invocation launch status is unknown")
    if not math.isfinite(prior_seconds):
        raise GateRefusal("prior cumulative supervised time is invalid")
    offsets = manifest["resource_offsets"]
    limits = manifest["limits"]
    if prior_seconds > limits["cumulative_seconds"]:
        raise GateRefusal("prior ledger time already exceeds the manifest's aggregate time ceiling")
    if prior_seconds + offsets["supervised_seconds"] > AUTHORIZED["cumulative_seconds"]:
        raise GateRefusal("inherited prior execution already exceeds the 5,400-second campaign ceiling")
    return next_index, header, rows


def build_supervisor_args(manifest: dict, manifest_path: Path, manifest_sha256: str) -> list[str]:
    limits = manifest["limits"]
    args = [
        manifest["python_executable"], str(SUPERVISOR), "--ledger", manifest["ledger"],
        "--output-root", manifest["output_root"],
        "--output-ceiling", str(int(limits["output_ceiling"])),
        "--commit-limit", str(int(limits["commit_limit"])),
        "--disk-growth-limit", str(int(limits["disk_growth_limit"])),
        "--cumulative-seconds", str(int(limits["cumulative_seconds"])),
        "--write-transfer-limit", str(limits["write_transfer_limit_bytes"]),
    ]
    for root in manifest["accounting_roots"]:
        args += ["--accounting-root", root]
    all_bindings = list(manifest["bindings"]) + [
        {"path": str(SUPERVISOR), "sha256": manifest["supervisor_sha256"]},
        {"path": str(Path(__file__).resolve()), "sha256": manifest["gate_sha256"]},
        {"path": str(manifest_path.resolve()), "sha256": manifest_sha256},
    ]
    for binding in all_bindings:
        args += ["--expect-sha256", f"{binding['path']}={binding['sha256']}"]
    args += ["--", *manifest["command"]]
    return args


def assert_row_qualified(
    manifest: dict, rows: list[dict], expected_index: int, process_exit: int,
) -> dict:
    starts = [row for row in rows if row.get("record_type") == "invocation_start"
              and row.get("invocation_index") == expected_index]
    done = [row for row in rows if row.get("record_type") == "invocation"
            and row.get("invocation_index") == expected_index]
    if len(starts) != 1 or len(done) != 1:
        raise GateRefusal(f"expected one start and one completion ledger row for invocation {expected_index}")
    start_pos = rows.index(starts[0])
    done_pos = rows.index(done[0])
    if start_pos >= done_pos:
        raise GateRefusal("completion row does not follow its durable start row")
    if any(row.get("record_type") in {"invocation", "invocation_start"}
           and row.get("invocation_index", 0) > expected_index for row in rows):
        raise GateRefusal("unexpected concurrent invocation appeared before qualification readback")
    row = done[0]
    expected_bindings = {
        canonical(item["path"]): item["sha256"]
        for item in list(manifest["bindings"]) + [
            {"path": str(SUPERVISOR), "sha256": manifest["supervisor_sha256"]},
            {"path": str(Path(__file__).resolve()), "sha256": manifest["gate_sha256"]},
            {"path": str(manifest.get("_manifest_path")), "sha256": manifest["_manifest_sha256"]},
        ]
    }
    observed_checks = row.get("binding_checks", [])
    observed_bindings = {canonical(item["path"]): item.get("observed_sha256") for item in observed_checks}
    expected_checks = {canonical(item["path"]): item.get("expected_sha256") for item in observed_checks}
    if (len(observed_checks) != len(expected_bindings)
            or observed_bindings != expected_bindings or expected_checks != expected_bindings
            or not all(item.get("match") is True for item in observed_checks)):
        raise GateRefusal("ledger binding checks do not exactly match the frozen run manifest")
    if row.get("supervisor_sha256") != manifest["supervisor_sha256"] or row.get("supervisor_version") != "atlas-supervisor/v2":
        raise GateRefusal("ledger does not identify the expected Supervisor v2 bytes")
    if row.get("refused") is not False or row.get("child_launched") is not True or row.get("reconciled") is True:
        raise GateRefusal("ledger records a refused, unlaunched or reconciled invocation")
    if row.get("exit_code") != 0 or process_exit != 0:
        raise GateRefusal(f"successful child and wrapper exit required; child={row.get('exit_code')} wrapper={process_exit}")
    if row.get("stop_reason") is not None or row.get("output_ceiling_crossed") is not False:
        raise GateRefusal("ledger records a stop reason or output-ceiling crossing despite process status")
    if row.get("commit_limit_bytes") != manifest["limits"]["commit_limit"]:
        raise GateRefusal("ledger commit limit differs from the frozen manifest")
    expected_commit = manifest["limits"]["commit_limit"]
    peak_commit = row.get("job_peak_commit_bytes")
    if isinstance(peak_commit, bool) or not isinstance(peak_commit, int) or peak_commit <= 0 or peak_commit > expected_commit:
        raise GateRefusal("job peak commit is missing, zero/unknown, or above the admitted cap")
    if row.get("job_commit_limit_readback_bytes") != expected_commit:
        raise GateRefusal("Job Object commit limit readback does not match the admitted cap")
    offsets = manifest["resource_offsets"]
    output_high = nonnegative_integer(row.get("output_high_water_bytes"), "output high-water bytes")
    disk_high = nonnegative_integer(row.get("disk_growth_high_water_bytes"), "disk-growth high-water bytes")
    if output_high + offsets["output_bytes"] > AUTHORIZED["output_ceiling"]:
        raise GateRefusal("diagnostic output accounting is missing or exceeds 1 GiB")
    if disk_high + offsets["disk_bytes"] > AUTHORIZED["disk_growth_limit"]:
        raise GateRefusal("disk-growth accounting is missing or exceeds 8 GiB")
    cumulative_after = elapsed_seconds(row.get("cumulative_seconds_after"), "cumulative supervised time")
    if cumulative_after > manifest["limits"]["cumulative_seconds"]:
        raise GateRefusal("cumulative supervised time exceeded the frozen run ceiling")
    if cumulative_after + offsets["supervised_seconds"] > AUTHORIZED["cumulative_seconds"]:
        raise GateRefusal("aggregate supervised time including inherited runs exceeds 5,400 seconds")
    write_bytes = row.get("write_transfer_bytes")
    if isinstance(write_bytes, bool) or not isinstance(write_bytes, int) or write_bytes < 0:
        raise GateRefusal("job-wide write exposure is unknown; it cannot be treated as zero")
    if write_bytes >= manifest["limits"]["write_transfer_limit_bytes"]:
        raise GateRefusal("per-invocation monotonic write-transfer limit was reached")
    known_write_cumulative = offsets["known_write_bytes"]
    unknown_write_invocations = offsets["unknown_write_invocations"]
    for previous in rows:
        if previous.get("record_type") == "invocation" and previous.get("invocation_index") != expected_index:
            value = previous.get("write_transfer_bytes")
            if isinstance(value, int) and value >= 0:
                known_write_cumulative += value
            elif previous.get("child_launched") is True or previous.get("reconciled") is True:
                unknown_write_invocations += 1
    known_write_cumulative += write_bytes
    return {
        "qualified": True,
        "run_id": manifest["run_id"],
        "invocation_index": expected_index,
        "ledger_status": "completed_without_stop_or_resource_crossing",
        "exit_code": row["exit_code"],
        "supervisor_sha256": row["supervisor_sha256"],
        "manifest_sha256": manifest["_manifest_sha256"],
        "job_peak_commit_bytes": peak_commit,
        "output_high_water_bytes": row["output_high_water_bytes"],
        "disk_growth_high_water_bytes": row["disk_growth_high_water_bytes"],
        "cumulative_seconds_after": cumulative_after,
        "job_write_transfer_bytes": write_bytes,
        "job_write_delete_exposure_upper_bound_bytes": row.get("write_delete_exposure_bytes"),
        "known_job_write_transfer_cumulative_bytes": known_write_cumulative,
        "unknown_prior_write_invocations": unknown_write_invocations,
        "write_exposure_caveat": "prior supervisor-v1 or reconciled invocations with missing counters remain unknown, not zero",
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--manifest-sha256", required=True)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)
    try:
        manifest_path = args.manifest.resolve()
        manifest = validate_limits(read_manifest(manifest_path, args.manifest_sha256))
        verify_environment_fingerprint(manifest)
        verify_external_cache(manifest)
        manifest["_manifest_path"] = str(manifest_path)
        manifest["_manifest_sha256"] = args.manifest_sha256
        verify_bindings(manifest, manifest_path, args.manifest_sha256)
        expected_index, _, _ = preflight(manifest)
        environment = validate_environment(manifest)
        command = build_supervisor_args(manifest, manifest_path, args.manifest_sha256)
    except (GateRefusal, OSError, ValueError, KeyError, TypeError) as exc:
        print(json.dumps({"qualified": False, "stage": "preflight", "reason": str(exc)}), file=sys.stderr)
        return 4
    if args.dry_run:
        print(json.dumps({
            "qualified": None,
            "dry_run": True,
            "run_id": manifest["run_id"],
            "expected_invocation_index": expected_index,
            "manifest_sha256": args.manifest_sha256,
            "command": command,
            "environment_keys": sorted(environment),
        }, indent=2))
        return 0

    os.environ.update(environment)
    process = subprocess.run(command, cwd=manifest.get("cwd"))
    try:
        _, rows = load_ledger(Path(manifest["ledger"]).resolve())
        result = assert_row_qualified(manifest, rows, expected_index, process.returncode)
        verify_external_cache(manifest)
    except (GateRefusal, OSError, ValueError, KeyError, TypeError) as exc:
        print(json.dumps({
            "qualified": False,
            "stage": "ledger_postflight",
            "run_id": manifest["run_id"],
            "expected_invocation_index": expected_index,
            "process_exit": process.returncode,
            "reason": str(exc),
        }, indent=2), file=sys.stderr)
        return 5
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
