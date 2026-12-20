"""Preserve the GF03 campaign on an isolated local branch, in two commits. Nothing is pushed or merged.

  stage "science"  : write custody, isolation, corrections and crosswalk receipts and the preservation manifest;
                     commit the campaign folder on top of the scientific base (commit 1).
  stage "receipts" : after registration, commit the registration receipt, the preservation receipt and the
                     regenerated terminal handoff on top of commit 1 (commit 2).

Both commits use a temporary Git index (GIT_INDEX_FILE), so the main index, HEAD and the checkout's working
tree (including unrelated rust-native changes) are never modified.

usage: python -I -B scripts/preserve_gf03.py science|receipts <repo-root> <scratch-dir>
"""
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

STAGE, REPO, SCRATCH = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
CAMP_REL = "experiments/thist-tr01-gf-03-moving-forest-v01"
CAMP = REPO / CAMP_REL
BASE = "f307b8d4e780568a1b9c48a97723da12ff8633cf"
BRANCH = "thist-tr01-gf03-snapshot-2026-12-13"
ATTR = "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>"
TMP_INDEX = str(SCRATCH / f"gf03-index-{STAGE}")
ENV = {"GIT_INDEX_FILE": TMP_INDEX}


def git(*a, env=None, check=True):
    e = dict(os.environ, **(env or {}))
    r = subprocess.run(["git", "-C", str(REPO), *a], capture_output=True, text=True, env=e)
    if check and r.returncode:
        raise SystemExit(f"git {a[0]} failed: {r.stderr.strip()}")
    return r.stdout.strip()


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def write(rel, text):
    (CAMP / rel).parent.mkdir(parents=True, exist_ok=True)
    (CAMP / rel).write_text(text, encoding="utf-8", newline="\n")


def science():
    # ---- external custody (read-only inputs; not in git) ----
    gf02 = Path("D:/thist-tr01-gf-02-data")
    gf03 = Path("D:/thist-tr01-gf-03-data")
    used = [gf02 / "r01/h0-tree.json", gf02 / "r01/h0scale-tree.json"]
    inh = sorted((gf03 / "inheritance").glob("*"))
    entries = []
    for p in used + inh:
        entries.append({"path": str(p).replace("\\", "/"), "bytes": p.stat().st_size, "sha256": sha(p),
                        "role": "input read by the GF03 reproduction" if p in used else "inherited Notebook copy (pins.json verified)"})
    pins = json.loads((gf03 / "inheritance/pins.json").read_text(encoding="utf-8"))
    pinned_ok = all(sha(gf03 / "inheritance" / (r["local_id"] + ".md")) == r["payload_digest"] for r in pins)
    write("manifests/EXTERNAL-DATA-CUSTODY.json", json.dumps({
        "custody": "local only; not in git; not in the Library; retained",
        "inputs_used_by_reproduction": [str(p).replace("\\", "/") for p in used],
        "inheritance_pins_verified_7_of_7": pinned_ok,
        "archive_not_present": {"name": "thist_r02_reference.zip", "expected_sha256": "ae8620e34368d01293f57c7a597abcd230841d07e7693348bea4af17c256156f",
                                "status": "not present on this machine; not admitted; digest not verified",
                                "searched": ["user profile", "Downloads", "Desktop", "top level of D:", "campaign tree"]},
        "files": entries, "file_count": len(entries)}, indent=1))

    write("receipts/ISOLATION-AND-BASE-RECEIPT.md", f"""# Isolation and base receipt · {BRANCH}

- Scientific base commit: `{BASE}` (checkout HEAD; the campaign is untracked in the checkout and was written after this commit).
- Branch `{BRANCH}`: created with `update-ref` at commit 1 (scientific), whose parent is the base. Commit 2 (receipts) follows it. Identifiers are in `receipts/PRESERVATION-COMMIT.json` (written after commit 1 and carried in commit 2).
- Method: temporary Git index at `GIT_INDEX_FILE` read from the base; only `{CAMP_REL}/` staged. The main index, HEAD and the working tree were not written.
- Unrelated changes preserved: the checkout's other modified and untracked files (including `rust-native/`) are not in either commit.
- Excluded: build output (cargo target directory is in the scratchpad, outside the repository); D: data (custody manifest only); credentials (scan found none); files over 1 MB (none).
- No remote push, no merge, no production change, no protected evaluation data used.
""")

    write("receipts/CORRECTIONS-APPEND-ONLY.md", """# Corrections (append-only)

The checkpoint a001 outputs are superseded by a002; they are kept, not overwritten. The following corrections are recorded in `ledger/ATTEMPT-LEDGER.md` and in the deliverables:

1. The checkpoint's claim that all sampled GF02 edges were reflections is replaced by the exhaustive census: 6,637 O+ reflections and 1,850 SO+ edges (the direction-e1 edges).
2. The checkpoint's TC family used a non-orthogonal rotation; the corrected family is in `results/fixtures-v2.json`.
3. The naive two-precision adaptive rule is unsound (silent wrong results); the conditioning-aware rule replaces it for the study. The naive rule is kept as a control.
4. The scaled norm silently returned zero on NaN (`f64::max`); fixed and tested (a09).
5. The tree constructor panicked on an out-of-range parent; fixed (a01).
6. The interval rapidity merge never fired; replaced by an exact parallel test.
7. The mutation rollback test did not inject a failure; corrected.
8. The rapidity cancellation tolerance was relaxed from 1e-15 to 1e-13 after a measured residual of 1.3e-15; the atlas criterion is unchanged.
9. The checkpoint's test count (36) is superseded by the final count (52).
""")

    write("receipts/REGISTRATION-CROSSWALK.md", f"""# Registration crosswalk · {CAMP_REL}

| role | local_id | attempt | status |
|---|---|---|---|
| checkpoint experimental run | `research-run-{CAMP_REL.split('/')[-1]}-checkpoint-a001` | a001 | superseded |
| continuation experimental run | `research-run-{CAMP_REL.split('/')[-1]}-continuation-a002` | a002 | completed |
| closeout record (not an experiment) | `research-run-{CAMP_REL.split('/')[-1]}-closeout-a003` | a003 | completed |

Revisions, payload digests and Library records are in `receipts/REGISTRATION-GF03.json`, written after registration and carried in commit 2. Library registrations are metadata only; review is AI-only; qualification HOLD; authority proposed.
""")

    # ---- preservation manifest over every campaign file present before commit 1 ----
    files = sorted(p for p in CAMP.rglob("*") if p.is_file())
    man = [{"path": p.relative_to(REPO).as_posix(), "bytes": p.stat().st_size, "sha256": sha(p)} for p in files]
    write("manifests/PRESERVATION-MANIFEST.json", json.dumps({"base_commit": BASE, "branch": BRANCH, "scope": CAMP_REL + "/",
                                                             "file_count": len(man), "files": man}, indent=1))

    # ---- commit 1 through the temporary index ----
    Path(TMP_INDEX).unlink(missing_ok=True)
    git("read-tree", BASE, env=ENV)
    git("add", "--", CAMP_REL, env=ENV)
    changes = git("diff", "--cached", "--name-status", BASE, env=ENV).splitlines()
    assert changes and all(c.startswith("A\t") for c in changes), "only additions expected"
    assert all(c.split("\t", 1)[1].startswith(CAMP_REL + "/") for c in changes), "scope leak"
    tree = git("write-tree", env=ENV)
    msg = (f"THIST TR01 GF03 scientific commit: The Moving Forest (isolated, local only)\n\n"
           f"Base {BASE}. {len(changes)} files added under {CAMP_REL}/. Qualification HOLD, proposed evidence, "
           f"no promotion. Experimental attempts a001 (superseded) and a002 (completed); closeout a003.\n\n{ATTR}\n")
    (SCRATCH / "gf03-msg-1.txt").write_text(msg, encoding="utf-8")
    commit = git("commit-tree", tree, "-p", BASE, "-F", str(SCRATCH / "gf03-msg-1.txt"), env=ENV)
    git("update-ref", f"refs/heads/{BRANCH}", commit, "0" * 40)
    write("receipts/PRESERVATION-COMMIT.json", json.dumps({
        "branch": BRANCH, "base_commit": BASE, "scientific_commit": commit, "scientific_tree": tree,
        "added_files": len(changes), "manifest_sha256": sha(CAMP / "manifests/PRESERVATION-MANIFEST.json"),
        "pushed": False, "merged": False}, indent=1))
    print("scientific_commit", commit)
    print("scientific_tree", tree)
    print("added_files", len(changes))
    print("manifest_sha256", sha(CAMP / "manifests/PRESERVATION-MANIFEST.json"))


def receipts():
    pre = json.loads((CAMP / "receipts/PRESERVATION-COMMIT.json").read_text(encoding="utf-8"))
    c1 = git("rev-parse", f"refs/heads/{BRANCH}")  # current tip: the parent of this receipts commit
    Path(TMP_INDEX).unlink(missing_ok=True)
    git("read-tree", c1, env=ENV)
    git("add", "--", CAMP_REL, env=ENV)
    changes = git("diff", "--cached", "--name-status", c1, env=ENV).splitlines()
    allowed = {f"{CAMP_REL}/receipts/REGISTRATION-GF03.json", f"{CAMP_REL}/receipts/PRESERVATION-COMMIT.json",
               f"{CAMP_REL}/deliverables/TR01-GF03-SCIENTIFIC-HANDOFF-V01.md", f"{CAMP_REL}/receipts/CLAIM-RECONCILIATION.json",
               f"{CAMP_REL}/receipts/BASE-CLARIFICATION.md",
               f"{CAMP_REL}/scripts/build_deliverables.py", f"{CAMP_REL}/scripts/preserve_gf03.py"}
    names = {c.split("\t", 1)[1] for c in changes}
    assert names <= allowed, ("unexpected change", names - allowed)
    if not changes:
        raise SystemExit("nothing new to commit in the receipts stage")
    tree = git("write-tree", env=ENV)
    msg = (f"THIST TR01 GF03 receipts: registration receipt, preservation receipt, base clarification and terminal handoff\n\n"
           f"On {c1}. Registration of a001, a002 and closeout a003 in ORRAENIX Workbench R02 (metadata only; "
           f"AI-only exploratory evidence; HOLD). No promotion.\n\n{ATTR}\n")
    (SCRATCH / "gf03-msg-2.txt").write_text(msg, encoding="utf-8")
    commit2 = git("commit-tree", tree, "-p", c1, "-F", str(SCRATCH / "gf03-msg-2.txt"), env=ENV)
    git("update-ref", f"refs/heads/{BRANCH}", commit2, c1)
    print("receipts_commit", commit2)
    print("receipts_tree", tree)
    print("changed", sorted(names))


if __name__ == "__main__":
    science() if STAGE == "science" else receipts()
