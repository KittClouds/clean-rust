#Requires -Version 5.1
<#
.SYNOPSIS
Measures Live Library cost at real Library scale without touching the permanent gateway.

.DESCRIPTION
Starts a separate gateway (default 127.0.0.1:4197) on the default lab roots with a throwaway data
directory, no V3 bridge and no hybrid runtime. Measures:
  - cold full index into an empty catalog (startup reconcile),
  - steady-state reconcile (everything unchanged),
  - real-tree watcher event rate while idle,
  - process working set and CPU.
Source files are only read (exactly as the permanent gateway's startup index does). The scratch
catalog is deleted afterwards. Tokens generated into the scratch data dir are read into memory
only, never printed.
#>
[CmdletBinding()]
param(
    [string] $GatewayExe = 'D:\cargo-targets\kammi-live-library-v01\release\kammi-link-gateway.exe',
    [Parameter(Mandatory = $true)][string] $ScratchDir,
    [int] $Port = 4197,
    [int] $IdleSeconds = 120,
    [Parameter(Mandatory = $true)][string] $OutJson
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue) { throw "port $Port in use" }
if (Test-Path -LiteralPath $OutJson) { throw "output exists (create-new only): $OutJson" }
$data = Join-Path $ScratchDir 'scale-data'
if (Test-Path -LiteralPath $data) { throw "scratch data dir exists: $data" }
New-Item -ItemType Directory -Force -Path $data | Out-Null
$base = "http://127.0.0.1:$Port"
$gwArgs = @('--bind', "127.0.0.1:$Port", '--data-dir', "`"$data`"", '--public-origin', $base, '--no-v3-bridge',
          '--log-file', "`"$(Join-Path $ScratchDir 'scale-gateway.log')`"")
$samples = New-Object System.Collections.Generic.List[object]
$t0 = Get-Date
$p = Start-Process -FilePath $GatewayExe -ArgumentList $gwArgs -PassThru -WindowStyle Hidden
try {
    $tok = $null
    for ($i = 0; $i -lt 200 -and -not $tok; $i++) {
        Start-Sleep -Milliseconds 150
        $f = Join-Path $data 'secrets\library_admin.token'
        if (Test-Path $f) { try { if ((Invoke-RestMethod "$base/health" -TimeoutSec 2).status -eq 'ok') { $tok = (Get-Content $f -Raw).Trim() } } catch {} }
    }
    if (-not $tok) { throw 'scale gateway did not start' }
    $hdr = @{ Authorization = "Bearer $tok" }
    function Get-St { Invoke-RestMethod "$base/admin/library/live/status" -Headers $hdr -TimeoutSec 30 }
    function Add-Sample { $pp = Get-Process -Id $p.Id -ErrorAction SilentlyContinue; if ($pp) { $samples.Add([pscustomobject]@{ t = (Get-Date); ws = $pp.WorkingSet64; cpu = $pp.TotalProcessorTime.TotalMilliseconds }) } }

    # cold full index
    do { Start-Sleep -Milliseconds 500; Add-Sample; $st = Get-St } while ($st.reconcile.counters.runs -lt 1)
    $cold = $st.reconcile.counters
    $coldWall = ((Get-Date) - $t0).TotalMilliseconds
    $peakCold = ($samples | Measure-Object ws -Maximum).Maximum

    # steady-state reconcile
    $runs = $st.reconcile.counters.runs
    Invoke-RestMethod "$base/admin/library/live/reconcile" -Method Post -Headers $hdr -ContentType 'application/json' -Body '{"reason":"scale_steady_state"}' | Out-Null
    do { Start-Sleep -Milliseconds 250; Add-Sample; $st = Get-St } while ($st.reconcile.counters.runs -le $runs)
    $steady = $st.reconcile.counters

    # idle window on the real tree
    $raw0 = $st.watcher.raw_events; $acc0 = $st.watcher.accepted_paths; $filt0 = $st.watcher.filtered_paths
    $i0 = $samples.Count
    $idleStart = Get-Date
    while (((Get-Date) - $idleStart).TotalSeconds -lt $IdleSeconds) { Start-Sleep -Seconds 1; Add-Sample }
    $st = Get-St
    $idle = $samples | Select-Object -Skip $i0
    $cpuIdle = ($idle[-1].cpu - $idle[0].cpu)
    $spanIdle = ($idle[-1].t - $idle[0].t).TotalMilliseconds
    $res = [ordered]@{
        schema = 'kammi-live-library.scale-measurement/v1'
        utc = [DateTime]::UtcNow.ToString('o')
        gateway_sha256 = (Get-FileHash -LiteralPath $GatewayExe -Algorithm SHA256).Hash.ToLowerInvariant()
        roots = @($st.watcher.targets | ForEach-Object { [ordered]@{ label = $_.label; recursive = $_.recursive; active = $_.active } })
        cold_full_index = [ordered]@{ indexed_files = $st.library.indexed_files; indexed_bytes = $st.library.indexed_bytes; reconcile_wall_ms = $cold.last_ms; start_to_indexed_ms = [int]$coldWall; peak_working_set_mb = [math]::Round($peakCold / 1MB, 1) }
        steady_state_reconcile = [ordered]@{ wall_ms = $steady.last_ms; corrections = $steady.last_corrections }
        idle_window = [ordered]@{
            seconds = $IdleSeconds
            watcher_raw_events = $st.watcher.raw_events - $raw0
            accepted_paths = $st.watcher.accepted_paths - $acc0
            filtered_paths = $st.watcher.filtered_paths - $filt0
            lexical_batches = $st.lexical.batches
            cpu_percent_of_one_core = [math]::Round(100 * $cpuIdle / [math]::Max(1, $spanIdle), 3)
            mean_working_set_mb = [math]::Round((($idle | Measure-Object ws -Average).Average) / 1MB, 1)
            peak_working_set_mb = [math]::Round((($idle | Measure-Object ws -Maximum).Maximum) / 1MB, 1)
        }
        self_reported = $st.resources
        note = 'Read-only scale run on the default lab roots with a throwaway catalog; permanent gateway untouched.'
    }
    $res | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 -LiteralPath $OutJson
    $res | ConvertTo-Json -Depth 6
} finally {
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force; $p.WaitForExit(10000) | Out-Null }
    Start-Sleep -Milliseconds 500
    if ((Get-Item -LiteralPath $data).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'scratch data dir is a reparse point; not deleting' }
    Remove-Item -LiteralPath $data -Recurse -Force
}
