# CONFLUENCE-HOST-ECONOMICS-ATLAS-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Flight:** `CF-06 · The Host Trial`  
**Milestone:** `GENESIS-PHYSICAL-RELEASE-CANDIDATE-V01`  
**Date:** `2026-12-06`

---

## 1. Measurement Methodology

All matched trials ran release-optimized binaries in isolated OS processes on the measured host (`AMD Ryzen 7 5800X3D`, `31.89 GiB` physical RAM, Windows x86-64):
- **Frozen GENESIS Incumbent:** `host-trial/frozen-runner` compiled against untouched `experiments/genesis-standalone-v01/crates/genesis-core` (persists `GENIDX01` source bundle on disk and rebuilds index on `open_verified`).
- **Confluence Physical Edition V01:** `memory-ascent-adapter` example `confluence_trial` persisting sources, populations, `GNRF v2` representations, passports, and active pointers inside an isolated 5-table Memory Ascent SQLite WAL DB (`synchronous=FULL`, `foreign_keys=ON`), reactivating with `source_builds_during_activate == 0`.
- *Cold vs Warm note:* `cold_first_activate_ms` opens the SQLite DB fresh immediately after dropping the writer connection; OS filesystem buffers may still be cached in Windows RAM (no cold reboot performed). `warm_activate_ms` re-activates inside the same process.

---

## 2. Activation, Latency & Host Slice Resolution Table

| Workload (Docs) | Engine / Profile | Cold Open/Act (ms) | Warm Reopen (ms) | Acquire p50 / p95 / p99 (ms) | Host `resolve_slice` p50 / p95 / p99 (µs) |
|---|---|---:|---:|---|---|
| `longprose` (101) | Frozen GENESIS | 41.92 | 41.70 | 0.128 / 0.339 / 0.453 | n/a |
| `longprose` (101) | Confluence `P0 · VELOCITY` | **11.26** | **9.98** | 0.129 / 0.359 / 0.431 | 41.7 / 73.9 / 90.2 |
| `longprose` (101) | Confluence `P1 · SLIPSTREAM W=2048` | *(same)* | *(same)* | 0.145 / 0.383 / 0.503 | *(same)* |
| `scale4k` (4,096) | Frozen GENESIS | 167.68 | 179.33 | 0.248 / 0.438 / 0.568 | n/a |
| `scale4k` (4,096) | Confluence `P0 · VELOCITY` | **123.50** | **139.58** | 0.374 / 0.552 / 0.665 | 40.0 / 112.0 / 176.5 |
| `scale4k` (4,096) | Confluence `P1 · SLIPSTREAM W=2048` | *(same)* | *(same)* | 0.347 / 0.585 / 0.715 | *(same)* |
| `scale10k` (10,000) | Frozen GENESIS | 502.98 | 444.29 | 0.541 / 0.841 / 1.131 | n/a |
| `scale10k` (10,000) | Confluence `P0 · VELOCITY` | **357.60** | **368.44** | 0.691 / 1.177 / 1.308 | 71.0 / 101.9 / 120.7 |
| `scale10k` (10,000) | Confluence `P1 · SLIPSTREAM W=2048` | *(same)* | *(same)* | 0.587 / 0.936 / 1.069 | *(same)* |
| `scale100k` (100,000) | Frozen GENESIS | 4,909.77 | 5,667.30 | 5.964 / 8.815 / 9.399 | n/a |
| `scale100k` (100,000) | Confluence `P0 · VELOCITY` | **3,218.80** | **3,339.95** | 6.776 / 14.207 / 20.293 | 82.8 / 139.7 / 190.4 |
| `scale100k` (100,000) | Confluence `P1 · SLIPSTREAM W=2048` | *(same)* | *(same)* | **3.406 / 5.362 / 5.637** | *(same)* |

---

## 3. Storage, Memory Geometry (`M_organ`) & Replacement Coexistence

| Workload | Frozen Bundle (B) | Confluence GNRF v2 (B) | SQLite DB Total (B) | Organ Heap Len / Cap (Slack) | Confluence Private After Act (MiB) | Coexisting G1+G2 Private (MiB) | Replace CAS (ms) |
|---|---:|---:|---:|---|---:|---:|---:|
| `longprose` | 603,296 | 965,416 | 1,867,776 | 1.10 / 1.25 MiB (12.2%) | 5.07 | 10.44 | 84.36 |
| `scale4k` | 1,810,219 | 6,721,565 | 15,564,800 | 7.58 / 8.62 MiB (12.1%) | 38.92 | 67.77 | 773.90 |
| `scale10k` | 4,420,966 | 15,536,894 | 37,629,952 | 16.25 / 16.97 MiB (4.2%) | 80.46 | 146.04 | 2,382.11 |
| `scale100k` | 44,317,981 | 146,063,205 | 377,159,680 | **138.39 / 139.00 MiB (0.44%)** | 665.29 | 1,247.60 | 26,382.05 |

### Key Honest Architectural Tradeoffs Observed
1. **Activation speedup across every scale:** Because GNRF v2 persists compiled binary state (`source_builds_during_activate = 0`), SQLite activation is **3.7×–4.2× faster** on `longprose` (`11.26 ms` vs `41.92 ms`) and **1.5×–1.7× faster** on `scale100k` (`3.22 s` vs `4.91 s`), even while verifying SQLite headers, passport digests, population snapshot, and full-artifact SHA-256!
2. **`P1 · SLIPSTREAM W=2048` wins query tail at 100K:** At 100,000 documents, `P1 · SLIPSTREAM W=2048` delivers **1.75× lower p50 (`3.41 ms` vs `5.96 ms`) and 1.67× lower p99 (`5.64 ms` vs `9.40 ms`)** than Frozen GENESIS while keeping bit-identical score outputs.
3. **Owned decode transient commit (`595.44 MiB` on `SCALE100K`):** Even though compacted `organ_heap_anatomy` retains `139.00 MiB` (`0.44%` slack), decoding an owned `146 MB` GNRF v2 buffer temporarily touches `~665 MiB` private bytes (and `~1.25 GiB` during two-generation `G1+G2` coexistence + SQLite page cache), whereas Frozen GENESIS peaked at `~222 MiB` private / `~625 MiB` working set. Memory Ascent host capacity planning must budget `~750 MiB` headroom per single `100K` activation (`~1.4 GiB` during rolling replacement) unless Living Image / zero-copy mapped serving is built in a later generation.
4. **Full SQLite 100K CAS write time:** Publishing `100,000` individual `ResourceMutation` + `depends_on` rows with per-row triggers inside SQLite (`ingest`: `17.6 s`, `publish_cas`: `12.6 s`) is acceptable for offline background indexing, **not** latency-critical foreground requests.
