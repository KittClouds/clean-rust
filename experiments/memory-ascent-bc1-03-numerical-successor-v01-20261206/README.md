# BC1-03 numerical successor v01 (2026-12-06)

**Status:** scoped release candidate for an integrated gateway. Not adopted, not deployed, not promoted. Adoption and deployment remain with the owner.

This folder integrates the native numerical organ (First Breath, II-02D) into a successor of the protected BC1-03 gateway. The sibling server `memory-ascent-first-breath` is kept, unchanged, as an independent diagnostic and consumer harness.

## Contents

| Path | What it is |
|---|---|
| `workspace/crates/bc1-03-core` | Port of the protected BC1-03 0.3.0 crate (lib `memory_ascent_bc1_03`). The only code-level change is visibility; see the port delta below. |
| `workspace/crates/bc1-03-numerical-gateway` | Successor gateway 0.4.0 (binary `bc1-03-numerical-gateway`) and the phase probe `numerical_phase_probe`. |
| `receipts/` | Evidence: job self-test, phase probe runs, controls, port delta, provenance, test summary, gate matrix v02, terminal disposition v02, release manifest v02. |
| `receipts/build-logs/` | Copies of the verification logs cited by the receipts. |

Not modified (protected or historical): `memory-ascent-bc1-02-20261204`, `memory-ascent-bc1-03-20261204`, the II-02B and II-02C directories, and the sibling `memory-ascent-first-breath` crate. The II-02D workspace (`memory-ascent-ii-02d-native-vector-organ-v01`) is the integration base. Its changes since the v01 tag are listed in `receipts/FIRST-BREATH-RELEASE-MANIFEST-v02.json`.

## Architecture

- **One stdio process.** Newline-delimited MCP JSON-RPC, protocol `2025-11-25`, frames and responses bounded at 1 MiB. Diagnostics go to stderr.
- **Composite router** (`src/composite.rs`). `initialize` answers with the successor identity. `notifications/initialized` goes to both authorities. `tools/list` merges the inherited 8 tools and the numerical 6 tools (14 in total, each listed once). `tools/call` routes the six numerical tool names to the numerical server and everything else to the inherited server. Before the handshake, each authority refuses requests exactly as it does alone.
- **Inherited authority.** Read-only by default. The writer policy needs both a launch-bound scope ID and a resource prefix. The write-scope arguments are refused under read-only.
- **Numerical authority.** `--numerical-store` must already exist. The gateway never creates one and refuses to start if the path is missing.
- **Job-object ceiling** (`src/job.rs`, `src/main.rs`). Before any store is opened or any frame is read, the gateway places its own process in a Job object with a job-wide committed-memory limit of 256 MiB (`JOB_OBJECT_LIMIT_JOB_MEMORY`). It then reads the limit back, checks membership, commits 1 MiB (must succeed) and tries to commit 320 MiB (must be refused). Any failure returns `fail closed:` and the process exits non-zero. Non-Windows builds refuse to start.

## Residual dispositions

| ID | Item | Disposition | Evidence | What remains |
|---|---|---|---|---|
| R-01 | Integrate the numerical MCP surface into a BC1-03 successor; keep the sibling as a harness | **Integrated.** One gateway serves 14 tools. The sibling is unchanged and still runs independently. | `tests/composite_protocol.rs` (10 tests); `TEST-SUMMARY-v02.json` | Owner adoption decision. The protected BC1-03 gateway binary is not modified. |
| R-02 | Enforce the 256 MiB Job-object limit, fail closed | **Enforced by the successor gateway on itself.** Self-test receipt and job ceiling test pass. | `receipts/JOB-SELF-TEST.json`; `tests/job_ceiling.rs` | The fail-closed branch is shown by construction and by the non-Windows refusal. No step was failure-injected. The sibling harness is not Job-bound. Windows only. |
| G2-1 | Organ-level store tamper controls | **Closed for activation.** A corrupted quantized payload and a corrupted exact page are each refused at activation with `GENERATION_NOT_READABLE`; the prior activation keeps answering bit-identically; the store integrity check reports exactly the corrupted payload. | `receipts/CONTROLS-G2-1-AND-INTERRUPTION.json`; two organ tests | Per-call digest rechecks after a successful activation are on the same path but are not attacked separately. |
| F-08 | Restore the inherited `rust-version = 1.89` | **Declaration restored** in the II-02D workspace (1.85 → 1.89). **Compatibility is not established:** the build was qualified only with rustc/cargo 1.96.0. The successor core still declares 1.85, inherited from the protected original. | `workspace/Cargo.toml` (II-02D) | Owner to confirm the declaration and whether a 1.89 build is required. |
| R-11 | Trace provenance of `inherited_allocations.rs` and `inherited_contracts.rs`, or classify | **Classified as newly introduced** in commit `b421e1f4`. Neither file is in the vendor copy, and no earlier commit on any ref contains either name. Authorship is not recoverable from the repository. | `receipts/R-11-PROVENANCE.json` | Owner to confirm the classification and decide whether they stay in the inherited suite or move to a labelled local suite. |
| F-11 | Preserve inherited Clippy warnings; qualify new code separately | **Preserved and separated.** Inherited lints in `genesis-core` (31) and `memory-ascent-graph` (2) are untouched. New code is clean under `-D warnings` in `memory-ascent-vector` and in the successor gateway. The port reports 0 warnings. | `receipts/build-logs/v02-clippy-*.log` | The workspace-wide `-D warnings` run still exits 101 because of the inherited code (v01 log, not re-run in this pass). |
| R-16 | Retain and characterize the debug stack limitation; document the diagnostic stack | **Retained and documented.** The inherited `inherited_allocations` test overflows the default stack in debug builds (`STATUS_STACK_OVERFLOW`, `0xc00000fd`). Diagnostic setting: `RUST_MIN_STACK=16777216` (16 MiB). Test file not modified. | v01 receipts: default stack 7 of 20 failed; 16 MiB 20 of 20 passed; release 20 of 20 | Owner decides whether the suite sets the variable. |
| R-17 | Preserve local-process authority | **Preserved.** Transport is local stdio only. No socket, listener or async runtime exists in the gateway, the ported core or the organ crates. The child is bound by the Job object. Stores must pre-exist. | Source search for `TcpListener`, `TcpStream`, `UdpSocket`, `std::net`, `tokio`, `hyper`: no matches; `main.rs` | None. |

### Evidence corrections (owner directive)

- **(a) Comparison-receipt hash.** `FIRST-BREATH-SCIENTIST-HANDOFF.md` cited `52c21929…` for the comparison receipt. The receipt's bytes are `29f763db…`, which matches the manifest and Library artifact `art_e2679b346d637953`. The correction is an append-only clarification at the end of the handoff. The original line 22 is unchanged. No numerical rerun was made for this correction.
- **(b) Interrupted-publication control.** The test no longer relies only on the child exit code being not 101. It checks that the child wrote the expected hook marker (`publish_generation_crash_before_commit`), that the termination was abnormal (no exit code, or a code outside {0, 101}), and that the durable state is unchanged (commit and table counts, and `integrity_check`). The not-101 check remains.

## Performance seam

Per-call phases are measured inside the integrated acquisition path (`AcquisitionPhases`, `acquire_measured`). The measured call returns the same answer as `acquire`: 80 of 80 per configuration and mode in every run.

- `metadata_integrity`: passport, population and representation reads with digest and format checks.
- `currentness_read_set`: consumed source read-set, active pointer and verdict.
- `search`: approximate scan, or the shortlist scan in refined mode.
- `refinement`: exact f32 rescoring of the shortlist (zero for approximate).
- `permission_result`: residual. Permission filtering, hit construction and response assembly.

Shares of the mean per-call total (4096 rows, 768 dimensions, 64 sources, 16 queries × 5 repeats, single shared host, release build):

| Configuration and mode | Baseline run 1: total, metadata / currentness | Baseline run 2: total, metadata / currentness | Trial run: total, metadata / currentness |
|---|---|---|---|
| compressed-b2, approximate | 26.4 ms, 83% / 16% | 27.4 ms, 83% / 17% | 30.1 ms, 86% / 13% |
| compressed-b4, approximate | 33.5 ms, 84% / 15% | 36.1 ms, 82% / 16% | 32.6 ms, 87% / 12% |
| exact-b2, approximate | 69.0 ms, 91% / 8% | 67.1 ms, 91% / 8% | 73.2 ms, 94% / 6% |
| exact-b2, shortlist refined | 70.4 ms, 91% / 8% | 68.1 ms, 91% / 9% | 67.8 ms, 93% / 6% |
| exact-b4, approximate | 73.7 ms, 91% / 8% | 71.0 ms, 91% / 8% | 70.6 ms, 93% / 6% |
| exact-b4, shortlist refined | 76.1 ms, 91% / 8% | 72.1 ms, 91% / 8% | 67.6 ms, 93% / 6% |

Search is under 1% of the total. `permission_result` is under 0.1%. Refinement is under 0.1%.

**Finding.** The suspected cost, the per-call currentness recheck (R-09), is 6% to 17% of the total. The dominant cost is `metadata_integrity` at 82% to 94%, which is the per-call integrity verification that the current contract requires. The sub-phases inside that bucket (exact-slab SHA-256, population decode, passport canonical re-serialization) are not separately timed. They are inferred from payload size only.

**Trial, withdrawn.** A digest map built once per call replaced an O(sources × entries) lookup in `source_set_digest` and in `inspect`'s source loop. Results were identical. The currentness phase fell by about 1.3 to 2.1 ms on the exact-backed configurations. Totals moved by −6.5 to +5.1 ms against the baseline means, in both directions with no consistent sign, so no total-level effect is claimed. The change was not material, so it was reverted. Source files `passport.rs` and `inspect.rs` now match the tagged base commit, apart from the phase instrumentation already present in that tree. Details: `receipts/PHASE-OPTIMIZATION-DECISION.json`.

**What was not done.** No digest, source payload or representation result was cached across calls. A cached verification would stop detecting a store edit made after activation, which G2-1 is meant to catch. No check was removed or reordered. The per-call verification cost is the price of the current contract; reducing it would change that contract, which is an owner decision.

**Historical comparison.** The owner-supplied figures (earlier Q4 packed search 0.280–0.319 ms; First Breath Q4 compressed 33.05 ms; exact-backed 70.25 ms) are not a matched benchmark. The probe's search phase is 0.22–0.46 ms and its compressed and exact totals sit in the same range. Host load and phase scope differ, so no comparison claim is made.

## Verification

Commands use `--locked`. Full table: `receipts/TEST-SUMMARY-v02.json`.

| Check | Result |
|---|---|
| Organ suite with `test-fault-injection` | 28 passed, 0 failed |
| Organ suite without the feature | 27 passed, 0 failed |
| Successor gateway suite (composite 10, job ceiling 1) | 11 passed, 0 failed |
| BC1-03 port suite | 25 passed, 0 failed |
| Clippy `-D warnings`, `memory-ascent-vector` (no-deps) | clean |
| Clippy `-D warnings`, successor gateway (no-deps) | clean |
| Clippy report, BC1-03 port | 0 warnings |
| rustfmt, organ crate and both successor packages | clean |
| `cargo fmt --all` over the whole successor workspace | **not completed**: Windows path-length error (os error 206). Per-package checks run instead. Log kept. |
| Release build, gateway and probe | finished, no warnings |
| Job self-test, release binary | `process_in_job` true; limit 268435456 read back; 320 MiB commit refused with Win32 error 1455 |

**Port delta** (BC1-03 0.3.0 → port, name-normalized). `receipts/PORT-DELTA-src.diff`: `mcp.rs` changes `process_frame`, `Frame`, `read_bounded_frame` and `parse_strict_json` from private to `pub`; `lib.rs` adds one re-export. `receipts/PORT-DELTA-tests.diff` is empty. The package name, lib name and release profile differ in `Cargo.toml` by design.

## Reproduce

Run from the successor workspace. The shared target directory keeps build output off the repository.

```powershell
Set-Location "C:\code land\clean-rust\experiments\memory-ascent-bc1-03-numerical-successor-v01-20261206\workspace"
$env:CARGO_TARGET_DIR = "D:\memory-ascent-bc1-03-numerical-successor-target"
cargo test --locked -p memory-ascent-bc1-03-numerical-gateway --jobs 1
```

```powershell
& "D:\memory-ascent-bc1-03-numerical-successor-target\release\bc1-03-numerical-gateway.exe" --job-self-test
```

Serve over stdio. The numerical store must already exist; the BC1-03 database is opened as the inherited gateway opens it:

```powershell
& "D:\memory-ascent-bc1-03-numerical-successor-target\release\bc1-03-numerical-gateway.exe" --database "C:\path\to\bc1.sqlite" --numerical-store "C:\path\to\vector.sqlite"
```

Phase probe. It creates its own stores under `--work`:

```powershell
& "D:\memory-ascent-bc1-03-numerical-successor-target\release\numerical_phase_probe.exe" --work "D:\memory-ascent-bc1-03-numerical-successor-phase" --receipt "C:\code land\clean-rust\experiments\memory-ascent-bc1-03-numerical-successor-v01-20261206\receipts\PHASE-PROBE.json"
```

Diagnostic stack for the inherited engine suite only (R-16). Not needed for the gateway:

```powershell
$env:RUST_MIN_STACK = "16777216"
```

## Lockfiles and toolchain

- II-02D workspace `Cargo.lock`: `35aa83d4…` (v01) → `e2c7bda3…`. Only change: one added `"rusqlite",` line in `memory-ascent-vector`'s dev-dependencies, for the G2-1 controls. Same version and features as `memory-ascent-bc1-02` (`=0.43.0`, bundled, backup, blob), so no second SQLite build is introduced.
- Successor `Cargo.lock`: `a3a22fb5…` (new). Seeded from the II-02D lock and extended by cargo.
- Toolchain: rustc and cargo 1.96.0 (the only qualified compiler). Resolver 3.

## Not claimed

- No universal latency, recall or memory figure. Timings are single-host runs on a shared machine.
- No performance acceptance and no optimization adopted.
- No global exact top-k under refinement (R-05).
- No cross-host restore (R-13). No crash-consistency claim beyond the in-process interrupted-publication control.
- No parity claim on any real embedding population (R-14).
- No QJL claim. No reopening of TurboQuant Refinery or Foundry.
- No Job-object claim for the sibling harness.
- No claim of 1.89 compatibility.
- No push, deploy or remote publication. No evidence is promoted to owner-accepted or production authority.

## Decisions for the owner

1. **F-08.** Confirm the rust-version declaration (1.89 in II-02D, 1.85 in the successor core), and whether a 1.89 build is required.
2. **R-11.** Confirm the newly-introduced classification of the two engine test files, and where they belong.
3. **R-02.** Decide whether the successor's Job-object mechanism meets the requirement before adoption.
4. **R-16.** Decide whether the inherited engine suite sets `RUST_MIN_STACK`.
5. **R-09.** Decide whether the per-call integrity verification contract should change. Any reduction of the integrity-phase cost changes that contract.

## Library registration

Pending. See `receipts/LIBRARY-REGISTRATION.json` once the registration step has run. Registration records proposed research evidence only. It does not verify, promote or authorize production use.

## Known issues

- `cargo fmt --all` fails on Windows with a path-length error (os error 206). The per-package check is clean.
- The successor core's `rust-version = 1.85` is inherited and was not changed. Compatibility with 1.89 is not established.
- Both the II-02D and successor folders are untracked in this branch's index. The manifest hashes are the authority for what was built.
