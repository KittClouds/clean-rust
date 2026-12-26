#!/usr/bin/env python
"""Separate SOURCE and ARTIFACT manifests for arithmetica-a003 (client-computed SHA-256)."""
import os, sys, json, hashlib
PKG = r"C:\code land\clean-rust\Orraea-Odin\arithmetica-a003"
TGT = r"C:\orraea-odin-target\arithmetica-a003"
OUT = os.path.join(PKG, "attempts", "a003")
os.makedirs(OUT, exist_ok=True)

def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

src = []
for root, ds, fs in os.walk(PKG):
    for f in sorted(fs):
        p = os.path.join(root, f)
        rel = os.path.relpath(p, PKG).replace("\\", "/")
        if rel in ("attempts/a003/SOURCE-MANIFEST.json", "attempts/a003/ARTIFACT-MANIFEST.json") or "__pycache__" in rel:
            continue
        src.append(dict(path=rel, bytes=os.path.getsize(p), sha256=sha(p)))
json.dump(dict(schema="arithmetica-a003-source-manifest-v1", package="Orraea-Odin/arithmetica-a003", note="client-computed SHA-256",
               files=sorted(src, key=lambda x: x["path"])), open(os.path.join(OUT, "SOURCE-MANIFEST.json"), "w"), indent=1)

art = []
keep_dirs = ("run1", "run2", "fixture", "attempt-a001", "mutants")
for name in sorted(os.listdir(TGT)):
    p = os.path.join(TGT, name)
    if os.path.isfile(p):
        art.append(dict(path=name, bytes=os.path.getsize(p), sha256=sha(p)))
    elif name in keep_dirs or name.startswith("arithmetica-a003-capsule-pack") or name.startswith("cold_h_"):
        for root, ds, fs in os.walk(p):
            ds[:] = [d for d in ds if d not in ("src", "cli_a003", "src-snapshot")]
            for f in sorted(fs):
                if f.endswith((".exe", ".pdb", ".obj", ".lib", ".ilk")):
                    continue
                q = os.path.join(root, f)
                art.append(dict(path=os.path.relpath(q, TGT).replace("\\", "/"), bytes=os.path.getsize(q), sha256=sha(q)))
json.dump(dict(schema="arithmetica-a003-artifact-manifest-v1", root="C:/orraea-odin-target/arithmetica-a003",
               note="client-computed SHA-256; executables, objects and mutant scratch sources are excluded; mutant run outputs included",
               files=art), open(os.path.join(OUT, "ARTIFACT-MANIFEST.json"), "w"), indent=1)
print("source files", len(src), "artifact files", len(art))
