# O1 focused closeout (V01)

**Status:** technical closeout for Scientist 1 and Scientist 2 review. Scope is the four items set in the review: C2 sensitivity, ordinal and encode/decode fixtures, live workspace measurement against O-SEL-1, and preservation of the lifecycle result. No canonical promotion. O-SEL-1 is preserved as the reference. The V02 qualified results are preserved unchanged.

## 1. C2 defect sensitivity

**Engine-level trigger: structurally unreachable under production item order.** The C2 control decodes the quality of the first expansion with the winner's kind. It is wrong only if a later same-kind position wins with a different quality. The item sets built by production code allow exactly one such pair: the compound surface item (`Compound(cid)`, quality 1.00) followed by the identity item (`Compound(cid)`, quality 0.95), pushed in that order (`direct_runtime.rs`, compound group construction). The scoring loop visits expansions in item order (`for k in 0..cnt`), and both items read the same posting list (`postings_for(Compound(cid))`). The surface position therefore writes first for every document with a positive candidate score. The identity position cannot exceed it at the same impact, because 0.95 × impact is below 1.00 × impact. An identity win while a surface position is present therefore never occurs. Ordinary tokens yield at most one item per kind. Additive fragments carry equal quality within a compound and never reach the compact path.

**Evidence:**
- Population shadow runs (v1, unqualified): C2 detected 0 of 14 population runs, consistent with the structural result.
- Production-order transition model (`production_ordered_transitions_are_exact_and_c2_not_reached`): 79,048 slots, 1,937 groups with a same-kind pair, 6,016 identity-won slots, **0 identity wins while a surface position is present, 0 C2 mismatches, 0 ordinal mismatches**.
- Reversed compound order (`reversed_order_c2_sensitivity_and_exact_decode`): 79,584 slots, **14,592 C2 mismatches**, **0 ordinal mismatches**. The instrument fires exactly when a later same-kind position with a different quality wins, and the production decode stays exact under either order.
- Direct sensitivity on the production write and decode functions (`c2_direct_sensitivity_on_production_decode`): a state no production order produces (identity written over surface through `write_winner`) decodes exactly to 0.95 through `qual_at`, while the C2 decode returns 1.00. Detected.

**Disposition:** C2 is structurally dormant in production. Its sensitivity is demonstrated on the production functions, and the transition rule is replicated in the test model from the scoring loop. The full engine path is not separately callable from a test, so the transition predicate is the test's copy of `cand > prev`. The population evidence is the only engine-level evidence.

## 2. Ordinal boundaries and encode/decode fixtures

Test-only module `o1_repr_tests` inside `direct_runtime.rs` (compiled under `cfg(test, feature = "o1_compact")`):

- **Capacity:** the 11th expansion push is refused; `MAX_EXPANSIONS = 10`; `10 <= u8::MAX` (compile-time assertion holds).
- **Encode/decode:** every ordinal 1..=10 written through `write_winner` decodes exact kind and quality through `kind_at` and `qual_at`, and the stored ordinal equals k+1. Payload extremes are included (`Alias(u32::MAX)`, `Lit(u32::MAX-1)`).
- **Unmatched slot:** ordinal 0 decodes to `None` and quality `0.0` (bit-exact).
- **Descriptor indexing:** a slot in document 1 (slot 32) decodes through group 0's descriptor row, and group 31 uses row 31.
- **Transition equivalence:** 4,000 random queries, 79,048 slots, production item order: 0 mismatches against the historical model.

All five closeout tests pass (`O1_CLOSEOUT_TEST_LOG_V01.txt`).

## 3. Live workspace allocation against O-SEL-1

Net requested heap bytes, counting allocator, this binary only. The O-SEL-1 source was built unmodified in a sibling copy with the same harness. The O1 reference build (features off) reproduces every field exactly.

| Population | O-SEL-1 workspace heap | O1 compact workspace heap | Saving | Predicted (docs × 32 × 11) | After warm-up saving |
|---|---:|---:|---:|---:|---:|
| 10K mixed | 5,572,792 B | 2,052,792 B | 3,520,000 B (3.36 MiB) | 3,520,000 | 3,520,000 |
| 10K ubiquitous | 5,572,792 B | 2,052,792 B | 3,520,000 B | 3,520,000 | 3,520,000 |
| 100K mixed | 55,522,792 B | 20,322,792 B | 35,200,000 B (33.57 MiB) | 35,200,000 | 35,200,000 |

- **Fixed descriptor cost:** 3,840 bytes (`desc_kind` 32 × 10 × 8 = 2,560 B; `desc_qual` 32 × 10 × 4 = 1,280 B), inline in the workspace. The measured inline increase is 3,864 B: the descriptors plus 24 B of flags.
- **Per winner slot:** 12 bytes historical, 1 byte compact.
- **Net effect at 10K:** the compact workspace is 36.8% of the O-SEL-1 workspace heap (2,052,792 / 5,572,792), and the warm-up total falls from 37,367,411 B to 33,847,411 B. The inline descriptor adds 3,864 B back, which is about 0.11% of the saving at 10K (about 0.011% at 100K).
- **Engine construction** is identical (31,678,843 B at 10K; 249,740,044 B at 100K).

Allocation churn per query was already identical (V02 allocation results).

## 4. Fallback lifecycle

Preserved unchanged: `O1_LIFECYCLE_V3_*` and `O1_FIXTURE_V2_FINAL_*` in this folder. Compact → historical fallback → observation → compact: fallback adds 3,072 B on the compact build and reclaim returns to baseline exactly. The lifecycle was not rerun; the binaries that produced it are unchanged in behaviour. The only source change in this closeout is the test-only module and one new measurement binary.

## 5. Identity and retrieval integrity

- The original 197,708 bytes of `direct_runtime.rs` are unchanged. The added test module begins at byte 197,708. The prefix hash equals the V02 manifest value (`dd95bbec…`).
- Golden verification rebuilt on the current tree: 7,120 checked, 0 mismatches, reference and compact.
- The source tree identity changes with this closeout (test module and one new bin). The V02 receipts keep their original identity (`3b8121c9…`). Behaviour outside `cfg(test)` is unchanged.

## 6. Limits

- C2 engine-level sensitivity is structurally unreachable and is demonstrated on the production functions, not through the full engine path.
- The transition predicate in the test model is a copy of the scoring loop's rule, not a call into it.
- The live measurement covers workspace heap and inline size; it does not measure peak allocation during queries.
- No timing was run in this closeout (per the review); V02 timing stands as recorded.

## 7. Disposition for review

C2: dormant in production, sensitivity demonstrated on the production write and decode functions, detector fires on the reversed-order states. Ordinal: exact across boundaries and 79,048 transition slots. Workspace: exact saving at 10K and 100K against O-SEL-1, with the fixed 3,840-byte descriptor cost included. Lifecycle: preserved. Recommend O1 as the parent for W1 active-width storage, subject to Scientist 2 concurrence, with O-SEL-1 kept as the reference.
