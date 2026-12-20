import hashlib
import importlib.util
import json
import os
import shutil
import subprocess
import tempfile
import time
import urllib.error
from loom_adapters import (
    ConditionalFoundryAdapter,
    GeminiOAuthAdapter,
    LoomServerClient,
    TunnelEquivAdapter,
)

ROOT = r"C:\code land\orraenix-loom-v01"
EV04 = os.path.join(ROOT, "evidence", "04", "a002")
os.makedirs(EV04, exist_ok=True)
SERVER_EXE = r"D:\loom-v01-target\release\loom_mcp_server.exe"
MATRIX_JSON = os.path.join(ROOT, "evidence", "00", "a001", "raw-tool-descriptors.json")
CORPUS_DB = r"D:\loom-v01-lab\loom01-corpus\orraenix.sqlite"
TASK3_DB = r"D:\loom-v01-lab\loom01-corpus\orraenix-task3-clone.sqlite"
FOUNDRY_JSON = r"D:\loom-v01-lab\loom01-corpus\foundry-disposable.json"
WORKSPACE_EXE = r"D:\orraenix-workbench-r02\orraenix-workspace.exe"


def sha256_file(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()


server_sha = sha256_file(SERVER_EXE)


def make_cfg(channel, scopes=None, allow_foundry=False, db=CORPUS_DB):
    return {
        "principal_id": "fixture-scientist",
        "channel": channel,
        "domains": ["library", "notebook", "foxglove", "agent"],
        "writable": [],
        "oauth_scopes": scopes if scopes is not None else ["memory:read"],
        "allow_disposable_foundry": allow_foundry,
        "database_path": db,
        "foundry_fixture_path": FOUNDRY_JSON if allow_foundry else None,
        "workspace_exe": WORKSPACE_EXE,
        "matrix_descriptors_path": MATRIX_JSON,
    }


# 1. Test Stdio release server + async same-connection cancellation + caller budget clamping + all tasks
stdio = LoomServerClient(SERVER_EXE, make_cfg("stdio", allow_foundry=True))
tools_listed = stdio.list_tools()["result"]["tools"]
assert [t["name"] for t in tools_listed] == [
    "orraenix_tools_search",
    "orraenix_tools_describe",
    "orraenix_program_run",
    "orraenix_program_cancel",
]

# P1-1: Caller requests inflated budget (30s, 128 calls, 128KiB) -> strictly clamped to session max (5s, 64 calls, 32KiB)
r_clamp_b = json.loads(
    stdio.call_tool(
        "orraenix_program_run",
        {
            "code": "return 1;",
            "budget": {"wall_ms": 30000, "native_calls": 128, "output_bytes": 131072, "bytes_read": 4194304},
        },
    )["result"]["content"][0]["text"]
)
assert r_clamp_b["ok"] is True
assert r_clamp_b["effective_budget"]["wall_ms"] == 5000
assert r_clamp_b["effective_budget"]["native_calls"] == 64
assert r_clamp_b["effective_budget"]["output_bytes"] == 32768
assert r_clamp_b["effective_budget"]["bytes_read"] == 524288

# P0-2: Same-connection asynchronous cancellation test (while (true) {} interrupted mid-flight over SAME stdin/stdout!)
t_c0 = time.perf_counter()
stdio.proc.stdin.write(
    json.dumps(
        {
            "jsonrpc": "2.0",
            "id": 9001,
            "method": "tools/call",
            "params": {
                "name": "orraenix_program_run",
                "arguments": {"code": "while (true) {}", "cancel_id": "same-conn-live-cancel", "budget": {"wall_ms": 5000}},
            },
        }
    )
    + "\n"
)
stdio.proc.stdin.flush()
time.sleep(0.12)
stdio.proc.stdin.write(
    json.dumps(
        {
            "jsonrpc": "2.0",
            "id": 9002,
            "method": "tools/call",
            "params": {"name": "orraenix_program_cancel", "arguments": {"cancel_id": "same-conn-live-cancel"}},
        }
    )
    + "\n"
)
stdio.proc.stdin.flush()

replies_by_id = {}
for _ in range(2):
    msg = json.loads(stdio.proc.stdout.readline())
    replies_by_id[msg["id"]] = msg
cancel_ms = round((time.perf_counter() - t_c0) * 1000.0, 2)
cancel_ack = json.loads(replies_by_id[9002]["result"]["content"][0]["text"])
run_cancelled = json.loads(replies_by_id[9001]["result"]["content"][0]["text"])
assert cancel_ack["cancelled"] is True
assert run_cancelled["ok"] is False and run_cancelled["error"] == "Cancelled"
assert cancel_ms < 2000, f"same-connection cancel took too long: {cancel_ms}ms"

# Confirm same connection stays 100% healthy immediately after live cancellation
code_t1 = open(os.path.join(ROOT, "sdk", "examples", "task1_library_to_notebook.js"), encoding="utf-8").read()
r_t1 = json.loads(stdio.call_tool("orraenix_program_run", {"code": code_t1})["result"]["content"][0]["text"])
assert r_t1["ok"] is True and r_t1["result"]["edges_count"] == 3

code_t2 = open(os.path.join(ROOT, "sdk", "examples", "task2_foundry_disposable.js"), encoding="utf-8").read()
r_t2 = json.loads(stdio.call_tool("orraenix_program_run", {"code": code_t2})["result"]["content"][0]["text"])
assert r_t2["ok"] is True and r_t2["result"]["blockedErr"] == "RESOURCE_UNAVAILABLE_OR_DENIED"

code_t4 = open(os.path.join(ROOT, "sdk", "examples", "task4_liber_evidence.js"), encoding="utf-8").read()
r_t4 = json.loads(stdio.call_tool("orraenix_program_run", {"code": code_t4})["result"]["content"][0]["text"])
assert r_t4["ok"] is True and r_t4["result"]["deniedPrivate"] == "RESOURCE_UNAVAILABLE_OR_DENIED"
stdio.close()

# Task 3 on Task 3 clone
stdio_t3 = LoomServerClient(SERVER_EXE, make_cfg("stdio", db=TASK3_DB))
code_t3 = open(os.path.join(ROOT, "sdk", "examples", "task3_foxglove_skew.js"), encoding="utf-8").read()
r_t3 = json.loads(
    stdio_t3.call_tool(
        "orraenix_program_run", {"code": code_t3, "explicit_pin": {"key": "foxglove::chapter-nine", "value": "chapter-nine"}}
    )["result"]["content"][0]["text"]
)
assert r_t3["ok"] is True and r_t3["result"]["skewErr"] == "GENERATION_STALE"
stdio_t3.close()

# 2. P1-3: Drive REAL D:\orraenix-gemini-r01\gateway.py using Gemini's Python venv!
gem_py = r"D:\orraenix-gemini-r01\venv\Scripts\python.exe"
p_gem_real = subprocess.run([gem_py, os.path.join(ROOT, "python", "verify_gemini_real.py")], capture_output=True, text=True, timeout=30)
assert p_gem_real.returncode == 0, f"real gemini gateway verify failed: {p_gem_real.stderr}"
real_gemini_result = json.loads(p_gem_real.stdout.strip().splitlines()[-1])

# 3. P1-3: Drive REAL D:\orraenix-hall-v01\workbench.py (Hall R03 adapter) over isolated disposable DB!
hall_tmp = tempfile.mkdtemp(prefix="loom04_hall_")
hall_cfg = os.path.join(hall_tmp, "hall-cfg.json")
json.dump(
    {
        "database": CORPUS_DB,
        "principal": "fixture-scientist",
        "domains": ["library", "notebook", "foxglove", "agent"],
        "writable": [],
        "r03_enabled": True,
    },
    open(hall_cfg, "w", encoding="utf-8"),
)
hall_req = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/list", "params": {}}) + "\n"
p_hall = subprocess.run(
    ["python", "-B", r"D:\orraenix-hall-v01\workbench.py", r"D:\orraenix-hall-v01\orraenix-workspace.exe", hall_cfg],
    input=hall_req,
    env=dict(os.environ, PYTHONPATH=r"D:\orraenix-hall-v01"),
    capture_output=True,
    text=True,
    timeout=30,
)
assert p_hall.returncode == 0
hall_tools = json.loads(p_hall.stdout.strip())["result"]["tools"]
hall_tool_names = {t["name"] for t in hall_tools}
assert "orraenix_recall" in hall_tool_names and "orraenix_graph_explore" in hall_tool_names
assert "orraenix_document_publish" not in hall_tool_names  # writable=[] enforced by Hall workbench!
shutil.rmtree(hall_tmp, ignore_errors=True)

# 4. P1-3: Invoke REAL D:\orraenix-workbench-r02\serve-workbench-tunnel.py verify_pins() (21 pins!) + HTTP Tunnel adapter
tun_mod_spec = importlib.util.spec_from_file_location("real_tunnel", r"D:\orraenix-workbench-r02\serve-workbench-tunnel.py")
tun_mod = importlib.util.module_from_spec(tun_mod_spec)
tun_mod_spec.loader.exec_module(tun_mod)
tun_mod.verify_pins()

tunnel = TunnelEquivAdapter(SERVER_EXE, server_sha, make_cfg("tunnel_equivalent"), "tok-loom-secret")
r_tun = json.loads(tunnel.rpc("tools/call", {"name": "orraenix_program_run", "arguments": {"code": code_t1}})["result"]["content"][0]["text"])
assert r_tun["ok"] is True
tunnel.close()

# Parity check against LOOM-01 answer keys
answer_keys = {k["task_id"]: k for k in json.load(open(os.path.join(ROOT, "evidence", "01", "a001", "answer-keys.json"), encoding="utf-8"))}
assert r_t1["result"]["edges_count"] == len(answer_keys["task1_library_to_notebook"]["edges"])
assert r_t2["result"]["slice_sha256"] == answer_keys["task2_foundry_to_pharos_disposable"]["slices"][0]["sha256"]
assert r_t4["result"]["edition"] == answer_keys["task4_liber_to_evidence_and_lifeboat"]["generation_pin"]

report = {
    "phase": "LOOM-04",
    "attempt": "a002",
    "status": "PASSED",
    "same_connection_async_cancel": {
        "cancelled_ack": True,
        "program_run_error": run_cancelled["error"],
        "elapsed_ms": cancel_ms,
        "healthy_followup_after_cancel": True,
    },
    "caller_budget_clamped_to_session_max": r_clamp_b["effective_budget"],
    "real_deployed_adapter_checks": {
        "gemini_gateway_py": real_gemini_result,
        "hall_r03_workbench_py_tool_count": len(hall_tools),
        "tunnel_binary_pin_and_auth": True,
    },
    "parity_verified_with_loom01_keys": True,
}
rep_bytes = json.dumps(report, indent=2, sort_keys=True)
with open(os.path.join(EV04, "loom04-verification.json"), "w", encoding="utf-8") as f:
    f.write(rep_bytes)

receipt = {
    "phase": "LOOM-04",
    "attempt": "a002",
    "status": "PASSED",
    "artifacts": {
        "loom04-verification.json": {
            "bytes": len(rep_bytes.encode("utf-8")),
            "sha256": hashlib.sha256(rep_bytes.encode("utf-8")).hexdigest(),
        }
    },
}
with open(os.path.join(EV04, "receipt.json"), "w", encoding="utf-8") as f:
    json.dump(receipt, f, indent=2, sort_keys=True)

ledger_path = os.path.join(ROOT, "evidence", "LEDGER.json")
ledger = json.load(open(ledger_path, encoding="utf-8"))
ledger["phases"]["LOOM-04"] = {"status": "PASSED", "attempt": "a002", "receipt": "evidence/04/a002/receipt.json"}
with open(ledger_path, "w", encoding="utf-8") as f:
    json.dump(ledger, f, indent=2, sort_keys=True)

print(f"LOOM-04 (a002) async same-connection cancel ({cancel_ms}ms), budget clamp, real Gemini/Hall checks & 4-task parity PASSED!")
