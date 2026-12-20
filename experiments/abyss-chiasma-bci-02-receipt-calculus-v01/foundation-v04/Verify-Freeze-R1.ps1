$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$workspace=Split-Path $root
function Hash($p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Check($ok,$message){if(!$ok){throw $message}}
$prep=Join-Path $workspace 'results/FOUNDATION-PREPARATION-SEAL-MANIFEST-V01.json'
Check ((Hash $prep) -eq 'b4cfa394d4ecfb20e0b87a1c6838c1c23e41ec3b02dfa059b9d1e2a9f4ed6545') 'Preparation seal mismatch'
$pm=Get-Content -Raw $prep|ConvertFrom-Json
foreach($entry in $pm.immutable_preparation_artifacts){
 $path=Join-Path $workspace $entry.path
 Check ((Hash $path) -eq $entry.sha256 -and (Get-Item $path).Length -eq $entry.bytes) "Preparation artifact changed: $path"
}
$old=Get-Content -Raw (Join-Path $workspace 'results/FOUNDATION-CONTINUATION-ARTIFACT-MANIFEST-V03.json')|ConvertFrom-Json
foreach($entry in $old.artifacts){
 $path=Join-Path $workspace $entry.path
 Check ((Hash $path) -eq $entry.sha256 -and (Get-Item $path).Length -eq $entry.bytes) "V03 artifact changed: $path"
}
$pin=Get-Content -Raw (Join-Path $root 'notebook-pins.json')|ConvertFrom-Json
foreach($p in $pin){
 $path=Join-Path $root ($p.id+'.txt')
 Check ((Hash $path) -eq $p.sha256 -and (Get-Item $path).Length -eq $p.bytes -and $p.current) "Notebook mismatch: $($p.id)"
}
$manifest=Get-Content -Raw (Join-Path $root 'populations/MANIFEST.json')|ConvertFrom-Json
Check ($manifest.seed -eq 20261224 -and $manifest.generator_sha256 -eq (Hash (Join-Path $root 'freeze.py'))) 'Generator identity mismatch'
foreach($property in $manifest.files.PSObject.Properties){
 $name=$property.Name
 $entry=$property.Value;$path=Join-Path (Join-Path $root 'populations') $name
 Check ((Hash $path) -eq $entry.sha256 -and (Get-Item $path).Length -eq $entry.bytes) "Population mismatch: $name"
}
function Lines($p){$r=[IO.File]::OpenText($p);$n=0;try{while($null -ne $r.ReadLine()){$n++}}finally{$r.Dispose()};$n}
$counts=@{'finite'=64;'finite-expected'=64;'geometry'=48;'geometry-expected'=48;'composition'=4096;'composition-expected'=4096;'integrated'=8192;'integrated-expected'=8192;'numerical-index'=12288;'numerical-expected'=12288}
foreach($name in $counts.Keys){
 Check ((Lines (Join-Path $root "populations/$name.jsonl")) -eq $counts[$name]) "Count mismatch: $name"
}
$replay=Get-ChildItem (Join-Path $workspace 'recovery/FOUNDATION-V04/runs-r4') -Directory
foreach($run in $replay){
 $v=Get-Content -Raw (Join-Path $run.FullName 'verification.json')|ConvertFrom-Json
 Check ($v.verified -and $v.journal_sha256 -eq (Hash (Join-Path $run.FullName 'journal.jsonl'))) "Replay receipt mismatch: $($run.Name)"
}
$result=[ordered]@{schema='BCI02-PHASE-A-INDEPENDENT-FREEZE-VERIFICATION-V04';preparation_seal_sha256=(Hash $prep);preparation_artifacts=$pm.immutable_preparation_artifacts.Count;v03_artifacts=$old.artifacts.Count;notebook_payloads=$pin.Count;population_files=@($manifest.files.PSObject.Properties).Count;population_manifest_sha256=(Hash (Join-Path $root 'populations/MANIFEST.json'));named_controls_sha256=(Hash (Join-Path $root 'named-confirmation-v04.json'));counts=$counts;verified_replay_and_control_receipts=$replay.Count;all_match=$true;qualification='HOLD'}
$dest=Join-Path $root 'FREEZE-VERIFICATION-V04.json'
$f=[IO.FileStream]::new($dest,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read,4096,[IO.FileOptions]::WriteThrough)
try{$b=[Text.UTF8Encoding]::new($false).GetBytes(($result|ConvertTo-Json -Depth 10));$f.Write($b,0,$b.Length);$f.Flush($true)}finally{$f.Dispose()}
Write-Output 'Independent freeze verification passed'
