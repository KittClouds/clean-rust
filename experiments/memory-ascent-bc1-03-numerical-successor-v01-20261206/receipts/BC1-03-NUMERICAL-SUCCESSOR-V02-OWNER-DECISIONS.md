# BC1-03 Numerical Successor V02: Owner Decisions Receipt

**Receipt:** `BC1-03-NUMERICAL-SUCCESSOR-V02-OWNER-DECISIONS`
**Campaign:** `memory-ascent-bc1-03-numerical-successor-v01-20261206`
**Kind:** Append-only decision record for documentation and release custody. It does not rewrite the release manifest, gate matrix, terminal disposition, README or any earlier receipt.

## 1. References

- Release commit: `04e983a7fe989b36f9fc3117d77bfcbd68e9ce24` on branch `memory-ascent-bc1-03-numerical-successor-v01-20261206`.
- Release tag: `memory-ascent-bc1-03-numerical-successor-v02` (annotated). Verified to resolve to the release commit. Not moved.
- Base: II-02D first-breath tag commit `b421e1f4`.
- Owner addendum: [OWNER-DECISIONS-ADDENDUM-v02.md](OWNER-DECISIONS-ADDENDUM-v02.md), SHA-256 `66c96d19be3b3b29a7b5c50ee7a1bae943b06c8bacc4326ff95c91fc5664f0f3`.
- Authoritative Library registration for the release candidate: `research:run:memory-ascent-bc1-03-numerical-successor-v01-20261206:bc1n-v02-release-candidate:a002` (succeeded; read back).

## 2. Review label

The dispositions in section 3 are the owner's decisions, as stated in the addendum. This receipt and its Library registrations were prepared by an AI agent (Claude Haiku 5.5, Claude Code session). The review kind is `ai_only`. Nothing here is independently verified. Library registration does not verify, promote or authorize production use.

## 3. Owner dispositions

| # | Residual | Owner disposition | Evidence |
|---|---|---|---|
| 1 | F-08 · Rust version | `DECLARATION_ACCEPTED__MSRV_UNQUALIFIED` | Section 4.1 |
| 2 | R-11 · Test provenance | `LOCAL_TEST_EVIDENCE__AUTHORSHIP_UNRESOLVED` | Section 4.2 |
| 3 | R-02 · Job enforcement | `ACCEPTED_SCOPED__WINDOWS_JOB_ENFORCEMENT` | Section 4.3 |
| 4 | R-16 · Debug stack | `DEBUG_LIMITATION_ACCEPTED__SCOPED_DIAGNOSTIC_CONFIGURATION` | Section 4.4 |
| 5 | R-09 · Integrity economics | `STRICT_INTEGRITY_RETAINED__OPTIMIZATION_DEFERRED` | Section 4.5 |
| 6 | Library `a001` | `ADMINISTRATIVE_ORPHAN_RETAINED` | Section 4.6 |
| 7 | Unexplained SQLite fixture | `EXCLUDED__PROVENANCE_UNESTABLISHED` | Section 4.7 |

## 4. Evidence

### 4.1 F-08 · Rust toolchain

- II-02D workspace declares `rust-version = "1.89"` ([Cargo.toml](../../memory-ascent-ii-02d-native-vector-organ-v01/workspace/Cargo.toml), line 21).
- Inherited BC1-03 core declares `rust-version = "1.85"` (`workspace/crates/bc1-03-core/Cargo.toml`, line 5).
- Qualified compiler and Cargo: `1.96.0` (cargo 1.96.0 and rustc 1.96.0 on this host; recorded in `FIRST-BREATH-GATE-MATRIX-v02.json`, `FIRST-BREATH-TERMINAL-DISPOSITION-v02.json` and `TEST-SUMMARY-v02.json`).
- Not established: compatibility at either declared minimum. No MSRV campaign was run. The protected inherited core was not modified.

### 4.2 R-11 · Local test provenance

- `inherited_allocations.rs` and `inherited_contracts.rs` are present in the II-02D workspace copy of `phoenix-turboquant-owned` (`tests/`). They are absent from the vendor copy and from every other repository copy (II-02D `receipts/FIRST-BREATH-INHERITANCE-RECEIPT.json`, entries 39 and 40).
- Earliest established repository appearance: commit `b421e1f4`. No path history predates it.
- Trace: `receipts/R-11-PROVENANCE.json`. Library run `bc1n-v02-r11-provenance`, attempt a001, succeeded.
- Classified as local First Breath tests. Authorship is unresolved. Not attributed to any upstream author. No files were moved or renamed.

### 4.3 R-02 · Job-object enforcement

From `receipts/JOB-SELF-TEST.json`:

| Control | Result |
|---|---|
| Process assigned to a Job object | PASS (`process_in_job: true`) |
| Job memory ceiling read back | 268,435,456 bytes |
| 1 MiB commit | PASS (`small_commit_bytes` 1,048,576, succeeded) |
| 320 MiB commit | Refused, Win32 error 1455 (`over_limit_commit_bytes` 335,544,320) |

Library run `bc1n-v02-job-self-test`, attempt a001, succeeded.

The mechanism is accepted within this demonstrated Windows scope. Not established: that every admitted integrated workload completes within the ceiling, and that every Job-object setup failure path has been exercised. Both remain assembly controls (addendum section 10).

### 4.4 R-16 · Debug stack limitation

- Preserved characterization, from the v01 evidence recorded in the release terminal disposition and README: default debug stack, 7 of 20 runs failed with `STATUS_STACK_OVERFLOW` (`0xc00000fd`), so 13 of 20 succeeded. Debug with `RUST_MIN_STACK=16777216`, 20 of 20. Release, 20 of 20.
- Diagnostic invocation run in this pass, from the II-02D workspace:
  `cargo test --locked -p phoenix-turboquant-owned --test inherited_allocations`, with `RUST_MIN_STACK=16777216` set only for that cargo process.
  - Result: exit 0. One test (`warmed_search_path_has_zero_heap_allocations`) passed in 1.13 s.
  - Log: `receipts/build-logs/owner-diagnostic-inherited-allocations-16mib.log` (git-ignored; registered by hash).
- Method note: the addendum's snippet is PowerShell. This run used the equivalent inline environment prefix, which scopes the variable to one process. The parent shell showed `RUST_MIN_STACK` unset afterwards.
- This was one invocation. It is not a new characterization, not a repair of the defect, and not proof of the cause. The setting was not applied globally, to the gateway, or to unrelated experiments. The test file was not modified.

### 4.5 R-09 · Integrity economics

- Baseline runs (`receipts/PHASE-OPTIMIZATION-DECISION.json`, hypothesis_result): `currentness_read_set` 8.2% to 16.5% of mean per-call total; `metadata_integrity` 82.0% to 91.3%; `search` under 1%; `permission_result` under 0.1%.
- Measurement scope: release build, 4096 rows by 768 dimensions, 64 sources, one shared Windows host, no Job object for the probe.
- Trial change (digest map in the source-set digest and the inspect source loop): measured, not material, and withdrawn. Receipts `PHASE-PROBE-after-optimization.json` and `PHASE-OPTIMIZATION-DECISION.json`. Library run `bc1n-v02-phase-probe-trial-optimization`, attempt a001, null.
- No integrity check was removed, cached or replaced. Per-acquisition verification is retained as specified in addendum section 6.
- Not isolated: the individual costs inside `metadata_integrity`. The expense is therefore not established as unavoidable.

### 4.6 Library `a001` · administrative orphan

- Run key: `research:run:memory-ascent-bc1-03-numerical-successor-v01-20261206:bc1n-v02-release-candidate:a001`. Status: `planned`. Retained as recorded.
- Cause: the first submission of the release-candidate manifest was refused by the CLI with `INVALID_ARGUMENT`, because artifact class `document` is not accepted. Three receipts had already been linked to the run. The run never finished.
- A later status correction through the Worker route was refused with `ACCESS_DENIED`. The run was written by `local-owner`, and the authority boundary applies.
- This is not an independent scientific execution. No further attempt was made to repair, conceal or re-execute it.
- Canonical release-candidate record: attempt a002, `research:run:memory-ascent-bc1-03-numerical-successor-v01-20261206:bc1n-v02-release-candidate:a002`, status `succeeded`.
- The "registration pending" statements in the successor README and the terminal disposition are historical text. This receipt supersedes their interpretation.

### 4.7 Unexplained SQLite fixture

- File: `workspace/crates/bc1-03-core/fixtures/representative.sqlite`.
- Length: 18,280,448 bytes. SHA-256: `b645a964cc457d534a6201803be0a7fbb6741e5a4d270eb08624559a5d936285`.
- Repository status: untracked. Not included in release commit `04e983a7fe989b36f9fc3117d77bfcbd68e9ce24`.
- No file in the successor tree references the fixture by name. No generator in the crate writes a file of that name. Provenance is not established.
- Excluded from the qualified release and from all release-consumption procedures. Not admitted as scientific or operational evidence. Preserved on disk. Not deleted or overwritten.

## 5. Remaining scoped limitations

- Job ceiling: scoped to the demonstrated Windows controls. The populated-process resource exercise and the injected fail-closed startup failure move to the common assembly qualification.
- Rust minimums: `1.89` (II-02D) and `1.85` (inherited core) are declarations only. Compatibility is not established.
- R-11: authorship unresolved. Classified as local tests.
- R-16: diagnostic accommodation only. The cause of the stack overflow is not established.
- R-09: strict per-acquisition integrity is retained. The cost inside `metadata_integrity` is not isolated. The baseline measurements were taken on a shared host.
- Carried from the release candidate, not re-run for this receipt: `cargo fmt --all` over the successor workspace fails with os error 206 (path too long; per-package format checks pass). Workspace-wide `clippy -D warnings` exits 101 because of inherited code in `genesis-core` and `memory-ascent-graph`.
- Working-branch note: the II-02D and successor folders are not in the working branch's HEAD. Commit `04e983a7` carries them on its own branch.

## 6. Library registrations for this pass

- Canonical release candidate: `…:bc1n-v02-release-candidate:a002`, succeeded.
- Orphan: `…:bc1n-v02-release-candidate:a001`, planned, retained.
- This receipt and the owner addendum: run `bc1n-v02-owner-decisions` (manifest `registrations/bc1n-v02-owner-decisions.json`).
- The diagnostic invocation: run `bc1n-v02-owner-diagnostic-stack-16mib` (manifest `registrations/bc1n-v02-owner-diagnostic-stack-16mib.json`).
- Run keys and read-back results are in `receipts/LIBRARY-REGISTRATION-OWNER-DECISIONS.json`. That file is written after registration. This receipt does not carry them, so its hash stays stable.

## 7. Not done

- No numerical rebuild, benchmark replay or complete qualification rerun. The one diagnostic test invocation in section 4.4 is the only execution.
- No release tag moved. No commit created in this pass.
- The release manifest, gate matrix, terminal disposition, README and historical receipts were not modified.
- No push. No Custody write, no grant, no authority promotion. The Worker-written `a001` was not changed.
- The owner's notebook entry referenced in the addendum is outside the repository and was not verified here.
- No machine-readable companion was produced. The Library manifests are the machine-readable records.
