"""Isolated Python channel adapters for LOOM-04 verification (stdio, tunnel-equiv, gemini, conditional-foundry)."""
import hashlib
import json
import os
import subprocess
import tempfile
from http.server import BaseHTTPRequestHandler, HTTPServer
import threading
import urllib.request


class LoomServerClient:
    def __init__(self, server_exe, launch_cfg):
        self.tmp = tempfile.mkdtemp(prefix="loom_srv_")
        self.cfg_path = os.path.join(self.tmp, "launch.json")
        with open(self.cfg_path, "w", encoding="utf-8") as f:
            json.dump(launch_cfg, f)
        self.proc = subprocess.Popen(
            [server_exe, self.cfg_path],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        self.req_id = 1
        init = self.request("initialize", {"protocolVersion": "2024-11-05"})
        assert "result" in init, f"init failed: {init}"

    def request(self, method, params):
        rid = self.req_id
        self.req_id += 1
        line = json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params})
        self.proc.stdin.write(line + "\n")
        self.proc.stdin.flush()
        out_line = self.proc.stdout.readline()
        if not out_line:
            err = self.proc.stderr.read()
            raise RuntimeError(f"loom_mcp_server EOF: {err}")
        return json.loads(out_line)

    def call_tool(self, name, args):
        return self.request("tools/call", {"name": name, "arguments": args})

    def list_tools(self):
        return self.request("tools/list", {})

    def close(self):
        try:
            self.proc.stdin.close()
        except Exception:
            pass
        try:
            self.proc.terminate()
            self.proc.wait(timeout=3)
        except Exception:
            self.proc.kill()


class TunnelEquivAdapter:
    """Verifies pinned server binary SHA-256 and exposes local authenticated HTTP JSON-RPC bridge."""

    def __init__(self, server_exe, expected_sha256, launch_cfg, auth_token):
        actual_sha = hashlib.sha256(open(server_exe, "rb").read()).hexdigest()
        if actual_sha != expected_sha256:
            raise PermissionError(f"Pin mismatch: expected {expected_sha256}, got {actual_sha}")
        self.client = LoomServerClient(server_exe, launch_cfg)
        self.token = auth_token
        self.lock = threading.Lock()
        parent = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, format, *args):
                return

            def do_POST(self):
                if self.headers.get("Authorization") != f"Bearer {parent.token}":
                    self.send_response(401)
                    self.end_headers()
                    return
                n = int(self.headers.get("Content-Length", "0"))
                body = json.loads(self.rfile.read(n).decode("utf-8"))
                with parent.lock:
                    resp = parent.client.request(body["method"], body.get("params", {}))
                raw = json.dumps(resp).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

        self.httpd = HTTPServer(("127.0.0.1", 0), Handler)
        self.port = self.httpd.server_address[1]
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()

    def rpc(self, method, params, token=None):
        req = urllib.request.Request(
            f"http://127.0.0.1:{self.port}/mcp",
            data=json.dumps({"method": method, "params": params}).encode("utf-8"),
            headers={
                "Content-Type": "application/json",
                "Authorization": f"Bearer {token or self.token}",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.loads(r.read().decode("utf-8"))

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.client.close()


class GeminiOAuthAdapter:
    """Enforces Gemini OAuth scopes (memory:read / notebook:write) over staged Gemini adapter."""

    def __init__(self, server_exe, launch_cfg):
        assert launch_cfg["channel"] == "gemini"
        self.scopes = set(launch_cfg.get("oauth_scopes", []))
        self.client = LoomServerClient(server_exe, launch_cfg)

    def rpc(self, method, params):
        if "memory:read" not in self.scopes:
            return {"error": {"code": -32001, "message": "OAuth scope memory:read required"}}
        if method == "tools/call" and params.get("name") in ("orraenix_document_publish", "orraenix_notebook_propose"):
            if "notebook:write" not in self.scopes:
                return {"error": {"code": -32001, "message": "OAuth scope notebook:write required"}}
        return self.client.request(method, params)

    def close(self):
        self.client.close()


class ConditionalFoundryAdapter:
    """Verifies non-soak role.token binding before launching Foundry-enabled Loom server."""

    def __init__(self, server_exe, launch_cfg, role_token_path, expected_token):
        tok = open(role_token_path, "r", encoding="utf-8").read().strip()
        if tok != expected_token:
            raise PermissionError("Foundry role.token mismatch")
        self.client = LoomServerClient(server_exe, launch_cfg)

    def rpc(self, method, params):
        return self.client.request(method, params)

    def close(self):
        self.client.close()
