"""LOOM a003: Cancellation ownership, queue bounding, stalled native workers, generic pins, delivery ACLs & full MCP reply budget."""
import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time

ROOT = r"C:\code land\orraenix-loom-v01"
LAB = r"D:\loom-v01-lab-a003"
os.makedirs(LAB, exist_ok=True)
EV03 = os.path.join(ROOT, "evidence", "03", "a003")
EV04 = os.path.join(ROOT, "evidence", "04", "a003")
os.makedirs(EV03, exist_ok=True)
os.makedirs(EV04, exist_ok=True)

sys.path.insert(0, os.path.join(ROOT, "python"))
from loom_adapters import LoomServerClient  # noqa: E402

SERVER_EXE = r"D:\loom-v01-target-a003\release\loom_mcp_server.exe"
MATRIX_JSON = os.path.join(ROOT, "evidence", "00", "a001", "raw-tool-descriptors.json")
CORPUS_SRC = r"D:\loom-v01-lab\loom01-corpus\orraenix.sqlite"
FOUNDRY_JSON = r"D:\loom-v01-lab\loom01-corpus\foundry-disposable.json"
WORKSPACE_EXE = r"D:\orraenix-workbench-r02\orraenix-workspace.exe"

def clean_sqlite_copy(src, dst):
    for ext in ("", "-wal", "-shm"):
        p = dst + ext
        if os.path.exists(p):
            os.remove(p)
    s = sqlite3.connect(f"file:{src}?mode=ro", uri=True)
    d = sqlite3.connect(dst)
    s.backup(d)
    d.close()
    s.close()


CORPUS_A003 = os.path.join(LAB, "corpus-a003.sqlite")
clean_sqlite_copy(CORPUS_SRC, CORPUS_A003)


def make_cfg(db=CORPUS_A003, ws_exe=WORKSPACE_EXE, principal="fixture-scientist", allow_foundry=True, max_budget=None):
    cfg = {
        "principal_id": principal,
        "channel": "stdio",
        "domains": ["library", "notebook", "foxglove", "agent"],
        "writable": [],
        "oauth_scopes": ["memory:read"],
        "allow_disposable_foundry": allow_foundry,
        "database_path": db,
        "foundry_fixture_path": FOUNDRY_JSON if allow_foundry else None,
        "workspace_exe": ws_exe,
        "matrix_descriptors_path": MATRIX_JSON,
    }
    if max_budget:
        cfg["max_budget"] = max_budget
    return cfg


def send_raw(cli, obj):
    cli.proc.stdin.write(json.dumps(obj) + "\n")
    cli.proc.stdin.flush()


def recv_n(cli, n):
    out = {}
    for _ in range(n):
        line = cli.proc.stdout.readline()
        assert line, "unexpected EOF from loom_mcp_server"
        msg = json.loads(line)
        key = ("num", msg["id"]) if isinstance(msg["id"], int) else ("str", str(msg["id"]))
        out[key] = msg
    return out


# =========================================================================
# PART 1: CANCELLATION OWNERSHIP & QUEUE BOUNDING
# =========================================================================
cli = LoomServerClient(SERVER_EXE, make_cfg())

# 1A: Run A, queue B, cancel B -> A succeeds cleanly, B cancelled with 0 native calls, C healthy!
send_raw(cli, {
    "jsonrpc": "2.0", "id": 101, "method": "tools/call",
    "params": {"name": "orraenix_program_run", "arguments": {
        "cancel_id": "run-A",
        "code": "const recs = await orraenix.recordsList({domain:'library',limit:3}); const t0=Date.now(); while(Date.now()-t0<260){} return {tag:'A_OK', count:recs.length};"
    }}
})
time.sleep(0.06)
send_raw(cli, {
    "jsonrpc": "2.0", "id": 102, "method": "tools/call",
    "params": {"name": "orraenix_program_run", "arguments": {
        "cancel_id": "run-B",
        "code": "await orraenix.recordsList({domain:'library',limit:3}); return 'B_SHOULD_NOT_RUN';"
    }}
})
time.sleep(0.02)
send_raw(cli, {
    "jsonrpc": "2.0", "id": 103, "method": "tools/call",
    "params": {"name": "orraenix_program_cancel", "arguments": {"cancel_id": "run-B"}}
})
send_raw(cli, {
    "jsonrpc": "2.0", "id": 104, "method": "tools/call",
    "params": {"name": "orraenix_program_run", "arguments": {"cancel_id": "run-C", "code": "return 'C_OK';"}}
})
reps_1a = recv_n(cli, 4)
res_a = json.loads(reps_1a[("num", 101)]["result"]["content"][0]["text"])
res_b = json.loads(reps_1a[("num", 102)]["result"]["content"][0]["text"])
res_cancel_b = json.loads(reps_1a[("num", 103)]["result"]["content"][0]["text"])
res_c = json.loads(reps_1a[("num", 104)]["result"]["content"][0]["text"])
assert res_cancel_b["cancelled"] is True
assert res_a["ok"] is True and res_a["result"] == {"tag": "A_OK", "count": 3}, f"A damaged by cancel(B): {res_a}"
assert res_b["ok"] is False and res_b["error"] == "Cancelled" and res_b["budget_consumed"]["native_calls"] == 0, f"B did work: {res_b}"
assert res_c["ok"] is True and res_c["result"] == "C_OK"

# 1B: Cancel A while B waits using MCP `notifications/cancelled` AND distinguish numeric 201 vs string "201"!
send_raw(cli, {
    "jsonrpc": "2.0", "id": 201, "method": "tools/call",
    "params": {"name": "orraenix_program_run", "arguments": {"code": "while (true) {}"}}
})
time.sleep(0.08)
send_raw(cli, {
    "jsonrpc": "2.0", "id": "201", "method": "tools/call",
    "params": {"name": "orraenix_program_run", "arguments": {"code": "return 'B_STR_201_OK';"}}
})
time.sleep(0.03)
# Cancel numeric 201 ONLY via MCP notification — must NOT cancel string "201"!
send_raw(cli, {"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 201}})
reps_1b = recv_n(cli, 2)
res_201_num = json.loads(reps_1b[("num", 201)]["result"]["content"][0]["text"])
res_201_str = json.loads(reps_1b[("str", "201")]["result"]["content"][0]["text"])
assert res_201_num["ok"] is False and res_201_num["error"] == "Cancelled"
assert res_201_str["ok"] is True and res_201_str["result"] == "B_STR_201_OK"

# 1C: Duplicate active cancel_id rejection (-32602) without disturbing active run
send_raw(cli, {
    "jsonrpc": "2.0", "id": 301, "method": "tools/call",
    "params": {"name": "orraenix_program_run", "arguments": {"cancel_id": "dup-cid", "code": "const t=Date.now(); while(Date.now()-t<220){} return 'ORIG_OK';"}}
})
time.sleep(0.05)
send_raw(cli, {
    "jsonrpc": "2.0", "id": 302, "method": "tools/call",
    "params": {"name": "orraenix_program_run", "arguments": {"cancel_id": "dup-cid", "code": "return 'DUP';"}}
})
reps_1c = recv_n(cli, 2)
assert reps_1c[("num", 302)]["error"]["code"] == -32602
assert json.loads(reps_1c[("num", 301)]["result"]["content"][0]["text"])["result"] == "ORIG_OK"

# 1D: Bounded queue overload (-32003) does NOT block cancellation of active run!
send_raw(cli, {
    "jsonrpc": "2.0", "id": 400, "method": "tools/call",
    "params": {"name": "orraenix_program_run", "arguments": {"cancel_id": "head-blocker", "code": "while (true) {}"}}
})
time.sleep(0.08)
queued_ids = []
for i in range(1, 13):  # > MAX_QUEUED_RUNS (8)
    rid = 400 + i
    queued_ids.append(rid)
    send_raw(cli, {
        "jsonrpc": "2.0", "id": rid, "method": "tools/call",
        "params": {"name": "orraenix_program_run", "arguments": {"cancel_id": f"q-{i}", "code": f"return {i};"}}
    })
time.sleep(0.05)
# Cancel head-blocker while queue is saturated!
send_raw(cli, {
    "jsonrpc": "2.0", "id": 499, "method": "tools/call",
    "params": {"name": "orraenix_program_cancel", "arguments": {"cancel_id": "head-blocker"}}
})
reps_1d = recv_n(cli, 14)
overload_count = sum(1 for rid in queued_ids if "error" in reps_1d[("num", rid)] and reps_1d[("num", rid)]["error"]["code"] == -32003)
assert overload_count >= 3, f"expected >=3 overload rejections, got {overload_count}"
assert json.loads(reps_1d[("num", 499)]["result"]["content"][0]["text"])["cancelled"] is True
assert json.loads(reps_1d[("num", 400)]["result"]["content"][0]["text"])["error"] == "Cancelled"
cli.close()

# 1E: Stalled disposable native worker during startup (`initialize`) AND during mid-read (`tools/call`)
stall_init_py = os.path.join(LAB, "stall_init_worker.py")
open(stall_init_py, "w", encoding="utf-8").write("import time\ntime.sleep(60)\n")
cli_si = LoomServerClient(SERVER_EXE, make_cfg(ws_exe=stall_init_py))
t_si0 = time.perf_counter()
r_si = json.loads(cli_si.call_tool("orraenix_program_run", {"code": "return 1;", "budget": {"wall_ms": 300}})["result"]["content"][0]["text"])
si_ms = round((time.perf_counter() - t_si0) * 1000.0, 2)
assert r_si["ok"] is False and r_si["error"] == "WallTimeExceeded" and si_ms < 2000
cli_si.close()

stall_read_py = os.path.join(LAB, "stall_read_worker.py")
open(stall_read_py, "w", encoding="utf-8").write(
    "import sys, json, time\n"
    "line = sys.stdin.readline()\n"
    "req = json.loads(line)\n"
    "print(json.dumps({'jsonrpc':'2.0','id':req['id'],'result':{'protocolVersion':'2024-11-05'}}), flush=True)\n"
    "sys.stdin.readline()\n"
    "time.sleep(60)\n"
)
cli_sr = LoomServerClient(SERVER_EXE, make_cfg(ws_exe=stall_read_py))
t_sr0 = time.perf_counter()
send_raw(cli_sr, {
    "jsonrpc": "2.0", "id": 501, "method": "tools/call",
    "params": {"name": "orraenix_program_run", "arguments": {"cancel_id": "stall-read-1", "code": "await orraenix.recordsList({domain:'library'}); return 1;", "budget": {"wall_ms": 4000}}}
})
time.sleep(0.18)
send_raw(cli_sr, {
    "jsonrpc": "2.0", "id": 502, "method": "tools/call",
    "params": {"name": "orraenix_program_cancel", "arguments": {"cancel_id": "stall-read-1"}}
})
reps_sr = recv_n(cli_sr, 2)
sr_ms = round((time.perf_counter() - t_sr0) * 1000.0, 2)
assert json.loads(reps_sr[("num", 502)]["result"]["content"][0]["text"])["cancelled"] is True
assert json.loads(reps_sr[("num", 501)]["result"]["content"][0]["text"])["error"] == "Cancelled"
assert sr_ms < 2000
cli_sr.close()

# =========================================================================
# PART 2: PROTECT DELIVERY (GENERIC PINS, CROSS-PROVIDER HANDLES, DELIVERY ACL, FULL MCP BUDGET)
# =========================================================================
deliv_db = os.path.join(LAB, "delivery-a003.sqlite")
clean_sqlite_copy(CORPUS_A003, deliv_db)

# Seed TWO arbitrary Foxglove chapters (`chapter-alpha`, `chapter-beta` — ZERO `chapter-nine`!)
con = sqlite3.connect(deliv_db)
con.execute("INSERT OR IGNORE INTO commit_log VALUES ('c-alpha-1', 'alpha-1', zeroblob(32), 1797281000000)")
con.execute("INSERT OR IGNORE INTO commit_log VALUES ('c-beta-1', 'beta-1', zeroblob(32), 1797281000001)")
for cid, rev, cmt, title in [
    ("chapter-alpha", "alpha-r1", "c-alpha-1", "Chapter Alpha"),
    ("chapter-beta", "beta-r1", "c-beta-1", "Chapter Beta"),
]:
    con.execute(
        "INSERT OR IGNORE INTO resource (resource_id, current_revision_id) VALUES (?, ?)",
        (f"foxglove::{cid}", rev),
    )
    con.execute(
        """INSERT OR IGNORE INTO revision (revision_id, resource_id, payload_id, format_id, schema_id, created_commit_id, created_unix_ms)
        SELECT ?, ?, payload_id, format_id, schema_id, ?, 1797281000000 FROM revision WHERE revision_id = 'chapter-one' LIMIT 1""",
        (rev, f"foxglove::{cid}", cmt),
    )
    con.execute(
        """INSERT OR IGNORE INTO typed_record (resource_id, revision_id, domain_id, local_id, family, schema_version, record_kind, lifecycle, access_tier, owner_principal_id, branch_id, title, family_data_json, created_commit_id)
        SELECT ?, ?, 'foxglove', ?, family, schema_version, record_kind, lifecycle, 'domain_shared', owner_principal_id, branch_id, ?, family_data_json, ?
        FROM typed_record WHERE revision_id = 'chapter-one' LIMIT 1""",
        (f"foxglove::{cid}", rev, cid, title, cmt),
    )
con.commit()
con.close()

# Bump `chapter-alpha` mid-run while JS holds a handle pinned to `foxglove::chapter-alpha` AND a cross-provider Foundry handle!
def bump_alpha():
    time.sleep(0.18)
    c = sqlite3.connect(deliv_db)
    c.execute("INSERT OR IGNORE INTO commit_log VALUES ('c-alpha-2', 'alpha-2', zeroblob(32), 1797281005000)")
    c.execute(
        """INSERT OR IGNORE INTO revision (revision_id, resource_id, payload_id, format_id, schema_id, created_commit_id, created_unix_ms)
        SELECT 'alpha-r2', resource_id, payload_id, format_id, schema_id, 'c-alpha-2', 1797281005000 FROM revision WHERE revision_id = 'alpha-r1'"""
    )
    c.execute(
        """INSERT OR IGNORE INTO typed_record (resource_id, revision_id, domain_id, local_id, family, schema_version, record_kind, lifecycle, access_tier, owner_principal_id, branch_id, title, family_data_json, created_commit_id)
        SELECT resource_id, 'alpha-r2', domain_id, local_id, family, schema_version, record_kind, lifecycle, access_tier, owner_principal_id, branch_id, title || ' v2', family_data_json, 'c-alpha-2'
        FROM typed_record WHERE revision_id = 'alpha-r1'"""
    )
    c.execute("UPDATE resource SET current_revision_id = 'alpha-r2' WHERE resource_id = 'foxglove::chapter-alpha'")
    c.commit()
    c.close()

cli_del = LoomServerClient(SERVER_EXE, make_cfg(db=deliv_db, allow_foundry=True))
t_bump = threading.Thread(target=bump_alpha)
t_bump.start()
r_gen_pin = json.loads(cli_del.call_tool("orraenix_program_run", {
    "code": """
      const a = await orraenix.recordCurrent({domain:'foxglove', local_id:'chapter-alpha'});
      const b = await orraenix.recordCurrent({domain:'foxglove', local_id:'chapter-beta'});
      const fdr = await orraenix.codebaseSearch({query:'Pharos'});
      const hAlpha = await orraenix.toHandle('foxglove_alpha', [a], a.current_revision_id);
      const hBeta = await orraenix.toHandle('foxglove_beta', [b], b.current_revision_id);
      const hFdr = await orraenix.toHandle('foundry_syms', fdr.items, fdr.generation_id);
      const t0 = Date.now(); while (Date.now() - t0 < 400) {}
      let alphaErr = null;
      try { await hAlpha.take(1, 0); } catch (e) { alphaErr = e.message; }
      const betaItems = await hBeta.take(1, 0);
      const fdrItems = await hFdr.take(1, 0);
      return { alphaErr, betaOk: betaItems.length === 1, fdrOk: fdrItems.length === 1 };
    """
})["result"]["content"][0]["text"])
t_bump.join()
assert r_gen_pin["ok"] is True, f"generic pin test failed: {r_gen_pin}"
assert r_gen_pin["result"]["alphaErr"] == "GENERATION_STALE"
assert r_gen_pin["result"]["betaOk"] is True
assert r_gen_pin["result"]["fdrOk"] is True

# Revocation between final acquisition and delivery!
rev_deliv_db = os.path.join(LAB, "rev-delivery-a003.sqlite")
clean_sqlite_copy(CORPUS_A003, rev_deliv_db)
def revoke_before_delivery():
    time.sleep(0.22)
    c = sqlite3.connect(rev_deliv_db)
    c.execute("INSERT INTO commit_log VALUES ('c-rev-deliv', 'rev-deliv', zeroblob(32), 1797281090000)")
    c.execute("INSERT INTO membership_event (event_id, domain_id, principal_id, role, scopes_json, active, actor_principal_id, created_commit_id) VALUES ('ev-rev-deliv', 'library', 'orraenix-website-agent', 'editor', '[]', 0, 'fixture-owner', 'c-rev-deliv')")
    c.commit()
    c.close()

cli_rd = LoomServerClient(SERVER_EXE, make_cfg(db=rev_deliv_db, principal="orraenix-website-agent", allow_foundry=False))
t_rd = threading.Thread(target=revoke_before_delivery)
t_rd.start()
r_rd = json.loads(cli_rd.call_tool("orraenix_program_run", {
    "code": "const rec = await orraenix.recordCurrent({domain:'library', local_id:'alignment-project'}); const t0=Date.now(); while(Date.now()-t0<420){} return rec;"
})["result"]["content"][0]["text"])
t_rd.join()
assert r_rd["ok"] is False and r_rd["error"] == "RESOURCE_UNAVAILABLE_OR_DENIED" and r_rd["result"] is None
cli_rd.close()

# Complete serialized MCP reply budget (including escaped strings, pins, evidence_refs!) + oversized input/frame rejection
r_budget_full = cli_del.call_tool("orraenix_program_run", {
    "code": "await orraenix.recordsList({domain:'library', limit:5}); return {msg: 'Café \"🦊\" \\\\ '.repeat(80)};",
    "budget": {"output_bytes": 512}
})
reply_text_512 = r_budget_full["result"]["content"][0]["text"]
assert len(reply_text_512.encode("utf-8")) <= 512, f"complete MCP reply exceeded 512 bytes: {len(reply_text_512.encode('utf-8'))}"

r_budget_96 = cli_del.call_tool("orraenix_program_run", {
    "code": "return 'x'.repeat(2000);",
    "budget": {"output_bytes": 96}
})
reply_text_96 = r_budget_96["result"]["content"][0]["text"]
assert len(reply_text_96.encode("utf-8")) <= 96, f"complete MCP reply exceeded 96 bytes: {len(reply_text_96.encode('utf-8'))}"

# Oversized code (>65536 bytes) and oversized frame (>262144 bytes) rejected cleanly
r_big_code = cli_del.call_tool("orraenix_program_run", {"code": "a" * 70000})
assert r_big_code["error"]["code"] == -32602
cli_del.proc.stdin.write('{"jsonrpc":"2.0","id":777,"method":"tools/list","pad":"' + ("z" * 270000) + '"}\n')
cli_del.proc.stdin.flush()
r_big_frame = json.loads(cli_del.proc.stdout.readline())
assert r_big_frame["error"]["code"] == -32600
cli_del.close()

# Seal evidence/03/a003 & evidence/04/a003 (cancel & delivery)
rep03 = {
    "phase": "LOOM-03",
    "attempt": "a003",
    "status": "PASSED",
    "cancellation_ownership": {
        "cancel_queued_B_preserves_active_A_zero_native_work_B": True,
        "cancel_active_A_via_mcp_notification_runs_B_cleanly": True,
        "numeric_vs_string_jsonrpc_id_isolated": True,
        "duplicate_active_cancel_id_rejected": True,
        "bounded_queue_overload_rejects_without_blocking_cancel": overload_count,
        "stalled_native_init_bounded_ms": si_ms,
        "stalled_native_read_cancelled_ms": sr_ms,
    },
    "delivery_protection": {
        "arbitrary_chapters_alpha_beta_generic_pins": True,
        "cross_provider_handles_isolated": True,
        "revocation_between_acquisition_and_delivery_denied": True,
        "complete_serialized_mcp_reply_512_bytes": len(reply_text_512.encode("utf-8")),
        "complete_serialized_mcp_reply_96_bytes": len(reply_text_96.encode("utf-8")),
        "oversized_code_and_frame_rejected": True,
    },
}
b03 = json.dumps(rep03, indent=2, sort_keys=True)
open(os.path.join(EV03, "broker-and-cancel-a003.json"), "w", encoding="utf-8").write(b03)
rec03 = {
    "phase": "LOOM-03",
    "attempt": "a003",
    "status": "PASSED",
    "artifacts": {"broker-and-cancel-a003.json": {"bytes": len(b03.encode()), "sha256": hashlib.sha256(b03.encode()).hexdigest()}},
}
open(os.path.join(EV03, "receipt.json"), "w", encoding="utf-8").write(json.dumps(rec03, indent=2, sort_keys=True))
print(f"LOOM-03 (a003) cancellation ownership, stalled native workers & delivery protection PASSED! (si={si_ms}ms sr={sr_ms}ms)")
