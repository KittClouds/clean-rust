"""Verify Library registrations: every in-scope file must have a node whose path and evidence hash
match the file on disk. Usage: python -I LIBRARY_AUDIT_VERIFY.py <search_export.json> <inventory.json>"""
import json
import sys
from pathlib import Path


def norm(p):
    return (p or "").replace(chr(92), "/")


def main():
    export = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    inv = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))["items"]
    by_path = {}
    for n in export["nodes"]:
        m = n.get("metadata") or {}
        path = norm(m.get("path"))
        if not path and str(n.get("source_uri") or "").startswith("repo:"):
            path = norm(n["source_uri"][5:])
        if path:
            by_path.setdefault(path, []).append(n.get("evidence_sha256"))
    ok, mismatch, missing = 0, [], []
    for it in inv["MISSING"] + inv["CHANGED"] + inv["OK"]:
        shas = by_path.get(it["path"], [])
        if it["sha256"] in shas:
            ok += 1
        elif shas:
            mismatch.append({"path": it["path"], "registered": shas, "file": it["sha256"]})
        else:
            missing.append(it["path"])
    print(json.dumps({"nodes": len(export["nodes"]), "verified": ok, "hash_mismatch": len(mismatch),
                      "missing": len(missing)}, indent=1))
    for m in mismatch[:10]:
        print("MISMATCH", m)
    for p in missing[:20]:
        print("MISSING", p)


if __name__ == "__main__":
    main()
