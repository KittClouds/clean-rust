# O-DFG-1 lock appendix S1 (V01)

**Appends to:** `O_DFG_1_LOCK_V01.md` (preserved unchanged; registered as `research:note:genesis-v4-scale-o-dfg-1:lock:20261202T014900Z`).
**Source:** Scientist 1 clarifications, recorded in the O-DFG-1 OWNER:GO directive, section 5.
**Recorded before:** any authoritative DFG-1A or DFG-1B build.

## Clarifications (binding)

1. **Empty expansion sets are NoneRare.** A group whose expansion set is empty is classified NoneRare. It is never read during eligibility. Implemented in `dfg_gate::classify` (`total == 0` returns NoneRare) and tested by `classification_classes` and `no_winner_and_empty_expansion_sets`.
2. **DFG-1A and DFG-1B require independent shadow comparisons.** Each candidate is compared against the historical Boolean separately (`shadow_a1_mismatch`, `shadow_b1_mismatch`). Neither can be promoted on the other's evidence.
3. **Required controls.** The control set includes zero and one thresholds, float32 integer-rounding boundaries (2^24 and adjacent frequencies), and non-finite threshold fallback (positive infinity, negative infinity, NaN). Covered by `zero_and_one_thresholds`, `float32_rounding_boundary_near_two_pow_24` and `nonfinite_thresholds_take_the_historical_fallback`.
4. **Correction of the historical expectation.** The prior expectation that all-Mixed queries have no optimization opportunity is withdrawn. All-Mixed queries may benefit from existential early termination (first passing retained winner accepts), while query classification adds preparation cost. Both effects are measured, not presumed. Covered by `all_mixed_query_still_short_circuits`.

## Append-only corrections recorded alongside this appendix

- The Library note of the technical review carries a placeholder evidence digest of all zeros for the Scientist 1 disposition of O-MDF-1. The correct digest of `O_MDF_1_DISPOSITION_V01.md` is recorded in a new correction note; the original note is not rewritten.
- The Library lock record and receipt record of O-MDF-1 carry `bytes: 0` metadata. The correct sizes are recorded in a new correction note; the original records are not rewritten.

## Scope

No change to the lock's arms, exclusions, decision rule or verification requirements. This appendix only binds the four clarifications above.
