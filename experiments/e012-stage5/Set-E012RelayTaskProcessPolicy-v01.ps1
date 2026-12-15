#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Synthetic-v02'
$priorPath = Join-Path $root 'review\host-recovery-receipt-v01.json'
$out = Join-Path $root 'review\task-process-policy-v01.json'
$expected = 'D57AE960182A380FD417B7D4FA61AE6996143A15631CD0C9B8249D174E19725B'
$worker = 'S-1-5-21-1437352242-3184704396-2143392977-1011'
$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Xml-Hash([string]$Xml) {
    $hasher = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($Xml))).Replace('-','').ToLowerInvariant() }
    finally {$hasher.Dispose()}
}

function Xml-WithoutArguments([string]$Xml) {
    [xml]$parsed = $Xml
    $nodes = $parsed.SelectNodes('//*[local-name()="Exec"]/*[local-name()="Arguments"]')
    if ($nodes.Count -ne 1) { throw 'TASK_POLICY_XML_ARGUMENTS_AMBIGUOUS' }
    $nodes[0].InnerText = ''
    $parsed.OuterXml
}

if ((Get-FileHash -LiteralPath $priorPath).Hash -cne $expected -or (Test-Path -LiteralPath $out)) {
    throw 'TASK_POLICY_PROVENANCE_MISMATCH'
}
$prior = Get-Content -LiteralPath $priorPath -Raw | ConvertFrom-Json
$bindings = @($prior.worker_task,$prior.unstarted_production_task)
if ($prior.worker_sid -cne $worker -or $bindings[0].name -cne 'E012-Stage5-Relay-Synthetic-Worker-v02' -or
    $bindings[1].name -cne 'E012-Stage5-Relay-Production-Worker-v01') { throw 'TASK_POLICY_SCOPE_MISMATCH' }
$service = New-Object -ComObject 'Schedule.Service'
$service.Connect()
$folder = $service.GetFolder('\')
$status = [ordered]@{schema='kammi.e012.stage5.task-process-policy.v1';status='INCOMPLETE';worker_sid=$worker;
    machine_policy_changed=$false;task_credential_read_or_reset=$false;tasks=[ordered]@{}}
try {
    foreach ($binding in $bindings) {
        $task = $folder.GetTask($binding.name)
        $definition = $task.Definition
        $action = $definition.Actions.Item(1)
        $taskUser = $definition.Principal.UserId
        $sid = if ($taskUser -like 'S-1-*') {$taskUser} else {([Security.Principal.NTAccount]::new($taskUser)).Translate([Security.Principal.SecurityIdentifier]).Value}
        $beforeXml = $task.Xml
        $dacl = $task.GetSecurityDescriptor(4)
        if ($sid -cne $worker -or $definition.Principal.LogonType -ne 1 -or $definition.Principal.RunLevel -ne 0 -or
            $definition.Actions.Count -ne 1 -or $definition.Triggers.Count -ne 0 -or $task.State -in @(2,4) -or
            (Xml-Hash $beforeXml) -cne $binding.xml_sha256 -or $dacl -cne $binding.sddl -or $action.Path -cne $powershell -or
            !$action.Arguments.StartsWith('-NoProfile -NonInteractive -File ',[StringComparison]::Ordinal)) {
            throw 'TASK_POLICY_EXISTING_TASK_DRIFT'
        }
        $updatedArgs = $action.Arguments.Replace('-NoProfile -NonInteractive -File ', '-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File ')
        $changed = New-ScheduledTaskAction -Execute $action.Path -Argument $updatedArgs -WorkingDirectory $action.WorkingDirectory
        $status.tasks[$binding.name] = [ordered]@{before_xml_sha256=(Xml-Hash $beforeXml);attempted=$true}
        Set-ScheduledTask -TaskName $binding.name -TaskPath '\' -Action $changed -ErrorAction Stop | Out-Null
        $after = $folder.GetTask($binding.name)
        $status.tasks[$binding.name].after_xml_sha256 = Xml-Hash $after.Xml
        if ($after.GetSecurityDescriptor(4) -cne $dacl -or (Xml-WithoutArguments $beforeXml) -cne (Xml-WithoutArguments $after.Xml) -or
            $after.Definition.Actions.Item(1).Arguments -cne $updatedArgs) { throw 'TASK_POLICY_UPDATE_CHANGED_UNDECLARED_FIELD' }
        $status.tasks[$binding.name].verification = 'PROCESS_POLICY_ONLY'
    }
    $status.status = 'TASK_PROCESS_POLICY_BOUND'
} catch {
    $e = $_.Exception.GetBaseException()
    $status.failure_code = if ($e.Message -cmatch '^[A-Z][A-Z0-9_]{3,100}$') {$e.Message} else {$e.GetType().Name}
    $status.hresult = ('0x{0:X8}' -f ($e.HResult -band [long]4294967295))
    $status.failure_line = $_.InvocationInfo.ScriptLineNumber
} finally {
    $status.utc = [DateTime]::UtcNow.ToString('o')
    $f = [IO.File]::Open($out,'CreateNew','Write','None')
    try {
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes(($status|ConvertTo-Json -Depth 6)+"`n")
        $f.Write($bytes,0,$bytes.Length);$f.Flush($true)
    } finally {$f.Dispose()}
}
if ($status.status -ne 'TASK_PROCESS_POLICY_BOUND') {exit 1}
