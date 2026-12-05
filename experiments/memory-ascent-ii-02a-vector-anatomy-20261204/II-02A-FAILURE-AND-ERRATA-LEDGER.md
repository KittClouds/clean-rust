# Memory Ascent II-02A · Failure and Errata Ledger

All attempts are retained under `runs/`; no prior receipt or measured executable was overwritten.

| Attempt | Classification | Finding / correction |
|---|---|---|
| Source initially placed outside dated workspace | Instrumentation/procedural correction | Moved into the authorized isolated experiment directory before build or measurement; no parent source was changed. |
| Initial local dependency resolution | Environmental interruption | The offline cache lacked declared `blake3 v1.8.6`; dependency resolution was completed from the declared package source. Subsequent build/test commands ran offline. |
| Initial harness lint | Instrumentation defect | Three straightforward Clippy findings were fixed before measurement; the preflight executable and receipt were retained and not used for reported results. |
| `II-02A-DEV-V01` | Superseded measurement | Fresh-replay source-open fields were labeled milliseconds but recorded microseconds (e.g. 6,769.75 was approximately 6.77 ms). The f64 ranking also lacked a declared near-tie exclusion, and rerank was not checked against the implementation's own exact f32 scan. V03 corrects the units, reports ambiguity, and adds the f32 kernel control. Original V01 files remain unchanged. |
| `II-02A-DEV-V02` | Stale executable / invalid rerun | The standalone executable copied from the Cargo target had not been rebuilt after source correction; its outputs retained the V01 schema and timing issue. The output and binary are preserved, but V02 is not used for scientific conclusions. |
| `II-02A-DEV-V03` | Final measured development probe | Explicit release build of the corrected source; fresh binary archived before running. Corrected replay units, schema v2 and scoring controls; all 16 fresh-process replay digests matched. |

## Scientifically relevant negative or limiting observations

- At 256 rows, exact f32 scan was faster than 2-bit and 4-bit quantized scan in the tested implementation and workload. This is an observed crossover point, not a universal threshold.
- Two-bit raw ordering was weaker than four-bit; exact top-10 misses remained after reranking because reranking cannot recover a candidate omitted from top-64.
- At 4,096 rows all exact top-1 candidates appeared in top-64, but that does not establish the same property for larger, differently distributed or semantic corpora.
- SQLite-resident payload activation and selective exact-vector reads were not implemented or timed. The existing file-backed mmap API is not directly a SQLite BLOB API.
- Cross-endian durable compatibility is unqualified for the present binary formats.

These limits do not invalidate the local probe or warrant expanding II-02A. They define what the next persistent-geometry comparison would need to measure.
