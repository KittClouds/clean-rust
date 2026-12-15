"""Freeze the confirmation inputs: the contract, every source file, lockfiles and built binaries (SHA-256)."""
import hashlib, json, sys, time
from pathlib import Path
camp = Path.cwd()
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
files = sorted([p for d in ["native/src", "native/tests", "native-fb/src"] for p in (camp / d).rglob("*.rs")])
files += [camp / p for p in ["native/Cargo.toml", "native/Cargo.lock", "native-fb/Cargo.toml", "native-fb/Cargo.lock", "docs/CONFIRMATION-CONTRACT.md", "scripts/confirm_verdict.py"]]
bins = sorted((camp / "native/target-b/release").glob("p_*.exe"))
out = {"frozen_at_local": time.strftime("%Y-%m-%d %H:%M:%S"), "contract_sha256": sha(camp / "docs/CONFIRMATION-CONTRACT.md"),
       "sources": {p.relative_to(camp).as_posix(): sha(p) for p in files}, "binaries": {p.name: sha(p) for p in bins}}
(camp / "receipts").mkdir(exist_ok=True)
(camp / "receipts/CONFIRMATION-FREEZE.json").write_text(json.dumps(out, indent=1), encoding="utf-8", newline="\n")
print(out["contract_sha256"], len(out["sources"]), "sources", len(out["binaries"]), "binaries")
