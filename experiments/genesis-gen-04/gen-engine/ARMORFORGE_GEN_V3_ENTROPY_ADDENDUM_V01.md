# GEN-V3-ENTROPY-00 — reconciliation addendum (V01)

**Applies to:** [`ARMORFORGE_GEN_V3_ENTROPY_REPORT_V01.md`](ARMORFORGE_GEN_V3_ENTROPY_REPORT_V01.md) and [`results/GEN_V3_ENTROPY_SUMMARY_V01.md`](results/GEN_V3_ENTROPY_SUMMARY_V01.md).
**Does not modify:** [`results/GEN_V3_ENTROPY_RESULTS_V01.json`](results/GEN_V3_ENTROPY_RESULTS_V01.json) or the lock. Both are append-only; every number below was recomputed from the recorded per-query data in that file.

This addendum records three qualifications from the reconciliation review. I checked each one against the per-query data. Two of my original statements were wrong and are corrected here.

## 1. E3b and E4 are not identical per query

- **Aggregates:** identical (R@10 0.721, nDCG@10 0.811, 269 unrelated, 130/880 delivered).
- **Top-10 order:** differs on 3 of 40 queries (Q16, Q22, Q26).
- **Top-10 membership:** differs on 1 query. Q26: E3b keeps DOC-086, E4 keeps DOC-045 (both grade 0).
- **nDCG@10:** differs on 1 query. Q16: ΔnDCG versus E0 is +0.01015 for E3b and +0.00849 for E4.
- **Delivered (packed) sets:** identical on all 40 queries.

Correction to the report: "identical nDCG deltas on 17" should read "identical on 39 of 40". The report's bottom line should read "E4 does not beat its scale-matched control in aggregate, and differs from it on 3 queries' ordering and 1 query's top-10 membership." Entropy modulation produced no measurable aggregate advantage. It did not produce literally no effect.

## 2. Equal delivery totals do not show identical membership

My original statement that "delivered evidence is identical in every arm" is wrong. Delivered sets versus E0, across 40 queries:

| Arm | Delivered sets changed | Top-10 order changed | Top-10 membership changed |
|---|---:|---:|---:|
| E1 PCI-C | 0 | 2 | 0 |
| **E2 PCI-L** | **5** | 17 | 5 |
| E3a ADD-UNIT | 0 | 30 | 17 |
| E3b ADD-MEAN | 0 | 18 | 8 |
| E4 RESO-ENT | 0 | 18 | 8 |

E2's five delivered-set changes are one-for-one document swaps:

| Query | E0 only | E2 only | Relevant delivered (E0 → E2) |
|---|---|---|---|
| Q01 | DOC-047 | DOC-116 | 2 → 2 |
| Q31 | DOC-102 | DOC-051 | 5 → 5 |
| Q33 | DOC-081 | DOC-141 | 4 → 4 |
| Q35 | DOC-004 | DOC-045 | 5 → 5 |
| Q37 | DOC-008 | DOC-004 | 6 → 6 |

Every swap preserves the relevant count, so the equal total of 130 hides five membership changes. For E1, E3a, E3b and E4, the delivered sets match E0 exactly, so their equal totals do reflect identical membership on this instrument.

Correction to the report: the sentence "Delivered evidence is identical in every arm" should read "Delivered evidence is identical to E0 for E1, E3a, E3b and E4; E2 changed the delivered set on five queries, one document swap each, with no change in relevant count."

## 3. The PCI result is scoped to the tested weighting

The negative result applies to:

- rate-based posting concentration, `J̃ = (ln m − H)/ln N` with `x = f/l`,
- on the two sparse, short-document instruments available to this flight (NEON S01: 150 documents, median 36 tokens; GEN-04 V02 and GEN-00 sets, which share the same construction style),
- used as a multiplier `h = 1 + J̃` on existing BM25F impacts or coverage weights.

It does not establish a general limitation of distributional statistics. Several conditions were not tested:

- longer documents, where term frequencies above one are common and posting supports are larger;
- corpora where concentration varies more across terms;
- other transforms of the concentration statistic, or its use as a filter rather than a multiplier;
- the raw-count and parent-normalized-TF variants, which were diagnostic only and not scored.

The report's wording "posting concentration is a weak, df-correlated signal" should be read with this scope. "Mostly length-driven" describes the rate-based statistic on these instruments.

## Other corrections found during this check

- **Harness wording:** the report says the historical entropy "behaves as a document-frequency weight". The measured fact is narrower: Spearman 1.0 for terms whose postings all have tf = 1, and 0.97 overall, on these instruments.
- **Summary table:** the "Additive / S0 median" column reports the median of the per-query mean ratio `additive / S0` across the 40 queries, not a per-document value.

## Scientific status after reconciliation

- E4 does not outperform its scale-matched additive control in aggregate. Per-query differences are small and confined to 3 queries (Q16, Q22, Q26), and E4 is not better than E3b on any of them.
- E2 changes delivered membership (five swaps, relevant count unchanged). It is the only arm whose delivered evidence differs from E0.
- The historical sets show no regressions for any arm, and the golden and parity checks are unchanged.
- Authority remains proposed. Nothing here is a recommendation to adopt any arm.
