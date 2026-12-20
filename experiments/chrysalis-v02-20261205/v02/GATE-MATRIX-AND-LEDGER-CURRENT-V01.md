# GATE-MATRIX-AND-LEDGER-CURRENT-V01

Directive: `LEXICON-CHRYSALIS-V02` · Branch: `lexicon-chrysalis-v02-2026-12-05` · Date: 2026-12-05
Disposition: **`CHRYSALIS_PARTIAL`** (retained)
Status: proposed, for independent scientific review. The candidate is not promoted. There is no production integration. V02-C has not been started. The local commit is not pushed and has no upstream.

## 1. Scope

This is the current gate matrix and residual ledger after the evidence-hygiene pass. It supersedes the status columns of sections 3, 3.1, 4 and 8 of `TERMINAL-GATE-RECONCILIATION-V01.md`, to the extent described in its section 16. Sections 1 to 15 of that reconciliation are historical records and are not edited. Where they differ, section 15 and section 16 govern.

Status vocabulary: `PASS`, `PASS_SCOPED`, `PARTIAL`, `FAIL`, `NOT_EXECUTED`, `NOT_APPLICABLE`. No gate is `PASS`, because each has a stated scope limit.

## 2. Gate matrix (CH-G0 to CH-G13)

| Gate | Class | Status now | Change in this pass | Remaining limitation |
|---|---|---|---|---|
| CH-G0 | Required | PASS_SCOPED | None | V02 edits V01 files in place |
| CH-G1 | Required | PASS_SCOPED | None. A note on the baseline row (N5) | Single-author reading. The operation table does not itemise `bulk_insert`, `force_rebuild`, `get_metrics` or the map `get` surface |
| CH-G2 | Required | PASS_SCOPED | None | Single-threaded witnesses only. Restored containers restart counters at generation 0 (R7) |
| CH-G3 | Required | PARTIAL | None. Stays PARTIAL pending F14 | Base FST validated by header only (F14, R1). Arena admission tested at small limits. The 4 GiB boundary is not run (RL-07) |
| CH-G4 | Required for mapped support | PASS_SCOPED | None | File stability is caller-enforced. No undefined-behaviour demonstration |
| CH-G5 | Required | **PASS_SCOPED** | Changed from PARTIAL (owner decision). Single mutation, bulk insert key-level undo at small limits, and bulk finish per call (N1 withdrawn) | Per-call guarantee only. No cross-call all-or-nothing (owner decision). 4 GiB boundary not run (RL-07). Arena length restored, allocated capacity not (RL-24) |
| CH-G6 | Required | PASS_SCOPED | None. N2 correction: 5 seeds per container type | Key space of 259 keys, short keys only. Seeds fixed. No failure injection. No V01-versus-V02 run |
| CH-G7 | Required | PARTIAL | None | No ablation (RL-19) |
| CH-G8 | Required | PASS_SCOPED | None on status. N3 and N4 corrections in the atlas | One Windows host. Benchmarks not rerun after the admission change, so no non-regression claim (RL-25) |
| CH-G9 | Required | NOT_EXECUTED | None | V02-C not started (RL-04, RL-12, RL-20) |
| CH-G10 | Conditional | NOT_EXECUTED | None | Not implemented |
| CH-G11 | Conditional | NOT_EXECUTED | None | Not implemented |
| CH-G12 | Conditional | NOT_EXECUTED | None | No million-key run. Not authorised (RL-10) |
| CH-G13 | Required | PARTIAL | None on status. Sanitised derivatives and allowlist added | Clean checkout cannot resolve receipts (RL-14). No toolchain pin (RL-15). No clean-clone build (RL-16) |

## 3. Sub-responsibilities of CH-G5

| Sub-responsibility | Status now | Basis |
|---|---|---|
| Single mutation: `NoChange`, `BuffersModified`, `FstRebuilt`, `Err` with undo. The arena length is restored on failure | PASS_SCOPED | `arena_failure_tests` (18), `rollback_tests` (7); N9 fix |
| Bulk insert: all-or-nothing on a key-level failure within one call | PASS_SCOPED (small limits) | `set_bulk_refused_mid_call_undoes_the_call_and_keeps_earlier_calls`; `map_bulk_refused_mid_call_undoes_overrides_cancels_and_appends` |
| Bulk finish: `Err` from a failed rebuild leaves no change for the call | PASS_SCOPED | `failed_finish_keeps_committed_bulk_keys_and_retries`; `failed_map_finish_keeps_committed_bulk_entries_and_retries`; N1 withdrawn (section 14) |
| Bulk sequence across calls all-or-nothing | Out of scope by owner decision. Per-call guarantees kept | Section 14, open decision; N9 fix pass |

## 4. Treatment-level changes (section 4)

| Treatment | Section 4 status | Status now | Scope |
|---|---|---|---|
| CH-04 Mutation outcome semantics | PARTIAL | **PASS_SCOPED** | Per call, at small limits. 4 GiB not run. No cross-call guarantee |
| CH-08 Batch admission | PARTIAL | **PASS_SCOPED** | Per call. Key-level undo tested at small limits. The success path was benchmarked earlier and not rerun |
| CH-00 to CH-14, others | as in section 4 | unchanged | Not restated here |

## 5. Residual ledger (current)

Status vocabulary for the ledger: `OPEN`, `CLOSED`, `DEFERRED`, `NOT_EXECUTED`, `LIMITATION`, `DOCUMENTED`, `REPLACED`. Rows RL-24 to RL-26 are new in this pass.

| ID | Residual | Gates affected | Status now | Note |
|---|---|---|---|---|
| RL-01 | F14 base FST validation | CH-G3 | OPEN | Blocks CH-G3 from PASS |
| RL-02 | CH-07 compact layout | CH-G7 (indirect) | DEFERRED | Not a mandatory gate |
| RL-03 | CH-10 search narrowing (F12) | none mandatory | DEFERRED | |
| RL-04 | V02-C Metabolism | CH-G9, CH-G10, CH-G11 | NOT_EXECUTED | Not started |
| RL-05 | NC2 non-specific control | CH-G3 | REPLACED | Historical |
| RL-06 | Concurrent-writer stress | CH-G2, CH-G10 | NOT_EXECUTED | The N7 witness is single-threaded |
| RL-07 | 4 GiB arena boundary at scale | CH-G3, CH-G5 | **OPEN** | Small limits exercised. The 4 GiB run was not started, as the owner directed |
| RL-08 | Bulk undo on arena limit | CH-G5, CH-04, CH-08 | **CLOSED** | Closed at small limits by `arena_failure_tests`. The real boundary stays under RL-07 |
| RL-09 | Malformed-state controls | CH-G3 | OPEN | Corruption tests on base and buffer; fuzzing of the serialised form |
| RL-10 | Million-key demonstration | CH-G12 | NOT_EXECUTED | Not authorised |
| RL-11 | Bulk-finish error semantics (N1) | CH-G5, CH-04, CH-08 | CLOSED | Section 14. The cross-call decision is an owner decision |
| RL-12 | Consolidation-policy investigation | CH-G9, CH-G7 | NOT_EXECUTED | As RL-04 |
| RL-13 | Checkpoint generation reset on restore (R7) | CH-G2 | OPEN, documented | Define a restore identity, or document counters as container-local |
| RL-14 | Clean-checkout evidence gap (N6) | CH-G13 | OPEN | Owner decides the tracking method. See `REPRODUCIBILITY-ALLOWLIST-V01.md`, section G |
| RL-15 | Toolchain not recorded in the V02 closeout | CH-G13 | OPEN | `rustc` and `cargo` 1.96.0 appear in CH-00 section 1 only. The closeout edit (section 12, item 7) was not made in this pass |
| RL-16 | Clean-clone build and test | CH-G13 | NOT_EXECUTED | Fresh clone of the candidate, then test and clippy |
| RL-17 | Differential key space and seeds | CH-G6 | LIMITATION | Seeds now stated correctly: 5 per container type (N2) |
| RL-18 | Benchmark host and profile | CH-G8 | LIMITATION | Pinned environment; build profile, run order and timestamps; memory measurement |
| RL-19 | Per-treatment ablation | CH-G7 | NOT_EXECUTED | |
| RL-20 | Compaction policy investigation | CH-G9, CH-12 | NOT_EXECUTED | |
| RL-21 | Borrowed-key and borrowed-stream remainders | CH-06, CH-09 | DEFERRED | |
| RL-22 | Breaking API changes | disclosure | DOCUMENTED | As in section 8 |
| RL-23 | Evidence-hygiene corrections (N2 to N8) | disclosure | **CLOSED** | Applied in place. See `EVIDENCE-CORRECTIONS-V01.md`. N6 stays open under RL-14 |
| RL-24 | Allocated capacity not released by undo (new) | CH-G5 (wording), CH-04 | OPEN, documented | `size_in_bytes()` counts allocated capacity, which can stay higher after a failed call. The guarantee is arena length and logical state. Close by a capacity-inclusive metric note, or by shrinking on undo (not planned) |
| RL-25 | Benchmarks not rerun after the N9 admission change (new) | CH-G8 | OPEN | No non-regression claim is made. Close by rerunning the matched protocol (not authorised in this pass) |
| RL-26 | Rewind-disabled run is a proxy, not the original pre-fix receipt (new) | CH-G5 (evidence) | DOCUMENTED | A failed control on post-fix code. The original pre-fix probe output was not saved. No closure proposed |

## 6. Documents changed in this pass

Hashes are SHA-256. "HEAD" is the committed copy before this pass. "Working" is the file after this pass. New files have no HEAD value.

| File | Change | HEAD SHA-256 | Working SHA-256 |
|---|---|---|---|
| `v02/CHRYSALIS-SHELL-CONTRACT-V01.md` | N2: S9 row | bce729315b66d62b9bc70dd6ca14be05d9e149c5c2dd8669175617abf955574e | a3e3bcb78cdd53801cdcfc13bb954915b366a4745d2b91e4cdc365844c7e6b2d |
| `v02/QUICKENING-ATLAS-V01.md` | N3 and N4 | 4de8c14da4998a879033aa6f0354c32162c0a09fa4872f93b47c4299779efa32 | a40b948bf54a1bf19484022dbb644189a471a97b3f5c900d83d5c6c9143f20cc |
| `ch00/CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md` | N5 and N7 | 070ad26b13a9f6702d015b3808bb6898398b58fc63e838760bd377a8b5c5b598 | f9e1be4d443df49a919be50c6edad177cb590100c8e9e3b5aaec8600fbf690e3 |
| `v02/CHRYSALIS-MUTATION-OUTCOME-CONTRACT-V01.md` | RL-24 note under the outcome table | 5d84146d53d9ce8f770e2d2eb1c47c4bfc001320b57cfc200c4959344c73dc0d | 395168bab9c42f4104dfb32a11c9a19cbce569b46d1cdd2a746fce4c2e3a73a5 |
| `v02/N9-ARENA-FIX-PASS-V01.md` | Append-only clarification (proxy, capacity, no performance claim) | b3f99c035c0ad6d6af7ade3ecddf73ef26978049fd53fe85f8b0d925b453e24a | f88d413d96ff25fe5ecc840579f8bef4cff5d2f1a534e034d899e1a653002368 |
| `v02/TERMINAL-GATE-RECONCILIATION-V01.md` | Append-only section 16 | 1326fe7c66313a2e869389d00c1503fea45ae1db13e09e6193ad2729d415341e | 61456356688e5714578b0e96eea35545e785432b428670566577259f5f1fb618 |
| `v02/EVIDENCE-CORRECTIONS-V01.md` | New: correction register | new | cf3f2ea11148ef6dbde63a44cf143883a43e3526b614927b89b36fb7eb4a6f37 |
| `v02/REPRODUCIBILITY-ALLOWLIST-V01.md` | New: allowlist | new | ab593fe0e81b11ca13d3c9374ea2f41d288cb8d0e7fd847baa10699b60e8891a |
| `receipts/sanitized/SANITIZATION-MANIFEST.json` | New: derivation record | new | 8dd06caa06e090e53fab06c63de7e5f7980b63cf468182a7fdec7b42b803db36 |

This file (`v02/GATE-MATRIX-AND-LEDGER-CURRENT-V01.md`) is new and is not in the table.

## 7. Verification notes

- The only remaining "6 seeds" strings are in the reconciliation's historical N2 finding and section 12, item 1. Both quote the original. The tracked contracts no longer say it.
- The rewind-disabled log (`receipts/n9-probe-rewind-disabled-FAILED.log`) is a proxy. See the N9 clarification.
- Identifier and credential scans, and the originals' hashes, are recorded in `REPRODUCIBILITY-ALLOWLIST-V01.md` section 0 and `EVIDENCE-CORRECTIONS-V01.md` section 5.
- No ignore rule was changed. No force-add was made. Nothing was pushed.

## 8. Residual update, 2026-12-05 (closeout corrections)

Append-only. Sections 1 to 7 are kept as written. This section records the closeout corrections for reconciliation section 12, items 7 and 8. Section 5 describes RL-15 as not yet corrected in the closeout; that is now done. The gate statuses in section 2 are unchanged.

| ID | Status (section 5) | Status now | Change |
|---|---|---|---|
| RL-14 | OPEN | OPEN, narrowed | 27 of the 32 ignored, identifier-free candidates are tracked (`8a19297d`). The five excluded sanitised text derivatives, the six sanitised JSON receipts and the twelve originals stay untracked. A clean-checkout hash check of those is not possible. The tracking choice is the owner's and is still open |
| RL-15 | OPEN | OPEN, narrowed | `rustc` and `cargo` 1.96.0 are recorded in the closeout (section 7). No `rust-toolchain` pin exists. The logs do not record the toolchain. Not closed |
| RL-16 | NOT_EXECUTED | NOT_EXECUTED | No change. No clean-clone build has been run |
| RL-01 | OPEN | OPEN | No change. F14 remains; CH-G3 stays PARTIAL |
| RL-07 | OPEN | OPEN | No change. The 4 GiB boundary is not run |
| RL-08, RL-11, RL-23 | CLOSED | CLOSED | No change |
| RL-24, RL-25, RL-26 | OPEN, OPEN, DOCUMENTED | unchanged | No change |
| CH-G13 | PARTIAL | PARTIAL | No change. Not closed |

Disposition unchanged: `CHRYSALIS_PARTIAL`. This is documentary provenance only. The 2026-12-05 pass is not a computational experiment and is not registered as one. HEAD SHA-256 of the closeout before this correction: `e70b26f9314f0b0c437d74ea25c338e2c771b324ade628cc8f3b4e8f74632975`.

