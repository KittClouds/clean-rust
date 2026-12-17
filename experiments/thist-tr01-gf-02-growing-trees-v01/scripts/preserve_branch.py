"""Preservation: write receipts and commit the allowlisted campaign files to a new local branch.

Uses a temporary Git index (GIT_INDEX_FILE) so the main index, HEAD and the working tree of the
checkout (including unrelated rust-native changes) are never touched.

usage: python -I -B scripts/preserve_branch.py <repo-root> <temp-index-path> <scratch-dir>
"""
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

REPO, TMP_INDEX, SCRATCH = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
CAMP_REL = "experiments/thist-tr01-gf-02-growing-trees-v01"
CAMP = REPO / CAMP_REL
BASE = "f307b8d4e780568a1b9c48a97723da12ff8633cf"
BRANCH = "thist-tr01-gf02-snapshot-2026-12-13"
ATTR = "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>"


def git(*a, env=None, check=True):
    e = dict(os.environ, **(env or {}))
    r = subprocess.run(["git", "-C", str(REPO), *a], capture_output=True, text=True, env=e)
    if check and r.returncode:
        raise SystemExit(f"git {a[0]} failed: {r.stderr.strip()}")
    return r.stdout.strip()


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def w(name, text):
    (CAMP / name).write_text(text, encoding="utf-8", newline="\n")


# ---- external custody manifest (D:) ----
ext_root = Path("D:/thist-tr01-gf-02-data")
ext = [{"path": p.relative_to(ext_root).as_posix(), "bytes": p.stat().st_size, "sha256": sha(p)} for p in sorted(ext_root.rglob("*")) if p.is_file()]
w("manifests/EXTERNAL-DATA-CUSTODY.json", json.dumps({
    "root": "D:/thist-tr01-gf-02-data", "custody": "local only, not in git, not in the Library; retained for now",
    "files": len(ext), "total_bytes": sum(e["bytes"] for e in ext), "entries": ext,
    "contents": {"inheritance": "Notebook record copies (inherited pins, read-only)",
                 "r00": "R00 scores, rankings, mutation fixtures, hybrid document vectors (f32, working input)",
                 "r01": "precision pairs and exported heading trees",
                 "repro": "second full run outputs (reproduce.py), duplicated from the recorded run"},
    "reproduction_requirements": "experiments/phoenix-hybrid-01 corpora and .phxe1 pages (some untracked, >10 MB), Rust 1.96 offline, Python 3.13 with numpy and mpmath; scripts use absolute D: paths"}, indent=1))

# ---- isolation and identity receipt (before commit; tree SHA is reported in chat, not inside the tree) ----
w("receipts/ISOLATION-AND-BASE-RECEIPT.md", f"""# Isolation and base receipt · {BRANCH}

- Campaign base commit: `{BASE}` (checkout HEAD at 2026-12-13 03:42:29 -0500; no commit since; campaign files written after that time).
- Pinned archaeological source commit `aeb190211a56f5e214672e559cd3f679ba56d631` is **not** the working base; it is the source of the frozen predecessor sources.
- Branch: `{BRANCH}`, created with `update-ref` at one new commit whose parent is `{BASE}`.
- Method: temporary Git index (`GIT_INDEX_FILE`) read from `{BASE}`; only `{CAMP_REL}/` paths staged. Main index, HEAD, the checkout's working tree and any stash were not touched.
- Unrelated changes preserved: six files under `rust-native/` (modified `phoenix-embed` and `Cargo.lock`, untracked `phoenix-jina-bench.rs` and `cuda_eurobert.rs`) remain uncommitted and unchanged. Campaign dependencies `rust-native/phoenix/crates/phoenix-hyperbolic`, `rust/phoenix/crates/phoenix-hyperbolic` and `phoenix-native/crates/phoenix-memory-embeddings` are clean and match `{BASE}`.
- Excluded: no build outputs (cargo target directory is outside the repository), no D: data, no credentials (secret-pattern scan of the campaign found none), no file over 1 MB.
- Scope of the commit: only `{CAMP_REL}/`.
- No remote push, merge or production change.
""")

# ---- scientific closeout receipt ----
real = [json.loads(l) for l in (CAMP / "results/real.jsonl").read_text(encoding="utf-8").splitlines()]
j = next(r for r in real if r["stage"] == "joined" and r["set"] == "h0scale" and r["dim"] == 8 and r["tau"] == 2.0)["diag"]
pd = next(r for r in real if r["stage"] == "per_document" and r["set"] == "h0scale" and r["dim"] == 8 and r["tau"] == 2.0)
prec = json.loads((CAMP / "results/R01-PRECISION.json").read_text(encoding="utf-8"))
radius = max(r["max_root_radius"] for r in prec)
depths = sorted({r["depth"] for r in prec}); taus = sorted({r["tau"] for r in prec}); dims = sorted({r["dim"] for r in prec})
ferr = {n: max((r["representations"][n]["max_abs_error"] or 0) for r in prec) for n in ("local_f64", "local_f32", "global_poincare_f64", "global_poincare_f32", "global_lorentz_f64", "global_lorentz_f32")}
w("receipts/SCIENTIFIC-CLOSEOUT-RECEIPT.md", f"""# Scientific closeout receipt · TR01 GF02 (R00 + R01)

Status: accepted within reported scope, pending independent implementation review. Qualification HOLD. No promotion.

## 1. Historical reproduction is by a transcribed harness
The 1220 recorded per-query metric cells (H0 5 methods × 100, H0-SCALE 6 methods × 120; 0 mismatches) were obtained by `native/src/bin/r00_historical.rs`, which transcribes the method bodies of `experiments/phoenix-hybrid-01/src/geometry.rs` (`span_structural_depth`, `run_workstream_f`) and calls the inherited `phoenix-hyperbolic` kernels on the stored pages and dev queries. **The original executable was not run** (it rewrites its own `reports/`). The adapter was found at git commit `7a1c22fe` (the first commit of those sources, a lab snapshot of 2026-12-05 that collected untracked files). The H0-SCALE receipt does not hash the Rust sources, so the bytes that produced the historical run are not proven; agreement is behavioural. Not reproduced: packed-budget metrics, Lorentz H4/H768 and Hopf methods. Ranked lists were not persisted historically, so equality is on metrics only.

## 2. The 1.72 distortion result: definition, extrema, coverage
- Tree: H0-SCALE joined heading tree, 8488 nodes (469 documents, 2978 sections, 5040 spans) under one **synthetic** root (not authoritative).
- Construction: spherical-code directions, dimension 8, tau = 2 (edge length 2 per unit weight, exact lengths).
- Quantity: rho(u,v) = d_H(u,v) / (tau × d_T(u,v)), where d_H is evaluated in the lowest common ancestor's frame.
- Coverage: **every unordered node pair** of the joined tree: {j['pairs']:,} pairs (exhaustive, not sampled); collisions {j['collisions']}.
- Extrema: rho_min = {j['rho_min']:.6f}, rho_max = {j['rho_max']:.6f}. Distortion = rho_max / rho_min = {j['distortion']:.4f}. Median rho {j['rho_median']:.5f}. Neighbour MAP {j['neighbor_map']}.
- The 1.72 is a property of the joined tree including the synthetic root's edges. Within documents only (per-document frames, {pd['frames']} frames, {pd['pairs']:,} within-document pairs, exhaustive): median distortion {pd['median_distortion']:.3f}, max {pd['max_distortion']:.3f}. Cross-document distances are not computed in per-document frames (refused).

## 3. Depth and precision boundaries of parent-relative coordinates
- Tested: caterpillar trees, depth {depths[0]}–{depths[-1]} (branching 3), dimensions {dims}, tau {taus[0]}–{taus[-1]}; 60 node pairs per configuration; truth from an independent mpmath composition.
- Local frames (parent-relative): max |error| {ferr['local_f64']:.1e} (f64), {ferr['local_f32']:.1e} (f32); largest root radius tested {radius:.0f}.
- Global coordinates: f64 Poincaré errors up to {ferr['global_poincare_f64']:.1e}; Lorentz (textbook acosh) f64 up to {ferr['global_lorentz_f64']:.1e}. Failures begin around depth 8–16 at tau 2–4.
- Not tested: depth beyond 128, tau beyond 4, dimensions other than 2 and 8 in the precision atlas, pairs beyond 60 per configuration, and extended-precision hyperboloid implementations.

## 4. Operations actually evaluated
- LCA-frame distance, exhaustive: joined H0 and H0-SCALE trees; per-document frames (within document); synthetic reference trees.
- Public pairwise API (`structural_distance`) against the bulk evaluator: **500 sampled index pairs** (`k` from 0 to 499, `i≠j`), max |Δ| {4.3663e-07} for H0-SCALE. **Not exhaustive.** This check was described in the registered deliverables as agreement without the sample size; this receipt is the correction (see `POST-REGISTRATION-CHECKS-a001.json` / `receipts/CORRECTIONS-APPEND-ONLY.md`).
- Anchored product metric D² = αθ² + β(d_H/τ)² on anchored neighbourhoods (H0 all spans as anchors; H0-SCALE every fifth span).
- Refusals (missing membership, incompatible frame, DAG projection): exercised by the 9 control tests; cross-frame numeric distances were **not** computed.
- Composition error along paths: measured in the precision atlas (synthetic trees only).
- Not evaluated: subtree relocation, transport, cones, multiple hierarchies, warps, learned or degree-adaptive placement, real hierarchies other than heading trees, ANN over the product metric.

## 5. Differences between the two full measurement runs
- `results/first-run/` (first pass) and `results/` (recorded run). Compared with `scripts/compare_runs.py` (`receipts/DETERMINISM-CHECK.json`), ignoring timing fields only (`seconds`, `build_seconds`, `local_ns_per_pair`, `global_ns_per_pair`).
- Identical: `R00-REFERENCE.json` (including `outputs_sha256`, checked separately and equal), `R00D-PRODUCT-MANIFOLD.json`, `R01-FRONTIER.json`, `R01-MATH-REFERENCE.json`, `R01-PRECISION.json`, `sweep.jsonl`.
- Differing: `real.jsonl`, only in the two `dag` rows. First pass: `DuplicateNode("null")` (harness bug: node ids were read from a missing key). Recorded run: `MultipleParents("3")` after reading `graph_id`. The bug is corrected in the recorded run only; the first-pass file is preserved as is.
- Timing fields were not compared; wall time and peak working set are in `receipts/RESOURCE-RECEIPTS.json`.

## 6. Mutable or local-only reproduction dependencies
- `D:/thist-tr01-gf-02-data` (60 MB, 48 files): not in git, custody in `manifests/EXTERNAL-DATA-CUSTODY.json`.
- `experiments/phoenix-hybrid-01` corpora and `.phxe1` pages: some untracked (over 10 MB); read-only inputs.
- Cargo target directory: outside the repository (scratchpad), regenerable.
- Path dependencies on `rust-native/phoenix/crates/phoenix-hyperbolic` and `phoenix-native/crates/phoenix-memory-embeddings` (clean at base); `rust/phoenix/crates/phoenix-hyperbolic` for `native-r00d` (clean).
- Scripts contain absolute `D:` and `C:` paths.
- The Library records are outside git and owned by the registrar.

## Unavailable evidence (recorded explicitly)
- Historical binary bytes and artifact IDs (`art_*`) not mapped to files.
- Historical H1 confirmatory packet and protected evaluation sets: not opened or used.
- No independent human or second-implementation review.
""")

# ---- append-only corrections (registered deliverables are not edited) ----
w("receipts/CORRECTIONS-APPEND-ONLY.md", """# Corrections after registration (append-only)

The registered deliverables and the registered Library record are **not edited**. Corrections are recorded here.

1. `TR01-R01-RESCUED-HYBRID-V01.md` says the public pairwise call "agrees with the bulk evaluator to 4.4e-07 edge units". The check covers 500 sampled pairs, not all pairs. See the scientific closeout receipt, section 4.
2. `TR01-R01-REAL-HIERARCHY-EVALUATION-V01.md` lists the DAG refusal as `MultipleParents("3")`. That is the recorded run. The first pass reported `DuplicateNode("null")`; see the closeout receipt, section 5.
3. The campaign's `manifests/SOURCE-AND-RESULTS-MANIFEST.json` lists script hashes from the run that generated it. `scripts/write_deliverables.py` was edited after its first run and before the final run; the final manifest is the one registered.
""")

# ---- crosswalk ----
w("receipts/REGISTRATION-CROSSWALK.md", """# Registration crosswalk · TR01 GF02 R00+R01 a001

| item | identifier | revision / commit | payload digest |
|---|---|---|---|
| Notebook run record (metadata only) | `research-run-thist-tr01-gf-02-growing-trees-v01-r00-r01-a001` | revision `r-orraenix-4eec03385e5dc9b6da1ebf92f0901c01406f89bcb31d8be6e674d3ab6f466ec9`, commit `c-orraenix-4eec03385e5dc9b6da1ebf92f0901c01406f89bcb31d8be6e674d3ab6f466ec9` | `9d17443cf97d5c1b2d99b6c548b4a99949c2a8e9a3362ee38bdc537d95486656` (8396 bytes) |
| Operation id, record | `tr01gf02-doc-a001` | — | — |
| Library run record | `research:run:thist-tr01-gf-02-growing-trees-v01:a001:eaacff5767cf9eb18c3a` | revision `r-lib-eaacff5767cf9eb18c3af6a1b8f9618e5b899126a116acedf33e04466c49f3db-0` | `1eed2b8af205a0ea8b4af67ebae0f973468ae5e9b7e51bfcdbed4f13ac5578a7` (835 bytes) |
| Library artifact record | `research:artifact:eaacff5767cf9eb18c3af6a1b8f9618e5b899126a116acedf33e04466c49f3db-1` | revision `r-lib-eaacff5767cf9eb18c3af6a1b8f9618e5b899126a116acedf33e04466c49f3db-1` | `37287f0e333651688df2c03689e2781df2288f12f96efd314eaf061f899f591f` (425 bytes) |
| Library commit | `c-lib-eaacff5767cf9eb18c3af6a1b8f9618e5b899126a116acedf33e04466c49f3db` | — | — |
| Library request record | `library-request-tr01gf02-lib-a001` (notebook) | revision `r-orraenix-5f88b5a12ab6033e58be21881b2331453b72ec0527970165d3ceb43dd9d2523f` | — |
| Operation id, Library | `tr01gf02-lib-a001` | — | — |

Verification: Library receipt `verified: true`; both returned records re-read with `orraenix_record_current`, matching revision, commit and SHA-256 (see `receipts/POST-REGISTRATION-CHECKS-a001.json`). Notebook readback: payload length 8396, SHA-256 equal to the payload digest, text equal to the text sent.

Scientific qualification in the record: HOLD. Lifecycle: proposed. Closeout receipts (this branch) are not registered in the Library.
""")

# ---- preservation manifest over every allowlisted file (before commit) ----
allow = sorted(p for p in CAMP.rglob("*") if p.is_file() and p.name != "PRESERVATION-MANIFEST.json")
man = [{"path": p.relative_to(REPO).as_posix(), "bytes": p.stat().st_size, "sha256": sha(p)} for p in allow]
w("manifests/PRESERVATION-MANIFEST.json", json.dumps({"base_commit": BASE, "branch": BRANCH, "files": man, "file_count": len(man)}, indent=1))

# ---- commit through a temporary index ----
env = {"GIT_INDEX_FILE": TMP_INDEX}
Path(TMP_INDEX).unlink(missing_ok=True)
git("read-tree", BASE, env=env)
base_count = int(git("ls-tree", "-r", BASE, "--name-only").count("\n")) + 1
git("add", "--", CAMP_REL, env=env)
changes = git("diff", "--cached", "--name-status", BASE, env=env).splitlines()
bad = [c for c in changes if not c.split("\t", 1)[1].startswith(CAMP_REL + "/")]
assert not bad, bad
assert all(c.startswith("A") for c in changes), "only additions expected"
staged = int(git("ls-files", env=env).count("\n")) + 1
assert staged == base_count + len(changes), (staged, base_count, len(changes))
assert len(changes) == len(man) + 1 or len(changes) == len(man), (len(changes), len(man))
tree = git("write-tree", env=env)
msg = (f"THIST TR01 GF02 closeout: preserve R00+R01 campaign (isolated, local only)\n\n"
       f"Base {BASE}. Allowlisted campaign files only; {len(changes)} files added under {CAMP_REL}/.\n"
       f"Qualification HOLD, proposed evidence, no promotion. Registered run a001 in ORRAENIX R02.\n\n{ATTR}\n")
Path(SCRATCH / "msg.txt").write_text(msg, encoding="utf-8")
commit = git("commit-tree", tree, "-p", BASE, "-F", str(SCRATCH / "msg.txt"), env=env)
git("update-ref", f"refs/heads/{BRANCH}", commit, "0" * 40)
print("tree", tree)
print("commit", commit)
print("added files", len(changes), "manifest files", len(man))
print("manifest sha256", sha(CAMP / "manifests/PRESERVATION-MANIFEST.json"))
