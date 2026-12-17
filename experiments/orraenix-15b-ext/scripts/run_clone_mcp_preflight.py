"""Read-only MCP preflight through the isolated FDR-11 R2 clone adapter."""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
ADAPTER = Path(r"C:\code land\clean-rust\experiments\orraenix-agent-frozen-clone-v02\mcp\foundry_agent_mcp.py")
STATE = Path(r"C:\Users\shuga\AppData\Local\ORRAENIX\FDR11-Agent-Frozen-Clone-V02\state\15B-ext")
OUT = ROOT / "experiments" / "orraenix-15b-ext" / "results"


def main() -> int:
    STATE.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env["ORRAENIX_FDR11_CLONE_STATE_DIR"] = str(STATE)
    proc = subprocess.Popen(
        [sys.executable, "-I", "-B", str(ADAPTER)],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        env=env,
    )

    def send(message: dict) -> dict:
        assert proc.stdin is not None and proc.stdout is not None
        proc.stdin.write(json.dumps(message, separators=(",", ":")) + "\n")
        proc.stdin.flush()
        line = proc.stdout.readline()
        if not line:
            raise RuntimeError("clone adapter closed stdout")
        return json.loads(line)

    try:
        send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "15B-ext-preflight", "version": "1"}}})
        assert proc.stdin is not None
        proc.stdin.write(json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}, separators=(",", ":")) + "\n")
        proc.stdin.flush()
        catalog = send({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
        names = [tool["name"] for tool in catalog["result"]["tools"]]
        summaries = []
        calls = [
            ("orraenix_codebase_status", {}),
            ("orraenix_codebase_discover", {"max_bytes": 8000}),
            ("orraenix_codebase_search", {"query": "Arc-Hybrid", "mode": "exact", "repository": "clean-rust", "limit": 5, "max_bytes": 8000}),
            ("orraenix_codebase_search", {"query": "Natural Logic", "mode": "exact", "repository": "clean-rust", "limit": 5, "max_bytes": 8000}),
            ("orraenix_codebase_search", {"query": "SyntaxGym", "mode": "exact", "repository": "clean-rust", "limit": 5, "max_bytes": 8000}),
            ("orraenix_codebase_search", {"query": "polychrony", "mode": "exact", "repository": "clean-rust", "limit": 5, "max_bytes": 8000}),
            ("orraenix_codebase_search", {"query": "UD_English-EWT", "mode": "exact", "repository": "clean-rust", "limit": 5, "max_bytes": 8000}),
            ("orraenix_codebase_search", {"query": "FraCaS", "mode": "exact", "repository": "clean-rust", "limit": 5, "max_bytes": 8000}),
            ("orraenix_codebase_search", {"query": "WSC273", "mode": "exact", "repository": "clean-rust", "limit": 5, "max_bytes": 8000}),
            ("orraenix_codebase_search", {"query": "Luz 10-seam gauntlet", "mode": "exact", "repository": "clean-rust", "limit": 5, "max_bytes": 8000}),
        ]
        for i, (name, arguments) in enumerate(calls, start=3):
            result = send({"jsonrpc": "2.0", "id": i, "method": "tools/call", "params": {"name": name, "arguments": arguments}})
            body = result.get("result", {})
            structured = body.get("structuredContent", {})
            summaries.append({
                "tool": name,
                "ok": structured.get("ok", not body.get("isError", False)),
                "generation": structured.get("generation"),
                "executed_lanes": structured.get("executed_lanes"),
                "query": structured.get("query"),
                "total_results": structured.get("total_results"),
                "results": [{"repository": x.get("repository"), "path": x.get("path"), "line_start": x.get("line_start"), "symbol_name": x.get("symbol_name")} for x in structured.get("results", [])],
                "error": body.get("content", [{}])[0].get("text") if body.get("isError") else None,
                "selected_status_fields": {key: structured.get(key) for key in ("authority", "principal", "authorized_files", "generation", "semantic_backend") if key in structured},
            })
        record = {"schema_version": "15B-EXT-CLONE-MCP-PREFLIGHT-v1", "authority": "Owner GO Amendment 01", "adapter": str(ADAPTER), "state_base": str(STATE), "tool_count": len(names), "tools": names, "semantic_mode_requested": False, "mode_for_searches": "exact", "searches": summaries}
        path = OUT / "15B-EXT-CLONE-MCP-PREFLIGHT-V01.json"
        path.write_text(json.dumps(record, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(json.dumps({"preflight": str(path), "tool_count": len(names), "searches": [{"query": x.get("query"), "total_results": x.get("total_results"), "paths": [r.get("path") for r in x.get("results", [])]} for x in summaries if x.get("query")], "status_ok": next((x.get("ok") for x in summaries if x["tool"].endswith("_status")), None)}, ensure_ascii=False, indent=2))
    finally:
        if proc.stdin:
            proc.stdin.close()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=3)
        if proc.stderr:
            err = proc.stderr.read()
            if err:
                print(json.dumps({"adapter_stderr": err[-4000:]}, ensure_ascii=False), file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
