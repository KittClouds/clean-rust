# PH-02 First Light · qualification report v01

Directive: `PHAROS-PH02-FIRST-LIGHT-V01`. Campaign: `pharos-ph02-first-light-v01`. Predecessor: PH-01 checkpoint `4c2312c8`.

## 1. Terminal disposition

**`PHAROS_PH02_FIRST_LIGHT_COMPLETE_SCOPED`**

Native exact recognition, candidate discrimination and integrity responsibilities are demonstrated within the supported contract. The supported contract carries explicit restrictions:

- **Extended phrase admission is not achieved (S-9).** Identity phrases of five or more meaningful tokens are refused with `TooManyTokens`. The inherited four-token limit is in the protected admission path. The amendment forbids lifting it here, so it is preserved as an unresolved scoped responsibility. It is **not** described as removed.
- **Measurement coverage is partial** (gate PH02-G13): no 200,000-identity recognition, selection or mutation timing; memory not measured.
- **Library registration read-back is pending** at the time of writing (gate PH02-G15).

No unresolved source-integrity failure, no implementation-caused identity-binding error and no incoherent publication is recorded. The disposition does not claim full Pharos production qualification.

## 2. Scope

Implemented in the `pharos-lexicon` crate under `workspace/`, built on the protected Chrysalis store, Dragonfly Alex and Dragonfly Aho, all consumed unmodified. Required stages, as separate responsibilities:

1. Prepare the source (original bytes, canonical bytes, source coordinates).
2. Acquire literal occurrences with the qualified overlapping scan, within a frozen budget.
3. Recover each occurrence's identity associations from the generation's reference index.
4. Evaluate source boundary and scope eligibility. Nothing is discarded; excluded candidates stay in the evidence.
5. Select, only when asked, using lexical authority and identity resolution.

Also delivered: a versioned profile v2, source binding with digest verification, partial-update quarantine with resynchronisation, recognition-aware generation reuse, an independent reference oracle, a measurement harness and this evidence bundle.

## 3. Predecessor inspection and amendment

The amendment was frozen before any authoritative measurement (`PH02-FROZEN-AMENDMENT-V01.md`, file time 02:15; first measurement receipt 03:04). Predecessor findings F-A1 to F-A6 are recorded in its section 1. One further predecessor finding, **F-A7** (withdrawal ordering), arose during implementation. It is **not** in the frozen amendment. It is recorded in the semantic ledger as S-19, and an amendment note is open (section 10).

## 4. Attempt history (preserved, not overwritten)

| Attempt | Receipt | Outcome |
|---|---|---|
| Test round 1 | `receipts-PH02-test-output.txt` | **Failed to compile**: `Eligibility` lacked `Ord` for `tests/reference.rs`. No tests ran in this receipt. |
| Test round 1 (observed) | not stored as a receipt | Reported, not stored: the derived-alias test failed because Location auto-aliases use the first word, not the last (fixture corrected to canonical `Harbor` with Location `Harbor Beacon`). Two partial-application tests passed without exercising partial application (a limit of 3 keys fits three entries); each change set gained a fourth insert. |
| Test round 2 | `receipts-PH02-test-output-r2.txt` | **Failed**: reference test count mismatch (production 5, reference 6, for a shared pattern counted twice). Reference corrected to count unique patterns once. |
| Test round 3 | `receipts-PH02-test-output-r3.txt` | 60 of 60 passed (before the recovery regression test was added). |
| Test round 4 | `receipts-PH02-test-output-r4.txt` | **61 of 61 passed**, after the atomic resynchronise repair. |
| Test round 5 | `receipts-PH02-test-output-r5.txt` | **61 of 61 passed** on the final code after `cargo fmt` (run in this session). |
| Clippy initial | `receipts-PH02-clippy.txt` | **Failed** (exit 101): explicit counter loop in the example; needless lifetimes in `tests/recognition.rs`. |
| Clippy r2 | `receipts-PH02-clippy-r2.txt` | Clean. |
| Clippy r3 | `receipts-PH02-clippy-r3.txt` | Clean (an unused `mut` on a fresh store was removed). |
| Clippy r4 | `receipts-PH02-clippy-r4.txt` | Clean with `-D warnings` on the final code (run in this session). |
| Format pre-fix | `receipts-PH02-fmt-check-r1.txt` | Failed: line-wrapping in the example and two test files. |
| Format post-fix | `receipts-PH02-fmt-check-r2.txt` | Passed (exit 0) after `cargo fmt -p pharos-lexicon`. |

Test composition at round 5: library unit tests 4, `tests/lexicon.rs` 21 (PH-01 suite), `tests/recognition.rs` 21, `tests/recovery.rs` 12, `tests/reference.rs` 3.

## 5. Evidence by gate

The gate matrix (`PH02-GATE-MATRIX-V01.json`) carries the per-gate evidence. Summary:

- **PASS:** G01 profiles, G03 bounded acquisition, G04 source coordinates, G06 eligibility, G07 authority and ambiguity, G08 overlap, G09 completion and refusal, G11 reuse.
- **PASS_SCOPED:** G00 custody (timestamp-evidenced freeze), G05 independent verification (shares canonicaliser and admission), G10 recovery (synthetic fault injection, no concurrency), G12 domain diversity (synthetic, author-written), G14 consumer readiness (in-crate tests only).
- **PARTIAL:** G02 explicit admission (S-9 open), G13 expenditure (coverage gaps), G15 evidence integrity (registration read-back pending).
- **FAIL:** none.

## 6. Verification performed

- `cargo test -p pharos-lexicon`: 61 of 61 passed on the final code (round 5, this session).
- `cargo clippy -p pharos-lexicon --all-targets -- -D warnings`: clean (round 4, this session).
- `cargo fmt -p pharos-lexicon -- --check`: passed after formatting (this session).
- Protected crates: `git status` shows no modification under `rust/` (Chrysalis, Dragonfly, incremental-fst).
- Library CLI `library doctor`: authority `proposed_research_only`, scopes `research:read` and `research:write`, observed application `claude_code`.

## 7. Measurement

Full receipts: `PH02-PERFORMANCE-RECEIPT-V01.json`. Budget: `PH02-BUDGET-LEDGER-V01.json`.

Key points:

- **Recognition is cheap:** 0.018 ms at 1,000 identities and 0.035 ms at 25,000 for 1 KiB (medians, 7 observations).
- **Selection:** 0.69 ms at 1,000; 18.7 ms at 25,000.
- **Single-key mutation is expensive:** 9.2 ms at 1,000 and 424 ms at 25,000 (recognition-relevant); 4.9 ms and 224 ms (metadata-only). The cost is O(live keys) because the protected store clones its catalog per mutation. PH-02 does not change the protected store.
- **Resynchronise was a defect, now repaired:** 550,284 ms at 25,000 before the atomic refactor, quadratic in practice. After the refactor it is 598 ms at 25,000 and 12.9 ms at 1,000. At 200,000 identities it is 16.96 s (single sample).
- **200,000-identity case:** attempted under the amendment's conditional, within the remaining ceiling. Register 18.05 s, generation build 3.11 s, resynchronise 16.96 s (single samples). The store accepted exactly 200,000 live keys at the inherited limit. Recognition and mutation were not measured at this size.
- **Ceiling:** 632.135 s of 900 s recorded across the three receipt-backed runs.

## 8. Negative and residual evidence

Negative results and limits that the owner should weigh:

1. **S-9 unresolved.** Five-token and longer identity phrases are refused. No route to admit them was built, because the only route is a protected store change or a separately authorised admission path.
2. **Quadratic-ish single-key mutation** in the protected store (O(live keys) per mutation). A high-volume incremental workload would be expensive at scale. Recommend a separately authorised store change; PH-02 does not authorise it.
3. **Resynchronise scaling is super-linear:** 46x from 1,000 to 25,000 and 28x from 25,000 to 200,000. Residual sources: a per-call clone and seven bulk chunks at 25,000. Single samples above 1,000.
4. **Run A was not fully re-measured on final code.** The aggregate run (558.858 s) predates the atomic refactor. The refactor shares `load_snapshot_into` with `register`, so run A's register timing is superseded by run B. Recognition and mutation were not re-measured on the final code.
5. **Non-ASCII letters are separators (F-A5, inherited).** `Café` canonicalises to `caf`. Recognition of accented words can therefore match on the stripped form.
6. **A Blocked or Ambiguous span suppresses shorter matches inside it (S-14).** This is conservative and recorded as a design choice for scientist review.
7. **Reference shares code with production** (canonicaliser and `plan_entry`). It verifies recognition logic, not admission. Disclosed per amendment section 9.
8. **Memory retained by the generation was not measured.**
9. **No concurrent writer or reader** was qualified. Recovery is verified only for synthetic, sequential failure injection.
10. **Synthetic fixtures only.** No corpus, no real identity authority, no Phoenix data.
11. **Single-sample timings** for register, generation build and resynchronise.

## 9. Independent verification statement

Verification in this record is limited and must be read as such:

- The **independent reference** (`tests/reference.rs`) is an AI-written naive oracle. It is independent of the Aho automaton and the Chrysalis generation, but shares the canonicaliser and admission function with production. It is not human-adjudicated.
- Test, clippy and format receipts were produced by the owner's runs (rounds 2 to 4, clippy r2 and r3, and the resync re-measurement) and by this session's runs (round 5, clippy r4, fmt r2). Both sets agree on the final code.
- No external human reviewer or independent verifier outside this workflow has examined the result.
- Review label for Library registration: **`ai_only`**, with no reviewers. Nothing here is described as human-adjudicated or independently verified.

## 10. Open items and amendment notes

1. **Amendment note for F-A7.** The withdrawal-ordering finding is not in the frozen amendment. The scientist should append it to the amendment record. No frozen value changed.
2. **Amendment note for resynchronise.** The first resynchronise implementation applied per-key changes to the live store and scaled quadratically (550,284 ms at 25,000). It was repaired without a frozen-value change: S-20 documents the repair, and the defect measurement is preserved in run A.
3. **S-9 admission route.** Requires a separately authorised parameterised admission path. Outside PH-02.
4. **200,000-identity recognition and mutation.** Not measured. Requires a new budget decision.
5. **Memory measurement.** Not done.
6. **Concurrency qualification.** Not done.

## 11. Non-goals respected

No change to released Chrysalis, Dragonfly I/II/III or Aho. No Double Wing III, no new Aho campaign. No Thompson, Levenshtein or OSA integration. No Phoenix, Discovery Virus, GENESIS, Firefly or Memory Ascent schema change. No persistent reverse index. No release tag. No push. No production deployment.

## 12. Library registration

Substantive results are registered through the authorised local Library CLI (`library register --manifest <path>`), metadata-only, `ai_only` review, one stable run identity per attempt. Failed attempts are registered as their own runs and do not overwrite the successful run. The read-back receipt records the registered artifact hashes and is the evidence for gate PH02-G15.

The `.kammi-request.json` sidecar produced by the CLI is not committed.

## 13. Scientist handoff

Decisions the scientist is asked to take:

1. Accept or reject **S-14** (Blocked and Ambiguous spans occupy their interval and suppress shorter matches). The alternative is a semantic change with its own tests.
2. Decide whether to append **F-A7** to the frozen amendment.
3. Decide whether the **S-9** admission route is worth authorising, and in what form (parameterised protected change or Pharos-owned path).
4. Decide whether to authorise the **O(live keys) mutation cost** as a protected-store change, or accept it as a residual for scoped use.
5. Decide whether a **200,000-identity recognition and mutation** measurement is needed, and fund it.
6. Decide whether the **Café / F-A5** separator behaviour is acceptable for the first consumer.

Recommended next step, if the scientist accepts the scoped disposition: a separate directive for the S-9 admission route, with its own amendment and its own re-qualification of admission.
