# ORRÆNIX · The Foundry — Rollback & Recovery Runbook (FDR-11)

**Campaign:** `orraenix-foundry-fdr11-v01`  
**Receipts:** [ROLLBACK-REHEARSAL-V11.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr11-v01/receipts/ROLLBACK-REHEARSAL-V11.json) · [MAINTENANCE-AND-CRASH-V11.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr11-v01/results/MAINTENANCE-AND-CRASH-V11.json)

## 1. Live System Preservation Guarantee

FDR-11 did **not** touch any live production surface:
- Running R08 desktop (`C:\phoenix-bin\phoenix-r08-v2-engine`, `phoenix-r08` worktree) — **UNTOUCHED**
- Live Workbench R02 (`D:\orraenix-workbench-r02`, `D:\orraenix-hall-v01`, `D:\orraenix-hall-sync-v01`, `cloudflared` tunnel) — **UNTOUCHED** (`verify_pins()` PASS)
- Frozen predecessors (`orraenix-foundry-fdr02-v01` through `orraenix-foundry-fdr10-v01`) — **UNTOUCHED**
- Live 768-dim GPU daemon (`phoenix-embedd.exe` on `orraenix-r03-first-breath-v01`) — **SHARED READ-ONLY** (`0` duplicate models spawned)

## 2. Crash Recovery Procedure (Verified via Real `child.kill()`)

1. If `foundry-host-v11.exe` terminates unexpectedly before publishing queued filesystem events:
   - Unacked events remain durable in `event-journal-v11.sqlite` (WAL mode, `state = 'pending'`).
   - Last clean snapshot remains intact in `warm-snapshot-v11.json` (written via atomic `.tmp` + rename).
2. Restart `foundry-host-v11.exe --serve <endpoint> --state-dir <dir> --watch --use-live-jina`:
   - Loads `warm-snapshot-v11.json` + `archaeology-cache-v11.json`, validates `env_digest` and file digests/mtimes.
   - Replays all `pending` journal events in `event_uid` order (preserving `A -> B -> A` edits), publishes atomically, and marks events `acked` ONLY after publication.
   - Verified `crash_recovery_parity_vs_cold_rebuild.exact_match: true` (strict bit-exact score & span parity!).

## 3. Staged Rollback Procedure to Frozen FDR-10

1. Stop the isolated `foundry-host-v11.exe` process (never kill live R08 or `phoenix-embedd.exe`).
2. Keep `C:\foundry-fdr11-state` isolated from `C:\foundry-fdr10-state` (never cross-mount state directories between major schema revisions).
3. Launch the frozen FDR-10 authority binary (using `FOUNDRY_FDR10_STATE_DIR` to isolate its state directory):
   ```powershell
   $env:FOUNDRY_FDR10_STATE_DIR = "C:\foundry-fdr10-state"
   & "C:\foundry-fdr10-target\release\foundry-host.exe" --serve "C:\foundry-fdr10-state\foundry-endpoint.json"
   ```
4. Verify `codebase_status` returns `maintenance_state: "current"` (`93` authorized files, `0` duplicate models/crawlers) — empirically executed and verified in `ROLLBACK-REHEARSAL-V11.json`!
5. If rolling back desktop RC, launch `C:\phoenix-bin\phoenix-r08-v2-engine` (still untouched on disk).
