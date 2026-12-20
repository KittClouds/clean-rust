#!/usr/bin/env python3
"""Source, binary and artifact identities for S1c. Local aggregate method: sha256 over sorted lines
'relpath NUL file-sha256 LF' for each tree's src, tests, examples, Cargo.toml and Cargo.lock.
This method is recorded explicitly; it does not reproduce the S1 manifest aggregate labels."""
import hashlib, json, os
from pathlib import Path
EXP = Path(r"C:/code land/clean-rust/experiments/genesis-gen-04")
BASE = EXP / "gen-engine" / "gen-v4-scale-s1c"
def tree_agg(root):
    files = []
    for d in ["src", "tests", "examples"]:
        for dp, _, fn in os.walk(root / d):
            for f in fn:
                files.append(Path(dp) / f)
    for f in ["Cargo.toml", "Cargo.lock"]:
        if (root / f).exists():
            files.append(root / f)
    rel = sorted((str(p.relative_to(root)).replace("\\", "/"), p) for p in files)
    h = hashlib.sha256()
    for r, p in rel:
        h.update(r.encode() + b"\0" + hashlib.sha256(p.read_bytes()).hexdigest().encode() + b"\n")
    return {"file_count": len(rel), "aggregate_sha256_local_method": h.hexdigest()}
def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()
m = {
    "schema": "genesis_v4_scale_s1c.source_manifest/v1",
    "trees": {
        "s1c_instrumented_tree": tree_agg(EXP / "gen-engine-scale-s1c"),
        "s1b_reference_tree": tree_agg(EXP / "gen-engine-scale-s1b-bound"),
        "canonical_gen_engine": tree_agg(EXP / "gen-engine"),
    },
    "binaries": {f"{k}": {"path": f"D:/s1c-{k}/release/s1c_timing.exe", "sha256": sha(f"D:/s1c-{k}/release/s1c_timing.exe")}
                 for k in ["c0", "c1", "c2"]},
    "golden_binary_c0": {"path": "D:/s1c-c0/release/gen-golden.exe", "sha256": sha("D:/s1c-c0/release/gen-golden.exe")},
    "artifacts": {},
}
for p in sorted(BASE.glob("V4_SCALE_S1C_*.json")) + sorted(BASE.glob("V4_SCALE_S1C_*.md")):
    m["artifacts"][p.name] = {"sha256": sha(p), "bytes": p.stat().st_size}
for p in sorted((BASE / "raw").glob("*.json")):
    m["artifacts"]["raw/" + p.name] = {"sha256": sha(p), "bytes": p.stat().st_size}
(BASE / "V4_SCALE_S1C_SOURCE_MANIFEST_V01.json").write_text(json.dumps(m, indent=2), encoding="utf-8")
print(json.dumps({k: v for k, v in m["trees"].items()}, indent=1))
print("binaries", {k: v["sha256"][:12] for k, v in m["binaries"].items()}, "artifacts", len(m["artifacts"]))
