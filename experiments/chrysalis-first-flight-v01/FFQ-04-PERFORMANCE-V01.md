# FFQ-04 · Absolute performance results

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-04 · Date: 2026-12-06
Status: measurement record for every pre-registered target and both residuals assigned to FFQ-04. Not a release decision. One target (T-BULK) failed as pre-registered and is an owner decision (§7).
Targets: `FFQ-04-TARGETS-V01.md`, committed `df607d9d` before any measurement.
Harnesses: `rust/incremental-fst/examples/ff04_qualification.rs` (pauses, bulk, workloads, sustained) and `rust/incremental-fst/examples/ff04_search_stream.rs` (R-SEARCH and R-STREAM). Release profile only.
Receipt: `receipts/ff04-performance-v01.json`. Full logs stay in the session scratchpad and are not committed. The receipt records their SHA-256.

## 1. Environment and method

- Windows 11 Pro 10.0.26300. rustc and cargo 1.96.0 (ac68faa20, 2026-05-25). Release profile, default features (`serde`). Each mode runs in its own process. The `workloads` mode runs W0 to W5 in one process, each on a freshly built base.
- Base: 200,000 distinct lowercase keys of 8 to 32 bytes, from a fixed-seed SplitMix64 generator, inserted and then consolidated with `force_rebuild`. Policy is the retained P0 policy: additions 10,000, deletions ratio 0.3, no minimum interval, production compaction.
- Heap: a counting global allocator. Its peak is reset at the start of each measured workload. The figure includes the harness's own key lists, so it is an upper bound on the container's heap.
- Rebuild-triggering calls are classified from `FstChangeType::FstRebuilt`, not from timing.
- The measurements ran one after another. No cargo build was active during the sustained run. One read-only `cargo fmt --check` ran during its first few minutes. Other load on the machine was not measured.

## 2. Results against the pre-registered targets

| ID | Quantity | Threshold | Observed | Verdict |
|---|---|---|---|---|
| T-MEM | Peak live heap, base 200,000 | ≤ 2 GiB | Largest peak 55.7 MiB (W0). Pauses run 45.9 MiB, bulk run 32.9 MiB, W1–W5 12.9–39.3 MiB. Sustained run 27.9 MiB | **Pass** |
| T-LAT | p99 non-rebuild mutation, base 200,000 | ≤ 1 ms | 27.1 µs (n = 319,983; p50 2.2 µs; max 451.7 µs) | **Pass** |
| T-PAUSE | Max rebuild-triggering mutation, base 200,000 | ≤ 2.0 s | 1,272.6 ms (n = 17; min 799.5 ms; p50 991.2 ms) | **Pass** |
| T-BULK | `bulk_insert` of 4,096 keys, pre-registered arm (no `finish` call), base 200,000 | median ≤ 50 ms and max ≤ 100 ms | median 66.01 ms; max 122.50 ms; no rebuild reported | **Fail** (both halves) |
| T-WL | Throughput, W0–W5 | reported, no threshold | §4 | reported |
| T-SUST | 30-minute mixed run, base 200,000 | zero errors; end live heap ≤ 1.10 × minute 5; end-minute throughput ≥ 0.80 × minute 5 | zero errors in 29 printed minutes; end live 17.86 MiB against 17.87 at minute 5 (ratio 0.999); end-minute throughput 23,409 ops/s against 28,941 at minute 5 (ratio 0.809) | **Pass**, narrowly on throughput (§9) |
| T-REG | Future regression | ±20% against this run | this run is the baseline | not applicable |

T-PAUSE scores single mutations. The finish-triggered rebuild in the supplementary bulk arm (§3) is reported there and is not scored against T-PAUSE.

T-BULK is recorded as failed. The target has not been changed. Any change needs a dated amendment (§7, decision 1).

## 3. Bulk ingestion

**Pre-registered arm.** 40 calls of `bulk_insert`, each with 4,096 keys, and no `finish` call. Median 66.01 ms; maximum 122.50 ms; no rebuild reported. The final live count is 363,840, so 163,840 additions remain in the mutation buffer. Both halves of T-BULK fail.

An earlier run of the same arm gave a median of 56.3 ms and a maximum of 119.1 ms, and it also fails. Its log file was overwritten by the re-run and is not kept, so those two figures come from the session record and are not backed by the receipt.

Likely cause, not isolated: `bulk_insert` does not rebuild, so the buffer grows across calls and each key costs more as the buffer grows. The timings fit this. I did not take a per-call trace to confirm it.

**Supplementary arm, reported separately.** Each bulk call is followed by `finish_bulk_operations_and_rebuild_if_needed`. Median 7.40 ms; maximum 1,328.11 ms; 13 of 40 finish calls rebuilt. The maximum is a rebuild. It is a different cost class from the single-mutation pauses in §6.

**Envelope consequence.** After `bulk_insert`, the buffer is not consolidated. It stays unconsolidated until `finish` is called or a single mutation runs the rebuild check. Owner decision in §7.

## 4. Workloads W0 to W5 (T-WL, reported)

Each workload runs once on a fresh base at 200,000, using the seed-3 generator. These workloads follow the Pulse definitions in shape. The generator is not the Pulse trace generator, so the numbers are not comparable with Pulse traces.

| Workload | Ops | Seconds | Ops/s | Rebuilds | Errors | Final live | Peak MiB | Pending tombstones at end | Buffer arena bytes |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| W0 growth | 400,000 | 58.89 | 6,792 | 40 | 0 | 600,000 | 55.7 | 0 | 0 |
| W1 redundancy | 400,000 | 0.85 | 472,394 | 0 | 0 | 180,094 | 14.9 | 19,906 | 867,767 |
| W2 transience | 799,161 | 0.51 | 1,579,462 | 0 | 0 | 200,839 | 12.9 | 0 | 28,021 |
| W3 revision | 400,000 | 13.95 | 28,677 | 20 | 0 | 200,000 | 23.5 | 0 | 0 |
| W4 retrieval | 400,000 | 3.24 | 123,401 | 4 | 0 | 240,201 | 33.9 | 0 | 6,329 |
| W5 phase shift | 400,000 | 22.12 | 18,087 | 21 | 0 | 200,000 | 39.3 | 80,000 | 2,557,790 |

- Each row is one sample. The sub-second runs (W1, W2) carry little weight as throughput figures.
- W0 spent most of its 58.9 s in 40 rebuilds. The rebuild sizes are consistent with that, but I did not profile it.
- Ops/s for W2 counts both inserts and removes. W4 counts reads as ops.
- "Pending tombstones at end" and "buffer arena bytes" come from `buffers_snapshot`. The W5 residue is analysed in §5.

## 5. W5 residue and the bound that limits it

W5 ends with 80,000 pending tombstones and a buffer arena of 2,557,790 bytes, about 32 bytes per tombstone for these keys.

Under P0, a deletion rebuild fires when tombstones / (live + tombstones) ≥ 0.3. With no additions pending, the residue therefore stays below T < (0.3 / 0.7) · L = (3/7) · L, where L is the live count. At L = 200,000 the bound is 85,714 tombstones. W5 reached 80,000, which is 93% of the bound. The rebuild runs on the mutation that crosses it. Pending additions have their own trigger at 10,000 live entries.

This corrects the Pulse handoff, which said no rule bounds the residue. Under P0 it is bounded, in proportion to the live set. The bound is not a constant. It grows with L.

## 6. Pause composition

Counter reconciliation. The `num_rebuilds` metric counts every rebuild, including the rebuilds made while the base was built. After phase A it reads 37. The harness measured 16 rebuild-triggering calls in phase A. That implies 21 rebuilds during construction. This 21 is inferred by subtraction and was not counted separately. Phase B added one rebuild, which was measured. The total of measured rebuild-triggering calls is 17.

Phase A is 200,000 mixed operations: four fresh inserts for each removal. Phase B removes 120,000 base keys, which is enough to reach the deletion trigger.

| Class | Count | Min | p50 | p99 | Max |
|---|---:|---:|---:|---:|---:|
| Non-rebuild mutation | 319,983 | — | 2.2 µs | 27.1 µs | 451.7 µs |
| Rebuild-triggering mutation | 17 | 799.5 ms | 991.2 ms | — | 1,272.6 ms |

Pulse observed rebuild pauses of 0.3 to 1.1 s at this base. This run's upper end is 1.27 s, which is higher. It is still within T-PAUSE. I did not investigate the difference.

## 7. Owner decisions

1. **T-BULK failed as pre-registered.** Options: (a) require callers to call `finish` after `bulk_insert`, which is an envelope rule. Under that rule the supplementary arm's median meets the target, but its maximum is a finish-triggered rebuild of 1.33 s. (b) Amend the target by a dated amendment, with its reason. (c) Accept the failure as recorded. This document does not change the target.
2. **Rebuild pause acceptance.** Maximum 1.27 s against a 2.0 s target, at base 200,000.
3. **W5 residue bound.** Accept T < (3/7) · L as the qualified residue limit, or require a different bound?
4. **Bulk-without-finish rule.** Accept the current behaviour, in which the buffer stays unconsolidated until `finish` or a single mutation?
5. **Full-range search blocks writers for about 250 ms** at 200,000 keys (§10). Accept it as documented, or require callers to avoid full-range searches while writers are active?
6. **Sustained throughput.** T-SUST passes, but end-minute throughput is 0.809 of minute 5, close to the 0.80 limit. Mean throughput in minutes 12–29 is about 11% below minutes 1–11. Live and peak heap are flat, so this is not a heap leak. The cause is not established. Accept the pass, or require a repeat run with host-load capture before release?

## 8. Not measured, and what remains open

- **R-SEARCH and R-STREAM** were assigned to FFQ-04 by FFQ-03. Both are now measured (§10).
- **Minute 30 of the sustained run** was not printed (§9).
- Writer overlap with a selective search. The prefix search in §10 finished before the writer started, so its contention was not measured. Its lock hold is bounded by its duration, which was under 0.5 ms here.
- Process working set and page-file use. The targets document excludes these (§4 there).
- Cold start and first build from scratch.
- Reader contention beyond FFQ-03.

## 9. Sustained run

Configuration: base 200,000. Each iteration inserts one fresh key and removes the oldest key from a ring, so each iteration is two operations and the base size stays at 200,000. Background task `b7izyh4xb`. The reference for T-SUST is minute 5.

**Printed minutes: 29.** Minute 30 was not printed. The harness loop exits at 30:00, before its per-minute check fires, so the statistics for that last window were not recorded. The end-of-run values for T-SUST therefore come from minute 29. This is a reporting gap in the harness. I did not rerun the test.

| Minute | Ops/s | Rebuilds | Errors | Live MiB | Peak MiB |
|---|---:|---:|---:|---:|---:|
| 1 | 27,693 | 84 | 0 | 17.85 | 27.85 |
| 5 (reference) | 28,941 | 87 | 0 | 17.87 | 27.86 |
| 11 | 26,137 | 79 | 0 | 17.86 | 27.86 |
| 12 | 23,618 | 71 | 0 | 17.87 | 27.85 |
| 20 | 28,199 | 85 | 0 | 17.86 | 27.86 |
| 29 (end) | 23,409 | 71 | 0 | 17.86 | 27.85 |

Summary across 29 printed minutes:

- **Errors:** 0 in every minute.
- **Live heap:** 17.85–17.87 MiB throughout. **Peak heap:** 27.85–27.86 MiB throughout. Neither drifts.
- **Throughput:** minutes 1–11 average 27,528 ops/s (range 25,330–30,328). Minutes 12–29 average 24,571 ops/s (range 23,241–28,199). Minutes 17 and 20 went back up to 27,809 and 28,199. The second half is about 11% lower on average (ratio 0.893). The drop is not a single step.
- **Rebuild cadence:** one rebuild for every 20,000 operations, to within one rebuild per minute (minutes 27 and 28 fall on either side of a boundary). The change in throughput is therefore not a change in rebuild frequency.

**Verdict against T-SUST:**
- Zero errors: **pass**.
- End live heap 17.86 MiB ≤ 1.10 × 17.87 MiB: **pass** (ratio 0.999).
- End-minute throughput 23,409 ≥ 0.80 × 28,941 = 23,153: **pass**, with a margin of about 1%.

The rule uses one minute at each end. Single minutes in this run vary by about ±10%, so a single bad minute could fail it. The later drop in throughput has no cause identified here. Host load was not recorded during the run.

## 10. Residual measurements (R-SEARCH and R-STREAM)

Added after the targets commit. These are reported, with no threshold. They come from `examples/ff04_search_stream.rs`, run once, release profile.

**R-SEARCH.** A search holds the read lock for its whole run. A writer that arrives during it waits.

| Search | Hits | Search duration | Writer started during search | Writer wait |
|---|---:|---:|---|---:|
| Full range (matches every key), 5 repetitions | 200,200–200,204 | 245.3–286.0 ms | yes, in all 5 | 232.4–262.7 ms |
| Prefix "ab", 5 repetitions | 302 | 0.30–0.42 ms | no, the search finished first | 0.002–0.003 ms |

An uncontended insert on the same base took p50 0.4 µs and max 3.4 µs (n = 200).

Finding: at 200,000 keys, a full-range search blocks writers for about 250 ms. A selective search held the lock for under 0.5 ms. Owner decision in §7, decision 5.

**R-STREAM.** A retained stream copies the mutation buffer. It does not copy the base.

| Pending buffer at stream creation | Entries | Rebuilds during setup | Heap held by one stream | Per entry |
|---|---:|---:|---:|---:|
| Empty | 0 | 0 | 0 bytes | — |
| 9,999 additions | 9,999 | 0 | 319,092 bytes (0.304 MiB) | 31.9 bytes |
| 9,999 tombstones | 9,999 | 0 | 320,648 bytes (0.306 MiB) | 32.1 bytes |

Finding: the held heap is about 32 bytes per buffered entry. The empty-buffer delta is zero, so the persisted base is shared, not copied, at 200,000 keys.

Extrapolated, not measured: under the P0 bounds, the buffer can reach about 10,000 additions plus about 85,714 tombstones (§5). That is roughly 3 MB per stream, and roughly 6 MB for the two retained streams the contract allows.

## 11. Superseded attempts

- **Pauses run 1 (superseded).** Its 80,000 removals did not reach the deletion trigger, which sits near 96,000 at that size. Replaced by the revised run in §6.
- **Workloads run 1 (superseded).** It did not print the residue fields. Replaced by the revised run in §4.
- **Bulk run 1.** Figures in §3 come from the session record only. Its log was overwritten.

## 12. Logs and hashes

Logs are in the session scratchpad and are not committed. Hashes are of the files as they were measured.

| File | SHA-256 | Note |
|---|---|---|
| ff04-pauses.log | 45668CE4D4824D56F55FB4A960112A2165EB15E50D8CF1C9BDBB89A0D0DFBD14 | revised run, §6 |
| ff04-bulk.log | AF312AE2738C1EF6201A0DA39A00AC063E584A441C0354D5F82DB562841E45C2 | §3, pre-registered and supplementary arms |
| ff04-workloads.log | D35CA27AD805546DBF491BF5203256414C89ED2897185F18F6C8BC8CE3DBE7B5 | revised run, §4 |
| ff04-sustained.log | 09A8A0750CE83F3F4B39099C4F9A254116909D051519393540532A1F3D215AF6 | §9, 31 lines |
| ff04-search.log | 2BDED261DB571E7B1C8A5134F536BDEED8B93C05B5DC7B84CF3DBFDDDF378770 | §10, R-SEARCH |
| ff04-stream.log | 07B31AFAE966B137B7736A0C1E5470AC24BD7D076543C68BAF1238CED6F885A0 | §10, R-STREAM |
| ff04-pauses-run1-superseded.log | EFF8290B21E4274B4DC99785410421A8D94F24D378F3AAC310B5F5D7C3D36430 | superseded, §11 |
| ff04-workloads-run1-superseded.log | 99E3609C593DC63BD2F11DF564B89DB0FBDE37C040F02CDF80659298B62CAF40 | superseded, §11 |
| examples/ff04_qualification.rs (as measured) | A27F015D51DFE864F51883503B89AD76DDD3C320A9E71B16467AA19DDC688597 | 438 lines, unchanged since measurement |
| examples/ff04_search_stream.rs (as measured) | F79A318E4C3CC2287AA0A2A61D6121A8BE317EF661629BBA7C88C6F1B298EED0 | 275 lines |
