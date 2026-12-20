param([string]$WorkspaceRoot='C:\code land\clean-rust')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath $WorkspaceRoot).Path
$out=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01\attempts\a005'
$g0=Join-Path $out 'G0-PREFLIGHT.json'
$g0Expected='2417d7af78bbef38e3cfe9c87253606e4ee78e021fcce439f2724e88143f27d5'
$receipt=Join-Path $out 'G0-EXECUTABLE-RECONCILIATION.json'
$sidecar="$receipt.sha256"
if(Test-Path -LiteralPath $receipt){throw "Append-only reconciliation already exists: $receipt"}
function Sha([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
if((Sha $g0) -ne $g0Expected){throw 'Original G0 preflight changed'}
$pkg=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$manifestPaths=@(
 (Join-Path $pkg 'attempts\a001\A001-ARTIFACT-MANIFEST.json'),
 (Join-Path $pkg 'attempts\a002\A002-ARTIFACT-MANIFEST-REVISION-03.json'),
 (Join-Path $pkg 'attempts\a003\revision02\A003-R02-ARTIFACT-MANIFEST.json'),
 (Join-Path $pkg 'attempts\a004\A004-ARTIFACT-MANIFEST.json')
)
$rows=[System.Collections.Generic.List[object]]::new()
foreach($manifestPath in $manifestPaths){
 $manifest=Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
 foreach($row in @($manifest.artifacts | Where-Object {$_.path -like 'G:/mnemosyne-bc01-target/mnemosyne_bc01_a00*.exe'})){
  $path=$row.path.Replace('/','\')
  if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw "Prior executable missing: $($row.path)"}
  $item=Get-Item -LiteralPath $path
  $hash=Sha $path
  if($item.Length -ne [long]$row.bytes -or $hash -ne [string]$row.sha256){throw "Prior executable custody mismatch: $($row.path)"}
  $rows.Add([ordered]@{path=[string]$row.path;bytes=[long]$item.Length;sha256=$hash})
 }
}
if($rows.Count -ne 7){throw "Expected 7 manifested prior binaries; independently resolved $($rows.Count)"}
$g0Doc=Get-Content -LiteralPath $g0 -Raw | ConvertFrom-Json
$doc=[ordered]@{
 schema='mnemosyne-bc01-a005-g0-executable-reconciliation-v1'
 attempt='mnemosyne-bc01-a005'
 status='passed'
 scientific_qualification='HOLD'
 original_g0_sha256=$g0Expected
 original_reported_prior_executables=$g0Doc.verified_counts.prior_executables
 interpretation='The original count is the four manifest groups; independently flattening their artifact rows yields and verifies all seven prior a001-a004 executables.'
 independently_verified_executable_count=$rows.Count
 executables=$rows.ToArray()
}
[IO.File]::WriteAllText($receipt,(($doc|ConvertTo-Json -Depth 8 -Compress)+"`n"),[Text.UTF8Encoding]::new($false))
$hash=Sha $receipt
[IO.File]::WriteAllText($sidecar,"$hash  G0-EXECUTABLE-RECONCILIATION.json`n",[Text.UTF8Encoding]::new($false))
Write-Output "G0 binary reconciliation passed: $($rows.Count) prior executables; receipt sha256=$hash"
