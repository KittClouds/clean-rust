#!/usr/bin/env python3
"""Hash the frozen AF workspace and its admitted D: release executables."""
import hashlib, json
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/"results"/"AF-23-ARTIFACT-SHA256-MANIFEST-V01.json"
EXCLUDE={OUT.resolve(),(ROOT/"results"/"AF-28-ORRAENIX-REGISTRATION-READBACK-V01.json").resolve()}
def entry(path, label):
    digest=hashlib.sha256()
    size=0
    with path.open("rb") as stream:
        while True:
            chunk=stream.read(1<<20)
            if not chunk: break
            size+=len(chunk); digest.update(chunk)
    return {"path":label,"bytes":size,"sha256":digest.hexdigest()}

files=[]
for path in sorted((p for p in ROOT.rglob("*") if p.is_file()),key=lambda x:x.as_posix().lower()):
    resolved=path.resolve()
    if resolved in EXCLUDE: continue
    files.append(entry(path,path.relative_to(ROOT).as_posix()))
target=Path(r"D:\abyss-aperture-forge-01-target\release")
builds=[entry(target/"abyss-aperture-forge-01.exe",str(target/"abyss-aperture-forge-01.exe")),
        entry(target/"auth_atlas.exe",str(target/"auth_atlas.exe"))]
manifest={
 "schema":"abyss.aperture_forge.artifact_manifest.v1",
 "campaign":"abyss-aperture-forge-01-v01",
 "hash":"SHA-256",
 "scientific_workspace_root":str(ROOT),
 "workspace_file_count":len(files),
 "workspace_files":files,
 "release_build_outputs":builds,
 "exclusions":[
   "This manifest excludes its own bytes; its digest is recorded separately in the ORRÆNIX registration receipt.",
   "AF-28-ORRAENIX-REGISTRATION-READBACK-V01.json is administrative live readback, not scientific raw evidence; it has its own digest in its content."
 ],
 "historical_archive":{"status":"UNAVAILABLE","expected_sha256":"01a002a00d31358b03a5938bf26d98f5ff69958861fca055b6a91232a07d412b"}
}
encoded=(json.dumps(manifest,indent=2,sort_keys=True)+"\n").encode()
OUT.write_bytes(encoded)
print(json.dumps({"path":str(OUT),"manifest_sha256":hashlib.sha256(encoded).hexdigest(),
  "workspace_file_count":len(files),"release_binaries":builds},indent=2))
