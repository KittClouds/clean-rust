"""LOOM-07 (a002): Genuine Library outbox recovery test + single switchable active router/junction rollback rehearsal."""
import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile

ROOT = r"C:\code land\orraenix-loom-v01"
STAGING = r"D:\loom-v01-staging"
PRIOR_DIR = os.path.join(STAGING, "prior")
CAND_DIR = os.path.join(STAGING, "candidate")
ACTIVE_LINK = os.path.join(STAGING, "active")
EV07 = os.path.join(ROOT, "evidence", "07", "a002")
os.makedirs(EV07, exist_ok=True)
sys.path.insert(0, os.path.join(ROOT, "python"))
from loom_adapters import LoomServerClient  # noqa: E402

REL_SERVER = r"D:\loom-v01-target\release\loom_mcp_server.exe"
CORPUS_DB = r"D:\loom-v01-lab\loom01-corpus\orraenix.sqlite"
FOUNDRY_JSON = r"D:\loom-v01-lab\loom01-corpus\foundry-disposable.json"
R02_WORKSPACE_EXE = r"D:\orraenix-workbench-r02\orraenix-workspace.exe"
R02_WORKBENCH_PY = r"D:\orraenix-workbench-r02\workbench.py"
LIB_FIXTURE_DB = r"D:\orraenix-library-r01\fixture-a001\orraenix.sqlite"
LIB_FIXTURE_EXE = r"D:\orraenix-r01-workspace-target\release\orraenix-workspace.exe"
MATRIX_JSON = os.path.join(ROOT, "evidence", "00", "a001", "raw-tool-descriptors.json")


def sha256_file(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()


def sqlite_clean_copy(src, dst):
    """Consistent read-only SQLite snapshot copy (respects WAL cleanly without modifying source)."""
    src_con = sqlite3.connect(f"file:{src}?mode=ro", uri=True)
    dst_con = sqlite3.connect(dst)
    src_con.backup(dst_con)
    dst_con.close()
    src_con.close()


# ---------------- 1. P0-1 Honest Library Outbox Recovery Verification ----------------
# Part 1A: Confirm bare unenrolled disposable DB cleanly DENIES library_register (and NEVER marks verified!)
unenrolled_tmp = tempfile.mkdtemp(prefix="loom07_unenrolled_")
unenrolled_db = os.path.join(unenrolled_tmp, "unenrolled.sqlite")
shutil.copy2(CORPUS_DB, unenrolled_db)
cfg_u = os.path.join(unenrolled_tmp, "u.json")
json.dump({"database": unenrolled_db, "principal": "fixture-scientist", "domains": ["library", "notebook", "foxglove", "agent"], "writable": ["notebook"]}, open(cfg_u, "w"))
manifest = json.load(open(os.path.join(ROOT, "evidence", "01", "a001", "corpus-manifest.json"), encoding="utf-8"))
ch01_rev = manifest["liber_chapters"]["ch01"]
reg_u_req = json.dumps({
    "jsonrpc": "2.0",
    "id": 1,
    "method": "tools/call",
    "params": {
        "name": "orraenix_library_register",
        "arguments": {"operation_id": "loom07-u-001", "campaign": "orraenix-loom-v01", "attempt": "a002", "status": "completed", "sources": [{"local_id": "liber-computationis-ch01", "revision_id": ch01_rev}]}
    }
}) + "\n"
p_u = subprocess.run(["python", "-I", "-B", R02_WORKBENCH_PY, R02_WORKSPACE_EXE, cfg_u], input=reg_u_req, capture_output=True, text=True, timeout=30)
u_res = json.loads(p_u.stdout.strip())["result"]
assert u_res["isError"] is True and u_res["content"][0]["text"] == "RESOURCE_UNAVAILABLE_OR_DENIED"
shutil.rmtree(unenrolled_tmp, ignore_errors=True)

# Part 1B: Genuine Library outbox + lost-ack replay recovery on isolated backup of registrar-enrolled fixture DB!
lib_tmp = tempfile.mkdtemp(prefix="loom07_lib_rec_")
lib_db = os.path.join(lib_tmp, "lib_fixture.sqlite")
sqlite_clean_copy(LIB_FIXTURE_DB, lib_db)
cfg_l = os.path.join(lib_tmp, "scientist-host.json")
json.dump({
    "allow_functional_execution": False,
    "database": lib_db,
    "domains": ["library", "notebook", "foxglove", "agent"],
    "numerical_pipe": None,
    "principal": "fixture-scientist",
    "writable": ["notebook", "agent"],
}, open(cfg_l, "w"))

# Import real Governed wrapper from R02 workbench or library governed.py to exercise identical lost-ack retry path!
sys.path.insert(0, r"C:\code land\clean-rust\program-infrastructure\orraenix-library-v01")
from governed import Governed, REGISTRATION_NAME  # noqa: E402


class NativeLostAckHarness:
    def __init__(self, drop_first=True):
        self.drop_first = drop_first
        self.replies = []

    def dispatch(self, method, params):
        msgs = [
            json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}}),
            json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": params["name"].removeprefix("orraenix_"), "arguments": params["arguments"]}}),
        ]
        ran = subprocess.run([LIB_FIXTURE_EXE, "serve", cfg_l], input="\n".join(msgs) + "\n", capture_output=True, text=True, timeout=30, check=True)
        reply = json.loads(ran.stdout.splitlines()[1])
        decoded = json.loads(reply["result"]["content"][0]["text"])
        self.replies.append(decoded)
        if self.drop_first and len(self.replies) == 1:
            return {"error": {"code": -32000, "message": "Native workspace unavailable. Reuse the same operation ID on retry."}}
        return reply


# 1) Notebook note lost-ack -> replay recovery (`replayed: true`, same commit_id)
nb_op = "loom07-genuine-nb-op-a002"
h_nb = NativeLostAckHarness(drop_first=True)
nb_args = {"domain": "notebook", "title": "Loom Outbox Check", "local_id": nb_op, "operation_id": nb_op, "text": "genuine outbox check", "shared": True}
r_nb = Governed(h_nb).dispatch("tools/call", {"name": "orraenix_document_publish", "arguments": nb_args})
nb_res = json.loads(r_nb["result"]["content"][0]["text"])
assert len(h_nb.replies) == 2
assert h_nb.replies[0]["receipt"]["replayed"] is False and h_nb.replies[1]["receipt"]["replayed"] is True
assert h_nb.replies[0]["receipt"]["commit_id"] == h_nb.replies[1]["receipt"]["commit_id"]

# 2) Library registration lost-ack -> replay recovery (`verified: true`, `replayed: true`, `len(records) == 2`!)
reg_op = "loom07-genuine-reg-op-a002"
h_reg = NativeLostAckHarness(drop_first=True)
lib_args = {
    "operation_id": reg_op,
    "campaign": "orraenix-loom-v01-fixture-check",
    "attempt": "a002",
    "status": "completed",
    "sources": [{"local_id": nb_op, "revision_id": nb_res["reference"]["revision_id"]}],
}
r_lib = Governed(h_reg).dispatch("tools/call", {"name": REGISTRATION_NAME, "arguments": lib_args})
lib_rec = json.loads(r_lib["result"]["content"][0]["text"])
assert lib_rec["verified"] is True, f"expected verified:true, got {lib_rec}"
assert len(lib_rec["records"]) == 2
assert h_reg.replies[0]["replayed"] is False and h_reg.replies[1]["replayed"] is True
assert h_reg.replies[0]["commit_id"] == h_reg.replies[1]["commit_id"]
shutil.rmtree(lib_tmp, ignore_errors=True)

outbox_doc = {
    "unenrolled_disposable_db_denied": True,
    "genuine_isolated_registrar_recovery": {
        "notebook_lost_ack_replayed": True,
        "notebook_commit_id": nb_res["receipt"]["commit_id"],
        "library_lost_ack_replayed": True,
        "library_verified": lib_rec["verified"],
        "library_commit_id": lib_rec["commit_id"],
        "library_records_count": len(lib_rec["records"]),
    },
}
with open(os.path.join(EV07, "outbox-recovery-verification.json"), "w", encoding="utf-8") as f:
    json.dump(outbox_doc, f, indent=2, sort_keys=True)


# ---------------- 2. P1-4 Real Single-Entrypoint Junction/Router Switch Rollback Rehearsal ----------------
if os.path.exists(ACTIVE_LINK):
    subprocess.run(["cmd", "/c", "rmdir", ACTIVE_LINK], check=False)
shutil.rmtree(STAGING, ignore_errors=True)
os.makedirs(PRIOR_DIR, exist_ok=True)
os.makedirs(os.path.join(CAND_DIR, "js"), exist_ok=True)
os.makedirs(os.path.join(CAND_DIR, "sdk", "examples"), exist_ok=True)

# Prior directory holds direct Workbench R02 launcher config
with open(os.path.join(PRIOR_DIR, "package_mode.json"), "w", encoding="utf-8") as f:
    json.dump({"mode": "prior_direct_r02", "workbench_py": R02_WORKBENCH_PY, "workspace_exe": R02_WORKSPACE_EXE}, f, indent=2)

# Candidate directory holds release Loom package
shutil.copy2(REL_SERVER, os.path.join(CAND_DIR, "loom_mcp_server.exe"))
shutil.copy2(os.path.join(ROOT, "crates", "loom-sandbox", "js", "loom_v8_worker.mjs"), os.path.join(CAND_DIR, "js", "loom_v8_worker.mjs"))
shutil.copy2(MATRIX_JSON, os.path.join(CAND_DIR, "raw-tool-descriptors.json"))
shutil.copy2(os.path.join(ROOT, "sdk", "orraenix-loom.d.ts"), os.path.join(CAND_DIR, "sdk", "orraenix-loom.d.ts"))
for fname in os.listdir(os.path.join(ROOT, "sdk", "examples")):
    shutil.copy2(os.path.join(ROOT, "sdk", "examples", fname), os.path.join(CAND_DIR, "sdk", "examples", fname))
with open(os.path.join(CAND_DIR, "package_mode.json"), "w", encoding="utf-8") as f:
    json.dump({"mode": "candidate_loom_v01", "server_exe": "loom_mcp_server.exe", "matrix": "raw-tool-descriptors.json"}, f, indent=2)

staged_srv_sha = sha256_file(os.path.join(CAND_DIR, "loom_mcp_server.exe"))

# Create ONE fixed entrypoint script `launch_active.py` that resolves strictly through junction `D:\loom-v01-staging\active`!
launcher_py = os.path.join(STAGING, "launch_active.py")
with open(launcher_py, "w", encoding="utf-8") as f:
    f.write(
        """import json, os, subprocess, sys
active_dir = sys.argv[1]
cfg_path = sys.argv[2]
meta = json.load(open(os.path.join(active_dir, "package_mode.json"), encoding="utf-8"))
if meta["mode"] == "candidate_loom_v01":
    exe = os.path.join(active_dir, meta["server_exe"])
    raise SystemExit(subprocess.run([exe, cfg_path]).returncode)
elif meta["mode"] == "prior_direct_r02":
    raise SystemExit(subprocess.run([sys.executable, "-I", "-B", meta["workbench_py"], meta["workspace_exe"], cfg_path]).returncode)
else:
    raise SystemExit("unknown package mode")
"""
    )


def switch_junction(target_dir):
    if os.path.exists(ACTIVE_LINK):
        subprocess.run(["cmd", "/c", "rmdir", ACTIVE_LINK], check=True)
    subprocess.run(["cmd", "/c", "mklink", "/J", ACTIVE_LINK, target_dir], check=True, stdout=subprocess.DEVNULL)


def invoke_active_entrypoint(cfg_obj, requests):
    tmp = tempfile.mkdtemp(prefix="loom07_entry_")
    cfg_p = os.path.join(tmp, "cfg.json")
    json.dump(cfg_obj, open(cfg_p, "w", encoding="utf-8"))
    inp = "\n".join(json.dumps(r) for r in requests) + "\n"
    p = subprocess.run([sys.executable, launcher_py, ACTIVE_LINK, cfg_p], input=inp, capture_output=True, text=True, timeout=30)
    shutil.rmtree(tmp, ignore_errors=True)
    assert p.returncode == 0, f"launcher failed: {p.stderr}"
    return [json.loads(line) for line in p.stdout.splitlines() if line.strip()]


cand_cfg = {
    "principal_id": "fixture-scientist",
    "channel": "stdio",
    "domains": ["library", "notebook", "foxglove", "agent"],
    "writable": [],
    "oauth_scopes": ["memory:read"],
    "allow_disposable_foundry": True,
    "database_path": CORPUS_DB,
    "foundry_fixture_path": FOUNDRY_JSON,
    "workspace_exe": R02_WORKSPACE_EXE,
    "matrix_descriptors_path": os.path.join(ACTIVE_LINK, "raw-tool-descriptors.json"),
}
prior_cfg = {
    "database": CORPUS_DB,
    "principal": "fixture-scientist",
    "domains": ["library", "notebook", "foxglove", "agent"],
    "writable": ["notebook"],
}

transcript = []

# Step A: Active junction -> candidate (cold start + restart via SAME entrypoint!)
switch_junction(CAND_DIR)
for tag in ["install_candidate_via_junction", "restart_candidate_via_junction"]:
    reps = invoke_active_entrypoint(
        cand_cfg,
        [
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
            {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "orraenix_program_run", "arguments": {"code": "const r = await orraenix.recordsList({domain:'library',limit:4}); return r.length;"}}},
        ],
    )
    t_names = [t["name"] for t in reps[1]["result"]["tools"]]
    assert t_names == ["orraenix_tools_search", "orraenix_tools_describe", "orraenix_program_run", "orraenix_program_cancel"]
    prog_out = json.loads(reps[2]["result"]["content"][0]["text"])
    assert prog_out["ok"] is True and prog_out["result"] == 4, f"prog_out failed: {prog_out}"
    transcript.append({"step": tag, "junction_target": os.path.realpath(ACTIVE_LINK), "tools_count": len(t_names), "program_result": prog_out["result"]})

# Step B: Real rollback -> junction flipped to `prior`, invoke EXACT SAME entrypoint & confirm direct R02!
switch_junction(PRIOR_DIR)
rb_reps = invoke_active_entrypoint(
    prior_cfg,
    [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
        {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "orraenix_records_list", "arguments": {"domain": "library", "limit": 3}}},
    ],
)
prior_tools = rb_reps[1]["result"]["tools"]
assert len(prior_tools) == 38
recs = json.loads(rb_reps[2]["result"]["content"][0]["text"])
assert len(recs) == 3
transcript.append({"step": "rollback_to_prior_via_same_junction_entrypoint", "junction_target": os.path.realpath(ACTIVE_LINK), "tools_count": len(prior_tools), "direct_records": len(recs)})

# Step C: Reactivate candidate -> junction flipped back to `candidate`, invoke EXACT SAME entrypoint!
switch_junction(CAND_DIR)
re_reps = invoke_active_entrypoint(
    cand_cfg,
    [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
        {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "orraenix_program_run", "arguments": {"code": "return 99;"}}},
    ],
)
assert len(re_reps[1]["result"]["tools"]) == 4
assert json.loads(re_reps[2]["result"]["content"][0]["text"])["result"] == 99
transcript.append({"step": "reactivate_candidate_via_same_junction_entrypoint", "junction_target": os.path.realpath(ACTIVE_LINK), "tools_count": 4, "program_result": 99})

rollback_doc = {
    "phase": "LOOM-07-STAGING-AND-ROLLBACK",
    "attempt": "a002",
    "status": "PASSED",
    "active_junction": ACTIVE_LINK,
    "single_entrypoint": launcher_py,
    "candidate_server_sha256": staged_srv_sha,
    "transcript": transcript,
}
rb_bytes = json.dumps(rollback_doc, indent=2, sort_keys=True)
with open(os.path.join(EV07, "rollback-transcript.json"), "w", encoding="utf-8") as f:
    f.write(rb_bytes)

# Seal LOOM-07 a002 receipt & update LEDGER.json
prop_bytes = open(os.path.join(EV07, "governed-proposals.json"), "rb").read()
ob_bytes = open(os.path.join(EV07, "outbox-recovery-verification.json"), "rb").read()
receipt = {
    "phase": "LOOM-07",
    "attempt": "a002",
    "status": "PASSED_WITH_DEFERRED_SOAK_GATES",
    "artifacts": {
        "governed-proposals.json": {"bytes": len(prop_bytes), "sha256": hashlib.sha256(prop_bytes).hexdigest()},
        "outbox-recovery-verification.json": {"bytes": len(ob_bytes), "sha256": hashlib.sha256(ob_bytes).hexdigest()},
        "rollback-transcript.json": {"bytes": len(rb_bytes.encode("utf-8")), "sha256": hashlib.sha256(rb_bytes.encode("utf-8")).hexdigest()},
    },
}
with open(os.path.join(EV07, "receipt.json"), "w", encoding="utf-8") as f:
    json.dump(receipt, f, indent=2, sort_keys=True)

ledger_path = os.path.join(ROOT, "evidence", "LEDGER.json")
ledger = json.load(open(ledger_path, encoding="utf-8"))
ledger["phases"]["LOOM-07"] = {"status": "PASSED_WITH_DEFERRED_SOAK_GATES", "attempt": "a002", "receipt": "evidence/07/a002/receipt.json"}
ledger["cutover_recommendation"] = "HOLD_ON_SOAK_DEFERRED_GATES"
with open(ledger_path, "w", encoding="utf-8") as f:
    json.dump(ledger, f, indent=2, sort_keys=True)

print("LOOM-07 (a002) genuine Library outbox recovery + switchable junction rollback rehearsal PASSED!")
