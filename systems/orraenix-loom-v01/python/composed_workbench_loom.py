"""Composed ORRÆNIX adapter: preserves 100% of direct Workbench R02 tools alongside isolated Loom tools.
Direct tools dispatch straight to pinned workbench.py/orraenix-workspace.exe; Loom tools run in an
isolated loom_mcp_server.exe child process so a Loom crash NEVER affects direct Workbench operations."""
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

LOOM_TOOL_NAMES = {
    "orraenix_tools_search",
    "orraenix_tools_describe",
    "orraenix_program_run",
    "orraenix_program_cancel",
}


def load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, str(path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class LoomChildBridge:
    def __init__(self, server_exe, loom_cfg_dict):
        self.server_exe = str(server_exe)
        self.loom_cfg_dict = dict(loom_cfg_dict)
        self.tmp = tempfile.mkdtemp(prefix="loom_comp_")
        self.cfg_path = os.path.join(self.tmp, "loom_cfg.json")
        with open(self.cfg_path, "w", encoding="utf-8") as f:
            json.dump(self.loom_cfg_dict, f)
        self.proc = None
        self.req_id = 1
        self.lock = threading.Lock()
        self.tools_cache = {}
        self._ensure_started()

    def _ensure_started(self):
        if self.proc is not None and self.proc.poll() is None:
            return
        self.proc = subprocess.Popen(
            [self.server_exe, self.cfg_path],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        init = self._rpc_locked("initialize", {"protocolVersion": "2024-11-05"})
        assert "result" in init
        listed = self._rpc_locked("tools/list", {})
        self.tools_cache = {t["name"]: t for t in listed["result"]["tools"]}

    def _rpc_locked(self, method, params):
        rid = self.req_id
        self.req_id += 1
        self.proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params}) + "\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline()
        if not line:
            raise RuntimeError("loom child exited")
        return json.loads(line)

    def pid(self):
        return self.proc.pid if self.proc is not None and self.proc.poll() is None else None

    def dispatch(self, method, params):
        with self.lock:
            try:
                self._ensure_started()
                return self._rpc_locked(method, params)
            except Exception:
                # Auto-recover once cleanly on unexpected Loom child crash!
                self.kill()
                self._ensure_started()
                return self._rpc_locked(method, params)

    def kill(self):
        if self.proc is not None:
            try:
                self.proc.kill()
                self.proc.wait(timeout=2)
            except Exception:
                pass
            self.proc = None


class ComposedWorkbench:
    """Drop-in Workbench-compatible adapter exposing all direct R02 tools + Loom tools."""

    def __init__(self, worker_exe, host_config, workbench_py=None, loom_server_exe=None, matrix_path=None, channel="stdio", allow_foundry=False, foundry_fixture=None):
        wb_py = Path(workbench_py or r"D:\orraenix-workbench-r02\workbench.py")
        wb_mod = load_module("orraenix_r02_workbench_base", wb_py)
        base_wb = wb_mod.Workbench(Path(worker_exe), Path(host_config))
        self.base = wb_mod.Governed(base_wb)

        host_cfg = json.loads(Path(host_config).read_text(encoding="utf-8"))
        raw_db = host_cfg["database"].removeprefix("\\\\?\\")
        loom_exe = Path(loom_server_exe or os.environ.get("ORRAENIX_LOOM_SERVER_EXE", r"D:\loom-v01-target-a003\release\loom_mcp_server.exe"))
        mat_p = Path(matrix_path or os.environ.get("ORRAENIX_LOOM_MATRIX_PATH", r"C:\code land\orraenix-loom-v01\evidence\00\a001\raw-tool-descriptors.json"))
        loom_cfg = {
            "principal_id": host_cfg["principal"],
            "channel": channel,
            "domains": host_cfg["domains"],
            "writable": [],
            "oauth_scopes": ["memory:read"],
            "allow_disposable_foundry": allow_foundry,
            "database_path": raw_db,
            "foundry_fixture_path": foundry_fixture if allow_foundry else None,
            "workspace_exe": str(worker_exe),
            "matrix_descriptors_path": str(mat_p),
        }
        self.loom = LoomChildBridge(loom_exe, loom_cfg)

    @property
    def tools(self):
        return {**self.base.tools, **self.loom.tools_cache}

    def dispatch(self, method, params):
        if method == "tools/list":
            return {"result": {"tools": list(self.tools.values())}}
        if method == "tools/call" and isinstance(params, dict) and params.get("name") in LOOM_TOOL_NAMES:
            return self.loom.dispatch(method, params)
        # Direct tools NEVER touch self.loom — a crashed Loom child cannot break direct tools!
        return self.base.dispatch(method, params)

    def close(self):
        self.loom.kill()


# Standard Workbench class alias so `gateway.py`'s `module.Workbench(WORKER, HOST_CONFIG)` loads seamlessly!
class Workbench(ComposedWorkbench):
    def __init__(self, worker, config):
        channel = os.environ.get("ORRAENIX_LOOM_CHANNEL", "gemini")
        super().__init__(worker, config, channel=channel, allow_foundry=False)


def serve_stdio(adapter):
    sys.stdout.reconfigure(encoding="utf-8")
    for raw in sys.stdin:
        if not raw.strip():
            continue
        req = json.loads(raw)
        if "id" not in req:
            continue
        rid = req["id"]
        method = req.get("method", "")
        params = req.get("params", {})
        if method == "initialize":
            reply = {"result": {"protocolVersion": "2024-11-05", "serverInfo": {"name": "orraenix-composed-loom-v01", "version": "0.3.0"}, "capabilities": {"tools": {}}}}
        else:
            reply = adapter.dispatch(method, params)
        out = {"jsonrpc": "2.0", "id": rid}
        if "result" in reply:
            out["result"] = reply["result"]
        elif "error" in reply:
            out["error"] = reply["error"]
        print(json.dumps(out, ensure_ascii=False, separators=(",", ":")), flush=True)


if __name__ == "__main__":
    # Usage: composed_workbench_loom.py <worker_exe> <host_config> <loom_server_exe> <matrix_json>
    ad = ComposedWorkbench(
        sys.argv[1],
        sys.argv[2],
        loom_server_exe=sys.argv[3] if len(sys.argv) > 3 else None,
        matrix_path=sys.argv[4] if len(sys.argv) > 4 else None,
        channel="stdio",
        allow_foundry=False,
    )
    try:
        serve_stdio(ad)
    finally:
        ad.close()
