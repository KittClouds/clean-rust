import hashlib,json
from pathlib import Path
A=Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01\phase-h-a003-a002")
R=A/"results"
M=R/"ARTIFACT-SHA256-MANIFEST-V03.json"
OUT=R/"A002-MANIFEST-READBACK-V01.json"
def h(p):
 d=hashlib.sha256()
 with p.open("rb") as f:
  for b in iter(lambda:f.read(1<<20),b""): d.update(b)
 return d.hexdigest()
m=json.loads(M.read_text(encoding="utf-8"))
excluded=set(m["excluded_post_seal"])
actual={p.relative_to(A).as_posix() for p in A.rglob("*") if p.is_file()}-excluded
listed={x["path"] for x in m["entries"]}
errors=[]
if actual!=listed:
 errors.append({"set_mismatch":True,"unlisted":sorted(actual-listed),"missing":sorted(listed-actual)})
for x in m["entries"]:
 p=A/x["path"]
 if not p.is_file() or p.stat().st_size!=x["bytes"] or h(p)!=x["sha256"]:
  errors.append({"local_mismatch":x["path"]})
for x in m["external_artifacts"]:
 p=Path(x["path"])
 if not p.is_file() or p.stat().st_size!=x["bytes"] or h(p)!=x["sha256"]:
  errors.append({"external_mismatch":x["path"]})
result={"schema":"CHIASMA-F01R-A003-A002-MANIFEST-READBACK-V01","pass":not errors,
 "manifest_sha256":h(M),"manifest_entry_count":len(m["entries"]),"manifest_external_count":len(m["external_artifacts"]),
 "local_files_verified":len(listed),"external_files_verified":len(m["external_artifacts"]),
 "total_local_bytes":m["total_bytes"],"errors":errors}
with OUT.open("x",encoding="utf-8",newline="\n") as f: json.dump(result,f,indent=2,sort_keys=True); f.write("\n")
print(json.dumps(result,separators=(",",":")))
raise SystemExit(0 if result["pass"] else 1)
