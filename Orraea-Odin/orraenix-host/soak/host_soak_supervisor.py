#!/usr/bin/env python3
"""Resumable, low-rate 24-hour ORRAENIX host bridge soak for Windows."""

import argparse
import datetime as dt
import hashlib
import json
import os
import pathlib
import subprocess
import sys
import time
import urllib.error
import urllib.request


HOST_URL = "http://10.77.0.1:8787"
HOST_BINARY = pathlib.Path(r"C:\orraenix-host-target\orraenix_host_server.exe")
TOKEN_FILE = pathlib.Path(r"C:\Users\shuga\AppData\Local\ORRAENIX\runtime\host.token")
SSH_KEY = pathlib.Path(r"C:\Users\shuga\.ssh\orraenix_lab_ed25519")
VAULT_ROOT = pathlib.Path(r"D:\orraenix-r08-live\host-state")
HOST_STDOUT = pathlib.Path(r"D:\orraenix-r08-live\host-logs\host.stdout.log")
HOST_STDERR = pathlib.Path(r"D:\orraenix-r08-live\host-logs\host.stderr.log")
PORT = 8787
HEALTH_INTERVAL_SECONDS = 60
EXEC_INTERVAL_SECONDS = 300
HTTP_TIMEOUT_SECONDS = 150


def now_utc():
    return dt.datetime.now(dt.timezone.utc)


def iso(value):
    return value.astimezone().isoformat(timespec="seconds")


def write_json_atomic(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(value, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)


def sha256_file(path):
    h = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def listener_pid():
    result = subprocess.run(
        ["netstat.exe", "-ano", "-p", "tcp"],
        capture_output=True,
        text=True,
        timeout=10,
        check=False,
    )
    for line in result.stdout.splitlines():
        fields = line.split()
        if len(fields) < 5 or fields[0].upper() != "TCP" or fields[3].upper() != "LISTENING":
            continue
        if fields[1].endswith(":8787") and ("10.77.0.1" in fields[1] or "0.0.0.0" in fields[1]):
            try:
                return int(fields[4])
            except ValueError:
                pass
    return None


def process_alive(pid):
    if not pid:
        return False
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError):
        return False


def is_host_process(pid):
    if not process_alive(pid):
        return False
    command = (
        f"$p=Get-Process -Id {int(pid)} -ErrorAction SilentlyContinue; "
        "if ($p) { $p.Path }"
    )
    result = subprocess.run(
        ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
        capture_output=True,
        text=True,
        timeout=15,
        check=False,
    )
    return result.returncode == 0 and os.path.normcase(result.stdout.strip()) == os.path.normcase(str(HOST_BINARY))


def process_metrics(pid):
    if not pid:
        return None
    command = (
        f"$p=Get-Process -Id {int(pid)} -ErrorAction SilentlyContinue; "
        "if ($p) { $p | Select-Object Id,CPU,WorkingSet64,PrivateMemorySize64 | ConvertTo-Json -Compress }"
    )
    result = subprocess.run(
        ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
        capture_output=True,
        text=True,
        timeout=15,
        check=False,
    )
    if result.returncode != 0 or not result.stdout.strip():
        return None
    try:
        row = json.loads(result.stdout)
        return {
            "cpu_seconds": row.get("CPU"),
            "working_set_bytes": row.get("WorkingSet64"),
            "private_bytes": row.get("PrivateMemorySize64"),
        }
    except (json.JSONDecodeError, AttributeError):
        return None


class HostClient:
    def __init__(self, token):
        self.token = token

    def request(self, method, path, body=None, authorized=True):
        headers = {"Accept": "application/json"}
        if authorized:
            headers["Authorization"] = "Bearer " + self.token
        data = None
        if body is not None:
            data = json.dumps(body, separators=(",", ":")).encode("utf-8")
            headers["Content-Type"] = "application/json"
            headers["MCP-Protocol-Version"] = "2025-11-25"
        request = urllib.request.Request(HOST_URL + path, data=data, headers=headers, method=method)
        started = time.monotonic()
        try:
            with urllib.request.urlopen(request, timeout=HTTP_TIMEOUT_SECONDS) as response:
                raw = response.read(300 * 1024)
                status = response.status
            payload = json.loads(raw.decode("utf-8")) if raw else None
            return status, payload, (time.monotonic() - started) * 1000.0
        except urllib.error.HTTPError as error:
            return error.code, None, (time.monotonic() - started) * 1000.0

    def rpc(self, method, params=None, request_id=1):
        body = {"jsonrpc": "2.0", "id": request_id, "method": method, "params": params or {}}
        status, payload, elapsed_ms = self.request("POST", "/mcp", body)
        if status != 200 or not isinstance(payload, dict) or "error" in payload:
            raise RuntimeError(f"MCP {method} failed with HTTP {status}")
        return payload.get("result"), elapsed_ms


def tool_call(client, name, arguments, request_id):
    result, elapsed_ms = client.rpc(
        "tools/call", {"name": name, "arguments": arguments}, request_id
    )
    if not isinstance(result, dict) or not result.get("content"):
        raise RuntimeError(f"{name} returned no content")
    text = result["content"][0].get("text", "")
    try:
        payload = json.loads(text)
    except json.JSONDecodeError as error:
        raise RuntimeError(f"{name} returned invalid receipt JSON") from error
    return result, payload, elapsed_ms


def launch_listener(run_dir):
    if not HOST_BINARY.is_file() or not TOKEN_FILE.is_file() or not SSH_KEY.is_file():
        raise RuntimeError("listener binary, token file, or SSH key is unavailable")
    HOST_STDOUT.parent.mkdir(parents=True, exist_ok=True)
    out = HOST_STDOUT.open("ab")
    err = HOST_STDERR.open("ab")
    flags = getattr(subprocess, "CREATE_NO_WINDOW", 0x08000000)
    try:
        process = subprocess.Popen(
            [
                str(HOST_BINARY),
                "--bind", "10.77.0.1:8787",
                "--token-file", str(TOKEN_FILE),
                "--vault-root", str(VAULT_ROOT),
                "--ssh-key", str(SSH_KEY),
            ],
            stdin=subprocess.DEVNULL,
            stdout=out,
            stderr=err,
            cwd=str(run_dir),
            creationflags=flags,
            close_fds=True,
        )
    finally:
        out.close()
        err.close()
    return process.pid


def ensure_listener(client, previous_pid, run_dir):
    status, payload, latency = client.request("GET", "/health")
    if status == 200 and isinstance(payload, dict) and payload.get("status") == "ok":
        return listener_pid() or previous_pid, latency, None

    # Do not start a duplicate if a process still owns the port or is booting.
    if listener_pid() is not None or is_host_process(previous_pid):
        return previous_pid, latency, f"health endpoint returned HTTP {status}"

    pid = launch_listener(run_dir)
    for _ in range(15):
        time.sleep(1)
        status, payload, latency = client.request("GET", "/health")
        if status == 200 and isinstance(payload, dict) and payload.get("status") == "ok":
            return listener_pid() or pid, latency, None
        if not process_alive(pid):
            break
    return pid, latency, f"listener restart did not become healthy (HTTP {status})"


def run_periodic_probes(client, seq, run_id):
    checks = []
    initialize, init_ms = client.rpc(
        "initialize",
        {
            "protocolVersion": "2025-11-25",
            "capabilities": {},
            "clientInfo": {"name": "orraenix-host-soak", "version": "1"},
        },
        seq * 10 + 1,
    )
    if initialize.get("protocolVersion") != "2025-11-25":
        raise RuntimeError("initialize protocol version mismatch")
    checks.append({"name": "initialize", "ok": True, "latency_ms": round(init_ms, 2)})

    catalog, catalog_ms = client.rpc("tools/list", {}, seq * 10 + 2)
    names = {tool.get("name") for tool in catalog.get("tools", [])}
    if "workspace_exec" not in names or "workspace_cancel" not in names or len(names) != 7:
        raise RuntimeError("tool catalog changed or omitted workspace tools")
    checks.append({"name": "tools_list", "ok": True, "tool_count": len(names), "latency_ms": round(catalog_ms, 2)})

    exec_result, receipt, exec_ms = tool_call(
        client,
        "workspace_exec",
        {
            "job_id": f"soak-{run_id}-{seq}",
            "remote_path": "/workspace",
            "command": "test -d /workspace && printf ORRAENIX_SOAK_OK",
        },
        seq * 10 + 3,
    )
    if exec_result.get("isError") or receipt.get("status") != 0 or receipt.get("exit_code") != 0 or receipt.get("stdout") != "ORRAENIX_SOAK_OK":
        raise RuntimeError("workspace_exec did not return the expected scoped result")
    checks.append({"name": "workspace_exec", "ok": True, "latency_ms": round(exec_ms, 2)})

    if seq == 1:
        denied_status, _, denied_ms = client.request("GET", "/health", authorized=False)
        if denied_status != 401:
            raise RuntimeError(f"unauthenticated request returned HTTP {denied_status}")
        checks.append({"name": "unauthenticated_denied", "ok": True, "latency_ms": round(denied_ms, 2)})

        cancel_id = f"soak-cancel-{run_id}"
        _, cancelled, cancel_ms = tool_call(
            client, "workspace_cancel", {"job_id": cancel_id}, seq * 10 + 4
        )
        if cancelled.get("cancelled") is not True:
            raise RuntimeError("workspace_cancel did not mark the queued job")
        _, blocked, block_ms = tool_call(
            client,
            "workspace_exec",
            {"job_id": cancel_id, "remote_path": "/workspace", "command": "printf SHOULD_NOT_RUN"},
            seq * 10 + 5,
        )
        if blocked.get("status") != 2 or blocked.get("stdout"):
            raise RuntimeError("cancelled queued command was not blocked")
        checks.append({"name": "queued_cancel", "ok": True, "latency_ms": round(cancel_ms + block_ms, 2)})

    if seq == 1 or seq % 12 == 0:
        _, out_of_scope, scope_ms = tool_call(
            client,
            "workspace_exec",
            {"job_id": f"soak-scope-{run_id}-{seq}", "remote_path": "/workspace/../etc", "command": "pwd"},
            seq * 10 + 6,
        )
        if out_of_scope.get("status") != 1:
            raise RuntimeError("out-of-scope path was not rejected")
        checks.append({"name": "path_scope_denied", "ok": True, "latency_ms": round(scope_ms, 2)})
    return checks


def acquire_singleton(path):
    import msvcrt

    handle = path.open("a+b")
    handle.seek(0)
    if handle.read(1) == b"":
        handle.seek(0)
        handle.write(b"0")
        handle.flush()
    handle.seek(0)
    try:
        msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
    except OSError as error:
        handle.close()
        raise RuntimeError("another supervisor already holds the run lock") from error
    return handle


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--run-dir", required=True)
    parser.add_argument("--duration-hours", type=float, default=24.0)
    parser.add_argument("--health-interval-seconds", type=int, default=HEALTH_INTERVAL_SECONDS)
    parser.add_argument("--exec-interval-seconds", type=int, default=EXEC_INTERVAL_SECONDS)
    args = parser.parse_args()

    run_dir = pathlib.Path(args.run_dir)
    run_dir.mkdir(parents=True, exist_ok=True)
    lock = acquire_singleton(run_dir / "supervisor.lock")
    try:
        start_path = run_dir / "SOAK-START.json"
        final_path = run_dir / "FINAL-RECEIPT.json"
        if final_path.exists():
            return 0
        token = TOKEN_FILE.read_text(encoding="utf-8").strip()
        if len(token) < 32:
            raise RuntimeError("runtime token is missing or too short")
        if not HOST_BINARY.is_file() or not SSH_KEY.is_file():
            raise RuntimeError("host binary or SSH key is unavailable")
        client = HostClient(token)

        if start_path.exists():
            meta = json.loads(start_path.read_text(encoding="utf-8"))
            run_id = meta["run_id"]
            started = dt.datetime.fromisoformat(meta["started_utc"])
            duration_seconds = int(meta["duration_seconds"])
        else:
            started = now_utc()
            duration_seconds = int(args.duration_hours * 3600)
            run_id = started.strftime("%Y%m%dT%H%M%SZ")
            meta = {
                "run_id": run_id,
                "status": "running",
                "started_utc": started.isoformat(),
                "started_local": iso(started),
                "duration_hours": args.duration_hours,
                "duration_seconds": duration_seconds,
                "health_interval_seconds": args.health_interval_seconds,
                "exec_interval_seconds": args.exec_interval_seconds,
                "host_url": HOST_URL,
                "host_binary_sha256": sha256_file(HOST_BINARY),
                "supervisor_sha256": sha256_file(pathlib.Path(__file__)),
                "mode": "LAN bridge, observation only; legacy routes unchanged",
            }
            write_json_atomic(start_path, meta)

        samples_path = run_dir / "samples.jsonl"
        seq = 0
        failures = 0
        active_seconds = 0.0
        previous_time = None
        previous_ok = False
        if samples_path.exists():
            with samples_path.open("r", encoding="utf-8") as existing:
                for line in existing:
                    try:
                        old = json.loads(line)
                        seq = max(seq, int(old.get("seq", 0)))
                        failures += int(not old.get("ok", False))
                        active_seconds = max(active_seconds, float(old.get("active_seconds", 0)))
                        previous_time = dt.datetime.fromisoformat(old["time_utc"])
                        previous_ok = bool(old.get("ok", False))
                    except (ValueError, json.JSONDecodeError):
                        failures += 1

        if active_seconds >= duration_seconds:
            final = {
                "status": "completed" if failures == 0 else "completed_with_failures",
                "run_id": run_id,
                "started_local": meta["started_local"],
                "ended_local": iso(now_utc()),
                "duration_seconds": round(active_seconds, 1),
                "samples": seq,
                "failures": failures,
                "host_pid": listener_pid(),
                "host_binary_sha256": sha256_file(HOST_BINARY),
                "legacy_routes_retired": False,
            }
            write_json_atomic(final_path, final)
            write_json_atomic(run_dir / "CURRENT-STATUS.json", final)
            return 0

        pid = listener_pid()
        next_exec = time.monotonic()
        while active_seconds < duration_seconds:
            cycle_started = time.monotonic()
            seq += 1
            timestamp = now_utc()
            row = {
                "seq": seq,
                "time_utc": timestamp.isoformat(),
                "time_local": iso(timestamp),
                "elapsed_seconds": round((timestamp - started).total_seconds(), 1),
                "ok": True,
                "checks": [],
                "listener_pid": pid,
            }
            pid, health_ms, listener_error = ensure_listener(client, pid, run_dir)
            row["listener_pid"] = pid
            row["checks"].append({"name": "health", "ok": listener_error is None, "latency_ms": round(health_ms, 2)})
            if listener_error:
                row["ok"] = False
                row["error"] = listener_error

            if row["ok"] and time.monotonic() >= next_exec:
                try:
                    row["checks"].extend(run_periodic_probes(client, seq, run_id))
                    next_exec = time.monotonic() + args.exec_interval_seconds
                except Exception as error:  # Keep the 24-hour observation running after transient faults.
                    row["ok"] = False
                    row["error"] = str(error)
            if seq % 5 == 0:
                row["host_metrics"] = process_metrics(pid)
            if not row["ok"]:
                failures += 1
            gap_seconds = (
                max(0.0, (timestamp - previous_time).total_seconds())
                if previous_time is not None
                else 0.0
            )
            active_delta = 0.0
            if row["ok"] and previous_ok and gap_seconds <= args.health_interval_seconds * 1.5:
                active_delta = min(gap_seconds, float(args.health_interval_seconds))
            active_seconds += active_delta
            row["gap_since_last_sample_seconds"] = round(gap_seconds, 1)
            row["active_delta_seconds"] = round(active_delta, 1)
            row["active_seconds"] = round(active_seconds, 1)
            remaining = max(0, duration_seconds - active_seconds)
            row["estimated_end_local"] = iso(now_utc() + dt.timedelta(seconds=remaining))
            with samples_path.open("a", encoding="utf-8", buffering=1) as log:
                log.write(json.dumps(row, separators=(",", ":")) + "\n")
                log.flush()
                os.fsync(log.fileno())
            status = {
                "status": "running",
                "run_id": run_id,
                "started_local": meta["started_local"],
                "active_seconds": round(active_seconds, 1),
                "target_active_seconds": duration_seconds,
                "estimated_end_local": row["estimated_end_local"],
                "samples": seq,
                "failures": failures,
                "last_sample": row,
            }
            write_json_atomic(run_dir / "CURRENT-STATUS.json", status)
            sleep_for = min(
                args.health_interval_seconds,
                max(0.0, float(duration_seconds - active_seconds)),
            )
            sleep_for = max(0.0, sleep_for - (time.monotonic() - cycle_started))
            if sleep_for:
                time.sleep(sleep_for)
            previous_time = timestamp
            previous_ok = row["ok"]

        final = {
            "status": "completed" if failures == 0 else "completed_with_failures",
            "run_id": run_id,
            "started_local": meta["started_local"],
            "ended_local": iso(now_utc()),
            "duration_seconds": round(active_seconds, 1),
            "wall_elapsed_seconds": round((now_utc() - started).total_seconds(), 1),
            "samples": seq,
            "failures": failures,
            "host_pid": listener_pid(),
            "host_binary_sha256": sha256_file(HOST_BINARY),
            "supervisor_sha256": sha256_file(pathlib.Path(__file__)),
            "legacy_routes_retired": False,
        }
        write_json_atomic(final_path, final)
        write_json_atomic(run_dir / "CURRENT-STATUS.json", final)
        return 0
    finally:
        lock.close()


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        try:
            run_dir = pathlib.Path(sys.argv[sys.argv.index("--run-dir") + 1])
            run_dir.mkdir(parents=True, exist_ok=True)
            with (run_dir / "SUPERVISOR-ERRORS.jsonl").open("a", encoding="utf-8") as log:
                log.write(json.dumps({"time_utc": now_utc().isoformat(), "error": str(error)}) + "\n")
        except Exception:
            pass
        if sys.stderr is not None:
            print(f"soak supervisor error: {error}", file=sys.stderr)
        raise SystemExit(1)
