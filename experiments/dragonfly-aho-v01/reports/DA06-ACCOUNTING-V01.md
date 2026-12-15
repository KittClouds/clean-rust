# DA-06 Resource and Reuse Accounting (V01)

Status: DA-06 measurement report. Scope: the production candidate at the consumer envelope, 200,000 surfaces. AI-only engineering review; no human adjudication is claimed.

Receipt: `receipts/DA06-ACCOUNTING-200K-V01.json` holds four post-change runs (the authoritative set) and two pre-change runs used for the digest-share comparison. Harness: `chrysalis-harness/src/bin/da06_accounting.rs`, run as `cargo run --release --bin da06_accounting -- 200000`. Host: AMD Ryzen 7 5800X3D, 31.9 GiB RAM, Windows 11 Pro, `x86_64-pc-windows-msvc`, rustc 1.96.0.

Method. Component bytes are deltas of live heap from a counting global allocator inside the measurement harness. The harness is not production code; production crates keep `#![forbid(unsafe_code)]`. Working set is sampled from the operating system at named checkpoints and is a separate series. Surfaces are Alex-shaped synthetic labels (three lowercase ASCII tokens with a numeric token). Component figures are deterministic: they were identical across all runs. Timings vary with host load; the ranges below are across the four post-change runs.

## 1. Resource accounting

### 1.1 Components at 200,000 surfaces

| Component | Bytes | MiB | Per surface | Lifetime |
|---|---:|---:|---:|---|
| Store (Chrysalis map and catalog, as retained) | 438,463,124 | 418.2 | 2,192 B | retained for the store's life |
| Surface records (build input) | 50,217,118 | 47.9 | 251 B | transient; dropped at the end of the build |
| Inventory (Alex inventory the automaton is compiled from) | 125,200,030 | 119.4 | 626 B | retained per generation |
| Automaton, measured | 21,686,028 | 20.7 | 108 B | retained per generation |
| Automaton, kernel-reported `retained_bytes` | 21,686,180 | 20.7 | 108 B | the kernel's own report; 152 B above the measured figure |
| Kernel states / transitions / outputs | 866,089 / 866,088 / 200,000 | | | from `Automaton::stats` |
| Construction transient (peak above live heap at compile start) | 108,898,112 | 103.9 | | transient, during compilation |
| Generation retained (renewal candidate: inventory and automaton) | 146,886,493 | 140.1 | | retained per generation |
| Generation retained (probe of an identically built generation) | 146,886,058 | 140.1 | | agrees with the candidate within 435 B |
| Temporary coexistence, serving plus candidate | 293,772,551 | 280.1 | | transient during renewal; the serving generation's bytes are the probe figure |
| Publication peak above live heap (validation and installation) | 25,753,139 | 24.6 | | transient, during publication |

The store load of 200,000 entries in batches of 4,096 took 16.0 to 20.9 s across the four runs. That is the recorded bulk-load residual R-DA04-02, not a memory figure.

Notes on the measurement:

- The construction transient is measured from the live heap when compilation starts. That baseline includes the store, the inventory and the surface records, which are still alive during compilation. The figure is the transient cost of compiling, not the retained automaton. An earlier harness key `construction_peak_above_inventory_bytes` held this number under a misleading name; the key is renamed in the receipt.
- The serving generation's bytes in the coexistence figure come from the probe generation, which has identical content. The candidate bytes are measured directly. The two agree within 435 B.
- The publication peak includes the validation of a fresh candidate: structural verification, both digests and installation.

### 1.2 Host working set (separate series; not an allocator measurement)

| Checkpoint | Working set, MiB (four runs) |
|---|---|
| Start | 4.9 to 5.0 |
| After store load | 668.3 to 672.6 |
| After kernel build | 733.3 to 734.9 |
| After nine renewal rounds | 1,696.4 to 1,702.0 |

The working set is not decomposed. Its growth during the renewal rounds (about 960 MiB) is well above the live-heap peak the harness observed during those rounds, about 0.87 GB (about 0.81 GiB). That peak comprises the store, a serving generation, a candidate with its records and its compilation transient, and publication. The likely explanation is memory the Windows heap keeps committed after frees and high-water transients, but this was not measured separately. It is recorded as residual R-DA06-MEM-01.

### 1.3 Declared limits and where they are enforced

| Limit | Value | Enforced by | Evidence |
|---|---|---|---|
| Pattern length (kernel) | 256 bytes | kernel, `BuildError::PatternTooLong` | kernel tests; `resource_refusal.rs` (kernel refusal path) |
| Pattern population (kernel) | 200,000 | kernel, `BuildError::TooManyPatterns` | kernel tests; `resource_refusal.rs` |
| Total pattern bytes (kernel) | 64 MiB | kernel, `BuildError::TotalPatternBytesExceeded` | `resource_refusal.rs` |
| State count (kernel) | 2^26 | kernel, `BuildError::StateLimitExceeded` | `resource_refusal.rs` |
| Live keys (store) | 200,000 (`MAX_LIVE_KEYS`) | store, `StoreError::KeyLimit`, before any write | `resource_refusal.rs` |
| Bulk batch (store) | 4,096 keys (`MAX_BULK_KEYS`) | store, `StoreError::BatchTooLarge`, before any write | `resource_refusal.rs` |
| Surfaces per build | 200,000 (`BuildLimits::CONSUMER`) | build, `BuildFailure::ResourceRefused`, before compilation | `resource_refusal.rs` (surface-count refusal test, see §4) |
| Surface length at admission | 256 bytes (Alex profile) | admission, `Refusal::TooLong`; refused surfaces are not stored | `resource_refusal.rs` |
| Retained generations | two published plus one building (envelope §2) | **consumer responsibility**: the library does not refuse a build because readers hold an old generation | not enforced by the library |
| Matches per scan | caller budget (`Budget`), reported as `StopReason` | kernel, typed completion | kernel tests |
| Input bytes per scan | 1 GiB | kernel, `ScanError::InputTooLarge` | kernel tests |

Every store refusal returns a typed error before any write, and the committed state, revision, fingerprint and serving generation are unchanged afterwards (`resource_refusal.rs`). The one limit the library does not enforce is the retained-generation count, which belongs to the consumer and is stated in the production contract.

### 1.4 Memory target

The envelope (§2) states a construction-memory target of an observed peak of at most 1.5 GiB at 200,000 patterns. The live heap stayed below that target throughout the run: the largest live-heap figure observed is about 0.87 GB (about 0.81 GiB). The process working set after the renewal rounds, 1.70 GiB, is above 1.5 GiB. The envelope does not say whether the 1.5 GiB target applies to the process working set or to the live heap. The question is recorded as residual R-DA06-MEM-01 for owner decision, not as a pass or a fail.

The competitive memory target T-MEM (retained memory at most 2.0 times Daachorse 0.4.1) is measured separately in the final performance run (see the qualification report).

## 2. Reuse accounting

### 2.1 Fingerprint decision

The store keeps a 128-bit recognition fingerprint: the XOR of per-surface and per-bucket-member contributions, maintained under the writer lock (`store.rs`). Its use is collision-limited. Equal fingerprints mean equal digests up to a 128-bit collision. The fingerprint decides whether a renewal is needed. It is not a proof of recognition equality and not an authentication mechanism. Digests remain the independent verification for any new recognition object (`generation.rs`). `Snapshot::check_coherence()` recomputes the fingerprint and the member counts from the surfaces and compares them with the ledger; the random-sequence test runs it after every mutation.

### 2.2 Digests computed and digests skipped

| Path | Digests computed | Notes |
|---|---|---|
| Unchanged batch (fingerprint equal) | none, by construction | `assemble` returns before `inventory_digest` and `bundle_digest` are called. No digest counter is instrumented in production code; the claim rests on the code path. |
| Metadata-only batch (casing change, fingerprint equal) | none, by construction | Same fast path. The redundant publication compares shared objects and does not recompute. |
| Renewal batch (recognition change) | inventory digest and bundle digest, on the candidate | The only path where digests are computed for a new recognition object. Measured in §2.3. |
| Publication of a new candidate | both digests and structural verification (`verify_structure`) | Validation cost is reported separately (§2.3). |

Rule applied: the fast path is not reported as a faster digest computation. It avoids digest computation altogether, and the renewal-path digest cost is measured where the digests are computed.

### 2.3 Renewal path at 200,000 surfaces

Nine renewal rounds per run. Each round changes one label, so a new automaton is required. The round builds a candidate with `build_reusing`, times the two digests on it (five repetitions, median kept), verifies its structure, and publishes a fresh candidate through full validation.

Four post-change runs (block-staged digest input, §2.6):

| Measure | Range across runs | Notes |
|---|---:|---|
| Renewal build (`build_reusing`, automaton recompiled), median of rounds | 722 to 964 ms | includes inventory and compilation |
| Digests, inventory plus bundle, median of rounds | 32.5 to 47.5 ms | timed on the candidate |
| **Digest share, ratio of medians** | **4.44 % to 4.92 %** (median 4.59 %) | the criterion is at most 5 % |
| Digest share, median of per-round shares | 4.46 % to 4.68 % | |
| Digest share, per-round range | 3.96 % (minimum) to 5.53 % (maximum) | single rounds exceed 5 %; the criterion concerns the typical round |
| Structural verification (`verify_structure`), median | 56.7 to 69.0 ms | part of validation |
| Publication with full validation, median | 91.8 to 113.3 ms | verification plus digests plus installation |
| Recognition-relevant upsert, median of nine | 428.6 to 560.8 ms | the renewal mutation; compare with 518 ms in the DA-05 economics record |
| Metadata-only upsert, median of nine | 440.6 to 483.7 ms | compare with the 640 ms figure in the owner's acceptance text, which these runs do not reproduce |

The T-REUSE criterion is a digest cost of at most 5 % of the renewal build at 200,000 surfaces. It is met in all four post-change runs, with ratios of medians from 4.44 % to 4.92 %.

Pre-change evidence. Before the block-staged digest input (§2.6), the same nine-round method gave digest shares of 4.90 % (median of rounds, one run), 5.07 % (one run), and ratios of medians of 5.05 % and 5.06 % (two runs with five digest repetitions). Those figures sat on the 5 % boundary. The change lowered the post-change ratios, but the two groups overlap within the run-to-run spread on this host. The change is therefore not shown to be the cause of the lower share. What is shown is that the criterion is met in every post-change run, with a worst case of 4.92 %.

The reading of the criterion (the digest of the whole bundle against the whole renewal build) was not decided by the owner. The measured figures are reported under the reading as written: digest time as a share of renewal build time at 200,000 surfaces. Residual R-DA04-03 records the reading for owner confirmation.

### 2.4 Unchanged and metadata-only fast paths

| Measure | Result |
|---|---|
| Unchanged batch build, median of 41 | 0.0001 ms (at the timer's resolution) |
| Metadata-only batch build, median of 41 | 0.0001 ms (at the timer's resolution) |
| Metadata-only publication (shared-object validation, redundant), median of 41 | 0.0001 ms (at the timer's resolution) |
| Automaton recompiled for an unchanged or metadata-only batch | 0 (asserted for all 82 builds) |
| Inventory identity retained for an unchanged batch | yes (`Arc::ptr_eq` asserted for all 41 builds) |

The fast-path medians are at the timer's resolution. They show that the fast paths cost no measurable time. They do not give a precise figure.

### 2.5 Mutation cost (owner decision D-02)

The owner accepted the copy-on-write catalog for the initial release. The measured mutation costs at 200,000 surfaces are in §2.3: a recognition-relevant upsert at 429 to 561 ms and a metadata-only upsert at 441 to 484 ms across the four runs. The DA-05 record gave 518 ms for the recognition-relevant upsert, which these runs are consistent with. The 640 ms figure for a metadata-only upsert in the owner's acceptance text is not reproduced; these measurements put it nearer 460 ms on this host. Batch mutation is recommended for large populations.

### 2.6 Block-staged digest input (engineering correction)

The digest input was previously collected in one buffer sized from an estimate and hashed once. It is now staged in 64 KiB blocks, each hashed incrementally, with a single `Stream::new()` and no size estimate. The byte stream is unchanged, so digest values are unchanged (BLAKE3 incremental and one-shot hashing agree; a unit test asserting this is added in the final test pass). Its effect is to remove the allocation of the whole digest input, which was tens of megabytes at 200,000 surfaces. That lowers transient memory during renewal. The memory reduction is estimated from the buffer size, not measured.

## 3. Summary of what this accounting supports

- Component memory is separated by lifetime. The retained cost of one generation at 200,000 surfaces is 140.1 MiB (inventory plus automaton). Two coexisting generations during renewal cost 280.1 MiB, on top of the 418.2 MiB store.
- The kernel's retained-bytes report agrees with the allocator measurement to 152 bytes.
- Every declared limit is either enforced by the library with a typed refusal before any write, or is a named consumer responsibility (retained generations).
- The renewal digest share is 4.44 % to 4.92 % in every post-change run, under the 5 % criterion. Single rounds exceed 5 % (maximum 5.53 %).
- The fast paths compute no digests and recompile no automaton. Their timings are below the timer's resolution.
- Host working set grows well beyond the live heap during renewal. The cause is not decomposed (R-DA06-MEM-01).

## 4. Known gaps in this accounting

- The surface-count refusal (`BuildFailure::ResourceRefused`) is enforced before compilation. A dedicated test is added in the final test pass (`resource_refusal.rs`). Until it passes, the claim rests on the code path alone.
- The construction-memory target's reading (process working set versus live heap) is for the owner (R-DA06-MEM-01).

## 5. Residuals created or confirmed by this report

| ID | Residual | Owner decision needed |
|---|---|---|
| R-DA06-MEM-01 | Process working set (1.70 GiB after renewals) exceeds the live-heap peak (about 0.81 GiB); not decomposed; the envelope's 1.5 GiB construction-memory target does not say which measure it applies to | yes: which measure the 1.5 GiB target applies to |
| R-DA04-03 | T-REUSE digest-share reading: met in every post-change run (4.44 % to 4.92 % ratio of medians), with single rounds above 5 % | yes: confirm the reading of the criterion |
| R-DA04-02 | Bulk load of 200,000 entries takes 16 to 21 s (batches of 4,096); recorded superlinear behaviour | not gated by this release (owner decision D-02 context) |
