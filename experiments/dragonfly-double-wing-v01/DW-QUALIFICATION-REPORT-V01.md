# DRAGONFLY I · Double Wing · DW-01 qualification report (v01)

Directive `DRAGONFLY-I-DW-01-V01` · campaign `dragonfly-double-wing-v01` · frozen contract `contracts/DW-00-FROZEN-CONTRACT-V01.md`

Review: AI-only (one reviewer, Claude Code on Haiku 5.5). No human adjudication. No independent verification. Owner acceptance is pending. Evidence is exploratory and proposed. Nothing here grants authority or authorises production use.

## 1. Disposition

**`DRAGONFLY_DOUBLE_WING_TARGET_NOT_MET`**

DW-PG2 (W2, leftmost-longest, Double Wing / Daachorse 0.4.1 ≤ 1.50) remains above the limit after the correction cycle: 1.702 at 25,000 patterns and 2.016 at 200,000 patterns. The contract's terminal rule applies. The correct implementation is preserved as research evidence under the research identity `dragonfly-aho-dw-research-v0.2.0`. R2 (`dragonfly-aho`) remains the qualified incumbent. No production tag is created. The research tag `dragonfly-i-v0.2.0-double-wing-research` is local only.

The gate was not waived. It was not recomputed, relaxed or reinterpreted.

## 2. Gate results

| Gate | Limit | Measured | Verdict |
|---|---|---|---|
| DW-PG1 W0 DW / Daachorse 0.4.1 | ≤ 1.50 | 1.374 at 25K (screen-03); 1.039 at 200K (confirm-V02) | PASS |
| DW-PG2 W2 DW / Daachorse 0.4.1 | ≤ 1.50 | 1.702 at 25K (screen-03); 2.016 at 200K (confirm-V02) | **FAIL** |
| DW-PG3 W1 DW / R2 (regression guard) | ≤ 1.20 | 2.450 at 25K (screen-03) | **FAIL** |
| DW-PG4 W4, DW-PG5 W5 | reported, no gate | not run in this cycle | not measured |
| Construction, 200,000 patterns | ≤ 2.0 s | DW 0.942 s (median of 5 builds, release) | PASS |
| Retained memory DW / Daachorse 0.4.1 | ≤ 2.0 | 1.392 at 25K; 1.398 at 200K | PASS |
| Steady-state scan allocations (W0, W2) | 0 | 0 for all engines at 25K and 200K | PASS |
| Verification parity (all engines vs R2) | 0 mismatches | W0, W1, W2 at 25K; W0, W2 at 200K; all engines agree | PASS |
| DA-06 reproduction (25K) | reproduces | W0 and W2 reproduce the DA-06 digests and counts | PASS |
| Unit tests, parity tests, doctest | pass | 16 unit, 4 parity, 1 doctest | PASS |
| Fault suite | mode 0 clean; faults 1–9 detected | mode 0 clean; detections 287–571 of 600 per mode | PASS |
| clippy `-D warnings` (default, `fault-injection`, `diagnostics`) | clean | clean | PASS |
| rustfmt check | clean | clean after formatting this crate | PASS |
| Chrysalis adapter and lifecycle (DW-03) | — | not built (see section 8) | not performed |

Three scan gates were measured: DW-PG1 passes; DW-PG2 and DW-PG3 fail.

## 3. Corrections applied

Two corrections were applied. The contract prefers one. The second is recorded here as a construction defect fix, with its measured cause. The owner decides whether it counts against the one-correction preference.

**C1 · lazy pattern-id resolution in leftmost arbitration (performance).** A head-hit candidate now carries the pattern index. The caller's pattern id is read only when the candidate is delivered, so candidates that lose arbitration never touch the id table. Effect at 25K, W2: DW / Daachorse 0.4.1 went from 1.746 (screen-01) to 1.645 (screen-02). W0 stayed at about 1.40. The frozen representation is unchanged. Tests and the fault suite pass with identical detection counts.

**C2 · placement cursor reset to a freshly opened block (construction defect).** Construction refused 200,000 patterns with `PackingExhausted { blocks: 524290, max_blocks: 524289 }` (attempts 01 and 02). A size probe then showed erratic block growth in the envelope range. Before the fix, 100,000 patterns opened 271,027 blocks at 0.9% fill, and 150,000 and 200,000 were refused.

- Mechanism (supported by the outcome, not by an instrumented trace): the 16-block probe window stalled on front blocks that cannot take a wide fan-out. A newly opened block was appended at the tail, behind the window, and the cursor never moved to it. Each later wide parent then opened another nearly empty block.
- Fix: after a block is opened, the cursor points at it, so the probe window starts where the free space is.
- Effect: fill is 0.94 at every size from 25,000 to 200,000 patterns. Blocks grow linearly, 673 at 25K and 5,242 at 200K. The 200K build takes 0.77 s in the size probe and 0.94 s as a median of 7 in the confirmation.
- Parity is unchanged, because the scan semantics did not change. The digests and match counts at 25K and 200K agree across all engines.

Also tried and reverted: a close-when-exhausted rule in `commit`. It produced the same refusal. It was a no-op: every used base in a block has at least one occupied slot in that block, so a block with all bases used is already full. It is not in the code.

Harness correction (not a kernel correction): the DA-06 reproduction check compared 200,000-pattern runs against 25,000-pattern references, so `all_engines_agree` was false while every engine agreed. The check is now applied only at 25,000 patterns. The earlier 200K receipt is kept as `DW-CONFIRM-200K-V01-SUPERSEDED-REPRO-CHECK.json`. Its timings are valid, but its verdict is superseded.

## 4. Deviations from the frozen contract text

- The contract names `PROBE_BLOCKS = 32`. The code uses `OPEN_PROBES = 16` with a rotating cursor. The frozen contract file was not edited. This section is the record.
- The cursor reset in C2 is an implementation rule that the frozen text does not state.
- Two corrections were applied, as described in section 3.

## 5. Performance atlas

Ratios are medians, 3 warm-ups and 7 observations, 8 MiB text, Windows 11, AMD Ryzen 7 5800X3D, Rust 1.96.0. Figures are from receipts.

| Run | Patterns | Code state | W0 DW/D04 | W1 DW/R2 | W2 DW/D04 | Retained DW/D04 | Construction DW |
|---|---|---|---|---|---|---|---|
| screen-01 | 25,000 | before C1, C2 | 1.394 | 2.391 | 1.746 | 1.375 | 0.051 s |
| screen-02 | 25,000 | C1 | 1.400 | 2.664 | 1.645 | 1.375 | 0.046 s |
| screen-03 | 25,000 | C1, C2 | 1.374 | 2.450 | 1.702 | 1.392 | 0.046 s |
| confirm-V02 | 200,000 | C1, C2 | 1.039 | not run | 2.016 | 1.398 | 0.942 s |

Run-to-run variation is material. The W0 ratio measured 1.18 in the three-repetition diagnostic and 1.37–1.40 in the seven-observation screens. The W2 ratio stayed between 1.65 and 1.75 across the 25K screens and reached 2.02 at 200K. The verdict does not depend on this noise: DW-PG2 is above 1.50 by a wide margin.

The W2 medians on the other engines are: R2 0.275 s, Daachorse 0.4.1 0.102 s and Daachorse 5.1.0 0.107 s (screen-02). At 200K, W2 is DW 2.016 × Daachorse 0.4.1.

## 6. Residual analysis and growth

Diagnostic runs (3 repetitions, pre-C1, pre-C2) decompose the leftmost path.

| Run | Patterns | W2 transition walk | W2 leftmost | W2 Daachorse 0.4.1 leftmost | walk / D04 | leftmost / D04 |
|---|---|---|---|---|---|---|
| DW-DIAG-01 | 25,000 | 0.157 s | 0.179 s | 0.103 s | 1.53 | 1.75 |
| DW-DIAG-02 | 2,500 | 0.085 s | 0.112 s | 0.067 s | 1.26 | 1.67 |

- The transition walk is most of the W2 cost. Arbitration adds about 15% on top of the walk at 25K and about 32% at 2,500.
- The walk's cost grows about 1.84× from 2,500 to 25,000 patterns, against 1.53× for Daachorse. The 16-byte slot footprint therefore contributes, but the gap is already 1.67× at 2,500 patterns, so footprint alone does not explain it.
- W1: the Double Wing transition makes about 1.57 probes and 0.57 failure hops per byte. R2's dense shallow rows (one load per byte at depth ≤ 2) dominate this workload. Not corrected in this cycle.

Pre-C2 growth observed on the console from the C1 kernel, not saved as a receipt: 25K 664 blocks (fill 0.954); 50K 1,317 (0.953); 60K 47,244 (0.032); 70K 184,404 (0.009); 75K 260,550 (0.007); 80K 2,304 (0.867); 85K 2,326 (0.911); 90K 2,356 (0.951); 100K 271,027 (0.009); 150K and 200K refused.

Post-C2 growth, saved in `receipts/DW-SIZE-SWEEP-V01.txt`: 25K 673 (0.941); 50K 1,335 (0.940); 100K 2,644 (0.940); 150K 3,937 (0.942); 200K 5,242 (0.938).

## 7. Limitations

- One host. Timing variation between runs is material (section 5).
- Synthetic Alex-shaped lexical inventory, from the DA-03 generator reused by path. Not production surface data.
- W4 and W5 were not run. DW-PG4 and DW-PG5 are reported gates, not measured here.
- No formal clean-room claim (contract section 4). Source exposure is as stated in the contract.
- AI-only review. No independent replay.

## 8. DW-03 and the owner decision

The Chrysalis adapter (`dragonfly-aho-dw-chrysalis`) and its lifecycle exercise were not built. DW-PG2 failed, and the disposition is research-only. The adapter exists to integrate a production-qualified kernel. Building it now would not change the disposition and would add production-facing surface to a kernel that did not qualify. This is a scope decision, and the owner can overturn it.

The owner has two options.

1. Accept `DRAGONFLY_DOUBLE_WING_TARGET_NOT_MET` as the terminal disposition. R2 stays the incumbent.
2. Authorise a new correction cycle aimed at the W2 transition path. The likely first target is the hot-slot footprint, 16 bytes to 8 bytes, which changes the frozen representation and needs an amendment. A separate W1 decision is needed too, because R2's dense shallow rows are the reason DW-PG3 fails.

## 9. Evidence index

Hashes are in `receipts/DW-RELEASE-MANIFEST-V01.sha256`. The budget ledger is `receipts/DW-BUDGET-LEDGER-V01.json`. Totals: 212.974 s recorded process time, 85.372 s screen-class, 127.602 s confirmation-class, against allowances of 900 s total, 120 s screen and 180 s final confirmation. Diagnostic rows did not record wall time and are named as such in the ledger.

Receipts: `receipts/smoke/DW-SMOKE-25000-W0W2.json` (superseded), `receipts/smoke/DW-SMOKE-25000-W0W2-v2.json` (superseded), `receipts/DW-SCREEN-01-25000-V01.json`, `receipts/DW-DIAG-01-25000-V01.json`, `receipts/DW-DIAG-02-2500-V01.json`, `receipts/DW-SCREEN-02-25000-LAZYID-V01.json`, `receipts/DW-CONFIRM-200K-ATTEMPT-01-FAILED.json`, `receipts/DW-CONFIRM-200K-ATTEMPT-02-FAILED.json`, `receipts/DW-SIZE-SWEEP-V01.txt`, `receipts/DW-SCREEN-03-25000-V01.json`, `receipts/DW-CONFIRM-200K-V01-SUPERSEDED-REPRO-CHECK.json` (superseded verdict), `receipts/DW-CONFIRM-200K-V02.json`.
