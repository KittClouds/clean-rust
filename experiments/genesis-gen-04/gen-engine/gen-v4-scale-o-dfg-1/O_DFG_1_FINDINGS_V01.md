# O-DFG-1 findings (V01)

**Status:** evidence for Scientist 1 and 2 independent review. No candidate adopted. No promotion. Metadata-only registration.

## 1. Correctness (qualification)

- **Existential equivalence.** Claim E holds: float32 rounding is monotone, so the minimum commutes with the rounding and the historical threshold decision equals the existence of a passing retained winner for every finite threshold. The empty-winner case is handled explicitly, and non-finite thresholds fall back to the historical expression.
- **Shadow gate.** DFG-1A and DFG-1B each agree with the historical Boolean on every touched document (127,725,695 checks) and at every eligibility call site (111,357,485 checks), across R23, S01, LONGPROSE, all SCALE 10K regimes and SCALE 100K, in both admission modes. Zero mismatches. Both candidates pass their own shadow gates and may be tested as authoritative.
- **Authoritative parity.** DFG-1A and DFG-1B digests equal DFG-0 on ordered menu, packed identities, candidate identities and score bits, inventory and certificate: 165,760 fields, zero mismatches. Shadow digests equal DFG-0 too.
- **Golden.** 7,120 checked, zero mismatches on DFG-0, DFG-1A and DFG-1B.
- **Feature tests.** 88 of 88 pass in each of six configurations (default, DFG-1A, DFG-1B, shadow, both controls).
- **Fixtures.** 21 of 21 pass: classification, winner transitions, numerical boundaries (exact equality, neighbours, zero and one thresholds, 2^24 rounding, non-finite fallback), randomized equivalence (40,000 cases), and both defect instruments.

## 2. Defect controls (partial)

- Strict `<` control: 725 mismatches on R23 (call sites included), and detected at the fixture level. Not observable on SCALE, which has no boundary-equal frequencies.
- Mixed-as-AllRare control: 1,060 DFG-1B mismatches on LONGPROSE and 345 at call sites, and detected at the fixture level. Silent on R23 and SCALE, which contain no Mixed groups.

The instrument detects defects only where the defect's trigger occurs. The control is population-specific, and that is recorded rather than generalized.

## 3. Work accounting (per 1,000 query rows, continuous admission)

| Regime | Historical df lookups | DFG-1A df lookups | DFG-1B df lookups | Historical slot reads | DFG-1A slot reads | DFG-1B AllRare slot reads |
|---|---:|---:|---:|---:|---:|---:|
| 10K mixed | 16.56M | 15.42M | 0 (8.5k preparation) | 65.7M | 60.0M | 41.3M |
| 10K ubiquitous | 14.98M | 14.96M | 0 (8.0k preparation) | 27.4M | 27.3M | 5.4M |
| 10K moderate | 2.61M | 2.38M | 0 (8.0k preparation) | 19.1M | 10.3M | 10.3M |
| 10K rare | 0.10M | 0.10M | 0 (11k preparation) | 0.80M | 0.45M | 0.45M |
| 100K mixed | 177.0M | 164.9M | 0 (8.4k preparation) | 663.8M | 603.2M | 403.8M |

Group classes: ubiquitous has 6,745 NoneRare of 8,000 groups; moderate and rare are all AllRare; mixed has 5,755 AllRare and 2,245 NoneRare. No Mixed group occurs on any SCALE population or on R23.

Result: on every SCALE population the classified gate removes all per-document winner-frequency lookups, which supports H2 at the counter level. It does not remove per-document class iteration: the gate still visits every group slot in two passes.

## 4. Performance (acquisition p50, three rotated repeats, reused O-MDF-1 rule)

| Regime | DFG-1A vs DFG-0 | DFG-1B vs DFG-0 | DFG-1B vs DFG-1A |
|---|---|---|---|
| 10K ubiquitous | +13.2%, RESOLVED_IMPROVEMENT (2 of 3 repeats positive) | +10.5%, RESOLVED_IMPROVEMENT (3 of 3) | +1.5%, NO_RESOLVABLE |
| 10K moderate | +6.9%, NO_RESOLVABLE (3 of 3) | +7.8%, NO_RESOLVABLE (candidate spread 48%) | +1.0%, NO_RESOLVABLE |
| 10K mixed | +0.6%, NO_RESOLVABLE | −8.4%, MEASUREMENT_INCONCLUSIVE (2 of 3 slower) | −9.1%, MEASUREMENT_INCONCLUSIVE |
| 10K rare | −6.2%, NO_RESOLVABLE | −8.3%, NO_RESOLVABLE | −12.8%, NO_RESOLVABLE |
| 100K mixed | −14.6%, NO_RESOLVABLE (3 of 3 slower, within 29% spread) | −20.4%, NO_RESOLVABLE (3 of 3 slower, within 29% spread) | −5.1%, NO_RESOLVABLE |

End-to-end medians follow the acquisition direction on each regime.

Interpretation:

- **Ubiquitous** is the regime that matches H2 and H3: most groups are NoneRare (84%), and both candidates improve acquisition, with DFG-1B the more consistent of the two.
- **Mixed** is where the classified gate costs more than the historical scan. Its counters show all df lookups removed, but the gate runs two passes over eight group classes per document. The data do not separate that loop overhead from memory-access effects, and no per-component timer was used.
- **Moderate and rare** show that the saved df lookups are too small to show up in time there.
- **100K mixed** shows a consistent slowdown on both candidates (3 of 3 repeats), but its magnitude sits inside the contemporaneous spread, so the rule classifies it as no resolvable change. The direction is recorded, not dismissed.
- A shortened eligibility stage is not a net engine improvement. Only the acquisition and end-to-end measurements above decide the disposition.

## 5. Memory

Allocation calls and bytes are identical across DFG-0, DFG-1A and DFG-1B on all four regimes. The classified gate adds only the fixed per-scratch class array and flag. No corpus-sized frequency cache was introduced.

## 6. Verification boundaries that carry forward

- Payload bytes, attachment decisions and adaptive delivery profiles remain unverified. Digest equality does not establish them.
- The 7,200-assertion recount was not performed.
- Hardware counters were not measured.
- Engine-level hand-built corpora for specific write transitions were not constructed. Population shadow covers those transitions.
- The historical legacy tier-2 backfill is excluded from the candidate and retains its own predicate form.

## 7. Open questions for review

1. Does the Mixed-group loop overhead on 10K mixed reflect the classification design or the memory traffic of the two passes? Attribution needs a separate, authorized metrology flight, not an inference from these data.
2. Is the 100K mixed slowdown inside the contemporaneous spread a real effect? Three repeats cannot settle it; the rule classifies it as no resolvable change.
3. Are the population-specific defect controls acceptable as the defect evidence, given the directive's requirement that detection not rely on counters alone?
