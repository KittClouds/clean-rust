from __future__ import annotations
import hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/"results/ARTIFACT-SHA256-MANIFEST-V01.json"
if OUT.exists(): raise SystemExit("refusing to overwrite frozen artifact manifest")
rows=[]
for path in sorted((p for p in ROOT.rglob("*") if p.is_file()),key=lambda p:p.relative_to(ROOT).as_posix()):
    if path==OUT: continue
    raw=path.read_bytes()
    rows.append({"path":path.relative_to(ROOT).as_posix(),"bytes":len(raw),"sha256":hashlib.sha256(raw).hexdigest()})
manifest={"schema":"CHIASMA-BCI01-ARTIFACT-SHA256-MANIFEST-V01","campaign":"abyss-chiasma-bci-01-first-incarnation-v01","attempt":"preflight-a001","scope":"All local files frozen in the partial Stage A packet; the manifest does not include its own hash.","artifact_count":len(rows),"artifacts":rows}
OUT.write_text(json.dumps(manifest,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps({"artifact_count":len(rows),"manifest_bytes":OUT.stat().st_size,"manifest_sha256":hashlib.sha256(OUT.read_bytes()).hexdigest()},indent=2))
