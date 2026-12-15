# Kammi V3 Phase 1 Trust-Boundary Token Split Package (`token-split-v01`)

**Zero Rust changes.** Does not modify frozen `kammid.exe` (`15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554`) or `program-infrastructure/kammi-v3/`.

## What It Does
1. Backs up `C:\ProgramData\KammiV3\server\tokens.json` and `C:\ProgramData\KammiV3\Run-KammiV3.ps1` to `C:\ProgramData\KammiV3\backups\token-split-<UTC>\`.
2. Splits secrets strictly along role boundaries:
   - `C:\ProgramData\KammiV3\server\custody.token` -> `SYSTEM:F`, `Administrators:F`, `KammiV3Worker:R` (**no** access for `shuga`).
   - `C:\ProgramData\KammiV3\server\reader.token` -> `SYSTEM:F`, `Administrators:F`, `KammiV3Worker:R` (preserving gateway read isolation).
   - `C:\ProgramData\KammiV3\server\worker.token` & `%LOCALAPPDATA%\KammiV3\worker.token` -> readable by `shuga` (`Worker` role only: `research`/`agent` `Proposed` nodes, links, supersession, pain signals, checkpoints).
3. Updates `Run-KammiV3.ps1` to read the split token files and removes monolithic `tokens.json` (reversible via `-Rollback`).

## Execution Steps (Owner)

### Preview safely (`-WhatIf`) in Admin PowerShell:
```powershell
.\Split-KammiV3TrustBoundaryTokens-v01.ps1 -WhatIf
```

### Apply in Admin PowerShell:
```powershell
.\Split-KammiV3TrustBoundaryTokens-v01.ps1
Stop-ScheduledTask -TaskName KammiV3LocalGraphDaemon
while (Get-CimInstance Win32_Process -Filter "Name='kammid.exe'" -ErrorAction SilentlyContinue) { Start-Sleep -Milliseconds 250 }
Start-ScheduledTask -TaskName KammiV3LocalGraphDaemon
Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5
```

### Verify as normal non-admin user (`shuga`):
```powershell
.\Test-KammiV3TokenSplit-v01.ps1
```

### Rollback (Admin PowerShell, if needed):
```powershell
.\Split-KammiV3TrustBoundaryTokens-v01.ps1 -Rollback
Stop-ScheduledTask -TaskName KammiV3LocalGraphDaemon
while (Get-CimInstance Win32_Process -Filter "Name='kammid.exe'" -ErrorAction SilentlyContinue) { Start-Sleep -Milliseconds 250 }
Start-ScheduledTask -TaskName KammiV3LocalGraphDaemon
Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5
```

## Client Configuration (`Worker` Session, Zero Admin Scripts)
Note that frozen `kammi_mcp_stdio.exe` reads `KAMMI_V3_TOKEN` (not `KAMMI_V3_WORKER_TOKEN`), while Streamable HTTP accepts `Authorization: Bearer <token>`:

- **Antigravity / Codex stdio wrapper:** set `KAMMI_V3_ADDR=http://127.0.0.1:4193/mcp` and `KAMMI_V3_TOKEN` to the string inside `%LOCALAPPDATA%\KammiV3\worker.token` (or pass it per-session in wrapper PowerShell: `$env:KAMMI_V3_TOKEN = (Get-Content "$env:LOCALAPPDATA\KammiV3\worker.token" -Raw).Trim()`).
- **Direct HTTP PowerShell client:** send `Authorization: Bearer $((Get-Content "$env:LOCALAPPDATA\KammiV3\worker.token" -Raw).Trim())` to `http://127.0.0.1:4193/mcp`.
