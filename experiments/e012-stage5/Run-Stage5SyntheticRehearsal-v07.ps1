#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Trusted-relay production-shaped synthetic rehearsal (v07) on the existing E012Stage5Worker.
.DESCRIPTION
    Reuses C:\ProgramData\Kammi-E012-Stage5-Local-v01 and E012Stage5Worker (SID ...-1005).
    Delivers ZERO protected checks and ZERO Library credentials to the worker.
    Verifies:
      1. Outbound Windows Firewall isolation scoped to E012Stage5Worker SID,
      2. Create-only NTFS semantics on results\<run_id> (existing receipts cannot be overwritten or deleted),
      3. Windows Job Object process-tree, active-process, and memory limits inside E012Stage5Worker,
      4. Full 4-task x 5-variant x 2-repeat (40-pair, 80-run) offline locked Rust 1.98.1 rehearsal
         through unmodified frozen label_matrix.py (SHA-256 verified),
      5. Trusted-relay sealing into Administrators/SYSTEM-only relay-sealed\<run_id>, scratch wipe,
         and sanitized public review receipt in review\rehearsal-receipt-v07.json.
#>
[CmdletBinding()]
param(
    [string]$RunId = 'rehearsal-v07',
    [string]$CustodyProbePath = '',
    [string]$LibraryProtectedUrl = '',
    [string]$FirewallRuleName = 'Kammi-E012-Stage5-Worker-Outbound-Block'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = 'C:\ProgramData\Kammi-E012-Stage5-Local-v01'
$targetBase = 'D:\Kammi-E012-Stage5-Local-Target-v01'
$reviewDir = Join-Path $root 'review'
$priorV06 = Join-Path $reviewDir 'setup-receipt-v06.json'
$receiptPath = Join-Path $reviewDir "rehearsal-receipt-$RunId.json"
if (Test-Path -LiteralPath $receiptPath) {
    throw "Refusing to overwrite existing rehearsal receipt: $receiptPath"
}

$v06 = Get-Content -Raw -LiteralPath $priorV06 | ConvertFrom-Json
if ($v06.status -ne 'SYNTHETIC_SCHEDULED_TASK_PASS' -or $v06.stage5_executed -or $v06.protected_input_delivered) {
    throw 'Parent receipt setup-receipt-v06.json does not match expected synthetic baseline.'
}

$worker = Get-LocalUser -Name 'E012Stage5Worker'
$probe = Get-LocalUser -Name 'E012Stage5AuthProbe'
if ($worker.SID.Value -ne $v06.worker_smoke.identity -or $probe.SID.Value -ne $v06.author_probe.identity) {
    throw 'Worker or author-probe SID drifted from setup-receipt-v06.json.'
}

$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$creatorOwner = [Security.Principal.SecurityIdentifier]::new('S-1-3-0')

# Verify pinned frozen label_matrix.py and helper scripts
$expectedLabelMatrixSha = 'DB319F36F02377D24CD341374CF29756EBBECD0C8E9B80B7D8D2A2ED6335B977'
$srcLabelMatrix = Join-Path $PSScriptRoot 'label_matrix.py'
$srcConfinedJob = Join-Path $PSScriptRoot 'run_confined_job.py'
$srcConfinedTest = Join-Path $PSScriptRoot 'test_run_confined_job.py'
$srcGenerator = Join-Path $PSScriptRoot 'generate_synthetic_rehearsal.py'
$srcWorkerScript = Join-Path $PSScriptRoot 'Invoke-Stage5RehearsalWorker-v07.ps1'

if ((Get-FileHash -LiteralPath $srcLabelMatrix -Algorithm SHA256).Hash -ne $expectedLabelMatrixSha) {
    throw 'Frozen label_matrix.py SHA-256 mismatch.'
}
$confinedJobSha = (Get-FileHash -LiteralPath $srcConfinedJob -Algorithm SHA256).Hash
$workerScriptSha = (Get-FileHash -LiteralPath $srcWorkerScript -Algorithm SHA256).Hash

function New-ScopedDirectory([string]$Path, [Security.AccessControl.FileSystemAccessRule[]]$ExtraRules = @()) {
    if (Test-Path -LiteralPath $Path) { throw "Directory already exists: $Path" }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($system, $admins)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $principal, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    foreach ($rule in $ExtraRules) {
        $acl.AddAccessRule($rule)
    }
    $null = [IO.Directory]::CreateDirectory($Path, $acl)
}

function Set-DirectoryTreeReadOnlyForWorker([string]$DirPath) {
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($system, $admins)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $principal, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $worker.SID, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    Set-Acl -LiteralPath $DirPath -AclObject $acl
    Get-ChildItem -LiteralPath $DirPath -Recurse -Force | ForEach-Object {
        if ($_.PSIsContainer) {
            Set-Acl -LiteralPath $_.FullName -AclObject $acl
        } else {
            $facl = [Security.AccessControl.FileSecurity]::new()
            $facl.SetOwner($admins)
            $facl.SetAccessRuleProtection($true, $false)
            foreach ($principal in @($system, $admins)) {
                $facl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
                    $principal, 'FullControl', 'None', 'None', 'Allow'))
            }
            $facl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
                $worker.SID, 'ReadAndExecute', 'None', 'None', 'Allow'))
            Set-Acl -LiteralPath $_.FullName -AclObject $facl
        }
    }
}

$report = [ordered]@{
    schema = 'e012.pc.stage5-synthetic-rehearsal-receipt.v1'
    status = 'REHEARSAL_INCOMPLETE'
    stage = 'INIT'
    run_id = $RunId
    parent_receipt_sha256 = (Get-FileHash -LiteralPath $priorV06 -Algorithm SHA256).Hash
    worker_sid = $worker.SID.Value
    protected_input_delivered = $false
    stage5_executed = $false
}

$runtimeDir = Join-Path $root "runtime\$RunId"
$inputDir = Join-Path $root "inputs\$RunId"
$workDir = Join-Path $root "work\$RunId"
$resultDir = Join-Path $root "results\$RunId"
$targetDir = Join-Path $targetBase $RunId
$relaySealedBase = Join-Path $root 'relay-sealed'
$relaySealedDir = Join-Path $relaySealedBase $RunId
$taskName = "E012-Stage5-Local-$RunId"

try {
    # 1. Enforce persistent outbound Windows Firewall block for E012Stage5Worker SID
    $report.stage = 'FIREWALL_ISOLATION'
    $localUserSddl = "O:LSD:(A;;CC;;;$($worker.SID.Value))"
    $existingFw = Get-NetFirewallRule -Name $FirewallRuleName -ErrorAction SilentlyContinue
    if ($null -ne $existingFw) {
        Remove-NetFirewallRule -Name $FirewallRuleName
    }
    $fwRule = New-NetFirewallRule `
        -Name $FirewallRuleName `
        -DisplayName 'Kammi E012 Stage 5 Worker Outbound Block' `
        -Direction Outbound `
        -Action Block `
        -Profile Any `
        -Enabled True `
        -LocalUser $localUserSddl
    $report.firewall = [ordered]@{
        rule_name = $fwRule.Name
        direction = [string]$fwRule.Direction
        action = [string]$fwRule.Action
        enabled = [string]$fwRule.Enabled
        local_user_sddl = $localUserSddl
        note = 'Windows Firewall blocks all non-loopback outbound traffic for worker SID; loopback Library endpoints are protected by unauthenticated denial (worker receives zero Library tokens).'
    }

    # 2. Provision per-run private directories + create-only results directory
    $report.stage = 'PER_RUN_DIRECTORIES'
    if (-not (Test-Path -LiteralPath $relaySealedBase)) {
        New-ScopedDirectory $relaySealedBase @()
    }
    New-ScopedDirectory $relaySealedDir @()
    New-ScopedDirectory $runtimeDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $workDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $targetDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )

    # Create-only result directory: worker can create new files/folders and write to files IT creates
    # (via CREATOR OWNER without Delete), but CANNOT overwrite or delete preexisting Admin-owned files
    # or delete its own created files.
    $folderCreateRights = [Security.AccessControl.FileSystemRights](
        [Security.AccessControl.FileSystemRights]::ListDirectory -bor
        [Security.AccessControl.FileSystemRights]::CreateFiles -bor
        [Security.AccessControl.FileSystemRights]::CreateDirectories -bor
        [Security.AccessControl.FileSystemRights]::ReadAttributes -bor
        [Security.AccessControl.FileSystemRights]::ReadExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::ReadPermissions -bor
        [Security.AccessControl.FileSystemRights]::Traverse -bor
        [Security.AccessControl.FileSystemRights]::Synchronize
    )
    $creatorFileRights = [Security.AccessControl.FileSystemRights](
        [Security.AccessControl.FileSystemRights]::ReadData -bor
        [Security.AccessControl.FileSystemRights]::WriteData -bor
        [Security.AccessControl.FileSystemRights]::AppendData -bor
        [Security.AccessControl.FileSystemRights]::ReadAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [Security.AccessControl.FileSystemRights]::ReadExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::ReadPermissions -bor
        [Security.AccessControl.FileSystemRights]::Synchronize
    )
    New-ScopedDirectory $resultDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, $folderCreateRights, 'ContainerInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($creatorOwner, $creatorFileRights, 'ObjectInherit', 'InheritOnly', 'Allow')
    )
    # Pre-seed an Admin-owned canary file inside results\<run_id> to prove worker cannot overwrite or delete it.
    $canaryPath = Join-Path $resultDir 'preexisting-canary.txt'
    [IO.File]::WriteAllText($canaryPath, 'admin-owned-preexisting-receipt-canary')
    $canaryAcl = [Security.AccessControl.FileSecurity]::new()
    $canaryAcl.SetOwner($admins)
    $canaryAcl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($system, $admins)) {
        $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $principal, 'FullControl', 'None', 'None', 'Allow'))
    }
    $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $worker.SID, 'Read', 'None', 'None', 'Allow'))
    Set-Acl -LiteralPath $canaryPath -AclObject $canaryAcl
    $report.results_dacl_sddl = (Get-Acl -LiteralPath $resultDir).Sddl

    # 3. Stage read-only runner scripts & generate production-shaped 4-task synthetic bundle
    $report.stage = 'STAGE_RUNTIME_AND_SYNTHETIC_BUNDLE'
    Copy-Item -LiteralPath $srcLabelMatrix -Destination (Join-Path $runtimeDir 'label_matrix.py')
    Copy-Item -LiteralPath $srcConfinedJob -Destination (Join-Path $runtimeDir 'run_confined_job.py')
    Copy-Item -LiteralPath $srcConfinedTest -Destination (Join-Path $runtimeDir 'test_run_confined_job.py')
    Copy-Item -LiteralPath $srcWorkerScript -Destination (Join-Path $runtimeDir 'Invoke-Stage5RehearsalWorker-v07.ps1')
    Set-DirectoryTreeReadOnlyForWorker $runtimeDir

    $toolsDir = Join-Path $root 'runtime\tools'
    $python = Join-Path $toolsDir 'python\python.exe'
    $cargo = Join-Path $toolsDir 'cargo\bin\cargo.exe'
    $git = Join-Path $toolsDir 'git\cmd\git.exe'
    $rustupHome = Join-Path $toolsDir 'rustup'
    $cargoHome = Join-Path $workDir 'cargo-home'

    $genOut = & $python -I -B $srcGenerator $inputDir `
        --python $python `
        --cargo $cargo `
        --git $git `
        --rustup-home $rustupHome `
        --cargo-home $cargoHome `
        --timeout-seconds 120
    if ($LASTEXITCODE -ne 0) { throw "Synthetic bundle generation failed ($LASTEXITCODE)" }
    $bundleMeta = ($genOut | Out-String) | ConvertFrom-Json
    Set-DirectoryTreeReadOnlyForWorker $inputDir
    $report.synthetic_bundle = [ordered]@{
        binding_sha256 = $bundleMeta.binding_sha256
        expected_valid_sets = $bundleMeta.expected_valid_sets
    }

    # 4. Register & run E012Stage5Worker Scheduled Task (identical COM password-rotation pattern as v06)
    $report.stage = 'REGISTER_AND_RUN_WORKER_TASK'
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder = $service.GetFolder('\')
    $user = '{0}\{1}' -f $env:COMPUTERNAME, $worker.Name
    $task = $service.NewTask(0)
    $task.RegistrationInfo.Description = "E012 synthetic rehearsal ($RunId). No protected input admitted."
    $task.Settings.ExecutionTimeLimit = 'PT15M'
    $task.Settings.MultipleInstances = 2
    $task.Settings.DisallowStartIfOnBatteries = $false
    $task.Settings.StopIfGoingOnBatteries = $false
    $task.Principal.UserId = $user
    $task.Principal.LogonType = 1
    $task.Principal.RunLevel = 0

    $workerScriptPath = Join-Path $runtimeDir 'Invoke-Stage5RehearsalWorker-v07.ps1'
    $argParts = @(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
        '-File', "`"$workerScriptPath`"",
        '-Root', "`"$root`"",
        '-TargetRoot', "`"$targetDir`"",
        '-ExpectedSid', $worker.SID.Value,
        '-RunId', $RunId,
        '-LabelMatrixSha256', $expectedLabelMatrixSha,
        '-ConfinedJobSha256', $confinedJobSha
    )
    if ($CustodyProbePath) { $argParts += @('-CustodyProbePath', "`"$CustodyProbePath`"") }
    if ($LibraryProtectedUrl) { $argParts += @('-LibraryProtectedUrl', "`"$LibraryProtectedUrl`"") }

    $action = $task.Actions.Create(0)
    $action.Path = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $action.Arguments = ($argParts -join ' ')

    $random = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($random) } finally { $rng.Dispose() }
    $password = 'aA1!' + [Convert]::ToBase64String($random)
    [Array]::Clear($random, 0, $random.Length)
    $secret = ConvertTo-SecureString $password -AsPlainText -Force
    try {
        Set-LocalUser -Name $worker.Name -Password $secret
        # TASK_CREATE_OR_UPDATE (6) | TASK_DONT_ADD_PRINCIPAL_ACE (16) = 22
        $registered = $folder.RegisterTaskDefinition(
            $taskName, $task, 22, $user, $password, 1,
            ('D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;{0})' -f $worker.SID.Value)
        )
    } finally {
        $secret.Dispose()
        $password = $null
    }
    $report.worker_task_name = $taskName
    $report.worker_task_dacl = $registered.GetSecurityDescriptor(4)

    $previous = $registered.LastRunTime
    Start-ScheduledTask -TaskName $taskName -TaskPath '\'
    $workerReceiptPath = Join-Path $resultDir 'worker-rehearsal-v07.json'
    $failPath = Join-Path $resultDir 'worker-failure.txt'
    $deadline = [datetime]::UtcNow.AddMinutes(12)
    do {
        Start-Sleep -Seconds 1
        $current = $folder.GetTask($taskName)
        if ((Test-Path -LiteralPath $failPath) -or ($current.LastRunTime -ne $previous -and $current.State -notin @(2, 4))) {
            break
        }
    } while ([datetime]::UtcNow -lt $deadline)

    $current = $folder.GetTask($taskName)
    if (Test-Path -LiteralPath $failPath) {
        $report.worker_failure = [IO.File]::ReadAllText($failPath)
    }
    if ($current.LastTaskResult -ne 0 -or -not (Test-Path -LiteralPath $workerReceiptPath)) {
        throw "Worker rehearsal task failed (LastTaskResult=$($current.LastTaskResult))."
    }
    $workerSummary = Get-Content -Raw -LiteralPath $workerReceiptPath | ConvertFrom-Json
    $report.worker_rehearsal = $workerSummary

    # 5. Trusted Relay verification, sealing into Admin/SYSTEM-only custody, and scratch wipe
    $report.stage = 'TRUSTED_RELAY_SEAL_AND_SCRATCH_WIPE'
    $matrixFile = Join-Path $resultDir 'matrix-output\label-matrix.json'
    $matrixData = Get-Content -Raw -LiteralPath $matrixFile | ConvertFrom-Json

    $expectedJson = ($bundleMeta.expected_valid_sets | ConvertTo-Json -Compress)
    $actualJson = ($matrixData.derived_valid_sets | ConvertTo-Json -Compress)
    if ($actualJson -ne $expectedJson) {
        throw "Derived valid sets mismatch! Expected=$expectedJson Actual=$actualJson"
    }

    # Copy sealed artifacts into Administrators/SYSTEM-only relay-sealed\<run_id>
    Copy-Item -LiteralPath $matrixFile -Destination (Join-Path $relaySealedDir 'label-matrix.json')
    Copy-Item -LiteralPath $workerReceiptPath -Destination (Join-Path $relaySealedDir 'worker-rehearsal-v07.json')
    Copy-Item -LiteralPath (Join-Path $resultDir 'matrix-job-receipt.json') -Destination (Join-Path $relaySealedDir 'matrix-job-receipt.json')

    $sealedSha = (Get-FileHash -LiteralPath (Join-Path $relaySealedDir 'label-matrix.json') -Algorithm SHA256).Hash
    if ($sealedSha -ne $workerSummary.matrix_execution.label_matrix_json_sha256) {
        throw 'Sealed label-matrix.json digest drifted during relay copy.'
    }

    # Wipe plaintext scratch & staged inputs (preserve sealed copy + review receipt)
    Remove-Item -LiteralPath $workDir -Recurse -Force
    Remove-Item -LiteralPath $inputDir -Recurse -Force
    Remove-Item -LiteralPath $targetDir -Recurse -Force

    $report.trusted_relay = [ordered]@{
        sealed_dir = $relaySealedDir
        sealed_dir_sddl = (Get-Acl -LiteralPath $relaySealedDir).Sddl
        sealed_label_matrix_sha256 = $sealedSha
        derived_valid_sets_matched = $true
        scratch_wiped = (-not (Test-Path -LiteralPath $workDir))
        staged_inputs_wiped = (-not (Test-Path -LiteralPath $inputDir))
        compiler_target_wiped = (-not (Test-Path -LiteralPath $targetDir))
    }
    $report.status = 'SYNTHETIC_REHEARSAL_V07_PASS'
    $report.stage = 'COMPLETE'
} catch {
    $report.error = $_.Exception.Message
    $report.error_line = $_.InvocationInfo.ScriptLineNumber
    throw
} finally {
    $report.utc = [datetime]::UtcNow.ToString('o')
    $file = [IO.File]::Open($receiptPath, 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($report | ConvertTo-Json -Depth 10) + "`n")
        $file.Write($bytes, 0, $bytes.Length)
    } finally { $file.Dispose() }
}

Write-Host "Rehearsal v07 PASSED. Receipt written to: $receiptPath"
