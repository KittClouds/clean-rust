# ORRÆNIX · THE FOUNDRY — Resource Census & Actual-Source Benchmarks (`RESOURCE-CENSUS-C078-V01`)

**Commission:** `orraenix-foundry-fdr06-c07-c08-v01`  
**Receipt:** [ACTUAL-SOURCE-RESULTS-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/receipts/ACTUAL-SOURCE-RESULTS-V01.json)

---

## 1. Actual Admitted Source Population (`7` Codebases, `412` Files)

Ingested isolated copies of real Foundry and Phoenix Rust & Python codebases (`orraenix-library-v01`, `orraenix-foundry-fdr02-v01`, `orraenix-foundry-fdr03-v01`, `orraenix-foundry-fdr04-05-v01`, `orraenix-foundry-fdr06-v01`, `orraenix-foundry-fdr06-c07-c08-v01`, and `phoenix-native-crates`) into an FDR-02 `CatalogStore` (`ContentStore` + `Acquirer`):
- **Files admitted:** `412` `.rs`/`.py` source files
- **Nodes:** `8,679`
- **Logical multi-witness edges:** `41,836`
- **Individual edge witnesses:** `68,104`
- **Packed `FDR06GRP` size:** `3,875,104` bytes (`3.70 MiB`, `45.3` B/witness + nodes + reverse CSR)

---

## 2. Measured Targets vs Observed Results

| Metric | Commission Target | Observed (Actual Source) | Observed (Synthetic Suite) | Status |
|---|---:|---:|---:|---|
| Warm individual witness resolution p95 | `<= 5 ms` | **`0.258 ms`** (`p50 = 0.174 ms`) | `0.402 ms` (`p50 = 0.191 ms`) | PASS |
| Warm 16-witness packet p95 | `<= 25 ms` | **`2.501 ms`** (`p50 = 2.120 ms`) | `8.724 ms` (`p50 = 3.735 ms`) | PASS |
| Ordinary single-file publication p95 | `<= 250 ms` | **`218.48 ms`** (`p50 = 198.51 ms`) | `1.46 ms` (in-memory) | PASS |
| Ten-file publication p95 | `<= 750 ms` | **`437.23 ms`** (`p50 = 325.23 ms`) | `~2–3 ms` | PASS |
| Idle graph private memory (`probe-idle`) | `<= 50 MiB` | **`0.85 MiB`** (`9.05 MiB` WS) | — | PASS |
| Unaffected eligible partition reuse | `100%` | **`99.03%` mean** (`100%` unaffected reused) | `98.91%` File/Module | PASS |
| Lost acknowledged events | `0` | `0` | **`0 / 10,398`** | PASS |
| Unauthorized evidence deliveries | `0` | — | **`0 / 500`** | PASS |
| Incremental/full computational mismatches | `0` | **`0`** (`68,104` witnesses) | **`0 / 28`** checkpoints | PASS |
| Mixed-generation / bad certainty promotions | `0` / `0` | `0` / `0` | `0` / `0` | PASS |

---

## 3. Additional Cost Telemetry Measured

- **Mmap compaction cost (`write_mmap_pack` on `3.70 MiB` pack):** `24.40 ms`.
- **Active process memory during 412-file publish loop:** `161.45 MiB` working set, `194.49 MiB` peak working set, `163.34 MiB` peak private commit (`~0.85 MiB` private once closed and reopened cleanly via `MappedGraphPack` in `probe-idle`).
- **Live authorization overhead per path query:** `0.361 ms` (`0.681 ms` non-owner live SQLite ACL checks vs `0.320 ms` owner fast path).
- **Recovery latency (`100` crash/interrupt cycles):** `8.25 ms` p50 / `12.36 ms` p95.
