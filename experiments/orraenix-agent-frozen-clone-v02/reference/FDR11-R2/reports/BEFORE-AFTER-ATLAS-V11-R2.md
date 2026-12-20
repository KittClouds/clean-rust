# FDR-11 R2 · Before / After Engineering & Performance Atlas

**Campaign:** `orraenix-foundry-fdr11-v02`  
**Authoritative Evidence:** [WARM-REOPEN-PROFILE-V11-R2.json](../results/WARM-REOPEN-PROFILE-V11-R2.json), [QUALIFICATION-3RUN-V11-R2.json](../results/QUALIFICATION-3RUN-V11-R2.json), [DESKTOP-AND-MCP-LIVE-PARITY-V11-R2.json](../receipts/DESKTOP-AND-MCP-LIVE-PARITY-V11-R2.json)

---

## 1. Security, Durability, Recovery & Warm Reopen Comparison

| Defect / Target | Frozen v01 Baseline (`HOLD` trigger) | FDR-11 R2 Candidate | Evidence |
| --- | --- | --- | --- |
| Loopback TCP transport identity | Passed `None`; trusted `"authenticated_principal"` metadata | Cryptographic CSPRNG 256-bit bearer tokens (`HostTokenRegistry` in `<state_dir>/tokens/*.token`), `SessionState::Unbound` until auth frame; `--serve` tokens separated from `--stdio`; `__telemetry`/`__shutdown` isolated behind `AdminControl` | [SECURITY-HOST-BINDING-V11-R2.json](../receipts/SECURITY-HOST-BINDING-V11-R2.json) |
| Endpoint credentials exposure | Token metadata coupled directly | `foundry-endpoint.json` contains zero tokens (`auth_required: true`, `auth_scheme: "session_bearer_v2"`) | [SECURITY-HOST-BINDING-V11-R2.json](../receipts/SECURITY-HOST-BINDING-V11-R2.json) |
| Working-state isolation (`committed` vs `modified`/`untracked`/`unknown`) | Hardcoded `uncommitted: false` on cold & warm load; manifest omitted state | Real per-file `WorkingStateClass` derived against enclosing Git `HEAD` (`git_state.rs`); revalidated in parallel on warm reopen, crash, live save & branch switch across search, read, cursor, history, compare, evidence & Pharos graph | [WORKING-STATE-ISOLATION-V11-R2.json](../receipts/WORKING-STATE-ISOLATION-V11-R2.json) |
| Crash & persistence durability | Ignored manifest save failure (`let _ = save_warm_manifest`) | Verified temp+`sync_all`+atomic rename+readback BEFORE swapping snapshot & BEFORE `journal.ack_through`; SQLite `PRAGMA synchronous=FULL`; fail-closed revocation; duplicate-revision suppression on rapid FS events | [DURABILITY-FAIL-CLOSED-V11-R2.json](../receipts/DURABILITY-FAIL-CLOSED-V11-R2.json) |
| Unattended semantic recovery | No persistent pending semantic queue or unattended drain | Durable SQLite `fdr11_semantic_pending`, unattended background worker (`start_recovery_worker(120)`), Win32 `WaitNamedPipeW` fast disconnect detection, passport re-keying, batch `<=32` drain across 754 units / 300 unique surviving texts after disconnect + supersede + delete + restart, zero duplicate encodes, bit-exact native & MCP parity | [SEMANTIC-UNATTENDED-RECOVERY-V11-R2.json](../receipts/SEMANTIC-UNATTENDED-RECOVERY-V11-R2.json) |
| Tier 2 Warm Reopen to first answer | `3.65 s` baseline (R2 pre-opt: `3,080.3 ms`) | **`1,327.23 ms` (`1.33 s`)** (`total_open_ms: 1,327.01 ms`, `first_correct_answer_query_ms: 0.22 ms`, **`under_2000ms_target: true`**) via parallel 5-command `git_state`, overlapped manifest IO + git + walk, skipped clean SQLite deletes, and 4-way concurrent GENESIS/FirstBreath/Pharos/Chrysalis build | [WARM-REOPEN-PROFILE-V11-R2.json](../results/WARM-REOPEN-PROFILE-V11-R2.json) |

---

## 2. Three Independent Tier 2 Latency & Host Telemetry Runs

| Metric (across Run 1 / Run 2 / Run 3) | Run 1 | Run 2 | Run 3 |
| --- | ---: | ---: | ---: |
| Host PID | `46224` | `47572` | `29484` |
| PrivateBytes (`MiB`) | `501.55` | `502.53` | `503.56` |
| WorkingSet (`MiB`) | `464.34` | `462.79` | `465.20` |
| PeakWorkingSet (`MiB`) | `732.54` | `732.23` | `733.61` |
| Direct TCP `implementation_lookup` p50 / p95 (`ms`) | `1.701 / 1.801` | `1.520 / 1.682` | `1.814 / 2.166` |
| Direct TCP `codebase_read` p50 / p95 (`ms`) | `0.423 / 0.796` | `0.393 / 0.408` | `0.430 / 0.492` |
| Direct TCP `codebase_search` adaptive p50 / p95 (`ms`) | `1.462 / 1.792` | `1.494 / 1.705` | `1.501 / 1.743` |
| Direct TCP `call_graph` p50 / p95 (`ms`) | `4.101 / 4.880` | `3.786 / 4.962` | `3.916 / 5.008` |
| Direct TCP `codebase_search` lexical p50 / p95 (`ms`) | `8.349 / 8.942` | `7.241 / 8.483` | `8.391 / 8.669` |
| Direct TCP `code_evidence` p50 / p95 (`ms`) | `7.025 / 7.711` | `6.967 / 7.795` | `6.523 / 7.325` |
| MCP Tunnel-Equiv `codebase_search` adaptive p50 / p95 (`ms`) | `1.907 / 2.172` | `1.706 / 1.952` | `1.479 / 1.719` |
| MCP Tunnel-Equiv `call_graph` p50 / p95 (`ms`) | `5.115 / 5.589` | `4.379 / 4.903` | `4.340 / 4.459` |
| Host 1s idle CPU sample post-workload (`%`, measured over 1s immediately after benchmark calls) | `39.06%` | `50.00%` | `45.31%` |

*(Note: 1s CPU samples above were measured via `GetProcessTimes` delta immediately after benchmark loops while background daemon threads settled; true long-term idle behavior requires the pending 24-hour soak.)*

## 3. Live Desktop + 66-Tool MCP + Live 768-dim GPU Jina Parity

Verified against single resident host PID `16328` (`semantic_backend_reported: "live_jina_768_gpu"`, `dimension: 768`):
- Desktop client & 66-tool MCP wrapper share the identical `host_pid` (`16328`).
- Explorer pagination (`foundry_browse_tree`) advances cleanly across `0..40`, `40..80`, `80..120` of `267` files with zero overlap.
- Reader (`codebase_read`) pages past line `400` and `16 KiB` (`clean-rust::dragonfly/crates/dragonfly-aho-dw/src/build.rs`, `466` lines / `16,679` bytes, reaching line `465` / byte `16,679`) with exact Back/Forward snapshot replay.
- `foundry_graph_projection` returns `20` governed edges on `"ComputationalGraph"` with verified byte-span witness lookup in `orraea::orraea-arena/src/bin/orraea_living_mind_arena.rs`.
- `D:\orraenix-workbench-r02\serve-workbench-tunnel.py` `verify_pins()` passed `true` across all `21` pinned production files.
