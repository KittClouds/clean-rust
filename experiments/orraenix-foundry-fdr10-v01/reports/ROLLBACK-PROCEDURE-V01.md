# FDR-10 · Rehearsed Rollback Procedure (`ROLLBACK-PROCEDURE-V01`)

**Campaign:** `orraenix-foundry-fdr10-v01`  
**Preserved Live Targets:**
- Desktop: `C:\phoenix-bin\phoenix-r08-v2-engine\phoenix-library-shell.exe` (unmodified)
- Desktop source worktree: `C:\Users\shuga\.codex\worktrees\phoenix-r08\orraenix-r01` (unmodified)
- Workbench R02 & Tunnel: `D:\orraenix-workbench-r02` (SHA pins unmodified)
- Hall v01 / Sync v01: `D:\orraenix-hall-v01`, `D:\orraenix-hall-sync-v01` (unmodified)

## 1. Rollback Steps (Zero-Risk During Candidate Testing)

Because FDR-10 executes entirely inside isolated candidate directories (`C:\foundry-fdr10-target`, `C:\foundry-fdr10-desktop-target`, `C:\foundry-fdr10-state`, `C:\code land\orraenix-r10-fdr10-rc`), rolling back requires zero changes to any live store or binary:

1. **Stop isolated candidate processes cleanly:**
   ```powershell
   Get-Process foundry-host -ErrorAction SilentlyContinue | Stop-Process -Force
   Get-Process phoenix-library-shell -ErrorAction SilentlyContinue |
     Where-Object { $_.Path -like "C:\foundry-fdr10-desktop-target\*" } |
     Stop-Process -Force
   ```
2. **Clear temporary candidate endpoint/state lock:**
   ```powershell
   Remove-Item "C:\foundry-fdr10-state\foundry-endpoint.json" -ErrorAction SilentlyContinue
   ```
3. **Verify preserved live desktop & Workbench SHA pins:**
   - Live R08 PID (`35476`) continues serving `C:\phoenix-bin\phoenix-r08-v2-engine\phoenix-library-shell.exe` untouched.
   - Re-verify `D:\orraenix-workbench-r02` SHA-256 pins (`verify_pins()` in `serve-workbench-tunnel.py`) to confirm 0 altered bytes.
4. **Restore prior MCP client pointer (if bound in FDR-11 staging):** Point MCP client config back to `python -I -B "D:\orraenix-workbench-r02\workbench.py" "D:\orraenix-workbench-r02\orraenix-workspace.exe" "D:\orraenix-workbench-r02\website-agent.json"`.

## 2. Dry-Run Rollback Rehearsal Log

We verify live R08 process preservation, `D:\orraenix-workbench-r02\website-agent.json` & `workbench.py` SHA-256 pin invariance, and candidate cleanup after stopping test `foundry-host.exe` processes (`receipts/ROLLBACK-REHEARSAL-V01.json`).
