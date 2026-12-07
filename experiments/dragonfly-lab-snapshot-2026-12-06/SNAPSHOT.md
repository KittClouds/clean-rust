# Dragonfly lab snapshot 2026-12-06

Dragonfly-only snapshot of the lab, published as a single commit on the branch
`dragonfly-lab-snapshot-2026-12-06`. It has no parent. The Dragonfly branch
`dragonfly-double-wing-v01` is local-only history and is not published.

## Why one commit, not history

The Dragonfly branch's ancestry holds about 280 commits that are not on the remote.
Of those, about 257 touch non-Dragonfly paths (FFQ, Chrysalis, incremental-fst and
other lanes). Publishing the branch would publish them too. This snapshot publishes
only the Dragonfly trees. The lineage is recorded below as hashes from the local
history. Those hashes do not resolve on GitHub.

## Contents

- `experiments/dragonfly-aho-v01`, `experiments/dragonfly-double-wing-v01`,
  `experiments/dragonfly-lev-v01`, `experiments/dragonfly-nfa-v01`
- `rust/dragonfly` (the Dragonfly workspace and its crates)
- This record

## Not included, and why

- **`rust/incremental-fst` (dependency gap).** The Dragonfly Chrysalis crates
  (`dragonfly-chrysalis`, `dragonfly-lev-chrysalis`) depend on it by path. HEAD's copy
  has 34 files, of which 16 are FFQ-07 work outside this lab. The public copy is at
  `aeb19021` on `incremental-fst-2026-12-05` and has 18 files. The workspace therefore
  does not build from this snapshot alone. This was an explicit choice.
- **`experiments/dragonfly-aho-v01/compat-r05`.** Depends on Phoenix crates at a local
  path (`C:/code land/phoenix-library-shell-integrated-20261203/crates/...`). Not in
  this repo.
- **Release archives** (`.tar`, `.crate`). Binary packages of source that is already in
  the tree: `dragonfly-aho-v01/release/packages/dragonfly-i-v0.1.0-source.tar`,
  `dragonfly-nfa-v01/release/packages/dragonfly-ii-v0.1.0-source.tar`,
  `dragonfly-aho-v01/release/packages/dragonfly-aho-0.1.0.crate`,
  `dragonfly-aho-v01/release/packages/dragonfly-aho-0.1.0-candidate-f4b3574c.crate`,
  `dragonfly-nfa-v01/release/packages/dragonfly-nfa-0.1.0.crate`. Excluded.
- **Library CLI sidecars** (`*.kammi-request.json`). Never committed.
- **Tags.** `dragonfly-i-v0.2.0-double-wing-research` (`bb10ad48`) and
  `dragonfly-i-v0.3.0-double-wing-ii-research` (`d081f402`) point into unpublished
  history, so they are not pushed. Their commits are listed below.
- **Phoenix R05 record and the lab-wide snapshot.** Separate; not in this commit.

## Lineage (Dragonfly-touching commits, local hashes, newest first)

```
f6af8ee9 2026-12-06 DRAGONFLY I: CAMP DOUBLE WING closed (documentary closeout)
d081f402 2026-12-06 DRAGONFLY I DW-02: Double Wing II (Amendment A1), TARGET_NOT_MET
bb10ad48 2026-12-06 DRAGONFLY I DW-01: Double Wing research kernel, TARGET_NOT_MET
2567de5e 2026-12-06 DRAGONFLY-III DL-01: Kammi Library registration of calibration and screen runs
69ba8b51 2026-12-06 DRAGONFLY-III DL-01: qualification records for dragonfly-lev v0.1.0
aa25cbf0 2026-12-06 DRAGONFLY-III DL-01: dragonfly-lev v0.1.0 kernel, Chrysalis adapter, A1 screen
90b84ef2 2026-12-06 DRAGONFLY-III DL-00: freeze implementation contract (dragonfly-lev v0.1.0)
77d07d79 2026-12-06 DRAGONFLY-II: documentary owner acceptance and first-flight closeout (DRAGONFLY_II_PRODUCTION_QUALIFIED_SCOPED)
673325c7 2026-12-06 DRAGONFLY-I DA-06: documentary owner acceptance record (closeout)
06e8f443 2026-12-06 DRAGONFLY-II DN-02: release records for dragonfly-nfa v0.1.0 (proposed DRAGONFLY_II_PRODUCTION_QUALIFIED_SCOPED)
9139f07e 2026-12-06 DRAGONFLY-II DN-02: dragonfly-nfa v0.1.0 packed tagged Thompson NFA
bb9021c9 2026-12-06 DRAGONFLY-II DN-00: freeze structural contract and performance criteria
d30f36f1 2026-12-06 DRAGONFLY-I DA-06: release records (source manifest, release manifest, owner handoff, terminal disposition)
4906b5a5 2026-12-06 DRAGONFLY-I DA-06: keep consumer transcripts LF in exports (clean-checkout fix)
f4b3574c 2026-12-06 DRAGONFLY-I DA-06: terminal qualification (scoped), kernel, integration and release records
49fa32e0 2026-12-06 DRAGONFLY-I DA-05: recognition fingerprint, renewal and reuse controls, cancellation horizon
c4a358f6 2026-12-06 DRAGONFLY-I DA-04: Chrysalis-backed store, generation publication and verification
316cfd8e 2026-12-06 DRAGONFLY-I: register DA-01 to DA-03 runs in the Kammi Library (manifests)
cf578374 2026-12-06 DRAGONFLY-I DA-03: relabel the production kernel as R2 in the parity receipt
e67264ae 2026-12-06 DRAGONFLY-I DA-03: port R2 to the production kernel; treatment economics
5fd02834 2026-12-06 DRAGONFLY-I DA-03 attempt 1: packed R1/R2 with ring arbitration (superseded)
a8852f92 2026-12-06 DRAGONFLY-I DA-00..DA-02: contracts, oracle and native Aho skeleton
```

## Review

AI-only, no independent verification. Proposed engineering evidence. No authority, no promotion, no production use. No Library registration is part of this commit.
