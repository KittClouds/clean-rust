[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $Stage,
    [Parameter(Mandatory)][string] $SmokeReceipt
)
$ErrorActionPreference = 'Stop'
$smoke = Get-Content -LiteralPath $SmokeReceipt -Raw | ConvertFrom-Json
if ($smoke.status -ne 'passed') { throw 'A passed R06 bridge smoke is required.' }
if ($smoke.bridge_sha256 -ne (Get-FileHash -LiteralPath (Join-Path $Stage 'phoenix-analysis-bridge.exe')).Hash -or
    $smoke.assets_sha256 -ne (Get-FileHash -LiteralPath (Join-Path $Stage 'FREEZE-01-SMALL-HYBRID-ARMD\assets.json')).Hash) {
    throw 'The tested bridge and asset manifest must match the cutover stage.'
}
$oldStage = 'C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r05'
$root = 'C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05'
$workspace = Join-Path $root 'workspace-v1.json'
$oldExe = Join-Path $oldStage 'phoenix-shell.exe'
$newExe = Join-Path $Stage 'phoenix-shell.exe'
$before = @(Get-CimInstance Win32_Process -Filter "Name='phoenix-shell.exe'")
$target = @($before | Where-Object {
    $_.ExecutablePath -eq $oldExe -and $_.CommandLine -like "*$workspace*"
})
if ($target.Count -ne 1) { throw 'Expected exactly one running R05 Library workspace.' }
$oldApp = Get-Process -Id $target[0].ProcessId
$fallback = Join-Path $root 'Launch-Phoenix-Library-Integrated.ps1'
$launcher = Join-Path $Stage 'Launch-Phoenix-Library-R06.ps1'
$backup = Join-Path 'C:\phoenix-data\r06-rollback' ([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ'))
$closed = $false
try {
    if (!$oldApp.CloseMainWindow() -or !$oldApp.WaitForExit(20000)) {
        throw 'R05 did not close normally. The cutover needs its workspace writer to exit.'
    }
    $closed = $true
    New-Item -ItemType Directory -Path $backup | Out-Null
    robocopy.exe $root $backup /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "R05 backup failed with robocopy code $LASTEXITCODE" }
    $critical = @('workspace-v1.json','entity-registry-v1.json','phoenix-workspace-identity-v1.json')
    $beforeHash = [ordered]@{}
    foreach ($name in $critical) {
        $hash = (Get-FileHash -LiteralPath (Join-Path $root $name)).Hash.ToLowerInvariant()
        if ((Get-FileHash -LiteralPath (Join-Path $backup $name)).Hash -ne $hash) {
            throw "R05 backup identity differs for $name"
        }
        $beforeHash[$name] = $hash
    }
    $launch = & $launcher | ConvertFrom-Json
    $after = @(Get-CimInstance Win32_Process -Filter "Name='phoenix-shell.exe'")
    $otherPids = @($before | Where-Object {$_.ProcessId -ne $oldApp.Id} | ForEach-Object ProcessId)
    $afterPids = @($after | ForEach-Object ProcessId)
    $otherLost = @($otherPids | Where-Object {$_ -notin $afterPids})
    if ($otherLost.Count -ne 0) { throw 'A separate Phoenix process exited during cutover.' }
    $afterHash = [ordered]@{}
    foreach ($name in $critical) {
        $afterHash[$name] = (Get-FileHash -LiteralPath (Join-Path $root $name)).Hash.ToLowerInvariant()
    }
    [pscustomobject]@{
        status='succeeded'
        previous_pid=$oldApp.Id
        other_phoenix_pids=$otherPids
        pre_cutover_backup=$backup
        rollback_launcher=$fallback
        before_workspace_sha256=$beforeHash
        after_workspace_sha256=$afterHash
        launch=$launch
    } | ConvertTo-Json -Depth 8
} catch {
    if ($closed) {
        $candidate = Get-CimInstance Win32_Process -Filter "Name='phoenix-shell.exe'" |
            Where-Object {$_.ExecutablePath -eq $newExe -and $_.CommandLine -like "*$workspace*"}
        if ($candidate) {
            $process = Get-Process -Id $candidate.ProcessId -ErrorAction SilentlyContinue
            if ($process -and $process.CloseMainWindow()) { $null = $process.WaitForExit(10000) }
        }
        $writer = Get-CimInstance Win32_Process -Filter "Name='phoenix-shell.exe'" |
            Where-Object {$_.CommandLine -like "*$workspace*"}
        if (!$writer) { & $fallback | Write-Host }
    }
    throw
}
