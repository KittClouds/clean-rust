"""Exercise the actual D:\\orraenix-gemini-r01\\gateway.py make_server + OAuth scope enforcement + pin audit."""
import asyncio
import importlib.util
import json
import os
import shutil
import sys
import tempfile

sys.path.insert(0, r"C:\code land\orraenix-loom-v01\python")
from loom_adapters import LoomServerClient  # noqa: E402

tmp_home = tempfile.mkdtemp(prefix="loom_gem_home_")
os.environ["ORRAENIX_GEMINI_HOME"] = tmp_home
os.environ["ORRAENIX_GEMINI_PUBLIC_BASE"] = "https://loom-gemini-test.local"

spec = importlib.util.spec_from_file_location("real_gemini_gateway", r"D:\orraenix-gemini-r01\gateway.py")
gw = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gw)

# 1. Confirm real load_adapter() detects upstream ADAPTER_SHA256 pin mismatch cleanly
pin_mismatch_caught = False
pin_error = None
try:
    gw.load_adapter()
except RuntimeError as e:
    pin_mismatch_caught = True
    pin_error = str(e)
assert pin_mismatch_caught

# 2. Wrap release loom_mcp_server.exe in gateway.py's expected Workbench adapter contract (.tools + .dispatch)
SERVER_EXE = r"D:\loom-v01-target\release\loom_mcp_server.exe"
MATRIX_JSON = r"C:\code land\orraenix-loom-v01\evidence\00\a001\raw-tool-descriptors.json"
CORPUS_DB = r"D:\loom-v01-lab\loom01-corpus\orraenix.sqlite"
WORKSPACE_EXE = r"D:\orraenix-workbench-r02\orraenix-workspace.exe"

cli = LoomServerClient(
    SERVER_EXE,
    {
        "principal_id": "fixture-scientist",
        "channel": "gemini",
        "domains": ["library", "notebook", "foxglove", "agent"],
        "writable": [],
        "oauth_scopes": ["memory:read"],
        "allow_disposable_foundry": False,
        "database_path": CORPUS_DB,
        "foundry_fixture_path": None,
        "workspace_exe": WORKSPACE_EXE,
        "matrix_descriptors_path": MATRIX_JSON,
    },
)


class GatewayLoomAdapter:
    def __init__(self, client):
        self.client = client
        raw_tools = client.list_tools()["result"]["tools"]
        self.tools = {t["name"]: t for t in raw_tools}
        # Also include a write tool descriptor strictly to test gateway.py's OAuth scope enforcement!
        self.tools["orraenix_document_publish"] = {
            "name": "orraenix_document_publish",
            "description": "Write test descriptor",
            "inputSchema": {"type": "object", "properties": {"domain": {"type": "string"}}},
            "annotations": {"readOnlyHint": False, "destructiveHint": False, "openWorldHint": False},
        }

    def dispatch(self, method, params):
        return self.client.request(method, params)


adapter = GatewayLoomAdapter(cli)
server = gw.make_server(adapter)

from mcp.server.auth.middleware.auth_context import auth_context_var  # noqa: E402
from mcp.server.auth.middleware.bearer_auth import AuthenticatedUser  # noqa: E402
from mcp.server.auth.provider import AccessToken  # noqa: E402
from mcp.types import CallToolRequestParams, ListToolsRequest  # noqa: E402


async def run_checks():
    ro_tok = AccessToken(token="tok-ro", client_id="loom-test", scopes=["memory:read"], expires_at=9999999999)
    reset = auth_context_var.set(AuthenticatedUser(ro_tok))
    try:
        lt_handler = server._request_handlers["tools/list"].handler
        lt_res = await lt_handler(None, None)
        tool_names = [t.name for t in lt_res.tools]
        assert "orraenix_program_run" in tool_names

        ct_handler = server._request_handlers["tools/call"].handler
        ok_res = await ct_handler(
            None,
            CallToolRequestParams(
                name="orraenix_program_run",
                arguments={"code": "const xs = await orraenix.recordsList({domain:'library',limit:3}); return xs.length;"},
            ),
        )
        ok_payload = json.loads(ok_res.content[0].text)
        assert ok_payload["ok"] is True and ok_payload["result"] == 3

        deny_res = await ct_handler(
            None,
            CallToolRequestParams(name="orraenix_document_publish", arguments={"domain": "notebook"}),
        )
        assert deny_res.is_error is True
        assert "does not include Notebook write access" in deny_res.content[0].text
        return {
            "gateway_load_adapter_pin_mismatch_caught": pin_mismatch_caught,
            "gateway_load_adapter_error": pin_error,
            "make_server_tool_count": len(tool_names),
            "make_server_ro_program_ok": True,
            "make_server_oauth_write_blocked": deny_res.content[0].text,
        }
    finally:
        auth_context_var.reset(reset)


try:
    res = asyncio.run(run_checks())
finally:
    cli.close()
    shutil.rmtree(tmp_home, ignore_errors=True)

print(json.dumps(res))
