#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string] $CloudflaredExe,
    [Parameter(Mandatory = $true)][string] $ExpectedSha256,
    [Parameter(Mandatory = $true)][string] $TunnelId,
    [Parameter(Mandatory = $true)][string] $TokenFile
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $CloudflaredExe -PathType Leaf)) { throw "Pinned cloudflared executable missing: $CloudflaredExe" }
if (-not (Test-Path -LiteralPath $TokenFile -PathType Leaf)) { throw "Tunnel token file missing: $TokenFile" }
$actual = (Get-FileHash -LiteralPath $CloudflaredExe -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actual -cne $ExpectedSha256.ToLowerInvariant()) { throw 'Pinned cloudflared hash mismatch; refusing to start.' }
$sig = Get-AuthenticodeSignature -FilePath $CloudflaredExe
if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch '(?i)Cloudflare') { throw 'Pinned cloudflared signature is not valid for Cloudflare.' }

# A logon trigger can overlap an already-running manual tunnel. Reuse that connection.
$escapedTunnel = [regex]::Escape($TunnelId)
$existing = @(Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -match $escapedTunnel -and $_.CommandLine -match '(?i)tunnel\s+run' })
$logDir = Join-Path $env:LOCALAPPDATA 'KammiLinkV01\private-logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$events = Join-Path $logDir 'cloudflared-task-runner.log'
if ((Test-Path -LiteralPath $events -PathType Leaf) -and (Get-Item -LiteralPath $events).Length -gt 256KB) {
    Move-Item -LiteralPath $events -Destination "$events.1" -Force
}
function Write-Event([string]$Message) { Add-Content -LiteralPath $events -Value ("{0:o} {1}" -f [DateTime]::UtcNow, $Message) }
$stdout = Join-Path $logDir 'cloudflared.stdout.log'
$stderr = Join-Path $logDir 'cloudflared.stderr.log'
foreach ($path in @($stdout, $stderr)) {
    if ((Test-Path -LiteralPath $path -PathType Leaf) -and (Get-Item -LiteralPath $path).Length -gt 2MB) {
        $archive = "$path.1"
        Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
        Move-Item -LiteralPath $path -Destination $archive
    }
}
$child = $null
if ($existing.Count -gt 0) {
    if ($existing.Count -gt 1) { Write-Event "multiple matching tunnel processes=$($existing.Count); refusing to choose"; exit 1 }
    $pidExisting = [int]$existing[0].ProcessId
    $exeExisting = [string]$existing[0].ExecutablePath
    $existingHash = if (Test-Path -LiteralPath $exeExisting -PathType Leaf) { (Get-FileHash -LiteralPath $exeExisting -Algorithm SHA256).Hash.ToLowerInvariant() } else { '' }
    if ($existingHash -cne $ExpectedSha256.ToLowerInvariant()) {
        Write-Event "different tunnel binary already owns tunnel id; pid=$pidExisting hash=$existingHash; no duplicate launched"
        exit 1
    }
    $child = Get-Process -Id $pidExisting
    Write-Event "supervising existing tunnel pid=$pidExisting sha256=$existingHash"
} else {
    $cloudflaredArgs = @('--no-autoupdate', 'tunnel', 'run', '--token-file', "`"$TokenFile`"", $TunnelId)
    $child = Start-Process -FilePath $CloudflaredExe -ArgumentList $cloudflaredArgs -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    Write-Event "started pinned tunnel pid=$($child.Id) sha256=$actual"
}
$child.WaitForExit()
$child.Refresh()
$exitCode = $null
try { $exitCode = $child.ExitCode } catch {}
if ($null -eq $exitCode) {
    Write-Event "unexpected tunnel exit pid=$($child.Id) exit-code-unavailable; reporting failure for Task Scheduler recovery"
    exit 1
}
$exitCode = [int]$exitCode
Write-Event "unexpected tunnel exit pid=$($child.Id) code=$exitCode; reporting failure for Task Scheduler recovery"
if ($exitCode -eq 0) { exit 1 }
exit $exitCode
