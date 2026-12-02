#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param([Parameter(Mandatory)][string]$PayloadSha256)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-E012-Stage5-Local-v01'
$compileRoot = 'D:\Kammi-E012-Stage5-Local-Target-v01'
$archive = 'D:\codex-runs\e012-stage5-offline-tools-v01\tools.tar'
$archiveHash = 'f79ceb804f5e950aa93e95aeca29e6e154b29a1b3cad8a5d716bf01c493fa7c2'
$payload = Join-Path $PSScriptRoot 'Invoke-LocalTaskSynthetic-v01.ps1'
$workerName = 'E012Stage5Worker'
$probeName = 'E012Stage5AuthProbe'
$workerTask = 'E012-Stage5-Local-Synthetic-v01'
$probeTask = 'E012-Stage5-Local-AuthorProbe-v01'
$coordinatorSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$administrators = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')

function New-PrivateDirectory($Path, $Account = $null, $Rights = 'ReadAndExecute') {
    if (Test-Path -LiteralPath $Path) { throw "Directory already exists: $Path" }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($administrators)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($entry in @(@($administrators,'FullControl'), @($system,'FullControl'), @($Account,$Rights))) {
        if ($null -ne $entry[0]) {
            $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
                $entry[0], $entry[1], 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
        }
    }
    $null = [IO.Directory]::CreateDirectory($Path, $acl)
    $actual = Get-Acl -LiteralPath $Path
    if (-not $actual.AreAccessRulesProtected -or
        $actual.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $administrators.Value) {
        throw "Protected directory ACL verification failed: $Path"
    }
}

function Write-NewJson($Path, $Value) {
    $file = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Depth 7) + "`n")
        $file.Write($bytes, 0, $bytes.Length)
    } finally { $file.Dispose() }
}

function New-TestUser($Name, $Description) {
    $random = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($random) } finally { $rng.Dispose() }
    $secret = ConvertTo-SecureString ('aA1!' + [Convert]::ToBase64String($random)) -AsPlainText -Force
    [Array]::Clear($random, 0, $random.Length)
    try { New-LocalUser -Name $Name -Password $secret -Description $Description }
    finally { $secret.Dispose() }
}

function Register-TestTask($Name, $Account, $Role, $ScriptPath) {
    $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $argsText = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -Role {1} -Root "{2}" -TargetRoot "{3}" -ExpectedSid {4}' -f $ScriptPath,$Role,$root,$compileRoot,$Account.SID.Value
    $action = New-ScheduledTaskAction -Execute $exe -Argument $argsText
    $principal = New-ScheduledTaskPrincipal -UserId $Account.SID.Value -LogonType S4U -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::FromMinutes(10)) -MultipleInstances IgnoreNew
    $null = Register-ScheduledTask -TaskName $Name -Action $action -Principal $principal -Settings $settings
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $registered = $service.GetFolder('\').GetTask($Name)
    # TASK_DONT_ADD_PRINCIPAL_ACE. Only Administrators and SYSTEM can manage/run it.
    $registered.SetSecurityDescriptor('D:P(A;;FA;;;SY)(A;;FA;;;BA)', 16)
    $registered.GetSecurityDescriptor(4)
}

function Invoke-TestTask($Name, $Receipt) {
    $previous = (Get-ScheduledTaskInfo -TaskName $Name).LastRunTime
    Start-ScheduledTask -TaskName $Name
    $deadline = [datetime]::UtcNow.AddMinutes(3)
    do {
        Start-Sleep -Milliseconds 500
        $current = Get-ScheduledTaskInfo -TaskName $Name
        $state = (Get-ScheduledTask -TaskName $Name).State
        if ($current.LastRunTime -ne $previous -and $state -notin @('Queued','Running')) {
            if ($current.LastTaskResult -ne 0) { throw "$Name returned $($current.LastTaskResult)" }
            return Get-Content -Raw -LiteralPath $Receipt | ConvertFrom-Json
        }
    } while ([datetime]::UtcNow -lt $deadline)
    throw "$Name did not complete within the synthetic review window"
}

foreach ($parent in 'C:\ProgramData', 'D:\') {
    if ((Get-Item -Force -LiteralPath $parent).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'Staging parent is a reparse point.'
    }
}
foreach ($path in $root, $compileRoot) {
    if (Test-Path -LiteralPath $path) { throw "Destination already exists: $path" }
}
foreach ($name in $workerName, $probeName) {
    if (Get-LocalUser -Name $name -ErrorAction SilentlyContinue) { throw "Account already exists: $name" }
}
foreach ($name in $workerTask, $probeTask) {
    if (Get-ScheduledTask -TaskPath '\' -TaskName $name -ErrorAction SilentlyContinue) { throw "Task already exists: $name" }
}
if ((Get-FileHash -LiteralPath $payload).Hash -ne $PayloadSha256 -or
    (Get-FileHash -LiteralPath $archive).Hash -ne $archiveHash) { throw 'Synthetic input hash mismatch.' }

New-PrivateDirectory $root
$review = Join-Path $root 'review'
New-PrivateDirectory $review ([Security.Principal.SecurityIdentifier]::new($coordinatorSid))
$report = [ordered]@{
    status = 'SYNTHETIC_SETUP_INCOMPLETE'; stage = 'IDENTITIES'
    archive_sha256 = $archiveHash; payload_sha256 = $PayloadSha256
    protected_input_delivered = $false; stage5_executed = $false
}
try {
    $worker = New-TestUser $workerName 'E012 Stage 5 scheduled execution identity'
    $probe = New-TestUser $probeName 'E012 synthetic standard-user access probe'
    $report.worker_sid = $worker.SID.Value
    $report.synthetic_author_probe_sid = $probe.SID.Value
    $report.stage = 'PRIVATE_DIRECTORIES'
    foreach ($name in 'runtime','inputs','work','results') {
        $rights = if ($name -in @('work','results')) { 'Modify' } else { 'ReadAndExecute' }
        New-PrivateDirectory (Join-Path $root $name) $worker.SID $rights
    }
    New-PrivateDirectory (Join-Path $root 'probe') $probe.SID 'Modify'
    New-PrivateDirectory $compileRoot $worker.SID 'Modify'
    foreach ($directory in (Join-Path $root 'inputs'), (Join-Path $root 'work'), (Join-Path $root 'results'), $compileRoot) {
        [IO.File]::WriteAllText((Join-Path $directory 'canary.txt'), 'synthetic E012 test data')
    }
    $workerScript = Join-Path $root 'runtime\Invoke-Synthetic.ps1'
    $probeScript = Join-Path $root 'probe-entry\Invoke-Synthetic.ps1'
    New-PrivateDirectory (Split-Path $probeScript) $probe.SID
    foreach ($destination in $workerScript, $probeScript) {
        Copy-Item -LiteralPath $payload -Destination $destination
        if ((Get-FileHash -LiteralPath $destination).Hash -ne $PayloadSha256) { throw 'Payload pin mismatch after copy.' }
    }
    $report.stage = 'RUNTIME_STAGING'
    $tools = Join-Path $root 'runtime\tools'
    $null = New-Item -Path $tools -ItemType Directory
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    $privateArchive = Join-Path $root 'runtime\verified-tools.tar'
    Copy-Item -LiteralPath $archive -Destination $privateArchive
    if ((Get-FileHash -LiteralPath $privateArchive).Hash -ne $archiveHash) { throw 'Copied archive pin mismatch.' }
    & $tar -xf $privateArchive -C $tools
    if ($LASTEXITCODE -ne 0) { throw 'Synthetic tools extraction failed.' }
    Remove-Item -LiteralPath $privateArchive
    $report.stage = 'TASK_REGISTRATION'
    $report.worker_task_dacl = Register-TestTask $workerTask $worker 'Worker' $workerScript
    $report.probe_task_dacl = Register-TestTask $probeTask $probe 'AuthorProbe' $probeScript
    $report.stage = 'SYNTHETIC_AUTHOR_PROBE'
    $report.author_probe = Invoke-TestTask $probeTask (Join-Path $root 'probe\author.json')
    $report.stage = 'SYNTHETIC_WORKER_SMOKE'
    $report.worker_smoke = Invoke-TestTask $workerTask (Join-Path $root 'results\worker.json')
    $report.stage = 'COMPLETE'
    $report.status = 'SYNTHETIC_SCHEDULED_TASK_PASS'
} catch {
    $report.error = $_.Exception.Message
    throw
} finally {
    $report.utc = [datetime]::UtcNow.ToString('o')
    Write-NewJson (Join-Path $review 'setup-receipt.json') $report
}
