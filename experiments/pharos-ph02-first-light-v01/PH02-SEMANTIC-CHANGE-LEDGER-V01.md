# PH-02 semantic change ledger v01

Campaign: `pharos-ph02-first-light-v01`. Predecessor ledger: `experiments/pharos-ph01-living-lexicon-v01/PH01-CLOSEOUT-V01.md`, S-1 to S-10, carried forward unchanged unless stated below.

Every row names what changed, the prior behaviour, and the test that pins the new behaviour. Rows S-11 to S-22 are new in PH-02. Row S-19 is an implementation finding that is **not** in the frozen amendment's F-A1 to F-A6; it is recorded here and listed as an open amendment note in the qualification report.

## Carried forward from PH-01 (status in PH-02)

| ID | Semantic | PH-02 status |
|---|---|---|
| S-1 | Per-entity alias cap 64; excess reported | Unchanged. `alias_beyond_the_profile_limit_is_reported_not_discarded` |
| S-2 | Surface refusals returned, not skipped silently | Unchanged. `surface_over_256_bytes_is_refused_and_reported`, `five_token_surface_is_refused_by_the_inherited_four_token_rule` |
| S-3 | Identity is authority-qualified; store key opaque | Unchanged. `same_local_id_in_two_authorities_stays_two_identities` |
| S-4 | Explicit conflict status, no precedence | Unchanged. Consumed by selection as `Blocked` (S-14) |
| S-5 | Lifecycle Live / Folded; withdrawal makes identity absent | Unchanged. Fold and withdrawal interact with selection (S-14) |
| S-6 | Generation digest content-based, includes profile and authority pins | **Extended**: includes the reference index (S-17). Changed digests are expected. |
| S-7 | Phrase and anchor views derived, not stored | Unchanged. `verify()` rederives anchors and now the reference index too |
| S-8 | Key bytes 256 inherited | Unchanged |
| S-9 | Four-token restriction inherited, **not lifted** | **Still open.** See S-23 |
| S-10 | Surface identifiers not durable across stores or rebuilds | Unchanged. Recognition never persists them (S-15) |

## New in PH-02

### S-11. Acquisition is an overlapping population; arbitration follows eligibility

- **Prior behaviour (PH-01 `acquire_exact`):** `dragonfly_alex::scan` ran leftmost-longest arbitration over every admitted surface, then applied the scope post-filter. A longer out-of-scope match consumed its span and hid shorter in-scope matches (Alex H-5). Finding F-A1.
- **PH-02 behaviour:** every admitted occurrence is delivered by `Automaton::overlapping` in end-ascending, length-descending order with `Budget::UNLIMITED`. Eligibility is evaluated per candidate. Leftmost-longest arbitration runs only over eligible candidates (`select`).
- **PH-01 path retained for compatibility and not the PH-02 evidence path.**
- **Tests:** `excluded_longer_candidate_does_not_erase_a_shorter_eligible_one`, `rome_and_new_rome_are_both_acquired_and_leftmost_longest_selects_new_rome`.

### S-12. Boundary eligibility: `TokenBoundary` in profile v2

- **Prior behaviour:** profile v1 had no boundary rule; any literal occurrence was a candidate subject only to scope.
- **PH-02 behaviour:** profile v2 sets `TokenBoundary`. An occurrence whose neighbouring canonical byte is ASCII alphanumeric is `BoundaryExcluded`. Joiners (`' - . _ / # &`) and spaces are boundaries, so a possessive (`Harbor's` after `harbor`) is admitted. `StrictWord` is available (joiners also block) and is not the default.
- **Consequence inherited from F-A5:** non-ASCII bytes count as boundaries.
- **Tests:** `a_contained_literal_inside_a_larger_word_is_boundary_excluded`, `possessive_is_admitted_under_token_boundary_and_refused_under_strict_word`, `hyphenated_name_is_recognised_as_one_surface`.

### S-13. Per-identity source role and authority ordering

- **Prior behaviour:** `Surface.source` is the lowest role among references (F-A2). It cannot say which identity holds which role.
- **PH-02 behaviour:** each identity's role is recovered from the generation's reference index (`refs_of`). Within a span, the lowest rank wins: Canonical < Alias < AutoAlias. Equal-rank distinct identities are reported `Ambiguous` and none is chosen, not chosen by insertion, hash or pattern order.
- **Tests:** `derived_alias_loses_to_a_canonical_label_and_is_reported`, `curly_and_straight_apostrophes_share_one_surface_and_stay_ambiguous`, `same_local_id_in_two_authorities_is_two_candidates`.

### S-14. Blocked spans and span occupation

- **PH-02 behaviour:** when the single winning identity has `Conflicted`, `DanglingTarget` or `Absent` resolution, the span is `Blocked`. The blocked span still occupies its interval, so shorter eligible matches inside it are suppressed (`Overlapped`), not promoted.
- **Design choice, recorded for scientist review.** The alternative (fall back to a shorter eligible match) would let an unresolved identity silently yield to a different identity. This choice is conservative. A change would be a semantic change requiring its own test and amendment note.
- **Same occupation rule applies to `Ambiguous` spans.**
- **Tests:** `fold_into_an_absent_target_blocks_selection`, `conflicting_governed_claims_block_selection_instead_of_choosing`, `folded_identity_reports_its_canonical_target`.

### S-15. Source coordinates and bindings

- **PH-02 behaviour:** the original UTF-8 text and the canonical text are kept, with one source offset per canonical byte plus a sentinel. A canonical span `[s,e)` maps to the original `[offsets[s], offsets[e])`. A `Bound` source is verified by BLAKE3 before acquisition; a mismatch is refused with `SourceDigestMismatch`. No durable reference is created from an automaton ordinal (amendment section 5).
- **Tests:** `source_coordinates_map_back_past_multibyte_text`, `bound_source_digest_is_verified_before_acquisition`. Coordinate agreement with the independent reference is checked in `tests/reference.rs` (source spans included in every tuple).

### S-16. Explicit incompleteness and resource refusal

- **PH-02 behaviour:** a source over 65,536 bytes is refused with `SourceTooLarge`, never truncated. Literal occurrences over 4,096 stop expansion with `Incomplete(LiteralOccurrences)`. Candidates over 16,384 stop expansion with `Incomplete(Candidates)`. Selection over incomplete evidence is itself incomplete (`Selection.complete = false`). An incomplete result is never evidence of absence.
- **Tests:** `oversized_source_is_refused_not_truncated`, `literal_bound_marks_the_evidence_incomplete_and_never_claims_absence`, `candidate_bound_stops_expansion_and_reports_it`.

### S-17. Generation digest includes the reference index

- **Prior behaviour (S-6):** the generation digest covered the profile digest, authority pins, anchors and the Chrysalis bundle digest.
- **PH-02 behaviour:** the digest also covers the surface-reference index (`refs`, `compute_digest` in `generation.rs`). `derive_refs` re-derives the index from mirror inputs with `plan_entry`, so the index agrees with the store by construction; `verify()` checks it (`refs-rederived`).
- **Consequence:** PH-02 generation digests are **not comparable** with PH-01 generation digests. Profile v1's content digest is unchanged, and `v1_is_valid_and_digest_changes_with_any_policy` pins the profile digest. No PH-01 registered generation digest is replaced; the PH-01 record stays as registered.
- **Tests:** `identical_authority_content_gives_identical_generation_digest` (PH-01, still passing), `verify()` integrity tests in `lexicon.rs`.

### S-18. Partial-update quarantine (F-A6)

- **Prior behaviour:** a failed change set left the store and mirror agreeing on applied content while the authority pin did not describe the mirror. The next generation could carry a misleading pin.
- **PH-02 behaviour:** a failed change set marks the authority `Quarantined { from_revision, failed_position, cause }`. `build_generation`, `acquire` and `select` refuse while any authority is quarantined. Previously published generations remain immutable and keep their own pins. Recovery is only `resynchronise`; replay is refused.
- **Tests:** `partial_application_quarantines_the_authority_and_refuses_publication`, `a_quarantined_authority_refuses_replay_of_the_same_change_set`, `a_generation_published_before_the_failure_stays_immutable`, `partial_governance_change_is_restored_by_resynchronisation`, `partial_identity_claim_is_restored_by_resynchronisation`.

### S-19. Withdrawal ordering (finding F-A7, **not in the frozen amendment**)

- **Finding:** during PH-02 the withdrawal path removed the mirror entry before the store removal. A failed store removal therefore left the mirror changed while the store was not, creating a mirror/store disagreement that quarantine alone does not describe.
- **PH-02 behaviour:** the store is changed first. A failed removal leaves the mirror unchanged (`lexicon.rs`, comment citing F-A7). The mirror is updated only after the store change succeeds.
- **Tests:** `withdrawal_followed_by_a_refused_insert_is_recovered_by_resynchronisation`.
- **Open amendment note:** F-A7 is a new predecessor finding. The frozen amendment lists F-A1 to F-A6. Under amendment section 12 the change is not a frozen value and no measurement depends on it, but the finding should be appended to the amendment record by the scientist. This ledger is the record until then.

### S-20. Resynchronisation is atomic

- **Prior behaviour (first PH-02 build):** resynchronisation applied its per-key changes to the existing store. Each mutation cloned the full Chrysalis catalog and scanned every surface (protected `dragonfly-chrysalis` `store.rs` `apply_changes`), so a full resynchronisation was quadratic. Measured: 550,284.05 ms at 25,000 identities (receipt `receipts-PH02-measure.txt`).
- **PH-02 behaviour:** resynchronise snapshots once, builds a fresh `LexiconStore` with the configured limits, loads other authorities' mirrors in chunks of at most `max_bulk_keys`, loads the target snapshot through `load_snapshot_into` (shared with `register`), and commits only on full success. On failure the lexicon and its quarantine are unchanged.
- **Measured after repair:** 598.21 ms at 25,000 (`receipts-PH02-resync-remeasure.txt`), 12.94 ms at 1,000, 16,962.90 ms at 200,000 (`receipts-PH02-resync-200k-r1.json`, single sample).
- **Tests:** `full_resynchronisation_restores_coherence_and_matches_fresh_construction`, `failed_resynchronisation_leaves_lexicon_and_quarantine_unchanged`, `unchanged_snapshot_rebuilds_to_the_same_digest`.
- **Limit:** the repair does not change the protected store. Single-key mutations still cost O(live keys) (see the performance receipt).

### S-21. Recognition-aware reuse

- **PH-02 behaviour:** a metadata-only change (governance toggled) or a scope-only change keeps the published Chrysalis generation; the reuse is asserted through the Chrysalis counter `automaton_reused()`, not inferred from counts. A recognition-relevant change (a new surface) recompiles.
- **Tests:** `metadata_only_change_does_not_republish_recognition` (asserts `Arc::ptr_eq`), `scope_only_change_reuses_the_automaton`, `recognition_relevant_change_recompiles`.

### S-22. Evidence is generation-bound and reproducible

- **PH-02 behaviour:** evidence records its generation digest and publication number. `select` refuses evidence whose digest is not the current generation (`StaleGeneration`). `recognise_in` (explicit generation) remains valid and reproducible after the mirror has moved on. `acquire` refuses when the mirror has moved past the generation.
- **Tests:** `evidence_from_an_older_generation_stays_reproducible_and_is_not_selectable_now`, `acquisition_refuses_when_the_mirror_has_moved_past_the_generation`.

### S-23. Extended phrase admission (S-9): carried, unresolved

- **Status:** five-token identity phrases are refused with `Refusal::TooManyTokens { tokens: 5 }` and the restriction remains in force. Amendment section 4 forbids lifting it without a protected change or a separately authorised admission route. Not resolved in PH-02.
- **Tests:** `five_token_identity_is_refused_and_the_restriction_remains_in_force`, `four_token_technical_identifier_is_recognised` (the boundary case that is admitted), `five_token_surface_is_refused_by_the_inherited_four_token_rule` (PH-01).

## Inherited behaviour documented, not changed

- **Non-ASCII letters are separators** (F-A5): `Café` canonicalises to `caf`. Recognition of `Café` therefore matches on `caf` and inherits the defect. Test fixture `Caf\u{e9} Rome` exercises it in `tests/reference.rs`.
- **Reference shares the canonicaliser and `plan_entry`** with production (amendment section 9). Disclosed in the qualification report.
