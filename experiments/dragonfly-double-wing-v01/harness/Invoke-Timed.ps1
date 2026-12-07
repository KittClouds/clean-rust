<#
.SYNOPSIS
  DW-02 budget runner (Amendment A1, section 6). Runs one process under an explicit deadline, times it with a
  monotonic Stopwatch, and appends one record to the budget ledger. Every DW-02 timed process goes through here,
  including builds, failed attempts and probes. No automatic extension: the deadline is the smaller of the
  requested limit and the remaining budget, and a process past it is killed and recorded as such.
.EXAMPLE
  ./Invoke-Timed.ps1 -Step c3-w0w2-25k -LimitSeconds 60 -Exe target/release/dw_bench.exe -ArgList @('25000','W0,W2',...)
#>
param(
    [Parameter(Mandatory)] [string] $Step,
    [Parameter(Mandatory)] [double] $LimitSeconds,
    [Parameter(Mandatory)] [string] $Exe,
    [string[]] $ArgList = @(),
    [string] $WorkingDirectory = $PSScriptRoot,
    [string] $LogPath = ''
)

$ErrorActionPreference = 'Stop'
$BudgetSeconds = 300.0
$campaign = Split-Path $PSScriptRoot -Parent
$ledger = Join-Path $campaign 'receipts\dw02\DW02-BUDGET-LEDGER.jsonl'
New-Item -ItemType Directory -Force (Split-Path $ledger) | Out-Null

$spent = 0.0
if (Test-Path $ledger) {
    foreach ($line in Get-Content $ledger) {
        if ($line.Trim()) { $spent += [double]((ConvertFrom-Json $line).elapsed_seconds) }
    }
}
$remaining = $BudgetSeconds - $spent
if ($remaining -le 0) {
    Write-Error "DW-02 budget exhausted: spent $spent of $BudgetSeconds s. Nothing run."
    exit 3
}
$deadline = [Math]::Min($LimitSeconds, $remaining)

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Exe
$psi.Arguments = ($ArgList | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
$psi.WorkingDirectory = $WorkingDirectory
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true

$startedUtc = [DateTime]::UtcNow.ToString('o')
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$proc = [System.Diagnostics.Process]::Start($psi)
$outTask = $proc.StandardOutput.ReadToEndAsync()
$errTask = $proc.StandardError.ReadToEndAsync()
$finished = $proc.WaitForExit([int]([Math]::Ceiling($deadline * 1000)))
if (-not $finished) {
    try { $proc.Kill($true) } catch { try { $proc.Kill() } catch {} }
    $proc.WaitForExit()
}
$sw.Stop()
$stdout = $outTask.Result
$stderr = $errTask.Result
$exitCode = if ($finished) { $proc.ExitCode } else { $null }
$outcome = if (-not $finished) { 'deadline_killed' } elseif ($exitCode -eq 0) { 'succeeded' } else { 'failed' }

if ($LogPath) {
    "## $Step  $startedUtc  outcome=$outcome exit=$exitCode elapsed=$($sw.Elapsed.TotalSeconds)`n## stdout`n$stdout`n## stderr`n$stderr" |
        Out-File -FilePath $LogPath -Encoding utf8
}

$record = [ordered]@{
    step              = $Step
    started_utc       = $startedUtc
    exe               = (Split-Path $Exe -Leaf)
    args              = $ArgList
    deadline_seconds  = $deadline
    elapsed_seconds   = [Math]::Round($sw.Elapsed.TotalSeconds, 3)
    outcome           = $outcome
    exit_code         = $exitCode
    spent_before      = [Math]::Round($spent, 3)
    spent_after       = [Math]::Round($spent + $sw.Elapsed.TotalSeconds, 3)
    budget_seconds    = $BudgetSeconds
    clock             = 'System.Diagnostics.Stopwatch (monotonic)'
}
($record | ConvertTo-Json -Compress -Depth 4) | Add-Content -Path $ledger -Encoding utf8
Write-Output $stdout
if ($stderr) { Write-Output ($stderr -split "`n" | Select-Object -Last 15) }
Write-Output "[$Step] outcome=$outcome elapsed=$($record.elapsed_seconds)s spent=$($record.spent_after)/$BudgetSeconds s"
if ($outcome -ne 'succeeded') { exit 1 }
