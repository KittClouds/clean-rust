# FDR-11 R2 · Negative Ledger & Residual Scope

**Campaign:** `orraenix-foundry-fdr11-v02`  
**Disposition:** `HOLD` — do not overwrite `C:\phoenix-bin\phoenix-r08-v2-engine` or `D:\orraenix-workbench-r02` until owner GUI inspection + 24-hour soak on frozen R2 hashes pass.

---

## 1. Bugs Found & Eliminated During R2 Engineering

1. **Multi-process token file overwrite (`--stdio` clobbered `--serve` tokens):** `HostTokenRegistry::init_for_state_dir` initially ran for all CLI modes, overwriting live `<state_dir>/tokens/*.token` when `--stdio` shared the same `--state-dir`. Scoped token generation strictly to `--serve` TCP server mode.
2. **Non-Git directory fail-open / startup abort:** `discover_worktree` returned `Err` on directories without valid Git metadata; repaired with `discover_worktree_or_unknown` so non-Git trees mount cleanly with every file classified as `WorkingStateClass::Unknown` (denied to restricted principals, readable to engineering).
3. **Rapid OS watcher duplicate history revisions (`crash_no_duplicate_delivery`):** Windows `ReadDirectoryChangesW` emitting `Create` + `Modify` on a single save previously appended duplicate `FileRevisionEntryV11` rows. Added `(content_blake3, working_state)` tip deduplication in `replay_pending_journal`.
4. **Slow offline named-pipe hang & status reader lock contention (`10.68 s` block):** `PlugClient::embed_documents` waited `5000 ms` per disconnected call while holding `writer.lock()`, and `op_status` also locked `writer.lock()`. Added sub-millisecond Win32 `WaitNamedPipeW` `ERROR_FILE_NOT_FOUND` fast-fail in `LiveJina768Backend` and atomic journal counters so `op_status` never blocks behind writer mutations.
5. **1-ULP wire float formatting drift vs in-memory `Value`:** Normalized cold comparison baseline through identical `serde_json` framing in Fix 4 verification (`0x3ff647bca0606060` vs `0x3ff647bca0606061`).
6. **Warm reopen latency (`3,080 ms -> 1,327 ms`):** Eliminated sequential 5-spawn `git.exe` loops (`std::thread::scope` + `rayon::par_iter()`), skipped 267 synchronous SQLite pending-table deletes on clean files, overlapped manifest IO + git revalidation + directory walk, and built GENESIS, First Breath, Pharos, and Chrysalis concurrently.

---

## 2. Comparator Fault-Injection Matrix (`QUALIFICATION-3RUN-V11-R2.json`)

All 5 injected parity faults (`wrong_id`, `empty_answer` + `vacuous_empty`, `reordered_rank`, `altered_score_bit`, `stale_span`) caught cleanly (`all_5_injected_faults_caught: true`) against live Tier 2 `ComputationalGraph` search hits.

---

## 3. Remaining Open Gates (Why Cutover Remains `HOLD`)

| Gate | Status | Evidence Required Before Production Promotion |
| --- | --- | --- |
| **24-hour continuous soak** on frozen R2 hashes | `PENDING` | Unattended 24h resident run (`foundry-host-v11.exe --watch --use-live-jina` + periodic edits/disconnects/queries) showing stable `PrivateBytes`, `WorkingSet`, zero handle/FD leaks, and zero unrecovered pending items |
| **Owner interactive GUI visual sign-off** | `PENDING` | Manual owner launch of isolated R2 desktop (`Start-Foundry-FDR11-RC.ps1`) confirming Hall navigation, >40 tree paging, >400-line reader + Back/Forward navigation, and live graph projection UX |
| **Multi-week unattended telemetry** | `PENDING` | Post-cutover telemetry after owner go on isolated RC |

*Nothing in R2 modified `orraenix-foundry-fdr11-v01`, `orraenix-r11-fdr11-rc`, `D:\orraenix-workbench-r02`, `D:\orraenix-hall-v01`, `D:\orraenix-hall-sync-v01`, or `C:\phoenix-bin\phoenix-r08-v2-engine`.*
