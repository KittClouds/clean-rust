# CHRYSALIS-V02-CLOSEOUT

Directive: `LEXICON-CHRYSALIS-V02` · Branch: `lexicon-chrysalis-v02-2026-12-05`
Candidate: `rust/incremental-fst` (standalone; not integrated; not pushed)

## 1. What was done

| Part | Status | Where |
|---|---|---|
| CH-00 audit, anatomy, baseline, negative controls | done (prior pass) | `ch00/CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md` |
| CH-01 coherent checkpoint (F1) | done | `v02/CHRYSALIS-CHECKPOINT-RECEIPT-V01.md` |
| CH-02 validated restore, checked addressing (F2, F3, F15) | done | `v02/CHRYSALIS-ADMISSION-CONTROLS-V01.md` |
| CH-03 mmap safety split, owned activation (F7) | done | `v02/CHRYSALIS-MMAP-SAFETY-AUDIT-V01.md` |
| CH-04 mutation outcome, rollback, metrics (F8, F9) | done | `v02/CHRYSALIS-MUTATION-OUTCOME-CONTRACT-V01.md` |
| CH-05 redundant ops and cancellation (F4, F5, F6) | done | shell contract §2 S2; atlas §1 |
| CH-13 non-blocking streams (F10) | done | shell contract S6 |
| F11 `len` without a walk | done | atlas §1 |
| Quickening: base-relative buffer, compaction | done | `v02/QUICKENING-ATLAS-V01.md` |
| CH-06 borrowed keys (F13) | partial: `insert` takes `AsRef<[u8]>` | shell contract R6 |
| CH-07 compact span layout | **not done** | shell contract R4 |
| CH-10 automaton prefix narrowing (F12) | **not done** | shell contract R2 |
| FST base validation (F14) | **not done**, documented as trust boundary | shell contract R1 |
| V02-C Metabolism (conditional consolidation policy) | **not implemented in this pass** | — |

## 2. Verification

| Check | Command | Result | Receipt |
|---|---|---|---|
| all features, release | `cargo test --all-features --release` | 50 passed (5 rollback, 19 e2e, 21 contract, 3 differential, 2 doctests) | `receipts/v02-test-all-features-release.log` |
| no default features, release | `cargo test --no-default-features --release` | 41 passed (serde-gated tests excluded) | `receipts/v02-test-no-default-features-release.log` |
| all features, debug (overflow checks on) | `cargo test --all-features` | 50 passed | `receipts/v02-test-all-features-debug.log` |
| clippy, all features, `-D warnings` | `cargo clippy --all-targets --all-features --release -- -D warnings` | exit 0 | `receipts/v02-clippy-all-features.log` |
| clippy, no default features, `-D warnings` | `cargo clippy --all-targets --no-default-features --release -- -D warnings` | exit 0 | `receipts/v02-clippy-no-default-features.log` |
| matched-trace benchmark, 7 runs each | `bench_trace` (identical source in both crates) | see atlas §2 | `receipts/bench-*-matched-trace-7run.log` |
| source identity | sha256 of V02 `src/ tests/ examples/ Cargo.toml Cargo.lock` | 22 files | `receipts/v02-source-manifest.sha256.txt` |

**Toolchain and later runs (correction, 2026-12-05; reconciliation section 12, item 7).** The runs used `rustc 1.96.0 (ac68faa20 2026-05-25)` and `cargo 1.96.0 (30a34c682 2026-05-25)` on `stable-x86_64-pc-windows-msvc`. Section 7 records how this was checked. The table above is the first closeout run and is kept as written. The N1 and N9 fix passes later added tests. Their runs are:

| Run | Receipt | Result |
|---|---|---|
| N1 fix, all features, release | `receipts/n1-fix-test-all-features-release.log` | 52 passed |
| N1 fix, all features, debug | `receipts/n1-fix-test-all-features-debug.log` | 52 passed |
| N1 fix, no default features, release | `receipts/n1-fix-test-no-default-features-release.log` | 43 passed |
| N9 fix, all features, release | `receipts/n9-fix-test-all-features-release.log` | 70 passed |
| N9 fix, all features, debug | `receipts/n9-fix-test-all-features-debug.log` | 70 passed |
| N9 fix, no default features, release | `receipts/n9-fix-test-no-default-features-release.log` | 61 passed |

The N1 and N9 clippy logs (all features and no default features) show `Finished` and no warnings.

Negative controls. The V01 controls in `ch00/negative-controls/` were the baseline: each reproduced
its defect on V01. The V01 control file was also run against V02 in a temporary test target, then
removed (`receipts/v01-negative-controls-run-against-v02.log`). Results:

| Control | On V02 | Reading |
|---|---|---|
| NC1 split capture | passes (defect reproduces) | the legacy `persisted_fst_as_bytes` + `buffers_snapshot` pair is still present and still loses a mutation if used. Superseded; `checkpoint()` is the supported path. |
| NC2 out-of-range span | passes, **for a different reason** | the control is `#[should_panic]` with no expected message. It now panics at `serde_json::from_str(...).unwrap()` with `span points outside the arena`, which is the new rejection. The control is too loose to be a specific check. The precise replacement is `nc2_restore_rejects_an_out_of_range_span`. |
| NC3 absent-key churn | fails (defect gone) | residue is now 0; the control expected 10,000 tombstones |
| NC4 redundant insert | fails (defect gone) | redundant insert now reports `NoChange` |

Each V01 defect is recorded as superseded in the CH-00 document. The V02 contract tests carry the
same NC1–NC4 labels and assert the fixed behaviour.

Existing V01 end-to-end tests (19) pass unmodified in behaviour. Their changes were limited to the
`unsafe` mmap call sites and to removing `.to_vec()` from `insert` calls, which clippy flagged once
`insert` became generic.

## 3. Findings status (F1–F15)

| ID | Status | Note |
|---|---|---|
| F1 split capture | resolved for the supported path | legacy pair retained, superseded |
| F2 unvalidated restore | resolved | serde path validated |
| F3 unchecked `u32` | resolved | checked append; limit not exercised at 4 GiB |
| F4 redundant buffered | resolved | `NoChange` |
| F5 absent-key tombstones | resolved | no residue (NC3 control) |
| F6 cancellation impossible | resolved | span removal plus compaction |
| F7 safe mmap | resolved | `unsafe fn`; owned alternative |
| F8 metrics skew | resolved | sums on success only |
| F9 mutation before fallible rebuild | resolved | undo on failure |
| F10 stream holds lock | resolved | snapshot stream; witness test |
| F11 `len` walks stream | resolved for `len` / `is_empty` | streams still allocate per key |
| F12 search materialises | **open** | R2 |
| F13 owned key for no-op | partial | R6 |
| F14 FST header-only check | **open** | R1 |
| F15 serialised fields reachable | resolved | validation before use |

## 4. Known limits of this verification

- The directive's gate set (CH-G0 … CH-G13) and the terminal disposition options (§44) are not
  reproduced in this document. The directive text was not in the working context when this closeout
  was written, so gate-by-gate status is not claimed. Map each gate against this table before
  relying on a pass. *Correction (2026-12-05):* the gate-by-gate status is now in `GATE-MATRIX-AND-LEDGER-CURRENT-V01.md`.
- Concurrency: the lock discipline was reasoned from code and checked by one witness test. No
  stress test with concurrent writers was run.
- The arena limit, the bulk-rollback-on-limit path and FST base corruption are not exercised by tests. *Correction (2026-12-05):* the arena limit and the bulk undo on it are now exercised at configured small limits (`arena_failure_tests`, 18 tests). The 4 GiB boundary is not run (RL-07). FST base corruption is still not exercised (F14, RL-01).
- *Correction (2026-12-05), N1, reconciliation section 12, item 8:* the bulk-finish item recorded as a defect in reconciliation section 9 is withdrawn. A failed `finish` leaves the buffer and base as they were. The keys still buffered were committed by earlier `bulk_insert` calls that returned `Ok`. The per-call contract is pinned by two tests (section 7). A bulk sequence across calls has no all-or-nothing guarantee, by owner decision.
- *Correction (2026-12-05), N6, reconciliation section 12, item 8:* evidence not in version control. `.gitignore` line 13 (`*.log`) and line 69 (`*.txt`) keep the test, clippy and benchmark logs, source manifests and Library outputs out of git. 27 of the 32 ignored, identifier-free candidates are now tracked (commit `8a19297d`). The other five candidates, the six sanitised JSON receipts and the twelve identifier-bearing originals stay untracked (section 7). A clean checkout cannot check the hashes of the untracked files (RL-14). The ignore rules are unchanged.

## 5. Proposed disposition

Proposed: **candidate, retained on branch, not promoted, not integrated, not pushed.** This is a
proposal for owner review against the directive's §44 options. It is not an accepted outcome. *Correction (2026-12-05):* the owner's decision of 2026-12-05 retained `CHRYSALIS_PARTIAL` (reconciliation sections 13 and 16). The candidate remains not promoted, not integrated and not pushed.

## 6. Library registration

Registration is recorded in `v02/LIBRARY-REGISTRATION-V01.md` when it completes, with the run key,
manifest hash and receipt key. Metadata only; AI-only review; no Custody or Phoenix writes.

*Correction (2026-12-05):* the registration record exists. `v02/LIBRARY-REGISTRATION-V01.md` gives attempt `a002` with status `succeeded` and authority `proposed`. That status describes execution, not scientific acceptance (reconciliation section 13). The 2026-12-05 documentation pass is not registered (section 7).

## 7. Closeout corrections (2026-12-05)

Owner GO, 2026-12-05. This section closes reconciliation section 12, items 7 and 8, against the state after evidence-retention commit `8a19297d`. Earlier sections are kept as written. Each correction here is dated.

**Toolchain (item 7; RL-15).** Checked on 2026-12-05 with `rustc -V`, `cargo -V` and `rustup show active-toolchain`:

- `rustc 1.96.0 (ac68faa20 2026-05-25)`
- `cargo 1.96.0 (30a34c682 2026-05-25)`
- `stable-x86_64-pc-windows-msvc (default)`

This matches CH-00 section 1. No `rust-toolchain` file exists at the repository root or in `rust/incremental-fst`, so nothing pins the toolchain. The test and clippy logs do not record a toolchain, so the link between a log and this version rests on the record, not on the log. RL-15 stays OPEN: the version is recorded here, but the pin and the in-log record are not done.

**N1 (item 8).** Reconciliation section 9 recorded N1 as a defect. `finish_bulk_operations_and_rebuild_if_needed` (`src/set/mod.rs:171`, `src/map/mod.rs:170`, in the crate) returned `Err` after a failed rebuild while the bulk keys stayed buffered. The fix pass re-examined it and withdrew it as a defect (reconciliation section 14; `N1-FIX-PASS-V01.md`). A failed `finish` leaves the buffer and base unchanged. The keys still buffered were committed by earlier `bulk_insert` calls that returned `Ok`. That is V01 behaviour, and the contract is per call. Two tests pin this: `failed_finish_keeps_committed_bulk_keys_and_retries` (set) and `failed_map_finish_keeps_committed_bulk_entries_and_retries` (map), in `rust/incremental-fst/src/rollback_tests.rs`. The owner decided to keep per-call guarantees. A bulk sequence across several calls is not all-or-nothing. Giving it that property would need a staged-visibility change that V01 callers would see. That change is not implemented.

**Evidence portability (item 8; RL-14).**

- 27 admitted files are tracked as of `8a19297d`, with the inventory in `v02/EVIDENCE-ADMISSION-V01.md` section 2.
- Five sanitised text derivatives are excluded (`receipts/sanitized/*.sanitized.txt`, admission record section 3). They match `.gitignore` line 69, so they are untracked and do not appear in `git status`.
- Six full sanitised Library JSON receipts stay untracked, by owner decision (admission record section 4).
- Twelve identifier-bearing originals are not tracked (admission record section 5): six `receipts/library-receipt-*.json` (untracked), four `library-register-*.txt` and `library-doctor-n9.txt` (ignored by line 69), and `ch00/receipts/v01-release-all-features.log` (ignored by line 13).
- Some admitted logs contain workspace paths `C:\code land\clean-rust\...`. They carry no account name and were not edited.
- `receipts/library-register-attempt2.json` has been tracked since `2ea87fc2`. It is not in the admission record. It holds a Library CONFLICT message with a request identifier and no principal, SID or account name. It is kept as history.
- No clean-clone build has been run (RL-16). A clean checkout can check the tracked files. It cannot check the untracked ones.

**Registration.** This documentation pass is not registered as an experiment. It is documentary provenance for the campaign. The run keys it relates to are listed in `v02/EVIDENCE-ADMISSION-V01.md` section 7.

**Not done in this pass.** No crate change, no benchmark rerun, no push, no 4 GiB run, no million-key campaign, no V02-C and no ignore-rule change.

**Residuals after this correction.** The full ledger is in `GATE-MATRIX-AND-LEDGER-CURRENT-V01.md`, section 8. The open items that bear on this closeout are:

- F14 base FST validation (RL-01). It keeps CH-G3 PARTIAL.
- The 4 GiB arena boundary is not run (RL-07). Admission at small limits is tested, and RL-08 is closed at small limits.
- Malformed-state controls (RL-09) and checkpoint generation reset on restore (RL-13) are open.
- Toolchain pin (RL-15), clean-clone build (RL-16) and the evidence tracking choice (RL-14). They keep CH-G13 PARTIAL.
- Allocated capacity not released by undo (RL-24). Benchmarks not rerun, so no non-regression claim (RL-25). The rewind-disabled run is a proxy (RL-26).
- Not started: concurrent-writer stress (RL-06), V02-C (RL-04) and the million-key demonstration (RL-10).

