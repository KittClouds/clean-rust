[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$AccountName = 'KammiV3ReaderGateway'
$ExpectedAccountSid = 'S-1-5-21-1437352242-3184704396-2143392977-1014'
$MainTaskName = 'KammiV3ReaderGateway-Synthetic-v01'
$DiagnosticTaskName = 'KammiV3ReaderGateway-Startup-Diag-v02'
$InstallRoot = 'C:\Program Files\KammiV3ReaderGateway-v01'
$StateRoot = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$BinaryPath = Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe'
$ConfigPath = Join-Path $StateRoot 'config\gateway-config.json'
$V06ReceiptPath = Join-Path $StateRoot 'review\host-identity-install-receipt-v06.json'
$V06ReceiptSha256 = 'dda0f16c18fa46cb679e0913c6689b02c79241cb6bcb196131b98846f2918af9'
$DiagnosticReceiptPath = Join-Path $StateRoot 'review\startup-diagnostic-v02.json'
$DiagnosticRoot = Join-Path $StateRoot 'diagnostics\startup-v02'
$RunnerDirectory = Join-Path $DiagnosticRoot 'runner'
$OutputDirectory = Join-Path $DiagnosticRoot 'output'
$RunnerPath = Join-Path $RunnerDirectory 'run-gateway.cmd'
$StdoutPath = Join-Path $OutputDirectory 'stdout.txt'
$StderrPath = Join-Path $OutputDirectory 'stderr.txt'
$TaskSddl = 'O:BAG:SYD:P(A;;FA;;;SY)(A;;FA;;;BA)'
$GatewayPort = 4194
$FakeV3Port = 4197
$FailureStage = 'preflight'
$DiagnosticTaskCreated = $false
$PasswordRotated = $false
$PlainPassword = $null
$SecurePassword = $null
$RandomBytes = $null
$RunnerSha256 = $null
$ConfigSha256 = $null
$AuditBytesBefore = $null
$AuditBytesAfter = $null
$LastTaskResult = $null
$StdoutText = ''
$StderrText = ''
$CleanupError = $null

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this diagnostic from Administrator Windows PowerShell 5.1.'
    }
}

function Get-Sha256Text {
    param([Parameter(Mandatory)][string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') })
    } finally { $sha.Dispose() }
}

function Invoke-Icacls {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Arguments)
    & "$env:SystemRoot\System32\icacls.exe" $Path @Arguments | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls failed for $Path (exit $LASTEXITCODE)." }
}

function Set-SystemOwner {
    param([Parameter(Mandatory)][string]$Path)
    Invoke-Icacls -Path $Path -Arguments @('/setowner', '*S-1-5-18')
    $owner = (Get-Acl -LiteralPath $Path -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value
    if ($owner -ne 'S-1-5-18') { throw "SYSTEM owner verification failed for $Path." }
}

function Set-ProtectedDirectory {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$IdentitySid, [Parameter(Mandatory)][string]$ServiceRights)
    Set-SystemOwner -Path $Path
    Invoke-Icacls -Path $Path -Arguments @(
        '/inheritance:r', '/grant:r',
        '*S-1-5-18:(OI)(CI)F',
        '*S-1-5-32-544:(OI)(CI)F',
        ('*' + $IdentitySid + ':(OI)(CI)' + $ServiceRights)
    )
}

function Set-ProtectedFile {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$IdentitySid, [Parameter(Mandatory)][string]$ServiceRights)
    Set-SystemOwner -Path $Path
    Invoke-Icacls -Path $Path -Arguments @(
        '/inheritance:r', '/grant:r',
        '*S-1-5-18:F', '*S-1-5-32-544:F', ('*' + $IdentitySid + ':' + $ServiceRights)
    )
}

function Get-TaskDescriptorSummary {
    param([Parameter(Mandatory)][string]$Sddl)
    $descriptor = [Security.AccessControl.RawSecurityDescriptor]::new($Sddl)
    $owner = if ($null -eq $descriptor.Owner) { '' } else { $descriptor.Owner.Value }
    $allowed = @()
    $unexpectedAce = $false
    foreach ($ace in $descriptor.DiscretionaryAcl) {
        if ($ace -is [Security.AccessControl.QualifiedAce] -and
            $ace.AceQualifier -eq [Security.AccessControl.AceQualifier]::AccessAllowed -and
            $ace.AccessMask -eq 0x001F01FF) {
            $allowed += $ace.SecurityIdentifier.Value
        } else { $unexpectedAce = $true }
    }
    $protected = (($descriptor.ControlFlags -band [Security.AccessControl.ControlFlags]::DiscretionaryAclProtected) -ne 0)
    $exact = $protected -and $owner -eq 'S-1-5-32-544' -and -not $unexpectedAce -and
        (@($allowed | Sort-Object) -join ',') -ceq 'S-1-5-18,S-1-5-32-544'
    return [pscustomobject]@{ OwnerSid = $owner; ProtectedDacl = $protected; Exact = $exact }
}

function Write-CreateOnlyReceipt {
    param([Parameter(Mandatory)][hashtable]$Data, [Parameter(Mandatory)][string]$Status)
    if (Test-Path -LiteralPath $DiagnosticReceiptPath) { throw 'Diagnostic receipt already exists; preserving it.' }
    $record = [ordered]@{
        receipt_id = 'KAMMI_V3_READER_STARTUP_DIAGNOSTIC_V02'
        status = $Status
        observed_utc = [DateTime]::UtcNow.ToString('o')
        v06_receipt_sha256 = $V06ReceiptSha256
        scope = 'synthetic local startup diagnosis only; no live V1/V3 credentials, research vault, protected panels, or remote ingress'
    }
    foreach ($entry in $Data.GetEnumerator()) { $record[$entry.Key] = $entry.Value }
    [IO.File]::WriteAllText($DiagnosticReceiptPath, ($record | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    Set-ProtectedFile -Path $DiagnosticReceiptPath -IdentitySid $ExpectedAccountSid -ServiceRights 'R'
}

function Get-RedactedLogText {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    $length = (Get-Item -LiteralPath $Path -Force).Length
    if ($length -gt 16384) { throw "Diagnostic output exceeded 16 KiB at $Path; preserving it and stopping." }
    $content = [IO.File]::ReadAllText($Path)
    $content = $content.Replace('SYNTHETIC-ONLY-NOT-REUSE-READER-GATEWAY-CLIENT-TOKEN-2026', '[REDACTED-SYNTHETIC-CLIENT-TOKEN]')
    $content = $content.Replace('synthetic-v3-no-live-daemon-token', '[REDACTED-SYNTHETIC-BACKEND-TOKEN]')
    return [regex]::Replace($content, '(?i)(Bearer\s+)[^\s"\r\n]+', '$1[REDACTED]')
}

try {
    if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or -not [Environment]::Is64BitProcess) {
        throw 'Use 64-bit Windows PowerShell 5.1 (Desktop edition).'
    }
    Assert-Administrator

    $FailureStage = 'bind_v06_failure_and_existing_task'
    if (-not (Test-Path -LiteralPath $V06ReceiptPath -PathType Leaf)) { throw 'The v06 failure receipt is missing.' }
    $actualV06Hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $V06ReceiptPath).Hash.ToLowerInvariant()
    if ($actualV06Hash -cne $V06ReceiptSha256) { throw 'The v06 failure receipt hash changed.' }
    $v06Receipt = Get-Content -LiteralPath $V06ReceiptPath -Raw | ConvertFrom-Json
    if ($v06Receipt.receipt_id -cne 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V06' -or
        $v06Receipt.status -cne 'HOST_IDENTITY_V06_FAILED_PRESERVE_PARTIAL_STATE' -or
        $v06Receipt.failure_stage -cne 'task_start_and_synthetic_runtime_checks' -or
        $v06Receipt.failure_message -cne 'Synthetic gateway failed to become healthy on loopback.' -or
        $v06Receipt.live_daemon_contacted -ne $false -or $v06Receipt.v1_reader_configured -ne $false) {
        throw 'The v06 receipt is not the preserved synthetic startup failure.'
    }
    if (Test-Path -LiteralPath $DiagnosticReceiptPath) { throw 'A startup diagnostic receipt already exists; preserve it.' }
    if (Test-Path -LiteralPath $DiagnosticRoot) { throw 'Diagnostic directory already exists; preserve it.' }
    if (-not (Test-Path -LiteralPath $BinaryPath -PathType Leaf) -or
        (Get-FileHash -Algorithm SHA256 -LiteralPath $BinaryPath).Hash.ToLowerInvariant() -ne '44a11454be197b60c34c92558bbce89d09628a5628eb36f6f90584f370fd9208') {
        throw 'Installed release binary identity is missing or changed.'
    }
    $SyntheticTokenPath = Join-Path $StateRoot 'secrets\synthetic-v3-token.txt'
    $AuditPath = Join-Path $StateRoot 'audit\reader-audit.jsonl'
    if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf) -or
        -not (Test-Path -LiteralPath $SyntheticTokenPath -PathType Leaf) -or
        -not (Test-Path -LiteralPath $AuditPath -PathType Leaf)) {
        throw 'One or more expected synthetic input files are missing.'
    }
    foreach ($path in @($InstallRoot, $BinaryPath, $StateRoot, (Join-Path $StateRoot 'config'), $ConfigPath,
            (Join-Path $StateRoot 'secrets'), $SyntheticTokenPath, (Join-Path $StateRoot 'audit'), $AuditPath)) {
        if (([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Reparse point in the synthetic install or state tree: $path"
        }
    }
    $config = Get-Content -LiteralPath $ConfigPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $expectedClientHash = Get-Sha256Text -Text 'SYNTHETIC-ONLY-NOT-REUSE-READER-GATEWAY-CLIENT-TOKEN-2026'
    if ($config.bind -cne "127.0.0.1:$GatewayPort" -or
        $config.kammid_addr -cne "127.0.0.1:$FakeV3Port" -or
        $config.kammid_reader_token_file -cne $SyntheticTokenPath -or
        $config.audit_log_file -cne $AuditPath -or
        @($config.clients).Count -ne 1 -or
        $config.clients[0].client_id -cne 'synthetic-host-check' -or
        $config.clients[0].token_sha256 -cne $expectedClientHash -or
        $null -ne $config.v1_reader) {
        throw 'Staged config differs from the exact synthetic loopback fixture; refusing to launch it.'
    }
    $tokenBytes = [IO.File]::ReadAllBytes($SyntheticTokenPath)
    try {
        $expectedTokenBytes = [Text.Encoding]::UTF8.GetBytes('synthetic-v3-no-live-daemon-token')
        try {
            if ([Convert]::ToBase64String($tokenBytes) -cne [Convert]::ToBase64String($expectedTokenBytes)) {
                throw 'Synthetic backend credential is not the non-live sentinel; refusing to launch.'
            }
        } finally { [Array]::Clear($expectedTokenBytes, 0, $expectedTokenBytes.Length) }
    } finally { [Array]::Clear($tokenBytes, 0, $tokenBytes.Length) }
    $AuditBytesBefore = (Get-Item -LiteralPath $AuditPath -ErrorAction Stop).Length
    if ($AuditBytesBefore -ne 0) { throw 'Synthetic audit log is not empty; preserving it and refusing another startup.' }
    $ConfigSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $ConfigPath).Hash.ToLowerInvariant()
    $gatewayUser = Get-LocalUser -Name $AccountName -ErrorAction Stop
    if ($gatewayUser.SID.Value -ne $ExpectedAccountSid -or -not $gatewayUser.Enabled) { throw 'Dedicated account identity or enabled state changed.' }

    $mainTask = Get-ScheduledTask -TaskName $MainTaskName -ErrorAction Stop
    $mainTaskInfo = Get-ScheduledTaskInfo -TaskName $MainTaskName -ErrorAction Stop
    $mainAccountId = "$env:COMPUTERNAME\$AccountName"
    $mainUserId = [string]$mainTask.Principal.UserId
    if (-not $mainTask.Settings.Enabled -or
        [string]$mainTask.Principal.LogonType -ne 'S4U' -or
        [string]$mainTask.Principal.RunLevel -ne 'Limited' -or
        ($mainUserId -ne $AccountName -and $mainUserId -ne $mainAccountId -and $mainUserId -ne $ExpectedAccountSid) -or
        $mainTaskInfo.LastTaskResult -ne 1) {
        throw ("The main task no longer matches the inspected v06 S4U startup failure (Settings.Enabled={0}, LogonType={1}, RunLevel={2}, UserId={3}, LastTaskResult={4})." -f $mainTask.Settings.Enabled, $mainTask.Principal.LogonType, $mainTask.Principal.RunLevel, $mainUserId, $mainTaskInfo.LastTaskResult)
    }
    $taskService = New-Object -ComObject Schedule.Service
    $taskService.Connect()
    $taskFolder = $taskService.GetFolder('\')
    $mainRegisteredTask = $taskFolder.GetTask($MainTaskName)
    $mainTaskSddl = [string]$mainRegisteredTask.GetSecurityDescriptor(7)
    $mainTaskAcl = Get-TaskDescriptorSummary -Sddl $mainTaskSddl
    if (-not $mainTaskAcl.Exact) { throw 'Main task SDDL no longer matches its protected v06 descriptor.' }
    if (Get-ScheduledTask -TaskName $DiagnosticTaskName -ErrorAction SilentlyContinue) { throw 'Diagnostic task name already exists; preserving it.' }
    if (@(Get-CimInstance Win32_Process -Filter "Name='kammi-v3-reader-gateway.exe'" -ErrorAction SilentlyContinue).Count -gt 0) {
        throw 'A gateway process is present; preserve it and do not start a second copy.'
    }
    foreach ($port in @($GatewayPort, $FakeV3Port)) {
        if (@(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue).Count -gt 0) {
            throw "Port $port has a listener; preserve it and do not run another copy."
        }
    }
    $FailureStage = 'create_private_capture_files'

    New-Item -ItemType Directory -Path $DiagnosticRoot | Out-Null
    New-Item -ItemType Directory -Path $RunnerDirectory | Out-Null
    New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
    Set-ProtectedDirectory -Path $DiagnosticRoot -IdentitySid $ExpectedAccountSid -ServiceRights 'RX'
    Set-ProtectedDirectory -Path $RunnerDirectory -IdentitySid $ExpectedAccountSid -ServiceRights 'RX'
    Set-ProtectedDirectory -Path $OutputDirectory -IdentitySid $ExpectedAccountSid -ServiceRights 'M'

    $runnerText = @"
@echo off
setlocal
"$BinaryPath" --config "$ConfigPath" 1>"$StdoutPath" 2>"$StderrPath"
exit /b %ERRORLEVEL%
"@
    $runnerBytes = [Text.UTF8Encoding]::new($false).GetBytes($runnerText)
    $runnerStream = [IO.File]::Open($RunnerPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $runnerStream.Write($runnerBytes, 0, $runnerBytes.Length); $runnerStream.Flush($true) }
    finally { $runnerStream.Dispose(); [Array]::Clear($runnerBytes, 0, $runnerBytes.Length) }
    Set-ProtectedFile -Path $RunnerPath -IdentitySid $ExpectedAccountSid -ServiceRights 'RX'
    $RunnerSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $RunnerPath).Hash.ToLowerInvariant()
    if (-not (Test-Path -LiteralPath $RunnerPath -PathType Leaf) -or
        (Test-Path -LiteralPath $StdoutPath) -or (Test-Path -LiteralPath $StderrPath)) {
        throw 'Private diagnostic runner/output preflight failed.'
    }

    $FailureStage = 'register_temporary_s4u_diagnostic_task'
    $RandomBytes = New-Object byte[] 48
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($RandomBytes); $PlainPassword = [Convert]::ToBase64String($RandomBytes) }
    finally { $rng.Dispose(); [Array]::Clear($RandomBytes, 0, $RandomBytes.Length) }
    $SecurePassword = ConvertTo-SecureString $PlainPassword -AsPlainText -Force
    Set-LocalUser -Name $AccountName -Password $SecurePassword -ErrorAction Stop
    $PasswordRotated = $true

    $definition = $taskService.NewTask(0)
    $definition.RegistrationInfo.Description = 'Temporary local synthetic startup diagnostic; manually invoked and removed after capture.'
    $definition.Principal.UserId = $mainAccountId
    $definition.Principal.LogonType = 2
    $definition.Principal.RunLevel = 0
    $definition.Settings.Enabled = $false
    $definition.Settings.AllowDemandStart = $true
    $definition.Settings.MultipleInstances = 2
    $definition.Settings.ExecutionTimeLimit = 'PT2M'
    $definition.Settings.RestartCount = 0
    $definition.Settings.DisallowStartIfOnBatteries = $false
    $definition.Settings.StopIfGoingOnBatteries = $false
    $action = $definition.Actions.Create(0)
    $action.Path = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $action.Arguments = '/D /S /C ""' + $RunnerPath + '""'
    $action.WorkingDirectory = $InstallRoot
    $registeredTask = $taskFolder.RegisterTaskDefinition($DiagnosticTaskName, $definition, 18, $mainAccountId, $PlainPassword, 2, $TaskSddl)
    $DiagnosticTaskCreated = $true
    $PlainPassword = $null
    $SecurePassword.Dispose()
    $SecurePassword = $null
    if ($registeredTask.Enabled) { throw 'Temporary diagnostic task unexpectedly registered enabled.' }
    $diagSddl = [string]$registeredTask.GetSecurityDescriptor(7)
    if (-not (Get-TaskDescriptorSummary -Sddl $diagSddl).Exact) { throw 'Temporary diagnostic task ACL did not verify.' }
    $registeredTask.Enabled = $true
    if (-not $registeredTask.Enabled -or -not (Get-TaskDescriptorSummary -Sddl ([string]$registeredTask.GetSecurityDescriptor(7))).Exact) {
        throw 'Temporary diagnostic task did not enable with the protected ACL intact.'
    }

    $FailureStage = 'run_and_capture_startup_error'
    $startedUtc = [DateTime]::UtcNow.AddSeconds(-1)
    $null = $registeredTask.Run($null)
    $deadline = [DateTime]::UtcNow.AddSeconds(25)
    do {
        Start-Sleep -Milliseconds 500
        $tempInfo = Get-ScheduledTaskInfo -TaskName $DiagnosticTaskName -ErrorAction Stop
        $tempState = [string](Get-ScheduledTask -TaskName $DiagnosticTaskName -ErrorAction Stop).State
        $lastRunUtc = if ($null -ne $tempInfo.LastRunTime) { ([DateTime]$tempInfo.LastRunTime).ToUniversalTime() } else { [DateTime]::MinValue }
        if ((Test-Path -LiteralPath $StderrPath -PathType Leaf) -and $tempState -eq 'Ready') { break }
        if ($tempState -eq 'Ready' -and $lastRunUtc -ge $startedUtc) { break }
    } while ([DateTime]::UtcNow -lt $deadline)
    $tempInfo = Get-ScheduledTaskInfo -TaskName $DiagnosticTaskName -ErrorAction Stop
    $LastTaskResult = '0x{0:X8}' -f ($tempInfo.LastTaskResult -band 0xffffffff)
    $StdoutText = Get-RedactedLogText -Path $StdoutPath
    $StderrText = Get-RedactedLogText -Path $StderrPath
    $failure = if ($tempState -ne 'Ready') { 'DIAGNOSTIC_TASK_TIMEOUT' } elseif ($LastTaskResult -eq '0x00000001') { 'GATEWAY_PROCESS_EXITED_1' } elseif ($LastTaskResult -eq '0x00000000') { 'GATEWAY_PROCESS_EXITED_0' } else { 'TASK_FINISHED_OTHER_RESULT' }
    $AuditBytesAfter = (Get-Item -LiteralPath $AuditPath -ErrorAction Stop).Length
    if ($AuditBytesAfter -ne $AuditBytesBefore) { $failure = 'AUDIT_CHANGED_DURING_STARTUP' }

    $FailureStage = 'diagnostic_receipt'
    Write-CreateOnlyReceipt -Status $failure -Data @{
        main_task_name = $MainTaskName
        main_task_xml_sha256 = (Get-Sha256Text -Text (Export-ScheduledTask -TaskName $MainTaskName))
        main_task_last_result = ('0x{0:X8}' -f ($mainTaskInfo.LastTaskResult -band 0xffffffff))
        diagnostic_task_name = $DiagnosticTaskName
        diagnostic_task_result = $LastTaskResult
        diagnostic_task_state_before_cleanup = [string]$tempState
        runner_sha256 = $RunnerSha256
        config_sha256 = $ConfigSha256
        audit_bytes_before = $AuditBytesBefore
        audit_bytes_after = $AuditBytesAfter
        audit_unchanged = ($AuditBytesAfter -eq $AuditBytesBefore)
        stdout_bytes = if (Test-Path -LiteralPath $StdoutPath) { (Get-Item -LiteralPath $StdoutPath).Length } else { 0 }
        stderr_bytes = if (Test-Path -LiteralPath $StderrPath) { (Get-Item -LiteralPath $StderrPath).Length } else { 0 }
        stdout_sha256 = if (Test-Path -LiteralPath $StdoutPath) { (Get-FileHash -Algorithm SHA256 -LiteralPath $StdoutPath).Hash.ToLowerInvariant() } else { $null }
        stderr_sha256 = if (Test-Path -LiteralPath $StderrPath) { (Get-FileHash -Algorithm SHA256 -LiteralPath $StderrPath).Hash.ToLowerInvariant() } else { $null }
        password_rotated_for_s4u_registration = $PasswordRotated
        live_daemon_contacted = $false
        v1_reader_configured = $false
        external_tunnel_enabled = $false
        protected_evaluation_accessed = $false
        raw_logs_retained_only_in_private_diagnostics_directory = $true
    }

    Write-Host '--- REDACTED STARTUP STDOUT ---'
    Write-Host $StdoutText
    Write-Host '--- REDACTED STARTUP STDERR ---'
    Write-Host $StderrText
    Write-Host "Diagnostic status: $failure; Task Scheduler result: $LastTaskResult"
}
catch {
    $caught = $_
    Write-Error ("Startup diagnostic failed at {0}: {1}; HRESULT 0x{2:X8}" -f $FailureStage, $caught.Exception.Message, ($caught.Exception.HResult -band 0xffffffff))
    if (-not (Test-Path -LiteralPath $DiagnosticReceiptPath) -and $FailureStage -ne 'preflight') {
        try {
            Write-CreateOnlyReceipt -Status 'STARTUP_DIAGNOSTIC_FAILED_PRESERVE_PARTIAL_STATE' -Data @{
                failure_stage = $FailureStage
                failure_type = $caught.Exception.GetType().FullName
                failure_message = [string]$caught.Exception.Message
                failure_hresult = ('0x{0:X8}' -f ($caught.Exception.HResult -band 0xffffffff))
                diagnostic_task_name = $DiagnosticTaskName
                diagnostic_task_created = $DiagnosticTaskCreated
                password_rotated_for_s4u_registration = $PasswordRotated
                runner_sha256 = $RunnerSha256
                live_daemon_contacted = $false
                external_tunnel_enabled = $false
            }
        } catch { Write-Warning 'Could not write the create-only diagnostic failure receipt; preserve console output and private diagnostic files.' }
    }
    throw
}
finally {
    if ($null -ne $RandomBytes -and $RandomBytes.Length -gt 0) { [Array]::Clear($RandomBytes, 0, $RandomBytes.Length) }
    if ($null -ne $SecurePassword) { $SecurePassword.Dispose() }
    $PlainPassword = $null
    if ($DiagnosticTaskCreated) {
        try {
            $task = Get-ScheduledTask -TaskName $DiagnosticTaskName -ErrorAction SilentlyContinue
            if ($task -and $task.State -eq 'Running') {
                Stop-ScheduledTask -TaskName $DiagnosticTaskName -ErrorAction Stop
                Start-Sleep -Seconds 2
            }
            Unregister-ScheduledTask -TaskName $DiagnosticTaskName -Confirm:$false -ErrorAction Stop
        } catch { $CleanupError = [string]$_.Exception.Message; Write-Warning "Could not remove the temporary diagnostic task: $CleanupError" }
    }
}
