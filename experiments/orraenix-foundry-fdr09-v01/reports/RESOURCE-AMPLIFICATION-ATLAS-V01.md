# FDR-09 · Resource Amplification & Speedup Atlas (`RESOURCE-AMPLIFICATION-ATLAS-V01`)

**Campaign:** `orraenix-foundry-fdr09-v01`  
**Evidence sources:** [MAINTENANCE-BASELINE-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr09-v01/manifests/MAINTENANCE-BASELINE-V01.json), [RETRIEVAL-PARITY-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr09-v01/results/RETRIEVAL-PARITY-V01.json)

## 1. Incremental vs Cold Rebuild Baseline (200 Files · 399 Symbols)

| Organ / Operation | Cold Full Rebuild (ms) | Incremental Single-File Update (ms) | Measured Speedup |
|---|---:|---:|---:|
| Structural Parse (`foundry-syntax`) | `30.06` | `0.15` | **`203.7x`** |
| `ChrysalisMaintainer` (`SymbolDirectory` delta + tombstones) | `2.9711` | `0.0036` | **`825.3x`** |
| `GenesisMaintainer` (BM25F incremental postings) | `4.8344` | `0.0881` | **`54.9x`** |
| `PharosMaintainer` (`PartitionedReactiveWorkspace`) | `7.5522` | `2.4801` | **`3.0x`** (cold build grows linearly with corpus while single-partition stays bounded) |

On the larger real-source census (`180` real Rust/Python files, `6,744` symbols), cold indexing required **`19.78 s`** whereas incremental single-file maintenance across all organs took **`119.41 ms`** (**`165.7x`** faster wall-clock) while reusing **`179/180` Pharos partitions (`99.44%`)**.

## 2. Query Latency & R7 Retrieval Parity After Incremental Mutations

Measured across `100` queries over `200` modules with `25` incremental file mutations already in delta state:

| Metric | Measured Result |
|---|---:|
| `Chrysalis` exact lookup p50 / p95 | `3.0 µs` / `4.1 µs` |
| `GENESIS` lexical BM25F (`RawExact`) p50 / p95 | `26.5 µs` / `64.7 µs` |
| `First Breath` E1 TQ4 cosine dot p50 / p95 | `154.4 µs` / `238.5 µs` |
| Neural calls avoided on exact queries | `100.0%` |
| Cold-parity top-10 ranking rate | `1.0000` |
| Maximum BM25F `f64` score drift vs cold `GenesisCodeIndex::build` | `0.0` |
| Process Working Set RSS (benchmark peak during sweep) | `25 MiB` (retrieval suite) / `62 MiB` (endurance snapshot) |
