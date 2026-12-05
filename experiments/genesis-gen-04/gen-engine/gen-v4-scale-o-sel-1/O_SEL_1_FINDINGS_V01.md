# O-SEL-1 findings (V01)

**Status:** proposed evidence for Scientist 1 and 2 review. Nothing promoted. Metadata-only registration.

## 1. Mathematical result

Exact bounded acquisition selection is established under the historical strict total order, for both Continuous and Tiered admission (`O_SEL_1_SELECTION_PROOF_V01.md`). The retrieval path orders only the admitted prefix `P = min(E, K_A)`. The complete ranked inventory is materialized only on request.

## 2. Equivalence

- Retrieval digests (candidate snapshot, packed ids, menu length, candidate count): equal on every population and both admission modes.
- Complete inventory: equal on every population and both admission modes. This applies to the observation path and to the counting pass.
- Competitive certificate digests: equal on every arm and query. The Continuous competitive arms keep the V4-01B certificate. The Tiered competitive arms take the existing fallback in both builds.
- Total parity fields checked: 142,520. Mismatches: 0.
- Golden verify: 7,120 checked, 0 mismatches, on both builds.
- Release test suite: 37 library tests (including 6 selection oracle tests) and 30 integration tests, all passing, exit 0.

## 3. Timing (acquisition p50, mean of five arms, three rotated repeats)

| Regime | Reduction, median of 3 repeats | Repeats positive | Threshold | Candidate spread | Disposition |
|---|---:|---:|---:|---:|---|
| 10K moderate | 21.2% | 3 of 3 | 10.5% | 17.5% | RESOLVED_IMPROVEMENT |
| 10K ubiquitous | 20.0% | 3 of 3 | 6.0% | 4.9% | RESOLVED_IMPROVEMENT |
| 10K mixed | 5.3% | 2 of 3 | 3.6% | 13.6% | RESOLVED_IMPROVEMENT, marginal (repeat 0 was -6.9%) |
| 10K rare | -26.8% | 1 of 3 | 21.6% | 49.2% | MEASUREMENT_INCONCLUSIVE |
| 100K mixed (preflight) | -4.9% | 1 of 3 | 29.9% (SEL0 spread, disclosed) | 16.0% | NO_RESOLVABLE_IMPROVEMENT |

Interpretation:

- The two dense regimes carry the claim. The sort share (16 to 18%) bounds the saving, and the measured reduction is about 20%, which exceeds the sort share alone. The likely reason is that the full sort's cost (E log E on about 1,900 to 6,600 candidates) is larger than the share estimated in S1c from the sort's own measured interval. The data do not separate those two contributions, so I state the reduction as measured and not as a decomposition.
- The mixed result is marginal and should not be read as a confirmed gain.
- The rare regime is a small acquisition (about 50 microseconds). Its candidate repeats span 43 to 74 microseconds, far above its threshold, so no direction is resolved. A regression cannot be ruled out there.
- 100K mixed shows no resolvable improvement on a three-repeat preflight.
- The contemporaneous candidate spread exceeds the historical threshold on moderate, mixed and rare. The moderate result still clears its threshold by a wide margin. The conclusions above keep that uncertainty visible.

## 4. Observation cost (reported separately)

The complete-inventory accessor is much slower than the historical copy, because it sorts all eligible tuples on each call:

- moderate: about 2.6 to 2.7 microseconds (reference) against 57 to 61 microseconds (candidate),
- ubiquitous: about 9.2 to 9.3 microseconds against 273 to 279 microseconds,
- 100K mixed: about 64 to 74 microseconds against 486 to 506 microseconds.

This cost falls on diagnostic observation, not on ordinary retrieval. A consumer that requests the full inventory on every query would lose the retrieval gain.

## 5. Allocation

- Retrieval path: identical allocation calls and bytes on both builds for all four regimes and both admission modes. Lazy-inventory calls on retrieval: 0.
- Observation path: the reference allocates nothing per call. The candidate allocates one temporary copy of the eligible tuples per call (12 bytes per eligible candidate).

## 6. Selection work

On 200 queries per regime, the candidate performed about 5.1k comparator calls per moderate query (about 1,868 eligible candidates per query) and about 14.9k per ubiquitous query (about 6,593 eligible). The reference comparator count was not instrumented, so no ratio against the full sort is claimed.

## 7. Open limitations

- Scientist dispositions are stated in the directive. This flight did not verify them.
- Hardware counters were not measured.
- The historical 7,200-assertion recount was not performed.
- The reset sensitivity diagnostic remains omitted.
- Instrumentation overhead on this host is unresolved (S1c finding); the S1c timing protocol was reused, without instrumentation in the principal builds.
- The V3-AB-Ratio, V3-ABC and witness-utility arms were not part of the timing or parity matrix.
- Two binary rebuilds happened after the timing matrix (Tiered mode, line-ending normalization). Source semantics are unchanged; the final candidate passed golden and a 16,100-field parity check.

## 8. Development frontier

The dense-regime acquisition cost is now dominated by the posting traversal and the eligibility scan (S1c). The next candidates are in `O_SEL_1_NEXT_FLIGHT_PROPOSAL_V01.md`. None is authorized by this flight.
