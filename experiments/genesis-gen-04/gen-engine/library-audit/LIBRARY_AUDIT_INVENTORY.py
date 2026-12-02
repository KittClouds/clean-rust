"""Library registration audit for the Gate 4 V02, G0, GEN-P1, GEN-V4 program.

Builds the in-scope file inventory (repo-relative path, SHA-256, bytes), classifies each file against
the Library search export, and writes plan files. Reads files; stores hashes and paths only.
Usage: python -I LIBRARY_AUDIT_INVENTORY.py <library_search_export.json>
"""
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(r"C:\code land\clean-rust")
EXP = ROOT / "experiments" / "genesis-gen-04"
HERE = Path(__file__).resolve().parent

SCOPE = [
    ("gate4-v02", EXP / "gen-engine" / "gate4-v02"),
    ("gen-p1-diag-00", EXP / "gen-engine" / "gen-p1-diag-00"),
    ("gen-p1-diag-00b", EXP / "gen-engine" / "gen-p1-diag-00b"),
    ("gen-v4-02d", EXP / "gen-engine" / "gen-v4-02d"),
    ("gen-v4-01a", EXP / "gen-engine" / "gen-v4-01a"),
    ("gen-v4-04ac", EXP / "gen-engine" / "gen-v4-04ac"),
    ("gen-engine-v4-instr-src", EXP / "gen-engine-v4-instr" / "src"),
    ("gen-engine-v4-instr-cargo", EXP / "gen-engine-v4-instr" / "Cargo.toml"),
    ("gen-engine-p1b-instr-changed", EXP / "gen-engine-p1b-instr" / "src"),
]
MEDIA = {".json": "application/json", ".md": "text/markdown", ".py": "text/x-python",
         ".rs": "text/x-rust", ".diff": "text/x-diff", ".txt": "text/plain", ".csv": "text/csv",
         ".toml": "application/toml"}
SKIP_DIRS = {"__pycache__", "target"}
P1B_CHANGED = {"bin/p1b_replay.rs", "direct_runtime.rs", "pipeline.rs"}


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def files_under(base):
    if base.is_file():
        return [base]
    out = []
    for p in base.rglob("*"):
        if p.is_file() and not (set(p.relative_to(base).parts) & SKIP_DIRS):
            out.append(p)
    return out


def main():
    export = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    nodes = export["nodes"]
    by_path = {}
    for n in nodes:
        m = n.get("metadata") or {}
        path = (m.get("path") or "").replace("\\", "/")
        src = (n.get("source_uri") or "")
        if src.startswith("repo:"):
            path = path or src[len("repo:"):]
        if path:
            by_path.setdefault(path, []).append({"key": n["key"], "sha": n.get("evidence_sha256"),
                                                  "active": n.get("active")})
    inventory = []
    for campaign, base in SCOPE:
        if not base.exists():
            continue
        for p in sorted(files_under(base)):
            rel = str(p.relative_to(ROOT)).replace("\\", "/")
            if campaign == "gen-engine-p1b-instr-changed":
                inner = str(p.relative_to(EXP / "gen-engine-p1b-instr" / "src")).replace("\\", "/")
                if inner not in P1B_CHANGED and inner != "bin/p1b_replay.rs":
                    continue
            if campaign == "gen-engine-v4-instr-src" and p.suffix not in (".rs",):
                continue
            inventory.append({"campaign": campaign, "path": rel, "sha256": sha(p), "bytes": p.stat().st_size,
                              "media_type": MEDIA.get(p.suffix, "application/octet-stream")})
    status = {"OK": [], "CHANGED": [], "MISSING": []}
    for item in inventory:
        regs = by_path.get(item["path"], [])
        if any(r["sha"] == item["sha256"] for r in regs):
            status["OK"].append(item)
        elif regs:
            item["previous"] = [r["key"] for r in regs]
            status["CHANGED"].append(item)
        else:
            status["MISSING"].append(item)
    (HERE / "LIBRARY_AUDIT_INVENTORY_V01.json").write_text(json.dumps({
        "schema": "genesis.library_audit.inventory/v1", "scope": [c for c, _ in SCOPE],
        "counts": {k: len(v) for k, v in status.items()}, "items": status}, indent=1), encoding="utf-8", newline="\n")
    print(json.dumps({k: len(v) for k, v in status.items()}))
    by_c = {}
    for k, v in status.items():
        for item in v:
            by_c.setdefault(item["campaign"], {}).setdefault(k, 0)
            by_c[item["campaign"]][k] += 1
    print(json.dumps(by_c, indent=1))


if __name__ == "__main__":
    main()
