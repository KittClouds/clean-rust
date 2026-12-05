# CASTING-MALFORMED-ARTIFACT-CONTROLS-V01

Stage C-04 / C-03 (The Assayer, The Seal) · Attempt `genesis-foundry-i-casting-20261205-v01`

This maps every row of the directive's negative-control matrix (§11.2) to the evidence that executed it, and states the gap where none did. Two kinds of evidence are kept apart, as §11.2 requires:

- **Independent observation controls**: mutations applied to a copy of a small valid v2 artifact, decoded by `scripts/verify_casting_representation.py`. These are not production-kernel mutation tests.
- **Native controls**: `workspace/crates/genesis-core/src/refinery_tests.rs`, including `gnrf_v2_rejects_rehashed_structural_and_identity_defects` and `gnrf_v2_round_trips_exact_queries_and_fails_closed_on_bad_identity_or_limits`. The rehashed-defect run passed in the ledger (`rehashed-defect-controls`).

Independent controls were executed on S01 and LONGPROSE. Both sets are 14 v01 controls and 9 v02 controls, 23 per population.

## 1. Matrix

| # | Directive fault | Required response | Independent evidence | Native evidence | Status |
|---|---|---|---|---|---|
| 1 | Unknown magic or version | Refuse | `unsupported_version` rejected (S01, LONGPROSE) | Not separately executed natively | Covered (independent) |
| 2 | Unknown required capability | Refuse | `unsupported_required_capability` rejected (v02, S01, LONGPROSE) | Not separately executed natively | Covered (independent) |
| 3 | Duplicate required section | Reject | `duplicate_required_section` rejected | Duplicate case in rehashed-defect test | Covered |
| 4 | Overlapping section ranges | Reject | `overlapping_ranges` rejected | Not separately executed natively | Covered (independent) |
| 5 | Overflowing offsets or lengths | Reject | `overflowing_offset` rejected | Overflow case in rehashed-defect test | Covered |
| 6 | Truncated artifact | Reject | `truncated_artifact` rejected; truncation at directory boundary and at state boundary rejected (v02) | Not separately executed natively | Covered (independent) |
| 7 | Invalid trailing data | Reject | `unaccounted_trailing_data` rejected | Not separately executed natively | Covered (independent) |
| 8 | Malformed record width | Reject | `malformed_record_width` rejected (v02), see note A | Not separately executed natively | Covered, reason grouped |
| 9 | Excessive record count | Bounded refusal | `excessive_record_count` rejected | Excessive-records case in rehashed-defect test | Covered |
| 10 | Excessive decoded allocation | Bounded refusal | Not executed | Budget is charged; no refusal test at scale | **Gap** (see G-2) |
| 11 | Invalid string reference | Reject | `invalid_string_length` rejected | Invalid-length case in native limit test | Covered |
| 12 | Invalid UTF-8 | Reject where required | `invalid_utf8` rejected | Invalid-UTF-8 case in rehashed-defect test | Covered |
| 13 | Invalid term or document ordinal | Reject | `invalid_document_ordinal` and `invalid_term_identifier` rejected (v02) | Invalid-positions case; term ordinal not separately native | Covered (independent); partly native |
| 14 | Invalid posting boundary | Reject | `invalid_posting_boundary` and `invalid_posting_boundary_within_bound` rejected (v02, see note B) | Not separately executed natively | Covered (independent) |
| 15 | Invalid positional reference | Reject | `out_of_range_reference` rejected; invalid-positions native case | Invalid-positions case | Covered |
| 16 | Wrong generation or configuration | Reject | Changed identity detected (paired receipts) | Wrong-generation and wrong-configuration cases | Covered |
| 17 | Wrong expected whole-artifact digest | Reject | Original root rejects rehashed change | Pinned-root case | Covered |
| 18 | Altered source correspondence | Detect or reject | `altered_source_correspondence_rehashed`: detected and root-rejected (v02) | Not executed natively | Covered (independent) |
| 19 | Altered exact numerical bits | Detect | `rehashed_impact_change_detected` (paired receipts) | Not executed natively | Covered (independent) |
| 20 | Structurally valid unauthorized alteration with recomputed hashes | Reject against expected identity | `original_root_rejects_rehashed_change` and `…_rehashed_metadata` | Pinned-root case | Covered |
| 21 | Incomplete write or activation | Never expose a valid generation | Truncated artifacts rejected; activation returns an error and no index value | Writer fault injection not executed | **Gap** (see G-3) |

## 2. Notes

- **A. Malformed record width.** The verifier checks section identity, flags, width and reserved word together. A declared width of 7 is therefore rejected with the grouped message "unknown or duplicate required section" rather than a message naming the width. The rejection is correct. The reason is grouped, not specific. This is recorded, not corrected.
- **B. Posting boundary.** The first variant, a row count of `0x7FFFFFFF`, was rejected by the record bound and not by the boundary check. A second variant, `state_len / 8 + 1`, sits within the record bound and past the section end. That variant was added so the boundary check itself is exercised. It was rejected with "truncated binary section".
- **Control 5** alters the first source record's content digest inside the metadata section and recomputes that section's SHA-256, so the mutation reaches the identity check rather than the digest check. It was detected, and the whole-artifact root also rejected it. Controls 2, 3, 3b and 4 recompute the state-section digest for the same reason. Control `malformed_record_width` recomputes nothing, by design.

## 3. Gaps

- **G-1 Native unknown magic, version, overlap and trailing-data cases.** Each is covered by the independent decoder. None has a dedicated native case in the record. The native decoder runs the same structural validator, but that is not a test result.
- **G-2 Decoded allocation refusal at scale.** The decode budget is charged for the runtime materialization estimate, and the estimate is admitted or refused against `max_decoded_state_bytes`. No test shows a refusal at the SCALE100K estimate of 452.6 MB, and none was run at scale.
- **G-3 Writer fault injection.** The writer creates with `create_new` and removes its partial file on error. No test injects an error mid-write. The cleanup behaviour is therefore unexercised.
- **G-4 Scale controls.** The negative controls were not run at SCALE100K (`not_run_at_scale`).

## 4. Summary

Executed and passing: 23 independent controls per small population (46 executions across S01 and LONGPROSE), 14 native rehash and identity cases, and 9 v02 controls. Gaps G-1 to G-4 are open and are carried in `CASTING-NEGATIVE-AND-RESIDUAL-LEDGER-V01.md`.
