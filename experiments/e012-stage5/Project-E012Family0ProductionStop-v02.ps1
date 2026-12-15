#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Production-v01'
$result = Join-Path $root 'worker-result'
$sealedFailure = Join-Path $root 'custody\production-failure-v02'
$review = 'C:\ProgramData\Kammi-Library-Custody-v03\review\e012-family0-stage5-production-stop-projection-v02.json'
$hostReceipt = Join-Path $root 'review\host-receipt.json'
$helper = Join-Path $root 'runtime\Stage5WindowsRelay-v12.cs'
$hostDigest = '35970AE37A28321346A6E6A808AD4A2373C4E2E17E9D206460AF89765A721A12'

function Assert-DirectoryPath([string]$Path) {
    for ($item=Get-Item -LiteralPath $Path -Force; $null -ne $item; $item=$item.Parent) {
        if (($item -isnot [IO.DirectoryInfo]) -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'PRODUCTION_FAILURE_PATH_NOT_PLAIN'
        }
    }
}

function Copy-PrivateFile([string]$InputPath,[string]$OutputName,[long]$Limit) {
    $destination = Join-Path $sealedFailure $OutputName
    $copy = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($result,$InputPath,$destination,$Limit)
    [pscustomobject]@{path=$destination;sha256=$copy.Sha256.ToLowerInvariant();bytes=$copy.Bytes}
}

function Classify-Log([string]$LogPath,[string]$Kind) {
    $text = [IO.File]::ReadAllText($LogPath)
    if ($Kind -in 'visible','hidden') {
        $summary = [regex]::Matches($text,'(?m)^test result: (ok|FAILED)\. ([0-9]+) passed; ([0-9]+) failed; ([0-9]+) ignored; ([0-9]+) measured; ([0-9]+) filtered out')
        if ($summary.Count -eq 1) {
            $parts = $summary[0].Groups
            if ([long]$parts[2].Value + [long]$parts[3].Value -lt 1 -or
                [long]$parts[4].Value + [long]$parts[5].Value + [long]$parts[6].Value -ne 0) {
                return 'UNACCEPTABLE_TEST_SUMMARY'
            }
            $names = [regex]::Matches($text,'(?m)^test (.+) \.\.\. (ok|FAILED)\s*$')
            if ($names.Count -ne ([long]$parts[2].Value + [long]$parts[3].Value)) { return 'TEST_CASE_SUMMARY_MISMATCH' }
            return 'WELL_FORMED_TEST_SUMMARY'
        }
        if ($summary.Count -gt 1) { return 'MULTIPLE_TEST_SUMMARIES' }
    }
    if ($text -match '(?im)(out of memory|memory allocation of .* failed|LNK1102)') {return 'PROCESS_MEMORY_ERROR'}
    if ($text -match '(?im)(no matching package named|attempting to make an HTTP request.*offline|could not find .* registry)') {return 'OFFLINE_DEPENDENCY_ERROR'}
    if ($text -match '(?im)(being used by another process|sharing violation|STATUS_SHARING_VIOLATION)') {return 'WINDOWS_FILE_SHARING_ERROR'}
    if ($text -match '(?im)(Access is denied|Permission denied|os error 5\b)') {return 'FILESYSTEM_ACCESS_ERROR'}
    if ($text -match '(?im)(file name or extension is too long|os error 206\b|path too long)') {return 'WINDOWS_PATH_LENGTH_ERROR'}
    if ($text -match '(?im)(error LNK[0-9]{4}|linking with .* failed|linker .* not found)') {return 'LINKER_ERROR'}
    if ($text -match '(?m)^error\[E[0-9]{4}\]') {return 'RUST_COMPILE_ERROR'}
    if ($text -match '(?im)(could not compile|could not execute process|process did not exit successfully)') {return 'COMPILER_OR_COMMAND_ERROR'}
    if ($text -match '(?im)(patch failed|patch does not apply|error: corrupt patch)') {return 'PATCH_APPLICATION_ERROR'}
    if ($Kind -in 'visible','hidden') {return 'TEST_SUMMARY_MISSING'}
    if (!$text.Trim()) {return 'EMPTY_PREFLIGHT_LOG'}
    return 'OTHER_PREFLIGHT_LOG'
}

$report = [ordered]@{schema='kammi.e012.family0.production-stop-projection.v2';status='INCOMPLETE';
    raw_log_content_released=$false;host_receipt_sha256=$hostDigest.ToLowerInvariant();
    protected_panel_payloads_reopened=$false;counts=[ordered]@{}}
if (Test-Path -LiteralPath $review) { throw 'PRODUCTION_FAILURE_PROJECTION_ALREADY_EXISTS' }
try {
    if ((Get-FileHash -LiteralPath $hostReceipt).Hash -cne $hostDigest -or
        (Get-FileHash -LiteralPath $helper).Hash -cne 'C5ADFB2E83CDAECE30884379A900B63AE5046C279D1A3B9F754120C94A212526') {
        throw 'PRODUCTION_FAILURE_PROJECTION_SOURCE_MISMATCH'
    }
    $hostRecord = Get-Content -LiteralPath $hostReceipt -Raw | ConvertFrom-Json
    if ($hostRecord.status -cne 'INCOMPLETE' -or $hostRecord.stage -cne 'WORKER' -or $hostRecord.worker_task_result -ne 2) {
        throw 'PRODUCTION_FAILURE_PROJECTION_SCOPE_MISMATCH'
    }
    Assert-DirectoryPath $result
    Assert-DirectoryPath (Join-Path $root 'custody')
    $parentSecurity = Get-Acl -LiteralPath (Join-Path $root 'custody')
    if (!$parentSecurity.AreAccessRulesProtected) { throw 'PRODUCTION_FAILURE_CUSTODY_INHERITANCE' }
    if (Test-Path -LiteralPath $sealedFailure) { throw 'PRODUCTION_FAILURE_COPIES_EXIST' }
    $null = [IO.Directory]::CreateDirectory($sealedFailure)
    Add-Type -Language CSharp -TypeDefinition ([IO.File]::ReadAllText($helper))
    $jobFile = Copy-PrivateFile (Join-Path $result 'matrix-job-receipt.json') 'matrix-job-receipt.json' 65536
    $identityFile = Copy-PrivateFile (Join-Path $result 'worker-identity.json') 'worker-identity.json' 65536
    $job = [IO.File]::ReadAllText($jobFile.path) | ConvertFrom-Json
    $identity = [IO.File]::ReadAllText($identityFile.path) | ConvertFrom-Json
    if ($job.exit_code -ne 2 -or $identity.exit_code -ne 2 -or $identity.worker_sid -cne $hostRecord.worker_sid -or
        $job.accounting.active_processes_after_cleanup -ne 0) { throw 'PRODUCTION_FAILURE_RECEIPT_BINDING_MISMATCH' }
    $report.job = [ordered]@{exit_code=$job.exit_code;timed_out=$job.timed_out;elapsed_ms=$job.elapsed_ms;
        active_after_cleanup=$job.accounting.active_processes_after_cleanup;peak_job_memory_bytes=$job.accounting.peak_job_memory_bytes;
        receipt_sha256=$jobFile.sha256;worker_identity_sha256=$identityFile.sha256}
    $runner = Copy-PrivateFile (Join-Path $result 'matrix-runner.log') 'matrix-runner.log' 65536
    $report.runner_emitted_generic_stop = [IO.File]::ReadAllText($runner.path).Trim() -ceq 'Stage 5 stopped; see the protected logs.'
    $outRoot = Join-Path $result 'matrix-output'
    Assert-DirectoryPath $outRoot
    $directories = @(Get-ChildItem -LiteralPath $outRoot -Directory -Force | Sort-Object CreationTimeUtc,Name)
    if ($directories.Count -lt 1 -or $directories.Count -gt 40) { throw 'PRODUCTION_FAILURE_VARIANT_COUNT_OUT_OF_RANGE' }
    $report.matrix_rows_started = $directories.Count
    $number = 0
    foreach ($dir in $directories) {
        $number++
        if ($dir.Name -cnotmatch '^[a-f0-9]{32}-(reference|candidate-ordinal-[0-3])-r[12]$' -or
            ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'PRODUCTION_FAILURE_VARIANT_PATH_INVALID' }
        foreach ($phase in 'source','apply-check','apply','visible','hidden') {
            $source = Join-Path $dir.FullName ($phase+'.log')
            if (!(Test-Path -LiteralPath $source -PathType Leaf)) { continue }
            $copied = Copy-PrivateFile $source "$number-$phase.log" 4194304
            $classification = Classify-Log $copied.path $phase
            if (!$report.counts.Contains($classification)) { $report.counts[$classification]=0 }
            $report.counts[$classification]++
            $report.last_observed_phase = $phase
            $report.last_log_class = $classification
        }
    }
    $report.private_complete_label_matrix_exists = Test-Path -LiteralPath (Join-Path $outRoot 'label-matrix.json') -PathType Leaf
    $report.status = 'PRODUCTION_STOP_PROJECTED'
} catch {
    $e=$_.Exception.GetBaseException()
    $report.failure_code=if($e.Message -cmatch '^[A-Z][A-Z_]{3,100}$'){$e.Message}else{$e.GetType().Name}
    $report.failure_line=$_.InvocationInfo.ScriptLineNumber
} finally {
    $report.utc=[DateTime]::UtcNow.ToString('o')
    $f=[IO.File]::Open($review,'CreateNew','Write','None')
    try{$bytes=[Text.UTF8Encoding]::new($false).GetBytes(($report|ConvertTo-Json -Depth 7)+"`n");$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}
    finally{$f.Dispose()}
}
if($report.status -cne 'PRODUCTION_STOP_PROJECTED'){exit 1}
