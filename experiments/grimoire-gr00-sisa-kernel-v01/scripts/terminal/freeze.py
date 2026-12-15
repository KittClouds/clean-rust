#!/usr/bin/env python3
"""Write or verify the terminal freeze record. Usage: python -I freeze.py make|verify <rust-exe>"""
import hashlib, json, pathlib, sys

root = pathlib.Path(__file__).resolve().parents[2]
files = sorted(p.relative_to(root).as_posix() for p in (root / "workspace").rglob("*")
               if p.is_file() and "target" not in p.parts)
files += ["reference/gr00_v03_reference.py", "reference/chatgpt-r3/gr00_reference.py",
          "scripts/terminal/terminal_gen.py", "scripts/terminal/terminal_run.py", "GR00-TERMINAL-CONTRACT.md",
          "GR00-OWNER-DECISION-RECORD-2026-12-08-C.md", "receipts/DEFECT-INJECTION-RECEIPT-V06.json"]
sha = lambda p: hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()
now = {"schema": "grimoire.gr00.terminal-freeze.v1", "files": {f: sha(root / f) for f in files},
       "rust_runner_sha256": sha(sys.argv[2])}
out = root / "manifests/terminal/GR00-TERMINAL-FREEZE.json"
if sys.argv[1] == "make":
    assert not out.exists(), "freeze record already exists"
    out.write_bytes((json.dumps(now, indent=1) + "\n").encode())
    print("frozen", len(files), "files")
else:
    old = json.loads(out.read_text(encoding="utf8"))
    changed = sorted(k for k in set(old["files"]) | set(now["files"]) if old["files"].get(k) != now["files"].get(k))
    print("changed:", changed, "runner_same:", old["rust_runner_sha256"] == now["rust_runner_sha256"])
    sys.exit(1 if changed or old["rust_runner_sha256"] != now["rust_runner_sha256"] else 0)
