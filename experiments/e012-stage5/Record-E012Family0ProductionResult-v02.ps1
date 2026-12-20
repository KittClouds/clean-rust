#Requires -Version 5.1
#Requires -RunAsAdministrator
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$AdmitterSha256)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$library = 'C:\ProgramData\Kammi-Library-Custody-v03'
$monitor = Join-Path $library 'live-v01\Invoke-KammiProtectedMonitor-v03.ps1'
$writerPath = Join-Path $library 'runtime\bin\kammi-ledgerd.exe'
$master = Join-Path $library 'live-v01\master.secret'
$base = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Production-v01'
$custody = Join-Path $base 'custody'
$sealed = Join-Path $base 'sealed'
$run = 'rdc.e012.pc.family0.stage5.v1'
$actor = 'rdc.e012.family0.stage5.relay.v1'
$systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$adminSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$port = 8765
$admitter = Join-Path $library 'Admit-E012Family0Production-v02.ps1'
$review = Join-Path $library 'review\e012-family0-stage5-production-result-v01.json'
$report = [ordered]@{schema='kammi.e012.family0.production-result.v1';status='INCOMPLETE';run_id=$run;
    independent_execution_checks=0;label_values_published=$false;downstream_release=$false}

if (Test-Path -LiteralPath $review) { throw 'PRODUCTION_RESULT_RECEIPT_ALREADY_EXISTS' }
try {
    if ((Get-FileHash -LiteralPath $admitter).Hash.ToLowerInvariant() -cne $AdmitterSha256.ToLowerInvariant() -or
        (Get-FileHash -LiteralPath $monitor).Hash -cne '7260B2054B1E639852291D20310989D9AF9BEC3257CF7765EBECB26A439267D8' -or
        (Get-FileHash -LiteralPath $writerPath).Hash -cne '407129CB327E4776F1A0D7F66F0F9774B243F17796E6422C26A7C848188451FC') {
        throw 'PRODUCTION_RESULT_CUSTODY_CODE_MISMATCH'
    }
    foreach ($bound in @(@($admitter,@('Hash-Bytes','Json-Bytes','Assert-PrivateDirectory','Send-Ledger','Register-Artifact')),
                          @($monitor,@('Assert-ConnectedWriter','Read-BoundedStatus')))) {
        $ast = [Management.Automation.Language.Parser]::ParseFile($bound[0],[ref]$null,[ref]$null)
        foreach ($name in $bound[1]) {
            $helper = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$false)
            . ([ScriptBlock]::Create($helper.Extent.Text))
        }
    }
    Assert-PrivateDirectory $custody
    $health = Get-Content -LiteralPath (Join-Path $library 'review\live-health-v01.json') -Raw | ConvertFrom-Json
    if ($health.status -cne 'HEALTHY') { throw 'PRODUCTION_RESULT_LIBRARY_UNHEALTHY' }
    $expectedWriter = [int]$health.writer_pid
    $admission = Get-Content -LiteralPath (Join-Path $library 'review\e012-family0-stage5-production-admission-v02.json') -Raw | ConvertFrom-Json
    if ($admission.status -cne 'PRODUCTION_HANDOFF_ADMITTED' -or $admission.run_id -cne $run) {
        throw 'PRODUCTION_RESULT_ADMISSION_MISMATCH'
    }
    $lease = Get-Content -LiteralPath (Join-Path $custody 'lease.json') -Raw | ConvertFrom-Json
    $token = [IO.File]::ReadAllText((Join-Path $custody 'actor.secret')).Trim()
    $hostPath = Join-Path $base 'review\host-receipt.json'
    $hostBytes = [IO.File]::ReadAllBytes($hostPath)
    $hostReceipt = [Text.Encoding]::UTF8.GetString($hostBytes) | ConvertFrom-Json
    $report.host_receipt = Register-Artifact $hostBytes 'e012-production-host-execution-receipt'
    $report.host_disposition = $hostReceipt.status
    if ($hostReceipt.scope -cne 'production' -or $hostReceipt.status -cne 'PROTECTED_RECEIPT_READY_FOR_INDEPENDENT_ADJUDICATION') {
        throw 'PRODUCTION_WORKER_DID_NOT_COMPLETE'
    }
    Assert-PrivateDirectory $sealed
    $relayBytes = [IO.File]::ReadAllBytes((Join-Path $sealed 'relay-receipt.json'))
    if ((Hash-Bytes $relayBytes) -cne $hostReceipt.private_receipt_sha256) { throw 'PRODUCTION_PRIVATE_RECEIPT_DIGEST_MISMATCH' }
    $relay = [Text.Encoding]::UTF8.GetString($relayBytes) | ConvertFrom-Json
    if ($relay.scope -cne 'production' -or $relay.run_id -cne $run -or $relay.status -cne 'PROTECTED_EXECUTION_VERIFIED' -or
        $relay.checks_verified -ne 80 -or $relay.tasks_verified -ne 4 -or @($relay.exposures).Count -ne 4 -or !$relay.worker_cleaned_up) {
        throw 'PRODUCTION_PRIVATE_EXECUTION_RECEIPT_INVALID'
    }
    $report.private_relay_receipt = Register-Artifact $relayBytes 'e012-protected-stage5-relay-receipt'
    $report.private_outputs = @(foreach ($leaf in 'label-matrix.json','matrix-job-receipt.json','matrix-runner.log') {
        $data = [IO.File]::ReadAllBytes((Join-Path $sealed $leaf))
        if ((Hash-Bytes $data) -cne $relay.artifacts_sha256.$leaf) { throw 'PRODUCTION_PRIVATE_ARTIFACT_DIGEST_MISMATCH' }
        Register-Artifact $data ('e012-protected-stage5-'+$leaf)
    })
    $members = @($report.host_receipt.artifact_id,$report.private_relay_receipt.artifact_id)+@($report.private_outputs.artifact_id)
    $report.seal = Send-Ledger 'POST' '/v1/seals' ([ordered]@{actor='chief-kammi';request_id='e012-family0-production-v1:result-seal';
        parents=@($admission.admission_seal.root);direct_members=$members})
    $lineage = Send-Ledger 'GET' "/v1/seals/$($report.seal.root)/lineage" $null
    if ($lineage.root -cne $report.seal.root -or @($members | Where-Object {$_ -notin $lineage.closure}).Count) {
        throw 'PRODUCTION_RESULT_SEAL_READBACK_MISMATCH'
    }
    $report.independent_execution_checks = $relay.checks_verified
    $report.stage5_tasks_verified = $relay.tasks_verified
    $report.panel_exposures = @($relay.exposures).Count
    $report.status = 'STAGE5_LABEL_MATRIX_VERIFIED_AND_SEALED'
} catch {
    $e = $_.Exception.GetBaseException()
    $report.failure_code = if ($e.Message -cmatch '^[A-Z][A-Z_]{3,99}$') {$e.Message} else {$e.GetType().Name}
    $report.failure_line = $_.InvocationInfo.ScriptLineNumber
} finally {
    if ((Get-Variable -Name lease -ErrorAction SilentlyContinue) -and (Get-Variable -Name token -ErrorAction SilentlyContinue)) {
        try {
            $report.lease_release = Send-Ledger 'POST' "/v1/leases/$($lease.lease_id)/release" ([ordered]@{
                actor_id=$actor;fencing_token=$lease.fencing_token;request_id='e012-family0-production-v1:release-lease'}) $token
        } catch { $report.lease_release = 'REFUSED_OR_UNAVAILABLE' }
        $token = $null
    }
    $report.utc = [DateTime]::UtcNow.ToString('o')
    $file = [IO.File]::Open($review,'CreateNew','Write','None')
    try {
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes(($report|ConvertTo-Json -Depth 9)+"`n")
        $file.Write($bytes,0,$bytes.Length);$file.Flush($true)
    } finally { $file.Dispose() }
}
if ($report.status -ne 'STAGE5_LABEL_MATRIX_VERIFIED_AND_SEALED') { exit 1 }
