# Data Access & Processing Economics Report (`DATA-ACCESS-ECONOMICS`)

Measured on Drive D: (`RESOURCE-FRONTIER.json`, Python `3.13.15`, PyArrow Snappy Parquet, `4` thread ceiling for download, single-process CPU preprocessing, zero GPU).

## 1. Ingestion, Normalization & Materialization Costs

| Stage | Elapsed Time | Peak Traced Memory | Throughput / Volume |
|---|---|---|---|
| **Network Acquisition (`D1`)** | `26.10 s` | Bounded (`<= 4` threads) | `553` files, `54,565,829` bytes (`~2.09 MB/s`) |
| **Normalization + UTF-8 Verification (`D3–D5`)** | `110.70 s` | `801.8 MiB` (w/ `tracemalloc`) | `175,791` docs, `513,564` obs (`0` invalid intervals) |
| **Firewall + Populations + Views (`D6–D10`)** | `22.04 s` | `< 1.0 GiB` | `9,500` teaching records, `S8`–`S512`, `G00`–`G11` |

## 2. Sequential & Random-Access Benchmarks (`D12`)

| Operation | Measured Latency / Throughput | Format Comparison Justification |
|---|---|---|
| **Sequential `documents.parquet` read (`175,791` docs)** | `0.2793 s` (`629,482 docs/s`, `2.80 MiB` peak mem) | Parquet columnar scan beats JSONL (`0.1188 s` for `10k` docs ≈ `84,175 docs/s`) by **`7.5x`**. |
| **Sequential `observations.parquet` read (`513,564` obs)** | `0.0584 s` (`8,792,338 obs/s`) | Ideal for batch corpus analytics, cohort slicing, and training-budget loading. |
| **`S512` view materialization (`2,044` unique docs)** | `0.0407 s` (`40.7 ms`) | Lightweight ID selection manifests materialize full documents in `< 41 ms`. |
| **Random single-doc lookup (Parquet predicate pushdown)** | `69.61 ms/lookup` | Expensive per-item because Parquet decodes column chunks. |
| **Random single-doc lookup (JSONL + byte-offset index)** | `0.0214 ms/lookup` (`21.4 µs`) | **`3,253x` faster** than Parquet for interactive random inspection. |

**Architectural Conclusion:** Snappy Parquet is selected for canonical `normalized/` storage (`4.5x` smaller, `7.5x` faster batch reads), while JSONL + offset-index (or in-memory dict from `0.28 s` load) serves interactive single-document inspection cleanly without requiring any database server.
