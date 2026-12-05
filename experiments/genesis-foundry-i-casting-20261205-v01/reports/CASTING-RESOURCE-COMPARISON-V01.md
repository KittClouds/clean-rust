# CASTING-RESOURCE-COMPARISON-V01

Stage C-06 · Attempt `genesis-foundry-i-casting-20261205-v01`

Resource accounting for the Casting campaign and for the matched v1 and v2 measurements. Sources: `receipts/resource/execution-ledger.jsonl` (39 records), `receipts/RESOURCE-PASSPORT-V01.json`, and the measurement records.

## 1. Envelope and enforcement

| Resource | Authorized ceiling | Enforcement | Observed peak |
|---|---|---|---|
| Process-group commit | 16 GiB | Windows Job Object hard limit; readback matched on runs that report it | 6,227 MiB (6.08 GiB), `byte-anatomy-scale100k-v1` |
| Additional sampled C: growth | 32 GiB | Sampled threshold, not a hard limit | 3.25 GiB (passport) |
| Diagnostic output | 2 GiB | Sampled threshold, not a hard limit | 853.1 MiB (passport) |
| Supervised active execution | 5,400 s | Ledger cumulative counter | 2,445.9 s at the final ledger record |

No run exceeded a ceiling, and no resource-refusal event is recorded. Failed and timed-out runs are retained in the ledger. Initial conditions: C: had 180.37 GB free and the host had 6.84 GB free RAM at preflight (`CASTING-PREFLIGHT-V01.json`).

Process memory sampling was not available in the inherited supervisor (`process_memory_sampling_status: unavailable_in_inherited_WinJobRunner`). Memory figures in the economics records come from the measurement harness's own readings, not from the supervisor.

## 2. Ledger status

The ledger holds 39 records: 33 passed, 5 failed and 1 timed out. The failed records are the initial v2 compile check, the r2 and r3 SCALE100K comparisons, the parallel Slipstream native run and reproduction attempt 1. The timed-out record is the SCALE100K full-validation decoder. None is removed. The passport was regenerated from the full ledger at closeout; the earlier 36-record passport is kept as `receipts/RESOURCE-PASSPORT-V01-superseded-36-records.json`.

## 3. Matched SCALE100K measurement runs

Process-group peaks from the ledger. These are the whole supervised process group for each run.

| Run | Treatment | Ledger label | Process-group commit | Elapsed | Command form |
|---|---|---|---:|---:|---|
| Earlier | v1 | `economics-scale100k-v1` | 772 MiB | 16.3 s | `cargo run` |
| Earlier | v2 | `economics-scale100k-v2` | 735 MiB | 9.3 s | `cargo run` |
| Staging | v1 | `staging-scale100k-v1` | 765 MiB | 14.2 s | built executable |
| Staging | v2 | `staging-scale100k-v2` | 727 MiB | 10.5 s | built executable |

The staging rows run the built executable directly and are the cleaner comparison. The earlier rows went through `cargo run`, which can include compilation. The v2 commit is 5% lower in the staging pair (727 against 765 MiB) and 5% lower in the earlier pair (735 against 772 MiB). These are supervisor readings of one process group per run. They are not allocator measurements, and they are not the same quantity as the retained memory in the atlas.

## 4. Small-population runs carry a build confound

Ledger rows for S01 and LONGPROSE measurements include compilation when they ran through `cargo run`. For example `economics-s01-v1` shows 343 MiB and 49.5 s, while `economics-s01-v2` shows 16 MiB and 0.8 s, because the second run reused the compiled binary. Their process-group peaks are therefore not a format comparison and are not reported as one.

## 5. Disk

| Artifact | v1 | v2 | Change |
|---|---:|---:|---:|
| SCALE100K persisted artifact | 282,103,911 bytes | 148,063,221 bytes | −47.5% |
| S01 | 374,057 bytes | 263,996 bytes | −29.4% |
| LONGPROSE | 1,726,229 bytes | 967,744 bytes | −43.9% |

The campaign's C: growth (3.25 GiB peak, sampled) was dominated by build outputs and the measurement harness, not by the persisted artifacts.

## 6. Write-side allocation

From `CASTING-STAGING-ANATOMY-V01.md`: SCALE100K v2 writes with 7.8% fewer gross requested bytes and 8.0% lower peak transient bytes than v1, and 64% fewer allocation calls. The writer still holds a complete second state copy (`DenseState`), so the saving is small.

## 7. Not measured

- Supervisor-sampled private memory and working-set peaks (sampling unavailable).
- Physical disk I/O counters.
- Cold-storage behaviour.
- Resource use of the 1M population, which was not run (`CASTING-SCALE-HORIZON-RECEIPT-V01.md`).
