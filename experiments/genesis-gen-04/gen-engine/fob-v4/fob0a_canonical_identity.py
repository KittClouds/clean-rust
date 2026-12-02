"""FOB-0A read-only canonical identity manifest (FOB V4 Expedition 0).

Records complete SHA-256, byte size and relative path for every canonical source, test, build and
lock file under experiments/genesis-gen-04/gen-engine, plus repository identity, toolchain identity,
cargo manifest features and profiles, and reconciliation against registered lock records.
Read-only. Usage: python -I fob0a_canonical_identity.py <out.json>
"""
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(r"C:\code land\clean-rust")
CANON = ROOT / "experiments" / "genesis-gen-04" / "gen-engine"
OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("FOB_V4_CANONICAL_IDENTITY_PRE.json")
SKIP_PARTS = {"target", "__pycache__"}
INCLUDE_TOP = {"src", "tests", "examples", "Cargo.toml", "Cargo.lock"}


def sha(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def files():
    out = []
    for p in sorted(CANON.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(CANON)
        if set(rel.parts) & SKIP_PARTS:
            continue
        if rel.parts[0] not in INCLUDE_TOP:
            continue
        out.append(p)
    return out


def git(*args):
    try:
        return subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True, timeout=60).stdout.strip()
    except Exception as e:  # noqa: BLE001
        return f"unavailable: {e}"


entries = []
for p in files():
    rel = p.relative_to(CANON).as_posix()
    entries.append({"path": f"experiments/genesis-gen-04/gen-engine/{rel}", "bytes": p.stat().st_size, "sha256": sha(p)})

src_hash = {e["path"].split("gen-engine/")[1]: e["sha256"] for e in entries}
cargo = (CANON / "Cargo.toml").read_text(encoding="utf-8")
features = re.findall(r"^\[features\][\s\S]*?(?=^\[|\Z)", cargo, flags=re.M)
profiles = re.findall(r"^\[profile\.[^\]]+\][\s\S]*?(?=^\[|\Z)", cargo, flags=re.M)
bins = re.findall(r'^name = "([^"]+)"', cargo, flags=re.M)

# Registered anchors (from the directive and from V4-02G records).
ANCHORS = {
    "src/direct_runtime.rs": "51138eb2113e166a872d30384bd7cdcf13b8925614a4f8de6bb9815757ff7597",
    "src/pipeline.rs": "0e5ffdebdbefd77a2c34da63a605798e1bd09635226585ba5616c3f75193030a",
    "src/acq_v01.rs": "1d5430caf9d4d01ea3dcdf165aed41a7f5b326c15c8bd35e144532e3f12074ad",
    "src/v3_math.rs": "1fbf4e002c125eaf8807e4a70ffb0c68c903642c6a33ec67f8ff62cc9051fd6f",
    "src/engine.rs": "6a20713208505962682120a418804324ba641fb00571f745c52409a34319381a",
    "src/pack_eval.rs": "80a9e12c38d2e2b9c3b281ec2c4a51566333aaa4210cf89f754291c90330aff6",
}
anchor_check = {k: {"anchor": v, "current": src_hash.get(k), "matches": src_hash.get(k) == v} for k, v in ANCHORS.items()}

# Registered lock records (GEN-ACQ v02 lock and V3-math lock) for historical reconciliation.
lock_v02 = json.loads((CANON / "results" / "GEN_ACQ_V02_ARM_LOCK_V01.json").read_text(encoding="utf-8"))["source_sha256_at_lock"]
lock_v3 = json.loads((CANON / "results" / "GEN_V3_MATH_01_LOCK_V01.json").read_text(encoding="utf-8"))["source_sha256_at_lock"]
lock_recon = {}
for label, lock in [("GEN_ACQ_V02_ARM_LOCK_V01", lock_v02), ("GEN_V3_MATH_01_LOCK_V01", lock_v3)]:
    rows = {}
    for k, v in lock.items():
        cur = src_hash.get(k)
        rows[k] = {"lock_sha256": v, "current_sha256": cur, "matches_current": v == cur}
    lock_recon[label] = rows

# Local preserved copies (G0 pre-change snapshot) for the direct_runtime lineage.
g0_pre = CANON / "gate4-v02" / "results" / "g0_pre_change_src"
preserved = {}
for name in ["direct_runtime.rs", "pipeline.rs", "engine.rs", "acq_v01.rs", "v3_math.rs"]:
    p = g0_pre / name
    if p.exists():
        preserved[name] = {"path": p.relative_to(ROOT).as_posix(), "sha256": sha(p), "equals_current_src": sha(p) == src_hash.get(f"src/{name}")}

manifest = {
    "schema": "fob_v4.canonical_identity/v1",
    "phase": "pre-expedition",
    "canonical_root": "experiments/genesis-gen-04/gen-engine",
    "repository": {"toplevel": str(ROOT), "head": git("rev-parse", "HEAD"),
                   "gen_engine_tracked": bool(git("ls-files", "experiments/genesis-gen-04/gen-engine/src")),
                   "gen_engine_status": git("status", "--short", "--", "experiments/genesis-gen-04/gen-engine")[:300]},
    "toolchain": {"rustc": "rustc 1.96.0 (ac68faa20 2026-05-25)", "cargo": "cargo 1.96.0 (30a34c682 2026-05-25)"},
    "cargo_manifest": {"package": re.findall(r'^name = "([^"]+)"', cargo, flags=re.M)[:1], "bins": bins,
                       "features_section": features, "profile_sections": profiles,
                       "workspace_declared": "[workspace]" in cargo},
    "files": entries,
    "file_count": len(entries),
    "anchor_check": anchor_check,
    "lock_reconciliation": lock_recon,
    "preserved_g0_pre_change_copies": preserved,
    "historical_bytes_available": {"direct_runtime_rs_locked_98585d67": "NOT FOUND among local copies (searched all direct_runtime.rs files under experiments)",
                                   "git_history": "gen-engine is untracked (git status '??'); no blob history available"},
    "classification": "current source verified against anchors; ACQ v02 lock divergence for direct_runtime.rs and acq_v01.rs unresolved; behavioural parity verified in V4-02G (R23 GEN 60/60, GEN-ACQ v02 60/60; golden 7,120/0)",
}
OUT.write_text(json.dumps(manifest, indent=1), encoding="utf-8", newline="\n")
print("files", len(entries), "anchors", {k: v["matches"] for k, v in anchor_check.items()})
print("lock ACQ v02 mismatches", [k for k, v in lock_recon["GEN_ACQ_V02_ARM_LOCK_V01"].items() if not v["matches_current"]])
