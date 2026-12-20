"""Bounded clone-local MCP smoke gate; this is not a benchmark or qualification run."""

from __future__ import annotations

import hashlib
import json
import os
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


PACKAGE = Path(__file__).resolve().parents[1]
ADAPTER = PACKAGE / "mcp" / "foundry_agent_mcp.py"
CATALOG = PACKAGE / "mcp" / "FOUNDRY-TOOLS-V11-R2.json"
SNAPSHOT_FILE = PACKAGE / "snapshots" / "clean-rust" / "incremental-fst" / "src" / "map" / "mod.rs"
RECEIPT = PACKAGE / "receipts" / "15B-00-CLONE-SMOKE-ATTEMPT-02.json"
STATE_BASE = (
    Path(os.environ.get("LOCALAPPDATA", Path.home() / "AppData" / "Local"))
    / "ORRAENIX"
    / "FDR11-Agent-Frozen-Clone-V02"
    / "state"
    / "15B-00"
)
TIMEOUT_SECONDS = 120


def rpc(request_id: int, method: str, params: dict[str, Any] | None = None) -> dict[str, Any]:
    return {"jsonrpc": "2.0", "id": request_id, "method": method, "params": params or {}}


def tool_call(request_id: int, name: str, arguments: dict[str, Any]) -> dict[str, Any]:
    return rpc(request_id, "tools/call", {"name": name, "arguments": arguments})


def response_map(stdout: str) -> dict[int, dict[str, Any]]:
    responses: dict[int, dict[str, Any]] = {}
    for line in stdout.splitlines():
        if not line.strip():
            continue
        item = json.loads(line)
        if isinstance(item.get("id"), int):
            responses[item["id"]] = item
    return responses


def result_for(responses: dict[int, dict[str, Any]], request_id: int) -> dict[str, Any]:
    response = responses[request_id]
    if "error" in response:
        raise RuntimeError(f"MCP request {request_id} failed: {response['error']}")
    return response["result"]


def main() -> int:
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    expected_names = sorted(item["name"] for item in catalog)
    requests = [
        rpc(1, "initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "15B-00", "version": "1"}}),
        {"jsonrpc": "2.0", "method": "notifications/initialized"},
        rpc(2, "tools/list"),
        tool_call(3, "orraenix_codebase_discover", {"max_bytes": 4096}),
        tool_call(4, "orraenix_codebase_status", {}),
        tool_call(5, "orraenix_codebase_search", {"query": "IncrementalFstMap", "mode": "exact", "repository": "clean-rust", "limit": 5, "max_bytes": 4096}),
        tool_call(6, "orraenix_codebase_search", {"query": "IncrementalFstMa", "mode": "fuzzy", "repository": "clean-rust", "limit": 5, "max_bytes": 4096}),
        tool_call(7, "orraenix_codebase_search", {"query": "IncrementalFstMap", "repository": "clean-rust", "limit": 5, "max_bytes": 4096}),
        tool_call(8, "orraenix_codebase_read", {"repository": "clean-rust", "path": "incremental-fst/src/map/mod.rs", "start_byte": 0, "max_bytes": 128}),
        tool_call(9, "orraenix_code_references", {"symbol": "IncrementalFstMap", "limit": 5, "max_bytes": 4096}),
        tool_call(10, "orraenix_codebase_peek", {"query": "IncrementalFstMap", "limit": 5, "max_bytes": 4096}),
        tool_call(11, "orraenix_codebase_search", {"query": "IncrementalFstMap", "mode": "semantic", "repository": "clean-rust", "limit": 5, "max_bytes": 4096}),
        tool_call(12, "orraenix_codebase_peek", {"query": "IncrementalFstMap", "mode": "semantic", "limit": 5, "max_bytes": 4096}),
    ]
    payload = "\n".join(json.dumps(item, ensure_ascii=False) for item in requests) + "\n"
    env = os.environ.copy()
    env["ORRAENIX_FDR11_CLONE_STATE_DIR"] = str(STATE_BASE)
    creationflags = getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0)
    started = time.monotonic()
    started_utc = datetime.now(timezone.utc).isoformat()
    process = subprocess.Popen(
        [sys.executable, "-I", "-B", str(ADAPTER)],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        creationflags=creationflags,
        env=env,
    )
    state_dir = STATE_BASE / f"process-{process.pid}"
    stdout = ""
    stderr = ""
    failure: str | None = None
    try:
        stdout, stderr = process.communicate(payload, timeout=TIMEOUT_SECONDS)
        if process.returncode != 0:
            failure = f"adapter exited {process.returncode}"
        responses = response_map(stdout)
        init = result_for(responses, 1)
        listed_tools = result_for(responses, 2).get("tools", [])
        actual_names = sorted(item.get("name", "") for item in listed_tools)
        if init.get("serverInfo", {}).get("version") != "0.2.0":
            raise RuntimeError("unexpected MCP server version")
        if actual_names != expected_names or len(actual_names) != 14:
            raise RuntimeError("published MCP tool surface differs from the frozen 14-tool catalog")

        outputs: dict[int, dict[str, Any]] = {}
        for request_id in (3, 4, 5, 6, 7, 8, 9, 10):
            call_result = result_for(responses, request_id)
            if call_result.get("isError"):
                raise RuntimeError(f"tool call {request_id} returned an error")
            value = call_result.get("structuredContent")
            if not isinstance(value, dict) or not value.get("ok"):
                raise RuntimeError(f"tool call {request_id} did not return host ok=true")
            outputs[request_id] = value

        expected_lanes = {5: ["chrysalis_exact"], 6: ["dragonfly_fuzzy"], 7: ["genesis_bm25f"]}
        for request_id, lanes in expected_lanes.items():
            if outputs[request_id].get("executed_lanes") != lanes:
                raise RuntimeError(f"tool call {request_id} executed unexpected lanes")
        if outputs[10].get("executed_lanes") != ["genesis_bm25f"]:
            raise RuntimeError("codebase_peek did not default to deterministic positional BM25F")

        source_text = outputs[8].get("source_text")
        if not isinstance(source_text, str) or not source_text:
            raise RuntimeError("byte-slice read returned no source text")
        expected_prefix = SNAPSHOT_FILE.read_bytes()[: len(source_text.encode("utf-8"))]
        if source_text.encode("utf-8") != expected_prefix:
            raise RuntimeError("byte-slice text differs from the frozen local snapshot")
        if outputs[8].get("start_byte") != 0:
            raise RuntimeError("byte-slice did not begin at byte zero")

        for request_id in (11, 12):
            denied = result_for(responses, request_id)
            denied_text = json.dumps(denied, ensure_ascii=False).lower()
            if not denied.get("isError") or "disabled" not in denied_text:
                raise RuntimeError(f"neural/adaptive search request {request_id} was not denied by the adapter")

        status = outputs[4]
        if status.get("watcher_running") or status.get("recovery_worker_running"):
            raise RuntimeError("clone smoke unexpectedly enabled watcher or recovery worker")
        semantic = status.get("semantic", {})
        backend = str(semantic.get("backend_label", "unknown")) if isinstance(semantic, dict) else "unknown"
        if "live_jina" in backend.lower() or "jina_768" in backend.lower():
            raise RuntimeError("status reports a live Jina backend")

        discovered = outputs[3]
        repositories = discovered.get("repositories", [])
        repo_names = sorted(
            item.get("repo_name", item.get("repository", item.get("name", "")))
            for item in repositories
            if isinstance(item, dict)
        )
        if set(repo_names) != {"clean-rust", "orraea", "phoenix"}:
            raise RuntimeError(f"unexpected clone repository set: {repo_names}")

        receipt = {
            "gate": "15B-00",
            "attempt": 2,
            "supersedes_attempt": 1,
            "status": "PASS",
            "scope": "bounded clone-local interface smoke; no benchmark or evaluation claim",
            "started_utc": started_utc,
            "duration_seconds": round(time.monotonic() - started, 3),
            "adapter_pid": process.pid,
            "state_base": str(STATE_BASE),
            "host_state_dir": str(state_dir),
            "host_started_through_clone_adapter": True,
            "mcp_server_version": init.get("serverInfo", {}).get("version"),
            "tool_count": len(actual_names),
            "tool_names": actual_names,
            "checks": {
                "tool_catalog_parity": True,
                "mcp_tool_prefix_translation": True,
                "exact_fst_lane": outputs[5]["executed_lanes"],
                "fuzzy_automata_lane": outputs[6]["executed_lanes"],
                "positional_bm25f_lane": outputs[7]["executed_lanes"],
                "omitted_mode_default": outputs[7].get("mode"),
                "peek_default_lane": outputs[10]["executed_lanes"],
                "byte_slice_matches_frozen_snapshot": True,
                "csr_references_tool_ok": outputs[9].get("ok"),
                "semantic_and_peek_neural_modes_denied": True,
                "live_jina_disabled": True,
                "watcher_and_recovery_worker_disabled": True,
                "repositories_are_local_clone_roots": repo_names,
            },
            "limitations": [
                "This smoke establishes only local adapter/host/tool parity.",
                "It does not reproduce FDR-11 R2 benchmark results or qualify the clone.",
                "The upstream 24-hour soak and owner visual sign-off remain pending.",
            ],
        }
        RECEIPT.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(receipt, ensure_ascii=False, indent=2))
        return 0
    except Exception as exc:
        if process.poll() is None:
            subprocess.run(
                ["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                capture_output=True,
                text=True,
                check=False,
            )
            try:
                extra_stdout, extra_stderr = process.communicate(timeout=5)
                stdout = stdout or extra_stdout
                stderr = stderr or extra_stderr
            except subprocess.TimeoutExpired:
                pass
        if isinstance(stdout, bytes):
            stdout = stdout.decode("utf-8", errors="replace")
        if isinstance(stderr, bytes):
            stderr = stderr.decode("utf-8", errors="replace")
        failure = failure or f"{type(exc).__name__}: {exc}"
        receipt = {
            "gate": "15B-00",
            "attempt": 2,
            "supersedes_attempt": 1,
            "status": "FAIL",
            "failure": failure,
            "duration_seconds": round(time.monotonic() - started, 3),
            "adapter_pid": process.pid,
            "state_base": str(STATE_BASE),
            "host_state_dir": str(state_dir),
            "stdout_sha256": hashlib.sha256(stdout.encode("utf-8")).hexdigest(),
            "stderr_sha256": hashlib.sha256(stderr.encode("utf-8")).hexdigest(),
        }
        RECEIPT.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        (PACKAGE / "receipts" / "15B-00-smoke-failed.stderr.log").write_text(stderr, encoding="utf-8")
        print(json.dumps(receipt, ensure_ascii=False, indent=2), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
