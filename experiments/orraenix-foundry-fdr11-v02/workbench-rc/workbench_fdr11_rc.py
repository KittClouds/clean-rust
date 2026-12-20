"""Isolated FDR-11 Production-Equivalent Workbench MCP Release Candidate.

Supports two verified modes without touching any live file in D:\\orraenix-workbench-r02,
D:\\orraenix-hall-v01, or D:\\orraenix-hall-sync-v01:
  1. --mode stdio             : 38 base Workbench R02 stdio tools + 14 Foundry tools = 52 tools
  2. --mode tunnel-equivalent : 52 live Liber+Hall+R02 tunnel tools + 14 Foundry tools = 66 tools

All 14 Foundry tools talk over a single persistent TCP_NODELAY socket to the shared
`foundry-host-v11.exe` authority. The authenticated principal is pinned server-side
from the Workbench profile and can NEVER be overridden by caller tool arguments.
"""

import argparse
import hashlib
import importlib.util
import json
import os
import socket
import sys
import threading
from pathlib import Path

ROOT = Path(r"D:\orraenix-workbench-r02")
ROLLOUT = Path(r"D:\orraenix-hall-v01")
SYNC = Path(r"D:\orraenix-hall-sync-v01")
PHOENIX_NER = Path(
    r"C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r06\FREEZE-01-SMALL-HYBRID-ARMD"
)
WORKBENCH_R02_PY = ROOT / "workbench.py"

FOUNDRY_TOOLS = [
    (
        "orraenix_codebase_discover",
        "Discover authorized Foundry repositories, worktrees, and estate coverage.",
        {
            "type": "object",
            "properties": {
                "max_bytes": {"type": "integer", "minimum": 256, "maximum": 65536},
            },
        },
    ),
    (
        "orraenix_codebase_status",
        "Inspect Foundry generation, live watcher, semantic 768-dim Jina status, and coverage.",
        {"type": "object", "properties": {}},
    ),
    (
        "orraenix_codebase_context",
        "Return compact authorized architectural file listing within strict byte budget.",
        {
            "type": "object",
            "properties": {
                "repository": {"type": "string"},
                "max_bytes": {"type": "integer", "minimum": 256, "maximum": 65536},
            },
        },
    ),
    (
        "orraenix_codebase_search",
        "Search authorized symbols across Chrysalis, Dragonfly, GENESIS BM25F, and First Breath 768-dim E1.",
        {
            "type": "object",
            "required": ["query"],
            "properties": {
                "query": {"type": "string", "minLength": 1},
                "mode": {
                    "type": "string",
                    "enum": ["adaptive", "exact", "fuzzy", "lexical", "semantic", "hybrid"],
                },
                "repository": {"type": "string"},
                "limit": {"type": "integer", "minimum": 1, "maximum": 50},
                "max_bytes": {"type": "integer", "minimum": 256, "maximum": 65536},
            },
        },
    ),
    (
        "orraenix_codebase_peek",
        "Peek compact symbol signatures and metadata under tight token budget.",
        {
            "type": "object",
            "required": ["query"],
            "properties": {
                "query": {"type": "string", "minLength": 1},
                "limit": {"type": "integer", "minimum": 1, "maximum": 20},
                "max_bytes": {"type": "integer", "minimum": 256, "maximum": 16384},
            },
        },
    ),
    (
        "orraenix_codebase_read",
        "Read exact byte-preserving source slices with CRLF/LF fidelity and revision/epoch-bound cursor paging.",
        {
            "type": "object",
            "required": ["repository", "path"],
            "properties": {
                "repository": {"type": "string"},
                "path": {"type": "string"},
                "revision": {"type": "string"},
                "start_line": {"type": "integer", "minimum": 1},
                "end_line": {"type": "integer", "minimum": 1},
                "start_byte": {"type": "integer", "minimum": 0},
                "cursor": {"type": "string"},
                "max_bytes": {"type": "integer", "minimum": 64, "maximum": 262144},
            },
        },
    ),
    (
        "orraenix_implementation_lookup",
        "Lookup exact or normalized canonical symbol definitions across authorized repos.",
        {
            "type": "object",
            "required": ["symbol"],
            "properties": {
                "symbol": {"type": "string", "minLength": 1},
                "repository": {"type": "string"},
                "limit": {"type": "integer", "minimum": 1, "maximum": 50},
                "max_bytes": {"type": "integer", "minimum": 256, "maximum": 65536},
            },
        },
    ),
    (
        "orraenix_code_references",
        "Inspect incoming callers and references for a symbol via CSR Pharos adjacency.",
        {
            "type": "object",
            "required": ["symbol"],
            "properties": {
                "symbol": {"type": "string", "minLength": 1},
                "limit": {"type": "integer", "minimum": 1, "maximum": 200},
                "max_bytes": {"type": "integer", "minimum": 256, "maximum": 65536},
            },
        },
    ),
    (
        "orraenix_call_graph",
        "Traverse bounded CSR call-graph neighborhood with pre-traversal authorization.",
        {
            "type": "object",
            "required": ["symbol"],
            "properties": {
                "symbol": {"type": "string", "minLength": 1},
                "direction": {"type": "string", "enum": ["outgoing", "incoming", "both"]},
                "max_depth": {"type": "integer", "minimum": 1, "maximum": 6},
                "limit": {"type": "integer", "minimum": 1, "maximum": 200},
                "max_bytes": {"type": "integer", "minimum": 256, "maximum": 65536},
            },
        },
    ),
    (
        "orraenix_call_graph_path",
        "Find shortest authorized CSR path between two symbols (restricted intermediates blocked).",
        {
            "type": "object",
            "required": ["from_symbol", "to_symbol"],
            "properties": {
                "from_symbol": {"type": "string", "minLength": 1},
                "to_symbol": {"type": "string", "minLength": 1},
                "max_depth": {"type": "integer", "minimum": 1, "maximum": 8},
            },
        },
    ),
    (
        "orraenix_code_impact",
        "Compute reverse dependency impact closure over CSR incoming adjacency.",
        {
            "type": "object",
            "required": ["symbol"],
            "properties": {
                "symbol": {"type": "string", "minLength": 1},
                "max_depth": {"type": "integer", "minimum": 1, "maximum": 5},
                "limit": {"type": "integer", "minimum": 1, "maximum": 200},
                "max_bytes": {"type": "integer", "minimum": 256, "maximum": 65536},
            },
        },
    ),
    (
        "orraenix_code_history",
        "Inspect retained file revision history under current ACLs.",
        {
            "type": "object",
            "required": ["repository", "path"],
            "properties": {
                "repository": {"type": "string"},
                "path": {"type": "string"},
            },
        },
    ),
    (
        "orraenix_code_compare",
        "Compare two files or two retained revisions of the same file.",
        {
            "type": "object",
            "required": ["left_repository", "left_path"],
            "properties": {
                "left_repository": {"type": "string"},
                "left_path": {"type": "string"},
                "left_revision": {"type": "string"},
                "right_repository": {"type": "string"},
                "right_path": {"type": "string"},
                "right_revision": {"type": "string"},
            },
        },
    ),
    (
        "orraenix_code_evidence",
        "Query grounded experiment archaeology with SHA-256 verified provenance tiers.",
        {
            "type": "object",
            "required": ["topic"],
            "properties": {
                "topic": {"type": "string", "minLength": 1},
                "limit": {"type": "integer", "minimum": 1, "maximum": 30},
                "max_bytes": {"type": "integer", "minimum": 256, "maximum": 65536},
            },
        },
    ),
]


ROLE_TOKEN_FILE = {
    "desktop-owner": "desktop-owner.token",
    "desktop_owner": "desktop-owner.token",
    "local-engineering": "local-engineering.token",
    "local_engineering_agent": "local-engineering.token",
    "website-agent": "website-agent.token",
    "orraenix-website-agent": "website-agent.token",
    "remote_scientific_agent": "website-agent.token",
    "specialized-lab": "specialized-lab.token",
    "creative-agent": "creative-agent.token",
    "denied-agent": "denied-agent.token",
}


class SharedFoundryV11Client:
    """Thread-safe persistent TCP_NODELAY client talking to `foundry-host-v11.exe`.
    Authenticates its loopback session using the host-issued per-principal bearer token
    without touching admin tokens or allowing caller role overrides."""

    def __init__(self, endpoint_file: Path, principal: str):
        self.endpoint_file = endpoint_file
        self.principal = principal
        self._lock = threading.Lock()
        self._sock = None
        self._rfile = None
        self._ep_mtime = None
        self._auth_token = None

    def _resolve_role_token(self, ep: dict) -> str:
        tokens_dir = Path(ep.get("tokens_dir") or (self.endpoint_file.parent / "tokens"))
        tok_name = ROLE_TOKEN_FILE.get(self.principal.strip().lower(), "unknown.token")
        tok_path = tokens_dir / tok_name
        if not tok_path.exists():
            raise RuntimeError(f"role token file unavailable for '{self.principal}': {tok_path}")
        return tok_path.read_text(encoding="utf-8").strip()

    def _connect_locked(self):
        if not self.endpoint_file.exists():
            raise RuntimeError(f"foundry endpoint file missing: {self.endpoint_file}")
        st = self.endpoint_file.stat()
        if self._sock is not None and self._ep_mtime == st.st_mtime_ns:
            return
        self._close_locked()
        ep = json.loads(self.endpoint_file.read_text(encoding="utf-8"))
        tok = self._resolve_role_token(ep)
        host = ep.get("host", "127.0.0.1")
        port = int(ep["port"])
        sock = socket.create_connection((host, port), timeout=10.0)
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        rfile = sock.makefile("r", encoding="utf-8", newline="\n")
        # Perform explicit session auth handshake once on socket bind
        auth_wire = (json.dumps({"op": "auth", "auth_token": tok}, separators=(",", ":")) + "\n").encode("utf-8")
        sock.sendall(auth_wire)
        auth_line = rfile.readline()
        auth_rep = json.loads(auth_line) if auth_line else {}
        if not auth_rep.get("ok"):
            sock.close()
            raise RuntimeError(f"foundry session auth rejected: {auth_rep}")
        self._sock = sock
        self._rfile = rfile
        self._ep_mtime = st.st_mtime_ns
        self._auth_token = tok

    def _close_locked(self):
        try:
            if self._rfile is not None:
                self._rfile.close()
        except OSError:
            pass
        try:
            if self._sock is not None:
                self._sock.close()
        except OSError:
            pass
        self._sock = None
        self._rfile = None
        self._auth_token = None

    def call(self, mcp_tool_name: str, args: dict) -> dict:
        internal_tool = (
            mcp_tool_name[len("orraenix_") :]
            if mcp_tool_name.startswith("orraenix_")
            else mcp_tool_name
        )
        # Strip any spoofed principal/token fields from caller arguments!
        clean_args = {
            k: v
            for k, v in (args or {}).items()
            if k not in ("authenticated_principal", "principal", "auth_token")
        }
        payload = {
            "tool": internal_tool,
            "args": clean_args,
        }
        wire = (json.dumps(payload, separators=(",", ":")) + "\n").encode("utf-8")

        with self._lock:
            last_err = None
            for attempt in range(2):
                try:
                    self._connect_locked()
                    self._sock.sendall(wire)
                    line = self._rfile.readline()
                    if not line:
                        raise ConnectionResetError("foundry host closed connection")
                    return json.loads(line)
                except Exception as exc:
                    last_err = exc
                    self._close_locked()
                    if attempt == 0:
                        continue
            return {"ok": False, "error": f"foundry_host_unreachable: {last_err}"}

    def close(self):
        with self._lock:
            self._close_locked()


def load_base_adapter(mode: str, workspace_exe: Path, profile_json: Path):
    if mode == "stdio":
        spec = importlib.util.spec_from_file_location("wb_r02_stdio", str(WORKBENCH_R02_PY))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        tspec = importlib.util.spec_from_file_location("wb_tunnel_gov", str(ROOT / "serve-workbench-tunnel.py"))
        tmod = importlib.util.module_from_spec(tspec)
        tspec.loader.exec_module(tmod)
        adapter = tmod.Governed(mod.Workbench(workspace_exe, profile_json))
        return mod, adapter, None

    if mode == "tunnel-equivalent":
        # Read-only load of the exact 52-tool Liber+Hall+R02 stack (zero writes to D:\orraenix-*)
        spec = importlib.util.spec_from_file_location("wb_tunnel_mod", str(ROOT / "serve-workbench-tunnel.py"))
        tmod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(tmod)
        tmod.verify_pins()

        if str(ROLLOUT) not in sys.path:
            sys.path.insert(0, str(ROLLOUT))
        if str(SYNC) not in sys.path:
            sys.path.insert(0, str(SYNC))

        import hall_source_r08
        sys.modules["hall_source"] = hall_source_r08
        from hall_runtime import Builder, Runtime
        import workbench as rollout_wb

        # Skip spawning NER daemon in isolated RC if not needed for catalog verification
        raw_adapter = Runtime(Builder(), profile_json, None)
        code = (
            ROOT / "liber-e2fea3be4348f741e74c4451a1459c4cedbd0573c3a6c316d7b45994be8f8a3b.py"
        ).read_bytes()
        if hashlib.sha256(code).hexdigest() != "e2fea3be4348f741e74c4451a1459c4cedbd0573c3a6c316d7b45994be8f8a3b":
            raise RuntimeError("Liber pin mismatch")
        ns = {"__name__": "orraenix_liber_rc"}
        exec(compile(code, "liber.py", "exec"), ns)
        desk = tmod.Governed(ns["Liber"](raw_adapter))
        return rollout_wb, desk, raw_adapter

    raise ValueError(f"unsupported mode: {mode}")


class CombinedWorkbenchFdr11:
    """Combines base Workbench (38 stdio or 52 tunnel-equivalent) + 14 Foundry v11 tools."""

    def __init__(self, base_adapter, foundry_client: SharedFoundryV11Client):
        self.base = base_adapter
        self.foundry = foundry_client
        self.foundry_names = {name for name, _, _ in FOUNDRY_TOOLS}

        raw_tools = getattr(base_adapter, "tools", [])
        if isinstance(raw_tools, dict):
            base_tools = list(raw_tools.values())
        else:
            base_tools = list(raw_tools)

        base_names = {t["name"] for t in base_tools}
        collisions = sorted(base_names & self.foundry_names)
        if collisions:
            raise RuntimeError(f"Tool name collision with live Workbench: {collisions}")

        self.tools = list(base_tools)
        for name, desc, schema in FOUNDRY_TOOLS:
            self.tools.append(
                {
                    "name": name,
                    "description": desc,
                    "inputSchema": schema,
                }
            )

    def handle(self, req: dict):
        method = req.get("method")
        req_id = req.get("id")
        params = req.get("params") or {}
        if method == "initialize":
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "protocolVersion": "2024-11-05",
                    "capabilities": {"tools": {}},
                    "serverInfo": {
                        "name": "orraenix-workbench-fdr11-rc",
                        "version": "0.11.0",
                    },
                },
            }
        if method == "notifications/initialized":
            return None
        if method == "tools/list":
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {"tools": self.tools},
            }
        if method == "tools/call":
            tname = params.get("name", "")
            targs = params.get("arguments") or {}
            if tname in self.foundry_names:
                out = self.foundry.call(tname, targs)
                is_err = not bool(out.get("ok", False))
                return {
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "result": {
                        "content": [{"type": "text", "text": json.dumps(out)}],
                        "structuredContent": out,
                        "isError": is_err,
                    },
                }
            if hasattr(self.base, "dispatch"):
                reply = self.base.dispatch(method, params)
                out_msg = {"jsonrpc": "2.0", "id": req_id}
                out_msg.update(reply)
                return out_msg
            if hasattr(self.base, "handle"):
                return self.base.handle(req)
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "error": {"code": -32601, "message": f"Unknown tool: {tname}"},
            }
        if hasattr(self.base, "dispatch"):
            reply = self.base.dispatch(method, params)
            out_msg = {"jsonrpc": "2.0", "id": req_id}
            out_msg.update(reply)
            return out_msg
        if hasattr(self.base, "handle"):
            return self.base.handle(req)
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "error": {"code": -32601, "message": f"Method not found: {method}"},
        }


def main():
    ap = argparse.ArgumentParser(description="ORRÆNIX Workbench FDR-11 Release Candidate")
    ap.add_argument("--mode", choices=["stdio", "tunnel-equivalent"], default="tunnel-equivalent")
    ap.add_argument("--endpoint", type=Path, default=Path(r"C:\foundry-fdr11-state\foundry-endpoint.json"))
    ap.add_argument("--principal", default="website-agent")
    ap.add_argument("--workspace-exe", type=Path, default=ROOT / "orraenix-workspace.exe")
    ap.add_argument("--profile", type=Path, default=ROOT / "website-agent.json")
    ap.add_argument("--dump-catalog", action="store_true")
    args = ap.parse_args()

    _, base_adapter, raw_closer = load_base_adapter(args.mode, args.workspace_exe, args.profile)
    client = SharedFoundryV11Client(args.endpoint, args.principal)
    combined = CombinedWorkbenchFdr11(base_adapter, client)

    try:
        if args.dump_catalog:
            print(
                json.dumps(
                    {
                        "mode": args.mode,
                        "principal": args.principal,
                        "total_tools": len(combined.tools),
                        "foundry_tools": len(FOUNDRY_TOOLS),
                        "base_tools": len(combined.tools) - len(FOUNDRY_TOOLS),
                        "tool_names": [t["name"] for t in combined.tools],
                    },
                    indent=2,
                )
            )
            return

        for line in sys.stdin:
            line = line.strip()
            if not line:
                continue
            try:
                req = json.loads(line)
            except json.JSONDecodeError as exc:
                sys.stdout.write(
                    json.dumps(
                        {
                            "jsonrpc": "2.0",
                            "id": None,
                            "error": {"code": -32700, "message": str(exc)},
                        }
                    )
                    + "\n"
                )
                sys.stdout.flush()
                continue
            resp = combined.handle(req)
            if resp is not None:
                sys.stdout.write(json.dumps(resp) + "\n")
                sys.stdout.flush()
    finally:
        client.close()
        if raw_closer is not None and hasattr(raw_closer, "close"):
            raw_closer.close()


if __name__ == "__main__":
    main()
