# FDR-11 R2 · Rollback & Recovery Runbook

**Campaign:** `orraenix-foundry-fdr11-v02`  
**Rollback Evidence:** [ROLLBACK-REHEARSAL-V11-R2.json](../receipts/ROLLBACK-REHEARSAL-V11-R2.json)  
**Desktop & Host Launch Script:** [Start-Foundry-FDR11-RC.ps1](../Start-Foundry-FDR11-RC.ps1)

---

## 1. Isolated R2 Paths (Zero Production Collision)

- **Foundry R2 source & lab:** `C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v02`
- **Desktop R2 source:** `C:\code land\orraenix-r11-fdr11-v02-rc`
- **Foundry R2 binaries:** `C:\foundry-fdr11-v02-target\release\{foundry-host-v11.exe, foundry-lab11.exe}`
- **Desktop R2 binary:** `C:\foundry-fdr11-v02-desktop-target\release\phoenix-library-shell.exe`
- **Disposable runtime state:** `C:\foundry-fdr11-v02-state` (`tokens/*.token`, `warm-snapshot-v11.json`, `event-journal-v11.sqlite`, `semantic-pending-v11.sqlite`, `vector-cache-v11.sqlite`)
- **Live production binaries (untouched):** `C:\phoenix-bin\phoenix-r08-v2-engine`, `D:\orraenix-workbench-r02`, `D:\orraenix-hall-v01`, `D:\orraenix-hall-sync-v01`
- **Frozen v01 RC (untouched):** `C:\foundry-fdr11-target\release\foundry-host-v11.exe`, `C:\foundry-fdr11-desktop-target\release\phoenix-library-shell.exe`

---

## 2. Launching the Isolated R2 Stack for Visual GUI Inspection / 24h Soak

```powershell
# Launch shared resident host (--watch + live 768-dim GPU Jina + CSPRNG bearer tokens) + R2 Desktop Shell
& "C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v02\Start-Foundry-FDR11-RC.ps1"

# Or host-only (for unattended 24h soak & external MCP checks):
& "C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v02\Start-Foundry-FDR11-RC.ps1" -HostOnly
```

Verify shared host PID across 66-tool MCP RC against the same resident host:

```powershell
python -I -B "C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v02\workbench-rc\workbench_fdr11_rc.py" `
  --mode tunnel-equivalent `
  --endpoint "C:\foundry-fdr11-v02-state\foundry-endpoint.json"
```

---

## 3. Clean Shutdown & State Recovery

1. **Graceful shutdown:** Send `{"tool": "__shutdown", "args": {}}` using the `desktop-owner.token` bearer secret (restricted principals are denied).
2. **Corrupt / stale cache recovery:** Delete `warm-snapshot-v11.json` and `warm-pharos-v11.json` inside `$StateDir` while leaving `vector-cache-v11.sqlite` (to keep cached TQ4 vectors) — or remove `$StateDir` completely for a clean cold rebuild (`~8.1 s` Tier 2 cold rebuild, `~1.33 s` subsequent warm reopen).
3. **Unattended semantic queue recovery:** `foundry-host-v11.exe --serve` automatically runs `start_recovery_worker(120)` and drains `semantic-pending-v11.sqlite` cleanly whenever the 768-dim Jina named pipe returns online.

---

## 4. Rollback to Frozen FDR-10 (Rehearsed & Verified)

1. Terminate `foundry-host-v11.exe` cleanly (`__shutdown` or process exit).
2. Confirm live `D:\orraenix-workbench-r02\serve-workbench-tunnel.py` `verify_pins()` passes.
3. Launch prior `C:\foundry-fdr10-target\release\foundry-host.exe` using `FOUNDRY_FDR10_STATE_DIR` and `--serve` (`ROLLBACK-REHEARSAL-V11-R2.json`: `executed: true`, `rollback_launch_verified: true`, `rollback_source_query_verified: true`, `rollback_denied_principal_verified: true`).
4. Never share `--state-dir` across R2 (`fdr11-v02`) and FDR-10 (`fdr10`).
