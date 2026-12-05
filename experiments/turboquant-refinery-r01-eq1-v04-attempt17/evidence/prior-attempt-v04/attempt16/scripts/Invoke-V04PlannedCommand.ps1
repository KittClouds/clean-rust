param(
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath,
    [Parameter(Mandatory=$true)][string]$FreezeReceiptPath,
    [Parameter(Mandatory=$true)][string]$CommandId
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Write-NewJson([string]$Path,$Value) {
    if (Test-Path -LiteralPath $Path) { throw "Refusing to overwrite command receipt: $Path" }
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $Value -Depth 24) + "`n")
    $stream = [IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}

$started = [DateTime]::UtcNow
$manifestPath = [IO.Path]::GetFullPath($FreezeManifestPath)
$receiptPath = [IO.Path]::GetFullPath($FreezeReceiptPath)
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
$freezeAHash = Get-Sha256 $manifestPath
$seal = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable
if ([string]$seal.freeze_manifest_sha256 -cne $freezeAHash -or [string]$seal.status -cne 'SEALED') { throw 'Freeze A receipt does not seal the supplied manifest.' }
if ([string]$manifest.schema -cne 'tq-eq1-freeze-a/v1' -or [string]$manifest.attempt_id -cne 'tq-r01-eq1-v04-attempt16' -or [string]$manifest.status -cne 'FROZEN_BEFORE_BUILD_AND_MEASUREMENTS') { throw 'Freeze A identity/status mismatch; no command may launch.' }
$expectedRoot=[IO.Path]::GetFullPath('C:\code land\clean-rust\experiments\turboquant-refinery-r01-eq1-v04-attempt16')
if ([IO.Path]::GetFullPath([string]$manifest.experiment_root) -cne $expectedRoot) { throw 'Freeze A experiment root mismatch; no command may launch.' }
$planMatches = @($manifest.execution.commands | Where-Object { [string]$_.command_id -ceq $CommandId })
if ($planMatches.Count -ne 1) { throw "Frozen command plan is missing or ambiguous: $CommandId" }
$plan = $planMatches[0]
$root = [IO.Path]::GetFullPath([string]$manifest.experiment_root)
$issuancePath=Join-Path $expectedRoot 'evidence\owner-go-issuance-v04.txt'
if ([string]$manifest.authority_issuance_record_sha256 -cne [string]$manifest.parent_bindings.owner_go_issuance_sha256 -or !(Test-Path -LiteralPath $issuancePath -PathType Leaf) -or (Get-Sha256 $issuancePath) -cne [string]$manifest.authority_issuance_record_sha256) { throw 'Direct Owner GO issuance record is absent or not bound by Freeze A.' }
if ($CommandId -cne 'guard-probe-v10') {
    $guardPlan = @($manifest.execution.commands | Where-Object { [string]$_.command_id -ceq 'guard-probe-v10' })
    if ($guardPlan.Count -ne 1) { throw 'Frozen plan lacks its required pre-Cargo guard probe.' }
    $guardReceiptPath = [IO.Path]::GetFullPath((Join-Path $root ([string]$guardPlan[0].command_receipt_path).Replace('/',[IO.Path]::DirectorySeparatorChar)))
    if (!(Test-Path -LiteralPath $guardReceiptPath -PathType Leaf)) { throw 'Pre-Cargo guard probe must pass before any other planned command is allowed.' }
    $guardReceipt = Get-Content -LiteralPath $guardReceiptPath -Raw | ConvertFrom-Json -AsHashtable
    if ([string]$guardReceipt.status -cne 'PASS') { throw 'Pre-Cargo guard probe did not pass; all other planned commands remain closed.' }
}
$wrapper = Join-Path $root 'scripts\Invoke-WithFrozenReadGuard-v04.ps1'
$checker = Join-Path $root 'scripts\Test-FrozenInventory-v04.ps1'
$self = [IO.Path]::GetFullPath($MyInvocation.MyCommand.Path)
foreach ($path in @($self,$wrapper,$checker)) {
    $bound = @($manifest.files | Where-Object { [string]::Equals([IO.Path]::GetFullPath([string]$_.full_path),$path,[StringComparison]::OrdinalIgnoreCase) })
    if ($bound.Count -ne 1 -or (Get-Sha256 $path) -cne [string]$bound[0].sha256) { throw "V04 command machinery does not match Freeze A: $path" }
}
$toolchainPath = Join-Path $root 'evidence\toolchain-manifest-v04.json'
$toolchain = Get-Content -LiteralPath $toolchainPath -Raw | ConvertFrom-Json -AsHashtable
$pwshTool = @($toolchain.tools | Where-Object { [string]$_.name -ceq 'pwsh' })
if ($pwshTool.Count -ne 1 -or (Get-Sha256 ([string]$pwshTool[0].path)) -cne [string]$pwshTool[0].sha256) { throw 'Frozen PowerShell launcher does not match the toolchain manifest.' }
$pwsh = [string]$pwshTool[0].path
$stdoutPath = [IO.Path]::GetFullPath((Join-Path $root ([string]$plan.stdout_path).Replace('/',[IO.Path]::DirectorySeparatorChar)))
$stderrPath = [IO.Path]::GetFullPath((Join-Path $root ([string]$plan.stderr_path).Replace('/',[IO.Path]::DirectorySeparatorChar)))
$commandReceiptPath = [IO.Path]::GetFullPath((Join-Path $root ([string]$plan.command_receipt_path).Replace('/',[IO.Path]::DirectorySeparatorChar)))
if (Test-Path -LiteralPath $commandReceiptPath) { throw "Command attempt already has a receipt: $commandReceiptPath" }
$argumentsJson = ConvertTo-Json -InputObject @($plan.arguments) -Compress
$wrapperOutput = $null
$wrapperText = $null
$wrapperExit = 125
$wrapperResult = $null
$failure = $null
try {
    $wrapperOutput = & $pwsh -NoLogo -NoProfile -NonInteractive -File $wrapper `
        -CommandId $CommandId `
        -FreezeManifestPath $manifestPath `
        -FreezeReceiptPath $receiptPath `
        -InventoryCheckerPath $checker `
        -ExecutablePath ([string]$plan.executable) `
        -WorkingDirectory ([string]$plan.working_directory) `
        -StdoutPath $stdoutPath `
        -StderrPath $stderrPath `
        -ArgumentsJson $argumentsJson
    $wrapperExit = $LASTEXITCODE
    $wrapperText = ($wrapperOutput -join "`n")
    if ($wrapperText) { $wrapperResult = $wrapperText | ConvertFrom-Json -AsHashtable }
    if ($wrapperExit -ne 0 -or $null -eq $wrapperResult -or [string]$wrapperResult.status -cne 'PASS') {
        $failure = "Guarded command failed. wrapper_exit=$wrapperExit; wrapper_status=$([string]$wrapperResult.status)"
    }
} catch {
    $failure = $_.Exception.Message
}
$payload = [System.Collections.Generic.List[object]]::new()
foreach ($relative in $plan.payload_output_paths) {
    $path = [IO.Path]::GetFullPath((Join-Path $root ([string]$relative).Replace('/',[IO.Path]::DirectorySeparatorChar)))
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $item = Get-Item -LiteralPath $path
        $payload.Add([ordered]@{path=[string]$relative;bytes=[int64]$item.Length;sha256=(Get-Sha256 $path)})
    }
}
$status = if ($null -eq $failure) { 'PASS' } else { 'FAIL' }
$commandReceipt = [ordered]@{
    schema='tq-eq1-command-execution-receipt/v1';identity="tq-r01-eq1-v04-attempt16-$CommandId";command_id=$CommandId;status=$status
    started_utc=$started.ToString('yyyy-MM-ddTHH:mm:ss.fffZ');finished_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    freeze_a_manifest_sha256=$freezeAHash;freeze_a_receipt_sha256=(Get-Sha256 $receiptPath)
    executable=[string]$plan.executable;working_directory=[string]$plan.working_directory;arguments=@($plan.arguments)
    wrapper_script_sha256=(Get-Sha256 $wrapper);inventory_checker_sha256=(Get-Sha256 $checker)
    wrapper_exit_code=$wrapperExit;wrapper_result=$wrapperResult;failure=$failure
    stdout=[ordered]@{path=[string]$plan.stdout_path;exists=(Test-Path -LiteralPath $stdoutPath -PathType Leaf);sha256=$(if(Test-Path -LiteralPath $stdoutPath -PathType Leaf){Get-Sha256 $stdoutPath}else{$null})}
    stderr=[ordered]@{path=[string]$plan.stderr_path;exists=(Test-Path -LiteralPath $stderrPath -PathType Leaf);sha256=$(if(Test-Path -LiteralPath $stderrPath -PathType Leaf){Get-Sha256 $stderrPath}else{$null})}
    payload=@($payload.ToArray())
}
Write-NewJson $commandReceiptPath $commandReceipt
Write-Output (ConvertTo-Json -InputObject ([ordered]@{command_id=$CommandId;status=$status;receipt=$commandReceiptPath;failure=$failure}) -Compress)
if ($status -ne 'PASS') { exit 125 }
exit 0
