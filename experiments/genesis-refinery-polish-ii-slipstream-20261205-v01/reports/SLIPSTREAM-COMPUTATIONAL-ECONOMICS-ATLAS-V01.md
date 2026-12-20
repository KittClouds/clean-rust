# Slipstream computational economics atlas V01

## Measurement boundary

Allocator-live values are requested allocator bytes for a warmed, reusable workspace. Peak-live is the allocator peak observed during workspace setup and warmup. These are not process commit, working set, or total engine memory. Query latency comes from separate uninstrumented runs, 21 samples per query, and is p50/p95/p99 for acquire, menu, and pack with a reused workspace; source acquisition is excluded. The complete-inventory timings are a separate opt-in operation.

The populations are deterministic synthetic records, not an operational corpus. Exact result digests matched the dense reference for the queried cases in the final v02 measurements. No cache counters were available, so locality remains a hypothesis.

## Workspace measurements

| Population | Dense retained / peak | W256 retained / peak | W2048 retained / peak | W16384 retained / peak |
|---|---:|---:|---:|---:|
| S01, 150 docs | 38,358 / 39,345 B | 77,010 / 77,997 B | 202,450 / 203,437 B | 1,205,970 / 1,206,957 B |
| Synthetic 10K | 859,848 / 860,006 B | 473,816 / 480,096 B | 506,840 / 513,120 B | 779,224 / 785,504 B |
| Synthetic 100K | 7,914,856 / 7,915,014 B | 2,544,840 / 4,322,280 B | 2,585,032 / 4,329,448 B | 2,914,760 / 4,386,792 B |
| Synthetic 1M | 74,794,920 / 74,795,078 B | 25,044,840 / 43,022,280 B | 25,085,032 / 43,029,448 B | 25,414,760 / 43,086,792 B |

At one million documents, the retained workspace was about 66% lower and setup peak about 42% lower than dense. This is a meaningful workspace reduction. It is not a total O(window) bound: remaining population-sized scratch explains the roughly 25 MB retained floor. At S01, each window exceeds the 150-document fixture and the extra bookkeeping costs more than dense.

The winner arrays alone are window-bounded. For W256 they occupy 3,840 bytes (score plus ordinal arrays); W2048 uses 30,720 bytes; W16384 uses 245,760 bytes. Document stamps are also window-sized. These component figures do not substitute for the total workspace table.

## One-million query latency

Milliseconds; each cell is p50 / p95 / p99. W1-H / IDX-P1 raw exact. The same fixed query schedule was run against dense and each window size; query result digests match.

| Query | Dense | W256 | W2048 | W16384 |
|---|---:|---:|---:|---:|
| Ubiquitous | 55.800 / 67.049 / 78.207 | 22.894 / 30.370 / 32.011 | 24.785 / 32.197 / 33.067 | 23.317 / 32.549 / 33.154 |
| Medium DF | 0.683 / 0.827 / 1.283 | 0.549 / 0.735 / 0.740 | 0.598 / 0.801 / 0.845 | 0.547 / 0.670 / 0.763 |
| Mixed | 62.663 / 75.242 / 81.358 | 24.373 / 26.545 / 26.905 | 25.021 / 30.640 / 36.985 | 24.077 / 24.808 / 25.596 |
| Sparse | 0.062 / 0.093 / 0.093 | 0.100 / 0.213 / 0.331 | 0.072 / 0.117 / 0.128 | 0.060 / 0.094 / 0.097 |
| Valid empty | 0.004 / 0.006 / 0.006 | 0.028 / 0.053 / 0.054 | 0.007 / 0.014 / 0.023 | 0.004 / 0.007 / 0.007 |

Dense is still preferable for very sparse or empty requests at some widths. The windowed profile is not uniformly faster. At 100K the same overall pattern appears: dense is faster for the medium-DF, sparse, and empty cases, while the windowed profile substantially reduces ubiquitous and mixed-query p50 in the measured schedule. See `measurements/slipstream-synthetic-100k-timing-v02.json` for complete percentiles.

## Reader and diagnostic costs

At one million documents, allocator-live deltas for one, two, four, and eight independently allocated W2048 workspaces were 25,062,762; 50,126,375; 100,251,852; and 200,501,313 bytes. The workspaces were allocated together but queries were not executed concurrently. This measures memory multiplication, not concurrent throughput.

Opt-in complete touched-document capture at one million adds approximately 33.6 MB live per windowed capture (about 16.8 MB each for ordering and returned inventory buffers). The ubiquitous capture materialization p50 was about 1.9 ms, and full query-plus-inventory p50 ranged about 40.8–42.2 ms across widths. Ordinary query results do not include this full inventory and report it incomplete.

## Raw records and limits

Primary records: `measurements/slipstream-s01-v01.json`; `slipstream-synthetic-10k-v01.json`; `slipstream-synthetic-100k-v02.json`; `slipstream-synthetic-100k-timing-v02.json`; `slipstream-synthetic-1m-v02.json`; `slipstream-synthetic-1m-timing-v02.json`; and the 1M inventory v02 measurements. The v01 measurements and the failed pre-stamp-fix run remain preserved but are superseded for post-fix results.

The one-million fixture contains 1,000,000 documents and 5,000,063 postings; population identity is `slipstream-synthetic-1000000-v1`, SHA-256 `59ba37e573686b7160bc8f9d17a7788abcef8436eabd31e3ebb505bd00cebe2f`. Its recorded index-build interval is about 6.53 s. It does not include a durable serialization or activation test.

No hardware cache counters, throughput test, simultaneous query execution, cold-storage activation, long-prose population, persistent artifact-size comparison, or generation lifecycle comparison was measured in this flight. No broad performance claim follows from these synthetic populations.
