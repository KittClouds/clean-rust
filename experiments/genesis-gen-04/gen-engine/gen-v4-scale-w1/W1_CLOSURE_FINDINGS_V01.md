# W1 focused closure findings (V01)

**Status:** focused correctness closure of W1-H as preferred parent, for final disposition with Scientist 2 concurrence. W1-E is retained as an alternative allocation strategy. O1 and O-SEL-1 remain reference comparators. No canonical promotion, no subsequent optimization, no repeat of the timing matrix. The earlier H/E resource results are preserved as measured.

## 1. Parent contract of `doc_winners_scores`

- **Definition (O1):** `doc_winners_scores(scratch, internal_doc, group_count)` returns the row of winner scores for one internal document, length `group_count.min(32)`.
- **Callers:** one, `ScoredCandidates::pool_features_into`, which passes the query's own `group_count`. `DenseIndex` is `pub` inside `direct_runtime`, but `GenEngine.index` is private, so outside code reaches the accessor only through `pool_features_into`.
- **Clamp under W1:** the row base is `internal_doc * stride`, and the length is `group_count.min(32).min(stride)`.

**Effect on legitimate observations: none.** A legitimate request passes the query's own width, so `group_count == stride`. Checked:

| Request | Fixed-width (O1) | W1-H | Result |
|---|---|---|---|
| Query width 5, legitimate (`group_count = 5`) | 5 entries | 5 entries, identical values | identical |
| Query width 5, oversized (`group_count = 32`) | 32 entries (includes stale groups beyond the query) | 5 entries | differs, by design |
| Last document row (doc 39), width 5 | 5 entries | 5 entries | identical |
| Pool features after refused queries (width 16, 3) | equal to a fresh workspace | equal to a fresh workspace | identical |

**Decision for disposition.** The oversized case is not a legitimate observation: the 27 tail entries are scores left by earlier queries, not winners of the current query. The W1 clamp turns that undefined read into a bounded one. It is a clarification of an out-of-contract call, not a change to the observation a caller can get. The API signature is unchanged. Scientist 2 should confirm that this is an acceptable reading, since it changes the return value of an out-of-contract call.

Tests: `w1_contract_tests` (active width, 2 tests) and `o1_contract_contrast` (fixed width, 1 test). Both pass.

## 2. Width boundaries and transitions

Digest comparisons of the full public observation (candidate count, snapshot, packed identities, menu length, pool features with borrowed group strengths, eligible inventory) against W1-R0, one workspace reused across 600 queries per run, 4,200 fields per run:

| Run | Schedule | Last-doc forced | Refused queries injected | H mismatches | E mismatches |
|---|---|---|---|---:|---:|
| A | 1, 32, 1, 8, 16, 8, 31, 32, 16 | yes | yes (empty and 33-token) | 0 | 0 |
| B | 16, 31, 32, 1 | no (random documents) | yes | 0 | 0 |
| C | default cycle 8, 1, 3, 8, 2, 5, 1, 8, 4, 6, 1, 7, 2, 8, 3 | no | yes | 0 | 0 |

- **Widths 16, 31 and 32** are exercised in runs A and B, including the 1 → 32 → 1 and 8 → 16 → 8 transitions in run A.
- **Last-document and last-group addressing:** run A forces every query onto the last document, and width 32 addresses group 31. A unit test (`w1_repr_tests`) checks the last document and last group at each width in the transition sequence and verifies that neighbouring documents and groups stay unmatched. It passes.
- **Disjoint touched sets:** runs B and C draw each query from a random document, so consecutive queries touch disjoint sets.
- **Refused queries:** 133 to 135 zero-candidate rows per run include the refused queries. The refused queries do not change the authoritative or observed state.
- **Epoch reuse:** every run reuses one workspace for 600 queries, so the document epoch advances on every query. Epoch wrap of the 32-bit stamp is not reachable at this scale and was not tested directly.

## 3. Sensitivity to incorrect explicit group and descriptor decoding

Two incorrect decode rows were implemented as feature-gated defect controls in the compact decoder (`w1_defect_rem`, `w1_defect_off`). Production uses the explicit group coordinate.

| Defect | Run A | Run C | Fixed width 8 (200 queries) |
|---|---:|---:|---:|
| Remainder recovery of the group (`slot % 32`) | 1,506 of 4,200 fields | 1,946 of 4,200 | 934 of 1,400 |
| Off-by-one group (`g + 1`) | 1,909 of 4,200 | 1,721 of 4,200 | not run |

The remainder defect is correct only when the stride is 32. Its detection at fixed width 8 confirms the stride is the trigger, not the width change. The production build reproduces the reference on every run, so the explicit coordinate is the only correct decode.

## 4. H retained capacity and E residual (8-document lifecycle, instrumented)

- **W1-H retains the fallback score array.** After the fallback, the score array keeps its full-width capacity of 256 elements (32 groups × 8 documents), 1,024 bytes. The compact ordinal array returns to width 2. The net residual over the first compact state is 1,000 bytes: 992 bytes of score array and 8 bytes of ordinal array. This is the high-water behaviour the policy is designed to show.
- **W1-E residual of 40 bytes is explained.** The first compact query is width 1: score capacity 8 elements (32 bytes), ordinal 8 bytes, total 40 bytes. The compact query after the fallback is width 2: score capacity 16 elements (64 bytes), ordinal 16 bytes, total 80 bytes. The difference, 40 bytes, is one extra group across 8 documents at 5 bytes per slot. There is no retained fallback allocation: reclaim restores the width-2 compact size exactly.
- **R0 returns exactly** to its first compact state (82,984 bytes before and after the fallback cycle, in the instrumented run).

## 5. Historical developmental, Tiered and feature suites

| Suite | Result |
|---|---|
| Default (no features) | 67 passed, 0 failed |
| `o1_compact` | 73 passed, 0 failed |
| `o1_compact, w1_active` | 70 passed, 0 failed |
| `o1_compact, w1_active, w1_e` | 70 passed, 0 failed |
| `o1_compact, o1_shadow, w1_shadow` | 73 passed, 0 failed |

The suites include `tests/` (historical parity, ACQ v01 gates, entropy gates, V3 math gates, v401b controls) and the in-crate unit tests. The fixed-width O1 layout tests run on fixed-width builds only, because they assume the 32-slot row. Their active-width counterpart is `w1_repr_tests`.

**Tiered admission:** W1-H and W1-E match W1-R0 on all four 10K populations, 28,000 fields each, zero mismatches.

## 6. Preserved results

- Memory: W1-H saves 1.2 MB at 10K with fixed width 8, and 12.0 MB (H) or 15.0 MB (E) at the 100K schedule's final width. These figures are unchanged.
- Timing: no population resolved under the classifier. Not repeated.
- Shadow: the active-width shadow is clean on 10.3 M (schedule) and 22.0 M (fixed width 8) checks. Both defect controls are detected.

## 7. Disposition requests

1. **Contract:** accept the clamp as a bounded read for an out-of-contract oversized request, which changes only that call's return value. Confirm with Scientist 2.
2. **Parent:** W1-H passes the focused closure. Recommend it as the experimental parent, subject to Scientist 2 concurrence.
3. **Alternative:** retain W1-E as the reclaiming allocation strategy. It is exact, with an extra cost of about 230 KB per width change at 10K.
4. **Unresolved:** timing remains unresolved under the stated classifier. A quiet-machine repeat would be needed before any speed claim.
