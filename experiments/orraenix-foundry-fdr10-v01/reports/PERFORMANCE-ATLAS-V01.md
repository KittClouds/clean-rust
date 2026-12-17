# FDR-10 · Cross-Interface Performance & Resource Atlas (`PERFORMANCE-ATLAS-V01`)

**Campaign:** `orraenix-foundry-fdr10-v01`  
**Qualification:** `HOLD` | **Evidence Source:** [FDR10-QUALIFICATION-RESULTS-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr10-v01/results/FDR10-QUALIFICATION-RESULTS-V01.json)

## 1. Section 11 Performance Objectives vs Measured Release Results

| Target Metric | Proposed Target | Measured Value | Status |
|---|---:|---:|---|
| Warm native exact lookup p95 (`implementation_lookup`) | `<= 5 ms` | **`67.3 µs`** (`0.067 ms`, p50 `32.9 µs`) | PASS |
| Warm native adaptive retrieval p95 (`codebase_search`) | `<= 15 ms` | **`404.0 µs`** (`0.404 ms`, p50 `193.2 µs`) | PASS |
| Local MCP adapter overhead p95 (persistent TCP to shared `foundry-host`) | `<= 10 ms` | **`0.593 ms`** (`593.1 µs`, p50 `443.8 µs`) | PASS |
| Warm source opening p95 (`codebase_read`, 16 KiB bound) | `<= 50 ms` | **`167.8 µs`** (`0.168 ms`, p50 `137.0 µs`) | PASS |
| Initial bounded graph projection p95 (`call_graph`, 2 hops) | `<= 100 ms` | **`1,299.4 µs`** (`1.30 ms`, p50 `1,164.4 µs`) | PASS |
| Desktop navigation & WGPU upload response | `<= 50 ms` | Native UI async executor + R08 V2 brick upload; non-blocking UI | Verified in design + desktop compile |
| Process Working Set RSS (shared service benchmark) | `<= 75 MiB` delta | **`64 MiB`** total process RSS | PASS |
| Duplicate embedding model instances | `0` | **`0`** | PASS |
| Duplicate estate crawlers | `0` | **`0`** | PASS |
| Unauthorized source disclosures | `0` | **`0`** | PASS |
| Native-to-MCP computational mismatches (10 workflows) | `0` | **`0`** (`10/10` exact match) | PASS |
| Existing Workbench stdio tool regressions (`workbench.py` 38 tools) | `0` | **`0`** (`38/38` preserved + `14` Foundry = `52`) | PASS |

## 2. Socket Pooling Speedup Note

Initial per-call TCP connect in `workbench_fdr10_rc.py` measured `mcp_p95 = 29.62 ms`; caching a persistent TCP `NODELAY` socket in `SharedFoundryClient` reduced `mcp_p95` by **`49.9×`** to **`0.593 ms`**.
