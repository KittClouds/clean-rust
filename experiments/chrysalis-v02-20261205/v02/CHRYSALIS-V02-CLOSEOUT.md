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
  relying on a pass.
- Concurrency: the lock discipline was reasoned from code and checked by one witness test. No
  stress test with concurrent writers was run.
- The arena limit, the bulk-rollback-on-limit path and FST base corruption are not exercised by tests.

## 5. Proposed disposition

Proposed: **candidate, retained on branch, not promoted, not integrated, not pushed.** This is a
proposal for owner review against the directive's §44 options. It is not an accepted outcome.

## 6. Library registration

Registration is recorded in `v02/LIBRARY-REGISTRATION-V01.md` when it completes, with the run key,
manifest hash and receipt key. Metadata only; AI-only review; no Custody or Phoenix writes.
