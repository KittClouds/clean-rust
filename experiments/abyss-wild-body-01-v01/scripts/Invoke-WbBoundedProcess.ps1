param(
    [Parameter(Mandatory=$true)][string]$Executable,
    [Parameter(Mandatory=$true)][string[]]$Arguments,
    [Parameter(Mandatory=$true)][string]$Attempt,
    [string[]]$FamilyNames=@('cargo','rustc','link','lld-link','cl'),
    [int]$LimitMiB=1024,
    [int]$WallLimitSeconds=900,
    [int]$SampleMilliseconds=250
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$results = Join-Path $root 'results'
$stdout = Join-Path $results ($Attempt + '.stdout.txt')
$stderr = Join-Path $results ($Attempt + '.stderr.txt')
$receipt = Join-Path $results ($Attempt + '.resource.json')
$started = [DateTimeOffset]::Now
$proc = Start-Process -FilePath $Executable -ArgumentList $Arguments -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr
$limitBytes = [int64]$LimitMiB * 1MB
$familyIds = @{}
$peak = 0L; $samples = 0; $killedMemory = $false; $killedWall = $false; $peakObservedCpu100ns = 0L
while ($true) {
    $proc.Refresh()
    if ($proc.HasExited) { break }
    $family = @(Get-Process -Name $FamilyNames -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $started.LocalDateTime.AddSeconds(-1) })
    foreach ($child in $family) { $familyIds[[int]$child.Id] = $true }
    $rss = ($family | Measure-Object -Property WorkingSet64 -Sum).Sum
    if ($null -eq $rss) { $rss = 0 }
    $cpu = ($family | ForEach-Object { [int64]($_.CPU * 10000000) } | Measure-Object -Sum).Sum
    if ($null -eq $cpu) { $cpu = 0 }
    $samples++; $peak = [Math]::Max($peak, [int64]$rss); $peakObservedCpu100ns = [Math]::Max($peakObservedCpu100ns, [int64]$cpu)
    if ([int64]$rss -gt $limitBytes) { $killedMemory = $true }
    if (([DateTimeOffset]::Now - $started).TotalSeconds -gt $WallLimitSeconds) { $killedWall = $true }
    if ($killedMemory -or $killedWall) {
        foreach ($childPid in @($familyIds.Keys | Where-Object { $_ -ne $proc.Id })) { Stop-Process -Id $childPid -Force -ErrorAction SilentlyContinue }
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        break
    }
    Start-Sleep -Milliseconds $SampleMilliseconds
}
$proc.Refresh(); $code = if ($proc.HasExited) { $proc.ExitCode } else { 997 }
$r = [ordered]@{
    schema='abyss.wild_body.bounded_process_receipt.v3'; attempt=$Attempt; executable=$Executable; arguments=$Arguments
    started_at=$started.ToString('o'); finished_at=[DateTimeOffset]::Now.ToString('o'); wall_limit_seconds=$WallLimitSeconds
    sample_interval_ms=$SampleMilliseconds; peak_sampled_named_process_family_working_set_bytes=$peak; named_process_family_samples=$samples
    peak_observed_process_family_cpu_100ns=$peakObservedCpu100ns; cpu_measurement='sampled Get-Process totals for configured process names; short-lived children and unrelated helper processes may be missed'
    memory_limit_bytes=$limitBytes; sampled_memory_kill=$killedMemory; wall_timeout_kill=$killedWall
    root_exit_code=$code; hard_os_memory_cap=$false; hard_os_cpu_quota=$false; memory_scope=('new processes matching configured names [' + ($FamilyNames -join ',') + '] observed since launch; not a complete OS process tree'); stdout=$stdout; stderr=$stderr
}
$r | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $receipt -Encoding utf8
$r | ConvertTo-Json -Depth 5
if ($killedMemory) { exit 97 }; if ($killedWall) { exit 98 }; exit $code
