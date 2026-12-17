"""Preserve the GF07 campaign on an isolated local branch, in two commits.  Nothing is pushed or merged.

  science  : write custody, resource and isolation receipts and the preservation manifest; commit the campaign
             folder on top of the base (commit 1); verify every committed blob against the manifest.
  receipts : after registration, commit the registration and preservation receipts and the handoff (commit 2).

Both commits use a temporary Git index.  The main index, HEAD and working tree are not written by this script.
Another session shares this checkout, so their state is recorded before and after rather than assumed frozen.

usage: python -I -B scripts/preserve_gf07.py science|receipts <repo-root> <scratch-dir>
"""
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

STAGE, REPO, SCRATCH = sys.argv[1], Path(sys.argv[2]).resolve(), Path(sys.argv[3]).resolve()
CAMP_REL = "experiments/thist-tr01-gf-07-pathfinder-v01"
CAMP = REPO / CAMP_REL
BASE = "f0a3a27779a8801ceecf2e558d26d30c49c64903"
BRANCH = "thist-tr01-gf07-snapshot-2026-12-13"
ATTR = "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
ENV = {"GIT_INDEX_FILE": str(SCRATCH / f"gf07-index-{STAGE}")}
CAMPAIGN_ID = "thist-tr01-gf-07-pathfinder-v01"
RECORDS = [("development-a001", "S0 reconciliation and S2-1 to S2-5 development runs (experimental run)"),
           ("fb-bound-a002", "first First Breath audit: two interval violations and a live-payload mismatch (experimental run, failed)"),
           ("motion-slack-a003", "query-motion reuse with too small an angle slack (experimental run, failed)"),
           ("planner-probe-a004", "first planner, map-based probe and a 25 % cap (experimental run, superseded)"),
           ("companion-replay-a005", "replay of the Search Study II companion archive (experimental run)"),
           ("confirmation-a006", "preset criteria on fresh seeds (experimental run)"),
           ("reproduction-a007", "rebuild and rerun (experimental run)"),
           ("motion-followup-a008", "post-hoc query-motion decomposition after the confirmation (experimental run)"),
           ("closeout-a009", "preservation and scientific closeout (not an experiment)")]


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
    skip = ("native/target/", "native/target-b/", "native/target-native/", "native/target-repro/", "native-fb/target/", "native-fb/target-repro/", "__pycache__/")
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
    data = Path("D:/thist-tr01-gf-07-data/inheritance")
    pins = json.loads((CAMP / "inheritance/notebook/pins.json").read_text(encoding="utf-8"))
    ok = sum(sha(data / (r["local_id"] + ".md")) == r["payload_digest"] for r in pins)
    assert ok == len(pins), "inheritance pin mismatch"
    inputs = [(p, "inherited Notebook copy (record text kept off git)") for p in sorted(data.glob("*.md"))]
    gf02, gf01, gf05 = Path("D:/thist-tr01-gf-02-data"), Path("D:/thist-living-atlas-gf-01-v01-data"), Path("D:/thist-tr01-gf-05-data/real")
    hyb = REPO / "experiments/phoenix-hybrid-01"
    inputs += [(gf02 / "r01/h0scale-tree.json", "GF02 real tree (input)"),
               (gf02 / "r00/h0scale-hybrid-docs.f32", "GF02 hybrid rows (read for obligation 4.2 only)"),
               (gf02 / "r00/h0scale-meta.json", "GF02 span metadata (read for obligation 4.2 only)"),
               (hyb / "indexes/h0_scale/phxe1/gemma300_q4.spans.phxe1", "canonical Gemma span anchors (input; tracked)"),
               (hyb / "indexes/h0_scale/phxe1/gemma300_q4.queries.phxe1", "the 28 H0-scale development query vectors (input; tracked)"),
               (hyb / "queries/dev_queries_h0_scale.json", "development labels (input; tracked; no H1 file read)"),
               (gf01 / "queries.json", "GF01 query metadata (foxglove development split used; held-out never read as vectors)"),
               (gf01 / "queries.query-role.f32", "GF01 query vectors (development rows only)")]
    for pat in ["foxglove-[A-H].vectors.npy", "foxglove-[A-H].identity.json", "export/FOX/fb/g[0-7].phxq1", "export/FOX/fb/offsets.json"]:
        inputs += [(p, "FOX corpus and live First Breath payloads (read-only input)") for p in sorted(gf01.glob(pat))]
    inputs += [(gf05 / "dependency.json", "GF05 dependency population (input)")]
    zips = [(Path("D:/1Download/thist_r06_search_ii.zip"), "Search Study II companion archive (verified against the GO)")]
    inputs += zips
    deps = [dependency("experiments/memory-ascent-ii-02d-native-vector-organ-v01/workspace/crates/phoenix-turboquant-owned")]
    write("manifests/EXTERNAL-DATA-CUSTODY.json", json.dumps({
        "custody": "local only; not in git; not in the Library; retained",
        "inheritance_pins": {"verified": ok, "total": len(pins), "pins_in_git": "inheritance/notebook/pins.json", "copies": str(data)},
        "predecessor": {"branch": "thist-tr01-gf06-snapshot-2026-12-13", "scientific_commit": "28251d61069f8b2c39726ee7206e845612fb2647",
                        "tip_and_base_of_this_branch": BASE},
        "archives": {"search_ii_companion": {"sha256": "67a5524398636c3e5c61c4c08160284c8871b3327c2e303dceedafd9b2938879", "status": "present, hash verified, replayed in D:/thist-tr01-gf-07-data/companion-replay"},
                     "search_i": {"sha256_pinned": "6f961a80035751afeb7f01484fce08d6a5ceda1ebf4cfbe0cb46606035f026d9", "status": "not found on this machine; not replayed"},
                     "search_ii_original": {"sha256_prefix_pinned": "60be45c6", "status": "not supplied; not replayed"},
                     "frolic_camp00": {"sha256_prefix_pinned": "79f88b0c", "status": "not found; the stale-outsider sequence was reconstructed from the GO text"}},
        "scratch": {"D:/thist-tr01-gf-07-data/fb-scratch": "First Breath artifacts written by GF07 (regenerable)",
                    "D:/thist-tr01-gf-07-data/companion-replay": "copies of the companion scripts and their outputs"},
        "path_dependencies": deps,
        "files": [{"path": p.as_posix(), "bytes": p.stat().st_size, "sha256": sha(p), "role": role} for p, role in inputs]}, indent=1))
    write("receipts/RESOURCE-RECEIPTS.json", json.dumps({
        "rustc": tool("rustc", "--version"), "cargo": tool("cargo", "--version"), "python": sys.version.split()[0],
        "processor": os.environ.get("PROCESSOR_IDENTIFIER"), "logical_processors": os.cpu_count(),
        "gpu_used": False, "network_used_by_experiments": False, "timing": "single-threaded, minimum of repetitions where stated",
        "concurrent_load": "another session's grimoire-forge and phoenix-shell processes were running (about a quarter of total CPU); GF07 itself ran up to two single-threaded experiments at once during development",
        "lockfiles": {p: sha(CAMP / p) for p in ["native/Cargo.lock", "native-fb/Cargo.lock"]},
        "reproduction": "results/reproduction.json"}, indent=1))


def science():
    before = main_state()
    custody()
    write("receipts/ISOLATION-AND-BASE-RECEIPT.md", f"""# Isolation and base receipt · {BRANCH}

- Base commit: `{BASE}`, the GF06 preservation tip. It carries the phoenix-turboquant-owned crate that this
  campaign uses by path, unmodified. It is not the checkout HEAD; the checkout is on another line of work
  (`{before['head_ref']}` at `{before['head']}` at preservation time), shared with another session.
- Branch `{BRANCH}`: created with `update-ref` at commit 1 (scientific). Commit 2 (receipts) follows it.
- Method: temporary Git index read from the base; only `{CAMP_REL}/` added. This campaign wrote neither the main
  index nor HEAD; digests before and after are in `receipts/PRESERVATION-COMMIT.json`.
- Excluded: build targets and `__pycache__/`; D: data (custody manifest only).
- No remote push, no merge, no production change, no held-out or protected (H1) evaluation data read or scored.
""")
    write("receipts/REGISTRATION-CROSSWALK.md", f"""# Registration crosswalk · {CAMP_REL}

Each row is a Notebook record with a Library registration. Revisions, digests and Library records are in
`receipts/REGISTRATION-GF07.json`, written after registration and carried in commit 2. This file and the
preservation manifest do not contain those identifiers, so neither depends on the other.

| local_id | what it is |
|---|---|
""" + "".join(f"| `research-run-{CAMPAIGN_ID}-{slug}` | {what} |\n" for slug, what in RECORDS))
    skip = {"manifests/PRESERVATION-MANIFEST.json", "receipts/PRESERVATION-COMMIT.json", "receipts/REGISTRATION-GF07.json"}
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
    msg = (f"THIST TR01 GF07 scientific commit: Pathfinder (isolated, local only)\n\n"
           f"Base {BASE} (GF06 preservation tip). {len(changes)} files added under {CAMP_REL}/. "
           f"Qualification HOLD, proposed evidence, AI-only review, no promotion.\n\n{ATTR}\n")
    (SCRATCH / "gf07-msg-1.txt").write_text(msg, encoding="utf-8", newline="\n")
    commit = git("commit-tree", tree, "-p", BASE, "-F", str(SCRATCH / "gf07-msg-1.txt"), env=ENV)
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
    allowed = [f"{CAMP_REL}/{n}" for n in ("receipts/REGISTRATION-GF07.json", "receipts/PRESERVATION-COMMIT.json",
                                          "deliverables/TR01-GF07-SCIENTIFIC-HANDOFF-V01.md",
                                          "scripts/register_gf07.py", "scripts/preserve_gf07.py")]
    git("add", "-f", "--", *allowed, env=ENV)
    names = {c.split("\t", 1)[1] for c in git("diff", "--cached", "--name-status", tip, env=ENV).splitlines()}
    required = set(allowed[:3])
    assert names <= set(allowed) and required <= names, ("unexpected change set", names)
    tree = git("write-tree", env=ENV)
    msg = (f"THIST TR01 GF07 receipts: registration, preservation receipt and terminal handoff\n\n"
           f"On {tip}. Metadata-only registration in ORRAENIX Workbench R02; AI-only exploratory evidence; HOLD.\n\n{ATTR}\n")
    (SCRATCH / "gf07-msg-2.txt").write_text(msg, encoding="utf-8", newline="\n")
    commit = git("commit-tree", tree, "-p", tip, "-F", str(SCRATCH / "gf07-msg-2.txt"), env=ENV)
    git("update-ref", f"refs/heads/{BRANCH}", commit, tip)
    print("receipts_commit", commit)
    print("receipts_tree", tree)
    print("changed", sorted(names), "main_unchanged", before == main_state())


if __name__ == "__main__":
    science() if STAGE == "science" else receipts()
