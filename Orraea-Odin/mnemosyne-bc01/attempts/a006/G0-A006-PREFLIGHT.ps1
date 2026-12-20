param([string]$WorkspaceRoot='C:\code land\clean-rust')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath $WorkspaceRoot).Path
$pkg=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$out=Join-Path $pkg 'attempts\a006'
$prior=Join-Path $pkg 'attempts\a005'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$receipt=Join-Path $out 'G0-PREFLIGHT.json'
$digestPath="$receipt.sha256"
if((Test-Path $receipt) -or (Test-Path $digestPath)){throw 'A006 G0 is append-only and already exists'}
$script:rows=[System.Collections.Generic.List[object]]::new()
$script:seen=@{}
function Hash-File([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Resolve-Recorded([string]$Path){$normalized=$Path.Replace('/','\');if($normalized -match '^[A-Za-z]:\\'){return $normalized};return Join-Path $repo $normalized}
function Add-Verified([string]$Path,[long]$Bytes,[string]$Digest,[string]$Group){
 $full=Resolve-Recorded $Path
 if(-not(Test-Path -LiteralPath $full -PathType Leaf)){throw "Frozen file missing: $Path"}
 $item=Get-Item -LiteralPath $full;$hash=Hash-File $full
 if($item.Length -ne $Bytes -or $hash -ne $Digest.ToLowerInvariant()){throw "Frozen file mismatch: $Path"}
 $key=$Path.Replace('\','/')
 if($script:seen.ContainsKey($key)){if($script:seen[$key] -ne $hash){throw "Conflicting frozen identity for $Path"};return}
 $script:seen[$key]=$hash
 $script:rows.Add([ordered]@{path=$key;bytes=[long]$item.Length;sha256=$hash;group=$Group})
}
function Walk-G0($Node,[string]$Group){
 if($null -eq $Node){return}
 if($Node.PSObject.Properties.Name -contains 'path'){Add-Verified ([string]$Node.path) ([long]$Node.bytes) ([string]$Node.sha256) $Group;return}
 if($Node -is [System.Collections.IEnumerable] -and $Node -isnot [string]){foreach($item in $Node){Walk-G0 $item $Group};return}
 foreach($prop in $Node.PSObject.Properties){Walk-G0 $prop.Value $Group}
}
function Verify-ManifestRows($Rows,[string]$Group){foreach($row in $Rows){Add-Verified ([string]$row.path) ([long]$row.bytes) ([string]$row.sha256) $Group}}

$a005G0=Join-Path $prior 'G0-PREFLIGHT.json'
$a005Recon=Join-Path $prior 'G0-EXECUTABLE-RECONCILIATION.json'
$a005Source=Join-Path $prior 'A005-SOURCE-MANIFEST.json'
$a005Artifact=Join-Path $prior 'A005-ARTIFACT-MANIFEST.json'
$a005Addendum=Join-Path $prior 'A005-ARTIFACT-MANIFEST-ADDENDUM-02.json'
$a005Receipt=Join-Path $prior 'A005-RECEIPT.json'
foreach($p in @($a005G0,$a005Recon,$a005Source,$a005Artifact,$a005Addendum,$a005Receipt)){if(-not(Test-Path $p -PathType Leaf)){throw "Required a005 record missing: $p"}}
$g0Doc=Get-Content $a005G0 -Raw|ConvertFrom-Json
$reconDoc=Get-Content $a005Recon -Raw|ConvertFrom-Json
foreach($group in $g0Doc.verified_sets.PSObject.Properties){Walk-G0 $group.Value "inherited_$($group.Name)"}
Add-Verified 'Orraea-Odin/mnemosyne-bc01/attempts/a005/G0-PREFLIGHT.json' (Get-Item $a005G0).Length (Hash-File $a005G0) 'a005_g0_receipt'
Add-Verified 'Orraea-Odin/mnemosyne-bc01/attempts/a005/G0-EXECUTABLE-RECONCILIATION.json' (Get-Item $a005Recon).Length (Hash-File $a005Recon) 'a005_binary_reconciliation'
Add-Verified 'Orraea-Odin/mnemosyne-bc01/attempts/a005/A005-SOURCE-MANIFEST.json' (Get-Item $a005Source).Length (Hash-File $a005Source) 'a005_source_manifest'
Add-Verified 'Orraea-Odin/mnemosyne-bc01/attempts/a005/A005-ARTIFACT-MANIFEST.json' (Get-Item $a005Artifact).Length (Hash-File $a005Artifact) 'a005_artifact_manifest'
Add-Verified 'Orraea-Odin/mnemosyne-bc01/attempts/a005/A005-ARTIFACT-MANIFEST-ADDENDUM-02.json' (Get-Item $a005Addendum).Length (Hash-File $a005Addendum) 'a005_addendum_manifest'
Add-Verified 'Orraea-Odin/mnemosyne-bc01/attempts/a005/A005-RECEIPT.json' (Get-Item $a005Receipt).Length (Hash-File $a005Receipt) 'a005_receipt'
foreach($side in @("$a005G0.sha256","$a005Recon.sha256","$a005Source.sha256","$a005Artifact.sha256","$a005Addendum.sha256","$a005Receipt.sha256")){if(Test-Path $side){Add-Verified (Resolve-Path $side).Path (Get-Item $side).Length (Hash-File $side) 'a005_hash_sidecar'}}
$sourceDoc=Get-Content $a005Source -Raw|ConvertFrom-Json
$artifactDoc=Get-Content $a005Artifact -Raw|ConvertFrom-Json
$addendumDoc=Get-Content $a005Addendum -Raw|ConvertFrom-Json
Verify-ManifestRows $sourceDoc.source_and_build_files 'a005_source_and_binaries'
Verify-ManifestRows $artifactDoc.artifacts 'a005_artifacts'
Verify-ManifestRows $addendumDoc.artifacts 'a005_addendum_artifacts'
$readme='Orraea-Odin/mnemosyne-bc01/README.md'
Add-Verified $readme 2024 '64969c933a5061301e0de7934478d2467360d36fcb72aa20973a5b328481a8b1' 'frozen_readme'
$receiptDoc=[ordered]@{
 schema='mnemosyne-bc01-a006-g0-preflight-v1'
 attempt='mnemosyne-bc01-a006'
 authority='proposed'
 scientific_qualification='HOLD'
 status='passed'
 verified_file_rows=$script:rows.Count
 a005_g0_rows=203
 a005_prior_executables_verified=[int]$reconDoc.independently_verified_executable_count
 a005_notebook_revision='r-orraenix-705c1316e3a4f371ed2b0d60f4a1948e50e22b6cd81222b298add4f8ff1c8897'
 a005_library_commit='c-lib-f40cd6e37402991f4ae8beb66be89e8ae56f4de372322fdc7b9e5bc8dee1361d'
 a005_status='partial; HOLD'
 a007_manifest_sha256='25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d'
 frozen_sets=$script:rows.ToArray()
}
$json=($receiptDoc|ConvertTo-Json -Depth 14 -Compress)+"`n"
[IO.File]::WriteAllText($receipt,$json,[Text.UTF8Encoding]::new($false))
$receiptHash=Hash-File $receipt
[IO.File]::WriteAllText($digestPath,"$receiptHash  G0-PREFLIGHT.json`n",[Text.UTF8Encoding]::new($false))
Write-Output "A006 G0 passed: $($script:rows.Count) frozen files; a005 predecessors and binaries verified; receipt=$receiptHash"
