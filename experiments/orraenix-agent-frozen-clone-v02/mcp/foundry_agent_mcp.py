"""Read-only MCP bridge for the isolated FDR-11 R2 host clone."""

from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path
from typing import Any


PACKAGE = Path(__file__).resolve().parents[1]
HOST = PACKAGE / "bin" / "foundry-host-v11.exe"
TOOLS_FILE = PACKAGE / "mcp" / "FOUNDRY-TOOLS-V11-R2.json"
REFERENCE = PACKAGE / "reference"
SNAPSHOTS = PACKAGE / "snapshots"
PROTOCOL_VERSION = "2024-11-05"


def load_tools() -> list[dict[str, Any]]:
    tools = json.loads(TOOLS_FILE.read_text(encoding="utf-8"))
    if len(tools) != 14 or len({item["name"] for item in tools}) != 14:
        raise RuntimeError("frozen Foundry catalog must contain 14 unique tools")
    return tools


TOOLS = load_tools()
TOOL_BY_NAME = {item["name"]: item for item in TOOLS}
HOST_PROCESS: subprocess.Popen[str] | None = None


def state_directory() -> Path:
    configured = os.environ.get("ORRAENIX_FDR11_CLONE_STATE_DIR")
    if not configured:
        raise RuntimeError("ORRAENIX_FDR11_CLONE_STATE_DIR must name a dedicated clone state directory")
    return Path(configured).expanduser().resolve() / f"process-{os.getpid()}"


def start_host() -> subprocess.Popen[str]:
    global HOST_PROCESS
    if HOST_PROCESS is not None and HOST_PROCESS.poll() is None:
        return HOST_PROCESS
    if not HOST.is_file():
        raise RuntimeError(f"frozen host binary is missing: {HOST}")

    command = [
        str(HOST),
        "--stdio",
        "--bind-principal",
        "remote_scientific_agent",
        "--state-dir",
        str(state_directory()),
        "--experiments-root",
        str(REFERENCE),
        "--fixture-embed",
    ]
    for repo in ("clean-rust", "orraea", "phoenix"):
        command.extend(["--root", f"{repo}={SNAPSHOTS / repo}"])
    creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    HOST_PROCESS = subprocess.Popen(
        command,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=sys.stderr,
        text=True,
        encoding="utf-8",
        bufsize=1,
        creationflags=creationflags,
    )
    return HOST_PROCESS


def call_host(name: str, arguments: dict[str, Any]) -> dict[str, Any]:
    host_name = name.removeprefix("orraenix_")
    host_arguments = dict(arguments)
    if name in {"orraenix_codebase_search", "orraenix_codebase_peek"}:
        requested_mode = host_arguments.get("mode", "lexical")
        if not isinstance(requested_mode, str):
            raise ValueError("search mode must be exact, fuzzy, or lexical")
        requested_mode = requested_mode.strip().lower()
        if requested_mode not in {"exact", "fuzzy", "lexical"}:
            raise ValueError("neural and adaptive search modes are disabled in the frozen clean-room adapter")
        host_arguments["mode"] = requested_mode
    process = start_host()
    if process.stdin is None or process.stdout is None:
        raise RuntimeError("frozen host stdio is unavailable")
    request = json.dumps({"tool": host_name, "args": host_arguments}, ensure_ascii=False)
    process.stdin.write(request + "\n")
    process.stdin.flush()
    response = process.stdout.readline()
    if not response:
        raise RuntimeError(f"frozen host exited with code {process.poll()}")
    result = json.loads(response)
    if not isinstance(result, dict):
        raise RuntimeError("frozen host returned a non-object response")
    return result


def mcp_response(request_id: Any, result: dict[str, Any]) -> dict[str, Any]:
    return {"jsonrpc": "2.0", "id": request_id, "result": result}


def handle(request: dict[str, Any]) -> dict[str, Any] | None:
    method = request.get("method")
    request_id = request.get("id")
    params = request.get("params") or {}

    if method == "notifications/initialized":
        return None
    if method == "initialize":
        return mcp_response(
            request_id,
            {
                "protocolVersion": PROTOCOL_VERSION,
                "capabilities": {"tools": {}},
                "serverInfo": {
                    "name": "orraenix-foundry-frozen-r2",
                    "version": "0.2.0",
                },
            },
        )
    if method == "tools/list":
        return mcp_response(request_id, {"tools": TOOLS})
    if method == "tools/call":
        name = params.get("name", "")
        arguments = params.get("arguments") or {}
        if name not in TOOL_BY_NAME:
            return {
                "jsonrpc": "2.0",
                "id": request_id,
                "error": {"code": -32601, "message": "Unknown frozen Foundry tool"},
            }
        if not isinstance(arguments, dict):
            return {
                "jsonrpc": "2.0",
                "id": request_id,
                "error": {"code": -32602, "message": "Tool arguments must be an object"},
            }
        try:
            output = call_host(name, arguments)
            return mcp_response(
                request_id,
                {
                    "content": [
                        {"type": "text", "text": json.dumps(output, ensure_ascii=False)}
                    ],
                    "structuredContent": output,
                    "isError": not bool(output.get("ok", False)),
                },
            )
        except Exception as exc:
            return mcp_response(
                request_id,
                {
                    "content": [{"type": "text", "text": f"Frozen Foundry error: {exc}"}],
                    "isError": True,
                },
            )
    if request_id is None:
        return None
    return {
        "jsonrpc": "2.0",
        "id": request_id,
        "error": {"code": -32601, "message": "Method not found"},
    }


def main() -> None:
    try:
        for line in sys.stdin:
            if not line.strip():
                continue
            try:
                request = json.loads(line)
                if not isinstance(request, dict):
                    raise ValueError("request must be an object")
                response = handle(request)
            except Exception as exc:
                response = {
                    "jsonrpc": "2.0",
                    "id": None,
                    "error": {"code": -32700, "message": str(exc)},
                }
            if response is not None:
                sys.stdout.write(json.dumps(response, ensure_ascii=False) + "\n")
                sys.stdout.flush()
    finally:
        if HOST_PROCESS is not None and HOST_PROCESS.poll() is None:
            if HOST_PROCESS.stdin is not None:
                HOST_PROCESS.stdin.close()
            try:
                HOST_PROCESS.wait(timeout=3)
            except subprocess.TimeoutExpired:
                HOST_PROCESS.terminate()


if __name__ == "__main__":
    main()
