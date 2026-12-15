"""LOOM a003: Composed Direct+Loom staged package (`42` tools = `38` direct + `4` Loom), catalog diff, crash survival & junction rollback."""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = r"C:\code land\orraenix-loom-v01"
STAGING = r"D:\loom-v01-staging-a003"
PRIOR_DIR = os.path.join(STAGING, "prior")
CAND_DIR = os.path.join(STAGING, "candidate")
ACTIVE_LINK = os.path.join(STAGING, "active")
EV07 = os.path.join(ROOT, "evidence", "07", "a003")
os.makedirs(EV07, exist_ok=True)

REL_SERVER = r"D:\loom-v01-target-a003\release\loom_mcp_server.exe"
CORPUS_DB = r"D:\loom-v01-lab-a003\corpus-a003.sqlite"
R02_WORKSPACE_EXE = r"D:\orraenix-workbench-r02\orraenix-workspace.exe"
R02_WORKBENCH_PY = r"D:\orraenix-workbench-r02\workbench.py"
MATRIX_JSON = os.path.join(ROOT, "evidence", "00", "a001", "raw-tool-descriptors.json")


def sha256_json(obj):
    return hashlib.sha256(json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()


if os.path.exists(ACTIVE_LINK):
    subprocess.run(["cmd", "/c", "rmdir", ACTIVE_LINK], check=False)
shutil.rmtree(STAGING, ignore_errors=True)
os.makedirs(PRIOR_DIR, exist_ok=True)
os.makedirs(os.path.join(CAND_DIR, "js"), exist_ok=True)

# 1. Stage PRIOR (exact direct R02 Workbench baseline: 38 tools)
with open(os.path.join(PRIOR_DIR, "package_mode.json"), "w", encoding="utf-8") as f:
    json.dump({"mode": "prior_direct_r02", "workbench_py": R02_WORKBENCH_PY, "workspace_exe": R02_WORKSPACE_EXE}, f, indent=2)

# 2. Stage CANDIDATE (composed direct R02 + isolated Loom: 42 tools!)
shutil.copy2(REL_SERVER, os.path.join(CAND_DIR, "loom_mcp_server.exe"))
shutil.copy2(os.path.join(ROOT, "crates", "loom-sandbox", "js", "loom_v8_worker.mjs"), os.path.join(CAND_DIR, "js", "loom_v8_worker.mjs"))
shutil.copy2(MATRIX_JSON, os.path.join(CAND_DIR, "raw-tool-descriptors.json"))
shutil.copy2(os.path.join(ROOT, "python", "composed_workbench_loom.py"), os.path.join(CAND_DIR, "composed_workbench_loom.py"))
with open(os.path.join(CAND_DIR, "package_mode.json"), "w", encoding="utf-8") as f:
    json.dump({
        "mode": "candidate_composed_loom_v01",
        "composed_py": "composed_workbench_loom.py",
        "server_exe": "loom_mcp_server.exe",
        "matrix": "raw-tool-descriptors.json",
        "workspace_exe": R02_WORKSPACE_EXE,
    }, f, indent=2)

launcher_py = os.path.join(STAGING, "launch_active.py")
with open(launcher_py, "w", encoding="utf-8") as f:
    f.write(
        """import json, os, subprocess, sys
active_dir = sys.argv[1]
cfg_path = sys.argv[2]
meta = json.load(open(os.path.join(active_dir, "package_mode.json"), encoding="utf-8"))
if meta["mode"] == "candidate_composed_loom_v01":
    comp = os.path.join(active_dir, meta["composed_py"])
    srv = os.path.join(active_dir, meta["server_exe"])
    mat = os.path.join(active_dir, meta["matrix"])
    raise SystemExit(subprocess.run([sys.executable, "-B", comp, meta["workspace_exe"], cfg_path, srv, mat]).returncode)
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


def run_via_active(requests):
    tmp = tempfile.mkdtemp(prefix="loom_a003_act_")
    cfg_p = os.path.join(tmp, "host.json")
    json.dump({
        "database": CORPUS_DB,
        "principal": "fixture-scientist",
        "domains": ["library", "notebook", "foxglove", "agent"],
        "writable": ["notebook"],
    }, open(cfg_p, "w", encoding="utf-8"))
    inp = "\n".join(json.dumps(r) for r in requests) + "\n"
    p = subprocess.run([sys.executable, launcher_py, ACTIVE_LINK, cfg_p], input=inp, capture_output=True, text=True, timeout=45)
    shutil.rmtree(tmp, ignore_errors=True)
    assert p.returncode == 0, f"launcher failed: {p.stderr}"
    return [json.loads(line) for line in p.stdout.splitlines() if line.strip()]


# Step 1: Capture exact PRIOR baseline catalog + direct answers via junction -> prior
switch_junction(PRIOR_DIR)
prior_reps = run_via_active([
    {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}},
    {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
    {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "orraenix_records_list", "arguments": {"domain": "library", "limit": 5}}},
    {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "orraenix_record_current", "arguments": {"domain": "library", "local_id": "alignment-artifact"}}},
])
prior_tools = {t["name"]: t for t in prior_reps[1]["result"]["tools"]}
prior_list_ans = prior_reps[2]["result"]["content"][0]["text"]
prior_cur_ans = prior_reps[3]["result"]["content"][0]["text"]
assert len(prior_tools) == 38

# Step 2: Switch junction -> candidate (composed direct+Loom) and verify BEFORE & AFTER restart!
switch_junction(CAND_DIR)
transcript = []
for stage in ["candidate_composed_initial", "candidate_composed_restarted"]:
    reps = run_via_active([
        {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
        {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "orraenix_records_list", "arguments": {"domain": "library", "limit": 5}}},
        {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "orraenix_record_current", "arguments": {"domain": "library", "local_id": "alignment-artifact"}}},
        {"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "orraenix_program_run", "arguments": {"code": "const r = await orraenix.recordsList({domain:'library',limit:5}); return r.length;"}}},
    ])
    cand_tools = {t["name"]: t for t in reps[1]["result"]["tools"]}
    assert len(cand_tools) == 42
    # Exact direct tool answers preserved 1:1 alongside Loom!
    assert reps[2]["result"]["content"][0]["text"] == prior_list_ans
    assert reps[3]["result"]["content"][0]["text"] == prior_cur_ans
    loom_ans = json.loads(reps[4]["result"]["content"][0]["text"])
    assert loom_ans["ok"] is True and loom_ans["result"] == 5
    transcript.append({"step": stage, "tools_count": len(cand_tools), "direct_exact_match": True, "loom_ok": True})

# Compute exact catalog diff (`prior` vs `candidate`)
removed = sorted(set(prior_tools) - set(cand_tools))
added = sorted(set(cand_tools) - set(prior_tools))
changed_schemas = []
for name in sorted(set(prior_tools) & set(cand_tools)):
    if sha256_json(prior_tools[name]) != sha256_json(cand_tools[name]):
        changed_schemas.append(name)
assert removed == [] and changed_schemas == []
assert added == ["orraenix_program_cancel", "orraenix_program_run", "orraenix_tools_describe", "orraenix_tools_search"]

# Step 3: Fault isolation proof — kill the Loom child process mid-session & confirm direct tools survive untouched!
sys.path.insert(0, CAND_DIR)
import composed_workbench_loom as cwl  # noqa: E402
tmp_c = tempfile.mkdtemp(prefix="loom_crash_")
cfg_c = os.path.join(tmp_c, "host.json")
json.dump({"database": CORPUS_DB, "principal": "fixture-scientist", "domains": ["library", "notebook", "foxglove", "agent"], "writable": ["notebook"]}, open(cfg_c, "w"))
comp_ad = cwl.ComposedWorkbench(R02_WORKSPACE_EXE, cfg_c, loom_server_exe=os.path.join(CAND_DIR, "loom_mcp_server.exe"), matrix_path=os.path.join(CAND_DIR, "raw-tool-descriptors.json"))
old_loom_pid = comp_ad.loom.pid()
assert old_loom_pid is not None
# Force-kill the Loom child process!
comp_ad.loom.kill()
assert comp_ad.loom.pid() is None
# Direct tool call MUST succeed immediately with ZERO dependency on Loom!
direct_after_crash = comp_ad.dispatch("tools/call", {"name": "orraenix_records_list", "arguments": {"domain": "library", "limit": 5}})
assert direct_after_crash["result"]["content"][0]["text"] == prior_list_ans
# Subsequent Loom call auto-recovers into a fresh Loom PID!
loom_after_crash = comp_ad.dispatch("tools/call", {"name": "orraenix_program_run", "arguments": {"code": "return 77;"}})
assert json.loads(loom_after_crash["result"]["content"][0]["text"])["result"] == 77
new_loom_pid = comp_ad.loom.pid()
assert new_loom_pid is not None and new_loom_pid != old_loom_pid
comp_ad.close()
shutil.rmtree(tmp_c, ignore_errors=True)
transcript.append({"step": "direct_tools_survive_loom_crash_and_loom_recovers", "old_loom_pid": old_loom_pid, "new_loom_pid": new_loom_pid, "direct_exact_match": True})

# Step 4: Rollback via SAME junction -> prior (`38` tools) & confirm exact prior answers!
switch_junction(PRIOR_DIR)
rb_reps = run_via_active([
    {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}},
    {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
    {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "orraenix_records_list", "arguments": {"domain": "library", "limit": 5}}},
    {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "orraenix_record_current", "arguments": {"domain": "library", "local_id": "alignment-artifact"}}},
])
assert len(rb_reps[1]["result"]["tools"]) == 38
assert rb_reps[2]["result"]["content"][0]["text"] == prior_list_ans
assert rb_reps[3]["result"]["content"][0]["text"] == prior_cur_ans
transcript.append({"step": "rollback_to_prior_via_same_junction", "tools_count": 38, "exact_prior_answers_match": True})

# Step 5: Reactivate candidate via SAME junction (`42` tools)
switch_junction(CAND_DIR)
re_reps = run_via_active([
    {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}},
    {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
    {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "orraenix_program_run", "arguments": {"code": "return 123;"}}},
])
assert len(re_reps[1]["result"]["tools"]) == 42
assert json.loads(re_reps[2]["result"]["content"][0]["text"])["result"] == 123
transcript.append({"step": "reactivate_candidate_composed_via_same_junction", "tools_count": 42, "loom_ok": True})

catalog_diff = {
    "prior_tools_count": len(prior_tools),
    "candidate_tools_count": len(cand_tools),
    "removed_direct_tools": removed,
    "modified_direct_tool_schemas": changed_schemas,
    "added_loom_tools": [
        {
            "name": name,
            "readOnlyHint": cand_tools[name]["annotations"]["readOnlyHint"],
            "destructiveHint": cand_tools[name]["annotations"]["destructiveHint"],
            "schema_sha256": sha256_json(cand_tools[name]["inputSchema"]),
        }
        for name in added
    ],
}
open(os.path.join(EV07, "catalog-diff.json"), "w", encoding="utf-8").write(json.dumps(catalog_diff, indent=2, sort_keys=True))

rb_doc = {
    "phase": "LOOM-07-COMPOSED-STAGING-AND-ROLLBACK",
    "attempt": "a003",
    "status": "PASSED",
    "staging_root": STAGING,
    "active_junction": ACTIVE_LINK,
    "single_entrypoint": launcher_py,
    "transcript": transcript,
}
open(os.path.join(EV07, "rollback-composed-a003.json"), "w", encoding="utf-8").write(json.dumps(rb_doc, indent=2, sort_keys=True))
print("LOOM-07 (a003) composed 42-tool staging, diff, Loom crash survival & junction rollback PASSED!")
