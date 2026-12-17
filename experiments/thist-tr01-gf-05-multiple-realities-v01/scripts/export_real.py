"""Export three recorded relations of this repository at one pinned commit, read only, as edge lists.

usage: python -I -B export_real.py <repo-root> <commit> <out-dir>

lineage      git parent commits (edge parent -> child)
containment  git tree objects (edge tree -> entry object); identity is the object id, so shared content has many parents
dependency   Cargo path dependencies, normal and build (edge dependent -> dependency)

No author, message or other personal metadata is read.
"""
import hashlib
import json
import posixpath
import subprocess
import sys
import tomllib
from pathlib import Path

repo, commit, out = sys.argv[1], sys.argv[2], Path(sys.argv[3])
out.mkdir(parents=True, exist_ok=True)


def git(*args, data=None):
    return subprocess.run(["git", "-C", repo, "-c", "core.quotepath=false", *args], check=True, capture_output=True, input=data).stdout


def write(name, obj):
    text = json.dumps(obj, separators=(",", ":"), sort_keys=True)
    (out / name).write_text(text, encoding="utf-8", newline="\n")
    print(name, len(text), hashlib.sha256(text.encode()).hexdigest())


commit = git("rev-parse", commit).decode().strip()

# Lineage
lines = git("rev-list", "--parents", "--topo-order", "--reverse", commit).decode().split("\n")
ids, edges = {}, []
for line in filter(None, lines):
    parts = line.split()
    ids.setdefault(parts[0], len(ids))
    for p in parts[1:]:
        ids.setdefault(p, len(ids))
        edges.append([ids[p], ids[parts[0]]])
write("lineage.json", {"commit": commit, "n": len(ids), "edges": edges})

# Containment
root = git("rev-parse", commit + "^{tree}").decode().strip()
entries = git("ls-tree", "-r", "-t", "-z", "--full-tree", commit).split(b"\0")
ids, edges, sha_of_path, tracked = {root: 0}, set(), {"": root}, 0
blobs = {}
for e in filter(None, entries):
    meta, path = e.split(b"\t", 1)
    _mode, kind, sha = meta.decode().split()
    path = path.decode("utf-8", "surrogateescape")
    sha_of_path[path] = sha
    ids.setdefault(sha, len(ids))
    parent = sha_of_path[posixpath.dirname(path)]
    edges.add((ids[parent], ids[sha]))
    tracked += 1
    if kind == "blob" and posixpath.basename(path) == "Cargo.toml":
        blobs[posixpath.dirname(path)] = sha
# Two entries of one tree with the same object give one edge; count them so occurrences can be reconciled.
# A path is "shadowed" when it or a directory above it repeats an object already listed in the same directory.
duplicate_within_tree, shadowed_paths = 0, 0
seen_tree, shadowed = set(), set()
for path, sha in sha_of_path.items():
    if path:
        key = (posixpath.dirname(path), sha)
        repeat = key in seen_tree
        duplicate_within_tree += repeat
        seen_tree.add(key)
        if repeat or posixpath.dirname(path) in shadowed:
            shadowed.add(path)
            shadowed_paths += 1
write("containment.json", {"commit": commit, "n": len(ids), "edges": sorted(edges), "tracked_entries": tracked,
                           "same_object_twice_in_one_directory": duplicate_within_tree, "shadowed_paths": shadowed_paths})

# Dependency
manifests = {}
for d, sha in blobs.items():
    try:
        manifests[d] = tomllib.loads(git("cat-file", "blob", sha).decode("utf-8-sig"))
    except (tomllib.TOMLDecodeError, UnicodeDecodeError):
        manifests[d] = None
crates = sorted(d for d, m in manifests.items() if m and "package" in m)
index = {d: i for i, d in enumerate(crates)}


def workspace_of(d):
    while True:
        m = manifests.get(d)
        if m and "workspace" in m:
            return d, m["workspace"]
        if d == "":
            return None, {}
        d = posixpath.dirname(d)


edges, unresolved = set(), {"absolute_path": 0, "outside_repository": 0, "no_package_at_target": 0}
for d in crates:
    m = manifests[d]
    tables = [m.get("dependencies", {}), m.get("build-dependencies", {})]
    for t in m.get("target", {}).values():
        tables += [t.get("dependencies", {}), t.get("build-dependencies", {})]
    for table in tables:
        for name, spec in table.items():
            if not isinstance(spec, dict):
                continue
            base, path = d, spec.get("path")
            if spec.get("workspace"):
                base, ws = workspace_of(d)
                inherited = ws.get("dependencies", {}).get(name)
                path = inherited.get("path") if isinstance(inherited, dict) else None
            if path is None:
                continue
            if ":" in path or path.startswith("/"):
                unresolved["absolute_path"] += 1
                continue
            target = posixpath.normpath(posixpath.join(base, path.replace("\\", "/")))
            target = "" if target == "." else target
            if target in index:
                edges.add((index[d], index[target]))
            elif target.startswith(".."):
                unresolved["outside_repository"] += 1
            else:
                unresolved["no_package_at_target"] += 1


def dependency(name, keep):
    chosen = [d for d in crates if keep(d)]
    local = {d: i for i, d in enumerate(chosen)}
    kept = sorted((local[crates[a]], local[crates[b]]) for a, b in edges if crates[a] in local and crates[b] in local)
    contains = [[local[a], local[b]] for a in chosen for b in chosen if a != b and (a == "" or b.startswith(a + "/"))]
    write(name, {"commit": commit, "n": len(chosen), "edges": kept, "directory_contains": contains,
                 "unresolved_path_dependencies": unresolved, "unparsed_manifests": sum(1 for m in manifests.values() if m is None),
                 "edges_leaving_the_population": sum(1 for a, b in edges if crates[a] in local and crates[b] not in local)})


dependency("dependency.json", lambda d: True)
dependency("dependency_core.json", lambda d: not d.startswith("experiments/"))
