# CASTING-ACTIVATION-ANATOMY-V01

Stage C-06 (The Furnace) · Attempt `genesis-foundry-i-casting-20261205-v01`

Directive §13.5 asks for activation to be separated into ten stages and for total admitted activation cost to be reported. This document states which stages were measured and which were not. Source: `receipts/CASTING-ECONOMICS-EXTRACT-V01.json` (12 fresh-process records).

## 1. Stage status

| # | Stage | Status | Where it sits |
|---:|---|---|---|
| 1 | Process startup | Not measured separately | Outside the timed interval |
| 2 | Artifact read | **Measured** (`read_ns`) | Read into owned memory before open |
| 3 | Whole-artifact verification (digest) | Inside `open_ns`; not timed separately | Digest of the complete supplied bytes, before parsing |
| 4 | Section verification | Inside `open_ns`; not separated | Section digests and framing |
| 5 | Structural validation | Inside `open_ns`; not separated | Offsets, alignment, counts, padding |
| 6 | Binary decode (v2) or JSON decode (v1) | Inside `open_ns`; not separated | Budgeted decode |
| 7 | Runtime materialization | Inside `open_ns`; not separated | Vectors and index construction |
| 8 | Workspace creation | Not measured | — |
| 9 | First query | **Measured** (first scheduled query) | `query_elapsed_ns[0]` |
| 10 | Warm query | **Measured** (p50, p95, p99 over 32–40 samples) | Atlas §5 |

The directive's requirement for separate stage timings is therefore only partly met. Stages 3 to 7 are one interval (`open_ns`) in the record. Splitting it would need instrumentation that this attempt did not add.

## 2. Total admitted activation (read plus open)

| Population | Run | v1 read + open | v2 read + open | Reduction |
|---|---|---:|---:|---:|
| S01 | earlier | 4.48 ms | 2.88 ms | 36% |
| S01 | staging | 4.95 ms | 2.43 ms | 51% |
| LONGPROSE | earlier | 19.86 ms | 8.92 ms | 55% |
| LONGPROSE | staging | 15.55 ms | 10.44 ms | 33% |
| SCALE100K | earlier | 2,681 ms | 914 ms | 66% |
| SCALE100K | staging | 2,045 ms | 1,043 ms | 49% |

The atlas (§3) reports open-only reductions of 34% to 66%. The read-inclusive figures above are the admitted cost. The read time in the v1 SCALE100K runs (148.3 ms and 116.4 ms) and in the v2 runs (62.7 ms and 98.5 ms) varies with the operating-system cache and is not read as a format effect.

A reduction in decode time alone is not the same as a reduction in complete activation time (directive §13.5). Here the measured complete interval, read plus verified open, is lower in v2 in all six rows.

## 3. First scheduled query

Single samples, one per run. Not a stable latency estimate.

| Population | Run | v1 first query | v2 first query |
|---|---|---:|---:|
| S01 | earlier | 45.8 µs | 65.1 µs |
| S01 | staging | 40.7 µs | 41.0 µs |
| LONGPROSE | earlier | 312.2 µs | 233.0 µs |
| LONGPROSE | staging | 260.4 µs | 182.2 µs |
| SCALE100K | earlier | 10.39 ms | 7.73 ms |
| SCALE100K | staging | 8.81 ms | 17.60 ms |

Earlier working notes quoted first-query values (5.37 ms for v1 and 6.32 ms for v2, earlier run, and 8.44 ms and 6.67 ms in the staging run). They cannot be matched to a raw record and are withdrawn. The table above is taken from the raw records.

## 4. Warm query distribution

Carried from `CASTING-PERSISTENCE-ECONOMICS-ATLAS-V01.md` §5 without change. No query-latency direction is established. The SCALE100K tail differs between runs (v2 p95 7.50 ms earlier, 21.56 ms staging).

## 5. Memory at activation

- The artifact input buffer, read before open: SCALE100K v1 283.4 MB, v2 149.1 MB.
- Retained private memory after queries (input buffer released): SCALE100K v1 262.3 MB, v2 186.6 MB (−29%, both runs). Atlas erratum E-1 gives the full table and withdraws the earlier 39% after-open reading.
- The runtime structures after open have the same logical and capacity sizes in both formats: 145.1 MB logical, 165.4 MB capacity, 20.3 MB slack.

## 6. Not established

- Per-stage activation split (stages 3 to 7).
- Workspace creation cost.
- Activation-side allocator measurements. Only writer-side gross allocations were measured (`CASTING-STAGING-ANATOMY-V01.md`). The decode path's transient allocations are therefore not measured.
- Cold-storage activation. The atlas records warm-cache measurements only.
- Reuse break-even. The atlas gives the descriptive lifecycle (write saving 0.54–0.87 s, activation saving 0.99–1.68 s per reopen at SCALE100K) and does not generalise a break-even ratio.
