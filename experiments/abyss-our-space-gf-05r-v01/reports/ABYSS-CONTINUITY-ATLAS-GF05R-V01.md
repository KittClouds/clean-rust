# ABYSS GF-05R · The Continuity Reckoning

**Run:** `gf05r-continuity-reckoning-v01-a002`  
**Engineering result:** `COMPLETE_SYNTHETIC_RECONCILIATION`  
**Scientific qualification:** **HOLD**  
**Terminal boundary:** GF-05R only; no GF-06 execution.

## Scope and provenance

GF-05R closes a narrow set of continuity gaps left by GF-05. It compares the fixed-boundary frontier with capacity-triggered RisingBoundaryFrontier under explicit insertion, update and deletion controls, then tests publication races, interrupted process recovery, reclamation and a synthetic final-disclosure gate. It is a separate run from the retained GF-05 attempt `gf05-native-fresh-v01-a005`.

The corrected V02 population manifest records **62** actions in each fresh main trace. The V01 manifest said 64; the JSON files were byte-identical throughout and contain 62. That metadata-only correction is bound to a distinct run identity and preserved in the attempt log. V03 GF-05 ranking fixtures remain inherited regression inputs, not fresh GF-05R populations.

| Role | Candidate universe | Input bytes | Actions | Policy configurations | Mismatches |
|---|---:|---:|---:|---:|---:|
| DEV | 128 | 40,331 | 62 | 12 | 0 |
| SELECT | 1,024 | 228,995 | 62 | 14 | 0 |
| STRESS | 16,384 | 3,488,649 | 62 | 14 | 0 |
| CONTROL-BURST-DELETE | 6 | 562 | 5 | 8 | 0 |

The capacity sweep is `M=k`, `k+8`, `k+reserve`, and role-clipped 64, 256 and 4,096; duplicate values were removed and `M>=k`. Each configuration ran five warm repetitions. The full scan computed the current exact ranking after each action. Candidate outputs are compared to an independent scalar Rust oracle and then to a separate Python arbitrary-precision oracle by canonical answer digest.

## Exactness and frontier economics

All **48** new candidate configurations had zero exact-output mismatches; all 48 observed ranking digests matched both their Rust scalar oracle and the independent Python oracle. The inherited V03 ranking regression also has zero mismatches across 144 updates, consistent with its previously registered independent parity receipt.

For STRESS (16,384 candidates, dimension 64, 62 actions), the full exact scan took 192.07 ms median (p90 244.01 ms) and 64,938,432 coordinate products. The strongest bounded cell in this frozen schedule, RisingBoundaryFrontier with M=34, took 7.33 ms median (p90 8.01 ms), 1,049,600 coordinate products, and 0 full refills. Those are 26.2x lower median path time and 61.9x fewer products than the full scan on this trace. This is a synthetic workload result, not a general latency claim.

| STRESS policy | Capacity | Median ms | p90 ms | Coordinate products | Full scans | Capacity rebases | Boundary raises | Refills | Peak entries |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `full_scan` | unbounded | 192.07 | 244.01 | 64938432 | 62 | 0 | 0 | 0 | 0 |
| `fixed_unbounded` | unbounded | 9.55 | 10.71 | 1049600 | 1 | 0 | 0 | 0 | 47 |
| `fixed_capacity_rescan` | 10 | 158.84 | 172.60 | 45042112 | 43 | 20 | 0 | 22 | 10 |
| `rising_boundary` | 10 | 83.18 | 83.89 | 24093632 | 23 | 0 | 20 | 22 | 10 |
| `fixed_capacity_rescan` | 18 | 86.92 | 96.28 | 26189440 | 25 | 22 | 0 | 2 | 18 |
| `rising_boundary` | 18 | 13.72 | 15.18 | 3144128 | 3 | 0 | 22 | 2 | 18 |
| `fixed_capacity_rescan` | 34 | 51.65 | 59.55 | 14666944 | 14 | 13 | 0 | 0 | 34 |
| `rising_boundary` | 34 | 7.33 | 8.01 | 1049600 | 1 | 0 | 13 | 0 | 34 |
| `fixed_capacity_rescan` | 64 | 48.81 | 51.11 | 14666944 | 14 | 13 | 0 | 0 | 64 |
| `rising_boundary` | 64 | 6.49 | 7.88 | 1049600 | 1 | 0 | 13 | 0 | 64 |
| `fixed_capacity_rescan` | 256 | 48.50 | 51.67 | 14666944 | 14 | 13 | 0 | 0 | 256 |
| `rising_boundary` | 256 | 7.26 | 7.45 | 1049600 | 1 | 0 | 13 | 0 | 256 |
| `fixed_capacity_rescan` | 4096 | 58.62 | 60.01 | 14666944 | 14 | 13 | 0 | 0 | 4096 |
| `rising_boundary` | 4096 | 15.70 | 16.63 | 1049600 | 1 | 0 | 13 | 0 | 4096 |

The burst/deletion control reproduces the `k=2, M=3` counterexample: after raising over high insertions, deletion leaves one retained key and triggers exact refill; the fixed unbounded boundary still has the older valid baseline keys. This establishes the economic danger of irreversible boundary raising while preserving the present-answer invariant. It does not establish a best policy for an unknown future workload.

At STRESS M=34, RisingBoundaryFrontier's logical peak is exactly 34 entries. The measured hashbrown capacity is 56 entries, with a 2,744-byte index lower bound; M=18 gives 28 allocated slots and 1,372 bytes, while M=4,096 gives 7,168 slots and 351,232 bytes. The complete typed candidate state still includes the 4,194,304-byte vector payload. The modeled overlapping working-set lower bound for the STRESS case is 14,469,984 bytes; the sampled parent-process peak private bytes were 30,490,624. No allocator profiler or full child-process peak was collected.

The fixed unbounded frontier was the fastest unbounded cell on the STRESS trace at 9.55 ms median but peaked at 47 entries. A large M can hurt: the M=4,096 rising policy uses much more frontier storage and spends more time ordering output. Capacity alone does not imply lower total cost.

## Continuation, publication and disclosure

The deletion-only continuation enumeration verified the Agora prefix formula on four cells: `(n,k,h)=(5,2,0):20`, `(6,2,1):120`, `(6,2,2):360`, `(6,2,4):720` observed continuation classes, each equal to `n!/(n-m)!` for `m=min(n,k+h)`. This is finite exhaustive verification of the stated restricted language; it excludes insertions, rescoring, external side information and reacquisition.

Twelve separate-process publisher races each produced exactly one committed child of the expected parent; losers were stale or refused. Six process-exit hooks were exercised from staged payload through commit visibility. Recovery exposed only the prior or fully committed generation and preserved the base pin. Corruption failed closed. Reclamation removed uncommitted payloads but intentionally left orphan manifest/staging files and all committed history. These are process-exit checks, not OS crash or power-loss durability tests.

The synthetic disclosure gate refused delivery after revocation and serialized a revoker behind an in-progress read-locked sink. This establishes only the test gate's lock ordering; it does not establish ORRÆNIX permission linearization or external TOCTOU protection.

## Resource and timing account

The frozen fixture files were opened read-only through `memmap2`, SHA-256 hashed and parsed into typed vectors. Mapped byte access avoided a separate input-byte copy; JSON decoding still allocated candidate vectors. `wide::i32x8` exact scoring was built with `-C target-cpu=native` on an AVX2-capable host; an i128 scalar fallback covers values outside the frozen i8 score domain. Host observation: AMD Ryzen 7 5800X3D 8-Core Processor, 16 logical processors, Microsoft Windows 11 Pro.

The receipt separates parse/acquisition, candidate construction, mutation validation, score/index update, cap/rebase/refill, exact output and independent oracle time. Full scan includes repeated exact score computation and ranking sort. Five warm repetitions report min/median/p90/max. The host runner sampled 25 ms process intervals: wall 6631 ms, CPU 5.25 s, sampled peak working set 29,671,424 bytes and sampled private bytes 30,490,624. Its target directory occupied 530,715,113 bytes on D:. G: remained at 245,760 free bytes; no target files were written there. No hard process cap was applied.

The modeled working-set lower bound includes overlapping parsed inputs, an oracle clone, one policy clone, key buffers and frozen mutation vectors under a 512 MiB admission guard. The OS sample reports only the parent runner.

Resource limitations: no device-level physical I/O, cache-cold measurement, allocation profiler or aggregate child-process memory. State byte figures are modeled lower bounds, not allocator-observed totals. These omissions remain open rather than being inferred as zero cost.

## Scoped disposition

- Preserve full exact scan as the conventional reference and mandatory coverage fallback.
- Retain RisingBoundaryFrontier as a synthetic candidate only when the fixed query/score/identity order and complete mutation contract hold, `M>=k`, and exact refill is available and budgeted.
- Do not admit FixedCapacityRescan as an efficiency default under the tested burst schedule; repeated exact scans dominated its path.
- Keep FixedUnbounded as the fastest unbounded comparator here; its entry count is workload-dependent and not hard-capped.
- No production or archive qualification follows. The real archive census remains unavailable. Qualification stays **HOLD** pending separate scientific review.

## Evidence pointers

- [Corrected source manifest](../SOURCE-MANIFEST-GF05R-V02.json)
- [Corrected population manifest](../data/gf05r-populations/POPULATION-MANIFEST-GF05R-V02.json)
- [Computational receipt](../results/GF05R-COMPUTATIONAL-RECEIPT-V02.json)
- [Independent Python parity receipt](../results/GF05R-INDEPENDENT-PARITY-RECEIPT-V01.json)
- [Runtime resource receipt](../results/GF05R-RUNTIME-RESOURCE-RECEIPT-V01.json)
- [Workspace test log](../results/GF05R-WORKSPACE-TEST-RECEIPT-V02.log)
- [Attempt and correction log](../results/GF05R-ATTEMPT-LOG-V01.md)
- [ORRÆNIX exact Agora revision pins](../sources/orraenix-agora/SOURCE-PINS-V01.json)
