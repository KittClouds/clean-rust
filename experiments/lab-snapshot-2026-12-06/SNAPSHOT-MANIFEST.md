# Lab snapshot 2026-12-06

Branch `lab-snapshot-2026-12-06`, cut from `dragonfly-double-wing-v01` at `f6af8ee9`. Taken on 2026-12-06 to
record the untracked lab work and the identity of the running Phoenix R05 build. Nothing was deleted, and the
tracked tree is not rewritten.

## What is included

Untracked files under the repo that passed the filters below. Each one is committed as it sits on disk.

- Experiment code, specs, contracts, reports, manifests, scripts and small receipts (JSON, JSONL under 5 MB, Markdown).
- The Phoenix R05 identity record: `experiments/phoenix-r05-running-build-20261206/R05-RUNNING-BUILD-MANIFEST.json`.
- This manifest.

## What is excluded, and why

Each excluded path is recorded in the list below, so none disappears silently.

| Category | Count | Reason |
|---|---|---|
| Files over 50 MB | 39 | GitHub warns above 50 MB and rejects above 100 MB; 23 are over 100 MB |
| Derived binaries (`.gnr`, `.gnr2`, `.gnrf`, `.phxann2`, `.phxe1`, `.phxdoc`, `.phxgg2`, `.vhdx`, `.sqlite`, `.rlib`, `.rmeta`, `.dll`, `.pdb`, `.exe`, `.tar`) | ~400 | Build products and indexes; regenerable and not source |
| `.d` and `.timestamp` build markers | 108 | Build bookkeeping |
| Cache, index and target directories | 10 | Derived; regenerable |
| `.jsonl` files over 5 MB | few | Bulk candidate and cache rows |
| `*.kammi-request.json` sidecars | 148 | Library CLI sidecars; never committed |

The full list with reasons is in the working copy at `scratchpad/exclude.txt` for this session and is not committed.

## Not in this snapshot

- **Tracked deletions:** 7,285 tracked files under `experiments/turboquant-refinery-r01-eq1-v04-attempt10`, `…attempt12`, `…attempt13` and `…attempt14` are missing from disk. Many paths exceed Windows path length. They are **not** staged, so the commit does not delete them. Their state needs its own decision.
- **Modified tracked files:** 85 files with uncommitted edits are left as they are, including the nested `phoenix-native/` working tree (its own repo and remote), `experiments/Claudia/README.md` and `experiments/phoenix-qps-revc-integration`.
- **Nested repos:** `phoenix-native` (remote `phoenix-native-origin`) and the submodule `index-fund-prototype` are separate and are not committed here.
- **Phoenix R05 executable:** not committed (60.7 MB). Identified by SHA-256 in `R05-RUNNING-BUILD-MANIFEST.json`.

## Visibility

`KittClouds/clean-rust` is **public**. Several committed receipts record model outputs, telemetry and evaluation
scores. Retention rules in `AGENTS.md` restrict keeping parsed documents and model outputs outside explicit
experiment retention. This snapshot is local only and has not been pushed.

## Review

No review of the snapshot's contents beyond the automated checks listed below. Secret-pattern scan over all
untracked files found no matches for private keys, GitHub or OpenAI-style tokens, AWS keys, Slack tokens or
`KAMMI_TOKEN=` assignments.
