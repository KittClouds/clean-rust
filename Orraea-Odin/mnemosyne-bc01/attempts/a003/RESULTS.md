# MNEMOSYNE BC-01 a003 results

**Disposition:** completed engineering gate; authority `proposed`, scientific qualification `HOLD`.

## Continuation checks

- Exact Rat128 coupled posteriors: success-to-failure 5/14; failure-to-success 9/14.
- Predictions: 13/28 and 15/28; after retraction 15/32, crossing the 1/2 viability threshold.
- Rat128 overflow is explicitly returned as Rational_Overflow.
- Q40 read the frozen a009 1024-byte layout: 1000 observations, 50 retractions, 1 ambiguous reconstitutions, and 50 retraction reconstitutions. The positional reader and fixed overlay recorded 0 warm query allocations.

## Quotient checks

- Coupled survival: 486 states to 324 Z-stratified quotient states; 1674 transition comparisons; Z-conditioned lumpability and fixed-point parity passed, while Z-blind grouping retained its counterexample.
- Symmetric directed-cost quotient: 162 quotient states and 39366 comparisons at each of ticks 0 and 2.
- Asymmetric controls: tick 0 concrete/quotient distance 5 / 14; tick 2 6 / unreachable (65535). Refinement to 243 singleton states passed 59049 comparisons at each tick. Stale tick stamps refused queries.

## Verification and limits

The pinned a002 executable passed 13 tests; current source passed 17 tests including a003. Two deterministic functional-runner outputs matched byte-for-byte. Frozen a007, a001, a002 and a009 inputs were checked before and after. This verifies finite model behavior and integration against the listed fixtures. It does not establish general continuation-space soundness, unbounded-stream guarantees, or scientific qualification.

Receipt SHA-256: 2ded0777b620211f2741865600987f0ecdfcdffa4d1627d95d3528e01fc4ad90
Source manifest SHA-256: e43f30a363813925b5340e5251d49072ff1f4ede019fc8d866ca982cf1d4dc46
