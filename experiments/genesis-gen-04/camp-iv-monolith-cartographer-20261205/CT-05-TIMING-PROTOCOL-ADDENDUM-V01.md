# MONOLITH IV-G3B Cartographer — Timing Protocol Addendum V01

Status: frozen before clean candidate timing. Append-only clarification to `CT-05-TIMING-PROTOCOL-V01.md`.
Classification: developmental; descriptive comparisons only.

## Purpose and inherited contract

This addendum records the exact executable lineages, verification already completed, reserved clean-output names, and invocation details. It does not change the V01 workloads, six-pair schedule, latency margins, acceptance criteria, or scientific scope. No clean CT0-versus-CT1 timing result was inspected when this addendum was written.

CT0 is the inherited Quicksilver Q0 compacted-P2 incumbent. Its timing binaries are the sealed Q0 executables in `QS-EXECUTABLE-MANIFEST-V01.json`, built with `idx_p2`. CT1 is the independently versioned candidate from the Cartographer `source-ct1-candidate` tree, built with `idx_p2,ct1_ef`; only lexical and stem internal document ordinals use exact Elias–Fano storage. Impacts, positions, query plan, scoring, source mapping, output budget, and all other mechanisms are unchanged. CT1 uses the sequential EF cursor aligned with canonical posting traversal. The candidate does not add a restart directory or random-access navigation treatment.

The CT0 and CT1 clean timing executables, both golden-verification executables, both allocation/census executables, source manifests, compiler identity, workload bindings, and reserved output paths are recorded in `CT-05-TIMING-LOCK-V01.json`. Its SHA-256 is recorded in the run receipt after creation. That lock must exist before the first clean timing invocation.

## Pre-timing correctness and economic evidence

Before clean timing:

- CT0 and CT1 each pass the inherited verify-only golden contract: 7,120 checks, zero mismatches. CT0's retained output binary was rerun and the exact copied executable is identified in the lock.
- CT1 unit tests pass in both ordinary and `ig01m_instrument` configurations (51 and 63 library tests respectively).
- On the identical SCALE100K mixed seed-102, 100,000-document corpus (source SHA-256 `76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef`), independently read reference streams show exact equality for CT0 and CT1: 5,978,134 serialized posting records and 5,894,854 occurrence records, with zero mismatches and the inherited record digests unchanged.
- Counting-allocator measurements on the same generated corpus report CT0 retained engine allocation 124,934,874 B and CT1 101,828,778 B (23,106,096 B / 18.49% lower). Construction peak extra allocation is 445,480,940 B versus 422,374,844 B. These are allocation diagnostics, not clean timing results; the CT1 result includes all EF descriptors, packed words, and raw fallback lists.
- CT-01 instrumentation found 838 selected posting-list openings over 160 measured diagnostic queries and 17,032,780 identifier visits, all as full canonical ordered scans; native select, seek, and membership accesses were zero. Forty-one query-local repeated same-term accesses were observed. This evidence supports evaluating sequential EF storage and does not establish a need for CT2 restart directories.

The full reports, raw diagnostic, test logs, resource receipts, and binary hashes remain in the campaign output and are bound by the timing lock. No predecessor artifact was changed.

## Clean-output and run schedule

The following exact paths must all be absent when the timing lock is made. The timing runner refuses to treat any existing path as a valid clean output. All outputs are new, append-only campaign files under `D:\genesis-monolith-cartographer-20261205\output\timing\`.

SCALE100K outputs, six paired blocks, each using seed 102, 100,000 documents, 160 measured queries, and 32 warm-up queries:

| Block | First | Second |
|---|---|---|
| 01 | `scale100k\b01-ct0.json` | `scale100k\b01-ct1.json` |
| 02 | `scale100k\b02-ct1.json` | `scale100k\b02-ct0.json` |
| 03 | `scale100k\b03-ct0.json` | `scale100k\b03-ct1.json` |
| 04 | `scale100k\b04-ct1.json` | `scale100k\b04-ct0.json` |
| 05 | `scale100k\b05-ct0.json` | `scale100k\b05-ct1.json` |
| 06 | `scale100k\b06-ct1.json` | `scale100k\b06-ct0.json` |

Each call uses `scale100k_mixed 102 100000 160 32 <arm> <block> <output>` and the exact corresponding CT0 or CT1 binary. This binds generator and query construction to the verified benchmark source; it does not read a protected corpus.

LONGPROSE outputs use the frozen 101-section and 36-query V01 input files and their hashes recorded in the foundation preflight and lock. Six paired blocks use the same alternating order. Each invocation runs one warm-up pass and five measured passes of the fixed 36 queries (180 query executions). Output names are `longprose\bNN-ct0.json` and `longprose\bNN-ct1.json` for blocks `01` through `06`.

For every pair, the declared result and ranking fingerprints must match exactly before timing summaries are accepted. A mismatch, nonzero exit, or missing output is retained as a failed attempt; no replacement run or post-outcome repetition is authorized by this protocol.

## Instrument and resource controls

Clean timing executables contain no access counters, census, or detailed tracing. Every compile, test, diagnostic, and workload process is run under the campaign supervisor. The Windows Job Object hard limit is 4 GiB and must be read back on every run. Aggregate disk and output sampling remain early-stop safeguards at 8 GiB and 1 GiB respectively; cumulative supervised execution remains bounded by 5,400 seconds. Storage stays on the previously admitted D: campaign root, with source and evidence preserved in the C: experiment tree. Relocation does not reset cumulative accounting.

Report all six paired block ratios, median and range, p50/p95/p99, fingerprints, build-and-compaction times, errors, and resource receipts. Apply only the V01 descriptive latency margins (p50 and p95 no worse than 1.10x; p99 no worse than 1.20x). If environmental spread prevents a stable interpretation, latency remains unresolved. Memory and timing remain separate dispositions.

