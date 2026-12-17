param([Parameter(Mandatory)][ValidateSet('control-success','control-child-failure','control-guard','control-finalization-failure','evidence_memory','receipt_algebra','geometric_restoration','numerical_bloodstream','continuity_ledger')][string]$Name)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$startTicks=[Diagnostics.Stopwatch]::GetTimestamp()
$self=[Diagnostics.Process]::GetCurrentProcess()
$supervisorStart=$self.TotalProcessorTime.TotalSeconds
$root=$PSScriptRoot
$runs=Join-Path $root 'runs-r4'
[IO.Directory]::CreateDirectory($runs)|Out-Null
function Write-NewJson($path,$value) {
  $bytes=[Text.UTF8Encoding]::new($false).GetBytes(($value|ConvertTo-Json -Depth 20 -Compress)+"`n")
  $f=[IO.FileStream]::new($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read,4096,[IO.FileOptions]::WriteThrough)
  try {$f.Write($bytes,0,$bytes.Length);$f.Flush($true)} finally {$f.Dispose()}
}
function Hash-File($path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
$order=@('control-success','control-child-failure','control-guard','control-finalization-failure','evidence_memory','receipt_algebra','geometric_restoration','numerical_bloodstream','continuity_ledger')
$lock=[IO.File]::Open((Join-Path $root 'ledger.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
$journal=$null
try {
  $index=[array]::IndexOf($order,$Name)
  $usedCpu=0.0;$usedWall=0.0
  foreach($dir in Get-ChildItem -LiteralPath $runs -Directory) {
    $reservation=Join-Path $dir.FullName 'reservation.json'
    if(!(Test-Path -LiteralPath $reservation)){throw "Incomplete reservation: $($dir.Name)"}
    $r=Get-Content -Raw -LiteralPath $reservation|ConvertFrom-Json
    $usedCpu+=[double]$r.cpu_limit_seconds;$usedWall+=[double]$r.wall_limit_seconds
  }
  for($i=0;$i -lt $index;$i++){
    $vpath=Join-Path (Join-Path $runs $order[$i]) 'verification.json'
    if(!(Test-Path -LiteralPath $vpath)){throw "Prior verification missing: $($order[$i])"}
    $v=Get-Content -Raw -LiteralPath $vpath|ConvertFrom-Json
    $jpath=Join-Path (Split-Path $vpath) 'journal.jsonl'
    if(!$v.verified -or $v.journal_sha256 -ne (Hash-File $jpath)){throw "Prior verification invalid: $($order[$i])"}
  }
  $cpuLimit=if($Name -eq 'continuity_ledger'){105.0}elseif($index -lt 4){12.0}else{60.0}
  $wallLimit=if($Name -eq 'continuity_ledger'){240.0}elseif($index -lt 4){30.0}else{120.0}
  if(1400+$usedCpu+$cpuLimit -gt 1800 -or 233+$usedWall+$wallLimit -gt 3600){throw 'Remaining campaign budget insufficient'}
  if((Get-PSDrive D).Free -lt 4GB){throw 'D: free space below 4 GiB'}
  $run=Join-Path $runs $Name
  if(Test-Path -LiteralPath $run){throw 'Run already exists; preserve it'}
  [IO.Directory]::CreateDirectory($run)|Out-Null
  $python='C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe'
  $archive='D:\1Download\CHIASMA-BCI02-passes-II-V-replay-v01.zip'
  $reservation=[ordered]@{name=$Name;utc=[DateTime]::UtcNow.ToString('o');cpu_limit_seconds=$cpuLimit;wall_limit_seconds=$wallLimit;prior_cpu_reserved=$usedCpu;prior_wall_reserved=$usedWall;prior_upper_cpu=1400;prior_upper_wall=233;python=$python;python_sha256=(Hash-File $python);runner_sha256=(Hash-File $PSCommandPath);native_sha256=(Hash-File (Join-Path $root 'RecoveryNative-R4.cs'));control_sha256=(Hash-File (Join-Path $root 'control.py'));archive_sha256=(Hash-File $archive);expenditure_sha256=(Hash-File (Join-Path $root 'EXPENDITURE-V04.json'))}
  Write-NewJson (Join-Path $run 'reservation.json') $reservation
  Add-Type -Path (Join-Path $root 'RecoveryNative-R4.cs')
  $journal=[RecoveryJournal]::new((Join-Path $run 'journal.jsonl'))
  $journal.Write('prelaunch_identity',($reservation|ConvertTo-Json -Depth 16 -Compress))
  if($reservation.archive_sha256 -ne '47f3d5250a847a14c27b182202920ba18136dbd6892dd28a258dad140db004fb'){throw 'Archive hash mismatch'}
  if([RecoveryNative]::GetActiveProcessorGroupCount() -ne 1 -or [RecoveryNative]::GetActiveProcessorCount(0xffff) -ne 16){throw 'Host topology changed'}
  $floor=6GB;$headroom=2GB+256MB
  for($i=0;$i -lt 5;$i++){
    $available=[RecoveryNative]::AvailableMemory()
    $journal.Write('preflight_sample',(@{sample=$i;available_ram_bytes=$available;required_bytes=$floor+$headroom;d_free_bytes=(Get-PSDrive D).Free}|ConvertTo-Json -Depth 16 -Compress))
    if($available -lt $floor+$headroom){throw 'Stable host memory admission failed'}
    Start-Sleep -Milliseconds 200
  }
  $journal.Write('resource_admitted',(@{ram_floor_bytes=$floor;headroom_bytes=$headroom;memory_limit_bytes=2GB;cpu_limit_seconds=$cpuLimit;wall_limit_seconds=$wallLimit;threads_limit=4;logical_processors=2;process_limit=1}|ConvertTo-Json -Depth 16 -Compress))
  $argsList=@();$expected=$null;$output=$null
  if($index -lt 4){
    $mode=$Name.Substring(8)
    $output=Join-Path $run 'control-output.json'
    $argsList=@('-E','-S','-B',(Join-Path $root 'control.py'),$mode,$output)
  } else {
    $inputDir=Join-Path $run 'input'
    [IO.Directory]::CreateDirectory($inputDir)|Out-Null
    $zip=[IO.Compression.ZipFile]::OpenRead($archive)
    try {
      $manifestEntry=$zip.GetEntry('MANIFEST.json')
      $reader=[IO.StreamReader]::new($manifestEntry.Open())
      try {$manifestText=$reader.ReadToEnd()} finally {$reader.Dispose()}
      $manifest=$manifestText|ConvertFrom-Json
      if($zip.Entries.Count -ne 11 -or $manifest.files.Count -ne 10){throw 'Unexpected archive members'}
      foreach($member in $manifest.files){
        if($member.name -notmatch '^chiasma_bci02_[a-z_]+(?:_results)?\.(py|json)$'){throw 'Invalid member name'}
        $entry=$zip.GetEntry($member.name)
        if(!$entry -or $entry.Length -ne $member.bytes){throw 'Member length mismatch'}
        $s=$entry.Open();$mem=[IO.MemoryStream]::new()
        try {$s.CopyTo($mem);$bytes=$mem.ToArray()} finally {$s.Dispose();$mem.Dispose()}
        $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
        if($hash -ne $member.sha256){throw 'Member hash mismatch'}
        if($member.name.EndsWith('.py')){[IO.File]::WriteAllBytes((Join-Path $inputDir $member.name),$bytes)}
        elseif($member.name -eq "chiasma_bci02_${Name}_results.json"){
          $expected=Join-Path $run 'expected.json';[IO.File]::WriteAllBytes($expected,$bytes)
        }
      }
    } finally {$zip.Dispose()}
    if(!$expected){throw 'Expected output not found'}
    $output=Join-Path $inputDir "chiasma_bci02_${Name}_results.json"
    $argsList=@('-E','-S','-B',(Join-Path $inputDir "chiasma_bci02_${Name}.py"))
  }
  $journal.Write('execution_plan',(@{name=$Name;arguments=$argsList;expected_sha256=if($expected){Hash-File $expected}else{$null};output=$output}|ConvertTo-Json -Depth 16 -Compress))
  $inject=if($Name -eq 'control-guard'){0.3}else{0.0}
  $result=[RecoveryNative]::Run($journal,$python,[string[]]$argsList,$run,(Join-Path $run 'stdout.log'),(Join-Path $run 'stderr.log'),$cpuLimit,$wallLimit,$startTicks,$supervisorStart,$floor,[ulong](2GB),$inject)
  if($result.CpuSeconds -gt $cpuLimit -or $result.WallSeconds -gt $wallLimit){throw 'Post-exit resource ceiling exceeded'}
  if($Name -eq 'control-child-failure'){
    if($result.ExitCode -ne 23 -or $result.Guard){throw 'Child failure control unexpected'}
    $outcome='EXPECTED_CHILD_FAILURE'
  } elseif($Name -eq 'control-guard'){
    if($result.Guard -ne 'INJECTED_GUARD'){throw 'Guard control unexpected'}
    $outcome='EXPECTED_GUARD_TERMINATION'
  } else {
    if($result.ExitCode -ne 0 -or $result.Guard){throw 'Execution failed'}
    if(!(Test-Path -LiteralPath $output)){throw 'Output missing'}
    $actualHash=Hash-File $output
    if($expected){
      $expectedHash=Hash-File $expected
      $actualText=[IO.File]::ReadAllText($output).Replace("`r`n","`n")
      $expectedText=[IO.File]::ReadAllText($expected).Replace("`r`n","`n")
      if(![string]::Equals($actualText,$expectedText,[StringComparison]::Ordinal)){throw 'Historical output differs from frozen expected text after CRLF normalization'}
    } else {
      $expectedHash=$null
      $control=Get-Content -Raw -LiteralPath $output|ConvertFrom-Json
      if($control.control -ne 'ok'){throw 'Control output mismatch'}
    }
    $journal.Write('output_reconciled',(@{actual_sha256=$actualHash;expected_sha256=$expectedHash;comparison='UTF8_CRLF_TO_LF';match=$true}|ConvertTo-Json -Depth 16 -Compress))
    if($Name -eq 'control-finalization-failure'){
      $journal.Write('finalization_failure',(@{injected=$true;message='Deliberate report assembly failure after durable output receipt'}|ConvertTo-Json -Depth 16 -Compress))
      $outcome='EXPECTED_FINALIZATION_FAILURE'
    } else {$outcome='COMPLETED_RECONCILED'}
  }
  $journal.Write('run_closed',(@{outcome=$outcome}|ConvertTo-Json -Depth 16 -Compress))
  Write-Output "$Name : $outcome"
} catch {
  if($journal){try{$journal.Write('run_failed',(@{message=$_.Exception.Message}|ConvertTo-Json -Compress));$journal.Write('run_closed', '{"outcome":"FAILED"}')}catch{}}
  throw
} finally {
  if($journal){$journal.Dispose()}
  $lock.Dispose()
}