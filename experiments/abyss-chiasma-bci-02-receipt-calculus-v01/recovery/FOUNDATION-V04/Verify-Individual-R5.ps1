param([Parameter(Mandatory)][string]$Name)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
$allowed=@('control-success','control-child-failure','control-guard','control-finalization-failure','evidence_memory','receipt_algebra','geometric_restoration','numerical_bloodstream','continuity_ledger')
if($Name -notin $allowed){throw 'Unknown run'}
$run=Join-Path (Join-Path $root 'runs-r4') $Name
$destination=Join-Path $run 'verification.json'
if(Test-Path -LiteralPath $destination){throw 'Verification already exists'}
function Digest([byte[]]$bytes){[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()}
function FileDigest($path){Digest ([IO.File]::ReadAllBytes($path))}
function Require($condition,$message){if(!$condition){throw $message}}
$res=Get-Content -Raw -LiteralPath (Join-Path $run 'reservation.json')|ConvertFrom-Json
$journalPath=Join-Path $run 'journal.jsonl'
$lines=[IO.File]::ReadAllLines($journalPath)
$prior='0'*64;$number=0;$events=@()
foreach($line in $lines){
  $e=$line|ConvertFrom-Json
  $number++
  Require ($e.sequence -eq $number -and $e.previous_sha256 -eq $prior) 'Journal sequence mismatch'
  $text="$number`n$prior`n$($e.kind)`n$($e.payload_json)"
  Require ((Digest ([Text.Encoding]::UTF8.GetBytes($text))) -eq $e.sha256) 'Journal hash mismatch'
  $prior=$e.sha256
  $events+=@{kind=$e.kind;data=($e.payload_json|ConvertFrom-Json)}
}
function One($kind){
  $matches=@($events|Where-Object {$_.kind -eq $kind})
  Require ($matches.Count -eq 1) "Expected one $kind"
  $matches[0].data
}
Require (@($events|Where-Object {$_.kind -in @('run_failed','launcher_failure')}).Count -eq 0) 'Failure event'
$identity=One 'prelaunch_identity'
Require ($identity.name -eq $Name -and $identity.runner_sha256 -eq $res.runner_sha256 -and $identity.native_sha256 -eq $res.native_sha256) 'Identity mismatch'
Require ((FileDigest (Join-Path $root 'Invoke-Individual-R5.ps1')) -eq $res.runner_sha256) 'Runner changed'
Require ((FileDigest (Join-Path $root 'RecoveryNative-R4.cs')) -eq $res.native_sha256) 'Native changed'
Require ((FileDigest (Join-Path $root 'control.py')) -eq $res.control_sha256) 'Control changed'
$pre=@($events|Where-Object {$_.kind -eq 'preflight_sample'})
Require ($pre.Count -eq 5) 'Missing preflight samples'
foreach($p in $pre){Require ($p.data.available_ram_bytes -ge (6GB+2GB+256MB) -and $p.data.d_free_bytes -ge 4GB) 'Preflight resource violation'}
$admit=One 'resource_admitted'
Require ($admit.threads_limit -eq 4 -and $admit.logical_processors -eq 2 -and $admit.ram_floor_bytes -eq 6GB -and $admit.memory_limit_bytes -eq 2GB) 'Admission contract mismatch'
$suspended=One 'process_suspended'
Require ($suspended.affinity_mask -eq $suspended.effective_mask -and $suspended.job_active_process_limit -eq 1) 'Suspension contract mismatch'
$mask=[Convert]::ToUInt64($suspended.effective_mask,16)
$bits=0;while($mask){$bits++;$mask=$mask -band ($mask-1)}
Require ($bits -eq 2) 'Affinity does not contain two processors'
$null=One 'process_resumed'
$samples=@($events|Where-Object {$_.kind -eq 'process_sample'})
Require ($samples.Count -gt 0) 'No process samples'
foreach($s in $samples){
  $d=$s.data
  Require ($d.threads -le 4 -and $d.active_job_processes -le 1 -and $d.rss_bytes -le 2GB -and $d.available_ram_bytes -ge 6GB -and $d.affinity_mask -eq $suspended.effective_mask) 'Sample violated resource contract'
}
$exit=One 'process_exit'
Require ($exit.job_total_processes -eq 1 -and $exit.job_active_processes -eq 0 -and $exit.total_cpu_seconds -le $res.cpu_limit_seconds -and $exit.wall_seconds -le $res.wall_limit_seconds) 'Exit resource contract violated'
$closed=One 'run_closed'
$actualHash=$null;$expectedHash=$null
if($Name -eq 'control-child-failure'){
  Require ($exit.exit_code -eq 23 -and !$exit.guard -and $closed.outcome -eq 'EXPECTED_CHILD_FAILURE') 'Child control failed'
} elseif($Name -eq 'control-guard'){
  $guard=One 'guard_decision'
  Require ($exit.guard -eq 'INJECTED_GUARD' -and $guard.reason -eq 'INJECTED_GUARD' -and $closed.outcome -eq 'EXPECTED_GUARD_TERMINATION') 'Guard control failed'
} else {
  Require ($exit.exit_code -eq 0 -and !$exit.guard) 'Unexpected process failure'
  $reconciled=One 'output_reconciled'
  Require ($reconciled.match) 'Output not reconciled'
  if($Name -like 'control-*'){
    $actualHash=FileDigest (Join-Path $run 'control-output.json')
    $control=Get-Content -Raw -LiteralPath (Join-Path $run 'control-output.json')|ConvertFrom-Json
    Require ($control.control -eq 'ok') 'Control content mismatch'
  } else {
    $actualHash=FileDigest (Join-Path $run "input/chiasma_bci02_${Name}_results.json")
    $expectedHash=FileDigest (Join-Path $run 'expected.json')
    $actualText=[IO.File]::ReadAllText((Join-Path $run "input/chiasma_bci02_${Name}_results.json")).Replace("`r`n","`n")
    $expectedText=[IO.File]::ReadAllText((Join-Path $run 'expected.json')).Replace("`r`n","`n")
    Require ([string]::Equals($actualText,$expectedText,[StringComparison]::Ordinal) -and $expectedHash -eq $reconciled.expected_sha256 -and $reconciled.comparison -eq 'UTF8_CRLF_TO_LF') 'Frozen result mismatch'
  }
  Require ($actualHash -eq $reconciled.actual_sha256) 'Output receipt hash mismatch'
  if($Name -eq 'control-finalization-failure'){
    $failure=One 'finalization_failure'
    Require ($failure.injected -and $closed.outcome -eq 'EXPECTED_FINALIZATION_FAILURE') 'Finalization control failed'
  } else {Require ($closed.outcome -eq 'COMPLETED_RECONCILED') 'Unexpected outcome'}
}
$receipt=[ordered]@{schema='CHIASMA-BCI02-V04-INDEPENDENT-RECEIPT';name=$Name;verified=$true;outcome=$closed.outcome;journal_sha256=(FileDigest $journalPath);journal_terminal_sha256=$prior;reservation_sha256=(FileDigest (Join-Path $run 'reservation.json'));verifier_sha256=(FileDigest $PSCommandPath);actual_sha256=$actualHash;expected_sha256=$expectedHash;sample_count=$samples.Count;cpu_seconds=$exit.total_cpu_seconds;wall_seconds=$exit.wall_seconds;utc=[DateTime]::UtcNow.ToString('o')}
$bytes=[Text.UTF8Encoding]::new($false).GetBytes(($receipt|ConvertTo-Json -Depth 8 -Compress)+"`n")
$f=[IO.FileStream]::new($destination,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read,4096,[IO.FileOptions]::WriteThrough)
try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
Write-Output "$Name verified"
