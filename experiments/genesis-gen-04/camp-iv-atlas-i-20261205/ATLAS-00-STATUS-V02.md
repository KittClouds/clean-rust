# ATLAS-00 Status V02 · Instrument qualification (not passed)

**Directive:** MONOLITH-IV-ATLAS-I-V01 · **Stage:** ATLAS-00 · **Result:** NOT PASSED. The 100K bridge is **not admitted**. No scaled experiment has run.
V01 (`ATLAS-00-STATUS-V01.md`) is preserved unchanged.

## What is now established (scoped)

1. **Aggregate supervisor v1** (`scripts/atlas_supervisor.py`, sha256 `a863270a…`): 12/12 synthetic controls ([receipt](receipts/ATLAS-00-SUPERVISOR-QUALIFICATION-V01.json)). Initial failure preserved: the first run recorded every child as a supervisor fault because of a duplicated keyword argument ([ledger](receipts/ATLAS-00-SUPERVISOR-INITIAL-FAILURE-LEDGER-V01.jsonl)). It was fixed and the suite rerun. This is a scoped synthetic result, not a qualification of the complete native pipeline, and it is **not** an independent audit.
2. **Independent streaming verifier** (`scripts/atlas_stream_verify.py`): 16/16 synthetic controls, including tampered count, digest, flag, magic, kind, source, truncation, trailing bytes and oversize length ([receipt](receipts/ATLAS-00-STREAM-VERIFIER-QUALIFICATION-V01.json)).
3. **Real Convergence P2-header sidecars** (8 files, 6,394,854 records each): every file's bytes reproduce the digest and count the Rust writer recorded, and the plain and `final-source-r02` copies of each arm compare identical record by record. Peak working set 19.8 MiB; no copies written ([receipt](receipts/ATLAS-00-CONVERGENCE-SIDECAR-STREAM-VERIFY-V01.json)).
   - **Observation to check, not a result:** the P2-header stats JSON is byte-identical across CV0–CV3 and both runs, and the four arms' P2-header streams have the same digest. The P2-header layer may be representation-invariant; that needs confirming before it is read as arm evidence.
   - Postings and occurrence streams were not retained, so their recorded digests (`eb0da6…`, `82fc377f…`) cannot be recomputed from disk.
4. **Digests from bytes:** Cargo.toml (`ff9f54e1…`) and Cargo.lock (`d5b9e16…`) match the lineage. rustc is `1.96.0 ac68faa20`, matching the lineage.
5. **Tree identity: not verifiable.** The primary tree `5040e206…` and common tree `b7011582…` are constants with no documented recipe. Seven candidate recipes (`scripts/atlas_tree_identity.py`) reproduce neither.
6. **Test runs under supervision** (six invocations, campaign ledger; four failed and charged, two passed):
   - **Passed:** 67 tests with `ig01m_instrument` (default features); 66 library tests with the CV3 build set (`--no-default-features --features ct1_ef,idx_p2_alchemist,ig01m_instrument`). The CV3 run includes the Elias-Fano and palette codec controls.
   - **Failed, build:** default feature builds (three attempts); and `idx_p2_quicksilver` (10 type errors in `direct_runtime.rs`). The CV arms never used `idx_p2_quicksilver`, so this doesn't touch the experiment, but it is a real defect in the frozen tree.
   - Full map: [ATLAS-00-EXACTNESS-COVERAGE-V01.md](ATLAS-00-EXACTNESS-COVERAGE-V01.md). Logs: [receipts/cargo-logs/](receipts/cargo-logs/).
7. **Host readiness** (Chrome closed, 2026-12-05 to 06): free physical memory 12.8 GB of 31.9 GB; commit used 64.6 GB of 80.5 GB limit. The 4 GiB tier clears the reserve screen. This is a point-in-time reading.
8. **Mandatory gate** (`scripts/atlas_bound_run.py`): verifies bindings from bytes, requires the executable to be bound, and then runs the supervisor. Procedural only.

## Why ATLAS-00 does not pass

- **External identity mapping** has no test, so one of the §4 exactness controls is unexecuted.
- **Channel boundaries** are only partly covered under the CV3 build set.
- **The supervisor is not independently audited.** My reading found three defects to fix in v2: nested accounting roots double-counted; a file written and deleted inside one sample interval is uncharged; a crash mid-run leaves no ledger row. Supervisor v2 with these fixes and a requalification is not done. The cargo runs used v1.
- **Inheritance is incomplete.** The Notebook `note_…` records are not in the Library graph and cannot be retrieved from here.
- **Tree identity is not verifiable** from bytes (see 5).
- **Verification tooling** for the native pipeline (directive §3 "independent verification" row) is partial: the streaming verifier exists, but no independent logical reference enumeration exists yet.

## Decision

- ATLAS-00: **not passed**.
- 100K bridge: **not admitted**. Owner's rule is that the bridge proceeds once ATLAS-00 passes and host admission holds. Neither the second condition's dependency nor ATLAS-00 is met.
- No scaled construction, no CV0/CV3 bridge timing, no new diagnostic output beyond the ledgered test logs.

## Open items to close ATLAS-00
1. Supervisor v2 (three fixes), requalify 12/12, and re-run the cargo suite under v2.
2. Tests for external identity mapping (`doc_meta_for_external`) and an isolated channel-boundary test under the CV3 build set.
3. Owner decision on the `idx_p2_quicksilver` compile defect and on the default-feature build route.
4. Recover or restate the Notebook inheritance records.
5. Owner decision on whether the tree identity constants should be re-derived from a documented manifest.
6. Independent review of the supervisor (not this session's self-review).
