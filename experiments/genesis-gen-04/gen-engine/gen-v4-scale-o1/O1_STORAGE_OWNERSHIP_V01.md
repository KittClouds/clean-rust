# O1 storage ownership (V01)

**Status:** Gate A artifact. Describes who owns each winner-state buffer, when it is allocated and reclaimed, and which accessor may touch it. Source: `experiments/genesis-gen-04/gen-engine-scale-o1/src/direct_runtime.rs`.

## Buffers

| Buffer | Type | Owner | Lifetime | Feature gate |
|---|---|---|---|---|
| `winners_kind` | `Vec<WinnerKind>` (`n_docs * MAX_GROUPS`) | `DenseScratch` | Historical storage. Allocated on first historical query (or fallback), reclaimed by compact queries (`begin_query_o1`). | always in historical build; lazy under `o1_compact` |
| `winners_qual` | `Vec<f32>` (`n_docs * MAX_GROUPS`) | `DenseScratch` | As above | as above |
| `winners_ord` | `Vec<u8>` (`n_docs * MAX_GROUPS`) | `DenseScratch` | Always resident under `o1_compact`; the document's `gc` slots are zeroed by `reset_winners` at first touch in each query (compact mode only) | `o1_compact` |
| `desc_kind` | `[[WinnerKind; MAX_EXPANSIONS]; MAX_GROUPS]` (inline) | `DenseScratch` | Per query, written by `desc_fill` | `o1_compact`, `o1_shadow` |
| `desc_qual` | `[[f32; MAX_EXPANSIONS]; MAX_GROUPS]` (inline) | `DenseScratch` | Per query | `o1_compact`, `o1_shadow` |
| `sh_score`, `sh_ord` | shadow comparison state | `DenseScratch` | Per query | `o1_shadow` |
| `o1s`, `o1c` | shadow statistics, diagnostic counters | `DenseScratch` | Per process run | `o1_shadow`, `o1_counters` |

## Modes

- **Compact (authoritative, `o1_compact`).** `begin_query_o1(items, gc, compact = true)` drops `winners_kind` and `winners_qual` (`reclaim_events` increments when they were resident) and sets `compact = true`. Winners are stored as a one-byte ordinal per slot. Kind and quality are decoded from the per-query descriptors `desc_kind` and `desc_qual`.
- **Fallback (historical, `o1_compact`).** A query with any additive group (`additive_any`) runs with `compact = false`. Historical arrays are allocated when absent (`historical_alloc_events`). The query uses the historical storage end to end, including the additive accumulation path.
- **Shadow (`o1_shadow` without `o1_compact`).** Historical storage stays authoritative. The compact transition is evaluated alongside each visit and compared per group.

## Access rules

1. Readers use `kind_at`, `qual_at` or `kinds_row`. They never index `winners_kind` or `winners_qual` directly, except inside the historical branch of those accessors.
2. Writers use `write_winner` for non-additive winners and `reset_winners` at first touch of a document.
3. The two direct writes (`winners_qual[slot] += q`, `winners_kind[slot] = kinds[k]`) occur only in the additive branch of `v3_*` scoring. That branch asserts `!scratch.compact` under `o1_compact`, so a compact query cannot reach it.
4. `desc_fill` is the only writer of the descriptors, once per query before scanning.

## Byte accounting (layout, per scratch instance)

Per winner slot, historical storage costs 8 bytes (`WinnerKind`) + 4 bytes (`f32`) = 12 bytes. Compact storage costs 1 byte (`u8` ordinal). Descriptors are fixed: `desc_kind` 32 × 10 × 8 = 2,560 bytes and `desc_qual` 32 × 10 × 4 = 1,280 bytes.

| Population | Documents | Slots (`docs × 32`) | Historical (12 B/slot) | Compact ordinal (1 B/slot) | Descriptors (fixed) |
|---|---:|---:|---:|---:|---:|
| 10K regimes | 10,000 | 320,000 | 3,840,000 B | 320,000 B | 3,840 B |
| 100K mixed | 100,000 | 3,200,000 | 38,400,000 B | 3,200,000 B | 3,840 B |

These are layout figures, not measurements. The measured live bytes are in `O1_ALLOCATION_RESULTS_V01.json` (exact bytes; MB and MiB reported).

## Caveat

The winner-state structs are allocated per `DenseScratch`. A reused workspace keeps capacity after a fallback reclaim (the `Vec` is replaced with `Vec::new()`, so capacity is released; the per-query inline descriptors persist).
