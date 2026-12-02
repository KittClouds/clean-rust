#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-E012-Stage5-Local-v01'
$target = 'D:\Kammi-E012-Stage5-Local-Target-v01'
$receiptFolder = Join-Path $root 'review'
$prior = Get-Content -Raw -LiteralPath (Join-Path $receiptFolder 'setup-receipt.json') | ConvertFrom-Json
if ($prior.stage -ne 'TASK_REGISTRATION' -or $prior.protected_input_delivered -or $prior.stage5_executed) {
    throw 'This recovery only applies to the synthetic registration refusal.'
}
$receiptPath = Join-Path $receiptFolder 'setup-receipt-v06.json'
if (Test-Path -LiteralPath $receiptPath) { throw 'Recovery receipt already exists.' }
$worker = Get-LocalUser -Name 'E012Stage5Worker'
$probe = Get-LocalUser -Name 'E012Stage5AuthProbe'
if ($worker.SID.Value -ne $prior.worker_sid -or $probe.SID.Value -ne $prior.synthetic_author_probe_sid -or
    -not ($worker.Enabled -and $probe.Enabled)) { throw 'Synthetic account identity changed.' }
$secondReceipt = Join-Path $receiptFolder 'setup-receipt-v02.json'
$second = Get-Content -Raw -LiteralPath $secondReceipt | ConvertFrom-Json
if ($second.stage -ne 'REGISTER_WORKER_COM' -or $second.hresult -ne -2147024891 -or
    $second.protected_input_delivered -or $second.stage5_executed) {
    throw 'This recovery only applies to the passwordless task registration refusal.'
}
$lastReceipt = Get-Content -Raw -LiteralPath (Join-Path $receiptFolder 'setup-receipt-v05.json') | ConvertFrom-Json
if ($lastReceipt.stage -ne 'SYNTHETIC_AUTHOR_PROBE' -or $lastReceipt.synthetic_task_error -notlike '*0x80070005*' -or
    $lastReceipt.protected_input_delivered -or $lastReceipt.stage5_executed) {
    throw 'This version requires the synthetic probe exception from v05.'
}
$workerTask = 'E012-Stage5-Local-Synthetic-v06'
$probeTask = 'E012-Stage5-Local-AuthorProbe-v06'
$service = New-Object -ComObject 'Schedule.Service'
$service.Connect()
$folder = $service.GetFolder('\')
$report = [ordered]@{
    status = 'SYNTHETIC_SETUP_INCOMPLETE'; stage = 'VERIFY_PRIOR_TASK_STATUS'
    parent_receipt_sha256 = (Get-FileHash -LiteralPath (Join-Path $receiptFolder 'setup-receipt.json')).Hash
    protected_input_delivered = $false; stage5_executed = $false
}

function Register-SyntheticTask($Name, $Account, $Role, $Script) {
    $user = '{0}\{1}' -f $env:COMPUTERNAME,$Account.Name
    $task = $service.NewTask(0)
    $task.RegistrationInfo.Description = 'E012 synthetic fixtures only. No protected input admitted.'
    $task.Settings.ExecutionTimeLimit = 'PT10M'
    $task.Settings.MultipleInstances = 2
    $task.Settings.DisallowStartIfOnBatteries = $false
    $task.Settings.StopIfGoingOnBatteries = $false
    $task.Principal.UserId = $user
    $task.Principal.LogonType = 1
    $task.Principal.RunLevel = 0
    $action = $task.Actions.Create(0)
    $action.Path = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $action.Arguments = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -Role {1} -Root "{2}" -TargetRoot "{3}" -ExpectedSid {4}' -f $Script,$Role,$root,$target,$Account.SID.Value
    # TASK_CREATE | TASK_DONT_ADD_PRINCIPAL_ACE, with TASK_LOGON_PASSWORD.
    # Generate a credential exclusively for this synthetic account. Task Scheduler stores it.
    $random = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($random) } finally { $rng.Dispose() }
    $password = 'aA1!' + [Convert]::ToBase64String($random)
    [Array]::Clear($random, 0, $random.Length)
    $secret = ConvertTo-SecureString $password -AsPlainText -Force
    try {
        Set-LocalUser -Name $Account.Name -Password $secret
        $folder.RegisterTaskDefinition($Name, $task, 18, $user, $password, 1, ('D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;{0})' -f $Account.SID.Value))
    } finally {
        $secret.Dispose()
        $password = $null
    }
}

function Invoke-SyntheticTask($Registered, $ResultPath, $LogPath) {
    if (Test-Path -LiteralPath $ResultPath) { throw 'Synthetic task result already exists.' }
    $previous = $Registered.LastRunTime
    Start-ScheduledTask -TaskName $Registered.Name -TaskPath '\'
    $deadline = [datetime]::UtcNow.AddSeconds(55)
    do {
        Start-Sleep -Milliseconds 500
        $current = $folder.GetTask($Registered.Name)
        if ((Test-Path -LiteralPath $LogPath) -or ($current.LastRunTime -ne $previous -and $current.State -notin @(2,4))) {
            if ($current.LastTaskResult -ne 0) {
                if (Test-Path -LiteralPath $LogPath) { $report.synthetic_task_error = [IO.File]::ReadAllText($LogPath) }
                throw "$($Registered.Name) returned $($current.LastTaskResult)"
            }
            return Get-Content -Raw -LiteralPath $ResultPath | ConvertFrom-Json
        }
    } while ([datetime]::UtcNow -lt $deadline)
    throw "$($Registered.Name) did not complete within the synthetic review window. Scheduler result: $($current.LastTaskResult)"
}

try {
    $original = Get-ScheduledTask -TaskPath '\' -TaskName 'E012-Stage5-Local-Synthetic-v01' -ErrorAction SilentlyContinue
    $report.v01_task_registered = $null -ne $original
    $report.stage = 'STAGE_VERSIONED_SYNTHETIC_PAYLOAD'
    $source = Join-Path $root 'runtime\Invoke-Synthetic.ps1'
    if ((Get-FileHash -LiteralPath $source).Hash -ne $prior.payload_sha256) { throw 'Synthetic source pin mismatch.' }
    $sourceText = [IO.File]::ReadAllText($source).Replace('E012-Stage5-Local-Synthetic-v01', $workerTask)
    $sourceText = $sourceText.Replace("'author.json'", "'author-v06.json'").Replace('results\worker.json','results\worker-v06.json')
    $sourceText = $sourceText.Replace('catch [System.Runtime.InteropServices.COMException]', 'catch')
    $sourceText = $sourceText.Replace('$_.Exception.HResult -band', '$_.Exception.GetBaseException().HResult -band')
    $trapCode = @'
trap {
    $log = if ($Role -eq 'AuthorProbe') { 'probe\failure-v06.txt' } else { 'results\failure-v06.txt' }
    [IO.File]::WriteAllText((Join-Path $Root $log), "$($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)")
    exit 1
}
'@
    $anchor = "`$ErrorActionPreference = 'Stop'"
    $index = $sourceText.IndexOf($anchor, [StringComparison]::Ordinal) + $anchor.Length
    if ($index -lt $anchor.Length) { throw 'Synthetic payload error handler location missing.' }
    $sourceText = $sourceText.Insert($index, "`r`n" + $trapCode + "`r`n")
    $workerScript = Join-Path $root 'runtime\Invoke-Synthetic-v06.ps1'
    $authorScript = Join-Path $root 'probe-entry\Invoke-Synthetic-v06.ps1'
    foreach ($path in $workerScript, $authorScript) {
        $file = [IO.File]::Open($path, 'CreateNew', 'Write', 'None')
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes($sourceText)
            $file.Write($bytes, 0, $bytes.Length)
        } finally { $file.Dispose() }
    }
    $report.payload_sha256 = (Get-FileHash -LiteralPath $workerScript).Hash
    $report.stage = 'REGISTER_WORKER_COM'
    $registeredWorker = Register-SyntheticTask $workerTask $worker 'Worker' $workerScript
    $report.worker_task_dacl = $registeredWorker.GetSecurityDescriptor(4)
    $report.stage = 'REGISTER_PROBE_COM'
    $registeredProbe = Register-SyntheticTask $probeTask $probe 'AuthorProbe' $authorScript
    $report.probe_task_dacl = $registeredProbe.GetSecurityDescriptor(4)
    $report.stage = 'SYNTHETIC_AUTHOR_PROBE'
    $report.author_probe = Invoke-SyntheticTask $registeredProbe (Join-Path $root 'probe\author-v06.json') (Join-Path $root 'probe\failure-v06.txt')
    $report.stage = 'SYNTHETIC_WORKER_SMOKE'
    $report.worker_smoke = Invoke-SyntheticTask $registeredWorker (Join-Path $root 'results\worker-v06.json') (Join-Path $root 'results\failure-v06.txt')
    $report.status = 'SYNTHETIC_SCHEDULED_TASK_PASS'
    $report.stage = 'COMPLETE'
} catch {
    $report.error = $_.Exception.Message
    $report.hresult = $_.Exception.HResult
    $report.error_id = $_.FullyQualifiedErrorId
    $report.line = $_.InvocationInfo.ScriptLineNumber
    throw
} finally {
    $report.utc = [datetime]::UtcNow.ToString('o')
    $file = [IO.File]::Open($receiptPath, 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($report | ConvertTo-Json -Depth 7) + "`n")
        $file.Write($bytes, 0, $bytes.Length)
    } finally { $file.Dispose() }
}
