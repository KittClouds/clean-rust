# MNEMOSYNE BC01 a002 Results — Revision 02

Disposition: completed engineering verification; scientific qualification remains HOLD.

This corrected presentation supersedes `RESULTS.md` for interpretation. The original file is preserved. The executable, receipt, query schedule, and recorded measurements were not changed or rerun.

## Frozen a009 parity

All four checked-in a009 Cold-H files replayed with 1,000/1,000 exact decision-trace parity, 50 append-only retractions, 423 selective reconstitutions, 317 fast-safe decisions, and 260 fast-unsafe decisions. Decision-trace SHA-256: `37d2c3b6312eaf4d5fd3e0b2c1569a874eff7081cafb7a0777dd254a5cca4fc2`.

| Payload cap | Queries | Retractions | Reconstitutions | Router bytes | Router SHA checks | Oracle bytes | Oracle SHA checks |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 64 | 1000 | 50 | 423 | 8525360 | 75969 | 29361168 | 262003 |
| 256 | 1000 | 50 | 423 | 4687152 | 15409 | 16054928 | 52803 |
| 1024 | 1000 | 50 | 423 | 4151952 | 3875 | 13885712 | 12955 |
| 4096 | 1000 | 50 | 423 | 4852208 | 1177 | 14775968 | 3592 |

## Cache sweeps

| Payload cap | Cache slots | Router bytes | Router SHA checks | Cache hits | Cache misses | Warm allocations |
|---:|---:|---:|---:|---:|---:|---:|
| 1024 | 0 | 4151952 | 3875 | 0 | 3872 | 0 |
| 1024 | 4 | 3822848 | 3568 | 307 | 3565 | 0 |
| 1024 | 16 | 1391552 | 1300 | 2575 | 1297 | 0 |
| 1024 | 32 | 27968 | 28 | 3847 | 25 | 0 |
| 4096 | 0 | 4852208 | 1177 | 0 | 1174 | 0 |
| 4096 | 4 | 1371248 | 337 | 840 | 334 | 0 |
| 4096 | 16 | 26240 | 10 | 1167 | 7 | 0 |
| 4096 | 32 | 26240 | 10 | 1167 | 7 | 0 |

Every cache size preserved the same decision trace. Increasing LRU capacity produced non-increasing router bytes and SHA checks. All modes reported zero warm query allocations. Timings are in the separate sidecar and represent OS-cache-eligible file API work, not physical-device throughput.

## Wire and custody notes

The frozen a009 chunk digest is SHA-256 over `chunk_header[0:24] || payload`; the proposed `[0:32]` range would include the stored digest itself. The implementation follows the frozen writer and a001 wire validator. `cbwa-v2` remains a direct read-only import. The build log records successful preflight and postflight hash checks for all 28 a007 sources, a001 manifest artifacts, and a009 inputs.

The fixture scan used to reconstruct the online observation schedule is setup-only and separately counted; it is excluded from router/oracle query totals. Windows file API byte counts may be satisfied by the OS cache.

No model contact, network/GPU calls, commits, pushes, or qualification promotion occurred.
