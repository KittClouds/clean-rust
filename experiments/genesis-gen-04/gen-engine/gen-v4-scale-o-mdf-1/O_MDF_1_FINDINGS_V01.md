# O-MDF-1 findings (V01)

**Status:** proposed evidence for Scientist 1 and 2 review. Nothing promoted. Metadata-only registration.

## 1. Mathematical result

The group-final minimum-df fold is exact. It folds the final winner of each document at group end, so the document minimum equals the historical minimum over non-None final winners (`O_MDF_1_FOLD_PROOF_V01.md`, lemmas A to C). Eligibility is therefore unchanged.

## 2. Equivalence and shadow

- Shadow gate (MDF-S): every touched document, coverage-independent, integer minimum and ratio bits. 127,560,785 checks, zero integer mismatches, zero ratio-bit mismatches.
- Digest parity (MDF-1 and MDF-S against MDF-0): 248,640 fields across R23, S01, LONGPROSE-DEV, SCALE 10K (four regimes) and SCALE 100K, in both admission modes. Zero mismatches. Fields include acquired candidate identities and score bits, inventory, certificate, ordered menu identities and packed identities in delivery order.
- Golden verify: 7,120 checked, zero mismatches, on MDF-0 and MDF-1.
- Default release tests: 37 library and 30 integration, exit 0.
- Canonical identity: 25 of 25 per file before and after, against the FOB pre-manifest.

## 3. Defect control

The defective transient fold produces 45 (R23), 85 (S01) and 250 (LONGPROSE) integer mismatches, all with the folded minimum below the historical value, which is the false-minimum direction. The instrument detects it. On SCALE populations the control reports nothing, because SCALE groups carry (almost) only singletons and no replacement changes a frequency. Detection is population-specific. Hand-built fixtures were not constructed.

## 4. Physical work

Per regime, totals over five arms and 200 queries:

| Regime | Historical slot reads | Historical df lookups | Fold group insertions | Fold df lookups | Folds on docs that never reach the min test |
|---|---:|---:|---:|---:|---:|
| 10K moderate | 19.07M | 2.61M | 3.14M | 3.14M | 16.7% |
| 10K ubiquitous | 27.42M | 14.98M | 53.72M | 53.72M | 72.1% |
| 10K mixed | 65.68M | 16.56M | 17.41M | 17.41M | 4.9% |
| 10K rare | 0.80M | 0.10M | 0.12M | 0.12M | 17.2% |
| 100K mixed | 663.75M | 177.0M (non-None) | 186.15M | 186.15M | 4.9% |

The fold removes the historical reads of None slots (49M on mixed). It does not remove document-frequency lookups: the fold performs one lookup per final winner (17.4M on mixed), the historical scan one per non-None slot (16.6M). Ubiquitous performs about 3.6 times the historical lookups, because each of its 54M group winners is folded.

## 5. Performance (acquisition p50, MDF-0 against MDF-1, three rotated repeats)

Pre-registered rule in `O_MDF_1_LOCK_V01.md`. Reduction is positive when MDF-1 is faster.

| Regime | Median reduction | Repeats | Disposition |
|---|---:|---|---|
| 10K moderate | -27.5% | -49.1, -7.8, -27.5 | MEASUREMENT_INCONCLUSIVE (all three repeats slower; candidate spread above threshold) |
| 10K ubiquitous | -62.0% | -62.0, -64.9, -58.1 | RESOLVED_REGRESSION |
| 10K mixed | -36.6% | -32.2, -37.5, -36.6 | RESOLVED_REGRESSION |
| 10K rare | -11.5% | -40.1, +12.5, -11.5 | NO_RESOLVABLE_IMPROVEMENT |
| 100K mixed | +0.75% | -11.3, +23.3, +0.75 | NO_RESOLVABLE_IMPROVEMENT (contemporaneous spread 41%) |

End-to-end medians follow the same direction (-24.5%, -59.4%, -34.6%, -6.2%, +0.6%).

Context: the host ran faster during this matrix than during the O-SEL-1 matrix (MDF-0 ubiquitous about 1,170 µs against 1,400 µs earlier). The comparison is paired within each repeat, so the baseline shift does not change the sign of the difference.

## 6. Pre-registered hypothesis check

- Predicted net gain on 10K and 100K mixed: **not supported.** Mixed regressed, and its eager fraction (4.9%) is small.
- Predicted eager-fold regression on ubiquitous: **supported.** Ubiquitous showed the largest regression, and its eager fraction (72%) is the largest.

## 7. Attribution (evidence-limited)

The counts support three statements:

1. The fold does not reduce document-frequency lookups in any regime; on mixed it performs slightly more.
2. Eager folding explains the ubiquitous regression consistently with its 72% eager share, but does not explain mixed, where only 4.9% of folds are eager.
3. On mixed, the saving is the historical reads of None slots, which are cheap, contiguous and cache-friendly. The fold pays for each final winner with a group-list push, a group-end read of the winner kind and a document-frequency lookup, plus integer minimum updates and first-touch initializations.

The regression on mixed is consistent with per-winner bookkeeping costing more than the None-slot reads it removes. The data do not separate the group-list, minimum-update, lookup and initialization costs, since per-component timers are excluded by the directive. No causal split is claimed.

## 8. Workspace and memory (closeout of O-SEL-1 boundaries)

Retained logical capacities after warm-up, relative to SEL0 (S1c). SEL0 is the reference and grows `pool_cands` to the largest eligible count, while O-SEL-1 and MDF-0 bound it at `min(E, K_A)`.

| Regime | MDF-0 minus SEL0 | MDF-1 minus SEL0 | MDF-1 minus MDF-0 |
|---|---:|---:|---:|
| 10K moderate | -15 KB | +73 KB | +88 KB |
| 10K ubiquitous | -114 KB | +32 KB | +146 KB |
| 10K mixed | -15 KB | +130 KB | +146 KB |
| 10K rare | +80 KB | +161 KB | +81 KB |
| 100K mixed | +17 KB | +1.34 MB | +1.32 MB |

The nominal `+8 bytes per document` figure from O-SEL-1 is replaced by these measured deltas. The O-SEL-1 `pool_cands` bound offsets much of the eligible-buffer cost; the fold adds 8 bytes per document (`doc_min_df`) and a group list whose capacity follows its largest observed group (512 KB at 100K). Resident memory is not measured.

Full menu and delivery verification: ordered menu identities and packed identities in delivery order are digested and equal. Payload bytes and attachment byte decisions are not separately digested. Adaptive delivery profiles were not evaluated in this flight.

## 9. Open limitations

- Scientist 2 concurrence and the NEW OWNER:GO gate apply to any further work.
- Per-component attribution of the fold cost is not measured.
- The synthetic fixture controls were not constructed.
- Hardware counters not measured; 7,200 assertion recount not performed.
- SCALE populations cannot exercise the defect control.
