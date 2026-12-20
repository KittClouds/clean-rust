# ORRÆNIX · The Foundry — Before/After Optimization Atlas (FDR-11)

**Campaign:** `orraenix-foundry-fdr11-v01`  
**Receipts:** [OPTIMIZATION-ABLATION-V11.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr11-v01/results/OPTIMIZATION-ABLATION-V11.json) · [QUALIFICATION-3RUN-V11.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr11-v01/results/QUALIFICATION-3RUN-V11.json)

## 1. Four-Treatment Ablation Results

### Treatment 1: Real CSR Adjacency (`outgoing_slice` + `incoming_ids_slice` + Seed Hash Index)
Measured on the identical Tier 2 `GovernedGraph` (`4,917` nodes, `48,239` edges) across 12 multi-repo seed symbols × 5 rounds:

| Metric | Naive Full-Edge Scan (FDR-10 Pattern) | Pharos V11 CSR Adjacency | Improvement |
|---|---:|---:|---:|
| Total edges visited | 2,487,950 | 3,710 | **670.6× less edge work** |
| Traversal p50 | 1.555 ms (1.203 ms unloaded) | **0.067 ms** (0.056 ms unloaded) | **21.4×–23.3× faster** |
| Traversal p95 | 2.998 ms (1.559 ms unloaded) | **0.213 ms** (0.093 ms unloaded) | **14.1×–16.8× faster** |
| Exact seed & non-empty parity | baseline | `exact_seed_parity: true` | 100% preserved |

### Treatment 2: Bulk Cold Build & Warm Snapshot Reopen
- **Tier 1 Fixture (`4` files, `514` symbols, `380` archaeology campaigns cached):** Warm reopen dropped from `2,015.0 ms` (before archaeology cache) to **`145.56 ms`** (`< 2 s` target PASS).
- **Tier 2 Multi-Repo (`164` files, `7,925` symbols, `48,239` edges):** Cold build `4,855.8 ms` (unloaded) / `16,040.4 ms` (under concurrent desktop compilation) vs warm reopen **`3,649.7 ms`** (unloaded) / **`4,050.7 ms`** (loaded, `3.96×` speedup). See Negative Ledger for why Tier 2 warm reopen remains above `2.0 s` (Pharos edge re-assembly on reopen).

### Treatment 3: Reclaimable GENESIS Retired Slots (`free_slots`)
Executed `100,000` consecutive file upserts on `GenesisV11`:
- **Elapsed:** `2,610.6–3,098.9 ms` (`~32,000–38,000 edits/sec`)
- **Allocated Slots after 100,000 edits:** **`1`** (`reclaimed_slot_count: 99,999`, `free_slots_count: 0`)
- **Process Private Bytes Delta:** **`0.0 MiB`** (`234.30 -> 234.30 MiB` — completely flat!)

### Treatment 4: Lock-Free `Arc<FoundrySnapshotV11>` Concurrent Readers + Event-Driven OS Watcher
- **Concurrent Scaling (unloaded Run 1 / loaded Run 2):**
  - `1` client: `5.96 ms` p50 (`159.7 QPS`)
  - `4` clients: `6.43 ms` p50 (`601.4 QPS`, `3.76×` throughput)
  - `8` clients: `6.96 ms` p50 (**`1,046.7 QPS`**, `6.55×` throughput, `8.80 ms` p95)
- **OS-Native Watcher (`notify::RecommendedWatcher` / `ReadDirectoryChangesW`) vs Polling:**
  - Before (80 ms directory polling): **`31.25%` idle CPU**
  - After (OS-native event-driven watcher): **`0.0%` idle CPU across all 3 runs!**

## 2. Three-Run Matched Direct TCP vs 66-Tool MCP Qualification Atlas

Measured against live resident `foundry-host-v11.exe` PIDs (`PID 8152`, `51656`, `25372`) paired with `workbench_fdr11_rc.py --mode tunnel-equivalent` (`66` tools):

| Operation | Direct TCP p95 (Runs 1 / 2 / 3) | MCP 66-Tool p95 (Runs 1 / 2 / 3) | MCP Overhead |
|---|---:|---:|---:|
| `implementation_lookup` | `0.29 / 0.28 / 0.26 ms` | `0.58 / 0.53 / 0.55 ms` | `~0.27 ms` |
| `codebase_status` | `1.07 / 1.15 / 1.10 ms` | `1.51 / 1.39 / 1.62 ms` | `~0.40 ms` |
| `codebase_read` | `1.25 / 1.53 / 1.17 ms` | `2.11 / 1.80 / 1.93 ms` | `~0.63 ms` |
| `call_graph` (CSR) | `4.33 / 4.84 / 4.63 ms` | `5.90 / 6.20 / 6.30 ms` | `~1.53 ms` |
| `codebase_search` (lexical) | `7.08 / 6.76 / 6.55 ms` | `8.86 / 7.88 / 8.22 ms` | `~1.52 ms` |
| `codebase_search` (adaptive) | `8.18 / 8.13 / 8.34 ms` | `10.32 / 9.19 / 10.42 ms` | `~1.76 ms` |
| `code_evidence` (380 campaigns) | `7.66 / 8.39 / 7.76 ms` | `8.96 / 9.34 / 9.35 ms` | `~1.28 ms` |

### Real Process Resource Telemetry (Live `foundry-host-v11.exe` PID, Not Lab Process)

| Telemetry Metric | Run 1 (PID 8152) | Run 2 (PID 51656) | Run 3 (PID 25372) |
|---|---:|---:|---:|
| Private Bytes (`PrivateUsage`) | `198.14 MiB` | `199.06 MiB` | `193.27 MiB` |
| Working Set (`WorkingSetSize`) | `193.21 MiB` | `193.84 MiB` | `184.05 MiB` |
| Peak Working Set | `210.43 MiB` | `210.46 MiB` | `210.66 MiB` |
| Idle CPU (1 s window, watcher active) | **`0.0%`** | **`0.0%`** | **`0.0%`** |
| Process Disk I/O (Read / Write) | `71.6 MB / 184.2 MB` | `71.5 MB / 184.2 MB` | `71.5 MB / 184.2 MB` |
| Running `foundry-host` / `phoenix-embedd` | `1 / 1` | `1 / 1` | `1 / 1` |
| GPU VRAM (RTX 3080 system total) | `5,129 / 12,288 MiB` | (shared host daemon) | `0` duplicate models |
