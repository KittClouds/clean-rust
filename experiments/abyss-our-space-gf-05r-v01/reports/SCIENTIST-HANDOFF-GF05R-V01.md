# Scientist handoff · ABYSS GF-05R

## Decision

The authorized synthetic Continuity Reckoning is complete for run `gf05r-continuity-reckoning-v01-a002`. Scientific qualification remains **HOLD**. Stop here for independent scientist review; GF-06 was not started.

## Result

- Fresh DEV/SELECT/STRESS and burst/deletion inputs are bound by the corrected population manifest; main-role action count is 62, not the V01 metadata's 64.
- 48 candidate policy configurations produced zero exact ranking mismatches. Rust scalar and Python arbitrary-precision ranking digests agreed for every configuration.
- RisingBoundaryFrontier was correct for present answers under the fixed total-key and complete-action contract. On STRESS M=34, median path time was 7.33 ms vs 192.07 ms full scan; M=10 reacquired 22 times. Higher capacities increased hash-table and output-sort costs. FixedUnbounded remained the fastest unbounded comparator.
- Twelve cross-process publication races had one winner each. All six process-exit recovery points returned only the old valid or new committed head. Reclamation remains conservative. The synthetic disclosure test is not a real source permission test.
- Full workspace test suite for this isolated copy: 56 passed, 0 failed. Runtime resource sample: 6631 ms wall, sampled parent peak private bytes 30,490,624; children not aggregated.

## Required limits for review

The evidence does not include real archive completeness, device I/O, cold-cache timing, allocator-observed memory, OS crash/power-loss durability, real authorization TOCTOU behavior, unbounded identity insertion, rescoring/query mutation or arbitrary workload generalization. No performance result waives exactness. Missing archive information is not a negative scientific finding.

## Next decision

Independently review the exact source and population manifests, 48 comparator digests, six recovery checkpoints, 12 publication races, negative-data ledger and admission boundaries. Qualification and any later GF-06 scope require a separate decision.

## Pointers

- [Continuity atlas](ABYSS-CONTINUITY-ATLAS-GF05R-V01.md)
- [Hypothesis crosswalk](GF05R-HYPOTHESIS-CROSSWALK-V01.md)
- [Negative-data ledger](GF05R-NEGATIVE-DATA-LEDGER-V01.md)
- [Organ disposition](GF05R-ORGAN-DISPOSITION-V01.md)
- [Corrected source manifest](../SOURCE-MANIFEST-GF05R-V02.json)
- [Corrected population manifest](../data/gf05r-populations/POPULATION-MANIFEST-GF05R-V02.json)
- [Computational receipt](../results/GF05R-COMPUTATIONAL-RECEIPT-V02.json)
- [Independent parity](../results/GF05R-INDEPENDENT-PARITY-RECEIPT-V01.json)
- [Runtime resource receipt](../results/GF05R-RUNTIME-RESOURCE-RECEIPT-V01.json)
- [Test log](../results/GF05R-WORKSPACE-TEST-RECEIPT-V02.log)
- [Failed attempts](../results/GF05R-ATTEMPT-LOG-V01.md)
