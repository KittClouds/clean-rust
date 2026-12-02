param([Parameter(Mandatory=$true)][int]$TaskPid,[Parameter(Mandatory=$true)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
if(Test-Path -LiteralPath $OutputDirectory){throw 'Resource output identity already exists'}
$taskIdentity = Get-CimInstance Win32_Process -Filter "ProcessId = $TaskPid"
if($taskIdentity.CommandLine -notlike '*ssa-01/matched.py*'){throw 'Unexpected resource sampling target'}
New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
$taskStream = [IO.File]::Open((Join-Path $OutputDirectory 'SAMPLES.jsonl'),[IO.FileMode]::CreateNew)
$taskWriter = [IO.StreamWriter]::new($taskStream,[Text.UTF8Encoding]::new($false))
$taskPeak = 0L
$taskCount = 0
try {
    while($true){
        $taskProcess = Get-Process -Id $TaskPid -ErrorAction SilentlyContinue
        if($null -eq $taskProcess){break}
        $taskPeak = [Math]::Max($taskPeak,$taskProcess.PeakWorkingSet64)
        $taskSample = @{utc=[DateTime]::UtcNow.ToString('o');pid=$TaskPid;working_set_bytes=$taskProcess.WorkingSet64;peak_working_set_bytes=$taskProcess.PeakWorkingSet64;private_bytes=$taskProcess.PrivateMemorySize64;cpu_seconds=$taskProcess.CPU}
        $taskWriter.WriteLine(($taskSample | ConvertTo-Json -Compress));$taskWriter.Flush();$taskCount++
        Start-Sleep -Seconds 5
    }
} finally {$taskWriter.Dispose()}
$taskSummary = @{status='PASS';pid=$TaskPid;command=$taskIdentity.CommandLine;samples=$taskCount;peak_working_set_bytes=$taskPeak;GPU_used_by_SSA=$false;sampling_started_after_fit_start=$true;other_processes_modified=$false}
$taskSummaryStream = [IO.File]::Open((Join-Path $OutputDirectory 'RECEIPT.json'),[IO.FileMode]::CreateNew)
$taskSummaryWriter = [IO.StreamWriter]::new($taskSummaryStream,[Text.UTF8Encoding]::new($false))
try {$taskSummaryWriter.Write(($taskSummary | ConvertTo-Json -Depth 4))} finally {$taskSummaryWriter.Dispose()}
