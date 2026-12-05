# MONOLITH · Navigator & Scrooge — Developmental Closeout V01

**Status:** Completed bounded developmental continuation; proposed research evidence only.  
**Run:** `research:run:genesis-gen-04:monolith-navigator-scrooge-20261204:a001` (to be registered)  
**Prior record:** A003 stop and all earlier evidence remain unchanged. This is an append-only continuation under the Operational Flexibility Amendment.

## Disposition

1. **Exact-capacity reduction is qualified for this exposed 100K mixed build.** It reduces measured retained engine allocation in R0, P1, P2, and P2+restart, preserves the exact-capacity parity suite, and does not reduce construction peak. Keep it as a separate, lossless engineering treatment; it is not a posting codec.
2. **The bounded query-local navigator is workload-sensitive.** The first version reduced P2 header visits by 56.64% but regressed mean latency on its single paired run. The chunked v02 preserved exact results and, across four paired runs, reduced header visits by the same 56.64%; median paired run-mean latency ratio was 0.844. This is promising, not a serving qualification.
3. **Every-eighth-span restart navigation is the strongest measured access treatment here.** It preserved query outputs and access-event identities on all four 36-query pairs (144 observations), reduced header visits 93.36% and inspected header bytes 92.22%, and improved instrumented debug latency on 143/144 paired queries. It adds 8,707,284 retained directory bytes (no measured slack); after exact-capacity compaction it remains 8.39% larger than compacted P2 without the directory. It is a promising independently versioned profile, not a default promotion.
4. **P2's exact posting and occurrence streams match R0's streams record-for-record.** This establishes the inspected logical sidecar identity, including encoded impact bits, not equality of every index component or all runtime stages.
5. **The exact gap and IEEE-754 impact-bit distributions are recovered and sealed** in the full per-term and aggregate files listed in the lineage index. No codec was selected or evaluated.

## Navigation measurements

Source: the exposed 36-query LONGPROSE development workload, 3,923 access events per run, frozen P2 behavior, instrumented debug execution. Input section SHA-256 is `4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb`; query SHA-256 is `cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c`.

| Profile | Exact output/event parity | Header visits | Header bytes inspected | Extra state | Timing observation |
|---|---:|---:|---:|---:|---|
| P2 reference walk | Reference | 314,562 | 638,414 | none | Four-run pooled mean 2,422,113 ns/query |
| Query-local navigator v01 | Yes, single pair | 136,400 (-56.64%) | 275,400 (-56.86%) | up to 106,496 B reserved | Mean 2,721,225 vs 2,508,881 ns; slower in this pair |
| Query-local chunked navigator v02 | Yes, all 4 pairs / 144 queries | 136,400 (-56.64%) | 275,400 (-56.86%) | up to 109,568 B reserved; 110,080 B observed workspace | Median paired run-mean ratio 0.844; faster on 114/144 queries |
| P2 every-8-span restart directory | Yes, all 4 pairs / 144 queries | 20,890 (-93.36%) | 49,673 (-92.22%) | 8,707,284 retained bytes; no directory capacity slack | Median paired run-mean ratio 0.452; faster on 143/144 queries |

P2 payload bytes (59,560), materialized spans (3,923), and materialized occurrences (21,288) were unchanged in the one-run navigator comparison; the restart paired comparison likewise preserved all output and event identities. The repeat summaries contain per-pair files, hashes, and measurements.

Timing is diagnostic only: one exposed workload, instrumented debug execution, same-machine paired runs. It does not establish production throughput, a general latency win, or broader query-distribution performance. The restart directory and query-local cache were tested as isolated profiles, not combined.

## Exact-capacity frontier — same 100K mixed source

All four regimes use source SHA-256 `76e1c56f6b0accf7b278b257215d39409f86e8f72e02401dbdeadcc49f8f67ef`. The allocator control passed: the positive path observed exact allocate/reallocate/free deltas and the allocation-free control observed zero allocation, reallocation, and free calls. Capacity compaction also passed the exact posting, occurrence, score-bit, candidate/menu, packing, and delivery parity test.

| Representation | Retained before | Retained after exact capacity | Measured reduction | Construction peak extra |
|---|---:|---:|---:|---:|
| R0 | 249,740,044 B | 198,471,838 B | 51,268,206 B (20.53%) | 375,972,092 B |
| P1 | 179,581,774 B | 158,401,221 B | 21,180,553 B (11.79%) | 475,805,768 B |
| P2 | 124,934,874 B | 103,754,092 B | 21,180,782 B (16.95%) | 445,480,940 B |
| P2 + restart | 133,642,158 B | 112,461,396 B | 21,180,762 B (15.85%) | 454,188,224 B |

These are measured allocator-live values, not theoretical savings. Exact-capacity compaction leaves the construction-peak frontier unchanged. For P2+restart, compaction took 85.84 ms, requested 53,275,832 gross bytes over 78,339 allocations, and produced a measured live delta of -21,182,376 bytes. Roughly 1.7–1.9 KB remains between component capacity accounting and allocator-live totals across these compacted builds; it is reported as unattributed allocator overhead, not assigned to a guessed component.

## Sidecar identity and information distributions

The corrected streaming comparator verified P2 versus R0:

- Postings: 5,978,134 ordered records each; digest `eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe`; exact match.
- Occurrences: 5,894,854 ordered records each; digest `82fc377f6c6df792e5e1e6bbbce7ff01561a8d692ba2399404db94ec10d38552`; exact match.
- Both compared streams passed their header counts, record digests, and file checks.

The recovered P2/R0 posting population has 5,894,854 records across 83,280 term descriptors. Marginal document-ID-gap summaries by channel (full per-term histograms are retained):

| Channel | Postings | Distinct gaps | Gap min–max | Mean gap | Distinct impact-bit patterns |
|---:|---:|---:|---:|---:|---:|
| 0 | 5,489,941 | 28,986 | 0–93,718 | 888.445 | 6,770 |
| 1 | 5,009 | 4,933 | 1–99,984 | 49,066.190 | 4 |
| 2 | 0 | 0 | — | — | 0 |
| 3 | 389,886 | 23,687 | 0–73,310 | 4,279.775 | 255 |
| 4 | 10,018 | 4,933 | 1–99,984 | 49,066.190 | 4 |

Impacts are preserved as exact unsigned IEEE-754 bit patterns; the distribution files contain every pattern and frequency, not rounded float values. These are marginal distributions and do not alone specify codec suitability, locality, or cross-channel dependence.

## Instrument diagnosis and deviations

- The initial P2-vs-R0 comparison stopped on a false “reference record exceeds safety cap” diagnosis. The comparator was repaired to distinguish a partial length prefix from an oversized declared record; a dedicated regression test passed. The subsequent full stream comparison succeeded. This was a measurement-tool defect, not an index mismatch.
- One early restart-feature test used the old header-visit expectation and failed. The feature-specific expectation was corrected; the complete restart measurement suite then passed. The failed invocation remains in the append-only resource ledger.
- The first attempt to summarize four pairs supplied one pair and then unlabelled paths; argument parsing rejected it before analysis or output. The corrected four-pair analysis succeeded and is separately recorded in the resource ledger.
- The first cache profile’s latency regression is retained above; v02 and restart were not retroactively treated as its replacement.

The resource supervisor recorded every build, test, analysis, failure, and run. The continuation ended at 2,295.4 cumulative seconds against the 5,400-second ceiling. Peak sampled campaign disk growth was approximately 8.137 GB against the 8.590 GB early-stop threshold; output growth was approximately 673 MB against the 1 GiB output threshold. The full append-only ledger is preserved separately.

## Reproducibility identity

- Isolated source tree: 44 build.rs/source files; tree SHA-256 `71a9c86654f9bac409ab2b7c8cc0bfd676c23122f28582d52af74fa40f247a21`.
- Cargo manifest SHA-256: `826789eb7ad9600ff32484d1ecf43af89c0d01b5816fa1dbce42113d868cd6c6`.
- Cargo lock SHA-256: `d5b9e16816c2a5949c0e669e78690d950b936d53a6badfc5a7897d00aabd75a0`.
- Executable identities and selected source hashes are in `MONOLITH-NAV-SCROOGE-LINEAGE-V01.json`.
- Full output-file sizes and hashes, original A003 replay binding, and resource-ledger identity are in the lineage index.

## Limits and next scientific step

These results apply to one exposed 100K mixed corpus and one exposed LONGPROSE workload. No protected material was accessed, no historical reference was overwritten, and no codec, production profile, or combined navigator treatment was adopted. The current strongest next experiment is a separately frozen restart-directory interval sweep on multiple query-access distributions, with retained-directory cost, cache behavior, cold/warm latency, and exact parity measured together. Posting codecs should use the now-recovered per-term gap and exact-impact distributions; their treatments should remain separate from navigation and capacity compaction until independently measured.
