# PULSE-METRIC-DICTIONARY-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-01 · Date: 2026-12-05

Every field in the harness's JSON records, what it means, where it comes from, and whether it is deterministic. "Deterministic" means identical across reruns of the same cell and identical between the timing and verify passes. Only deterministic fields may be used for policy selection.

## Record header (both passes)

| Field | Meaning | Source | Deterministic |
|---|---|---|---|
| `campaign` | campaign identifier | constant | yes |
| `container` | `set` (the `map` replication is not run in this package) | constant | yes |
| `pass` | `timing` or `verify` | command line | yes |
| `status` | `ok`, `mismatch`, `counter_inconsistent` | verify pass; timing is always `ok` | yes |
| `policy` | `id`, `adds` (fixed count or proportional parameters), `dels_ratio`, `compaction` (`production` or explicit floor and ratio) | command line | yes |
| `workload` | `W0`–`W5` | command line | yes |
| `base` | preloaded base size | command line | yes |
| `seed` | trace and key seed | command line | yes |
| `ops` | number of operations, always `2 × base` | trace | yes |
| `trace_sha256` | fingerprint of the operation sequence | `trace.rs` | yes |
| `final_len` | live keys at the end of the pass | `IncrementalFstSet::len` | yes |

## Timing pass

| Field | Meaning | Deterministic |
|---|---|---|
| `latency_ns.p50`, `p99`, `p999`, `max` | nearest-rank percentiles of per-operation wall time, in nanoseconds, including any rebuild the operation triggered | no |
| `total_ns` | wall time of the whole operation loop | no |

## Verify pass

| Field | Meaning | Deterministic |
|---|---|---|
| `checkpoints` | full-state comparisons run (ten during the trace plus one at the end) | yes |
| `detail` | first mismatch, if any | yes |
| `fault` | `none`, or `oracle_skips_first_insert` in control runs | yes |

### `proxies`

| Field | Meaning | Use |
|---|---|---|
| `span_moves` | sum over applied mutations of the buffer record count immediately before the mutation | primary work proxy for buffer cost |
| `rebuild_keys_merged` | `persisted_keys_at_rebuild_sum + add_buffer_items_at_rebuild_sum + del_buffer_items_at_rebuild_sum` | primary work proxy for rebuild cost |
| `rebuilds` | completed rebuilds (`num_rebuilds`) | count |
| `base_lookups` | base FST probes made while planning mutations and contains checks that miss the buffer | cost proxy |
| `noop_mutations` | mutations that found the logical state already in place | workload character |
| `cancelled_entries` | buffer entries removed because the base again matched the request | consolidation proxy |
| `compactions` | arena compactions that ran | count |
| `max_buffer_raw_hint` | `buffer_raw` at the end of the pass. The name says "max" but the value is the final value, not a maximum. | not used; to be renamed in the next harness version |

## Engine metrics (`metrics` object)

Copied from `FstMetricsSnapshot`.

| Field | Meaning | Deterministic |
|---|---|---|
| `num_rebuilds` | completed rebuilds | yes |
| `persisted_keys_at_rebuild_sum` | sum of base key counts at the start of each completed rebuild | yes |
| `add_buffer_items_at_rebuild_sum` | sum of live buffer entries at each completed rebuild's start | yes |
| `del_buffer_items_at_rebuild_sum` | sum of tombstoned buffer entries at each completed rebuild's start | yes |
| `failed_rebuilds` | failed rebuilds (none in campaign traces) | yes |
| `logical_mutations` | buffer entries written by committed mutations | yes |
| `noop_mutations` | as above | yes |
| `cancelled_entries` | as above | yes |
| `base_lookups` | as above | yes |
| `compactions` | as above | yes |
| `rebuild_duration_micros_sum` | wall time inside completed rebuilds, microseconds | no |

## Instrument counters (`pulse` object)

Copied from `PulseCounters`.

| Field | Meaning | Deterministic |
|---|---|---|
| `rebuild_attempts` | rebuilds that passed the minimum-interval gate (completed or failed) | yes |
| `trigger_forced` | attempts from `force_rebuild` | yes |
| `trigger_adds` | attempts where the adds condition held | yes |
| `trigger_deletes` | attempts where the deletes condition held | yes |
| `trigger_overdue` | attempts where only the overdue flag held | yes |
| `compactions` | compactions that ran (same events as `metrics.compactions`) | yes |
| `compact_bytes_copied` | referenced bytes copied by compaction | yes |
| `compact_bytes_reclaimed` | dead bytes returned by compaction | yes |

A trigger counter may be set together with another (adds and deletes can both hold), so the trigger counts can sum to more than `rebuild_attempts`.

## Container state (`stats` object)

Copied from `PulseStats`, taken at the end of the pass.

| Field | Meaning |
|---|---|
| `persisted_keys`, `persisted_bytes` | base key count and FST byte length |
| `buffer_live`, `buffer_raw` | live buffer entries and total buffer records (live plus tombstones) |
| `arena_len`, `arena_referenced` | arena bytes and bytes named by spans (tombstones included) |
| `arena_data_capacity`, `arena_span_capacity` | allocated capacities, which clear and undo do not release (RL-24) |
| `arena_span_count` | span records |
| `generation`, `revision` | rebuild and mutation counters from the engine |
| `rebuild_overdue`, `buffer_touched` | state flags |

## Process-level (driver sidecar, `*-peak.jsonl`)

| Field | Meaning |
|---|---|
| `exit_code` | harness exit code (2 on an error) |
| `peak_working_set_bytes` | `PeakWorkingSet64` of the cell's process, sampled after exit. Includes the harness's trace and key buffers. |

## Derived quantities used in analysis

- **Rebuild work per op** = `rebuild_keys_merged / ops`.
- **Buffer work per op** = `span_moves / ops`.
- **Regret** (PU-06) = policy work divided by the best work among screened policies for the same workload, base size and seed. Work here means the deterministic proxy named in the execution manifest.
