import hashlib, json
from pathlib import Path

ROOT = Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01")
ATTEMPT = ROOT / "phase-h-a003-a002"
V01 = ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V01.json"
V02 = ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V02.json"
A001 = Path(r"D:\abyss-chiasma-folded-eye-f01-r-target\release\f01r-a003-observatory.exe")
A002 = Path(r"D:\abyss-chiasma-folded-eye-f01-r-target\release\f01r-a003-observatory-a002.exe")
GLOBAL = ROOT / "resource" / "RESOURCE-LEDGER-V01.json"
GLOBAL_USAGE = ROOT / "resource" / "USAGE-LEDGER-V01.jsonl"
LOCAL = ATTEMPT / "results" / "A002-RESOURCE-LEDGER-V01.json"
LOCAL_USAGE = ATTEMPT / "results" / "A002-USAGE-LEDGER-V01.jsonl"
OUT = ATTEMPT / "results" / "A002-PREDECESSOR-CUSTODY-V04.json"
PINS = {
 "v01_manifest":"74a24d240de259e2acb51f348e170fe4176644a398cbd3e67067c11b420aa979",
 "v02_manifest":"fef14dd68d328fa79e4cd5459c353bd08d652fae10fc7b61b6b2ef6cee1d4d67",
 "a001_binary":"43e1d8432185f6cfcb193b5bf7874b01f4189327c7502ca44f303ebfa57d8966",
}
MUTABLE = {"resource/RESOURCE-LEDGER-V01.json", "resource/USAGE-LEDGER-V01.jsonl"}
def h(path):
 d=hashlib.sha256()
 with path.open("rb") as f:
  for b in iter(lambda:f.read(1<<20),b""): d.update(b)
 return d.hexdigest()
errors=[]
v01_hash=h(V01); v02_hash=h(V02)
if v01_hash != PINS["v01_manifest"]: errors.append("V01 manifest pin mismatch")
if v02_hash != PINS["v02_manifest"]: errors.append("V02 manifest pin mismatch")
m1=json.loads(V01.read_text(encoding="utf-8")); m2=json.loads(V02.read_text(encoding="utf-8"))
verified1=[]; verified2=[]; mutable=[]
for label, manifest, entries in (("V01",m1,m1["files"]),("V02",m2,m2["entries"])):
 for entry in entries:
  rel=entry["path"]
  path=ROOT/rel
  got=h(path) if path.is_file() else None
  good=path.is_file() and path.stat().st_size==entry["bytes"] and got==entry["sha256"]
  if rel in MUTABLE:
   mutable.append({"manifest":label,"path":rel,"pinned_sha256":entry["sha256"],"current_sha256":got,
                   "current_bytes":path.stat().st_size if path.is_file() else None,
                   "authorized_reason":"shared cumulative resource accounting appended by the authorized A002 campaign"})
  elif good:
   (verified1 if label=="V01" else verified2).append(rel)
  else:
   errors.append({"manifest":label,"path":rel,"actual_sha256":got})
if m2.get("baseline_manifest_sha256") != v01_hash: errors.append("V02 baseline lineage mismatch")
a001_hash=h(A001)
if a001_hash != PINS["a001_binary"]: errors.append("A001 binary pin mismatch")
ext=[]
for entry in m2.get("external_artifacts",[]):
 p=Path(entry["path"]); got=h(p) if p.is_file() else None
 item={"path":str(p),"sha256":got,"bytes":p.stat().st_size if p.is_file() else None,"expected_sha256":entry["sha256"],"expected_bytes":entry["bytes"]}
 ext.append(item)
 if got!=entry["sha256"] or not p.is_file() or p.stat().st_size!=entry["bytes"]: errors.append({"external_artifact":item})
g=json.loads(GLOBAL.read_text(encoding="utf-8")); l=json.loads(LOCAL.read_text(encoding="utf-8"))
cpu_delta=round(g["cumulative_cpu_upper_seconds"]-l["inherited_campaign_cpu_seconds"],3)
wall_delta=round(g["cumulative_wall_upper_seconds"]-l["inherited_campaign_wall_seconds"],3)
ledger_ok=(cpu_delta==round(l["attempt_cpu_upper_seconds"],3)
 and wall_delta==round(l["attempt_wall_upper_seconds"],3)
 and round(l["cpu_cap_seconds"]-l["attempt_cpu_upper_seconds"],3)==round(l["remaining_attempt_cpu_seconds"],3)
 and round(l["wall_cap_seconds"]-l["attempt_wall_upper_seconds"],3)==round(l["remaining_attempt_wall_seconds"],3)
 and g["target_directory"]==l["target_directory"]==r"D:\abyss-chiasma-folded-eye-f01-r-target")
if not ledger_ok: errors.append("global and attempt cumulative budget ledgers do not reconcile")
global_rows=[json.loads(x) for x in GLOBAL_USAGE.read_text(encoding="utf-8").splitlines() if x.strip()]
local_rows=[json.loads(x) for x in LOCAL_USAGE.read_text(encoding="utf-8").splitlines() if x.strip()]
byid={x["run_id"]:x for x in global_rows if "run_id" in x}
for r in local_rows:
 if "run_id" not in r: continue
 g_row=byid.get(r["run_id"])
 if not g_row or round(g_row["conservative_cpu_debit_seconds"],3)!=round(r["conservative_cpu_debit_seconds"],3) or round(g_row["conservative_wall_debit_seconds"],3)!=round(r["conservative_wall_debit_seconds"],3):
  errors.append({"usage_ledger_mismatch":r["run_id"]})
targets={r.get("target_dir") for r in local_rows if "run_id" in r}
if targets != {r"D:\abyss-chiasma-folded-eye-f01-r-target"}: errors.append({"unexpected_target_dirs":sorted(str(x) for x in targets)})
result={
 "schema":"CHIASMA-F01R-A003-A002-PREDECESSOR-CUSTODY-V04",
 "pass":not errors,"errors":errors,
 "pinned_manifests":{"v01_sha256":v01_hash,"v02_sha256":v02_hash,
  "v01_entry_count":len(m1["files"]),"v01_immutable_entries_verified":len(verified1),
  "v02_entry_count":len(m2["entries"]),"v02_immutable_entries_verified":len(verified2),
  "mutable_accounting_entries":mutable},
 "external_artifacts":ext,
 "binary_identity":{"a001_current_binary_sha256":a001_hash,"a002_current_binary_sha256":h(A002),"a002_current_binary_bytes":A002.stat().st_size},
 "resource_reconciliation":{"pass":ledger_ok,"global_usage_rows":len(global_rows),"a002_usage_rows":len(local_rows),
  "a002_attempt_cpu_upper_seconds":l["attempt_cpu_upper_seconds"],"a002_attempt_wall_upper_seconds":l["attempt_wall_upper_seconds"],
  "a002_remaining_cpu_seconds":l["remaining_attempt_cpu_seconds"],"a002_remaining_wall_seconds":l["remaining_attempt_wall_seconds"],
  "g_drive_writes":"NONE_RECORDED","target_dirs":sorted(targets)}
}
with OUT.open("x",encoding="utf-8",newline="\n") as f: json.dump(result,f,indent=2,sort_keys=True); f.write("\n")
print(json.dumps(result,separators=(",",":")))
raise SystemExit(0 if result["pass"] else 1)
