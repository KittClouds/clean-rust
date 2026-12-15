# Scientist Handoff · ABYSS GF-04

## Decision requested

Please review the bounded mathematical contracts, exactness receipts, full-population coverage checks, economics, and canonical H-IV-01 through H-IV-07 crosswalk. The engineering expedition has stopped after IV-05 as authorized. **Scientific qualification remains HOLD** pending your independent decision.

## What was established

- Frozen 28 DEV/SELECT/SCALE-4096/STRESS fixtures over seven synthetic families; largest `n=16,384,d=64`.
- Exact integer-grid score target `sum(q_j*x_j) * 2^-24`, tie key `(score desc, ID asc)`.
- 56 independent top-10 exact query sets and 168 coordinate-block certificates independently replayed, including earliest stop stages and returned IDs.
- 28 bitplane files decoded independently; 135,274,496 coordinate interval containment checks passed. All 24 nonzero queries required 13/13 planes; the four zero-query cases required 0/13.
- 28 full-coverage box receipts recomputed from all candidate IDs. Zero coverage or ranking mismatches. 81/595 boxes were pruned, all on zero-query controls.
- 24 differential arms reconstructed the exact integer ranking across group sizes 4, 8, and 16.
- Full workspace regression: 52 tests passed.
- V03 intersected bounds for all 151,424 candidates under identical source, generation, units, and score contract; independent verification found zero invalid deliveries. The Rust run completed within the 256 MiB working-set guard at 54,759,424 bytes peak.

## Main economic finding

The exact scan won the tested workload. Block methods saved 9.52% of logical coordinate reads in aggregate, but the candidate norm index scanned all 9,662,464 candidate coordinates once; median block certificate loops were 1.77-2.94 ms against 0.337 ms for exact score-and-sort. Packed bitplanes reduced candidate payload to 40.625% of raw source bytes but direct compressed scoring was 14.07× the exact scan median; progressive certification was 10.23 ms. Physical disk bytes and cold-cache behavior were unavailable.

The zero-query shortcut is the only clear early-stop case that does not need a learned policy or a decoded score. Shared-center residuals were smaller on their intended family, but did not establish an all-in advantage or a correlation admission threshold.

## Evidence pointers

- [Progressive Atlas](ABYSS-PROGRESSIVE-ATLAS-GF04-V01.md)
- [Progressive structural and arithmetic contract](../contracts/PROGRESSIVE-CONTRACT-GF04-V01.md)
- [Pinned sources and direct Owner authority](../SOURCE-MANIFEST-GF04-V01.json)
- [Frozen population manifest](../POPULATION-MANIFEST-GF04-V01.json)
- [Independent parity receipt](../results/gf04-v03/GF04-INDEPENDENT-PARITY-RECEIPT-V01.json)
- [Independent verifier retry log](../results/gf04-v03/INDEPENDENT-VERIFIER-RETRY-LOG.md)
- [Hypothesis crosswalk](../results/GF04-HYPOTHESIS-CROSSWALK-V01.json)
- [Complete metrics summary](../results/GF04-METRICS-SUMMARY-V01.json)
- [Negative-data ledger](NEGATIVE-DATA-LEDGER-GF04-V01.md)
- [Resource frontier](COMPUTATIONAL-RESOURCE-FRONTIER-GF04-V01.md)
- [Scoped organ disposition](SCOPED-ORGAN-DISPOSITION-GF04-V01.md)
- [Original scratch retrieval status](../sources/ORIGINAL-MATH-SCRATCH-RETRIEVAL-GF04-V01.md)

## Review questions

1. Are the exact integer, decoder interval, bitplane, differential, and population-box contracts valid within their stated input domains?
2. Is the zero-query key shortcut sufficient evidence for H-IV-05, or should that remain a negative/degenerate control only?
3. Should query-energy ordering remain a comparator after its bounded logical savings, given that direct exact scan was faster and the candidate norm index reads the full source?
4. What repeated-query count and physical I/O evidence would justify revisiting admission without changing the frozen populations or weakening exactness?

No semantic encoder, holdout, production, GF-05, or real archive traversal was used. The unavailable original scratch run is recorded separately from reconstructed controls.
