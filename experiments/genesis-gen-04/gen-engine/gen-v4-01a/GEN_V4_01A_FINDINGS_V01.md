# GEN-V4-01A — capacity ascent, findings (V01)

**Flight status:** executed in the isolated tree `gen-engine-v4-instr/`. Canonical `gen-engine/src` unchanged. No salience truncation, no scoring change, no new operator. Registered against `research:run:gen-v4-02d:track-b:20261201T020707Z`.

**Labels:** VERIFIED (measured in this flight), MEASURED, CORRECTED, NOT_TESTED, UNOBSERVABLE.

## 0. Disposition

**The 128-group capacity is implemented, verified and executable.** Q43 (33 query groups) now executes under the V4 capacity, and every historical check passes at the historical capacity: 7,120/7,120 golden digests, 7,200/7,200 historical parity checks, 31+11+5+6 unit and gate tests, and the developmental outputs (R23 and S01) are identical in menus, deliveries and traces. The capacity intervention is closed.

What Q43's execution does **not** establish: V3-A at capacity 128 delivers 4 of 4 strong witnesses and 3 of 3 component groups, but the component definitions for Q43 contain a duplicate (C1 and C2 both name DOC-034; see §5). That completeness result should be read with that caveat.

## 1. Versioned capacity

- `DenseIndex.query_group_capacity` is the per-index capacity. Default `HISTORICAL_GROUP_CAPACITY = 32`. The V4 arm sets `V4_GROUP_CAPACITY = 128` through `GenEngine::with_query_group_capacity`.
- The refusal check is `raw_toks.len() > query_group_capacity`. It returns `QueryTooLarge` for the historical capacity (unchanged string) and `QueryCapacityExceeded` for the V4 capacity, so the over-capacity diagnostic is explicit.

## 2. Dependency audit (VERIFIED)

| Structure | Pre-flight | V4-01A |
|---|---|---|
| Group capacity constant `MAX_GROUPS` (winner arrays, per-query arrays, component and span arrays) | 32 | 128 (array size only; behaviour bounded by `group_count` and the capacity field) |
| Winner score, quality and kind arrays (`n_docs × MAX_GROUPS`) | 32 slots per doc | 128 slots per doc |
| Group bitmasks (`by_field`, `fpg`, `fmask`, `gmask`, `v3_group_mask`, `v3_final_masks`, `sel_masks`, phrase and ordered-fraction helpers) | `u64` (64 groups) | `u128` (128 groups) |
| `weighted_jaccard` bit loop | `take(64)` | `take(128)` over `u128` masks |
| Span and component limits (`n_spans < MAX_GROUPS`, `n_comp >= MAX_GROUPS`) | 32 | 128 (cannot bind for ≤ 32 groups, since spans and components are bounded by the group count) |
| Refusal threshold | constant 32 | per-index capacity field |
| Legacy `engine.rs` search path (`MAX_QUERY_GROUPS = 32`) | 32 | **retained at 32, not on the GenEngine path** (the observed refusals come from the direct path; the legacy path is not exercised by the battery) |

## 3. Boundary battery (MEASURED; `gen-v4-01a/raw/V4_01A_CAPACITY_RAW.json`)

| Query groups | Historical (cap 32) | V4 (cap 128) |
|---|---|---|
| 31 | executed (group_count 31) | executed (31) |
| 32 | executed (32) | executed (32) |
| 33 | `QueryTooLarge` | executed (33) |
| 64 | `QueryTooLarge` | executed (64) |
| 127 | `QueryTooLarge` | executed (127) |
| 128 | `QueryTooLarge` | executed (128) |
| 129 | `QueryTooLarge` | **`QueryCapacityExceeded`** (explicit diagnostic) |

All executed queries return 10 delivered items under the battery's default plan.

**Bit-level oracle (VERIFIED).** The touched-ledger `matched_groups` count must equal the number of query groups present in each document, computed independently from the synthetic presence rule. Results (0 mismatches in all cases):
- Capacity 32: N = 31, 32 (199 touched documents each).
- Capacity 128: N = 31, 32, 33, 64, 65, 127, 128 (199–200 touched documents each). The maximum observed matched count is 128, which exercises bits above 63 and above 127.

**Ranking oracle: not valid, not used.** The first battery expected the full-coverage document to rank first. That expectation also failed at the historical capacity for N ≤ 32, so it is not a valid oracle for this corpus (length normalisation and structural scoring dominate). The bit-level oracle replaces it. This is a CORRECTION of the battery's design, not an engine finding.

**Group-index edge cases (VERIFIED, executed):** duplicate groups (20 groups from a repeated 10-term query), OOV groups (12 in-vocabulary + 2 OOV), a 63/64/65 word-boundary query, and a late-bit-only query (70, 71, 72, 90) all execute and deliver 10 items.

## 4. Historical parity

| Check | Result |
|---|---|
| Golden digests (`gen-golden verify`) | 7,120 checked, 0 mismatches |
| Historical parity test (`tests/historical_parity.rs`, asserts 7,200 queries and 7,200 checks) | passed |
| Unit tests (`src/lib.rs`) | 31 passed |
| Gate tests (acq_v01 11, entropy 5, v3_math 6) | all passed |
| Developmental outputs, Track B (`V4_R23_*`, `V4_S01_*`, eight files) | identical menus, deliveries and traces to the pre-widening run (0 differences) |

## 5. Q43 evaluation (separate from historical parity)

| Arm | Capacity | Execution | Groups | Delivered | Strong delivered (of 4) | Component coverage |
|---|---|---|---:|---:|---:|---|
| V3-A | 32 | refused (`QueryTooLarge`) | — | — | — | — |
| V3-A | 128 | executed | 33 | 10 | 4 | 3 of 3 |
| V3-AB | 32 | refused | — | — | — | — |
| V3-AB | 128 | executed | 33 | 19 | 4 | 3 of 3 |

- **Successful execution:** yes, under capacity 128 (both arms).
- **Strong evidence delivered:** all four strong witnesses (DOC-033 to 036) are delivered in both arms.
- **Complementary completeness:** 3 of 3 component groups covered in both arms. **Caveat:** the adjudicated component definitions for Q43 list **C1 and C2 as the same single document (DOC-034)**, so the three groups are effectively two distinct witnesses. The completeness figure is therefore a weaker claim than it appears. This is a definitional issue for the Q43 component record, not a capacity result. It needs to be resolved in the component record before any complementary Q43 result is reported.
- **Execution acceptance does not imply correct evidence retrieval.** The four strong documents are delivered by V3-A and V3-AB at capacity 128, and the battery does not assess ranking quality beyond this.

## 6. Memory, initialisation, warm allocation and latency (MEASURED)

**Index and scratch memory.**
- The index footprint is unchanged by the capacity (the capacity affects only query-time arrays).
- The per-document winner arrays are sized for 128 groups. At 200 documents this is 200 × 128 × (4 + 4 + 8) bytes ≈ 410 KB per workspace, against about 102 KB at 32 groups. **This expansion applies to the historical profiles too**, because the array size is flight-wide. It is a real resource cost of the change, not a behavioural one, and it grows linearly with corpus size.
- Initial scratch capacity snapshot (R23, 200 documents): `(200, 256, 256, 256, 256, 192)`.

**Warm allocation behaviour.** Allocation calls and bytes per warm query scale with query-group count, and scratch capacity is stable after warm-up in every case:

| Groups | Allocation calls / query | Bytes / query | Warm p50 / p95 / p99 (µs) |
|---:|---:|---:|---|
| 8 | 43 | 2,015 | 4.0 / 7.8 / 8.0 (cap 128) |
| 32 | 163 | 8,303 | 13.0 / 13.1 / 18.4 (cap 128) |
| 64 | 323 | 16,687 | 24.7 / 24.8 / 29.5 |
| 128 | 643 | 33,455 | 49.6 / 72.4 / 103.8 |

The historical-capacity rows at 8 and 32 groups show the same allocation counts and similar latency (cap 32: 13.4 / 24.6 / 26.6 µs at 32 groups), so the historical profiles are not penalised per query. The latency spread at 32 groups differs between capacities within one host run (single host, not a portable benchmark).

## 7. Corrections and limits

1. **Ranking oracle** in the first battery was invalid; replaced by the bit-level oracle (§3).
2. **Q43 component definitions** contain a duplicate (§5). The completeness result is conditional on that record.
3. **Scratch memory** grows for the historical profiles because the array size is flight-wide. A capacity-proportional allocation is the natural follow-up, but it is a separate engineering change and was not made here.
4. **Legacy `engine.rs` path** keeps the 32-group constant; it was not exercised by any test in this flight.
5. **Latency** is single-host and descriptive; allocation counts are per-query on a synthetic corpus and a single R23 workspace.
6. **Salience truncation** and any scoring change are out of scope and were not introduced.

## 8. Terminal objective

The capacity intervention is closed:
- 128-group execution is available behind a versioned capacity, with the 32-group profiles preserved (golden, parity, unit and developmental outputs all unchanged).
- Above 128, the refusal is explicit (`QueryCapacityExceeded`).
- Q43 executes at capacity 128 and delivers all four strong witnesses in both V3 arms, with a component-completeness caveat from the duplicate definition.
- The memory cost of flight-wide array sizing is reported as a real, uncorrected resource expansion for the historical profiles.
