import hashlib,json,sys
from pathlib import Path
B=Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01")
M=B/"results"/"ARTIFACT-SHA256-MANIFEST-V02.json"
def digest(p):
 h=hashlib.sha256()
 with p.open("rb") as f:
  for x in iter(lambda:f.read(1<<20),b""):h.update(x)
 return h.hexdigest()
m=json.loads(M.read_text(encoding="utf-8"))
ex=set(m["excluded_post_seal"])
actual={p.relative_to(B).as_posix() for p in B.rglob("*") if p.is_file()}-ex-{M.relative_to(B).as_posix()}
listed={x["path"] for x in m["entries"]}
errors=[]
if actual!=listed:errors.append({"missing_from_manifest":sorted(actual-listed),"missing_on_disk":sorted(listed-actual)})
for x in m["entries"]:
 p=B/x["path"]
 if not p.exists() or p.stat().st_size!=x["bytes"] or digest(p)!=x["sha256"]:errors.append({"mismatch":x["path"]})
for x in m["external_artifacts"]:
 p=Path(x["path"])
 if not p.exists() or p.stat().st_size!=x["bytes"] or digest(p)!=x["sha256"]:errors.append({"external_mismatch":x["path"]})
out={"pass":not errors,"errors":errors,"entry_count":len(m["entries"]),"total_bytes":m["total_bytes"],"manifest_sha256":digest(M),"external_artifacts":len(m["external_artifacts"])}
print(json.dumps(out,sort_keys=True))
if errors:sys.exit(1)