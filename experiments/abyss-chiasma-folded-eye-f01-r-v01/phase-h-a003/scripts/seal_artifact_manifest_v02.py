import hashlib,json
from pathlib import Path
B=Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01")
M=B/"results"/"ARTIFACT-SHA256-MANIFEST-V02.json"
excluded=[
 "results/ARTIFACT-SHA256-MANIFEST-V02.json",
 "phase-h-a003/results/ORRAENIX-REGISTRATION-READBACK-V01.json",
 "phase-h-a003/results/HG6-REGISTRATION-READBACK-RECEIPT-V01.json",
 "phase-h-a003/reports/ORRAENIX-REGISTRATION-ADDENDUM-V01.md"]
def digest(p):
 h=hashlib.sha256()
 with p.open("rb") as f:
  for x in iter(lambda:f.read(1<<20),b""):h.update(x)
 return h.hexdigest()
rows=[]
for p in sorted(x for x in B.rglob("*") if x.is_file()):
 rel=p.relative_to(B).as_posix()
 if rel in excluded: continue
 rows.append({"path":rel,"bytes":p.stat().st_size,"sha256":digest(p)})
ext=Path(r"D:\abyss-chiasma-folded-eye-f01-r-target\release\f01r-a003-observatory.exe")
payload={"schema":"CHIASMA-F01R-A003-ARTIFACT-SHA256-MANIFEST-V02","campaign":"abyss-chiasma-folded-eye-f01-r-v01",
 "attempt_id":"phase-h-a003-a001","terminal_disposition":"F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER",
 "qualification":"HOLD","baseline_manifest_sha256":"74a24d240de259e2acb51f348e170fe4176644a398cbd3e67067c11b420aa979",
 "entries":rows,"entry_count":len(rows),"total_bytes":sum(x["bytes"] for x in rows),
 "external_artifacts":[{"path":str(ext),"bytes":ext.stat().st_size,"sha256":digest(ext),"scope":"current A003 binary; historical identity not implied"}],
 "excluded_post_seal":["manifest self-hash","phase-h-a003/results/ORRAENIX-REGISTRATION-READBACK-V01.json",
 "phase-h-a003/results/HG6-REGISTRATION-READBACK-RECEIPT-V01.json",
 "phase-h-a003/reports/ORRAENIX-REGISTRATION-ADDENDUM-V01.md"]}
M.parent.mkdir(parents=True,exist_ok=True)
M.write_text(json.dumps(payload,indent=2,sort_keys=True)+"\n",encoding="utf-8")
print(json.dumps({"sealed":True,"manifest":str(M),"entries":len(rows),"bytes":sum(x["bytes"] for x in rows),"sha256":digest(M),"external_binary_sha256":payload["external_artifacts"][0]["sha256"]},sort_keys=True))