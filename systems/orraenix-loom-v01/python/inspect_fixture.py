import json
import os
import sqlite3
import subprocess
import tempfile

db_path = r"D:\loom-v01-lab\loom00-fixture\orraenix.sqlite"
con = sqlite3.connect(db_path)
tables = [r[0] for r in con.execute("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name")]
summary = {}
for t in tables:
    cnt = con.execute(f'SELECT count(*) FROM "{t}"').fetchone()[0]
    summary[t] = cnt
print("Tables:", json.dumps(summary, indent=2))

# Also test calling records_list via deployed R02 adapter on this fixture
tmp = tempfile.mkdtemp(prefix="loom_insp_")
cfg_path = os.path.join(tmp, "cfg.json")
cfg = json.load(open(r"D:\orraenix-workbench-r02\website-agent.json", encoding="utf-8"))
cfg["database"] = db_path
json.dump(cfg, open(cfg_path, "w", encoding="utf-8"))

reqs = "\n".join(json.dumps({"jsonrpc": "2.0", "id": i, "method": "tools/call", "params": {"name": name, "arguments": args}}) for i, (name, args) in enumerate([
    ("orraenix_workspace_discover", {}),
    ("orraenix_records_list", {"domain": "library", "limit": 5}),
    ("orraenix_records_list", {"domain": "notebook", "limit": 5}),
    ("orraenix_records_list", {"domain": "foxglove", "limit": 5}),
], start=1)) + "\n"

p = subprocess.run(
    ["python", "-I", "-B", r"D:\orraenix-workbench-r02\workbench.py", r"D:\orraenix-workbench-r02\orraenix-workspace.exe", cfg_path],
    input=reqs,
    capture_output=True,
    text=True,
    timeout=30,
)
for line in p.stdout.splitlines():
    print(line[:400])
