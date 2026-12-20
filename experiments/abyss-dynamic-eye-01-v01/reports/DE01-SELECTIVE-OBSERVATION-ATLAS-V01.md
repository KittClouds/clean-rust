# DE-01 Selective Observation Atlas

**Campaign:** `abyss-dynamic-eye-01-v01` · **Execution:** bounded synthetic PASS · **Qualification:** HOLD

The integrated task is exact relationship-filtered ordered top-k with exact integer scores, canonical ID tie order, typed witnesses, full candidate-scope coverage and generation binding. The four frozen scales contain seven numeric families each: DEV 128, SELECT 1,024, SCALE-4096 4,096 and STRESS 16,384 objects; dimension 32; 8 queries × 3 consumers per fixture.

The final native run covers 28 fixture/population combinations and 672 consumer-query tasks. The independent Python oracle reports 0 mismatches. Selective and shared source scoring preserves typed scope filters; the common score pass sees only the union of explicitly permitted candidate IDs and excludes decoys.

## Scale frontier

CPU values below are summed within each reported candidate timer boundary, in milliseconds. B0 and B1 sum direct per-task/shared timers; B2/B3 sum per-task policy timers. B2/B3 policy CPU excludes coordinate-envelope construction, whose duration and bytes are recorded separately, so the selective CPU comparison is conservative against the full candidate cost. Logical source bytes include the candidate tool's stated index/envelope boundary; they are not physical I/O.

| Population role | Fixtures | Tasks | B0 direct CPU ms | B1 shared exact CPU ms | B2 fixed CPU ms | B3 adaptive CPU ms | B3 bytes saved vs B0 | B3 bytes saved vs B2 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| DEV | 7 | 168 | 0.973 | 1.571 | 7.801 | 7.297 | 10.2% | 7.9% |
| SELECT | 7 | 168 | 7.678 | 12.073 | 51.717 | 48.701 | 10.8% | 8.5% |
| SCALE-4096 | 7 | 168 | 30.788 | 48.495 | 198.810 | 190.173 | 9.6% | 7.6% |
| STRESS | 7 | 168 | 160.008 | 253.282 | 843.772 | 759.836 | 11.2% | 9.3% |
| **All** | **28** | **672** | **199.447** | **315.421** | **1102.101** | **1006.007** | **10.9%** | **9.0%** |

Across this frozen workload, B3 reduced accounted logical source bytes by 10.9% versus B0 and 9.0% versus B2; its policy timer alone used 5.04× B0 CPU, before adding envelope construction. B1 used 1.58× B0 CPU. These bounded native measurements favor direct exact execution for this workload. No physical-I/O or cold-cache claim follows.

## Terminal disposition

- **H-DE-01:** bounded support: exact outputs, scores, witnesses and scope survived early interval stopping on all tasks; B3 did not acquire every coordinate in every task.
- Static/adaptive byte savings are real in the runner's logical accounting, but index construction and certificate work remain material. B3's measured CPU does not beat direct exact.
- Cached exact duplicate queries produced 156 hits and 74304 bytes of retained payload as recorded across fixtures; that does not establish useful retention over nearby or changed queries.
- See the trace, independent parity, cost frontier and negative ledger for limits and hashes.

## Evidence

- Native: `results/DE01-NATIVE-RESULTS-FINAL-V01.json` SHA-256 `ec4afc1d7f9b0f78665c23012ddb47ca9f99641fa497fe426278915ea4139b93`.
- Independent parity: `results/DE01-INDEPENDENT-PARITY-RECEIPT-FINAL-V01.json` SHA-256 `42fbd1fb5b6cdb6a909d1c0a112ac58fc8980aa55b9e306b4d9c9ca5457b0e6f`.
- Frozen populations: `data/frozen/DE01-POPULATION-MANIFEST-V01.json` SHA-256 `4d1769e3b4b09301ad9dc7aaed4439a2ff628d42a4d0c933281329ef5455d9f3`.
