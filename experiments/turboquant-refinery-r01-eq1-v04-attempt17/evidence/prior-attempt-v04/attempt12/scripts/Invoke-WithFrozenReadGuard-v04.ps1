param(
    [Parameter(Mandatory=$true)][string]$CommandId,
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath,
    [Parameter(Mandatory=$true)][string]$FreezeReceiptPath,
    [Parameter(Mandatory=$true)][string]$InventoryCheckerPath,
    [Parameter(Mandatory=$true)][string]$ExecutablePath,
    [Parameter(Mandatory=$true)][string]$WorkingDirectory,
    [Parameter(Mandatory=$true)][string]$StdoutPath,
    [Parameter(Mandatory=$true)][string]$StderrPath,
    [Parameter(Mandatory=$true)][string]$ArgumentsJson
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-Hash([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-BytesHash([byte[]]$Bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { ([Convert]::ToHexString($sha.ComputeHash($Bytes))).ToLowerInvariant() }
    finally { $sha.Dispose() }
}

$manifestPath = [System.IO.Path]::GetFullPath($FreezeManifestPath)
$receiptPath = [System.IO.Path]::GetFullPath($FreezeReceiptPath)
if (!(Test-Path -LiteralPath $manifestPath -PathType Leaf) -or !(Test-Path -LiteralPath $receiptPath -PathType Leaf)) { throw 'Sealed manifest and receipt are required before protected process launch.' }
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
if ([string]$manifest.schema -ceq 'tq-eq1-freeze-a/v1') {
    $expectedRoot=[IO.Path]::GetFullPath('C:\code land\clean-rust\experiments\turboquant-refinery-r01-eq1-v04-attempt12')
    if ([string]$manifest.attempt_id -cne 'tq-r01-eq1-v04-attempt12' -or [string]$manifest.status -cne 'FROZEN_BEFORE_BUILD_AND_MEASUREMENTS' -or [IO.Path]::GetFullPath([string]$manifest.experiment_root) -cne $expectedRoot) { throw 'A12 Freeze A identity/status/root mismatch.' }
    if ([string]$manifest.authority_issuance_record_sha256 -cne [string]$manifest.parent_bindings.owner_go_issuance_sha256) { throw 'Freeze A lacks consistent direct Owner GO issuance bindings.' }
    $issuancePath=Join-Path $expectedRoot 'evidence\owner-go-issuance-v04.txt'
    $issuanceRecord=@($manifest.files | Where-Object { [string]::Equals([IO.Path]::GetFullPath([string]$_.full_path),$issuancePath,[StringComparison]::OrdinalIgnoreCase) })
    if ($issuanceRecord.Count -ne 1 -or (Get-Hash $issuancePath) -cne [string]$manifest.authority_issuance_record_sha256 -or (Get-Hash $issuancePath) -cne [string]$issuanceRecord[0].sha256) { throw 'Direct Owner GO issuance record is absent or differs from Freeze A.' }
} elseif ([string]$manifest.schema -ceq 'tq-eq1-synthetic-guard-freeze/v1') {
    if ([string]$manifest.identity -cne 'guard-wrapper-a12-r1' -or $CommandId -cne 'guard-probe-a12-r1') { throw 'Synthetic freeze is authorized only for the A12 guard qualification probe.' }
} else { throw 'Unknown freeze schema; refusing protected process launch.' }
$arguments = @(ConvertFrom-Json -InputObject $ArgumentsJson)
$experimentRoot = [System.IO.Path]::GetFullPath([string]$manifest.experiment_root).TrimEnd('\')
$toolchainPath = Join-Path $experimentRoot 'evidence\toolchain-manifest-v04.json'
if (!(Test-Path -LiteralPath $toolchainPath -PathType Leaf) -or (Get-Hash $toolchainPath) -cne [string]$manifest.parent_bindings.toolchain_manifest_sha256) {
    throw 'Toolchain/environment manifest is absent or differs from Freeze A.'
}
$toolchain = Get-Content -LiteralPath $toolchainPath -Raw | ConvertFrom-Json -AsHashtable
$pwshTool = @($toolchain.tools | Where-Object { [string]$_.name -ceq 'pwsh' })
if ($pwshTool.Count -ne 1) { throw 'Frozen pinned PowerShell identity is missing or ambiguous.' }
$currentPowerShellPath = [System.IO.Path]::GetFullPath((Get-Process -Id $PID -ErrorAction Stop).Path)
if ($currentPowerShellPath -cne [System.IO.Path]::GetFullPath([string]$pwshTool[0].path)) {
    throw "Frozen guard must execute in the pinned PowerShell process. Current: $currentPowerShellPath; expected: $([string]$pwshTool[0].path)"
}
foreach ($name in $toolchain.environment_inputs.Keys) {
    $expected = $toolchain.environment_inputs[$name]
    $current = [Environment]::GetEnvironmentVariable([string]$name,'Process')
    if (!$expected.present) {
        if ($null -ne $current) { throw "Frozen environment variable was absent at Freeze A but is now set: $name" }
        continue
    }
    if ($null -eq $current -or $current.Length -ne [int]$expected.length -or (Get-BytesHash ([System.Text.Encoding]::UTF8.GetBytes($current))) -cne [string]$expected.sha256) {
        throw "Frozen build/runtime environment variable changed after Freeze A: $name"
    }
}
$commandMatches = @($manifest.execution.commands | Where-Object { [string]$_.command_id -ceq $CommandId })
if ($commandMatches.Count -ne 1) { throw "Frozen command plan is missing or ambiguous: $CommandId" }
$commandPlan = $commandMatches[0]
function Resolve-ExperimentPath([string]$RelativePath) {
    [System.IO.Path]::GetFullPath((Join-Path $experimentRoot $RelativePath.Replace('/',[System.IO.Path]::DirectorySeparatorChar)))
}
function Same-Path([string]$Left,[string]$Right) {
    [string]::Equals([System.IO.Path]::GetFullPath($Left),[System.IO.Path]::GetFullPath($Right),[System.StringComparison]::OrdinalIgnoreCase)
}
if (!(Same-Path $ExecutablePath ([string]$commandPlan.executable)) -or !(Same-Path $WorkingDirectory ([string]$commandPlan.working_directory))) {
    throw "Executable or working directory differs from frozen command plan: $CommandId"
}
$plannedArguments = @($commandPlan.arguments)
if ($arguments.Count -ne $plannedArguments.Count) { throw "Argument count differs from frozen command plan: $CommandId" }
for ($i=0; $i -lt $arguments.Count; $i++) { if ([string]$arguments[$i] -cne [string]$plannedArguments[$i]) { throw "Argument $i differs from frozen command plan: $CommandId" } }
if (!(Same-Path $StdoutPath (Resolve-ExperimentPath ([string]$commandPlan.stdout_path))) -or !(Same-Path $StderrPath (Resolve-ExperimentPath ([string]$commandPlan.stderr_path)))) {
    throw "Log path differs from frozen command plan: $CommandId"
}
$allowedOutputs = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($relative in $manifest.execution.allowed_new_outputs) { [void]$allowedOutputs.Add((Resolve-ExperimentPath ([string]$relative))) }
$plannedOutputs = @($commandPlan.stdout_path,$commandPlan.stderr_path,$commandPlan.command_receipt_path)+@($commandPlan.payload_output_paths)
foreach ($relative in $plannedOutputs) {
    $path = Resolve-ExperimentPath ([string]$relative)
    if (!$allowedOutputs.Contains($path)) { throw "Frozen command output is not allowlisted: $relative" }
    if (Test-Path -LiteralPath $path) { throw "Refusing to overwrite planned output: $path" }
}
$executableFullPath = [System.IO.Path]::GetFullPath($ExecutablePath)
$boundExecutable = $false
$freezeBReceiptPath = $null
$freezeBManifestPath = $null
$freezeBManifestHash = $null
$freezeBReceiptHash = $null
$expectedExecutableHash = $null
foreach ($entry in $manifest.files) {
    if (Same-Path $executableFullPath ([string]$entry.full_path)) {
        if (!(Test-Path -LiteralPath $executableFullPath -PathType Leaf) -or (Get-Item -LiteralPath $executableFullPath).Length -ne [int64]$entry.bytes -or (Get-Hash $executableFullPath) -ne [string]$entry.sha256) { throw "Frozen executable input changed: $executableFullPath" }
        $boundExecutable = $true
        break
    }
}
if (!$boundExecutable) {
    $freezeBReceiptPath = Join-Path $experimentRoot 'evidence\freeze-b-v04-receipt.json'
    if (!(Test-Path -LiteralPath $freezeBReceiptPath -PathType Leaf)) { throw "Executable is not a Freeze A input and Freeze B receipt is absent: $executableFullPath" }
    $freezeB = Get-Content -LiteralPath $freezeBReceiptPath -Raw | ConvertFrom-Json -AsHashtable
    if ([string]$freezeB.status -cne 'SEALED' -or [string]$freezeB.freeze_a_manifest_sha256 -cne (Get-Hash $manifestPath)) { throw 'Freeze B receipt is unsealed or does not bind the current Freeze A manifest.' }
    $freezeBManifestPath = [System.IO.Path]::GetFullPath([string]$freezeB.freeze_b_manifest_path)
    $freezeBManifestHash = [string]$freezeB.freeze_b_manifest_sha256
    $freezeBReceiptHash = Get-Hash $freezeBReceiptPath
    if (!(Test-Path -LiteralPath $freezeBManifestPath -PathType Leaf) -or (Get-Hash $freezeBManifestPath) -ne $freezeBManifestHash) { throw 'Freeze B manifest is absent or its hash differs from the receipt.' }
    $freezeBManifest = Get-Content -LiteralPath $freezeBManifestPath -Raw | ConvertFrom-Json -AsHashtable
    if ([string]$freezeBManifest.freeze_a_manifest_sha256 -cne (Get-Hash $manifestPath)) { throw 'Freeze B manifest does not bind the current Freeze A manifest.' }
    $binding = @($freezeB.executables | Where-Object { Same-Path ([string]$_.path) $executableFullPath })
    if ($binding.Count -ne 1 -or (Get-Hash $executableFullPath) -ne [string]$binding[0].sha256 -or (Get-Item -LiteralPath $executableFullPath).Length -ne [int64]$binding[0].bytes) { throw "Archived executable does not match Freeze B: $executableFullPath" }
    $expectedExecutableHash = [string]$binding[0].sha256
}
$authorizedTarget = [System.IO.Path]::GetFullPath('D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt12\target').TrimEnd('\')
$declaredTarget = [System.IO.Path]::GetFullPath([string]$manifest.execution.target_directory).TrimEnd('\')
if (![string]::Equals($authorizedTarget,$declaredTarget,[System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing protected command outside the authorized D: target: $declaredTarget"
}
if (!(Test-Path -LiteralPath $declaredTarget -PathType Container)) { throw "Authorized Cargo target is absent: $declaredTarget" }
$handles = [System.Collections.Generic.List[System.IO.FileStream]]::new()
$proofHandles = [System.Collections.Generic.List[System.IO.FileStream]]::new()
$stdout = $null
$stderr = $null
$process = $null
$exitCode = 125
$minimumFreeD = [int64]::MaxValue
$minimumFreeRam = [int64]::MaxValue
$guardError = $null
$lastMemoryCheck = [DateTime]::MinValue

try {
    if (!(Test-Path -LiteralPath $receiptPath -PathType Leaf)) { throw "Freeze receipt is absent: $receiptPath" }
    $freezeHash = Get-Hash $manifestPath
    $freezeReceipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable
    if ([string]$freezeReceipt.status -cne 'SEALED' -or [string]$freezeReceipt.freeze_manifest_sha256 -cne $freezeHash) { throw 'Freeze receipt is absent, unsealed, or does not bind the supplied freeze manifest.' }
    $proofHandles.Add([System.IO.File]::Open($manifestPath,[System.IO.FileMode]::Open,[System.IO.FileAccess]::Read,[System.IO.FileShare]::Read))
    $proofHandles.Add([System.IO.File]::Open($receiptPath,[System.IO.FileMode]::Open,[System.IO.FileAccess]::Read,[System.IO.FileShare]::Read))
    if ($freezeBReceiptPath) {
        $proofHandles.Add([System.IO.File]::Open($freezeBManifestPath,[System.IO.FileMode]::Open,[System.IO.FileAccess]::Read,[System.IO.FileShare]::Read))
        $proofHandles.Add([System.IO.File]::Open($freezeBReceiptPath,[System.IO.FileMode]::Open,[System.IO.FileAccess]::Read,[System.IO.FileShare]::Read))
        if ((Get-Hash $freezeBManifestPath) -ne $freezeBManifestHash -or (Get-Hash $freezeBReceiptPath) -ne $freezeBReceiptHash -or (Get-Hash $executableFullPath) -ne $expectedExecutableHash) { throw 'Freeze B binding changed while acquiring its read guard.' }
        $handles.Add([System.IO.File]::Open($executableFullPath,[System.IO.FileMode]::Open,[System.IO.FileAccess]::Read,[System.IO.FileShare]::Read))
    }
    if ((Get-Hash $manifestPath) -ne $freezeHash) { throw 'Freeze manifest changed while acquiring its read guard.' }
    if ($manifest.execution.drive_guard.enabled) {
        $drive = [string]$manifest.execution.drive_guard.letter
        $available = [int64](Get-Volume -DriveLetter $drive).SizeRemaining
        if ($available -lt [int64]$manifest.execution.drive_guard.minimum_start_bytes) {
            throw "Refusing protected command: $drive`: free space below the frozen start floor."
        }
        $minimumFreeD = $available
    }
    if ($manifest.execution.memory_guard.enabled) {
        $os = Get-CimInstance Win32_OperatingSystem
        $availableRam = [int64]$os.FreePhysicalMemory * 1024
        if ($availableRam -lt [int64]$manifest.execution.memory_guard.stop_bytes) {
            throw 'Refusing protected command: available physical memory is below the frozen stop threshold.'
        }
        $minimumFreeRam = $availableRam
    }
    foreach ($entry in $manifest.files) {
        $path = [System.IO.Path]::GetFullPath([string]$entry.full_path)
        if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Frozen input is absent: $path" }
        $item = Get-Item -LiteralPath $path
        if ([int64]$item.Length -ne [int64]$entry.bytes -or (Get-Hash $path) -ne [string]$entry.sha256) {
            throw "Frozen input hash mismatch before launch: $path"
        }
        $handles.Add([System.IO.File]::Open($path,[System.IO.FileMode]::Open,[System.IO.FileAccess]::Read,[System.IO.FileShare]::Read))
    }

    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = [System.IO.Path]::GetFullPath($ExecutablePath)
    $psi.WorkingDirectory = [System.IO.Path]::GetFullPath($WorkingDirectory)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    foreach ($argument in $arguments) { [void]$psi.ArgumentList.Add([string]$argument) }
    $psi.Environment.Clear()
    foreach ($name in $toolchain.environment_inputs.Keys) {
        if ($toolchain.environment_inputs[$name].present) {
            $psi.Environment[[string]$name] = [Environment]::GetEnvironmentVariable([string]$name,'Process')
        }
    }
    $psi.Environment['CARGO_TARGET_DIR'] = [string]$manifest.execution.target_directory
    $psi.Environment['CARGO_BUILD_JOBS'] = '1'
    $psi.Environment['CARGO_INCREMENTAL'] = '0'
    $psi.Environment['CARGO_NET_OFFLINE'] = 'true'
    foreach ($name in $manifest.execution.environment.Keys) {
        $psi.Environment[[string]$name] = [string]$manifest.execution.environment[$name]
    }

    $stdout = [System.IO.File]::Open([System.IO.Path]::GetFullPath($StdoutPath),[System.IO.FileMode]::CreateNew,[System.IO.FileAccess]::Write,[System.IO.FileShare]::Read)
    $stderr = [System.IO.File]::Open([System.IO.Path]::GetFullPath($StderrPath),[System.IO.FileMode]::CreateNew,[System.IO.FileAccess]::Write,[System.IO.FileShare]::Read)
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $psi
    if (!$process.Start()) { throw 'Protected child process did not start.' }
    $outCopy = $process.StandardOutput.BaseStream.CopyToAsync($stdout)
    $errCopy = $process.StandardError.BaseStream.CopyToAsync($stderr)
    while (!$process.WaitForExit(250)) {
        if ($manifest.execution.drive_guard.enabled) {
            $free = [int64](Get-Volume -DriveLetter ([string]$manifest.execution.drive_guard.letter)).SizeRemaining
            if ($free -lt $minimumFreeD) { $minimumFreeD = $free }
            if ($free -lt [int64]$manifest.execution.drive_guard.minimum_run_bytes) {
                & taskkill.exe /PID $process.Id /T /F | Out-Null
                $process.WaitForExit()
                $guardError = 'D-drive free-space run floor crossed; protected process tree terminated.'
                break
            }
        }
        if ($manifest.execution.memory_guard.enabled -and ([DateTime]::UtcNow - $lastMemoryCheck).TotalSeconds -ge 2) {
            $lastMemoryCheck = [DateTime]::UtcNow
            $os = Get-CimInstance Win32_OperatingSystem
            $freeRam = [int64]$os.FreePhysicalMemory * 1024
            if ($freeRam -lt $minimumFreeRam) { $minimumFreeRam = $freeRam }
            if ($freeRam -lt [int64]$manifest.execution.memory_guard.stop_bytes) {
                & taskkill.exe /PID $process.Id /T /F | Out-Null
                $process.WaitForExit()
                $guardError = 'Available physical memory fell below the frozen stop threshold; protected process tree terminated.'
                break
            }
        }
    }
    [void]$outCopy.GetAwaiter().GetResult()
    [void]$errCopy.GetAwaiter().GetResult()
    if ($null -eq $guardError) { $exitCode = $process.ExitCode }
} catch {
    $guardError = $_.Exception.Message
    $exitCode = 125
} finally {
    if ($process -and !$process.HasExited) {
        & taskkill.exe /PID $process.Id /T /F | Out-Null
        $process.WaitForExit()
    }
    if ($stdout) { $stdout.Flush(); $stdout.Dispose() }
    if ($stderr) { $stderr.Flush(); $stderr.Dispose() }
    for ($i = $handles.Count - 1; $i -ge 0; $i--) { $handles[$i].Dispose() }
    for ($i = $proofHandles.Count - 1; $i -ge 0; $i--) { $proofHandles[$i].Dispose() }
}

$inventoryOutput = & $InventoryCheckerPath -FreezeManifestPath $manifestPath 2>&1
$inventoryObject = (($inventoryOutput | Out-String).Trim() | ConvertFrom-Json)
$inventoryStatus = if ($inventoryObject.status -eq 'PASS') { 0 } else { 2 }
$result = [ordered]@{
    status = if ($exitCode -eq 0 -and $inventoryStatus -eq 0 -and $null -eq $guardError) { 'PASS' } else { 'FAIL' }
    command_id = $CommandId
    child_exit_code = $exitCode
    guard_error = $guardError
    minimum_free_d_bytes = if ($minimumFreeD -eq [int64]::MaxValue) { $null } else { $minimumFreeD }
    minimum_free_physical_memory_bytes = if ($minimumFreeRam -eq [int64]::MaxValue) { $null } else { $minimumFreeRam }
    post_inventory_exit_code = $inventoryStatus
    inventory = $inventoryObject
}
$result | ConvertTo-Json -Depth 10
if ($result.status -ne 'PASS') { exit 125 }
exit 0
