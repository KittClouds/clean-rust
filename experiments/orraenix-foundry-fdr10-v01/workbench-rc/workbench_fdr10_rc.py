"""Isolated FDR-10 Workbench Release Candidate exposing 52 existing Workbench R02 tools
plus all 14 Foundry computational intelligence tools backed by the single shared foundry-host authority.
Preserves D:\\orraenix-workbench-r02 and website-agent.json untouched.
"""

import argparse
import importlib.util
import json
import socket
import subprocess
import sys
from pathlib import Path

WORKBENCH_R02_PY = Path(r"D:\orraenix-workbench-r02\workbench.py")

FOUNDRY_TOOLS = [
    ("orraenix_codebase_discover", "Discover authorized repositories and worktrees (2 KiB default budget).", {
        "type": "object",
        "properties": {"offset": {"type": "integer", "minimum": 0}, "max_bytes": {"type": "integer", "minimum": 256, "maximum": 32768}},
    }),
    ("orraenix_codebase_status", "Inspect Foundry coverage, generation freshness, and maintenance health.", {
        "type": "object", "properties": {},
    }),
    ("orraenix_codebase_context", "Return a compact low-token architectural overview (4 KiB default budget).", {
        "type": "object",
        "properties": {"repository": {"type": "string"}, "offset": {"type": "integer", "minimum": 0}, "max_bytes": {"type": "integer", "minimum": 256, "maximum": 32768}},
    }),
    ("orraenix_codebase_search", "Adaptive hybrid code search across Chrysalis, GENESIS, and First Breath E1.", {
        "type": "object",
        "required": ["query"],
        "properties": {
            "query": {"type": "string", "minLength": 1},
            "scope": {"type": "object", "properties": {"repositories": {"type": "array", "items": {"type": "string"}}, "include_uncommitted": {"type": "boolean"}}},
            "policy": {"type": "string", "enum": ["adaptive", "exact", "lexical", "semantic", "hybrid"]},
            "language": {"type": "string"},
            "symbol_kind": {"type": "string"},
            "limit": {"type": "integer", "minimum": 1, "maximum": 50},
            "offset": {"type": "integer", "minimum": 0},
            "max_bytes": {"type": "integer", "minimum": 256, "maximum": 32768},
            "include_trace": {"type": "boolean"},
        },
    }),
    ("orraenix_codebase_peek", "Peek compact symbol signatures and docstrings without loading whole files (2 KiB default).", {
        "type": "object",
        "required": ["symbol"],
        "properties": {"symbol": {"type": "string", "minLength": 1}, "limit": {"type": "integer", "minimum": 1, "maximum": 20}, "offset": {"type": "integer", "minimum": 0}, "max_bytes": {"type": "integer"}},
    }),
    ("orraenix_codebase_read", "Read exact revision-bound source slice with canonical handle (16 KiB default budget).", {
        "type": "object",
        "required": ["repository", "path"],
        "properties": {"repository": {"type": "string"}, "path": {"type": "string"}, "start_line": {"type": "integer", "minimum": 1}, "max_lines": {"type": "integer", "minimum": 1, "maximum": 600}, "max_bytes": {"type": "integer"}},
    }),
    ("orraenix_implementation_lookup", "Lookup exact or normalized symbol definitions and trait implementations.", {
        "type": "object",
        "required": ["symbol"],
        "properties": {"symbol": {"type": "string", "minLength": 1}, "offset": {"type": "integer", "minimum": 0}, "max_bytes": {"type": "integer"}},
    }),
    ("orraenix_code_references", "Inspect incoming callers and references for a symbol from Pharos.", {
        "type": "object",
        "required": ["symbol"],
        "properties": {"symbol": {"type": "string", "minLength": 1}, "offset": {"type": "integer", "minimum": 0}, "max_bytes": {"type": "integer"}},
    }),
    ("orraenix_call_graph", "Return bounded call-graph neighborhood with resolution statuses.", {
        "type": "object",
        "required": ["symbol"],
        "properties": {"symbol": {"type": "string"}, "hops": {"type": "integer", "minimum": 1, "maximum": 3}, "limit_nodes": {"type": "integer", "minimum": 4, "maximum": 128}},
    }),
    ("orraenix_call_graph_path", "Find shortest bounded computational path between two symbols.", {
        "type": "object",
        "required": ["from", "to"],
        "properties": {"from": {"type": "string"}, "to": {"type": "string"}, "max_bytes": {"type": "integer"}},
    }),
    ("orraenix_code_impact", "Compute reverse dependency and caller change-impact projection.", {
        "type": "object",
        "properties": {"repository": {"type": "string"}, "path": {"type": "string"}, "symbol": {"type": "string"}, "offset": {"type": "integer"}, "max_bytes": {"type": "integer"}},
    }),
    ("orraenix_code_history", "Inspect revision and working-tree state enforcing current ACLs.", {
        "type": "object",
        "properties": {"repository": {"type": "string"}, "path": {"type": "string"}, "offset": {"type": "integer"}, "max_bytes": {"type": "integer"}},
    }),
    ("orraenix_code_compare", "Cross-generation and cross-repository file/symbol comparison.", {
        "type": "object",
        "required": ["left_repo", "right_repo"],
        "properties": {"left_repo": {"type": "string"}, "right_repo": {"type": "string"}, "path": {"type": "string"}, "offset": {"type": "integer"}, "max_bytes": {"type": "integer"}},
    }),
    ("orraenix_code_evidence", "Discover originating experiments, benchmark receipts, failed alternatives, and provenance.", {
        "type": "object",
        "required": ["query"],
        "properties": {"query": {"type": "string"}, "path": {"type": "string"}, "offset": {"type": "integer"}, "max_bytes": {"type": "integer"}},
    }),
]


def load_r02_workbench_module():
    spec = importlib.util.spec_from_file_location("wb_r02_base", str(WORKBENCH_R02_PY))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class SharedFoundryClient:
    """Connects either to an already-running shared foundry-host endpoint (reusing one persistent TCP socket)
    or falls back to a scoped stdio worker."""

    def __init__(self, endpoint_file: Path | None, foundry_bin: Path | None, principal: str):
        self.endpoint_file = endpoint_file
        self.foundry_bin = foundry_bin
        self.principal = principal
        self.next_id = 100
        self._ep_cache = None
        self._sock = None
        self._rfile = None

    def _ensure_socket(self):
        if self._ep_cache is None and self.endpoint_file and self.endpoint_file.exists():
            self._ep_cache = json.loads(self.endpoint_file.read_text(encoding="utf-8"))
        if self._ep_cache is None:
            return None
        if self._sock is None:
            host, port_s = self._ep_cache["addr"].rsplit(":", 1)
            s = socket.create_connection((host, int(port_s)), timeout=15)
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            self._sock = s
            self._rfile = s.makefile("r", encoding="utf-8")
        return self._ep_cache

    def call(self, native_tool: str, arguments: dict) -> dict:
        self.next_id += 1
        req_id = self.next_id
        payload = {
            "jsonrpc": "2.0",
            "id": req_id,
            "method": "tools/call",
            "authenticated_principal": self.principal,
            "params": {"name": native_tool, "arguments": arguments},
        }
        for _attempt in range(2):
            ep = self._ensure_socket()
            if ep is not None:
                try:
                    payload["auth_token"] = ep["token"]
                    self._sock.sendall((json.dumps(payload, separators=(",", ":")) + "\n").encode("utf-8"))
                    line = self._rfile.readline()
                    if not line:
                        raise ConnectionResetError("closed")
                    reply = json.loads(line)
                    return {k: reply[k] for k in ("result", "error") if k in reply}
                except OSError:
                    try:
                        if self._sock:
                            self._sock.close()
                    except OSError:
                        pass
                    self._sock = None
                    self._rfile = None
                    self._ep_cache = None
                    continue
            break

        if self.foundry_bin and self.foundry_bin.exists():
            ran = subprocess.run(
                [str(self.foundry_bin), "--stdio"],
                input=json.dumps(payload) + "\n",
                capture_output=True, encoding="utf-8", check=True, timeout=30,
            )
            reply = json.loads(ran.stdout.splitlines()[-1])
            return {k: reply[k] for k in ("result", "error") if k in reply}

        return {"error": {"code": -32000, "message": "Shared foundry-host unavailable"}}


class FoundryWorkbenchAdapter:
    def __init__(self, base_adapter, foundry_client: SharedFoundryClient):
        self.base = base_adapter
        self.foundry = foundry_client
        self.foundry_tools = {
            name: {
                "name": name,
                "description": desc,
                "inputSchema": schema,
                "annotations": {"readOnlyHint": True, "destructiveHint": False, "openWorldHint": False},
            }
            for name, desc, schema in FOUNDRY_TOOLS
        }
        # Map public tool name -> native engine dispatch name cleanly
        self.name_map = {
            name: name.removeprefix("orraenix_") for name, _, _ in FOUNDRY_TOOLS
        }

    @property
    def tools(self):
        return {**self.base.tools, **self.foundry_tools}

    def dispatch(self, method: str, params: dict) -> dict:
        if method == "tools/list":
            return {"result": {"tools": list(self.tools.values())}}
        if method != "tools/call":
            return self.base.dispatch(method, params)
        name = params.get("name")
        if name in self.name_map:
            args = params.get("arguments")
            if not isinstance(args, dict):
                return {"error": {"code": -32602, "message": "Invalid arguments object"}}
            return self.foundry.call(self.name_map[name], args)
        return self.base.dispatch(method, params)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("worker", type=Path)
    parser.add_argument("config", type=Path)
    parser.add_argument("--foundry-endpoint", type=Path, default=Path(r"C:\foundry-fdr10-state\foundry-endpoint.json"))
    parser.add_argument("--foundry-bin", type=Path, default=Path(r"C:\foundry-fdr10-target\release\foundry-host.exe"))
    parsed = parser.parse_args()

    wb_mod = load_r02_workbench_module()
    base = wb_mod.Governed(wb_mod.Workbench(parsed.worker, parsed.config))
    cfg = json.loads(parsed.config.read_text(encoding="utf-8"))
    principal = cfg.get("principal", "unknown")
    client = SharedFoundryClient(parsed.foundry_endpoint, parsed.foundry_bin, principal)
    adapter = FoundryWorkbenchAdapter(base, client)
    wb_mod.serve(adapter)
