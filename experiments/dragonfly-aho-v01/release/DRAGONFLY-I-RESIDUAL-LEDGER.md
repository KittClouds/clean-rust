# DRAGONFLY-I-RESIDUAL-LEDGER

Campaign: dragonfly-aho-v01 · Disposition at DA-06, 2026-12-06 · Directive §67 (no required responsibility inside the accepted scope may remain materially unresolved) and §71.

Status vocabulary: `CLOSED` (resolved by evidence or decision), `ACCEPTED_SCOPED` (owner accepted the limitation, which is stated in the contract), `OPEN_OWNER` (needs an owner decision), `OPEN_RECORDED` (known, measured, not gating), `DEFERRED` (not evaluated, by decision).

## A. From the DA-03 treatment campaign

| ID | Residual | Status | Notes |
|---|---|---|---|
| R-01 | W2 dense-output leftmost scan misses T-SCAN. DA-03 ledger 2.64× at 25,000; DA03-PROD receipt 2.75×; final shipping run 3.10×. | `ACCEPTED_SCOPED` | The owner accepted the miss as a scoped limitation in DA-06. It is not relabelled PASS. The scan path of the kernel is unchanged since DA-03 (the DA-04 and DA-05 kernel changes touch only `verify_structure`). The spread of 2.64 to 3.10 across runs on this host is not controlled further. Option R3 (independent double-array) is not admitted: the owner decided no R3. |
| R-02 | Overlapping mode is 1.7× to 2.2× Daachorse `Standard` on W0, W2, W4 and W5 at 25,000. | `OPEN_RECORDED` | Not a frozen target. Output-volume bound (W5 emits 764 million occurrences). Stated in the contract. |
| R-03 | Production port of R2 into `dragonfly-aho`. | `CLOSED` | Parity, fault modes and tests pass (`DRAGONFLY-PRODUCTION-PORT-V01.md`). |
| R-04 | Prefilter (AHO-05) not evaluated. | `DEFERRED` | Owner decision: no further prefilter experiments. |
| R-05 | Consumer lexicon not measured. | `CLOSED` | Measured in DA-04, DA-05 and DA-06 with Alex-shaped surfaces at 200,000. The R05 lineage is checked on one registry and one text (R-DA06-R05-01 below). |

## B. From DA-04 (Chrysalis integration)

| ID | Residual | Status | Notes |
|---|---|---|---|
| R-DA04-01 | Recognition-relevant upsert copies the catalog for each change set: 488 ms (DA-04), 518 ms (DA-05), 501 ms median of four DA-06 accounting runs (429 to 561 ms); metadata-only 459 ms median (441 to 484 ms). | `ACCEPTED_SCOPED` | Owner decision D-02: copy-on-write accepted for the initial release; batch mutation recommended. Stated in the guide and the contract. A catalog redesign is a future investigation. |
| R-DA04-02 | Bulk load of 200,000 surfaces: about 18 s, superlinear (0.43 s, 4.2 s, 18.7 s at 25k, 100k, 200k). | `OPEN_RECORDED` | Not gated by the release, as decided. Paid once. Stated in the contract. |
| R-DA04-03 | T-REUSE digest share at 200,000. Ratio of medians 4.44% to 4.92% across the post-change accounting runs; the per-round maximum reaches 5.53%. | `OPEN_OWNER` | The owner has not decided the reading of the 5% bound. The release reports the ratio-of-medians reading as PASS_SCOPED and records the per-round figure. The digest is skipped on every fast path. |
| R-DA04-04 | Retained generation is 735 bytes per surface at 200,000 (147 MB), not split between automaton and inventory. | `CLOSED` | Split in DA-06 accounting: automaton 21.7 MB, inventory 125.2 MB, surface records 50.2 MB (transient), for the accounting inventory. The DA-06 figures are the authority. |
| R-DA04-05 | KeyLimit refusal untested. | `CLOSED` | Tests in `resource_refusal.rs` (four KeyLimit and BatchTooLarge cases) and the DA-06 lifecycle run, which observed `KeyLimit { keys: 200001, max: 200000 }` after the renewals. Owner decision D-03. |
| R-DA04-06 | Interrupted publication modelled, not injected. | `OPEN_RECORDED` | Covered in part by `bulk_finish_failure.rs` (a failed bulk finish keeps the batch committed and visible) and `cancelled_mutation.rs` (a mutation that fails midway rolls back). A process-kill injection was not run. |
| R-DA04-07 | Authority split between map and catalog. | `CLOSED` | Owner decision D-04. |

## C. From DA-05 (renewal)

| ID | Residual | Status | Notes |
|---|---|---|---|
| R-DA05-01 | Identifier retention across change sets. | `CLOSED` | Owner decision D-01, Option A. Retired identifiers are not recycled within a store lifetime. Not durable across stores. |
| R-DA05-02 | A full build trusts the ledger's fingerprint instead of re-deriving it. `check_coherence` derives and compares; a random-sequence test runs both directions. | `ACCEPTED_SCOPED` | Stated in the contract: the fingerprint is a change-detector and is collision-limited (linear XOR; not authentication). |
| R-DA05-03 | Delta disposition. | `CLOSED` | `DELTA_NOT_REQUIRED`, owner decision D-05, with reopen conditions. |

## D. Raised by DA-06

| ID | Residual | Status | Notes |
|---|---|---|---|
| R-DA06-MEM-01 | The envelope's construction-memory target (observed peak at most 1.5 GiB at 200,000) has two readings. Heap peak of compilation: 177 MB above baseline (kernel) and 109 MB (Chrysalis compile transient). Process working set: 877 to 1,652 MiB during the sustained run (0.86 to 1.61 GiB), and 1,696 to 1,704 MiB after the renewals in the four accounting runs (1.66 GiB). Both figures include the bulk-load residue. | `OPEN_OWNER` | The owner must choose the measure. Both are reported. The release does not lower the target. |
| R-DA06-R05-01 | Consumer-side filters (whole-word boundaries, capital rule, authority ordering) are needed before any R05-compatible adoption. | `OPEN_OWNER` | Owner decides whether an R05-compatible adapter is wanted. Not built. |
| R-DA06-MUT-01 | Under sustained load the writer completed 545 mutations (446 applied) in 1,132 s while the publisher ran concurrently. Isolated single upserts measured 0.44 to 0.56 s. | `ACCEPTED_SCOPED` | Consequence of D-02. The sustained run used a mixed mutation stream. Batch mutations are the supported pattern. |
| R-DA06-MET-01 | The 640 ms metadata-only upsert figure in D-02 was not reproduced. Measured 441 to 484 ms across the four post-change accounting runs, with a median of 459 ms. | `OPEN_RECORDED` | The decision text is kept as given. The measured figure is recorded beside it. |
| R-DA06-DIG-01 | Recognition fingerprint is collision-limited and linear. | `ACCEPTED_SCOPED` | Documented in the contract (section 9) and the qualification report. Not proof, not authentication. |
| R-DA06-W2-01 | Dense-output T-SCAN (W2) is not met. | `ACCEPTED_SCOPED` | Same as R-01. The contract excludes a performance claim for this workload. |
| R-DA06-SUS-01 | Sustained run: see the qualification report section 6 for the measured result, the bounds and any stalls. | `CLOSED` | All sustained verdicts pass: 0 panics, 0 stalled windows, at most 2 live generations, growth ratios 0.994 to 1.001, final currency `Current` and equal to the from-scratch derivation. Receipt `receipts/DA06-SUSTAINED-200000-V01.json`; atlas section 6.1. |
| R-DA06-SMOKE | A 30-second smoke run of the sustained harness was used to check the harness. Its receipt was overwritten by the 15-minute run. | `CLOSED` | Development check only. Not a qualification run. Not registered. |
| R-DA06-ALLOC-01 | The kernel's scan path is allocation-free in steady state for leftmost scans (0 allocations). The Alex adapter's `scan` allocates per call (canonicalization, scratch, result vector). | `OPEN_RECORDED` | Not a frozen target. The kernel target T-ALLOC is met. Consumers on hot paths should use the kernel directly. |
