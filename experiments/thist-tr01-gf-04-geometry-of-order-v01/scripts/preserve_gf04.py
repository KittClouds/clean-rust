"""Preserve the GF04 campaign on an isolated local branch, in two commits. Nothing is pushed or merged.

  stage "science"  : write custody and isolation receipts and the preservation manifest; commit the campaign folder
                     on top of the base (commit 1); verify every committed blob against the manifest.
  stage "receipts" : after registration, commit the registration receipt, the preservation receipt and the
                     regenerated handoff and crosswalk on top of commit 1 (commit 2).

Both commits use a temporary Git index (GIT_INDEX_FILE). The main index, HEAD and the checkout's working tree are
not written; the receipt records the main index file digest and HEAD before and after.

usage: python -I -B scripts/preserve_gf04.py science|receipts <repo-root> <scratch-dir>
"""
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

STAGE, REPO, SCRATCH = sys.argv[1], Path(sys.argv[2]).resolve(), Path(sys.argv[3]).resolve()
CAMP_REL = "experiments/thist-tr01-gf-04-geometry-of-order-v01"
CAMP = REPO / CAMP_REL
BASE = "7b32ffaf2a1f4b73612ce3d47bede4f7bf69955f"
BRANCH = "thist-tr01-gf04-snapshot-2026-12-13"
ATTR = "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
ENV = {"GIT_INDEX_FILE": str(SCRATCH / f"gf04-index-{STAGE}")}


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


def campaign_files():
    skip = ("native/target/", "__pycache__/")
    return sorted(p for p in CAMP.rglob("*") if p.is_file() and not any(s in p.relative_to(CAMP).as_posix() for s in skip))


def main_state():
    return {"head": git("rev-parse", "HEAD"), "head_ref": git("symbolic-ref", "-q", "HEAD"), "index_file_sha256": sha(REPO / ".git/index")}


def custody():
    gf02 = Path("D:/thist-tr01-gf-02-data/r01")
    gf04 = Path("D:/thist-tr01-gf-04-data")
    inputs = [gf02 / "h0-tree.json", gf02 / "h0scale-tree.json"]
    inh = sorted((gf04 / "inheritance").glob("*"))
    legacy = sorted((gf04 / "legacy").glob("*"))
    pins = json.loads((gf04 / "inheritance/pins.json").read_text(encoding="utf-8"))
    ok = sum(sha(gf04 / "inheritance" / (r["local_id"] + ".md")) == r["payload_digest"] for r in pins)
    assert ok == len(pins), "inheritance pin mismatch"
    entries = [{"path": p.as_posix(), "bytes": p.stat().st_size, "sha256": sha(p), "role": role}
               for group, role in ((inputs, "input read by the reproduction"), (inh, "inherited Notebook copy"),
                                   (legacy, "legacy source extracted from aeb19021 for reading")) for p in group]
    write("manifests/EXTERNAL-DATA-CUSTODY.json", json.dumps({
        "custody": "local only; not in git; not in the Library; retained",
        "inheritance_pins": {"verified": ok, "total": len(pins), "records": pins},
        "predecessor": {"branch": "thist-tr01-gf03-snapshot-2026-12-13", "scientific_commit": "33b8aa3b87e9a2f425cf2f5756126c133f95ad3a",
                        "tip_and_base_of_this_branch": BASE,
                        "preservation_manifest_sha256_as_stated_in_the_order": "68a576981c693bebb8d649f48bde3b416b7052b55d2247b35d2c72f018fa0a55"},
        "archive_not_present": {"name": "thist_r03_order_reference.zip", "expected_sha256": "44d0753cbaf81ff1214fb6e02ca6538a0bfc25a03d6a6c61f6e82b23507cfcd2",
                                "status": "not found; not admitted; digest not verified; fixtures are reconstructions",
                                "searched": ["user profile (depth 4)", "Downloads", "Desktop", "Documents", "Temp", "D: (depth 2)"]},
        "local_only_build_dependencies": ["rustc 1.96.0", "cargo registry crates (offline)", "Python 3.13 with mpmath"],
        "regenerable_not_retained_as_custody": ["D:/thist-tr01-gf-04-data/repro", CAMP_REL + "/native/target"],
        "files": entries}, indent=1))


def science():
    before = main_state()
    custody()
    write("receipts/ISOLATION-AND-BASE-RECEIPT.md", f"""# Isolation and base receipt · {BRANCH}

- Base commit: `{BASE}`, the GF03 preservation tip. It carries the GF03 crate that this campaign depends on by path, unmodified. It is not the checkout HEAD; the checkout is on another line of work (`{before['head_ref']}` at `{before['head']}` at preservation time).
- Branch `{BRANCH}`: created with `update-ref` at commit 1 (scientific). Commit 2 (receipts) follows it.
- Method: temporary Git index read from the base; only `{CAMP_REL}/` added. The main index, HEAD and the working tree are not written; digests before and after are in `receipts/PRESERVATION-COMMIT.json`.
- Unrelated checkout changes are untouched and are not in either commit.
- Excluded: `native/target/` and `__pycache__/`; D: data (custody manifest only).
- No remote push, no merge, no production change, no protected evaluation data used.
""")
    write("receipts/REGISTRATION-CROSSWALK.md", f"""# Registration crosswalk · {CAMP_REL}

Each row is a Notebook record with a Library registration. Revisions, digests and Library records are in
`receipts/REGISTRATION-GF04.json`, written after registration and carried in commit 2. This file and the
preservation manifest do not contain those identifiers, so neither depends on the other.

| local_id | what it is |
|---|---|
""" + "".join(f"| `research-run-{CAMPAIGN_ID}-{slug}` | {what} |\n" for slug, what in RECORDS))
    files = campaign_files()
    skip = {"manifests/PRESERVATION-MANIFEST.json", "receipts/PRESERVATION-COMMIT.json", "receipts/REGISTRATION-GF04.json"}
    man = [{"path": p.relative_to(REPO).as_posix(), "bytes": p.stat().st_size, "sha256": sha(p)}
           for p in files if p.relative_to(CAMP).as_posix() not in skip]
    write("manifests/PRESERVATION-MANIFEST.json", json.dumps({"base_commit": BASE, "branch": BRANCH, "scope": CAMP_REL + "/",
                                                             "excludes": sorted(skip), "file_count": len(man), "files": man}, indent=1))
    Path(ENV["GIT_INDEX_FILE"]).unlink(missing_ok=True)
    git("read-tree", BASE, env=ENV)
    git("add", "--", CAMP_REL, env=ENV)
    changes = git("diff", "--cached", "--name-status", BASE, env=ENV).splitlines()
    assert changes and all(c.startswith(f"A\t{CAMP_REL}/") for c in changes), "scope: additions under the campaign only"
    staged = {c.split("\t", 1)[1] for c in changes}
    expected = {m["path"] for m in man} | {CAMP_REL + "/manifests/PRESERVATION-MANIFEST.json"}
    assert staged == expected, ("staged set differs from manifest", staged ^ expected)
    tree = git("write-tree", env=ENV)
    msg = (f"THIST TR01 GF04 scientific commit: The Geometry of Order (isolated, local only)\n\n"
           f"Base {BASE} (GF03 preservation tip). {len(changes)} files added under {CAMP_REL}/. "
           f"Qualification HOLD, proposed evidence, AI-only review, no promotion.\n\n{ATTR}\n")
    (SCRATCH / "gf04-msg-1.txt").write_text(msg, encoding="utf-8", newline="\n")
    commit = git("commit-tree", tree, "-p", BASE, "-F", str(SCRATCH / "gf04-msg-1.txt"), env=ENV)
    for m in man:
        blob = git("cat-file", "blob", f"{commit}:{m['path']}", binary=True)
        assert hashlib.sha256(blob).hexdigest() == m["sha256"], ("blob differs from manifest", m["path"])
    git("update-ref", f"refs/heads/{BRANCH}", commit, "0" * 40)
    after = main_state()
    assert before == after, ("main checkout state changed", before, after)
    write("receipts/PRESERVATION-COMMIT.json", json.dumps({
        "branch": BRANCH, "base_commit": BASE, "scientific_commit": commit, "scientific_tree": tree, "added_files": len(changes),
        "manifest_sha256": sha(CAMP / "manifests/PRESERVATION-MANIFEST.json"), "blobs_verified_against_manifest": len(man),
        "main_checkout_before": before, "main_checkout_after": after, "pushed": False, "merged": False}, indent=1))
    print("scientific_commit", commit)
    print("scientific_tree", tree)
    print("added_files", len(changes))
    print("manifest_sha256", sha(CAMP / "manifests/PRESERVATION-MANIFEST.json"))


def receipts():
    before = main_state()
    tip = git("rev-parse", f"refs/heads/{BRANCH}")
    Path(ENV["GIT_INDEX_FILE"]).unlink(missing_ok=True)
    git("read-tree", tip, env=ENV)
    git("add", "--", CAMP_REL, env=ENV)
    changes = git("diff", "--cached", "--name-status", tip, env=ENV).splitlines()
    allowed = {f"{CAMP_REL}/{n}" for n in ("receipts/REGISTRATION-GF04.json", "receipts/PRESERVATION-COMMIT.json",
                                           "deliverables/TR01-GF04-SCIENTIFIC-HANDOFF-V01.md",
                                           "scripts/build_deliverables.py", "scripts/preserve_gf04.py",
                                           "receipts/CORRECTIONS-APPEND-ONLY.md")}
    names = {c.split("\t", 1)[1] for c in changes}
    assert names and names <= allowed, ("unexpected change", names - allowed)
    tree = git("write-tree", env=ENV)
    msg = (f"THIST TR01 GF04 receipts: registration, preservation receipt and terminal handoff\n\n"
           f"On {tip}. Metadata-only registration in ORRAENIX Workbench R02; AI-only exploratory evidence; HOLD.\n\n{ATTR}\n")
    (SCRATCH / "gf04-msg-2.txt").write_text(msg, encoding="utf-8", newline="\n")
    commit = git("commit-tree", tree, "-p", tip, "-F", str(SCRATCH / "gf04-msg-2.txt"), env=ENV)
    git("update-ref", f"refs/heads/{BRANCH}", commit, tip)
    assert before == main_state(), "main checkout state changed"
    print("receipts_commit", commit)
    print("receipts_tree", tree)
    print("changed", sorted(names))


CAMPAIGN_ID = "thist-tr01-gf-04-geometry-of-order-v01"
RECORDS = [("development-a001", "development studies R03-A to E (experimental run)"),
           ("reproduction-a002", "first rebuild-and-rerun with the locked sources (experimental run)"),
           ("reproduction-a003", "repeat rebuild-and-rerun after regenerating stale outputs (experimental run)"),
           ("closeout-a004", "preservation and scientific closeout (not an experiment)")]

if __name__ == "__main__":
    science() if STAGE == "science" else receipts()
