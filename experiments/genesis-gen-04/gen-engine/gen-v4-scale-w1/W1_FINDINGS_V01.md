# GENESIS W1 findings: active-width winner storage (V01)

**Status:** completed scientific findings for disposition. Not promoted. No canonical integration. O1 is the accepted experimental parent; O-SEL-1 is the historical comparator. The W1 execution lock named in the directive (`W1_EXECUTION_LOCK_V01_1.md`) is **not present on disk**; this flight follows the directive text, and every decision rule used is stated where it is applied.

## 1. Question and arms

Can physical winner-state storage follow the prepared query width rather than the engine's 32-group capacity, with exact retrieval mathematics and unchanged observation contracts?

| Arm | Storage | Status |
|---|---|---|
| W1-R0 | O1 fixed-width compact (stride 32) | reference; digest-identical to accepted O1 |
| W1-S | fixed-width authoritative with an independent active-width shadow | verification arm |
| W1-H | active width (stride = prepared width), high-water retained | authoritative |
| W1-E | active width, reclaimed on every width change | authoritative |
| O-SEL-1 | unmodified historical source, same harness | cumulative comparator |

## 2. Exact logical-coordinate equivalence (investigation 1)

Addressing is `doc * stride + group`. Each winner-state access uses the query's own stride (20 sites in the scoring, eligibility, selection and accessor code). The descriptor accessors take the group coordinate explicitly (`kind_at(slot, g)`, `qual_at(slot, g)`), so the group index is no longer recovered from the slot by a remainder. Fallback queries keep the full-width historical arrays (stride 32).

| Check | Scope | Result |
|---|---|---|
| SCALE per-query digests, W1-R0 vs O1 V02 | 5 populations, 7 fields per query, 35,000 fields | 0 mismatches |
| SCALE per-query digests, W1-H vs W1-R0 | same | 0 mismatches |
| SCALE per-query digests, W1-E vs W1-R0 | same | 0 mismatches |
| Width-varying schedule (500 queries, widths 1–8 with OOV groups) | W1-H and W1-E vs W1-R0 | 3,500 fields each, 0 mismatches |
| Fallback lifecycle, 9 steps, vs accepted O1 lifecycle | R0, H, E | 54 fields each, 0 mismatches |
| Golden verification | R0, H, E | 7,120 checked, 0 mismatches each |
| Representation tests (`o1_repr_tests`) | W1 tree | 5 passed, 0 failed |

SCALE queries are fixed at eight groups, so the SCALE parity exercises stride 8 against stride 32. The width-varying schedule exercises every transition from 1 to 8 groups, including OOV and empty-expansion groups, and the borrowed-score observation (`pool_features`) for every pool document on every query.

## 3. Public observation compatibility (investigation 2)

- `pool_features_into`, `candidate_snapshot_into`, `select_menu`, `pack`, `v3_inventory_into` keep their signatures and are digested per query (§2).
- `DenseIndex::doc_winners_scores(scratch, internal, group_count)` now reads the row at the query stride, and its length is clamped to `min(group_count, 32, stride)`. For every valid call (the pipeline passes the query's own group count) this is identical to the O1 result. The clamp exists so that a larger caller width cannot read into a neighbouring document. This is the only observation-side change, and it is recorded here rather than hidden.
- `v3_score_hat` and `v3_selected_into` read the same winner state and masks, and are not separately digested.

## 4. Shadow and defect controls (investigation 1 support)

The active-width shadow (W1-S) keeps its own addressing `doc * group_count + group`, runs its own transition rule, and is compared with the fixed-width authoritative state at every group end for every touched document.

| Build | Width schedule, 10.3 M checks | Fixed width 8, 22.0 M checks |
|---|---|---|
| W1-S clean | 0 kind, 0 occupancy, 0 score, 0 quality mismatches | 0, 0, 0, 0 |
| Defect `stale` (addresses with the previous query's width) | 2,012,511 kind / 2,680,802 occupancy / 2,807,324 score / 2,012,511 quality | 16,750 / 16,750 / 21,032 / 16,750 |
| Defect `init` (skips first-touch reset) | 3,182,324 / 4,646,881 / 7,307,679 / 3,182,324 | 6,978,262 / 6,978,207 / 11,600,232 / 6,978,262 |

The authoritative digests of the defect builds are unchanged, so the defects are confined to the shadow and detected by it. Sensitivity depends on the trigger. The `stale` defect fires only on width transitions: at constant width its 16,750 mismatches all occur on the first query, when the previous width is still zero. The `init` defect fires at both widths. This is the same kind of trigger dependence recorded for the O1 C2 control.

## 5. Memory, stride and accounting (investigations 3, 5)

Accounting is kept as three separate quantities: initialized length (`Vec::len`), active logical span (documents × stride × 5 bytes), and allocated capacity (`Vec::capacity`).

**Physical stride and fixed-width storage (10K documents, width 8):**

| Build | Stride | Score bytes | Ordinal bytes | Total |
|---|---:|---:|---:|---:|
| W1-R0 | 32 | 1,280,000 | 320,000 | 1,600,000 |
| W1-H / W1-E | 8 | 320,000 | 80,000 | 400,000 |

Saving 1,200,000 bytes, exact (10,000 × 24 × 5).

**Width schedule (500 queries, 10K documents, mean width 4.47):**

| Build | Final live bytes | Peak live bytes | Final capacity (slots) | Capacity ÷ active span, mean / max | Width transitions | Grow / shrink | Initialized elements |
|---|---:|---:|---:|---:|---:|---:|---:|
| W1-R0 | 35,767,164 | 35,768,689 | 320,000 | 32 ÷ width ≈ 7.2 on mean width | 0 | 0 / 0 | 0 |
| W1-H | 34,567,164 | 34,568,689 | 80,000 | 3.16 / 8.00 | 499 | 2 / 0 | 160,000 |
| W1-E | 34,267,164 | 34,514,491 | 20,000 | 1.02 / 1.33 | 499 | 534 / 466 | 24,060,000 |

**Width schedule (100K documents, same schedule over 200 queries):** final live W1-R0 272,573,114 B; W1-H 260,573,114 B (−12.0 MB); W1-E 257,573,114 B (−15.0 MB). Peak live: W1-R0 273,444,306 B; W1-H 261,444,306 B; W1-E 260,930,728 B. Initialized elements: W1-H 1,600,000; W1-E 96,600,000.

**Width-transition allocation (10K):** W1-H transitions add no allocation beyond the ordinary per-query transients (57,956 B mean, identical to W1-R0). W1-E transitions allocate 287,515 B per query on average, about 230 KB more than the ordinary transients, because the winner arrays are resized at every change. At 100K the W1-E mean is 2.75 MB per query against 0.46 MB for the other builds.

**High-water erosion:** W1-H keeps capacity for the widest query it has seen (8 groups), so its capacity is on average 3.16× the active span and 8× at the narrowest queries. W1-E keeps capacity within 1.33× of the active span.

**Fallback lifecycle and reclamation (8-document fixture, bytes after each step):**

| Build | Baseline after workspace | Compact | After fallback | After compact reclaim | Net return to first compact state |
|---|---:|---:|---:|---:|---|
| W1-R0 | 82,344 | 82,344 | 85,416 (+3,072) | 82,344 | exact |
| W1-H | 81,064 | 81,104 | 85,168 (+4,064) | 82,104 | +1,000 retained (score array kept at full width) |
| W1-E | 81,064 | 81,104 | 85,160 (+4,056) | 81,144 | +40 retained (cause not isolated) |

Fallback stays full width, so every fallback query takes the full score array for its duration, as the directive requires.

## 6. Width-transition costs and workspace reuse (investigation 4)

The width sequence in §5 changes width on 499 of 500 queries. W1-H pays two growth events in total. W1-E pays one resize per change. Both keep the authoritative digests exact across every transition (§2).

## 7. Timing (investigation 7)

Qualified clean comparisons: six blocks, four-arm order rotated by block index, five timed sweeps per process, continuous admission. The statistic is the mean over five arms of per-arm acquisition p50, and the reduction is positive when the comparison is faster. The classifier is the O1 V02 rule: resolved only when all six blocks share a sign and |median| exceeds the larger contemporaneous spread and 3.6%.

| Population | W1-H vs W1-R0 (median, blocks +) | W1-E vs W1-R0 | O-SEL-1 vs W1-R0 |
|---|---|---|---|
| 10K moderate | +8.67%, 6/6, NO_RESOLVABLE_IMPROVEMENT | +0.24%, 3/6, NO_RESOLVABLE_IMPROVEMENT | −2.66%, 3/6, NO_RESOLVABLE_REGRESSION |
| 10K ubiquitous | +5.71%, 6/6, NO_RESOLVABLE_IMPROVEMENT | +9.38%, 6/6, NO_RESOLVABLE_IMPROVEMENT | +4.54%, 5/6, MEASUREMENT_INCONCLUSIVE |
| 10K mixed | +4.81%, 5/6, MEASUREMENT_INCONCLUSIVE | +5.05%, 3/6, MEASUREMENT_INCONCLUSIVE | +5.68%, 4/6, MEASUREMENT_INCONCLUSIVE |
| 10K rare | +13.18%, 5/6, MEASUREMENT_INCONCLUSIVE | −0.63%, 3/6, NO_RESOLVABLE_REGRESSION | −2.53%, 1/6, NO_RESOLVABLE_REGRESSION |
| Width schedule, 10K mixed, 500 queries | +10.13%, 5/6, MEASUREMENT_INCONCLUSIVE | +8.81%, 5/6, MEASUREMENT_INCONCLUSIVE | not applicable (schedule harness is W1-only) |

**No population resolves.** Every comparison is consistent in direction on some blocks, and the W1-H medians are positive on every population, but each median is smaller than the contemporaneous spread. The 100K width-schedule timing was not repeated, because of time and because the O1 V02 matrix already recorded 100K timing for the same fixed-width reference.

## 8. Verification boundaries

- The W1 execution lock is not on disk. Decision rules are the O1/DFG rules stated above.
- `v3_score_hat` and `v3_selected_into` are not digested directly.
- Feature-suite results (67/67) and the O1 shadow population runs were not repeated for W1; the representation tests (5/5) and golden verification (7,120/0) were.
- Timing at 100K was not repeated.
- The width schedule is a synthetic cycle (widths 8, 1, 3, 8, 2, 5, 1, 8, 4, 6, 1, 7, 2, 8, 3) over the SCALE corpus. It is a deliberate stress schedule, not a measured workload distribution.
- The ordinal-to-kind decode and the first-touch reset remain the O1 representation; W1 changes addressing and allocation only.

## 9. Disposition for scientific review

- **Exact:** logical-coordinate equivalence holds for both active-width policies, across every width transition in the schedule and across the fallback lifecycle. Shadow comparisons are clean; the defect controls are detected and trigger-dependent, as recorded.
- **Memory:** active width saves 1.2 MB at 10K and 12–15 MB at 100K relative to fixed width, with the saving depending on the policy (high-water versus reclaim). The fixed descriptor cost is unchanged.
- **Timing:** not resolved under the stated classifier. The direction favours W1-H on mixed and width-varying workloads, but the evidence does not establish a speedup.
- **Recommendation for the next experimental parent:** W1-H, the high-water active-width build, is the stronger candidate. It matches the reference exactly, adds no transition allocation, and keeps the fallback lifecycle clean. W1-E saves more retained memory at the cost of about 230 KB of extra allocation per width change, and it does not hold a timing advantage. The next step requires a quiet-machine timing repeat before any speed claim. Scientist 2 concurrence is required before W1-H is adopted as parent.
- **Preserved:** O-SEL-1 remains the historical reference. No canonical promotion. No subsequent optimization flight is proposed here.
