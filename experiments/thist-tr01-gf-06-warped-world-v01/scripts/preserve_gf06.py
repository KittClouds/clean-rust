"""Preserve the GF06 campaign on an isolated local branch, in two commits.  Nothing is pushed or merged.

  science  : write custody, resource and isolation receipts and the preservation manifest; commit the campaign
             folder on top of the base (commit 1); verify every committed blob against the manifest.
  receipts : after registration, commit the registration and preservation receipts and the handoff (commit 2).

Both commits use a temporary Git index.  The main index, HEAD and working tree are not written by this script.
Another session shares this checkout, so their state is recorded before and after rather than assumed frozen.

usage: python -I -B scripts/preserve_gf06.py science|receipts <repo-root> <scratch-dir>
"""
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

STAGE, REPO, SCRATCH = sys.argv[1], Path(sys.argv[2]).resolve(), Path(sys.argv[3]).resolve()
CAMP_REL = "experiments/thist-tr01-gf-06-warped-world-v01"
CAMP = REPO / CAMP_REL
BASE = "5c83f92993ee480052860ca4d797fca5eb83352a"
BRANCH = "thist-tr01-gf06-snapshot-2026-12-13"
ATTR = "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
ENV = {"GIT_INDEX_FILE": str(SCRATCH / f"gf06-index-{STAGE}")}
CAMPAIGN_ID = "thist-tr01-gf-06-warped-world-v01"
RECORDS = [("development-a001", "R05-A to E development runs (experimental run)"),
           ("lagging-immunity-a002", "engines accepted stale rankings for lagging readers (experimental run, failed)"),
           ("zero-anchors-a003", "real-tree run fed undefined angles (experimental run, failed)"),
           ("lifecycle-weak-baseline-a004", "lifecycle run without the immunity control (experimental run, superseded)"),
           ("confirmation-a005", "preset criteria on fresh seeds (experimental run)"),
           ("reproduction-a006", "rebuild and rerun (experimental run)"),
           ("closeout-a007", "preservation and scientific closeout (not an experiment)")]


def git(*a, env=None, binary=False):
    e = dict(os.environ, **(env or {}))
    r = subprocess.run(["git", "-c", "core.autocrlf=false", "-c", "core.longpaths=true", "-C", str(REPO), *a],
                       capture_output=True, env=e)
    if r.returncode:
        raise SystemExit(f"git {a[0]} failed: {r.stderr.decode(errors='replace').strip()}")
    return r.stdout if binary else r.stdout.decode().strip()


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def write(rel, text):
    (CAMP / rel).parent.mkdir(parents=True, exist_ok=True)
    (CAMP / rel).write_text(text, encoding="utf-8", newline="\n")


def tool(*cmd):
    return subprocess.run(list(cmd), capture_output=True, text=True).stdout.strip()


def campaign_files():
    skip = ("native/target/", "native-tq4/target/", "__pycache__/")
    return sorted(p for p in CAMP.rglob("*") if p.is_file() and not any(s in p.relative_to(CAMP).as_posix() for s in skip))


def main_state():
    return {"head": git("rev-parse", "HEAD"), "head_ref": git("symbolic-ref", "-q", "HEAD"), "index_file_sha256": sha(REPO / ".git/index")}


def dependency(rel):
    """Bytes on disk of a path dependency against the blobs of the base commit."""
    listing = git("ls-tree", "-r", BASE, "--", rel).splitlines()
    mismatched = []
    for line in listing:
        meta, path = line.split("\t", 1)
        blob = git("cat-file", "blob", meta.split()[2], binary=True)
        disk = (REPO / path).read_bytes()
        if disk != blob and disk.replace(b"\r\n", b"\n") != blob:
            mismatched.append(path)
    return {"path": rel, "base_tree": git("rev-parse", f"{BASE}:{rel}"), "files": len(listing), "differ_from_base": mismatched}


def custody():
    data = Path("D:/thist-tr01-gf-06-data")
    pins = json.loads((data / "inheritance/pins.json").read_text(encoding="utf-8"))
    ok = sum(sha(data / "inheritance" / (r["local_id"] + ".md")) == r["payload_digest"] for r in pins)
    assert ok == len(pins), "inheritance pin mismatch"
    inputs = [(p, "inherited Notebook copy") for p in sorted((data / "inheritance").glob("*"))]
    inputs += [(p, "fixtures read by the Python reference") for p in sorted(data.glob("ref-*.json"))]
    gf02, gf01 = Path("D:/thist-tr01-gf-02-data"), Path("D:/thist-living-atlas-gf-01-v01-data")
    inputs += [(gf02 / "r01/h0scale-tree.json", "real tree (input)"), (gf02 / "r00/h0scale-hybrid-docs.f32", "real span anchors (input)"),
               (gf02 / "r00/h0scale-meta.json", "span radii (read while diagnosing)"),
               (gf01 / "queries.json", "title queries (dev and selection scored; held-out never scored)"),
               (gf01 / "queries.query-role.f32", "query vectors (input)")]
    for pat in ["foxglove-[A-H].vectors.npy", "foxglove-[A-H].identity.json", "library.*", "notebook.*"]:
        inputs += [(p, "corpus vectors and identities (input)") for p in sorted(gf01.glob(pat))]
    deps = [dependency("experiments/thist-tr01-gf-03-moving-forest-v01/native"),
            dependency("rust-native/phoenix-spikes/phoenix-turboquant")]
    write("manifests/EXTERNAL-DATA-CUSTODY.json", json.dumps({
        "custody": "local only; not in git; not in the Library; retained",
        "inheritance_pins": {"verified": ok, "total": len(pins), "records": pins},
        "predecessor": {"branch": "thist-tr01-gf05-snapshot-2026-12-13", "scientific_commit": "6fe464309c052201c6d6a8ed9eba28c23397c743",
                        "tip_and_base_of_this_branch": BASE},
        "archives_not_present": [{"name": f"thist_r05_pass_{n}.zip", "sha256_prefix": h} for n, h in
                                 (("i", "5c1cee89"), ("ii", "a7d93cc9"), ("iii", "027c5d2f"))],
        "archive_status": "not found; not admitted; not verified; results are reconstructions from the written mathematics",
        "archive_search": ["Downloads, Desktop and Documents", "user profile and D: (depth 3)"],
        "path_dependencies": deps,
        "files": [{"path": p.as_posix(), "bytes": p.stat().st_size, "sha256": sha(p), "role": role} for p, role in inputs]}, indent=1))
    write("receipts/RESOURCE-RECEIPTS.json", json.dumps({
        "rustc": tool("rustc", "--version"), "cargo": tool("cargo", "--version"), "python": sys.version.split()[0],
        "processor": os.environ.get("PROCESSOR_IDENTIFIER"), "logical_processors": os.cpu_count(),
        "build_jobs": 3, "gpu_used": False, "network_used_by_experiments": False,
        "concurrent_load": "another laboratory's single-threaded run (grimoire-forge) was active during lifecycle timing; see results/r05d-load.txt",
        "lockfiles": {p: sha(CAMP / p) for p in ["native/Cargo.lock", "native-tq4/Cargo.lock"]},
        "reproduction": "results/reproduction.json"}, indent=1))


def science():
    before = main_state()
    custody()
    write("receipts/ISOLATION-AND-BASE-RECEIPT.md", f"""# Isolation and base receipt · {BRANCH}

- Base commit: `{BASE}`, the GF05 preservation tip. It carries the GF03 crate and the Phoenix TurboQuant crate that
  this campaign uses by path, unmodified. It is not the checkout HEAD; the checkout is on another line of work
  (`{before['head_ref']}` at `{before['head']}` at preservation time), shared with another session.
- Branch `{BRANCH}`: created with `update-ref` at commit 1 (scientific). Commit 2 (receipts) follows it.
- Method: temporary Git index read from the base; only `{CAMP_REL}/` added. This campaign wrote neither the main
  index nor HEAD; digests before and after are in `receipts/PRESERVATION-COMMIT.json`.
- Excluded: build targets and `__pycache__/`; D: data (custody manifest only).
- No remote push, no merge, no production change, no held-out or protected evaluation data scored.
""")
    write("receipts/REGISTRATION-CROSSWALK.md", f"""# Registration crosswalk · {CAMP_REL}

Each row is a Notebook record with a Library registration. Revisions, digests and Library records are in
`receipts/REGISTRATION-GF06.json`, written after registration and carried in commit 2. This file and the
preservation manifest do not contain those identifiers, so neither depends on the other.

| local_id | what it is |
|---|---|
""" + "".join(f"| `research-run-{CAMPAIGN_ID}-{slug}` | {what} |\n" for slug, what in RECORDS))
    skip = {"manifests/PRESERVATION-MANIFEST.json", "receipts/PRESERVATION-COMMIT.json", "receipts/REGISTRATION-GF06.json"}
    man = [{"path": p.relative_to(REPO).as_posix(), "bytes": p.stat().st_size, "sha256": sha(p)}
           for p in campaign_files() if p.relative_to(CAMP).as_posix() not in skip]
    write("manifests/PRESERVATION-MANIFEST.json", json.dumps({"base_commit": BASE, "branch": BRANCH, "scope": CAMP_REL + "/",
                                                             "excludes": sorted(skip), "file_count": len(man), "files": man}, indent=1))
    Path(ENV["GIT_INDEX_FILE"]).unlink(missing_ok=True)
    git("read-tree", BASE, env=ENV)
    git("add", "-f", "--", *[m["path"] for m in man], CAMP_REL + "/manifests/PRESERVATION-MANIFEST.json", env=ENV)
    changes = git("diff", "--cached", "--name-status", BASE, env=ENV).splitlines()
    assert changes and all(c.startswith(f"A\t{CAMP_REL}/") for c in changes), "scope: additions under the campaign only"
    staged = {c.split("\t", 1)[1] for c in changes}
    expected = {m["path"] for m in man} | {CAMP_REL + "/manifests/PRESERVATION-MANIFEST.json"}
    assert staged == expected, ("staged set differs from manifest", staged ^ expected)
    tree = git("write-tree", env=ENV)
    msg = (f"THIST TR01 GF06 scientific commit: The Warped World (isolated, local only)\n\n"
           f"Base {BASE} (GF05 preservation tip). {len(changes)} files added under {CAMP_REL}/. "
           f"Qualification HOLD, proposed evidence, AI-only review, no promotion.\n\n{ATTR}\n")
    (SCRATCH / "gf06-msg-1.txt").write_text(msg, encoding="utf-8", newline="\n")
    commit = git("commit-tree", tree, "-p", BASE, "-F", str(SCRATCH / "gf06-msg-1.txt"), env=ENV)
    for m in man:
        blob = git("cat-file", "blob", f"{commit}:{m['path']}", binary=True)
        assert hashlib.sha256(blob).hexdigest() == m["sha256"], ("blob differs from manifest", m["path"])
    git("update-ref", f"refs/heads/{BRANCH}", commit, "0" * 40)
    after = main_state()
    write("receipts/PRESERVATION-COMMIT.json", json.dumps({
        "branch": BRANCH, "base_commit": BASE, "scientific_commit": commit, "scientific_tree": tree, "added_files": len(changes),
        "manifest_sha256": sha(CAMP / "manifests/PRESERVATION-MANIFEST.json"), "blobs_verified_against_manifest": len(man),
        "main_checkout_before": before, "main_checkout_after": after, "main_checkout_unchanged": before == after,
        "pushed": False, "merged": False}, indent=1))
    for k in ("scientific_commit", "tree"):
        print(k, commit if k == "scientific_commit" else tree)
    print("added_files", len(changes), "main_unchanged", before == after)
    print("manifest_sha256", sha(CAMP / "manifests/PRESERVATION-MANIFEST.json"))


def receipts():
    before = main_state()
    tip = git("rev-parse", f"refs/heads/{BRANCH}")
    Path(ENV["GIT_INDEX_FILE"]).unlink(missing_ok=True)
    git("read-tree", tip, env=ENV)
    allowed = [f"{CAMP_REL}/{n}" for n in ("receipts/REGISTRATION-GF06.json", "receipts/PRESERVATION-COMMIT.json",
                                          "deliverables/TR01-GF06-SCIENTIFIC-HANDOFF-V01.md",
                                          "scripts/register_gf06.py", "scripts/wb.py", "scripts/preserve_gf06.py")]
    git("add", "-f", "--", *allowed, env=ENV)
    names = {c.split("\t", 1)[1] for c in git("diff", "--cached", "--name-status", tip, env=ENV).splitlines()}
    assert names == set(allowed), ("unexpected change set", names)
    tree = git("write-tree", env=ENV)
    msg = (f"THIST TR01 GF06 receipts: registration, preservation receipt and terminal handoff\n\n"
           f"On {tip}. Metadata-only registration in ORRAENIX Workbench R02; AI-only exploratory evidence; HOLD.\n\n{ATTR}\n")
    (SCRATCH / "gf06-msg-2.txt").write_text(msg, encoding="utf-8", newline="\n")
    commit = git("commit-tree", tree, "-p", tip, "-F", str(SCRATCH / "gf06-msg-2.txt"), env=ENV)
    git("update-ref", f"refs/heads/{BRANCH}", commit, tip)
    print("receipts_commit", commit)
    print("receipts_tree", tree)
    print("changed", sorted(names), "main_unchanged", before == main_state())


if __name__ == "__main__":
    science() if STAGE == "science" else receipts()
