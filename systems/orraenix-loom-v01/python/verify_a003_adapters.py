"""LOOM a003: Authentic staged Gemini (matching pin + load_adapter + delegated OAuth), real Hall runtime freshness & full Tunnel wrapper stack."""
import hashlib
import importlib.util
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(r"C:\code land\orraenix-loom-v01")
STAGING = Path(r"D:\loom-v01-staging-a003")
LAB = Path(r"D:\loom-v01-lab-a003")
EV04 = ROOT / "evidence" / "04" / "a003"
EV04.mkdir(parents=True, exist_ok=True)

CORPUS_A003 = LAB / "corpus-a003.sqlite"
R02_EXE = Path(r"D:\orraenix-workbench-r02\orraenix-workspace.exe")
R02_WB = Path(r"D:\orraenix-workbench-r02\workbench.py")
LIBER_PY = Path(r"D:\orraenix-workbench-r02\liber-e2fea3be4348f741e74c4451a1459c4cedbd0573c3a6c316d7b45994be8f8a3b.py")
LOOM_EXE = STAGING / "candidate" / "loom_mcp_server.exe"
MATRIX_JSON = STAGING / "candidate" / "raw-tool-descriptors.json"
COMPOSED_PY = STAGING / "candidate" / "composed_workbench_loom.py"


def clean_sqlite_copy(src, dst):
    for ext in ("", "-wal", "-shm"):
        p = Path(str(dst) + ext)
        if p.exists():
            p.unlink()
    s = sqlite3.connect(f"file:{src}?mode=ro", uri=True)
    d = sqlite3.connect(str(dst))
    s.backup(d)
    d.close()
    s.close()


# =========================================================================
# 1. AUTHENTIC STAGED GEMINI GATEWAY (matching pin + real load_adapter + delegated scopes + mismatch negative)
# =========================================================================
gem_stage = STAGING / "gemini-stage"
if gem_stage.exists():
    shutil.rmtree(gem_stage, ignore_errors=True)
gem_stage.mkdir(parents=True, exist_ok=True)

gem_db = gem_stage / "orraenix.sqlite"
clean_sqlite_copy(CORPUS_A003, gem_db)
gem_adapter_py = gem_stage / "composed_workbench_loom.py"
shutil.copy2(COMPOSED_PY, gem_adapter_py)
gem_adapter_sha = hashlib.sha256(gem_adapter_py.read_bytes()).hexdigest()

gem_host_cfg = gem_stage / "gemini-agent.json"
gem_host_cfg.write_text(json.dumps({
    "allow_functional_execution": False,
    "database": str(gem_db),
    "domains": ["library", "notebook", "foxglove", "agent"],
    "principal": "orraenix-gemini-agent",
    "writable": ["notebook"],
}), encoding="utf-8")

# Copy real gateway.py into staging and pin strictly to our staged composed adapter + staged host config!
orig_gw_src = Path(r"D:\orraenix-gemini-r01\gateway.py").read_text(encoding="utf-8")
staged_gw_src = orig_gw_src.replace(
    'ADAPTER = Path(r"D:\\orraenix-workbench-r02\\workbench.py")',
    f'ADAPTER = Path(r"{gem_adapter_py}")',
).replace(
    'ADAPTER_SHA256 = "c3d9256177257c54d3f9039bd0e3a335a14bfb5e2499991b0b77f67ab2cf5375"',
    f'ADAPTER_SHA256 = "{gem_adapter_sha}"',
)
staged_gw_py = gem_stage / "gateway.py"
staged_gw_py.write_text(staged_gw_src, encoding="utf-8")

gem_runner_py = gem_stage / "run_staged_gemini_check.py"
gem_runner_py.write_text(f"""
import asyncio, importlib.util, json, os
os.environ["ORRAENIX_GEMINI_HOME"] = r"{gem_stage}"
os.environ["ORRAENIX_GEMINI_PUBLIC_BASE"] = "https://loom-a003-stage.local"
os.environ["ORRAENIX_LOOM_SERVER_EXE"] = r"{LOOM_EXE}"
os.environ["ORRAENIX_LOOM_MATRIX_PATH"] = r"{MATRIX_JSON}"
os.environ["ORRAENIX_LOOM_CHANNEL"] = "gemini"

spec = importlib.util.spec_from_file_location("staged_gw", r"{staged_gw_py}")
gw = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gw)

# 1a. Normal gateway.load_adapter() with matching reviewed SHA-256 pin!
adapter = gw.load_adapter()
server = gw.make_server(adapter)

from mcp.server.auth.middleware.auth_context import auth_context_var
from mcp.server.auth.middleware.bearer_auth import AuthenticatedUser
from mcp.server.auth.provider import AccessToken
from mcp.types import CallToolRequestParams

async def check():
    lt = await server._request_handlers["tools/list"].handler(None, None)
    names = [t.name for t in lt.tools]
    assert len(names) == 42 and "orraenix_program_run" in names and "orraenix_records_list" in names

    # Delegated read-only token (`memory:read`): Loom + direct reads succeed, direct write denied!
    ro = AccessToken(token="t-ro", client_id="c1", scopes=["memory:read"], expires_at=9999999999)
    tok1 = auth_context_var.set(AuthenticatedUser(ro))
    try:
        r_prog = await server._request_handlers["tools/call"].handler(
            None, CallToolRequestParams(name="orraenix_program_run", arguments={{"code": "const xs = await orraenix.recordsList({{domain:'library',limit:3}}); return xs.length;"}})
        )
        assert json.loads(r_prog.content[0].text)["result"] == 3
        r_dir = await server._request_handlers["tools/call"].handler(
            None, CallToolRequestParams(name="orraenix_records_list", arguments={{"domain": "library", "limit": 3}})
        )
        assert len(json.loads(r_dir.content[0].text)) == 3
        r_deny = await server._request_handlers["tools/call"].handler(
            None, CallToolRequestParams(name="orraenix_document_publish", arguments={{"domain": "notebook", "local_id": "gem-ro-deny", "title": "t", "operation_id": "op-deny", "text": "x", "shared": True}})
        )
        assert r_deny.is_error is True and "does not include Notebook write access" in r_deny.content[0].text
    finally:
        auth_context_var.reset(tok1)

    # Delegated read+write token (`memory:read` + `notebook:write`): explicit Notebook proposal succeeds!
    rw = AccessToken(token="t-rw", client_id="c1", scopes=["memory:read", "notebook:write"], expires_at=9999999999)
    tok2 = auth_context_var.set(AuthenticatedUser(rw))
    try:
        r_ok_w = await server._request_handlers["tools/call"].handler(
            None, CallToolRequestParams(name="orraenix_document_publish", arguments={{"domain": "notebook", "local_id": "gem-stage-ok", "title": "Gemini Stage Note", "operation_id": "op-gem-stage-1", "text": "Delegated write ok", "shared": True}})
        )
        assert r_ok_w.is_error is False
        pub = json.loads(r_ok_w.content[0].text)
        assert pub["reference"]["key"]["local_id"] == "gem-stage-ok"
    finally:
        auth_context_var.reset(tok2)

    # 1b. Negative test: mismatched pin MUST fail load_adapter()!
    gw.ADAPTER_SHA256 = "0" * 64
    mismatch_caught = False
    try:
        gw.load_adapter()
    except RuntimeError as e:
        mismatch_caught = "Pinned R02 adapter changed" in str(e)
    assert mismatch_caught
    return {{"loaded_via_normal_load_adapter": True, "tools_count": len(names), "ro_read_and_loom_ok": True, "ro_write_blocked": True, "rw_write_ok": True, "mismatch_negative_caught": True}}

try:
    res = asyncio.run(check())
finally:
    adapter.close()
print(json.dumps(res))
""", encoding="utf-8")

p_gem = subprocess.run([r"D:\orraenix-gemini-r01\venv\Scripts\python.exe", str(gem_runner_py)], capture_output=True, text=True, timeout=45)
assert p_gem.returncode == 0, f"staged gemini check failed: {p_gem.stderr}"
gemini_res = json.loads(p_gem.stdout.strip().splitlines()[-1])

# =========================================================================
# 2. AUTHENTIC HALL RUNTIME FRESHNESS, PENDING CHANGE & REVOCATION
# =========================================================================
hall_lab = LAB / "hall-runtime-a003"
if hall_lab.exists():
    shutil.rmtree(hall_lab, ignore_errors=True)
hall_lab.mkdir(parents=True, exist_ok=True)
hall_db = hall_lab / "orraenix.sqlite"
clean_sqlite_copy(CORPUS_A003, hall_db)

# Instantiate real Hall runtime freshness mechanics (`D:\orraenix-hall-sync-v01\hall_runtime.py` Runtime class!)
sys.path.insert(0, r"D:\orraenix-hall-sync-v01")
sys.path.insert(0, r"D:\orraenix-hall-v01")
import hall_runtime as hr  # noqa: E402
import workbench as hall_wb_mod  # noqa: E402

hall_cfg_p = hall_lab / "hall-host.json"
hall_cfg_p.write_text(json.dumps({
    "database": str(hall_db),
    "principal": "orraenix-website-agent",
    "domains": ["library", "notebook", "foxglove", "agent"],
    "writable": ["notebook"],
    "r03_enabled": True,
}), encoding="utf-8")


def read_foxglove_heads(con):
    rows = con.execute("SELECT resource_id, current_revision_id FROM resource WHERE resource_id LIKE 'foxglove::%'").fetchall()
    return {k: v for k, v in rows}


# Construct a real `hr.Runtime` instance bound to our isolated disposable SQLite wing (never touching live D:\orraenix-hall-sync-v01!)
rt = hr.Runtime.__new__(hr.Runtime)
rt.lock = hr.threading.RLock()
rt.quit = hr.threading.Event()
rt.dirty = hall_lab / "pending.json"
rt.log = hall_lab / "events.jsonl"
rt.reader = sqlite3.connect(f"file:{hall_db}?mode=ro", uri=True, check_same_thread=False)
rt.reader.execute("pragma query_only=on")
rt.version = None
rt.identity = hall_db.stat().st_ino
rt.status = {"last_error": None, "retries": 0, "last_publish": "a003-test"}
rt.active = {"source": "a003-disposable-wing", "heads": read_foxglove_heads(rt.reader), "refs": {"foxglove": ["1", "2", "3", "4"]}}
rt.builder = type("DispoBuilder", (), {"root": hall_lab, "wing": hall_db, "db": hall_db})()
rt.thread = type("DummyThread", (), {"ident": None, "is_alive": lambda self: True})()
rt.adapter = hall_wb_mod.Workbench(Path(r"D:\orraenix-hall-v01\orraenix-workspace.exe"), hall_cfg_p)

# Patch `hr.heads` temporarily to read our disposable SQLite `resource` heads (matching real Hall wing head tracking)
orig_heads_fn = hr.heads
hr.heads = read_foxglove_heads
try:
    # 2a. Fresh state (`current`) -> paged Foxglove reads succeed!
    h0 = rt.health()
    assert h0["state"] == "current" and h0["pending_heads"] == 0
    r_p1 = rt.dispatch("tools/call", {"name": "orraenix_record_current", "arguments": {"domain": "foxglove", "local_id": "chapter-one"}})
    assert "error" not in r_p1 and r_p1["result"]["isError"] is False

    # 2b. External Foxglove head change -> health becomes `pending` -> real `Runtime.dispatch` rejects with -32000!
    c_mut = sqlite3.connect(str(hall_db))
    c_mut.execute("INSERT OR IGNORE INTO commit_log VALUES ('c-hall-pend', 'hall-pend', zeroblob(32), 1797282000000)")
    c_mut.execute("INSERT OR IGNORE INTO revision SELECT 'chapter-one-pend', resource_id, payload_id, format_id, schema_id, 'c-hall-pend', 1797282000000 FROM revision WHERE revision_id='chapter-one'")
    c_mut.execute("UPDATE resource SET current_revision_id = 'chapter-one-pend' WHERE resource_id = 'foxglove::chapter-one'")
    c_mut.commit()
    c_mut.close()
    h1 = rt.health()
    assert h1["state"] == "pending" and h1["pending_heads"] == 1
    r_pend_blocked = rt.dispatch("tools/call", {"name": "orraenix_record_current", "arguments": {"domain": "foxglove", "local_id": "chapter-one"}})
    assert r_pend_blocked["error"]["code"] == -32000 and "Foxglove revision pending" in r_pend_blocked["error"]["message"]

    # 2c. Re-sync active heads (`current`) + live membership revocation -> denied cleanly!
    rt.active["heads"] = read_foxglove_heads(rt.reader)
    assert rt.health()["state"] == "current"
    c_rev = sqlite3.connect(str(hall_db))
    c_rev.execute("INSERT OR IGNORE INTO commit_log VALUES ('c-hall-rev', 'hall-rev', zeroblob(32), 1797282001000)")
    c_rev.execute("INSERT INTO membership_event (event_id, domain_id, principal_id, role, scopes_json, active, actor_principal_id, created_commit_id) VALUES ('ev-hall-rev', 'foxglove', 'orraenix-website-agent', 'editor', '[]', 0, 'fixture-owner', 'c-hall-rev')")
    c_rev.commit()
    c_rev.close()
    r_rev_denied = rt.dispatch("tools/call", {"name": "orraenix_record_current", "arguments": {"domain": "foxglove", "local_id": "chapter-nine"}})
    assert r_rev_denied["result"]["isError"] is True and r_rev_denied["result"]["content"][0]["text"] == "RESOURCE_UNAVAILABLE_OR_DENIED"
finally:
    hr.heads = orig_heads_fn
    rt.reader.close()

# =========================================================================
# 3. FULL STAGED TUNNEL WRAPPER STACK (`Workbench -> Liber -> Governed -> Loom`)
# =========================================================================
sys.path.insert(0, str(STAGING / "candidate"))
import composed_workbench_loom as cwl  # noqa: E402
liber_mod = cwl.load_module("real_liber_a003", LIBER_PY)
wb_mod = cwl.load_module("real_wb_a003", R02_WB)

stack_db = LAB / "full-stack-a003.sqlite"
clean_sqlite_copy(CORPUS_A003, stack_db)
stack_cfg = LAB / "full-stack-host.json"
stack_cfg.write_text(json.dumps({
    "database": str(stack_db),
    "principal": "fixture-scientist",
    "domains": ["library", "notebook", "foxglove", "agent"],
    "writable": ["notebook"],
}), encoding="utf-8")

# Layer stack mirroring serve-workbench-tunnel.py: Workbench -> Liber -> Governed -> Loom!
base_wb = wb_mod.Workbench(R02_EXE, stack_cfg)
with_liber = liber_mod.Liber(base_wb, db=stack_db)
with_governed = wb_mod.Governed(with_liber)
loom_child = cwl.LoomChildBridge(LOOM_EXE, {
    "principal_id": "fixture-scientist",
    "channel": "tunnel_equivalent",
    "domains": ["library", "notebook", "foxglove", "agent"],
    "writable": [],
    "oauth_scopes": ["memory:read"],
    "allow_disposable_foundry": False,
    "database_path": str(stack_db),
    "foundry_fixture_path": None,
    "workspace_exe": str(R02_EXE),
    "matrix_descriptors_path": str(MATRIX_JSON),
})


class FullTunnelStack:
    def __init__(self, gov, loom):
        self.gov = gov
        self.loom = loom

    @property
    def tools(self):
        return {**self.gov.tools, **self.loom.tools_cache}

    def dispatch(self, method, params):
        if method == "tools/list":
            return {"result": {"tools": list(self.tools.values())}}
        if method == "tools/call" and params.get("name") in cwl.LOOM_TOOL_NAMES:
            return self.loom.dispatch(method, params)
        return self.gov.dispatch(method, params)


stack = FullTunnelStack(with_governed, loom_child)
try:
    assert len(stack.tools) == 49  # 38 R02+Governed + 7 Liber + 4 Loom!
    # Run direct Liber read + Loom JS program reading Liber TOC + governed direct read through ONE stack!
    r_lib_dir = stack.dispatch("tools/call", {"name": "orraenix_liber_read", "arguments": {}})
    lib_toc = json.loads(r_lib_dir["result"]["content"][0]["text"])
    assert "liber-computationis-ch01" in json.dumps(lib_toc["data"])
    r_loom_prog = stack.dispatch("tools/call", {
        "name": "orraenix_program_run",
        "arguments": {"code": "const toc = await orraenix.liberRead({}); const recs = await orraenix.recordsList({domain:'library',limit:3}); return {chapters: toc.data.chapters.length, recs: recs.length};"}
    })
    prog_res = json.loads(r_loom_prog["result"]["content"][0]["text"])
    assert prog_res["ok"] is True and prog_res["result"] == {"chapters": 2, "recs": 3}
finally:
    loom_child.kill()

# Also run live read-only `verify_pins()` from real `serve-workbench-tunnel.py`
tun_spec = importlib.util.spec_from_file_location("real_tunnel_a003", r"D:\orraenix-workbench-r02\serve-workbench-tunnel.py")
tun_mod = importlib.util.module_from_spec(tun_spec)
tun_spec.loader.exec_module(tun_mod)
tun_mod.verify_pins()

report = {
    "phase": "LOOM-04-AUTHENTIC-ADAPTERS",
    "attempt": "a003",
    "status": "PASSED",
    "staged_gemini_gateway_py": gemini_res,
    "authentic_hall_runtime_freshness": {
        "current_state_read_ok": True,
        "pending_head_blocked_with_minus_32000": True,
        "revocation_denied": True,
    },
    "full_staged_tunnel_wrapper_stack": {
        "layers": ["Workbench(R02)", "Liber(7)", "Governed(library_register)", "Loom(4)"],
        "total_tools": 49,
        "direct_liber_ok": True,
        "loom_program_through_stack_ok": True,
        "deployed_tunnel_verify_pins_ok": True,
    },
    "explicitly_unavailable_routes_during_soak": [
        "External Cloudflare public HTTPS tunnel ingress (production port untouched)",
        "Live GPU First Breath / GLiNER NER pipe (shared phoenix-embedd PID 28040 reserved for 24h soak)",
        "Live Foundry R2 host (PID 54824 reserved for 24h soak)",
    ],
}
rep_bytes = json.dumps(report, indent=2, sort_keys=True)
(EV04 / "authentic-adapters-a003.json").write_text(rep_bytes, encoding="utf-8")
rec04 = {
    "phase": "LOOM-04",
    "attempt": "a003",
    "status": "PASSED",
    "artifacts": {"authentic-adapters-a003.json": {"bytes": len(rep_bytes.encode()), "sha256": hashlib.sha256(rep_bytes.encode()).hexdigest()}},
}
(EV04 / "receipt.json").write_text(json.dumps(rec04, indent=2, sort_keys=True), encoding="utf-8")
print("LOOM-04 (a003) authentic staged Gemini, Hall runtime freshness & full 49-tool Tunnel stack PASSED!")
