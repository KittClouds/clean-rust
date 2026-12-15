"""Source and build identity for a Rust tree: sha256 of src, tests, examples, bin, Cargo.toml, Cargo.lock.

Usage: python -I tree_identity.py <tree_root> [<tree_root2> ...]
Prints JSON: per-tree file list with hashes and an aggregate digest.
"""
import hashlib
import json
import os
import sys


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def tree(base):
    out = []
    for sub in ["src", "tests", "examples", "bin"]:
        top = os.path.join(base, sub)
        if not os.path.isdir(top):
            continue
        for dp, _dn, fn in os.walk(top):
            for name in fn:
                p = os.path.join(dp, name)
                out.append((os.path.relpath(p, base).replace("\\", "/"), sha256_file(p)))
    for name in ["Cargo.toml", "Cargo.lock"]:
        p = os.path.join(base, name)
        if os.path.isfile(p):
            out.append((name, sha256_file(p)))
    return sorted(out)


def main():
    result = {}
    for root in sys.argv[1:]:
        files = tree(root)
        agg = hashlib.sha256("\n".join(f"{n} {h}" for n, h in files).encode()).hexdigest()
        result[root] = {"file_count": len(files), "aggregate_sha256": agg, "files": dict(files)}
    print(json.dumps(result, indent=1, sort_keys=True))


if __name__ == "__main__":
    main()
